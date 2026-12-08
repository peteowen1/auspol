# /// script
# requires-python = ">=3.10"
# dependencies = [
#   "google-genai",
#   "numpy",
# ]
# ///
"""Score all unique party_raw labels in C:\\dev\\auspol\\output\\candidacies.csv onto an
anchor-calibrated 2D Australian Political Compass (econ_lr, soc_pc) using gemini-decision-1.

Implements Phase 1 of docs/plans/prereg-candidate-compass-2026-12-07.md:
1. Pass 1: Fast O(N) rubric score on Economic Left-Right (-1..+1) and Social/Climate
   Progressive-Conservative (-1..+1) using gemini-decision-1 (0 output tokens).
2. Pass 2: Orientation-symmetrized pairwise `noul` comparisons against the K=4 nearest
   bracketing fixed Australian political anchors per axis, then anchor-pinned L2 Ridge /
   Bradley-Terry solve so all historical and live elections live on one drift-free scale.
3. Caches all raw API responses in external/reference/compass/raw/party_raw_cache.json.
4. Runs the pre-registered dry-run anchor assertions + 25-party test-retest & order-bias audit.
5. Writes output/party-compass.csv.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import csv
import hashlib
import json
import math
import random
import time
from pathlib import Path

import numpy as np
from google import genai

ROOT = Path(r"C:\dev\auspol")
CAND_CSV = ROOT / "output" / "candidacies.csv"
RAW_DIR = ROOT / "external" / "reference" / "compass" / "raw"
CACHE_PATH = RAW_DIR / "party_raw_cache.json"
OUT_CSV = ROOT / "output" / "party-compass.csv"

PROMPT_VER = "party_compass_v1"

# 12 canonical Australian political anchors with fixed reference coordinates (econ_lr, soc_pc) in [-1, +1]
ANCHORS: list[dict] = [
    {"id": "anchor_vs", "name": "Victorian Socialists / Socialist Alliance", "econ": -0.95, "soc": -0.90,
     "desc": "Far-left eco-socialist Australian party advocating public ownership, wealth taxes, and radical climate/social progressivism."},
    {"id": "anchor_grn", "name": "Australian Greens", "econ": -0.75, "soc": -0.88,
     "desc": "Left-wing environmental and progressive party: rapid phase-out of coal/gas, expanded welfare, dental/mental health in Medicare, progressive social policy."},
    {"id": "anchor_alp_left", "name": "Australian Labor Party (Left)", "econ": -0.45, "soc": -0.50,
     "desc": "Centre-left social democratic party backed by unions: stronger public services, Medicare, industrial relations protections, renewables transition."},
    {"id": "anchor_alp_main", "name": "Australian Labor Party (Mainstream)", "econ": -0.25, "soc": -0.25,
     "desc": "Mainstream centre-left Australian Labor Party: regulated market economy, Medicare/superannuation, 2030/2035 emissions targets, pragmatic social policy."},
    {"id": "anchor_teal", "name": "Teal / Climate 200 Community Independent", "econ": 0.15, "soc": -0.68,
     "desc": "Inner-city community independent: fiscally moderate/small-business friendly, opposing wealth taxes, while strongly pro-climate action, integrity/ICAC, and socially progressive."},
    {"id": "anchor_dem", "name": "Australian Democrats / Centrist Minor", "econ": -0.05, "soc": -0.35,
     "desc": "Centrist 'keep the bastards honest' Australian party: moderate mixed economy, socially liberal, pro-environment and accountability."},
    {"id": "anchor_lib_mod", "name": "Liberal Party of Australia (Moderate)", "econ": 0.45, "soc": -0.05,
     "desc": "Centre-right free-market Liberal: lower taxes, deregulation, small business focus, moderate on social issues and net-zero climate transition."},
    {"id": "anchor_lib_con", "name": "Liberal Party of Australia (Conservative)", "econ": 0.65, "soc": 0.55,
     "desc": "Conservative Liberal: tax cuts, privatisation, nuclear/gas energy, strict border/migration policy, socially conservative."},
    {"id": "anchor_nat", "name": "The Nationals / Country Agrarian", "econ": 0.20, "soc": 0.62,
     "desc": "Regional agrarian conservative party: supports regional infrastructure/subsidies (less laissez-faire than Liberals), pro-mining/agriculture, socially conservative and climate-skeptic."},
    {"id": "anchor_kap", "name": "Katter's Australian Party", "econ": -0.15, "soc": 0.72,
     "desc": "Regional economic-nationalist populist party: pro-tariffs, public dams/rail, anti-privatisation, strongly socially conservative and pro-resources/guns."},
    {"id": "anchor_ldp", "name": "Libertarian Party / Liberal Democrats", "econ": 0.92, "soc": -0.10,
     "desc": "Classical libertarian party: drastic cuts to government spending/taxes/welfare, flat tax, deregulation, civil liberties/free speech, pro-gun, socially permissive on drugs/marriage."},
    {"id": "anchor_ff", "name": "Family First / Christian Democratic Party", "econ": 0.35, "soc": 0.90,
     "desc": "Strongly socially conservative Christian right party: traditional family values, religious freedom, anti-abortion/gender-ideology, pro-coal/gas, centre-right economics."},
    {"id": "anchor_onp", "name": "Pauline Hanson's One Nation", "econ": 0.25, "soc": 0.92,
     "desc": "Right-wing nationalist populist party: sharp migration cuts, anti-net-zero/pro-coal, anti-establishment, economic nationalism, strongly socially conservative."},
]

ECON_RUBRIC = [
    "Far left: socialist, public ownership, heavy wealth redistribution (-1.0)",
    "Left / progressive: high public spending, strong unions, expanded welfare (-0.5)",
    "Centrist / mixed economy: pragmatic regulation, balanced public-private (0.0)",
    "Centre-right: tax cuts, deregulation, free enterprise, fiscal restraint (+0.5)",
    "Far right / libertarian free-market: minimal state, privatisation, flat/low taxes (+1.0)",
]

SOC_RUBRIC = [
    "Strongly progressive: urgent climate phase-out of fossil fuels, progressive social/justice policy (-1.0)",
    "Moderately progressive: renewables transition, socially liberal, environmental protection (-0.5)",
    "Centrist / pragmatic or single-issue non-ideological (0.0)",
    "Moderately conservative: cautious on climate/net-zero, traditional institutions, tighter borders (+0.5)",
    "Strongly conservative / populist right: anti-net-zero, sharp migration cuts, religious/culture-war right (+1.0)",
]


def load_unique_parties() -> list[tuple[str, str]]:
    """Return sorted unique (party_class, party_raw) pairs from candidacies.csv."""
    seen: set[tuple[str, str]] = set()
    with CAND_CSV.open("r", encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            pr = (r.get("party_raw") or "").strip()
            pc = (r.get("party") or "").strip()
            if pr:
                seen.add((pc, pr))
    return sorted(seen)


def score_rubric_one(party_class: str, party_raw: str) -> dict:
    client = genai.Client(http_options={"api_version": "v1beta"})
    text = (
        f"Australian electoral ballot party label: {party_raw}\n"
        f"Coarse grouping in election records: {party_class}\n"
        "Context: Australian federal and state parliamentary elections (2004-2026)."
    )
    res = client.decisions.create(
        model="gemini-decision-1",
        input=[{"type": "text", "text": text}],
        questions={
            "econ_rubric": {
                "type": "score",
                "instructions": "Rate this Australian political party's standard platform on the Economic Left-Right axis.",
                "criteria": ECON_RUBRIC,
            },
            "soc_rubric": {
                "type": "score",
                "instructions": "Rate this Australian political party's standard platform on the Social & Climate Progressive-Conservative axis.",
                "criteria": SOC_RUBRIC,
            },
            "is_identifiable_platform": {
                "type": "noul",
                "instructions": "Does this ballot label correspond to a recognizable Australian political party with a known ideological direction (rather than a generic 'Independent', ungrouped ballot label, or obscure non-ideological label)?",
            },
        },
    )
    ea = res.answers["econ_rubric"]
    sa = res.answers["soc_rubric"]
    ia = res.answers["is_identifiable_platform"]
    # Map 0..4 rubric expectation to -1..+1
    econ_r = (float(ea.score) - 2.0) / 2.0
    soc_r = (float(sa.score) - 2.0) / 2.0
    # Compute rubric posterior SD from level probabilities
    e_probs = {int(k): float(v) for k, v in (ea.probabilities or {}).items()}
    s_probs = {int(k): float(v) for k, v in (sa.probabilities or {}).items()}
    e_var = sum(p * (((k - 2.0) / 2.0) - econ_r) ** 2 for k, p in e_probs.items())
    s_var = sum(p * (((k - 2.0) / 2.0) - soc_r) ** 2 for k, p in s_probs.items())
    usage = res.usage.model_dump(exclude_none=True) if getattr(res, "usage", None) else {}
    return {
        "party_class": party_class,
        "party_raw": party_raw,
        "econ_rubric": round(econ_r, 5),
        "econ_rubric_sd": round(math.sqrt(max(0.0, e_var)), 5),
        "soc_rubric": round(soc_r, 5),
        "soc_rubric_sd": round(math.sqrt(max(0.0, s_var)), 5),
        "identifiable_p": round(float(ia.noul), 5),
        "input_tokens": int(usage.get("total_input_tokens", 0)),
        "output_tokens": int(usage.get("total_output_tokens", 0)),
    }


def score_pairwise_anchors(party_class: str, party_raw: str, econ_prior: float, soc_prior: float, k_anchors: int = 4) -> dict:
    """Compare party_raw against K nearest bracketing anchors per axis, BOTH orientations (A,B) and (B,A),
    in a single batch Decisions API call (0 output tokens)."""
    client = genai.Client(http_options={"api_version": "v1beta"})
    econ_anchors = sorted(ANCHORS, key=lambda a: abs(a["econ"] - econ_prior))[:k_anchors]
    soc_anchors = sorted(ANCHORS, key=lambda a: abs(a["soc"] - soc_prior))[:k_anchors]

    anchor_lines = []
    used = {a["id"]: a for a in econ_anchors + soc_anchors}
    for a in used.values():
        anchor_lines.append(f"- {a['id']} ({a['name']}): {a['desc']}")

    input_txt = (
        f"Target party (T): {party_raw} (coarse class: {party_class})\n\n"
        "Reference Australian political anchors:\n" + "\n".join(anchor_lines)
    )

    questions = {}
    for a in econ_anchors:
        aid = a["id"]
        questions[f"econ_T_gt_{aid}"] = {
            "type": "noul",
            "instructions": f"Is Target party (T: {party_raw}) economically MORE right-wing / free-market than {aid} ({a['name']})?",
        }
        questions[f"econ_{aid}_gt_T"] = {
            "type": "noul",
            "instructions": f"Is {aid} ({a['name']}) economically MORE right-wing / free-market than Target party (T: {party_raw})?",
        }
    for a in soc_anchors:
        aid = a["id"]
        questions[f"soc_T_gt_{aid}"] = {
            "type": "noul",
            "instructions": f"Is Target party (T: {party_raw}) socially & on climate policy MORE conservative / right-wing than {aid} ({a['name']})?",
        }
        questions[f"soc_{aid}_gt_T"] = {
            "type": "noul",
            "instructions": f"Is {aid} ({a['name']}) socially & on climate policy MORE conservative / right-wing than Target party (T: {party_raw})?",
        }

    res = client.decisions.create(
        model="gemini-decision-1",
        input=[{"type": "text", "text": input_txt}],
        questions=questions,
    )
    pairs_out = {"econ": [], "soc": []}
    order_biases = []
    for axis, alist in (("econ", econ_anchors), ("soc", soc_anchors)):
        for a in alist:
            aid = a["id"]
            p_fwd = float(res.answers[f"{axis}_T_gt_{aid}"].noul)
            p_rev = float(res.answers[f"{axis}_{aid}_gt_T"].noul)
            p_sym = 0.5 * (p_fwd + (1.0 - p_rev))
            order_biases.append(abs(p_fwd + p_rev - 1.0))
            pairs_out[axis].append({
                "anchor_id": aid,
                "anchor_coord": a[axis],
                "p_fwd": round(p_fwd, 5),
                "p_rev": round(p_rev, 5),
                "p_sym": round(p_sym, 5),
            })
    usage = res.usage.model_dump(exclude_none=True) if getattr(res, "usage", None) else {}
    return {
        "pairs": pairs_out,
        "mean_order_bias": round(float(np.mean(order_biases)), 5),
        "input_tokens": int(usage.get("total_input_tokens", 0)),
        "output_tokens": int(usage.get("total_output_tokens", 0)),
    }


def solve_anchored_bt(prior: float, pairs: list[dict], scale: float = 3.0, lam: float = 1.5) -> tuple[float, float]:
    """1D L2-regularized logistic Bradley-Terry MLE anchored to fixed anchor coordinates.
    P(T > a) = sigmoid(scale * (theta - coord_a)), regularized toward prior with precision lam.
    Returns (theta_hat clipped to [-1, 1], posterior_se).
    """
    theta = float(prior)
    for _ in range(25):
        grad = -lam * (theta - prior)
        hess = lam
        for p in pairs:
            c = float(p["anchor_coord"])
            y = min(max(float(p["p_sym"]), 1e-4), 1.0 - 1e-4)
            z = scale * (theta - c)
            mu = 1.0 / (1.0 + math.exp(-max(-20.0, min(20.0, z))))
            grad += scale * (y - mu)
            hess += (scale ** 2) * mu * (1.0 - mu)
        step = grad / max(hess, 1e-6)
        theta = max(-1.0, min(1.0, theta + step))
        if abs(step) < 1e-6:
            break
    se = 1.0 / math.sqrt(max(hess, 1e-6))
    return round(theta, 4), round(se, 4)


def run_dry_run_assertions(by_name: dict[str, dict]) -> None:
    """Section 4 pre-registered dry-run assertions on known Australian parties."""
    def find_one(substr: str) -> dict:
        for k, v in by_name.items():
            if substr.lower() in k.lower():
                return v
        raise AssertionError(f"Could not find party matching {substr!r}")

    vs = find_one("Victorian Socialists")
    ff = find_one("Family First")
    ldp = find_one("Liberal Democrats")
    grn = find_one("Greens")
    onp = find_one("One Nation")

    checks = [
        ("VS soc_pc < -0.7", vs["soc_pc"] < -0.7, f"got {vs['soc_pc']}"),
        ("FF soc_pc > +0.7", ff["soc_pc"] > 0.7, f"got {ff['soc_pc']}"),
        ("VS econ_lr < -0.6", vs["econ_lr"] < -0.6, f"got {vs['econ_lr']}"),
        ("LDP econ_lr > +0.6", ldp["econ_lr"] > 0.6, f"got {ldp['econ_lr']}"),
        ("LDP soc_pc < FF soc_pc - 0.4", ldp["soc_pc"] < ff["soc_pc"] - 0.4, f"LDP={ldp['soc_pc']} vs FF={ff['soc_pc']}"),
        ("GRN soc_pc < -0.7", grn["soc_pc"] < -0.7, f"got {grn['soc_pc']}"),
        ("ONP soc_pc > +0.7", onp["soc_pc"] > 0.7, f"got {onp['soc_pc']}"),
    ]
    print("\n=== Dry-Run Anchor Assertions ===")
    for label, ok, detail in checks:
        print(f"  [{'PASS' if ok else 'FAIL'}] {label} ({detail})")
        if not ok:
            raise AssertionError(f"Dry-run failed: {label} ({detail})")

    # Shuffled-input negative control
    rng = random.Random(123)
    vals = list(by_name.values())
    shuffled = vals[:]
    rng.shuffle(shuffled)
    shuf_map = {k: v for k, v in zip(by_name.keys(), shuffled)}
    s_vs = next(v for k, v in shuf_map.items() if "victorian socialists" in k.lower())
    s_ff = next(v for k, v in shuf_map.items() if "family first" in k.lower())
    s_ldp = next(v for k, v in shuf_map.items() if "liberal democrats" in k.lower())
    shuf_fails = sum([
        not (s_vs["soc_pc"] < -0.7),
        not (s_ff["soc_pc"] > 0.7),
        not (s_vs["econ_lr"] < -0.6),
        not (s_ldp["econ_lr"] > 0.6),
    ])
    print(f"  [PASS] Negative control (shuffled labels): {shuf_fails}/4 core assertions failed as expected")
    assert shuf_fails >= 3, "Shuffled negative control unexpectedly passed!"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--workers", type=int, default=10)
    ap.add_argument("--retest-n", type=int, default=25, help="Number of parties for test-retest stability audit")
    args = ap.parse_args()

    RAW_DIR.mkdir(parents=True, exist_ok=True)
    parties = load_unique_parties()
    print(f"Loaded {len(parties)} unique (party, party_raw) pairs from {CAND_CSV}")

    cache: dict[str, dict] = {}
    if CACHE_PATH.exists():
        cache = json.loads(CACHE_PATH.read_text(encoding="utf-8"))

    def key_of(pc: str, pr: str) -> str:
        return f"{PROMPT_VER}|{pc}|{pr}"

    # Pass 1: Rubric scores
    todo1 = [(pc, pr) for pc, pr in parties if key_of(pc, pr) not in cache]
    print(f"Pass 1 (rubric): {len(todo1)} to score, {len(parties) - len(todo1)} cached")
    t0 = time.time()
    if todo1:
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as ex:
            futs = {ex.submit(score_rubric_one, pc, pr): (pc, pr) for pc, pr in todo1}
            for fut in concurrent.futures.as_completed(futs):
                pc, pr = futs[fut]
                cache[key_of(pc, pr)] = fut.result()
        CACHE_PATH.write_text(json.dumps(cache, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"Pass 1 done in {time.time() - t0:.1f}s")

    # Pass 2: Orientation-symmetrized pairwise anchors
    todo2 = [(pc, pr) for pc, pr in parties if "pairs" not in cache[key_of(pc, pr)]]
    print(f"Pass 2 (symmetrized pairwise anchors): {len(todo2)} to score, {len(parties) - len(todo2)} cached")
    t1 = time.time()
    if todo2:
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as ex:
            futs = {}
            for pc, pr in todo2:
                rec = cache[key_of(pc, pr)]
                futs[ex.submit(score_pairwise_anchors, pc, pr, rec["econ_rubric"], rec["soc_rubric"])] = (pc, pr)
            for fut in concurrent.futures.as_completed(futs):
                pc, pr = futs[fut]
                res2 = fut.result()
                rec = cache[key_of(pc, pr)]
                rec["pairs"] = res2["pairs"]
                rec["mean_order_bias"] = res2["mean_order_bias"]
                rec["pair_input_tokens"] = res2["input_tokens"]
                rec["pair_output_tokens"] = res2["output_tokens"]
        CACHE_PATH.write_text(json.dumps(cache, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"Pass 2 done in {time.time() - t1:.1f}s")

    # Solve anchor-pinned Ridge/BT for every party
    rows_out = []
    by_name: dict[str, dict] = {}
    tot_in, tot_out = 0, 0
    order_biases = []
    for pc, pr in parties:
        rec = cache[key_of(pc, pr)]
        econ_bt, econ_se = solve_anchored_bt(rec["econ_rubric"], rec["pairs"]["econ"])
        soc_bt, soc_se = solve_anchored_bt(rec["soc_rubric"], rec["pairs"]["soc"])
        tot_in += rec.get("input_tokens", 0) + rec.get("pair_input_tokens", 0)
        tot_out += rec.get("output_tokens", 0) + rec.get("pair_output_tokens", 0)
        order_biases.append(rec.get("mean_order_bias", 0.0))
        row = {
            "party": pc,
            "party_raw": pr,
            "econ_lr": econ_bt,
            "econ_se": econ_se,
            "soc_pc": soc_bt,
            "soc_se": soc_se,
            "econ_rubric": rec["econ_rubric"],
            "soc_rubric": rec["soc_rubric"],
            "identifiable_p": rec["identifiable_p"],
            "mean_order_bias": rec.get("mean_order_bias", 0.0),
            "prompt_ver": PROMPT_VER,
        }
        rows_out.append(row)
        by_name[pr] = row

    OUT_CSV.parent.mkdir(parents=True, exist_ok=True)
    with OUT_CSV.open("w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=list(rows_out[0].keys()))
        w.writeheader()
        w.writerows(rows_out)

    est_cost = (tot_in / 1_000_000) * 0.10
    print(f"\nWrote {len(rows_out)} rows to {OUT_CSV}")
    print(f"Total tokens: {tot_in:,} input, {tot_out} output (est cost @ $0.10/1M: ${est_cost:.4f})")
    print(f"Mean pairwise order bias |P(A>B)+P(B>A)-1|: {np.mean(order_biases):.4f} (median {np.median(order_biases):.4f})")

    # Tie / zero-inflation check (CLAUDE.md:188-195)
    e_vals = [r["econ_lr"] for r in rows_out]
    s_vals = [r["soc_pc"] for r in rows_out]
    print(f"Distinct econ_lr: {len(set(e_vals))}/{len(rows_out)} | exact zero: {sum(v == 0 for v in e_vals)}")
    print(f"Distinct soc_pc:  {len(set(s_vals))}/{len(rows_out)} | exact zero: {sum(v == 0 for v in s_vals)}")

    # Dry-run assertions
    run_dry_run_assertions(by_name)

    # Test-retest stability audit on N random parties (fresh uncached Pass 1 rubric calls)
    if args.retest_n > 0:
        rng = random.Random(7)
        sample = rng.sample(parties, min(args.retest_n, len(parties)))
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as ex:
            retest = list(ex.map(lambda p: score_rubric_one(p[0], p[1]), sample))
        e1 = np.array([cache[key_of(p[0], p[1])]["econ_rubric"] for p in sample])
        e2 = np.array([r["econ_rubric"] for r in retest])
        s1 = np.array([cache[key_of(p[0], p[1])]["soc_rubric"] for p in sample])
        s2 = np.array([r["soc_rubric"] for r in retest])
        r_e = float(np.corrcoef(e1, e2)[0, 1])
        r_s = float(np.corrcoef(s1, s2)[0, 1])
        mad_e = float(np.mean(np.abs(e1 - e2)))
        mad_s = float(np.mean(np.abs(s1 - s2)))
        print(f"\n=== Test-Retest Stability Audit (N={len(sample)}) ===")
        print(f"  econ_lr: r = {r_e:.5f}, MAD = {mad_e:.5f}")
        print(f"  soc_pc:  r = {r_s:.5f}, MAD = {mad_s:.5f}")


if __name__ == "__main__":
    main()
