"""Parse external/reference/nsw/tallyroom-NSW-2023-LA-2CP-Pollingplace.xlsx into
output/booths/nsw2023-booth-tcp.csv and output/booths-nsw2023-2cp.csv for live
NSW OPV election-night replay, plus output/booths/nsw2023-booth-exh.csv (true
per-booth exhausted counts for OPV verification).

Usage:
  python scripts/build_nsw2023_booth_tcp.py
"""
from __future__ import annotations

import csv
import re
from pathlib import Path

import openpyxl

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "external" / "reference" / "nsw" / "tallyroom-NSW-2023-LA-2CP-Pollingplace.xlsx"
OUT_TCP = ROOT / "output" / "booths" / "nsw2023-booth-tcp.csv"
OUT_2CP = ROOT / "output" / "booths-nsw2023-2cp.csv"
OUT_EXH = ROOT / "output" / "booths" / "nsw2023-booth-exh.csv"

PARTY_MAP = {
    "ALP": "Australian Labor Party",
    "LIB": "Liberal",
    "NAT": "National Party",
    "GRN": "The Greens",
    "IND": "Independent",
    "ONP": "Pauline Hanson's One Nation",
    "SFF": "Shooters, Fishers and Farmers",
    "AJP": "Animal Justice Party",
    "LDP": "Liberal Democratic Party",
    "SAP": "Sustainable Australia Party",
}


def classify_vote_type(pp_name: str) -> str:
    low = pp_name.strip().lower()
    if "postal" in low:
        return "postal"
    if "absent" in low:
        return "absent"
    if "enrolment" in low or "provisional" in low:
        return "provisional"
    if "declared" in low or "ivote" in low:
        return "other"
    if "pre-poll" in low or "prepoll" in low or "early voting" in low or "evc" in low or "mobile" in low:
        return "early"
    return "ordinary"


def main() -> None:
    if not SRC.exists():
        raise SystemExit(f"Missing {SRC}")
    OUT_TCP.parent.mkdir(parents=True, exist_ok=True)
    wb = openpyxl.load_workbook(SRC, read_only=True)
    ws = wb.active

    tcp_rows: list[dict] = []
    exh_rows: list[dict] = []
    headers: list[str] | None = None
    for row in ws.iter_rows(values_only=True):
        if headers is None:
            headers = [str(c).strip() for c in row]
            continue
        rec = dict(zip(headers, row))
        dist = str(rec.get("district_name") or "").strip()
        pp = str(rec.get("pp_name") or "").strip()
        pcode = str(rec.get("party_code") or "").strip().upper()
        cand = str(rec.get("candidate_name") or "").strip()
        votes = int(rec.get("votes") or 0)
        if not dist or not pp:
            continue
        vtype = classify_vote_type(pp)
        if pcode == "EXH" or cand.lower() == "exhausted":
            exh_rows.append({"district": dist, "booth": pp, "vote_type": vtype, "exhausted_votes": votes})
            continue
        if pcode in ("INF", "INFORMAL") or cand.lower() == "informal":
            continue
        party_raw = PARTY_MAP.get(pcode, pcode or "Other")
        tcp_rows.append(
            {
                "district": dist,
                "booth": pp,
                "vote_type": vtype,
                "party_raw": party_raw,
                "candidate": cand,
                "votes": votes,
            }
        )

    for out_p in (OUT_TCP, OUT_2CP):
        with out_p.open("w", encoding="utf-8", newline="") as fh:
            w = csv.DictWriter(fh, fieldnames=["district", "booth", "vote_type", "party_raw", "candidate", "votes"])
            w.writeheader()
            w.writerows(tcp_rows)

    with OUT_EXH.open("w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=["district", "booth", "vote_type", "exhausted_votes"])
        w.writeheader()
        w.writerows(exh_rows)

    n_dist = len({r["district"] for r in tcp_rows})
    tot_2cp = sum(r["votes"] for r in tcp_rows)
    tot_exh = sum(r["exhausted_votes"] for r in exh_rows)
    print(
        f"NTN1 wrote {len(tcp_rows):,} 2CP rows ({n_dist} districts, {tot_2cp:,} live votes) "
        f"and {len(exh_rows):,} EXH rows ({tot_exh:,} exhausted, {100 * tot_exh / max(1, tot_2cp + tot_exh):.1f}%)"
    )


if __name__ == "__main__":
    main()
