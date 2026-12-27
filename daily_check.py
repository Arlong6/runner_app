#!/usr/bin/env python3
"""
daily_check — 每天檢查 App 讀的線上 races.json 對不對(GitHub Actions 每天台灣 09:00 跑)。

  1. 線上資料是否有更新(最近一次抓詳情頁的日期不早於昨天)
  2. 場次數:不低於 60,也不比約 24 小時前少 30% 以上
  3. 欄位合理:名稱/網址齊全、cid 不重複、比賽結束不早於開始、報名開始不晚於截止、截止不晚於比賽 60 天以上
  4. 線上與 repo 的 docs/races.json 一致(部署沒卡住)
  5. 抽 5 場報名中(不夠再補 30 天內開報)的賽事,重抓運動筆記原頁比對報名日;overrides.json 校正過的欄位不比

有問題就印出清單、寫進 --report 檔,並以 exit 1 結束(讓 workflow 變紅並發 Telegram)。
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
import time
import urllib.request
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

import runner_calendar as rc

LIVE_URL = "https://runner-app-jet.vercel.app/races.json"
MIN_COUNT = 60
MAX_DROP = 0.3
SAMPLE_SIZE = 5
UPCOMING_DAYS = 30


def _d(s: str | None) -> date | None:
    return date.fromisoformat(s) if s else None


def check_freshness(races: list[dict], today: date) -> list[str]:
    checked = [d for d in (_d(r.get("detail_checked")) for r in races) if d]
    latest = max(checked) if checked else None
    if latest is None or latest < today - timedelta(days=1):
        return [f"資料沒有更新:最近一次抓詳情頁是 {latest or '從未'}(今天 {today})"]
    return []


def check_count(n: int, prev: int | None) -> list[str]:
    problems = []
    if n < MIN_COUNT:
        problems.append(f"場次數 {n} 低於 {MIN_COUNT}")
    if prev and n < prev * (1 - MAX_DROP):
        problems.append(f"場次數 {n} 比約 24 小時前的 {prev} 少了 {1 - n / prev:.0%}")
    return problems


def check_fields(races: list[dict]) -> list[str]:
    problems = []
    seen: set[str] = set()
    for r in races:
        cid = r.get("cid") or "?"
        tag = f"cid={cid} {r.get('name') or ''}".strip()
        if cid in seen:
            problems.append(f"{tag}:cid 重複")
        seen.add(cid)
        if not r.get("name") or not r.get("url"):
            problems.append(f"{tag}:缺名稱或網址")
        start, end = _d(r.get("start")), _d(r.get("end"))
        signup, deadline = _d(r.get("signup_start")), _d(r.get("deadline"))
        if start is None or end is None:
            problems.append(f"{tag}:缺比賽日期")
            continue
        if end < start:
            problems.append(f"{tag}:結束 {end} 早於開始 {start}")
        if signup and deadline and signup > deadline:
            problems.append(f"{tag}:報名開始 {signup} 晚於截止 {deadline}")
        # 少數賽事比賽後才截止報名(如 cid=13305 晚兩週);晚超過 60 天多半是年份抓錯
        if deadline and (deadline - start).days > 60:
            problems.append(f"{tag}:報名截止 {deadline} 晚於比賽 {start} 超過 60 天")
    return problems


def check_deployed(live: list[dict], repo: list[dict]) -> list[str]:
    a = {r["cid"]: r for r in live}
    b = {r["cid"]: r for r in repo}
    differ = sorted(cid for cid in a.keys() | b.keys() if a.get(cid) != b.get(cid))
    if not differ:
        return []
    return [f"線上 races.json 與 repo 的 docs/races.json 不一致({len(differ)} 場,例如 cid={', '.join(differ[:5])}),部署可能卡住"]


def pick_sample(races: list[dict], today: date, n: int = SAMPLE_SIZE) -> list[dict]:
    open_now, upcoming = [], []
    for r in races:
        signup, deadline = _d(r.get("signup_start")), _d(r.get("deadline"))
        if signup and deadline and signup <= today <= deadline:
            open_now.append((deadline, r))
        elif signup and today < signup <= today + timedelta(days=UPCOMING_DAYS):
            upcoming.append((signup, r))
    open_now.sort(key=lambda t: t[0])
    upcoming.sort(key=lambda t: t[0])
    return [r for _, r in open_now + upcoming][:n]


def compare_with_source(race: dict, html: str, overrides: dict) -> list[str] | None:
    """原頁解析不出報名日期回 None;否則回不一致清單(overrides 校正過的欄位不比)。"""
    m = rc._SIGNUP_RANGE.search(html)
    if not m:
        return None
    source = {
        "signup_start": date(int(m[1]), int(m[2]), int(m[3])).isoformat(),
        "deadline": date(int(m[4]), int(m[5]), int(m[6])).isoformat(),
    }
    fixed = overrides.get(race["cid"], {})
    label = {"signup_start": "報名開始", "deadline": "報名截止"}
    return [
        f"cid={race['cid']} {race['name']}:{label[k]} App={race.get(k)},原頁={v}({race['url']})"
        for k, v in source.items()
        if k not in fixed and race.get(k) != v
    ]


# ---------- 連網部分 ----------

def _get_json(url: str) -> list[dict]:
    req = urllib.request.Request(url, headers={"User-Agent": rc.USER_AGENT})
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.load(resp)


def _repo_races(rev: str | None = None) -> list[dict] | None:
    if rev is None:
        with open("docs/races.json", encoding="utf-8") as f:
            return json.load(f)
    try:
        out = subprocess.run(["git", "show", f"{rev}:docs/races.json"],
                             capture_output=True, check=True).stdout
        return json.loads(out)
    except (subprocess.CalledProcessError, json.JSONDecodeError):
        return None


def _rev_one_day_ago() -> str | None:
    out = subprocess.run(
        ["git", "log", "-1", "--before=24 hours ago", "--format=%H", "--", "docs/races.json"],
        capture_output=True, text=True).stdout.strip()
    return out or None


def run(today: date) -> tuple[list[str], list[str]]:
    """回傳 (問題, 資訊)。"""
    problems, info = [], []
    try:
        live = _get_json(LIVE_URL)
    except Exception as e:  # noqa: BLE001
        return [f"抓不到線上 races.json:{e}"], info
    info.append(f"線上 {len(live)} 場")

    rev = _rev_one_day_ago()
    prev = _repo_races(rev) if rev else None
    problems += check_freshness(live, today)
    problems += check_count(len(live), len(prev) if prev else None)
    problems += check_fields(live)
    problems += check_deployed(live, _repo_races())

    overrides = rc.load_overrides()
    sample = pick_sample(live, today)
    compared = 0
    for r in sample:
        try:
            html = rc.fetch(r["url"])
        except Exception as e:  # noqa: BLE001
            info.append(f"cid={r['cid']} 原頁抓不到:{e}")
            continue
        diffs = compare_with_source(r, html, overrides)
        if diffs is None:
            info.append(f"cid={r['cid']} 原頁解析不出報名日期,無法比對")
            continue
        compared += 1
        problems += diffs
        time.sleep(2)
    info.append(f"抽查 {len(sample)} 場,比對成功 {compared} 場")
    if sample and compared == 0:
        problems.append("抽查的原頁全部抓不到或解析不出來:運動筆記可能改版或擋了 GitHub")
    return problems, info


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="每日檢查線上 races.json")
    ap.add_argument("--report", default="", help="把結果寫進這個檔(給通知用)")
    args = ap.parse_args(argv)
    today = datetime.now(ZoneInfo("Asia/Taipei")).date()
    problems, info = run(today)
    lines = [f"跑賽提醒資料檢查 {today}"] + info
    lines += (["發現問題:"] + [f"- {p}" for p in problems]) if problems else ["全部正常"]
    text = "\n".join(lines)
    print(text)
    if args.report:
        with open(args.report, "w", encoding="utf-8") as f:
            f.write(text)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
