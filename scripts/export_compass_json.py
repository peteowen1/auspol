#!/usr/bin/env python
"""Export interactive 2D political compass JSON artifacts for inthegame-blog
(Phase 3 of docs/plans/prereg-candidate-compass-2026-12-07.md).

Writes sibling JSON artifacts (gitignored under output/, ready for R2 upload):
  - output/compass-vic2026.json
  - output/compass-nsw2027.json
  - output/compass-fed2025.json
"""

from __future__ import annotations

import argparse
import csv
import datetime
import json
import re
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CAND_CSV = ROOT / "output" / "candidacies.csv"
PARTY_COMPASS_CSV = ROOT / "output" / "party-compass.csv"
IND_COMPASS_CSV = ROOT / "output" / "ind-compass.csv"
NSW2027_CSV = ROOT / "external" / "reference" / "wikipedia" / "nsw2027-candidates.csv"
OUT_DIR = ROOT / "output"

ANCHORS = [
    {"id": "anchor_vs", "label": "Victorian Socialists", "econ": -0.95, "soc": -0.90},
    {"id": "anchor_grn", "label": "Australian Greens", "econ": -0.75, "soc": -0.88},
    {"id": "anchor_alp_left", "label": "ALP Left", "econ": -0.45, "soc": -0.50},
    {"id": "anchor_alp_main", "label": "ALP Mainstream", "econ": -0.25, "soc": -0.25},
    {"id": "anchor_teal", "label": "Teal / C200 IND", "econ": 0.15, "soc": -0.68},
    {"id": "anchor_dem", "label": "Centrist Minor", "econ": -0.05, "soc": -0.35},
    {"id": "anchor_lib_mod", "label": "Liberal Moderate", "econ": 0.45, "soc": -0.05},
    {"id": "anchor_lib_con", "label": "Liberal Conservative", "econ": 0.65, "soc": 0.55},
    {"id": "anchor_nat", "label": "Nationals", "econ": 0.20, "soc": 0.62},
    {"id": "anchor_kap", "label": "Katter's Australian Party", "econ": -0.15, "soc": 0.72},
    {"id": "anchor_ldp", "label": "Libertarian / LDP", "econ": 0.92, "soc": -0.10},
    {"id": "anchor_ff", "label": "Family First", "econ": 0.35, "soc": 0.90},
    {"id": "anchor_onp", "label": "One Nation", "econ": 0.25, "soc": 0.92},
]


def norm_key(s: str) -> str:
    return re.sub(r"[^a-z0-9]+", " ", (s or "").lower()).strip()


def load_party_maps():
    exact: dict[tuple[str, str], dict] = {}
    by_raw: dict[str, dict] = {}
    with PARTY_COMPASS_CSV.open("r", encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            rec = {
                "party": r["party"],
                "party_raw": r["party_raw"],
                "econ": round(float(r["econ_lr"]), 3),
                "soc": round(float(r["soc_pc"]), 3),
                "econ_se": round(float(r["econ_se"]), 3),
                "soc_se": round(float(r["soc_se"]), 3),
                "identifiable_p": round(float(r["identifiable_p"]), 3),
            }
            exact[(r["party"], r["party_raw"])] = rec
            rk = norm_key(r["party_raw"])
            if rk not in by_raw or rec["identifiable_p"] > by_raw[rk]["identifiable_p"]:
                by_raw[rk] = rec
    return exact, by_raw


def load_ind_map():
    out: dict[tuple[str, str, str], dict] = {}
    if not IND_COMPASS_CSV.exists():
        return out
    with IND_COMPASS_CSV.open("r", encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            out[(r["election"], norm_key(r["seat"]), norm_key(r["name"]))] = {
                "econ": None if r["econ_lr"] == "" else round(float(r["econ_lr"]), 3),
                "soc": None if r["soc_pc"] == "" else round(float(r["soc_pc"]), 3),
                "econ_se": None if r["econ_se"] == "" else round(float(r["econ_se"]), 3),
                "soc_se": None if r["soc_se"] == "" else round(float(r["soc_se"]), 3),
                "qual": round(float(r["qual_score"]), 3),
                "dossier_tier": r["dossier_tier"],
            }
    return out


def export_election_from_candidacies(election: str, exact_party, by_raw_party, ind_map) -> Path:
    seats: dict[str, list[dict]] = defaultdict(list)
    with CAND_CSV.open("r", encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            if r["election"] != election:
                continue
            seat = r["seat"]
            party = r["party"]
            party_raw = (r.get("party_raw") or "").strip()
            name = r["name"]
            ind_rec = ind_map.get((election, norm_key(seat), norm_key(name))) if party == "IND" else None
            p_rec = exact_party.get((party, party_raw)) or by_raw_party.get(norm_key(party_raw))
            if ind_rec and ind_rec["econ"] is not None:
                entry = {
                    "name": name, "party": party, "party_raw": party_raw or "Independent",
                    "econ": ind_rec["econ"], "soc": ind_rec["soc"],
                    "econ_se": ind_rec["econ_se"], "soc_se": ind_rec["soc_se"],
                    "qual": ind_rec["qual"], "dossier_tier": ind_rec["dossier_tier"],
                }
            elif p_rec and p_rec["identifiable_p"] >= 0.25:
                entry = {
                    "name": name, "party": party, "party_raw": party_raw,
                    "econ": p_rec["econ"], "soc": p_rec["soc"],
                    "econ_se": p_rec["econ_se"], "soc_se": p_rec["soc_se"],
                    "qual": ind_rec["qual"] if ind_rec else None,
                    "dossier_tier": "party_raw",
                }
            else:
                entry = {
                    "name": name, "party": party, "party_raw": party_raw or party,
                    "econ": None, "soc": None, "econ_se": None, "soc_se": None,
                    "qual": ind_rec["qual"] if ind_rec else None,
                    "dossier_tier": ind_rec["dossier_tier"] if ind_rec else "unscored",
                }
            seats[seat].append(entry)

    payload = {
        "election": election,
        "generated_at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "axes": {
            "econ": {"min": -1.0, "max": 1.0, "neg_label": "Economic Left", "pos_label": "Economic Right"},
            "soc": {"min": -1.0, "max": 1.0, "neg_label": "Progressive / Pro-Climate", "pos_label": "Conservative / Populist"},
        },
        "anchors": ANCHORS,
        "n_seats": len(seats),
        "n_candidates": sum(len(v) for v in seats.values()),
        "n_positioned": sum(1 for v in seats.values() for c in v if c["econ"] is not None),
        "seats": dict(sorted(seats.items())),
    }
    out_f = OUT_DIR / f"compass-{election}.json"
    out_f.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(f"Wrote {out_f}: {payload['n_seats']} seats, {payload['n_positioned']}/{payload['n_candidates']} positioned")
    return out_f


def export_nsw2027(by_raw_party, out_path: Path | None = None) -> Path:
    seats: dict[str, list[dict]] = defaultdict(list)
    if NSW2027_CSV.exists():
        with NSW2027_CSV.open("r", encoding="utf-8") as fh:
            for r in csv.DictReader(fh):
                seat = r["seat"].strip()
                name = r["name"].strip()
                party_raw = r["party_raw"].strip()
                p_rec = by_raw_party.get(norm_key(party_raw))
                if p_rec and p_rec["identifiable_p"] >= 0.25:
                    entry = {
                        "name": name, "party": p_rec["party"], "party_raw": party_raw,
                        "sitting": r.get("sitting", "") == "TRUE",
                        "econ": p_rec["econ"], "soc": p_rec["soc"],
                        "econ_se": p_rec["econ_se"], "soc_se": p_rec["soc_se"],
                        "dossier_tier": "party_raw",
                    }
                else:
                    entry = {
                        "name": name, "party": "IND" if "indep" in party_raw.lower() else "OTH",
                        "party_raw": party_raw, "sitting": r.get("sitting", "") == "TRUE",
                        "econ": None, "soc": None, "econ_se": None, "soc_se": None,
                        "dossier_tier": "pending_dossier",
                    }
                seats[seat].append(entry)
    payload = {
        "election": "nsw2027",
        "generated_at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "axes": {
            "econ": {"min": -1.0, "max": 1.0, "neg_label": "Economic Left", "pos_label": "Economic Right"},
            "soc": {"min": -1.0, "max": 1.0, "neg_label": "Progressive / Pro-Climate", "pos_label": "Conservative / Populist"},
        },
        "anchors": ANCHORS,
        "n_seats": len(seats),
        "n_candidates": sum(len(v) for v in seats.values()),
        "n_positioned": sum(1 for v in seats.values() for c in v if c["econ"] is not None),
        "seats": dict(sorted(seats.items())),
    }
    out_f = out_path if out_path is not None else (OUT_DIR / "compass-nsw2027.json")
    out_f.parent.mkdir(parents=True, exist_ok=True)
    out_f.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(f"Wrote {out_f}: {payload['n_seats']} seats, {payload['n_positioned']}/{payload['n_candidates']} positioned")
    return out_f


def main() -> None:
    ap = argparse.ArgumentParser(description="Export 2D political compass JSON artifacts.")
    ap.add_argument("--election", choices=["fed2025", "vic2026", "nsw2027", "all"], default="all")
    ap.add_argument("--output", type=Path, default=None, help="Optional output path when --election is a single election")
    args = ap.parse_args()

    exact_party, by_raw_party = load_party_maps()
    if args.election == "nsw2027":
        export_nsw2027(by_raw_party, out_path=args.output)
        return
    ind_map = load_ind_map()
    if args.election == "all":
        export_election_from_candidacies("fed2025", exact_party, by_raw_party, ind_map)
        export_election_from_candidacies("vic2026", exact_party, by_raw_party, ind_map)
        export_nsw2027(by_raw_party)
    else:
        out_f = export_election_from_candidacies(args.election, exact_party, by_raw_party, ind_map)
        if args.output is not None and args.output.resolve() != out_f.resolve():
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_text(out_f.read_text(encoding="utf-8"), encoding="utf-8")


if __name__ == "__main__":
    main()
