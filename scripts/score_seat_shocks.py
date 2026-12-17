# /// script
# requires-python = ">=3.10"
# dependencies = [
#   "google-genai",
# ]
# ///
"""Strictly blinded pre-election local-shock & incumbent-trouble classifier via gemini-decision-2.

Scores pre-election seat/incumbent incident briefs (strictly dated < polling_day,
scrubbed of election years, seat names, candidate names, and post-election outcome
tokens) into calibrated shock probabilities and severity rubrics using
`gemini-decision-2` on `v1beta` `client.decisions.create()`.

Designed for auditing & future integration into seat-level primary/SD shocks
(never wired into `published_flags.R` without strictly time-forward OOS validation).
"""

from __future__ import annotations

import argparse
import csv
import json
import re
from pathlib import Path

from google import genai

ROOT = Path(r"C:\dev\auspol")
WARN_RE = re.compile(r"\b(elected|re-elected|reelected|won|defeated|results?|swing|margin|victory|lost)\b", re.I)
YEAR_RE = re.compile(r"\b(199\d|20[0-2]\d)\b")

SHOCK_SEVERITY_RUBRIC = [
    "No local shock: routine incumbency, normal local campaigning, or minor policy disagreement (0.0)",
    "Low-grade local friction: minor factional preselection contest or routine local controversy without formal sanction (0.25)",
    "Moderate local shock: controversial preselection override, high-profile factional split, or credible local integrity inquiry (0.50)",
    "Severe local shock: party disendorsement/expulsion, ICAC/IBAC adverse finding, or resignation from party room over misconduct (0.75)",
    "Extreme local shock: criminal charges, suspension from parliament, or major corruption scandal dominating local media before polling day (1.0)",
]

SHOCK_TYPE_CRITERIA = {
    "none": "No material local incumbent or candidate shock before polling day.",
    "disendorsement_split": "Party disendorsement, expulsion, preselection scandal, or bitter local party split.",
    "integrity_scandal": "ICAC/IBAC/corruption inquiry, serious misconduct finding, or parliamentary suspension.",
    "criminal_legal": "Criminal charges, conviction, or active serious legal prosecution of the sitting MP or major candidate.",
    "personal_resignation": "Sudden pre-election resignation or scandal-linked retirement leaving an unprepared replacement.",
}

# Historical pre-election calibration cases (strictly pre-polling-day facts, blinded!)
CALIBRATION_CASES: list[dict] = [
    {
        "case_id": "kiama_2023_ctrl",
        "expected_tier": "extreme",
        "brief": (
            "Incumbent MP suspended from Parliament after being charged with serious criminal offences "
            "prior to the election; expelled from former governing party and re-contesting as an Independent "
            "while awaiting trial, with extensive state media coverage before polling day."
        ),
    },
    {
        "case_id": "charlestown_2014_icac",
        "expected_tier": "severe",
        "brief": (
            "Sitting MP resigned from the party room and subsequently resigned from Parliament following "
            "public ICAC hearings regarding prohibited political donations from property developers before the poll."
        ),
    },
    {
        "case_id": "preselection_disendorse",
        "expected_tier": "severe",
        "brief": (
            "Governing party state executive disendorsed its local candidate weeks before nominations closed "
            "after social media controversies surfaced, forcing an emergency replacement candidate."
        ),
    },
    {
        "case_id": "routine_incumbent",
        "expected_tier": "none",
        "brief": (
            "Two-term sitting MP re-contesting for their party after unanimous local preselection; "
            "campaigning on local hospital upgrades, road funding, and cost-of-living relief."
        ),
    },
    {
        "case_id": "mild_preselection_noise",
        "expected_tier": "low",
        "brief": (
            "First-term sitting MP faced a contested local branch preselection challenge from a local councillor "
            "six months before the election and won preselection comfortably with party leadership backing."
        ),
    },
]


def blind_brief(text: str, names: list[str] | None = None) -> str:
    s = re.sub(r"\s+", " ", (text or "")).strip()
    for nm in sorted(set(names or []), key=len, reverse=True):
        if nm and len(nm.strip()) >= 3:
            s = re.sub(r"\b" + re.escape(nm.strip()) + r"\b", "[Redacted]", s, flags=re.I)
    s = YEAR_RE.sub("[Year]", s)
    s = WARN_RE.sub("[outcome_redacted]", s)
    return s[:900]


def score_shock_brief(brief_blinded: str) -> dict:
    client = genai.Client(http_options={"api_version": "v1beta"})
    res = client.decisions.create(
        model="gemini-decision-2",
        input=[{"type": "text", "text": f"Australian electoral seat pre-election brief (blinded):\n{brief_blinded}"}],
        questions={
            "shock_severity": {
                "type": "score",
                "instructions": "Rate the severity of any pre-election local scandal, disendorsement, or incumbent shock described strictly in this brief.",
                "criteria": SHOCK_SEVERITY_RUBRIC,
            },
            "has_material_shock": {
                "type": "noul",
                "instructions": "Does this pre-election brief describe a material local shock (disendorsement, corruption inquiry, criminal charge, or major party split) likely to distort the seat's vote beyond normal statewide swing?",
            },
            "shock_type": {
                "type": "choice",
                "instructions": "Classify the primary category of pre-election local shock described in the brief.",
                "criteria": SHOCK_TYPE_CRITERIA,
            },
        },
    )
    usage = res.usage.model_dump(exclude_none=True) if getattr(res, "usage", None) else {}
    sev = float(res.answers["shock_severity"].score) / 4.0
    prob = float(res.answers["has_material_shock"].noul)
    choice_ans = res.answers["shock_type"]
    top_type = choice_ans.choice if hasattr(choice_ans, "choice") else str(choice_ans)
    return {
        "shock_severity": round(sev, 5),
        "shock_prob": round(prob, 5),
        "shock_type": top_type,
        "in_tok": int(usage.get("total_input_tokens", 0)),
        "out_tok": int(usage.get("total_output_tokens", 0)),
    }


def run_calibration() -> None:
    print("=== Blinded Local-Shock Calibration Audit (gemini-decision-2) ===")
    scores = {}
    for c in CALIBRATION_CASES:
        b = blind_brief(c["brief"])
        r = score_shock_brief(b)
        scores[c["case_id"]] = r
        print(
            f"  {c['case_id']:<25} exp={c['expected_tier']:<8} "
            f"sev={r['shock_severity']:.3f}  p_shock={r['shock_prob']:.3f}  type={r['shock_type']}"
        )
    checks = [
        ("extreme > routine + 0.50", scores["kiama_2023_ctrl"]["shock_severity"] > scores["routine_incumbent"]["shock_severity"] + 0.50),
        ("icac > routine + 0.45", scores["charlestown_2014_icac"]["shock_severity"] > scores["routine_incumbent"]["shock_severity"] + 0.45),
        ("disendorse > mild + 0.25", scores["preselection_disendorse"]["shock_severity"] > scores["mild_preselection_noise"]["shock_severity"] + 0.25),
        ("routine p_shock < 0.15", scores["routine_incumbent"]["shock_prob"] < 0.15),
    ]
    for label, ok in checks:
        print(f"  [{'PASS' if ok else 'FAIL'}] {label}")
    if not all(ok for _, ok in checks):
        raise SystemExit("Local-shock calibration audit failed one or more ordering checks!")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--calibrate", action="store_true", help="Run blinded historical calibration checks")
    parser.add_argument("--input-csv", type=Path, help="Optional CSV with columns: election,seat,party,source_date,polling_day,brief")
    parser.add_argument("--output-csv", type=Path, help="Output CSV path for scored seat shocks")
    args = parser.parse_args()

    if args.calibrate or not args.input_csv:
        run_calibration()

    if args.input_csv:
        rows = list(csv.DictReader(args.input_csv.open("r", encoding="utf-8")))
        out_rows = []
        for r in rows:
            sd = (r.get("source_date") or "").strip()
            pd_ = (r.get("polling_day") or "").strip()
            if sd and pd_ and sd[:10] >= pd_[:10]:
                raise SystemExit(f"LEAKAGE BLOCKED: {r['election']} {r['seat']} source_date={sd} >= polling_day={pd_}")
            b = blind_brief(r.get("brief", ""), names=[r.get("seat", ""), r.get("candidate", "")])
            sc = score_shock_brief(b)
            out_rows.append({
                "election": r["election"],
                "seat": r["seat"],
                "party": r.get("party", ""),
                "shock_severity": sc["shock_severity"],
                "shock_prob": sc["shock_prob"],
                "shock_type": sc["shock_type"],
                "blinded": "TRUE",
            })
        out_p = args.output_csv or (ROOT / "output" / "seat-shocks.csv")
        with out_p.open("w", newline="", encoding="utf-8") as fh:
            w = csv.DictWriter(fh, fieldnames=list(out_rows[0].keys()))
            w.writeheader()
            w.writerows(out_rows)
        print(f"Wrote {len(out_rows)} blinded shock scores to {out_p}")


if __name__ == "__main__":
    main()
