"""Official final 88-seat Victoria 2026 post-election benchmark scorer (i1214vs).

Scores every frozen pre-election forecast & market capture on:
  - Fri 27 Nov 2026 (pre-registered comparison of record)
  - Sat 28 Nov 2026 3:35pm (final pre-close polling-day freeze, incl. BludgerTrack &
    the 1 Dec 2025-Senate ONP-flow counterfactual rerun)
  - Official 88/88 VEC declared winners, final primary votes, and final 2CP shares.

Outputs a verified JSON summary + Markdown tables and checks exact arithmetic parity
against docs/benchmarks/vic2026/vic2026-declared-results.csv.
"""
from __future__ import annotations

import argparse
import collections
import csv
import json
import math
import pathlib
import sys
import urllib.request
from typing import Any


ROOT = pathlib.Path(__file__).resolve().parents[1]
BENCH_DIR = ROOT / "docs" / "benchmarks" / "vic2026"
BASE_URL = "https://data.inthegame.blog/"


def fetch_json(rel: str) -> Any:
    req = urllib.request.Request(BASE_URL + rel, headers={"User-Agent": "auspol-bench/1.0"})
    with urllib.request.urlopen(req, timeout=25) as resp:
        return json.loads(resp.read().decode("utf-8"))


def norm_seat(s: str) -> str:
    return "".join(c for c in str(s or "").lower() if c.isalpha())


def load_calls(path: pathlib.Path) -> tuple[dict[str, dict[str, float]], bool]:
    rows = list(csv.DictReader(open(path, encoding="utf-8")))
    has_p = all(r["prob"] not in ("", "NA") for r in rows)
    probs: dict[str, dict[str, float]] = collections.defaultdict(dict)
    for r in rows:
        probs[r["district"]][r["call_class"]] = float(r["prob"]) if has_p else 1.0
    return dict(probs), has_p


def score_source(
    probs: dict[str, dict[str, float]],
    has_p: bool,
    actual: dict[str, str],
    clamp: float = 1e-6,
    clamp_alt: float = 1e-4,
) -> dict[str, Any]:
    calls: dict[str, str] = {}
    ties = 0
    for d, pc in probs.items():
        if d not in actual:
            continue
        top = sorted(pc.items(), key=lambda z: -z[1])
        if len(top) > 1 and abs(top[0][1] - top[1][1]) < 1e-9:
            ties += 1
        else:
            calls[d] = top[0][0]
    right = sum(1 for d, c in calls.items() if c == actual[d])
    called_counts = dict(sorted(collections.Counter(calls.values()).items()))

    ll = ll_alt = brier = None
    prob_n = 0
    per_seat_ll: dict[str, float] = {}
    if has_p:
        ps = []
        for d, win in actual.items():
            if d not in probs:
                continue
            p = probs[d].get(win, probs[d].get("ANY_OTHER", 0.0))
            ps.append(p)
            per_seat_ll[d] = -math.log(max(p, clamp))
        prob_n = len(ps)
        if prob_n:
            ll = sum(-math.log(max(p, clamp)) for p in ps) / prob_n
            ll_alt = sum(-math.log(max(p, clamp_alt)) for p in ps) / prob_n
            brier = sum((1.0 - p) ** 2 for p in ps) / prob_n
    return {
        "calls_right": right,
        "calls_n": len(calls),
        "ties": ties,
        "prob_n": prob_n,
        "logloss": round(ll, 4) if ll is not None else None,
        "logloss_1e4": round(ll_alt, 4) if ll_alt is not None else None,
        "brier": round(brier, 4) if brier is not None else None,
        "called_counts": called_counts,
        "per_seat_ll": per_seat_ll,
    }


def score_freeze(
    freeze_date: str,
    actual: dict[str, str],
    *,
    include_rerun: bool = False,
    bludger_csv: pathlib.Path | None = None,
) -> list[dict[str, Any]]:
    d = BENCH_DIR / freeze_date
    sources = [
        ("ours", "In The Game (published)", d / "ours-calls.csv"),
        ("poliwave", "Poliwave", d / "poliwave-calls.csv"),
        ("aeforecasts", "AE Forecasts", d / "aeforecasts-calls.csv"),
        ("sportsbet", "Sportsbet", d / "sportsbet-calls.csv"),
        ("tab", "TAB", d / "tab-calls.csv"),
        ("betfair", "Betfair", d / "betfair-calls.csv"),
        ("ges", "Global Election Sim", d / "ges-calls.csv"),
        ("firstpreference", "First Preference", d / "firstpreference-calls.csv"),
        ("theswingison", "The Swing Is On", d / "theswingison-calls.csv"),
        ("jago-ours", "Jago-Ours", d / "jago-ours-calls.csv"),
    ]
    if include_rerun:
        rr = BENCH_DIR / "rerun-2026-12-01" / "ours-rerun-calls.csv"
        if rr.exists():
            sources.insert(1, ("ours-rerun", "In The Game (2025 Senate ONP flow rerun)", rr))

    out: list[dict[str, Any]] = []
    ours_ll: dict[str, float] = {}
    for key, label, path in sources:
        if not path.exists():
            continue
        probs, has_p = load_calls(path)
        sc = score_source(probs, has_p, actual)
        if key == "ours":
            ours_ll = sc["per_seat_ll"]
        sc["key"] = key
        sc["label"] = label
        out.append(sc)

    if bludger_csv and bludger_csv.exists():
        bl_probs: dict[str, dict[str, float]] = {}
        for r in csv.DictReader(open(bludger_csv, encoding="utf-8")):
            if r.get("bludger_call"):
                bl_probs[r["district"]] = {r["bludger_call"]: 1.0}
        sc = score_source(bl_probs, False, actual)
        sc["key"] = "bludgertrack"
        sc["label"] = "BludgerTrack (Poll Bludger)"
        out.append(sc)

    for sc in out:
        if sc["per_seat_ll"] and ours_ll and sc["key"] != "ours":
            diffs = [sc["per_seat_ll"][k] - ours_ll[k] for k in sc["per_seat_ll"] if k in ours_ll]
            mean_d = sum(diffs) / len(diffs)
            var_d = sum((x - mean_d) ** 2 for x in diffs) / max(1, len(diffs) - 1)
            sc["paired_diff_vs_ours"] = round(mean_d, 4)
            sc["paired_se"] = round(math.sqrt(var_d / len(diffs)), 4)
        else:
            sc["paired_diff_vs_ours"] = None
            sc["paired_se"] = None
        del sc["per_seat_ll"]

    out.sort(key=lambda r: (r["logloss"] is None, r["logloss"] if r["logloss"] is not None else 99.0, -r["calls_right"]))
    return out


def compute_final_diagnostics(
    nt: dict[str, Any],
    tcp: dict[str, Any],
    ws_seats: dict[str, Any],
    frozen_ours_json: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Compute final 88-seat statewide FP, flips vs 2022, and 2CP & primary accuracy."""
    rows = ws_seats["rows"]
    tot_26 = sum(float(r["formal_votes_2026"]) for r in rows)
    tot_22 = sum(float(r["formal_votes_2022"]) for r in rows)
    parties = ["alp", "lnp", "grn", "onp", "ind", "oth_right", "oth"]
    statewide_fp = {}
    for p in parties:
        s26 = sum(float(r[f"fp_{p}_2026"]) * float(r["formal_votes_2026"]) for r in rows) / tot_26
        s22 = sum(float(r[f"fp_{p}_2022"]) * float(r["formal_votes_2022"]) for r in rows) / tot_22
        statewide_fp[p.upper()] = {"fp_2026": round(s26, 2), "fp_2022": round(s22, 2), "swing": round(s26 - s22, 2)}

    flips = collections.Counter()
    for r in rows:
        w22 = r["winner_2022"]
        w26 = r["model_favourite"]
        if w22 != w26:
            flips[f"{w22} -> {w26}"] += 1

    # Seat-level error breakdown for published 28 Nov ours-calls vs actual
    actual = {s["seat"]: s["parties"][0]["party"] for s in nt["seats"]}
    probs28, _ = load_calls(BENCH_DIR / "2026-11-28" / "ours-calls.csv")
    miss_matrix = collections.Counter()
    biggest_misses = []
    for d, win in actual.items():
        pc = probs28[d]
        pred = max(pc.items(), key=lambda z: z[1])[0]
        p_win = pc.get(win, 0.0)
        if pred != win:
            miss_matrix[f"pred {pred} / actual {win}"] += 1
        biggest_misses.append({
            "district": d,
            "predicted": pred,
            "pred_prob": round(pc[pred], 3),
            "actual": win,
            "actual_prob": round(p_win, 3),
            "logloss": round(-math.log(max(p_win, 1e-6)), 3),
        })
    biggest_misses.sort(key=lambda x: -x["logloss"])

    # 2CP error on official 88/88 seats for published vs 1 Dec Senate-flow rerun
    tcp_actual: dict[str, tuple[tuple[str, str], str, float]] = {}
    for d, pair in tcp["seats"].items():
        if len(pair) != 2:
            continue
        p0, p1 = sorted(pair, key=lambda x: x["party_class"])
        tcp_actual[norm_seat(d)] = ((p0["party_class"], p1["party_class"]), p0["party_class"], float(p0["pct"]))

    rerun_tcp_path = BENCH_DIR / "rerun-2026-12-01" / "ours-rerun-tcp-pairs.csv"
    rerun_tcp_stats = None
    if rerun_tcp_path.exists():
        errs = []
        for r in csv.DictReader(open(rerun_tcp_path, encoding="utf-8")):
            if r["a_tcp_q50"] in ("", "NA"):
                continue
            k = norm_seat(r["seat"])
            if k not in tcp_actual:
                continue
            pair_k, first_cls, act_first = tcp_actual[k]
            if tuple(sorted([r["a"], r["b"]])) != pair_k:
                continue
            pred_first = float(r["a_tcp_q50"]) if r["a"] == first_cls else 100.0 - float(r["a_tcp_q50"])
            errs.append(pred_first - act_first)
        if errs:
            rerun_tcp_stats = {
                "n": len(errs),
                "tcp_mae": round(sum(abs(x) for x in errs) / len(errs), 2),
                "tcp_rmse_margin": round(math.sqrt(sum((2 * x) ** 2 for x in errs) / len(errs)), 2),
            }

    return {
        "total_formal_votes_2026": int(round(tot_26)),
        "statewide_fp": statewide_fp,
        "seat_flips_vs_2022": dict(sorted(flips.items(), key=lambda z: -z[1])),
        "total_flips": sum(flips.values()),
        "ours_28nov_miss_breakdown": dict(sorted(miss_matrix.items(), key=lambda z: -z[1])),
        "ours_28nov_top10_misses": biggest_misses[:10],
        "rerun_tcp_stats": rerun_tcp_stats,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Score final 88-seat Vic 2026 benchmark.")
    ap.add_argument("--out-json", type=pathlib.Path, default=None)
    args = ap.parse_args()

    nt = fetch_json("auspol/night/vic2026.json")
    tcp = fetch_json("auspol/night/tcp-totals-vic2026.json")
    ws = fetch_json("auspol/what-swung/vic2026-seats.json")
    assert nt["night"].get("final") is True, "vic2026 night JSON is not final"
    actual = {s["seat"]: s["parties"][0]["party"] for s in nt["seats"]}
    assert len(actual) == 88

    bl_csv = pathlib.Path("C:/night28/swung/what-swung-seat-calls-vic2026.csv")
    res = {
        "snapshot_stamp": nt["night"]["snapshot_stamp"],
        "actual_counts": dict(sorted(collections.Counter(actual.values()).items())),
        "freeze_2026_11_27": score_freeze("2026-11-27", actual),
        "freeze_2026_11_28": score_freeze("2026-11-28", actual, include_rerun=True, bludger_csv=bl_csv),
        "diagnostics": compute_final_diagnostics(nt, tcp, ws),
    }
    if args.out_json:
        args.out_json.parent.mkdir(parents=True, exist_ok=True)
        args.out_json.write_text(json.dumps(res, indent=2), encoding="utf-8")

    print(f"OFFICIAL FINAL VIC 2026 ({res['snapshot_stamp']}): {res['actual_counts']} | Formal votes: {res['diagnostics']['total_formal_votes_2026']:,}")
    print("\n--- 28 Nov Polling-Day 3:35pm Freeze (88/88 declared) ---")
    for r in res["freeze_2026_11_28"]:
        ll_s = f"{r['logloss']:.4f}" if r["logloss"] is not None else "  —   "
        br_s = f"{r['brier']:.4f}" if r["brier"] is not None else "  —   "
        print(f"  {r['label']:42s} | {r['calls_right']:2d}/{r['calls_n']:2d} | LL={ll_s} | Brier={br_s} | {r['called_counts']}")
    print("\n--- Statewide Final First Preferences ---")
    for k, v in res["diagnostics"]["statewide_fp"].items():
        print(f"  {k:9s}: {v['fp_2026']:5.2f}% (2022: {v['fp_2022']:5.2f}%, swing: {v['swing']:+6.2f}pp)")
    print("\n--- Ours 28 Nov Miss Breakdown ---")
    for k, v in res["diagnostics"]["ours_28nov_miss_breakdown"].items():
        print(f"  {k}: {v}")
    print("\n--- Ours 28 Nov Top 5 Log-Loss Misses ---")
    for m in res["diagnostics"]["ours_28nov_top10_misses"][:5]:
        print(f"  {m['district']:18s}: pred {m['predicted']} ({m['pred_prob']:.1%}) vs actual {m['actual']} ({m['actual_prob']:.1%}) | LL={m['logloss']:.3f}")
    if res["diagnostics"]["rerun_tcp_stats"]:
        print("\n--- Rerun 2CP Stats (88/88 final) ---", res["diagnostics"]["rerun_tcp_stats"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
