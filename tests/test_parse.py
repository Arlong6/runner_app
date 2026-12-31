"""解析器單元測試(純標準函式庫):python3 -m unittest discover -s tests"""
import os
import sys
import unittest
from datetime import date

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import runner_calendar as rc  # noqa: E402


def _row(cid, name, dates, distances, cls="competition-list-row"):
    tags = "".join(
        f'<div class="event-item event_item" data-x="1">{d}</div>' for d in distances
    )
    return (
        f'<div class="{cls}">'
        f'<a href="https://calendar.google.com/?dates={dates}">gcal</a>'
        f'<div class="competition-name"><a href="/index.php?q=competition&act=info&cid={cid}">{name}</a></div>'
        f'<div class="competition-place"><span>新北市</span></div>'
        f"{tags}"
        f'<div class="competition-status"><span>12-01截止</span></div>'
        "</div>"
    )


FIXTURE = (
    "<html><body><div class='header'>表頭</div>"
    + _row("13046", "新北耶誕接力", "20261220/20261220", ["24.7K"])
    + _row("99999", "贊助廣告馬拉松", "20261227/20261227",
           ["42.195K", "21.0975K"], cls="competition-list-row ad-row")
    + _row("13050", "下一場路跑", "20261231/20261231", ["10K", "10K", "5K"])
    + "</body></html>"
)


class ParseTest(unittest.TestCase):
    def setUp(self):
        self.races = {r.cid: r for r in rc.parse(FIXTURE)}

    def test_ad_row_distances_not_merged_into_previous_race(self):
        self.assertEqual(self.races["13046"].distances, ["24.7K"])

    def test_ad_row_skipped(self):
        self.assertNotIn("99999", self.races)
        self.assertEqual(set(self.races), {"13046", "13050"})

    def test_distances_deduplicated_in_order(self):
        self.assertEqual(self.races["13050"].distances, ["10K", "5K"])
        self.assertEqual(self.races["13046"].start, date(2026, 12, 20))


class SanityCheckTest(unittest.TestCase):
    def _races(self, n):
        return [
            rc.Race(cid=str(i), name=f"r{i}", start=date(2026, 1, 1),
                    end=date(2026, 1, 1), url="u")
            for i in range(n)
        ]

    def test_ok(self):
        self.assertEqual(rc.sanity_check(self._races(100), prev_count=150), [])

    def test_sharp_drop_fails(self):
        self.assertTrue(rc.sanity_check(self._races(60), prev_count=150))

    def test_missing_field_fails(self):
        races = self._races(100)
        races[3].name = ""
        self.assertTrue(rc.sanity_check(races, prev_count=100))


class MergeManualRacesTests(unittest.TestCase):
    def _scraped(self, n=100):
        return [
            rc.Race(cid=str(i), name=f"r{i}", start=date(2026, 1, 1),
                    end=date(2026, 1, 1), url="https://example.com")
            for i in range(n)
        ]

    def test_manual_row_without_url_is_dropped(self):
        good = rc.Race(cid="m1", name="手動", start=date(2026, 5, 1),
                       end=date(2026, 5, 1), url="https://example.com/m1")
        bad = rc.Race(cid="m2", name="沒網址", start=date(2026, 5, 1),
                      end=date(2026, 5, 1), url="")
        merged, problems, dropped = rc.merge_manual_races(
            self._scraped(), [good, bad], prev_count=100)
        self.assertEqual(problems, [])
        self.assertEqual(len(dropped), 1)
        self.assertIn("m2", dropped[0])
        self.assertIn("m1", [r.cid for r in merged])
        self.assertNotIn("m2", [r.cid for r in merged])
        self.assertTrue(all(r.url for r in merged))


if __name__ == "__main__":
    unittest.main()


class ParseDeadlineTests(unittest.TestCase):
    def test_deadline_shortly_after_race_stays_in_race_year(self):
        # cid=13305：比賽 2027/03/13，原頁報名期間 2026/12/01 ~ 2027/03/27
        self.assertEqual(rc._parse_deadline("03-27截止", date(2027, 3, 13)), date(2027, 3, 27))

    def test_cross_year_signup_rolls_back(self):
        self.assertEqual(rc._parse_deadline("12-20截止", date(2027, 1, 10)), date(2026, 12, 20))

    def test_deadline_before_race_same_year(self):
        self.assertEqual(rc._parse_deadline("02-28截止", date(2027, 3, 13)), date(2027, 2, 28))


class IcsRaceDayTests(unittest.TestCase):
    """列表頁的 end 取自 Google 行事曆連結(dates=開始/隔天),本身就是「不含」的結束日。"""

    def _dtend(self, start, end):
        r = rc.Race(cid="1", name="R", start=start, end=end)
        ics = rc.build_ics([r])
        block = ics.split("UID:race-1@runner_app")[1]
        return [ln for ln in block.splitlines() if ln.startswith("DTEND")][0]

    def test_one_day_race_ends_next_day(self):
        # 國道馬拉松 cid=13254:dates=20270307/20270308,行事曆應只佔 3/7 一天
        self.assertEqual(self._dtend(date(2027, 3, 7), date(2027, 3, 8)), "DTEND;VALUE=DATE:20270308")

    def test_multi_day_race_keeps_exclusive_end(self):
        self.assertEqual(self._dtend(date(2027, 2, 19), date(2027, 2, 22)), "DTEND;VALUE=DATE:20270222")

    def test_manual_race_without_end_still_one_day(self):
        self.assertEqual(self._dtend(date(2027, 3, 7), date(2027, 3, 7)), "DTEND;VALUE=DATE:20270308")
