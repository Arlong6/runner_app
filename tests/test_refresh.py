"""定期重抓未截止賽事報名日的測試(不連網,fetch 以 mock 取代)。"""
import json
import os
import sys
import unittest
from datetime import date, timedelta
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import runner_calendar as rc  # noqa: E402

TODAY = date(2026, 12, 5)


def _race(cid="1", venue="", deadline=None, start=None, **kw):
    return rc.Race(
        cid=cid, name=f"R{cid}",
        start=start or TODAY + timedelta(days=30),
        end=start or TODAY + timedelta(days=30),
        venue=venue, signup_deadline=deadline,
        url=f"https://running.biji.co/index.php?q=competition&act=info&cid={cid}", **kw,
    )


class SelectTargetsTest(unittest.TestCase):
    def test_never_checked_is_selected(self):
        r = _race("1")
        got = rc.select_detail_targets([r], {"1": {"cid": "1"}}, TODAY)
        self.assertEqual(got, [r])

    def test_checked_today_active_is_skipped(self):
        r = _race("1", venue="v", deadline=TODAY + timedelta(days=5))
        c = {"1": {"venue": "v", "detail_checked": TODAY.isoformat()}}
        self.assertEqual(rc.select_detail_targets([r], c, TODAY), [])

    def test_checked_yesterday_active_is_selected(self):
        # 報名中的賽事每天重抓一次：主辦延長或提前截止時，隔天就會反映。
        r = _race("1", venue="v", deadline=TODAY + timedelta(days=5))
        c = {"1": {"venue": "v", "detail_checked": (TODAY - timedelta(days=1)).isoformat()}}
        self.assertEqual(rc.select_detail_targets([r], c, TODAY), [r])

    def test_unannounced_checked_yesterday_is_skipped(self):
        # 沒有報名日的賽事很少變動，維持 3 天一次，省下抓取名額給報名中的賽事。
        r = _race("1", venue="v")
        c = {"1": {"venue": "v", "detail_checked": (TODAY - timedelta(days=1)).isoformat()}}
        self.assertEqual(rc.select_detail_targets([r], c, TODAY), [])

    def test_unannounced_checked_3_days_ago_is_selected(self):
        r = _race("1", venue="v")
        c = {"1": {"venue": "v", "detail_checked": (TODAY - timedelta(days=3)).isoformat()}}
        self.assertEqual(rc.select_detail_targets([r], c, TODAY), [r])

    def test_stale_active_is_selected(self):
        r = _race("1", venue="v", deadline=TODAY + timedelta(days=5))
        c = {"1": {"venue": "v", "detail_checked": (TODAY - timedelta(days=3)).isoformat()}}
        self.assertEqual(rc.select_detail_targets([r], c, TODAY), [r])

    def test_closed_race_not_refreshed(self):
        r = _race("1", venue="v", deadline=TODAY - timedelta(days=1))
        c = {"1": {"venue": "v", "detail_checked": (TODAY - timedelta(days=10)).isoformat()}}
        self.assertEqual(rc.select_detail_targets([r], c, TODAY), [])

    def test_checked_no_venue_not_reselected(self):
        r = _race("1", deadline=TODAY + timedelta(days=5))
        c = {"1": {"detail_checked": TODAY.isoformat()}}
        self.assertEqual(rc.select_detail_targets([r], c, TODAY), [])

    def test_closed_no_venue_checked_not_reselected(self):
        r = _race("1", deadline=TODAY - timedelta(days=1))
        c = {"1": {"detail_checked": (TODAY - timedelta(days=30)).isoformat()}}
        self.assertEqual(rc.select_detail_targets([r], c, TODAY), [])

    def test_cap_and_priority(self):
        races, cache = [], {}
        for i in range(60):
            if i < 10:  # 無 venue
                races.append(_race(str(i)))
                cache[str(i)] = {}
            else:       # 有 venue,檢查日越小越舊(i=10 最舊)
                races.append(_race(str(i), venue="v"))
                cache[str(i)] = {
                    "venue": "v",
                    "detail_checked": (TODAY - timedelta(days=100 - i)).isoformat(),
                }
        got = rc.select_detail_targets(races, cache, TODAY, cap=45)
        self.assertEqual(len(got), 45)
        self.assertEqual({r.cid for r in got[:10]}, {str(i) for i in range(10)})
        self.assertEqual([r.cid for r in got[10:13]], ["10", "11", "12"])


class FetchedOverrideTest(unittest.TestCase):
    def test_fetched_dates_override_cache(self):
        r = _race("1")
        c = {"signup_start": "2027-01-01", "deadline": "2027-02-01",
             "venue": "舊起點", "detail_checked": "2026-11-01"}
        rc._apply_cache(r, c)
        self.assertEqual(r.signup_start, date(2027, 1, 1))
        html = "報名日期】2027/01/10 11:00 ~ 2027/02/20 23:59"
        with mock.patch.object(rc, "fetch", return_value=html):
            rc.enrich_signup_dates([r], workers=1, today=TODAY)
        out = json.loads(rc.races_to_json([r]))[0]
        self.assertEqual(out["signup_start"], "2027-01-10")
        self.assertEqual(out["deadline"], "2027-02-20")
        self.assertEqual(out["detail_checked"], TODAY.isoformat())

    def test_failed_fetch_keeps_old_detail_checked(self):
        r = _race("1")
        rc._apply_cache(r, {"detail_checked": "2026-11-01"})
        with mock.patch.object(rc, "fetch", side_effect=OSError):
            rc.enrich_signup_dates([r], workers=1, today=TODAY)
        self.assertEqual(r.detail_checked, date(2026, 11, 1))


if __name__ == "__main__":
    unittest.main()


class TaipeiTodayTests(unittest.TestCase):
    def test_utc_evening_is_next_day_in_taipei(self):
        # GitHub Actions 跑在 UTC:台灣 1/1 01:00 = UTC 12/31 17:00
        from datetime import datetime, timezone
        now = datetime(2026, 12, 31, 17, 0, tzinfo=timezone.utc)
        self.assertEqual(rc.taipei_today(now), date(2027, 1, 1))
