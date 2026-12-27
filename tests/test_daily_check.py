"""每日資料檢查 daily_check.py:線上 races.json 有沒有更新、場次有沒有暴跌、欄位合不合理(不連網)。"""
import os
import sys
import unittest
from datetime import date

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import daily_check as dc  # noqa: E402

TODAY = date(2026, 12, 16)


def _r(cid="1", start="2027-03-14", end="2027-03-15", signup="2026-12-01",
       deadline="2027-01-10", checked="2026-12-16", **kw):
    d = {"cid": cid, "name": f"賽事{cid}", "start": start, "end": end, "place": "臺北市",
         "signup_start": signup, "deadline": deadline, "status": "",
         "url": f"https://running.biji.co/index.php?q=competition&act=info&cid={cid}",
         "detail_checked": checked}
    d.update(kw)
    return d


class FreshnessTest(unittest.TestCase):
    def test_checked_today_or_yesterday_is_fresh(self):
        self.assertEqual(dc.check_freshness([_r(checked="2026-12-15")], TODAY), [])

    def test_nothing_checked_since_two_days_is_stale(self):
        problems = dc.check_freshness([_r(checked="2026-12-14"), _r("2", checked=None)], TODAY)
        self.assertEqual(len(problems), 1)
        self.assertIn("2026-12-14", problems[0])


class CountTest(unittest.TestCase):
    def test_normal_count_passes(self):
        self.assertEqual(dc.check_count(124, prev=130), [])

    def test_below_floor_fails(self):
        self.assertTrue(dc.check_count(59, prev=None))

    def test_drop_over_30_percent_fails(self):
        self.assertTrue(dc.check_count(90, prev=130))
        self.assertEqual(dc.check_count(92, prev=130), [])


class FieldsTest(unittest.TestCase):
    def test_valid_races_pass(self):
        self.assertEqual(dc.check_fields([_r(), _r("2", signup=None, deadline=None)]), [])

    def test_deadline_long_after_race_start_is_flagged(self):
        # 晚 90 天:多半是年份抓錯
        problems = dc.check_fields([_r(deadline="2027-06-12")])
        self.assertEqual(len(problems), 1)
        self.assertIn("cid=1", problems[0])

    def test_deadline_shortly_after_race_start_passes(self):
        # cid=13305 原頁就是比賽後兩週才截止報名
        self.assertEqual(dc.check_fields([_r(deadline="2027-03-28")]), [])

    def test_signup_start_after_deadline_is_flagged(self):
        self.assertTrue(dc.check_fields([_r(signup="2027-01-20")]))

    def test_end_before_start_is_flagged(self):
        self.assertTrue(dc.check_fields([_r(end="2027-03-13")]))

    def test_missing_name_or_url_and_duplicate_cid_are_flagged(self):
        self.assertTrue(dc.check_fields([_r(name="")]))
        self.assertTrue(dc.check_fields([_r(url="")]))
        self.assertTrue(dc.check_fields([_r(), _r()]))


class SampleTest(unittest.TestCase):
    def test_picks_open_races_by_nearest_deadline_then_upcoming(self):
        races = [
            _r("late", deadline="2027-02-01"),
            _r("soon", deadline="2026-12-20"),
            _r("closed", signup="2026-10-01", deadline="2026-12-10"),
            _r("upcoming", signup="2027-01-05", deadline="2027-02-10"),
            _r("far", signup="2027-03-01", deadline="2027-03-10"),
            _r("nodate", signup=None, deadline=None),
        ]
        self.assertEqual([r["cid"] for r in dc.pick_sample(races, TODAY, n=5)],
                         ["soon", "late", "upcoming"])


class CompareTest(unittest.TestCase):
    def test_matching_detail_page_has_no_diff(self):
        html = "報名日期】2026/12/01 11:00 ~ 2027/01/10 23:59"
        self.assertEqual(dc.compare_with_source(_r(), html, overrides={}), [])

    def test_changed_deadline_is_reported(self):
        html = "報名日期】2026/12/01 11:00 ~ 2027/01/20 23:59"
        diffs = dc.compare_with_source(_r(), html, overrides={})
        self.assertEqual(len(diffs), 1)
        self.assertIn("2027-01-10", diffs[0])
        self.assertIn("2027-01-20", diffs[0])

    def test_overridden_field_is_not_reported(self):
        html = "報名日期】2026/12/01 11:00 ~ 2027/01/20 23:59"
        self.assertEqual(dc.compare_with_source(_r(), html, overrides={"1": {"deadline": "2027-01-10"}}), [])

    def test_unparseable_page_returns_none(self):
        self.assertIsNone(dc.compare_with_source(_r(), "<html>維護中</html>", overrides={}))


class DeployTest(unittest.TestCase):
    def test_same_data_passes(self):
        self.assertEqual(dc.check_deployed([_r()], [_r()]), [])

    def test_live_differs_from_repo_is_flagged(self):
        self.assertTrue(dc.check_deployed([_r(deadline="2027-01-11")], [_r()]))


if __name__ == "__main__":
    unittest.main()
