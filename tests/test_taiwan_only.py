"""App/網頁用的 races.json 只收台灣賽事,並帶主辦單位官網連結(不連網)。"""
import json
import os
import sys
import unittest
from datetime import date, timedelta
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import runner_calendar as rc  # noqa: E402

TODAY = date(2026, 12, 11)


def _race(cid, place, **kw):
    d = TODAY + timedelta(days=60)
    return rc.Race(
        cid=cid, name=f"R{cid}", start=d, end=d, place=place,
        url=f"https://running.biji.co/index.php?q=competition&act=info&cid={cid}", **kw,
    )


class OverseasTest(unittest.TestCase):
    def test_japanese_race_is_overseas(self):
        self.assertTrue(rc.is_overseas(_race("1", "東京")))

    def test_lienchiang_is_taiwan(self):
        self.assertFalse(rc.is_overseas(_race("1", "連江縣")))

    def test_empty_place_is_not_overseas(self):
        self.assertFalse(rc.is_overseas(_race("1", "")))

    def test_app_races_drop_overseas(self):
        races = [_race("1", "臺南市"), _race("2", "京都市"), _race("3", "")]
        self.assertEqual([r.cid for r in rc.races_for_app(races)], ["1", "3"])

    def test_overseas_not_selected_for_detail_fetch(self):
        tw, jp = _race("1", "高雄市"), _race("2", "東京")
        got = rc.select_detail_targets([tw, jp], {}, TODAY)
        self.assertEqual(got, [tw])


DETAIL_HTML = """
<div class="data-title">相關連結</div>
<div class="data-content comma-list">
<a href="https://www.marathon.tokyo/en/about/course/" class="comma-item" target="_blank">官方網站</a>
</div>
"""


class OfficialUrlTest(unittest.TestCase):
    def test_detail_page_official_url_parsed(self):
        r = _race("1", "臺北市")
        with mock.patch.object(rc, "fetch", return_value=DETAIL_HTML):
            self.assertTrue(rc._fetch_detail(r))
        self.assertEqual(r.official_url, "https://www.marathon.tokyo/en/about/course/")

    def test_official_url_in_json_and_restored_from_cache(self):
        r = _race("1", "臺北市", official_url="https://example.org/")
        row = json.loads(rc.races_to_json([r]))[0]
        self.assertEqual(row["official_url"], "https://example.org/")
        r2 = _race("1", "臺北市")
        rc._apply_cache(r2, row)
        self.assertEqual(r2.official_url, "https://example.org/")

    def test_missing_official_url_is_null(self):
        row = json.loads(rc.races_to_json([_race("1", "臺北市")]))[0]
        self.assertIsNone(row["official_url"])


if __name__ == "__main__":
    unittest.main()
