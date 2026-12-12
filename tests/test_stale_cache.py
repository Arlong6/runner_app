"""快取裡的舊報名日不可蓋掉列表頁的新資料，從沒抓過詳情的未來賽事要補抓(不連網)。"""
import os
import sys
import unittest
from datetime import date, timedelta

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import runner_calendar as rc  # noqa: E402

TODAY = date(2026, 12, 12)


def _race(cid="1", venue="", deadline=None, start=None):
    d = start or TODAY + timedelta(days=30)
    return rc.Race(
        cid=cid, name=f"R{cid}", start=d, end=d, venue=venue, signup_deadline=deadline,
        url=f"https://running.biji.co/index.php?q=competition&act=info&cid={cid}",
    )


class StaleCacheTest(unittest.TestCase):
    def test_list_page_deadline_wins_over_stale_cache(self):
        # 晨曦麥香：主辦延長報名，列表頁已是 12-14 截止，快取還是 10-31。
        r = _race(deadline=date(2026, 12, 14))
        rc._apply_cache(r, {"deadline": "2026-10-31", "venue": "v"})
        self.assertEqual(r.signup_deadline, date(2026, 12, 14))

    def test_cache_fills_deadline_when_list_has_none(self):
        r = _race()
        rc._apply_cache(r, {"deadline": "2026-10-31"})
        self.assertEqual(r.signup_deadline, date(2026, 10, 31))

    def test_never_checked_future_race_selected_even_if_cache_says_closed(self):
        # 從沒成功抓過詳情：快取的截止日可能是錯的，比賽還沒到就要抓一次。
        r = _race(venue="v", deadline=TODAY - timedelta(days=40))
        c = {"1": {"venue": "v", "deadline": (TODAY - timedelta(days=40)).isoformat()}}
        self.assertEqual(rc.select_detail_targets([r], c, TODAY), [r])

    def test_never_checked_past_race_not_selected(self):
        r = _race(venue="v", deadline=TODAY - timedelta(days=40), start=TODAY - timedelta(days=1))
        c = {"1": {"venue": "v"}}
        self.assertEqual(rc.select_detail_targets([r], c, TODAY), [])


if __name__ == "__main__":
    unittest.main()
