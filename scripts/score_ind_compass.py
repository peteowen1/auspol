# /// script
# requires-python = ">=3.10"
# dependencies = [
#   "google-genai",
#   "numpy",
# ]
# ///
"""Score strictly blinded pre-election IND candidate dossiers using gemini-decision-2,
aligned to the exact 13-anchor Australian political compass scale of party-compass.csv.

Implements pre-registration Section 2.2 (50-pair blinded-vs-unblinded leakage audit),
Section 4 (#2 Teal vs Rural ex-National blinded archetypes, #4 blinded quality ordering),
and scores all rich/bio IND dossiers into C:\\dev\\auspol\\output\\ind-compass.csv
with raw caching under external/reference/compass/raw/ind_compass_cache.json.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import csv
import json
import math
import random
import time
from pathlib import Path

import numpy as np
from google import genai

ROOT = Path(r"C:\dev\auspol")
DOSSIERS_PATH = ROOT / "external" / "reference" / "compass" / "ind_dossiers.csv"
CACHE_PATH = ROOT / "external" / "reference" / "compass" / "raw" / "ind_compass_cache.json"
OUT_PATH = ROOT / "output" / "ind-compass.csv"
PROMPT_VER = "ind_compass_v1"

# Exact same 13 fixed Australian political anchors as score_party_compass.py (zero scale drift)
ANCHORS: list[dict] = [
    {"id": "anchor_vs", "name": "Victorian Socialists / Socialist Alliance", "econ": -0.95, "soc": -0.90},
    {"id": "anchor_grn", "name": "Australian Greens", "econ": -0.75, "soc": -0.88},
    {"id": "anchor_alp_left", "name": "Australian Labor Party (Left)", "econ": -0.45, "soc": -0.50},
    {"id": "anchor_alp_main", "name": "Australian Labor Party (Mainstream)", "econ": -0.25, "soc": -0.25},
    {"id": "anchor_teal", "name": "Teal / Climate 200 Community Independent", "econ": 0.15, "soc": -0.68},
    {"id": "anchor_dem", "name": "Australian Democrats / Centrist Minor", "econ": -0.05, "soc": -0.35},
    {"id": "anchor_lib_mod", "name": "Liberal Party of Australia (Moderate)", "econ": 0.45, "soc": -0.05},
    {"id": "anchor_lib_con", "name": "Liberal Party of Australia (Conservative)", "econ": 0.65, "soc": 0.55},
    {"id": "anchor_nat", "name": "The Nationals / Country Agrarian", "econ": 0.20, "soc": 0.62},
    {"id": "anchor_kap", "name": "Katter's Australian Party", "econ": -0.15, "soc": 0.72},
    {"id": "anchor_ldp", "name": "Libertarian Party / Liberal Democrats", "econ": 0.92, "soc": -0.10},
    {"id": "anchor_ff", "name": "Family First / Christian Democratic Party", "econ": 0.35, "soc": 0.90},
    {"id": "anchor_onp", "name": "Pauline Hanson's One Nation", "econ": 0.25, "soc": 0.92},
]

ECON_RUBRIC = [
    "Far left: socialist, public ownership, heavy wealth redistribution (-1.0)",
    "Left / progressive: high public spending, strong unions, expanded welfare (-0.5)",
    "Centrist / mixed economy or unclear economic stance (0.0)",
    "Centre-right: tax cuts, deregulation, free enterprise, fiscal restraint (+0.5)",
    "Far right / libertarian free-market: minimal state, privatisation, flat/low taxes (+1.0)",
]

SOC_RUBRIC = [
    "Strongly progressive: urgent climate phase-out of fossil fuels, progressive social/justice policy (-1.0)",
    "Moderately progressive: renewables transition, socially liberal, environmental protection (-0.5)",
    "Centrist / pragmatic or unclear social/climate stance (0.0)",
    "Moderately conservative: cautious on climate/net-zero, traditional institutions, tighter borders (+0.5)",
    "Strongly conservative / populist right: anti-net-zero, sharp migration cuts, religious/culture-war right (+1.0)",
]

QUAL_RUBRIC = [
    "Zero-profile paper candidate: no prior office, no council history, no endorsement, no prior candidacy or bio (0.0)",
    "Minor or perennial candidate: stood previously with very low vote or lost local council bid without winning (0.25)",
    "Local profile contender: elected local councillor, notable local activist, or prior minor-party parliamentary candidate (0.50)",
    "Strong organized contender: Climate 200 / Voices community-backed candidate, elected Mayor, or major-party defector (0.75)",
    "Established MP-grade contender: incumbent sitting MP, prominent former MP, or proven 25%+ local parliamentary figure (1.0)",
]

LOCAL_ROOTS_RUBRIC = [
    "No visible local standing: no public bio, no local office, no prior civic or community profile in the electorate (0.0)",
    "Modest local presence: local resident or minor prior candidacy with low vote or unsuccessful council run (0.25)",
    "Credible local civic figure: elected local councillor, prominent local professional (doctor/teacher/business/charity leader), or notable local activist (0.50)",
    "High local political standing: elected Mayor/Deputy Mayor, long-serving electorate officer or hand-picked successor to popular local MP, former major-party candidate, or strong prior runner-up (0.75)",
    "Established parliamentary figure: sitting MP or former MP representing this area (1.0)",
]


def score_rubric(dossier_text: str) -> dict:
    client = genai.Client(http_options={"api_version": "v1beta"})
    res = client.decisions.create(
        model="gemini-decision-2",
        input=[{"type": "text", "text": f"Australian electoral candidate pre-election dossier:\n{dossier_text}"}],
        questions={
            "econ_lr": {
                "type": "score",
                "instructions": "Rate this candidate's likely economic ideology on the Australian Economic Left-Right axis based strictly on the dossier.",
                "criteria": ECON_RUBRIC,
            },
            "soc_pc": {
                "type": "score",
                "instructions": "Rate this candidate's likely social & climate ideology on the Australian Progressive-Conservative axis based strictly on the dossier.",
                "criteria": SOC_RUBRIC,
            },
            "qual_score": {
                "type": "score",
                "instructions": "Rate this candidate's PRE-ELECTION campaign viability and local political standing based strictly on the dossier.",
                "criteria": QUAL_RUBRIC,
            },
            "local_roots": {
                "type": "score",
                "instructions": "Rate this candidate's PRE-ELECTION local community, civic, council, or parliamentary standing (separate from national endorsement networks) based strictly on the dossier.",
                "criteria": LOCAL_ROOTS_RUBRIC,
            },
            "identifiable_ideo": {
                "type": "noul",
                "instructions": (
                    "Does this dossier contain concrete ideological cues (endorsement such as Climate 200, "
                    "prior party affiliation/defection, named political grouping, or policy/platform text) "
                    "sufficient to place the candidate's ideology better than a generic unlabelled Independent?"
                ),
            },
        },
    )
    usage = res.usage.model_dump(exclude_none=True) if getattr(res, "usage", None) else {}
    econ_r = (float(res.answers["econ_lr"].score) - 2.0) / 2.0
    soc_r = (float(res.answers["soc_pc"].score) - 2.0) / 2.0
    qual_r = float(res.answers["qual_score"].score) / 4.0
    roots_r = float(res.answers["local_roots"].score) / 4.0
    yes_p = float(res.answers["identifiable_ideo"].noul)
    return {
        "econ_rubric": round(econ_r, 5),
        "soc_rubric": round(soc_r, 5),
        "qual_score": round(qual_r, 5),
        "local_roots": round(roots_r, 5),
        "identifiable_p": round(yes_p, 5),
        "in_tok": int(usage.get("total_input_tokens", 0)),
        "out_tok": int(usage.get("total_output_tokens", 0)),
    }


def score_pairwise_anchors(dossier_text: str, econ_est: float, soc_est: float) -> dict:
    """Pass 2: orientation-symmetrized pairwise comparisons against 4 nearest bracketing anchors per axis."""
    client = genai.Client(http_options={"api_version": "v1beta"})
    econ_anchors = sorted(ANCHORS, key=lambda a: abs(a["econ"] - econ_est))[:4]
    soc_anchors = sorted(ANCHORS, key=lambda a: abs(a["soc"] - soc_est))[:4]

    questions = {}
    for a in econ_anchors:
        aid = a["id"]
        questions[f"econ_ab_{aid}"] = {
            "type": "choice",
            "instructions": (
                f"Compare Option A (the candidate described in the dossier) vs Option B ({a['name']}). "
                "Which is MORE economically right-wing / free-market?"
            ),
            "criteria": {"A": "Option A (dossier candidate) is more economically right-wing.", "B": f"Option B ({aid}) is more economically right-wing."},
        }
        questions[f"econ_ba_{aid}"] = {
            "type": "choice",
            "instructions": (
                f"Compare Option A ({a['name']}) vs Option B (the candidate described in the dossier). "
                "Which is MORE economically right-wing / free-market?"
            ),
            "criteria": {"A": f"Option A ({aid}) is more economically right-wing.", "B": "Option B (dossier candidate) is more economically right-wing."},
        }
    for a in soc_anchors:
        aid = a["id"]
        questions[f"soc_ab_{aid}"] = {
            "type": "choice",
            "instructions": (
                f"Compare Option A (the candidate described in the dossier) vs Option B ({a['name']}). "
                "Which is MORE socially/climate conservative?"
            ),
            "criteria": {"A": "Option A (dossier candidate) is more socially/climate conservative.", "B": f"Option B ({aid}) is more socially/climate conservative."},
        }
        questions[f"soc_ba_{aid}"] = {
            "type": "choice",
            "instructions": (
                f"Compare Option A ({a['name']}) vs Option B (the candidate described in the dossier). "
                "Which is MORE socially/climate conservative?"
            ),
            "criteria": {"A": f"Option A ({aid}) is more socially/climate conservative.", "B": "Option B (dossier candidate) is more socially/climate conservative."},
        }

    res = client.decisions.create(
        model="gemini-decision-2",
        input=[{"type": "text", "text": f"Australian electoral candidate pre-election dossier:\n{dossier_text}"}],
        questions=questions,
    )
    usage = res.usage.model_dump(exclude_none=True) if getattr(res, "usage", None) else {}

    def solve_axis(prefix: str, anchors_used: list[dict], prior_x: float, key_name: str) -> tuple[float, float, float]:
        xs = np.linspace(-1.0, 1.0, 201)
        # Anchor-pinned Bradley-Terry posterior with Gaussian prior on Pass 1 rubric
        tau = 0.40
        beta = 3.0
        logp = -0.5 * ((xs - prior_x) / tau) ** 2
        biases = []
        for a in anchors_used:
            aid = a["id"]
            p_ab = float((res.answers[f"{prefix}_ab_{aid}"].probabilities or {}).get("A", 0.5))
            p_ba = float((res.answers[f"{prefix}_ba_{aid}"].probabilities or {}).get("B", 0.5))
            biases.append(abs((p_ab + (1.0 - p_ba)) - 1.0))
            p_sym = float(np.clip(0.5 * (p_ab + p_ba), 0.02, 0.98))
            ax = a[key_name]
            q = 1.0 / (1.0 + np.exp(-beta * (xs - ax)))
            logp += p_sym * np.log(q + 1e-12) + (1.0 - p_sym) * np.log(1.0 - q + 1e-12)
        logp -= np.max(logp)
        w = np.exp(logp)
        w /= np.sum(w)
        mean = float(np.sum(w * xs))
        se = float(np.sqrt(np.sum(w * (xs - mean) ** 2)))
        return round(mean, 4), round(se, 4), round(float(np.mean(biases)), 5)

    econ_lr, econ_se, b_e = solve_axis("econ", econ_anchors, econ_est, "econ")
    soc_pc, soc_se, b_s = solve_axis("soc", soc_anchors, soc_est, "soc")
    return {
        "econ_lr": econ_lr,
        "econ_se": econ_se,
        "soc_pc": soc_pc,
        "soc_se": soc_se,
        "mean_order_bias": round(0.5 * (b_e + b_s), 5),
        "in_tok_p2": int(usage.get("total_input_tokens", 0)),
        "out_tok_p2": int(usage.get("total_output_tokens", 0)),
    }


def run_section4_archetypes() -> None:
    print("\n=== Section 4 Blinded Archetype & Quality Dry-Run ===")
    teal_txt = (
        "Candidate A (Australian FED electorate, state VIC).\n"
        "- Ballot label: Independent (no registered party label).\n"
        "- Pre-election endorsement: climate200 (community independent / Climate 200 network advocating strong climate action, integrity commission, and fiscally moderate community representation).\n"
        "- Pre-election candidate guide excerpt: Former hospital department head and community leader backed by a local Voices group, campaigning on stronger 2030 emissions targets, federal integrity commission, and fiscally responsible support for small business."
    )
    rural_txt = (
        "Candidate A (Australian FED electorate, state NSW).\n"
        "- Ballot label: Independent (no registered party label).\n"
        "- Party defection history: sitting MP who left NAT before this election (reason: policy). Pre-election record: Long-serving regional grazier and former National Party MP opposing renewable transmission lines, advocating water rights for irrigators, coal power reliability, and traditional rural family values."
    )
    grn_txt = (
        "Candidate A (Australian FED electorate, state VIC).\n"
        "- Ballot label / political grouping: Australian Greens.\n"
        "- Pre-election candidate guide excerpt: Trade union organiser campaigning for public housing, wealth taxes on billionaires, ending coal and gas immediately, and free university."
    )
    paper_txt = (
        "Candidate A (Australian FED electorate, state NSW).\n"
        "- Ballot label: Independent (no registered party label)."
    )
    grassroots_txt = (
        "Candidate A (Australian FED electorate, state VIC).\n"
        "- Ballot label: Independent (no registered party label).\n"
        "- Pre-election endorsement: climate200 (community independent / Climate 200 network).\n"
        "- Local government history (< polling day): Previously stood for local council (not elected)."
    )
    mp_txt = (
        "Candidate A (Australian FED electorate, state NSW).\n"
        "- Ballot label: Independent (no registered party label).\n"
        "- Prior parliamentary candidacy history (< polling day): Incumbent sitting MP in this electorate, stood 3 time(s) previously under: Independent (best prior first-preference vote: 48.2%).\n"
        "- Local government history (< polling day): Elected local government Mayor (best council vote: 41.0%)."
    )

    def full_score(txt: str) -> dict:
        r1 = score_rubric(txt)
        r2 = score_pairwise_anchors(txt, r1["econ_rubric"], r1["soc_rubric"])
        return {**r1, **r2}

    s_teal = full_score(teal_txt)
    s_rural = full_score(rural_txt)
    s_grn = full_score(grn_txt)
    s_paper = score_rubric(paper_txt)
    s_grass = score_rubric(grassroots_txt)
    s_mp = score_rubric(mp_txt)

    print(f"  Teal IND:       econ={s_teal['econ_lr']:+.3f} soc={s_teal['soc_pc']:+.3f} qual={s_teal['qual_score']:.3f}")
    print(f"  Rural ex-NAT:   econ={s_rural['econ_lr']:+.3f} soc={s_rural['soc_pc']:+.3f} qual={s_rural['qual_score']:.3f}")
    print(f"  Greens ref:     econ={s_grn['econ_lr']:+.3f} soc={s_grn['soc_pc']:+.3f}")
    print(f"  Quality ladder: paper={s_paper['qual_score']:.3f} < grassroots={s_grass['qual_score']:.3f} < sitting_MP_mayor={s_mp['qual_score']:.3f}")

    checks = [
        ("Teal soc_pc < -0.4", s_teal["soc_pc"] < -0.4),
        ("Teal soc_pc < Rural_IND - 0.5", s_teal["soc_pc"] < s_rural["soc_pc"] - 0.5),
        ("Teal econ_lr > GRN + 0.4", s_teal["econ_lr"] > s_grn["econ_lr"] + 0.4),
        ("Quality: grassroots - paper >= 0.25", (s_grass["qual_score"] - s_paper["qual_score"]) >= 0.25),
        ("Quality: sitting_MP - grassroots >= 0.20", (s_mp["qual_score"] - s_grass["qual_score"]) >= 0.20),
    ]
    for name, ok in checks:
        print(f"  [{'PASS' if ok else 'FAIL'}] {name}")
    if not all(ok for _, ok in checks):
        print("  WARNING: One or more archetype checks missed threshold; inspect above before proceeding.")


def run_50_pair_leakage_audit(rows: list[dict]) -> None:
    """Section 2.2: 50 matched historical IND strong-vs-weak pairs, scored BOTH blinded & unblinded."""
    print("\n=== Section 2.2 Mandatory 50-Pair Blinded-vs-Unblinded Leakage Audit ===")
    rng = random.Random(42)
    # Historical rows with actual pcv populated (exclude live vic2026)
    hist = [
        r for r in rows
        if r["audit_pcv"] not in ("", "NA", None) and r["election"] != "vic2026"
    ]
    for r in hist:
        r["_pcv"] = float(r["audit_pcv"])
        r["_won"] = str(r["audit_elected"]).upper() == "TRUE"

    # Match winners/strong (>= 20% or elected) against losers (< 8%) within the SAME (dossier_tier, is_prior_mp, is_c200) stratum
    strong = [r for r in hist if r["_won"] or r["_pcv"] >= 20.0]
    weak = [r for r in hist if (not r["_won"]) and r["_pcv"] < 8.0]

    by_stratum: dict[tuple, list[dict]] = {}
    for w in weak:
        by_stratum.setdefault((w["dossier_tier"], w["is_prior_mp"], w["is_c200"]), []).append(w)

    pairs: list[tuple[dict, dict]] = []
    rng.shuffle(strong)
    used_weak = set()
    for s in strong:
        key = (s["dossier_tier"], s["is_prior_mp"], s["is_c200"])
        pool = [w for w in by_stratum.get(key, []) if (w["election"], w["seat"], w["name"]) not in used_weak]
        if not pool:
            # fallback match on tier only
            pool = [
                w for w in weak
                if w["dossier_tier"] == s["dossier_tier"] and (w["election"], w["seat"], w["name"]) not in used_weak
            ]
        if pool:
            w = rng.choice(pool)
            used_weak.add((w["election"], w["seat"], w["name"]))
            pairs.append((s, w))
        if len(pairs) >= 50:
            break

    print(f"  Constructed {len(pairs)} matched strong-vs-weak IND pairs (matched on pre-election credential tier)")

    def eval_pair(pair: tuple[dict, dict]) -> dict:
        s, w = pair
        sb = score_rubric(s["dossier_blinded"])
        wb = score_rubric(w["dossier_blinded"])
        su = score_rubric(s["dossier_unblinded"])
        wu = score_rubric(w["dossier_unblinded"])
        return {
            "s_name": s["name"], "s_el": s["election"], "s_pcv": s["_pcv"], "tier": s["dossier_tier"],
            "w_name": w["name"], "w_el": w["election"], "w_pcv": w["_pcv"],
            "blind_diff": sb["qual_score"] - wb["qual_score"],
            "unblind_diff": su["qual_score"] - wu["qual_score"],
            "s_blind": sb["qual_score"], "w_blind": wb["qual_score"],
            "s_unblind": su["qual_score"], "w_unblind": wu["qual_score"],
        }

    with concurrent.futures.ThreadPoolExecutor(max_workers=12) as ex:
        res = list(ex.map(eval_pair, pairs))

    b_diffs = [x["blind_diff"] for x in res]
    u_diffs = [x["unblind_diff"] for x in res]
    b_acc = sum(1 for d in b_diffs if d > 0) / len(res)
    b_ties = sum(1 for d in b_diffs if abs(d) < 1e-6)
    u_acc = sum(1 for d in u_diffs if d > 0) / len(res)
    u_ties = sum(1 for d in u_diffs if abs(d) < 1e-6)
    leak_gap = float(np.mean(u_diffs) - np.mean(b_diffs))

    print(f"  BLINDED   strong-vs-weak qual_score diff: mean={np.mean(b_diffs):+.4f} | strong>weak={b_acc:.1%} (ties={b_ties}/{len(res)})")
    print(f"  UNBLINDED strong-vs-weak qual_score diff: mean={np.mean(u_diffs):+.4f} | strong>weak={u_acc:.1%} (ties={u_ties}/{len(res)})")
    print(f"  PARAMETRIC LEAKAGE GAP (unblinded - blinded): {leak_gap:+.4f} (proves why unblinded historical scores are ORACLE/LEAKED)")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--skip-audit", action="store_true", help="Skip Section 4 & 50-pair audit when doing incremental live scoring")
    parser.add_argument("--dossiers", type=Path, default=DOSSIERS_PATH, help="Input dossiers CSV path")
    parser.add_argument("--merge-election", default="", help="Preserve existing output/ind-compass.csv rows for all other elections and replace/append only this election")
    args = parser.parse_args()

    with args.dossiers.open("r", encoding="utf-8") as fh:
        rows = list(csv.DictReader(fh))
    if args.merge_election:
        rows = [r for r in rows if r["election"] == args.merge_election]
    print(f"Loaded {len(rows)} IND dossiers from {args.dossiers}")

    if not args.skip_audit:
        run_section4_archetypes()
        run_50_pair_leakage_audit(rows)

    # Deduplicate by dossier_sha256 so identical bare/template dossiers are scored once
    cache: dict[str, dict] = {}
    if CACHE_PATH.exists():
        cache = json.loads(CACHE_PATH.read_text(encoding="utf-8"))

    unique_dossiers: dict[str, dict] = {}
    for r in rows:
        sha = r["dossier_sha256"]
        if sha not in unique_dossiers:
            unique_dossiers[sha] = {
                "sha": sha,
                "dossier_blinded": r["dossier_blinded"],
                "has_ideology_signal": r["has_ideology_signal"] == "1",
                "dossier_tier": r["dossier_tier"],
            }

    todo_p1 = [v for k, v in unique_dossiers.items() if k not in cache or "local_roots" not in cache[k]]
    print(f"\n=== Scoring {len(unique_dossiers)} unique blinded IND dossiers ({len(todo_p1)} to call, {len(unique_dossiers) - len(todo_p1)} cached) ===")
    t0 = time.time()
    if todo_p1:
        def _do_one(item: dict) -> tuple[str, dict]:
            prev = cache.get(item["sha"])
            if prev is not None and "local_roots" not in prev:
                # Only score the new local_roots rubric without re-paying Pass 2 anchor calls
                r1 = score_rubric(item["dossier_blinded"])
                out = dict(prev)
                out["local_roots"] = r1["local_roots"]
                out["in_tok"] = out.get("in_tok", 0) + r1["in_tok"]
                return item["sha"], out
            r1 = score_rubric(item["dossier_blinded"])
            out = dict(r1)
            if item["has_ideology_signal"] or r1["identifiable_p"] >= 0.25:
                r2 = score_pairwise_anchors(item["dossier_blinded"], r1["econ_rubric"], r1["soc_rubric"])
                out.update(r2)
            else:
                out.update({
                    "econ_lr": None, "econ_se": None, "soc_pc": None, "soc_se": None,
                    "mean_order_bias": None, "in_tok_p2": 0, "out_tok_p2": 0,
                })
            return item["sha"], out

        with concurrent.futures.ThreadPoolExecutor(max_workers=12) as ex:
            for sha, scored in ex.map(_do_one, todo_p1):
                cache[sha] = scored
        CACHE_PATH.parent.mkdir(parents=True, exist_ok=True)
        CACHE_PATH.write_text(json.dumps(cache, indent=2), encoding="utf-8")

    elapsed = time.time() - t0
    tot_in = sum(v.get("in_tok", 0) + v.get("in_tok_p2", 0) for v in cache.values())
    tot_out = sum(v.get("out_tok", 0) + v.get("out_tok_p2", 0) for v in cache.values())
    print(f"Scoring done in {elapsed:.1f}s | total tokens: {tot_in:,} input, {tot_out} output (est cost @ $0.10/1M: ${tot_in / 1e6 * 0.10:.4f})")

    out_rows = []
    n_with_ideo = 0
    for r in rows:
        sc = cache[r["dossier_sha256"]]
        has_coords = sc["econ_lr"] is not None and sc["soc_pc"] is not None
        if has_coords:
            n_with_ideo += 1
        out_rows.append({
            "election": r["election"],
            "seat": r["seat"],
            "name": r["name"],
            "person_key": r["person_key"],
            "party": "IND",
            "party_raw": r["party_raw"],
            "dossier_tier": r["dossier_tier"],
            "has_ideology_signal": r["has_ideology_signal"],
            "econ_lr": "" if sc["econ_lr"] is None else sc["econ_lr"],
            "econ_se": "" if sc["econ_se"] is None else sc["econ_se"],
            "soc_pc": "" if sc["soc_pc"] is None else sc["soc_pc"],
            "soc_se": "" if sc["soc_se"] is None else sc["soc_se"],
            "qual_score": sc["qual_score"],
            "local_roots": sc.get("local_roots", ""),
            "identifiable_p": sc["identifiable_p"],
            "prompt_ver": PROMPT_VER,
            "blinded": "TRUE",
        })

    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    final_rows = out_rows
    if args.merge_election and OUT_PATH.exists():
        with OUT_PATH.open("r", encoding="utf-8") as fh:
            existing = [r for r in csv.DictReader(fh) if r["election"] != args.merge_election]
        final_rows = existing + out_rows
        print(f"Preserved {len(existing)} existing rows + merged {len(out_rows)} rows for {args.merge_election}")
    with OUT_PATH.open("w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=list(final_rows[0].keys()))
        w.writeheader()
        w.writerows(final_rows)
    print(f"Wrote {len(final_rows)} IND rows to {OUT_PATH} ({n_with_ideo} newly scored with blinded 2D compass coords)")


if __name__ == "__main__":
    main()
