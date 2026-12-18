#!/usr/bin/env python
"""Fetch strictly pre-election (< polling_day) ABC Election Guide seat pages and extract
Independent (IND) candidate bios, campaign URLs, and pre-election seat overviews.

Leakage guardrails (hard non-bypassable checks):
- Historical elections: fetched strictly from Wayback Machine CDX with `to = polling_day - 1d 12:00 UTC`.
  Asserts `served_ts == capture_ts`, `served_ts[:8] < polling_day`, and `memento_ts[:8] < polling_day`.
- Live upcoming election (`nsw2027`, polling day 2027-03-13): fetched live from abc.net.au ONLY
  when today's UTC date is strictly `< 2027-03-13`; stops with SystemExit on/after polling day.

Outputs:
- external/reference/compass/abc_ind_bios_pre.csv  (resumable across all elections)
- Cache under external/reference/successors/abc-guide-raw/_cache/
"""
from __future__ import annotations

import argparse
import concurrent.futures
import csv
import datetime
import json
import os
import re
import sys
import time
from pathlib import Path
from bs4 import BeautifulSoup

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))
import fetch_abc_guide_snapshots as fabc

ROOT = SCRIPT_DIR.parent
CAND_PATH = ROOT / "output" / "candidacies.csv"
OUT_CSV = ROOT / "external" / "reference" / "compass" / "abc_ind_bios_pre.csv"

# Add qld2024 and nsw2027 to ABC guide directory map
fabc.DIRS.setdefault("qld2024", ["abc.net.au/news/elections/qld/2024/guide"])
fabc.DIRS.setdefault("nsw2027", ["abc.net.au/news/elections/nsw/2027/guide"])
# Every past election MUST come strictly from Wayback < polling_day
fabc.LIVE_ELECTIONS = set()

ELECTION_DATES = {
    "fed2019": "2019-05-18",
    "nsw2019": "2019-03-23",
    "qld2020": "2020-10-31",
    "wa2021":  "2021-03-13",
    "sa2022":  "2022-03-19",
    "fed2022": "2022-05-21",
    "vic2022": "2022-11-26",
    "nsw2023": "2023-03-25",
    "qld2024": "2024-10-26",
    "wa2025":  "2025-03-08",
    "fed2025": "2025-05-03",
    "sa2026":  "2026-03-21",
    "vic2026": "2026-11-28",
    "nsw2027": "2027-03-13",
}

# Fast seat-code filter: avoid scanning 88-150 unrelated Wayback pages when a seat has no archive
_orig_guess = fabc.guess_order


def _fast_guess(seat: str, codes: list[str]) -> list[str]:
    ordered = _orig_guess(seat, codes)
    first_ch = re.sub(r"[^a-z]", "", seat.lower())[:1]
    words = [re.sub(r"[^a-z]", "", w) for w in seat.lower().replace("-", " ").split() if w]
    starts = {first_ch} | {w[:1] for w in words if w}
    return [c for c in ordered if c[:1] in starts][:8]


fabc.guess_order = _fast_guess


def extract_seat_intro(html: bytes) -> str:
    soup = BeautifulSoup(html, "lxml")
    for t in soup(["script", "style", "nav", "header", "footer", "noscript", "iframe", "svg"]):
        t.decompose()
    for b in soup.select("div.eg-electorate-bio"):
        b.decompose()
    paras = []
    for p in soup.find_all("p"):
        tx = fabc.clean(p.get_text(" ", strip=True))
        if len(tx) >= 60 and not re.search(r"abc news|cookie|privacy|javascript|copyright", tx, re.I):
            paras.append(tx)
        if sum(len(x) for x in paras) > 1400:
            break
    return " ".join(paras)[:1500]


def extract_cand_url_and_bio(html: bytes, cand: str) -> tuple[bool, bool, str, str]:
    found, onl, text = fabc.extract_bio(html, cand)
    sn, given = fabc.surname_tokens(cand)
    srx = fabc.surname_rx(sn)
    soup = BeautifulSoup(html, "lxml")
    camp_url = ""
    for bl in soup.select("div.eg-electorate-bio"):
        h3 = bl.find("h3")
        nm = fabc.clean(h3.get_text(" ", strip=True)) if h3 else ""
        if srx.search(nm):
            for a in bl.find_all("a", href=True):
                href = a["href"].strip()
                if href.startswith("http") and "abc.net.au" not in href.lower() and "web.archive.org" not in href.lower():
                    camp_url = href
                    break
            if camp_url:
                break
    return found, onl, text, camp_url


def fetch_live_guide_page(election: str, seat: str, pdate: str) -> tuple[dict | None, str]:
    """Fetch a live pre-election ABC guide page for an upcoming election (e.g. nsw2027)."""
    today = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d")
    if today >= pdate.replace("-", ""):
        raise SystemExit(f"LEAKAGE GUARD: refusing live ABC fetch for {election} on/after polling day {pdate}")
    reg = re.sub(r"\d+$", "", election)
    yr = re.sub(r"^[a-z]+", "", election)
    base = f"https://www.abc.net.au/news/elections/{reg}/{yr}/guide/"
    idx_cache = Path(fabc.CACHE) / f"live_index_{election}.json"
    if idx_cache.exists() and (time.time() - idx_cache.stat().st_mtime) < 21600:
        codes = json.loads(idx_cache.read_text(encoding="utf-8"))
    else:
        st, b = fabc.live_get(base + "electorates")
        if st != 200:
            return None, f"guide_not_published_yet_http_{st}"
        codes = sorted(set(re.findall(rf"/{reg}/{yr}/guide/([a-z]{{4}})\b", b.decode("utf-8", "replace"))))
        if not codes:
            return None, "guide_not_published_yet"
        idx_cache.write_text(json.dumps(codes), encoding="utf-8")
    rx = fabc.seat_regex(seat)
    for c in _fast_guess(seat, codes):
        pf = Path(fabc.CACHE) / f"live_{election}_{c}.html"
        if pf.exists() and (time.time() - pf.stat().st_mtime) < 21600:
            b = pf.read_bytes()
            fetched = (pf.with_suffix(".ts")).read_text(encoding="utf-8").strip()
        else:
            st, b = fabc.live_get(base + c)
            if st != 200 or not fabc.complete_html(b):
                continue
            fetched = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d%H%M%S")
            pf.write_bytes(b)
            pf.with_suffix(".ts").write_text(fetched, encoding="utf-8")
        if fetched[:8] >= pdate.replace("-", ""):
            raise SystemExit(f"LEAKAGE GUARD: live capture {fetched} >= {pdate}")
        t, h1 = fabc.page_heads(b)
        if rx.search(fabc.norm(h1)) or (not h1 and rx.search(fabc.norm(t))):
            return {"url": base + c, "capture_ts": fetched, "served_ts": fetched, "body": b, "bytes": len(b)}, c
    return None, "seat_not_found"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument(
        "--elections",
        default="fed2022,vic2022,nsw2023,wa2025,qld2024,fed2019",
        help="Comma-separated election codes to fetch (use nsw2027 with --live-upcoming)",
    )
    ap.add_argument("--live-upcoming", action="store_true", help="Allow live ABC fetch for upcoming elections (< polling_day)")
    ap.add_argument("--redo-missing", action="store_true", help="Retry previously failed/missing seats")
    ap.add_argument("--workers", type=int, default=3, help="Polite concurrent Wayback seat workers (default 3)")
    args = ap.parse_args()

    targets = [e.strip() for e in args.elections.split(",") if e.strip()]

    inds_by_el_seat: dict[tuple[str, str], list[dict]] = {}
    with CAND_PATH.open("r", encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            if r["party"] == "IND":
                inds_by_el_seat.setdefault((r["election"], r["seat"]), []).append(r)

    cols = [
        "election", "seat", "candidate", "polling_date", "status",
        "capture_ts", "served_ts", "found_bio", "on_page_list",
        "bio_chars", "has_campaign_url", "campaign_url", "bio_text", "seat_intro",
    ]

    rows_by_key: dict[tuple[str, str, str], dict] = {}
    if OUT_CSV.exists():
        with OUT_CSV.open("r", encoding="utf-8") as fh:
            for r in csv.DictReader(fh):
                rows_by_key[(r["election"], r["seat"], r["candidate"])] = r

    def save_csv() -> None:
        OUT_CSV.parent.mkdir(parents=True, exist_ok=True)
        tmp = OUT_CSV.with_suffix(".csv.tmp")
        with tmp.open("w", newline="", encoding="utf-8") as fh:
            w = csv.DictWriter(fh, cols)
            w.writeheader()
            for k in sorted(rows_by_key):
                w.writerow({c: rows_by_key[k].get(c, "") for c in cols})
        os.replace(tmp, OUT_CSV)

    today_iso = datetime.date.today().isoformat()

    for el in targets:
        pdate = ELECTION_DATES.get(el)
        if not pdate:
            print(f"[{el}] unknown election date, skipping", flush=True)
            continue
        is_upcoming = pdate > today_iso
        if is_upcoming and not args.live_upcoming:
            print(f"[{el}] upcoming election ({pdate}); pass --live-upcoming to fetch live ABC guide", flush=True)
            continue

        seats = sorted({st for (e, st) in inds_by_el_seat if e == el})
        print(f"\n=== [{el}] {len(seats)} seats with INDs (strictly < {pdate}, upcoming={is_upcoming}, workers={args.workers}) ===", flush=True)
        n_ok = 0
        n_bio = 0
        n_skip = 0

        todo_seats = []
        for seat in seats:
            cands = inds_by_el_seat[(el, seat)]
            existing = [rows_by_key.get((el, seat, c["name"])) for c in cands]
            if all(x is not None for x in existing):
                if all(x["status"] == "ok" for x in existing) or not args.redo_missing:
                    n_skip += 1
                    if all(x["status"] == "ok" for x in existing):
                        n_ok += 1
                    continue
            todo_seats.append(seat)

        if not todo_seats:
            print(f"  [{el}] all {len(seats)} seats already cached (ok={n_ok})", flush=True)
            continue

        # Pre-warm election Wayback CDX listing once on main thread before parallel seat fetches
        if not is_upcoming:
            for dpath in fabc.DIRS.get(el, []):
                try:
                    fabc.listing(el, dpath, pdate)
                except Exception as e:
                    print(f"  [{el}] listing pre-warm warning ({dpath}): {e}", flush=True)

        def fetch_one_seat(seat: str):
            try:
                if is_upcoming:
                    pg, code = fetch_live_guide_page(el, seat, pdate)
                else:
                    pg, code, _ = fabc.find_seat_page(el, seat, pdate)
                return seat, pg, code
            except Exception as e:
                return seat, None, f"error:{type(e).__name__}"

        w_n = 1 if is_upcoming else max(1, min(args.workers, 4))
        done_cnt = n_skip
        with concurrent.futures.ThreadPoolExecutor(max_workers=w_n) as ex:
            futs = [ex.submit(fetch_one_seat, s) for s in todo_seats]
            for fut in concurrent.futures.as_completed(futs):
                seat, pg, code = fut.result()
                done_cnt += 1
                cands = inds_by_el_seat[(el, seat)]
                if pg:
                    if is_upcoming:
                        if not (pg["capture_ts"][:8] < pdate.replace("-", "")):
                            raise SystemExit(f"LEAKAGE ASSERTION FAILED: {el} {seat}")
                    else:
                        if not fabc.before_polling(pg.get("served_ts"), pg.get("memento_ts"), pdate):
                            raise SystemExit(f"LEAKAGE ASSERTION FAILED: {el} {seat} served={pg.get('served_ts')} mem={pg.get('memento_ts')} >= {pdate}")
                        if pg.get("served_ts") != pg.get("capture_ts"):
                            raise SystemExit(f"TIMESTAMP MISMATCH: {el} {seat}")
                    html = pg["body"]
                    intro = extract_seat_intro(html)
                    n_ok += 1
                    for c in cands:
                        found, onl, btxt, curl = extract_cand_url_and_bio(html, c["name"])
                        if found:
                            n_bio += 1
                        rows_by_key[(el, seat, c["name"])] = {
                            "election": el, "seat": seat, "candidate": c["name"],
                            "polling_date": pdate, "status": "ok",
                            "capture_ts": pg["capture_ts"], "served_ts": pg["served_ts"],
                            "found_bio": int(found), "on_page_list": int(onl),
                            "bio_chars": len(btxt), "has_campaign_url": int(bool(curl)),
                            "campaign_url": curl, "bio_text": btxt[:1500], "seat_intro": intro,
                        }
                else:
                    for c in cands:
                        rows_by_key[(el, seat, c["name"])] = {
                            "election": el, "seat": seat, "candidate": c["name"],
                            "polling_date": pdate, "status": str(code),
                            "capture_ts": "", "served_ts": "",
                            "found_bio": 0, "on_page_list": 0,
                            "bio_chars": 0, "has_campaign_url": 0,
                            "campaign_url": "", "bio_text": "", "seat_intro": "",
                        }
                    if is_upcoming and str(code).startswith("guide_not_published"):
                        print(f"  [{el}] ABC live guide not published yet ({code}) -- stopping early cleanly.", flush=True)
                        for f2 in futs:
                            f2.cancel()
                        break

                if done_cnt % 10 == 0 or done_cnt == len(seats):
                    print(f"  [{el}] {done_cnt}/{len(seats)} seats processed (ok={n_ok}, skip={n_skip}, new_bios={n_bio})", flush=True)
                    save_csv()

        save_csv()

    print(f"\nDONE: {len(rows_by_key)} total rows in {OUT_CSV}", flush=True)


if __name__ == "__main__":
    main()
