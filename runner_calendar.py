#!/usr/bin/env python3
"""
runner_calendar — 個人用跑步賽事提醒工具

抓運動筆記賽事頁(已聚合全台/全球路跑),產生 races.ics。
在 Google Calendar「訂閱」這個 .ics 一次,之後:
  - 每場賽事當天出現在行事曆
  - 報名截止日 + 截止前 N 天自動提醒,不再錯過報名

純標準函式庫,零 pip 依賴。資料源是運動筆記的公開靜態頁面。

用法:
  python3 runner_calendar.py                 # 抓全部,輸出 races.ics
  python3 runner_calendar.py --taiwan        # 只要台灣賽事
  python3 runner_calendar.py --out my.ics     # 自訂輸出檔名
"""
from __future__ import annotations

import argparse
import glob
import html as html_lib
import json
import os
import re
import sys
from concurrent.futures import ThreadPoolExecutor
import urllib.parse
import urllib.request
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

SOURCE_URL = "https://running.biji.co/?q=competition"
USER_AGENT = (
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
    "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36"
)
# 報名截止前幾天提醒(可調)
SIGNUP_REMIND_DAYS = 7
# 每次最多新抓的詳情頁數(增量快取 + 上限,避免被運動筆記 Cloudflare 擋)
DETAIL_CAP = 45
# 未截止賽事每隔幾天重抓一次詳情頁(主辦方可能延長或提前截止;報名中約 60 場,一天兩次各 DETAIL_CAP 場抓得完)
REFRESH_DAYS = 1
# 沒有報名日的未來賽事變動少,隔久一點重抓,把名額留給報名中的賽事
UNANNOUNCED_REFRESH_DAYS = 3


@dataclass
class Race:
    cid: str
    name: str
    start: date
    end: date
    place: str = ""
    distances: list[str] = field(default_factory=list)
    signup_start: date | None = None
    signup_deadline: date | None = None
    signup_status: str = ""
    organizer: str = ""
    venue: str = ""
    course: dict = field(default_factory=dict)
    url: str = ""
    detail_checked: date | None = None  # 上次成功抓詳情頁的日期
    official_url: str = ""  # 詳情頁「官方網站」連結(主辦單位),沒有就空字串


def taipei_today(now: datetime | None = None) -> date:
    """台北的今天。GitHub Actions 跑在 UTC,台灣 00:00–08:00 用 taipei_today() 會少一天。"""
    return (now or datetime.now(ZoneInfo("Asia/Taipei"))).astimezone(ZoneInfo("Asia/Taipei")).date()


# ---------- 抓取 ----------

def fetch(url: str = SOURCE_URL) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=30) as resp:
        return resp.read().decode("utf-8", errors="replace")


# ---------- 解析 ----------

# 一般列是 class="competition-list-row",廣告列是 class="competition-list-row ad-row"。
# 兩種都要切開,否則廣告列的距離標籤會黏到前一場賽事;切開後再跳過 ad-row。
_ROW_SPLIT = re.compile(r'class="competition-list-row(?=[" ])')
_CID = re.compile(r"act=info&cid=(\d+)")
# 運動筆記內嵌的 Google Calendar 連結帶乾淨日期: dates=YYYYMMDD/YYYYMMDD
_GCAL_DATES = re.compile(r"dates=(\d{8})/(\d{8})")
_NAME = re.compile(
    r'class="competition-name">\s*<a[^>]*>([^<]+)</a>', re.S
)
_PLACE = re.compile(r'class="competition-place"><span>([^<]*)</span>')
_DISTANCE = re.compile(r'class="event-item event_item"[^>]*>([^<]+)</div>')
_STATUS = re.compile(
    r'class="competition-status"[^>]*>\s*<span>\s*([^<]+?)\s*</span>', re.S
)
_DEADLINE = re.compile(r"(\d{2})-(\d{2})截止")


def _parse_date8(s: str) -> date:
    return date(int(s[0:4]), int(s[4:6]), int(s[6:8]))


def _parse_deadline(status: str, race_start: date) -> date | None:
    """status 形如 '06-17截止' → 推回賽事所屬年份的截止日。"""
    m = _DEADLINE.search(status)
    if not m:
        return None
    mm, dd = int(m.group(1)), int(m.group(2))
    # 截止日在賽事年份;若落在賽事之後很久(跨年報名),退一年。
    # 少數賽事報名截止比比賽晚幾天(如 cid=13305),60 天內視為同年。
    year = race_start.year
    try:
        d = date(year, mm, dd)
    except ValueError:
        return None
    if (d - race_start).days > 60:
        try:
            d = date(year - 1, mm, dd)
        except ValueError:
            return None
    return d


def parse(html: str) -> list[Race]:
    rows = _ROW_SPLIT.split(html)[1:]  # 第一段是表頭前綴
    races: list[Race] = []
    for row in rows:
        if "ad-row" in row.split('"', 1)[0]:  # 本列 class 屬性的剩餘部分
            continue
        cid_m = _CID.search(row)
        dates_m = _GCAL_DATES.search(row)
        name_m = _NAME.search(row)
        if not (cid_m and dates_m and name_m):
            continue
        start = _parse_date8(dates_m.group(1))
        end = _parse_date8(dates_m.group(2))
        name = html_lib.unescape(name_m.group(1)).strip()
        place = ""
        if (pm := _PLACE.search(row)):
            place = html_lib.unescape(pm.group(1)).strip()
        # 去重但保留順序
        distances = list(dict.fromkeys(
            html_lib.unescape(d).strip()
            for d in _DISTANCE.findall(row)
            if d.strip()
        ))
        status = ""
        if (sm := _STATUS.search(row)):
            status = html_lib.unescape(sm.group(1)).strip()
        deadline = _parse_deadline(status, start)
        cid = cid_m.group(1)
        url = (
            "https://running.biji.co/index.php"
            f"?q=competition&act=info&cid={cid}"
        )
        races.append(
            Race(
                cid=cid,
                name=name,
                start=start,
                end=end,
                place=place,
                distances=distances,
                signup_deadline=deadline,
                signup_status=status,
                url=url,
            )
        )
    return races


# ---------- 寫檔前的健康檢查 ----------

# 本次解析數低於上次 races.json 的這個比例 → 視為來源改版/被擋
MIN_RATIO_VS_PREVIOUS = 0.5


def sanity_check(races: list[Race], prev_count: int) -> list[str]:
    """回傳問題清單;空清單代表可以寫檔。"""
    problems: list[str] = []
    if prev_count and len(races) < prev_count * MIN_RATIO_VS_PREVIOUS:
        problems.append(
            f"賽事數 {len(races)} 低於上次 {prev_count} 的 "
            f"{MIN_RATIO_VS_PREVIOUS:.0%}"
        )
    for r in races:
        missing = [k for k in ("cid", "name", "url") if not getattr(r, k)]
        if not (r.start and r.end):
            missing.append("start/end")
        if missing:
            problems.append(f"cid={r.cid or '?'} 缺欄位: {', '.join(missing)}")
    return problems


# ---------- 詳情頁補抓報名開始/截止 ----------

# 詳情頁格式: 報名日期】2026/02/26 11:00 ~ 2026/05/05 23:59
_SIGNUP_RANGE = re.compile(
    r"報名日期】\s*(\d{4})/(\d{2})/(\d{2})[^~]*~[^\d]*(\d{4})/(\d{2})/(\d{2})"
)
_ORGANIZER = re.compile(
    r'主辦單位</div>\s*<div class="data-content">\s*(.*?)\s*</div>', re.S
)
# 起點:詳情頁的 google-map 連結 maps/place/<地點(地址)>
# 詳情頁「相關連結」裡的官方網站: <a href="..." ...>官方網站</a>
_OFFICIAL = re.compile(r'<a href="(https?://[^"]+)"[^>]*>\s*官方網站\s*</a>')
_VENUE = re.compile(r'maps/place/([^"]+)"[^>]*google-map')


def _fetch_detail(r: Race) -> bool:
    """抓單場詳情頁,補上報名開始日 + 更精確截止日 + 主辦單位。失敗就保留原樣。
    抓到並解析出任一欄位回 True,否則 False。"""
    try:
        html = fetch(r.url)
    except Exception:
        return False
    ok = False
    m = _SIGNUP_RANGE.search(html)
    if m:
        try:
            r.signup_start = date(int(m[1]), int(m[2]), int(m[3]))
            r.signup_deadline = date(int(m[4]), int(m[5]), int(m[6]))
            ok = True
        except ValueError:
            pass
    om = _ORGANIZER.search(html)
    if om:
        org = html_lib.unescape(re.sub(r"<[^>]+>", "", om.group(1))).strip()
        if org:
            r.organizer = org
            ok = True
    vm = _VENUE.search(html)
    if vm:
        venue = html_lib.unescape(vm.group(1)).strip()
        if venue:
            r.venue = venue
            ok = True
    um = _OFFICIAL.search(html)
    if um:
        r.official_url = html_lib.unescape(um.group(1)).strip()
        ok = True
    return ok


def enrich_signup_dates(
    races: list[Race], workers: int = 8, today: date | None = None
) -> None:
    """多線程補抓詳情頁的報名開始~截止日(只處理運動筆記來源的場次)。
    成功抓取者 detail_checked 設為 today。"""
    targets = [r for r in races if "running.biji.co" in r.url]
    if not targets:
        return
    today = today or taipei_today()

    def work(r: Race) -> None:
        if _fetch_detail(r):
            r.detail_checked = today

    with ThreadPoolExecutor(max_workers=workers) as ex:
        list(ex.map(work, targets))


def select_detail_targets(
    races: list[Race],
    cache: dict,
    today: date,
    cap: int = DETAIL_CAP,
    refresh_days: int = REFRESH_DAYS,
) -> list[Race]:
    """挑本次要抓詳情頁的場次:從未檢查過(且未截止或無起點)者,或檢查過、
    未截止且超過 refresh_days 沒檢查者。無起點者優先,其次 detail_checked 最舊,最多 cap 場。"""
    picked: list[tuple[bool, date, Race]] = []
    for r in races:
        if is_overseas(r):
            continue  # 國外賽不進 App,運動筆記也不寫報名日,不必佔抓取名額
        c = cache.get(r.cid) or {}
        has_venue = bool(r.venue or c.get("venue"))
        checked = r.detail_checked
        if checked is None and c.get("detail_checked"):
            checked = date.fromisoformat(c["detail_checked"])
        deadline = r.signup_deadline
        if deadline is None and c.get("deadline"):
            deadline = date.fromisoformat(c["deadline"])
        is_open = r.start >= today and (deadline is None or deadline >= today)
        if checked is None:
            # 從未成功抓過詳情:快取的報名日只來自列表頁、可能過時,比賽還沒到就抓;已辦完且有起點者沿用快取
            if has_venue and r.start < today:
                continue
        elif not is_open or (today - checked).days < (
            refresh_days if deadline else max(refresh_days, UNANNOUNCED_REFRESH_DAYS)
        ):
            continue  # 檢查過:已截止不再抓;有截止日者每 refresh_days 天、沒有者每 3 天
        picked.append((has_venue, checked or date.min, r))
    picked.sort(key=lambda t: (t[0], t[1]))  # sorted 為穩定排序
    return [r for _, _, r in picked[:cap]]


def load_enrich_cache(path: str = "docs/races.json") -> dict:
    """讀上次的 races.json 當詳情快取,沿用已抓過的報名日/主辦/起點,
    避免每次重抓 167 場詳情(會觸發 Cloudflare 封鎖)。"""
    try:
        with open(path, encoding="utf-8") as f:
            return {d["cid"]: d for d in json.load(f)}
    except (FileNotFoundError, json.JSONDecodeError):
        return {}


def _apply_cache(r: Race, c: dict) -> None:
    if c.get("signup_start"):
        r.signup_start = date.fromisoformat(c["signup_start"])
    # 列表頁「MM-DD截止」是本次抓到的新資料，快取只在列表沒有截止日時補上(主辦延長報名時快取會是舊的)
    if c.get("deadline") and r.signup_deadline is None:
        r.signup_deadline = date.fromisoformat(c["deadline"])
    r.organizer = c.get("organizer") or r.organizer
    r.venue = c.get("venue") or r.venue
    if c.get("detail_checked"):
        r.detail_checked = date.fromisoformat(c["detail_checked"])
    r.official_url = c.get("official_url") or r.official_url


# ---------- 產生 ICS ----------

def _esc(text: str) -> str:
    return (
        text.replace("\\", "\\\\")
        .replace(";", "\\;")
        .replace(",", "\\,")
        .replace("\n", "\\n")
    )


def _fold(line: str) -> str:
    """ICS 規範:每行 <=75 octets,超過要折行。"""
    out = []
    raw = line.encode("utf-8")
    while len(raw) > 73:
        cut = 73
        # 不要切在多位元組字元中間
        while cut > 0 and (raw[cut] & 0xC0) == 0x80:
            cut -= 1
        out.append(raw[:cut].decode("utf-8"))
        raw = b" " + raw[cut:]
    out.append(raw.decode("utf-8"))
    return "\r\n".join(out)


def build_ics(races: list[Race]) -> str:
    lines = [
        "BEGIN:VCALENDAR",
        "VERSION:2.0",
        "PRODID:-//runner_app//biji//ZH-TW",
        "CALSCALE:GREGORIAN",
        "METHOD:PUBLISH",
        "X-WR-CALNAME:跑步賽事提醒",
        "X-WR-TIMEZONE:Asia/Taipei",
    ]
    for r in races:
        dist = " / ".join(r.distances) if r.distances else "—"
        desc_parts = [f"距離: {dist}", f"地點: {r.place or '—'}"]
        if r.signup_start:
            desc_parts.append(f"報名開始: {r.signup_start.strftime('%Y/%m/%d')}")
        if r.signup_deadline:
            desc_parts.append(f"報名截止: {r.signup_deadline.strftime('%Y/%m/%d')}")
        if r.signup_status and not r.signup_deadline:
            desc_parts.append(f"報名: {r.signup_status}")
        desc_parts.append(r.url)
        desc = "\\n".join(_esc(p) for p in desc_parts)

        # 賽事當天(全天事件)。r.end 來自 Google 行事曆連結,本身已是「不含」的結束日;
        # 手動賽事沒填 end 時 end == start,至少佔一天。
        race_end = max(r.end, r.start + timedelta(days=1))
        lines += [
            "BEGIN:VEVENT",
            f"UID:race-{r.cid}@runner_app",
            f"DTSTART;VALUE=DATE:{r.start.strftime('%Y%m%d')}",
            f"DTEND;VALUE=DATE:{race_end.strftime('%Y%m%d')}",
            f"SUMMARY:{_esc('🏃 ' + r.name)}",
            f"DESCRIPTION:{desc}",
        ]
        if r.place:
            lines.append(f"LOCATION:{_esc(r.place)}")
        lines += ["TRANSP:TRANSPARENT", "END:VEVENT"]

        # 報名截止提醒(全天 + 截止前 N 天 alarm)
        if r.signup_deadline:
            dl = r.signup_deadline
            lines += [
                "BEGIN:VEVENT",
                f"UID:signup-{r.cid}@runner_app",
                f"DTSTART;VALUE=DATE:{dl.strftime('%Y%m%d')}",
                f"DTEND;VALUE=DATE:{(dl + timedelta(days=1)).strftime('%Y%m%d')}",
                f"SUMMARY:{_esc('⏰ 報名截止: ' + r.name)}",
                f"DESCRIPTION:{desc}",
                "TRANSP:TRANSPARENT",
                "BEGIN:VALARM",
                "ACTION:DISPLAY",
                f"DESCRIPTION:{_esc('報名即將截止: ' + r.name)}",
                f"TRIGGER:-P{SIGNUP_REMIND_DAYS}D",
                "END:VALARM",
                "END:VEVENT",
            ]
    lines.append("END:VCALENDAR")
    return "\r\n".join(_fold(ln) for ln in lines) + "\r\n"


def load_manual_races(path: str = "manual_races.json") -> list[Race]:
    """手動加入運動筆記沒有的賽事(例如日本富士山馬拉松)。
    格式見 manual_races.json:每筆含 name/start/end/place/distances/deadline/status/url。"""
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except FileNotFoundError:
        return []
    out: list[Race] = []
    for d in data:
        dl = d.get("deadline")
        ss = d.get("signup_start")
        out.append(
            Race(
                cid=str(d["cid"]),
                name=d["name"],
                start=date.fromisoformat(d["start"]),
                end=date.fromisoformat(d.get("end") or d["start"]),
                place=d.get("place", ""),
                distances=d.get("distances", []),
                signup_start=date.fromisoformat(ss) if ss else None,
                signup_deadline=date.fromisoformat(dl) if dl else None,
                signup_status=d.get("status", ""),
                venue=d.get("venue", ""),
                url=d.get("url", ""),
            )
        )
    return out


def merge_manual_races(
    scraped: list[Race], manual: list[Race], prev_count: int
) -> tuple[list[Race], list[str], list[str]]:
    """合併手動賽事。手動資料是人工編輯的,缺欄位(例如沒填 url)的列會讓 App 整包解碼失敗,
    所以壞列先剔除並回報;合併後再跑一次 sanity_check。
    回傳 (合併結果, 合併後的問題清單, 被剔除列的說明)。"""
    kept: list[Race] = []
    dropped: list[str] = []
    for r in manual:
        bad = sanity_check([r], prev_count=0)
        if bad:
            dropped.extend(bad)
        else:
            kept.append(r)
    merged = scraped + kept
    return merged, sanity_check(merged, prev_count=prev_count), dropped


def load_overrides(path: str = "overrides.json") -> dict:
    """手動校正表:{cid: {欄位: 值}}。底線開頭的鍵是註解。檔案不存在就是空的。"""
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except FileNotFoundError:
        return {}
    return {k: v for k, v in data.items() if not k.startswith("_") and isinstance(v, dict)}


_OVERRIDE_DATE_FIELDS = {"signup_start": "signup_start", "deadline": "signup_deadline"}
_OVERRIDE_TEXT_FIELDS = {"status": "signup_status", "official_url": "official_url"}


def apply_overrides(races: list[Race], overrides: dict) -> int:
    """運動筆記與主辦單位說法不一時,用人工查證的值蓋過爬蟲結果。
    只改有寫的欄位;日期寫 null 代表清空。某列日期格式錯就整列略過並印警告。回傳套用場數。"""
    by_cid = {r.cid: r for r in races}
    n = 0
    for cid, fields in overrides.items():
        r = by_cid.get(cid)
        if r is None:
            continue
        try:
            dates = {
                attr: (date.fromisoformat(fields[key]) if fields[key] else None)
                for key, attr in _OVERRIDE_DATE_FIELDS.items() if key in fields
            }
        except (TypeError, ValueError):
            print(f"⚠️ 手動校正 {cid} 日期格式錯(要 YYYY-MM-DD),略過", file=sys.stderr)
            continue
        for attr, value in dates.items():
            setattr(r, attr, value)
        for key, attr in _OVERRIDE_TEXT_FIELDS.items():
            if key in fields:
                setattr(r, attr, fields[key] or "")
        n += 1
    return n


def load_course_info(path: str = "course_info.json") -> list[dict]:
    """手動策展的大型賽事賽道資訊(地形/爬升/難度/官方路線),依名稱關鍵字 match。"""
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (FileNotFoundError, json.JSONDecodeError):
        return []


def attach_course_info(races: list[Race], infos: list[dict]) -> int:
    n = 0
    for r in races:
        for ci in infos:
            if ci.get("match") and ci["match"] in r.name:
                r.course = {k: v for k, v in ci.items() if k != "match"}
                n += 1
                break
    return n


def races_to_json(races: list[Race]) -> str:
    """全部賽事 → JSON,給靜態網頁讀取(瀏覽/勾選用)。"""
    data = [
        {
            "cid": r.cid,
            "name": r.name,
            "start": r.start.isoformat(),
            "end": r.end.isoformat(),
            "place": r.place,
            "distances": r.distances,
            "signup_start": r.signup_start.isoformat() if r.signup_start else None,
            "deadline": r.signup_deadline.isoformat() if r.signup_deadline else None,
            "status": r.signup_status,
            "organizer": r.organizer,
            "venue": r.venue,
            "course": r.course,
            "url": r.url,
            "detail_checked": r.detail_checked.isoformat() if r.detail_checked else None,
            "official_url": r.official_url or None,
        }
        for r in sorted(races, key=lambda x: x.start)
    ]
    return json.dumps(data, ensure_ascii=False, indent=0)


# ---------- 主程式 ----------

def load_watchlist(path: str) -> list[tuple[str, str]]:
    """讀 watchlist.txt。每行一個關鍵字(子字串比對),或 cid:12345 精確比對。
    # 開頭與空行忽略。回傳 [(kind, value), ...],kind 為 'cid' 或 'kw'。"""
    terms: list[tuple[str, str]] = []
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                s = line.strip()
                if not s or s.startswith("#"):
                    continue
                if s.lower().startswith("cid:"):
                    terms.append(("cid", s[4:].strip()))
                else:
                    terms.append(("kw", s.casefold()))
    except FileNotFoundError:
        return []
    return terms


def filter_by_watchlist(
    races: list[Race], terms: list[tuple[str, str]]
) -> tuple[list[Race], list[str]]:
    """只留下符合 watchlist 任一關鍵字的賽事。回傳 (篩選後賽事, 0 命中的關鍵字)。"""
    kept: list[Race] = []
    hits = {t: 0 for t in terms}
    for r in races:
        name_cf = r.name.casefold()
        matched = False
        for t in terms:
            kind, val = t
            if (kind == "cid" and r.cid == val) or (
                kind == "kw" and val in name_cf
            ):
                hits[t] += 1
                matched = True
        if matched:
            kept.append(r)
    unmatched = [val for (kind, val), n in hits.items() if n == 0]
    return kept, unmatched


def is_taiwan(r: Race) -> bool:
    tw = ("台", "臺", "新北", "桃園", "高雄", "台中", "台南", "新竹",
          "基隆", "宜蘭", "花蓮", "台東", "臺東", "屏東", "南投",
          "嘉義", "雲林", "彰化", "苗栗", "金門", "澎湖", "馬祖", "連江")
    return any(k in r.place for k in tw)


def is_overseas(r: Race) -> bool:
    """有地點且不是台灣。地點空白視為不明,保留。"""
    return bool(r.place) and not is_taiwan(r)


def races_for_app(races: list[Race]) -> list[Race]:
    """App 與網頁只收台灣賽事:國外賽多為抽籤制,運動筆記也不寫報名日,
    放進來只會顯示成「報名日未公布」誤導使用者。個人 .ics 不受影響。"""
    return [r for r in races if not is_overseas(r)]


def generate_one(
    all_races: list[Race], watchlist_path: str, out_path: str, taiwan: bool
) -> None:
    """依單一 watchlist 篩選 all_races,寫出一個 .ics。"""
    label = os.path.basename(out_path)
    terms = load_watchlist(watchlist_path)
    races = all_races
    if terms:
        races, unmatched = filter_by_watchlist(races, terms)
        msg = f"[{label}] watchlist {len(terms)} 條 → {len(races)} 場"
        if unmatched:
            msg += "(沒對到: " + ", ".join(unmatched) + ")"
        print(msg, file=sys.stderr)
    else:
        print(f"[{label}] 無關鍵字 → 收錄全部 {len(races)} 場", file=sys.stderr)
    if taiwan:
        races = [r for r in races if is_taiwan(r)]
    with_deadline = sum(1 for r in races if r.signup_deadline)
    with open(out_path, "w", encoding="utf-8") as f:
        f.write(build_ics(races))
    print(
        f"[{label}] 已寫出({len(races)} 場,{with_deadline} 場有報名截止提醒)",
        file=sys.stderr,
    )


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="跑步賽事提醒 → .ics")
    ap.add_argument("--taiwan", action="store_true", help="只要台灣賽事")
    ap.add_argument(
        "--watchlist",
        default="watchlist.txt",
        help="單一追蹤清單檔(預設 watchlist.txt)",
    )
    ap.add_argument(
        "--all", action="store_true", help="忽略 watchlist,收錄全部賽事"
    )
    ap.add_argument("--out", default="races.ics", help="單檔模式輸出檔名")
    ap.add_argument("--url", default=SOURCE_URL, help="來源頁(預設運動筆記賽事頁)")
    ap.add_argument(
        "--batch",
        action="store_true",
        help="多清單模式:掃 watchlists/*.txt,各產生一個同名 .ics(只抓一次)",
    )
    ap.add_argument(
        "--web",
        action="store_true",
        help="只產生 docs/races.json(給靜態網頁瀏覽/勾選用)",
    )
    ap.add_argument(
        "--fast",
        action="store_true",
        help="跳過詳情頁補抓(不取報名開始日,僅供快速測試)",
    )
    args = ap.parse_args(argv)

    print(f"抓取: {args.url}", file=sys.stderr)
    all_races = parse(fetch(args.url))
    print(f"解析到 {len(all_races)} 場賽事", file=sys.stderr)

    # 健康守門:正常有 100+ 場,若遠低於門檻多半是來源改版/被擋,
    # 中止並回傳錯誤(讓 GitHub Action 變紅、自動寄失敗通知),避免用空資料覆蓋好檔案
    if len(all_races) < 20:
        print(
            f"❌ 只解析到 {len(all_races)} 場,遠低於預期(>=20)— 運動筆記可能改版或被擋。"
            "中止,不覆蓋現有 races.json/ics。",
            file=sys.stderr,
        )
        return 1

    cache = load_enrich_cache()
    problems = sanity_check(all_races, prev_count=len(cache))
    if problems:
        print("❌ 健康檢查失敗,中止,不覆蓋現有 races.json/ics:", file=sys.stderr)
        for p in problems[:20]:
            print(f"  - {p}", file=sys.stderr)
        return 1

    if not args.fast:
        for r in all_races:
            c = cache.get(r.cid)
            if c:
                _apply_cache(r, c)
        batch = select_detail_targets(all_races, cache, taipei_today())
        print(
            f"詳情:沿用快取 {len(all_races) - len(batch)} 場,本次補抓/重抓 {len(batch)} 場"
            "(增量,避免被擋)",
            file=sys.stderr,
        )
        enrich_signup_dates(batch, workers=5, today=taipei_today())

    manual = load_manual_races()
    if manual:
        all_races, problems, dropped = merge_manual_races(
            all_races, manual, prev_count=len(cache)
        )
        for d in dropped:
            print(f"⚠️ 手動賽事已略過: {d}", file=sys.stderr)
        if problems:
            print("❌ 合併手動賽事後健康檢查失敗,中止:", file=sys.stderr)
            for p in problems[:20]:
                print(f"  - {p}", file=sys.stderr)
            return 1
        print(f"加入手動賽事 {len(manual) - len(dropped)} 場", file=sys.stderr)

    n_course = attach_course_info(all_races, load_course_info())
    if n_course:
        print(f"套用賽道資訊 {n_course} 場", file=sys.stderr)

    # 最後套用:人工查證的值要蓋過爬蟲與快取
    n_override = apply_overrides(all_races, load_overrides())
    if n_override:
        print(f"套用手動校正 {n_override} 場", file=sys.stderr)

    # 給靜態網頁用的全賽事資料(瀏覽→勾選→前端自己生成 .ics)
    if args.batch or args.web:
        os.makedirs("docs", exist_ok=True)
        app_races = races_for_app(all_races)
        with open("docs/races.json", "w", encoding="utf-8") as f:
            f.write(races_to_json(app_races))
        print(
            f"已寫出 docs/races.json({len(app_races)} 場,略過國外 {len(all_races) - len(app_races)} 場)",
            file=sys.stderr,
        )
        if args.web:
            return 0

    # 多清單模式:你自己 watchlist.txt → races.ics,每位朋友 watchlists/<name>.txt → <name>.ics
    if args.batch or os.path.isdir("watchlists"):
        jobs: list[tuple[str, str]] = []
        if os.path.isfile("watchlist.txt"):
            jobs.append(("watchlist.txt", "races.ics"))
        for wl in sorted(glob.glob(os.path.join("watchlists", "*.txt"))):
            name = os.path.splitext(os.path.basename(wl))[0]
            if name.startswith("_"):  # _ 開頭是範本,跳過
                continue
            jobs.append((wl, f"{name}.ics"))
        if not jobs:
            print("沒有任何清單檔(watchlist.txt 或 watchlists/*.txt)", file=sys.stderr)
            return 1
        for wl, out in jobs:
            generate_one(all_races, wl, out, args.taiwan)
        return 0

    # 單檔模式
    if args.all:
        generate_one(all_races, os.devnull, args.out, args.taiwan)
    else:
        generate_one(all_races, args.watchlist, args.out, args.taiwan)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
