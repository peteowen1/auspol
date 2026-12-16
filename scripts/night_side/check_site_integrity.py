"""Pre-upload & live post-election integrity gate for auspol election bundles.

Designed after the Vic 2026 post-election staleness audit so NSW 2027 (and future
elections) cannot ship split-brain sidecar files, stale provisional banners,
winner disagreements, or hardcoded month typos.

Usage:
  python scripts/night_side/check_site_integrity.py --election vic2026 --live
  python scripts/night_side/check_site_integrity.py --election nsw2027 --base-url https://data.inthegame.blog/
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import re
import sys
import urllib.request
from typing import Any

MONTH_ABBR = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]


def norm_seat(name: str) -> str:
    return re.sub(r"[^a-z]", "", str(name or "").lower())


def parse_stamp(stamp: str | None, *, default_tz: dt.tzinfo | None = None) -> dt.datetime | None:
    if not stamp:
        return None
    s = str(stamp).strip()
    m = re.match(r"^(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})$", s)
    if m:
        naive = dt.datetime(*[int(x) for x in m.groups()])
        return naive.replace(tzinfo=default_tz) if default_tz else naive
    try:
        parsed = dt.datetime.fromisoformat(re.sub(r"([+-]\d\d)(\d\d)$", r"\1:\2", s))
        if parsed.tzinfo is not None and default_tz is not None:
            return parsed.astimezone(default_tz)
        if parsed.tzinfo is None and default_tz is not None:
            return parsed.replace(tzinfo=default_tz)
        return parsed.replace(tzinfo=None)
    except Exception:
        return None


def fetch_json(url: str, timeout: int = 20) -> dict[str, Any]:
    sep = "&" if "?" in url else "?"
    bust_url = f"{url}{sep}t={int(dt.datetime.now(dt.timezone.utc).timestamp())}"
    req = urllib.request.Request(
        bust_url,
        headers={"User-Agent": "auspol-integrity-gate/1.0", "Cache-Control": "no-cache"},
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def check_bundle(
    docs: dict[str, dict[str, Any]],
    *,
    max_lag_hours: float = 24.0,
) -> list[str]:
    """Validate an election's full JSON bundle. Returns a list of failure messages (empty = PASS)."""
    errors: list[str] = []

    main = docs.get("night")
    if not main or not isinstance(main.get("seats"), list) or not main["seats"]:
        return ["MISSING/INVALID main night/<election>.json"]

    night_meta = main.get("night") or {}
    is_final = bool(night_meta.get("final") is True or night_meta.get("status") == "final")
    main_stamp = str(night_meta.get("snapshot_stamp") or night_meta.get("snapshot") or "")
    # Infer election timezone from main.built_at when tz-aware (e.g. +1100 AEDT).
    main_built_raw = str(main.get("built_at") or "")
    tz_m = re.search(r"([+-])(\d\d):?(\d\d)$", main_built_raw)
    if tz_m:
        sign = 1 if tz_m.group(1) == "+" else -1
        default_tz: dt.tzinfo = dt.timezone(sign * dt.timedelta(hours=int(tz_m.group(2)), minutes=int(tz_m.group(3))))
    else:
        default_tz = dt.timezone.utc

    main_dt = parse_stamp(main_stamp, default_tz=default_tz) or parse_stamp(main.get("built_at"), default_tz=default_tz)

    # 1. Stamp coherence across all present sidecars
    stamp_keys = [
        ("raw", lambda d: d.get("snapshot_stamp") or d.get("built_at")),
        ("booths", lambda d: d.get("snapshot_stamp") or d.get("built_at")),
        ("final_three", lambda d: d.get("snapshot_stamp") or d.get("built_at")),
        ("ws_seats", lambda d: d.get("counted_as_at") or d.get("built_at")),
        ("ws_story", lambda d: d.get("counted_as_at") or d.get("built_at")),
        ("ws_video", lambda d: d.get("counted_as_at") or d.get("built_at")),
        ("ws_draw", lambda d: d.get("snapshot") or d.get("counted_as_at") or d.get("built_at")),
        ("ws_vote_flows", lambda d: d.get("snapshot") or d.get("built_at")),
    ]
    for key, getter in stamp_keys:
        d = docs.get(key)
        if not d:
            continue
        st = getter(d)
        sdt = parse_stamp(st, default_tz=default_tz)
        if main_dt and sdt:
            lag_h = (main_dt - sdt).total_seconds() / 3600.0
            if lag_h > max_lag_hours:
                errors.append(
                    f"STALE sidecar '{key}': stamp={st!r} lags main={main_stamp!r} by {lag_h:.1f}h (> {max_lag_hours}h)"
                )

    # 1b. Upper-house live forecast freshness vs raw upper-house count (while not yet final)
    raw_uh = docs.get("raw_upper")
    uh_live = docs.get("upper_live")
    if raw_uh and uh_live and raw_uh.get("final") is not True:
        uh_raw_st = raw_uh.get("snapshot_stamp") or raw_uh.get("built_at")
        uh_live_st = uh_live.get("built_at")
        uh_raw_dt = parse_stamp(uh_raw_st, default_tz=default_tz)
        uh_live_dt = parse_stamp(uh_live_st, default_tz=default_tz)
        if uh_raw_dt and uh_live_dt:
            uh_lag_h = (uh_raw_dt - uh_live_dt).total_seconds() / 3600.0
            if uh_lag_h > max_lag_hours:
                errors.append(
                    f"STALE sidecar 'upper_live': built_at={uh_live_st!r} lags raw_upper={uh_raw_st!r} by {uh_lag_h:.1f}h (> {max_lag_hours}h)"
                )

    # 2. Final-state consistency checks
    if is_final:
        for s in main["seats"]:
            p = float(s.get("favourite_prob", s["parties"][0]["win_prob"]))
            if p < 0.999:
                errors.append(f"FINAL seat {s['seat']!r} has favourite_prob={p} (< 1.0)")
        for key in ("ws_seats", "ws_story", "ws_video", "ws_draw"):
            d = docs.get(key)
            if d and d.get("provisional") is not False:
                errors.append(f"FINAL mismatch: '{key}' has provisional={d.get('provisional')!r} (expected False)")
        f3 = docs.get("final_three")
        if f3 and isinstance(f3.get("seats"), dict) and len(f3["seats"]) > 0:
            errors.append(
                f"FINAL contradiction risk: final-three still contains {len(f3['seats'])} speculative seats when night.final=True"
            )

    # 3. Winner agreement across night, tcp-totals, and what-swung-seats
    main_winners = {norm_seat(s["seat"]): (s["seat"], s["parties"][0]["party"]) for s in main["seats"]}

    tcp = docs.get("tcp_totals")
    if tcp and isinstance(tcp.get("seats"), dict):
        if is_final and len(tcp["seats"]) != len(main["seats"]):
            errors.append(f"FINAL tcp-totals has {len(tcp['seats'])} seats vs {len(main['seats'])} in night")
        for sname, pair in tcp["seats"].items():
            if not isinstance(pair, list) or len(pair) != 2:
                continue
            lead = sorted(pair, key=lambda x: -float(x.get("pct") or 0))[0]
            k = norm_seat(sname)
            if k in main_winners and is_final:
                orig, mw = main_winners[k]
                if lead.get("party_class") != mw:
                    errors.append(f"WINNER disagreement in {orig}: night={mw} vs tcp-totals={lead.get('party_class')}")

    ws_seats = docs.get("ws_seats")
    if ws_seats and isinstance(ws_seats.get("rows"), list):
        for r in ws_seats["rows"]:
            k = norm_seat(r.get("district", ""))
            if k in main_winners:
                orig, mw = main_winners[k]
                if r.get("model_favourite") != mw:
                    errors.append(f"WINNER disagreement in {orig}: night={mw} vs what-swung-seats={r.get('model_favourite')}")

    # 4. Contradiction check: final-three must not contradict a >=99% favourite on live night
    f3 = docs.get("final_three")
    if f3 and isinstance(f3.get("seats"), dict) and not is_final:
        for sname, entry in f3["seats"].items():
            k = norm_seat(sname)
            if k not in main_winners:
                continue
            s_obj = next(s for s in main["seats"] if norm_seat(s["seat"]) == k)
            fav_p = float(s_obj["parties"][0]["win_prob"])
            fav_cls = s_obj["parties"][0]["party"]
            if fav_p >= 0.99:
                st3 = (entry.get("stages") or {}).get("3") or []
                if st3:
                    top3 = st3[0]
                    in_top3 = any(p.get("party") == fav_cls for p in top3.get("parties") or [])
                    if not in_top3 and float(top3.get("p") or 0) >= 0.5:
                        errors.append(
                            f"CONTRADICTION in {sname}: night has {fav_cls} at {fav_p:.1%}, but final-three top-3 excludes {fav_cls}"
                        )

    # 5. Hardcoded month drift check (e.g. '16 Nov' on a '20261216' stamp)
    if main_dt:
        expected_mon = MONTH_ABBR[main_dt.month - 1]
        other_mons = [m for m in MONTH_ABBR if m != expected_mon]
        vid = docs.get("ws_video")
        if vid and vid.get("clock"):
            clk = str(vid["clock"])
            if expected_mon not in clk and any(re.search(rf"\b{m}\b", clk) for m in other_mons):
                errors.append(f"HARDCODED MONTH DRIFT in ws_video.clock={clk!r} (expected {expected_mon})")

    return errors


def load_live_bundle(election: str, base_url: str) -> dict[str, dict[str, Any]]:
    base = base_url.rstrip("/") + "/"
    keys = {
        "night": f"auspol/night/{election}.json",
        "raw": f"auspol/night/raw-{election}.json",
        "tcp_totals": f"auspol/night/tcp-totals-{election}.json",
        "booths": f"auspol/night/booths-{election}.json",
        "final_three": f"auspol/night/final-three-{election}.json",
        "raw_upper": f"auspol/night/raw-upper-house-{election}.json",
        "upper_live": f"auspol/night/upper-house-forecast-live-{election}.json",
        "ws_seats": f"auspol/what-swung/{election}-seats.json",
        "ws_story": f"auspol/what-swung/{election}-story.json",
        "ws_video": "auspol/what-swung/video/video.json",
        "ws_draw": "auspol/what-swung/draw/draw-data.json",
        "ws_vote_flows": f"auspol/what-swung/vote-flows-{election}.json",
    }
    docs: dict[str, dict[str, Any]] = {}
    for k, rel in keys.items():
        try:
            docs[k] = fetch_json(base + rel)
        except Exception as exc:
            if k == "night":
                raise RuntimeError(f"Failed to fetch required {rel}: {exc}") from exc
    return docs


def main() -> int:
    ap = argparse.ArgumentParser(description="Pre-upload & live integrity gate for auspol election bundles.")
    ap.add_argument("--election", required=True, help="Election slug, e.g. vic2026 or nsw2027")
    ap.add_argument("--base-url", default="https://data.inthegame.blog/", help="R2 public base URL")
    ap.add_argument("--max-lag-hours", type=float, default=24.0, help="Max allowed sidecar lag behind main night JSON")
    ap.add_argument("--live", action="store_true", help="Fetch and validate live R2 bundle")
    args = ap.parse_args()

    if not args.live:
        ap.error("Specify --live to validate live R2 bundle")

    docs = load_live_bundle(args.election, args.base_url)
    errs = check_bundle(docs, max_lag_hours=args.max_lag_hours)
    st = (docs["night"].get("night") or {}).get("snapshot_stamp")
    fin = bool((docs["night"].get("night") or {}).get("final"))
    if errs:
        print(f"INTEGRITY GATE FAIL ({args.election}, stamp={st}, final={fin}, checked={len(docs)} files):")
        for e in errs:
            print(f"  - {e}")
        return 1
    print(f"INTEGRITY GATE PASS ({args.election}, stamp={st}, final={fin}, checked={len(docs)} files, 0 errors)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
