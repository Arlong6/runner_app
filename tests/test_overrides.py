"""手動校正表 overrides.json:運動筆記與主辦單位說法不一時,以人工查證的值為準(不連網)。"""
import json
import os
import sys
import tempfile
import unittest
from datetime import date

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import runner_calendar as rc  # noqa: E402


def _race(cid="1"):
    d = date(2027, 3, 1)
    return rc.Race(
        cid=cid, name=f"R{cid}", start=d, end=d, place="宜蘭縣",
        signup_start=date(2026, 6, 2), signup_deadline=date(2026, 8, 31),
        signup_status="已截止報名",
        url=f"https://running.biji.co/index.php?q=competition&act=info&cid={cid}",
    )


class OverridesTest(unittest.TestCase):
    def test_override_replaces_listed_fields_only(self):
        r = _race("1")
        n = rc.apply_overrides([r], {"1": {"deadline": "2026-10-20", "note": "報名平台為準"}})
        self.assertEqual(n, 1)
        self.assertEqual(r.signup_deadline, date(2026, 10, 20))
        self.assertEqual(r.signup_start, date(2026, 6, 2))  # 沒寫的欄位不動

    def test_override_can_clear_dates_and_set_status_and_official_url(self):
        r = _race("1")
        rc.apply_overrides([r], {"1": {"signup_start": None, "deadline": None,
                                       "status": "額滿", "official_url": "https://example.org/"}})
        self.assertIsNone(r.signup_start)
        self.assertIsNone(r.signup_deadline)
        self.assertEqual(r.signup_status, "額滿")
        self.assertEqual(r.official_url, "https://example.org/")

    def test_unknown_cid_is_ignored(self):
        r = _race("1")
        self.assertEqual(rc.apply_overrides([r], {"999": {"deadline": "2026-10-20"}}), 0)
        self.assertEqual(r.signup_deadline, date(2026, 8, 31))

    def test_bad_date_entry_is_skipped_not_fatal(self):
        r = _race("1")
        self.assertEqual(rc.apply_overrides([r], {"1": {"deadline": "2026/10/20"}}), 0)
        self.assertEqual(r.signup_deadline, date(2026, 8, 31))

    def test_load_overrides_missing_file_is_empty(self):
        self.assertEqual(rc.load_overrides("/nonexistent/overrides.json"), {})

    def test_load_overrides_skips_comment_keys(self):
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8") as f:
            json.dump({"_說明": "註解", "1": {"deadline": "2026-10-20"}}, f, ensure_ascii=False)
        try:
            self.assertEqual(list(rc.load_overrides(f.name)), ["1"])
        finally:
            os.unlink(f.name)


if __name__ == "__main__":
    unittest.main()
