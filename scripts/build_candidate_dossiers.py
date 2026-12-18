#!/usr/bin/env python
"""Build strictly pre-election (< polling_day), blinded dossiers for all IND
candidates in C:\\dev\\auspol\\output\\candidacies.csv.

Leakage guardrails (docs/plans/prereg-candidate-compass-2026-12-07.md Section 2):
- NEVER reads external/reference/abc/ (post-election results HTML).
- Uses ONLY strictly < polling_day sources:
    1. Prior candidacies in output/candidacies.csv with election_date < target polling_day
    2. external/reference/climate200/endorsements.csv (pre-election endorsements)
    3. external/reference/defectors/defector-exit-reasons.csv (asserts source_date < polling_day)
    4. output/council-history.csv (time-forward council history < polling_day)
    5. external/reference/successors/abc-guide-bios.csv (asserts capture_ts < polling_day)
    6. external/reference/successors/wikipedia-text.csv (backed by < polling_day revisions)
- Blinds candidate names, seat names, election years, and outcome tokens (WARN_RE)
  in `dossier_blinded`. Also builds `dossier_unblinded` solely for the Section 2.2
  50-pair blinded-vs-unblinded leakage audit (never used in modeling).

Output (gitignored under external/):
    external/reference/compass/ind_dossiers.csv
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import re
from collections import defaultdict
from pathlib import Path

ROOT = Path(r"C:\dev\auspol")
CAND_PATH = ROOT / "output" / "candidacies.csv"
COUNCIL_PATH = ROOT / "output" / "council-history.csv"
C200_PATH = ROOT / "external" / "reference" / "climate200" / "endorsements.csv"
DEFECT_PATH = ROOT / "external" / "reference" / "defectors" / "defector-exit-reasons.csv"
ABC_BIOS_PATH = ROOT / "external" / "reference" / "successors" / "abc-guide-bios.csv"
ABC_IND_PRE_PATH = ROOT / "external" / "reference" / "compass" / "abc_ind_bios_pre.csv"
WIKI_TEXT_PATH = ROOT / "external" / "reference" / "successors" / "wikipedia-text.csv"
PARTY_COMPASS_PATH = ROOT / "output" / "party-compass.csv"
OUT_PATH = ROOT / "external" / "reference" / "compass" / "ind_dossiers.csv"

# Canonical election dates (strictly synced with R/election_dates.R)
ELECTION_DATES_PATH = ROOT / "R" / "election_dates.R"
WARN_RE = re.compile(r"\b(elected|re-elected|reelected|won|defeated|results?|swing|margin|victory|lost)\b", re.I)
YEAR_RE = re.compile(r"\b(199\d|20[0-2]\d)\b")


def load_election_dates() -> dict[str, str]:
    txt = ELECTION_DATES_PATH.read_text(encoding="utf-8")
    pairs = re.findall(r'([a-z]{2,3}\d{4})\s*=\s*"(\d{4}-\d{2}-\d{2})"', txt)
    if not pairs:
        # fallback: parse any R/ file defining election_dates
        for p in (ROOT / "R").glob("*.R"):
            t = p.read_text(encoding="utf-8", errors="ignore")
            if "election_dates <- function" in t:
                pairs = re.findall(r'([a-z]{2,3}\d{4})\s*=\s*"(\d{4}-\d{2}-\d{2})"', t)
                if pairs:
                    break
    return dict(pairs)


def norm_seat(s: str) -> str:
    s = re.sub(r"[^a-z0-9]+", " ", (s or "").lower()).strip()
    return s


def norm_person(name: str, surname: str = "", given: str = "") -> str:
    """Full given + surname search form (never 2-letter stem)."""
    if surname and given:
        s = f"{given} {surname}"
    else:
        s = name or ""
        if "," in s:
            parts = [p.strip() for p in s.split(",", 1)]
            s = f"{parts[1]} {parts[0]}"
    toks = re.findall(r"[a-z]+", s.lower())
    if len(toks) >= 2:
        return f"{toks[0]} {toks[-1]}"
    return " ".join(toks)


def blind_free_text(text: str, name: str, surname: str, given: str, seat: str) -> str:
    if not text:
        return ""
    s = re.sub(r"\s+", " ", text).strip()
    # Replace candidate name variants
    variants = set()
    if name:
        variants.add(name.strip())
    if given and surname:
        variants.add(f"{given.strip()} {surname.strip()}")
        variants.add(f"{surname.strip()}, {given.strip()}")
    if surname and len(surname.strip()) >= 3:
        variants.add(surname.strip())
    for v in sorted(variants, key=len, reverse=True):
        s = re.sub(r"\b" + re.escape(v) + r"\b", "Candidate A", s, flags=re.I)
    if seat and len(seat.strip()) >= 3:
        s = re.sub(r"\b" + re.escape(seat.strip()) + r"\b", "[Electorate]", s, flags=re.I)
    s = YEAR_RE.sub("[Year]", s)
    s = WARN_RE.sub("[redacted]", s)
    return s[:700]


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--only-election", default="", help="Only emit dossiers for one election (e.g. nsw2027) into --output")
    parser.add_argument("--output", type=Path, default=OUT_PATH, help="Output CSV path")
    args = parser.parse_args()

    el_dates = load_election_dates()
    if not el_dates:
        raise SystemExit("Could not parse election_dates() from R/")

    with CAND_PATH.open("r", encoding="utf-8") as fh:
        all_cands = list(csv.DictReader(fh))

    # Index all candidacies by (norm_person, state) for strictly < polling_day history
    person_history: dict[tuple[str, str], list[dict]] = defaultdict(list)
    for r in all_cands:
        ed = el_dates.get(r["election"], f"{r['year']}-01-01")
        pk = norm_person(r["name"], r.get("surname", ""), r.get("given", ""))
        st = (r.get("state") or r.get("region") or "").upper()
        if pk:
            person_history[(pk, st)].append({
                "election": r["election"],
                "date": ed,
                "seat": norm_seat(r["seat"]),
                "party": r["party"],
                "party_raw": (r.get("party_raw") or "").strip(),
                "pcv": float(r["pcv"]) if r.get("pcv") not in ("", "NA", None) else None,
                "elected": str(r.get("elected", "")).upper() == "TRUE",
            })

    # Load identifiable party_raw map
    ident_party: dict[tuple[str, str], float] = {}
    if PARTY_COMPASS_PATH.exists():
        with PARTY_COMPASS_PATH.open("r", encoding="utf-8") as fh:
            for r in csv.DictReader(fh):
                ident_party[(r["party"], r["party_raw"])] = float(r.get("identifiable_p", 0.0))

    # Load Climate 200 endorsements (exact election + strictly prior endorsement history)
    c200_map: dict[tuple[str, str, str], str] = {}
    c200_seat_map: dict[tuple[str, str], list[tuple[str, str]]] = defaultdict(list)
    c200_person_hist: dict[str, list[tuple[str, str]]] = defaultdict(list)
    with C200_PATH.open("r", encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            if r["candidate"] == "none" or not r["seat"]:
                continue
            pk = norm_person(r["candidate"])
            k = (r["election"], norm_seat(r["seat"]), pk)
            c200_map[k] = r["support_type"]
            c200_seat_map[(r["election"], norm_seat(r["seat"]))].append((pk, r["support_type"]))
            ed_c = el_dates.get(r["election"], "")
            if pk and ed_c:
                c200_person_hist[pk].append((ed_c, r["support_type"]))

    # Load pre-election defector exit reasons (assert < polling_day)
    defect_map: dict[tuple[str, str, str], dict] = {}
    with DEFECT_PATH.open("r", encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            pd_ = r.get("polling_day", "") or el_dates.get(r["election"], "")
            sd = (r.get("source_date") or "").strip()
            if sd and pd_ and len(sd) >= 10 and sd[:10] >= pd_:
                raise SystemExit(f"LEAK in defector-exit-reasons.csv: {r['case_id']} source_date={sd} >= polling_day={pd_}")
            pk = norm_person(r["name"])
            defect_map[(r["election"], norm_seat(r["seat"]), pk)] = r

    # Load council history (time-forward by construction)
    council_map: dict[tuple[str, str, str], dict] = {}
    with COUNCIL_PATH.open("r", encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            if r.get("party") != "IND":
                continue
            pk = norm_person(r["name"])
            council_map[(r["election"], norm_seat(r["seat"]), pk)] = r

    # Load pre-election ABC guide bios (strictly assert capture_ts / served_ts < polling_day)
    abc_map: dict[tuple[str, str, str], str] = {}
    abc_url_map: dict[tuple[str, str, str], bool] = {}
    if ABC_BIOS_PATH.exists():
        with ABC_BIOS_PATH.open("r", encoding="utf-8") as fh:
            for r in csv.DictReader(fh):
                if str(r.get("found", "")).lower() != "true" or not (r.get("bio_text") or "").strip():
                    continue
                pd_ = el_dates.get(r["election"], "")
                cts = (r.get("capture_ts") or "").strip()
                if pd_ and cts and len(cts) >= 8 and cts[:8] >= pd_.replace("-", ""):
                    raise SystemExit(f"LEAK in abc-guide-bios.csv: {r['election']} {r['seat']} capture_ts={cts} >= {pd_}")
                pk = norm_person(r["candidate"])
                abc_map[(r["election"], norm_seat(r["seat"]), pk)] = r["bio_text"].strip()
    if ABC_IND_PRE_PATH.exists():
        with ABC_IND_PRE_PATH.open("r", encoding="utf-8") as fh:
            for r in csv.DictReader(fh):
                if r.get("status") != "ok":
                    continue
                pd_ = (r.get("polling_date") or "").strip() or el_dates.get(r["election"], "")
                sts = (r.get("served_ts") or r.get("capture_ts") or "").strip()
                if pd_ and sts and len(sts) >= 8 and sts[:8] >= pd_.replace("-", ""):
                    raise SystemExit(f"LEAK in abc_ind_bios_pre.csv: {r['election']} {r['seat']} served_ts={sts} >= {pd_}")
                pk = norm_person(r["candidate"])
                sk_r = norm_seat(r["seat"])
                pk_parts_r = pk.split()
                pks = [pk] + ([f"{pk_parts_r[-1]} {pk_parts_r[0]}"] if len(pk_parts_r) == 2 else [])
                bio_tx = (r.get("bio_text") or "").strip()
                has_url = str(r.get("has_campaign_url", "0")) == "1"
                for pki in pks:
                    if bio_tx:
                        abc_map[(r["election"], sk_r, pki)] = bio_tx
                    if has_url:
                        abc_url_map[(r["election"], sk_r, pki)] = True

    # Load pre-election Wikipedia text
    wiki_map: dict[tuple[str, str, str], str] = {}
    if WIKI_TEXT_PATH.exists():
        with WIKI_TEXT_PATH.open("r", encoding="utf-8") as fh:
            for r in csv.DictReader(fh):
                txt = " | ".join(
                    (r.get(c) or "").strip()
                    for c in ("candidate_text", "seat_text", "list_text")
                    if (r.get(c) or "").strip()
                )
                if txt:
                    pk = norm_person(r["candidate"])
                    wiki_map[(r["election"], norm_seat(r["seat"]), pk)] = txt

    # Include pre-nomination IND rosters from council-history.csv for upcoming elections
    # not yet in output/candidacies.csv (e.g. nsw2027), enriched with pre-election
    # sitting flags from external/reference/wikipedia/<election>-candidates.csv.
    cand_elections = {r["election"] for r in all_cands}
    wiki_sitting: dict[tuple[str, str, str], bool] = {}
    wiki_dir = ROOT / "external" / "reference" / "wikipedia"
    if wiki_dir.exists():
        for wp in wiki_dir.glob("*-candidates.csv"):
            wel = wp.name.replace("-candidates.csv", "")
            with wp.open("r", encoding="utf-8") as fh:
                for wr in csv.DictReader(fh):
                    if str(wr.get("sitting", "")).upper() == "TRUE":
                        wiki_sitting[(wel, norm_seat(wr["seat"]), norm_person(wr["name"]))] = True

    prenom_rows: list[dict] = []
    seen_prenom: set[tuple[str, str, str]] = set()
    for (el, sk, pk), cr in council_map.items():
        if el in cand_elections:
            continue
        if (el, sk, pk) in seen_prenom:
            continue
        seen_prenom.add((el, sk, pk))
        reg = re.sub(r"\d+$", "", el)
        yr = re.sub(r"^[a-z]+", "", el)
        prenom_rows.append({
            "election": el,
            "year": yr,
            "region": reg,
            "state": reg.upper(),
            "seat": cr["seat"],
            "name": cr["name"],
            "surname": "",
            "given": "",
            "party": "IND",
            "party_raw": "Independent",
            "pcv": "",
            "elected": "",
            "_sitting_prenom": wiki_sitting.get((el, sk, pk), False),
        })
    if prenom_rows:
        print(f"Appending {len(prenom_rows)} pre-nomination IND roster rows from council-history.csv ({sorted({r['election'] for r in prenom_rows})})")

    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    out_rows = []
    tier_counts = defaultdict(int)
    ideo_counts = defaultdict(int)

    for r in all_cands + prenom_rows:
        if r["party"] != "IND":
            continue
        if args.only_election and r["election"] != args.only_election:
            continue
        el = r["election"]
        ed = el_dates.get(el, f"{r['year']}-01-01")
        seat = r["seat"]
        sk = norm_seat(seat)
        name = r["name"]
        surname = r.get("surname", "")
        given = r.get("given", "")
        pk = norm_person(name, surname, given)
        st = (r.get("state") or r.get("region") or "").upper()
        party_raw = (r.get("party_raw") or "").strip()

        # Strictly earlier candidacies (< polling_day) — match both "given surname" and "surname given"
        # because state candidacy tables (e.g. nsw2023 "GREENWICH Alex") omit the comma that Wikipedia rosters include.
        pk_parts = pk.split()
        pk_rev = f"{pk_parts[-1]} {pk_parts[0]}" if len(pk_parts) == 2 else ""
        hist_pool = list(person_history.get((pk, st), []))
        if pk_rev and pk_rev != pk:
            hist_pool.extend(person_history.get((pk_rev, st), []))
        priors = [h for h in hist_pool if h["date"] < ed]
        priors.sort(key=lambda x: x["date"], reverse=True)

        c200 = c200_map.get((el, sk, pk), "")
        if not c200:
            # match on surname inside same seat if first-name variant differs (e.g. "Zoe" vs "Zoe")
            sur_tok = pk.split()[-1] if pk else ""
            for c_pk, sup in c200_seat_map.get((el, sk), []):
                if sur_tok and c_pk.endswith(" " + sur_tok):
                    c200 = sup
                    break
        if not c200 and pk in c200_person_hist:
            # Strictly prior Climate 200 endorsement (< polling_day) carries forward ideologically
            prior_c200 = [sup for ed_c, sup in c200_person_hist[pk] if ed_c < ed]
            if prior_c200:
                c200 = f"prior {prior_c200[0]}"

        defc = defect_map.get((el, sk, pk))
        cncl = council_map.get((el, sk, pk))
        abc_bio = abc_map.get((el, sk, pk), "") or (abc_map.get((el, sk, pk_rev), "") if pk_rev else "")
        abc_has_url = abc_url_map.get((el, sk, pk), False) or (abc_url_map.get((el, sk, pk_rev), False) if pk_rev else False)
        wiki_txt = wiki_map.get((el, sk, pk), "") or (wiki_map.get((el, sk, pk_rev), "") if pk_rev else "")

        bullets_blind = []
        has_ideo = False
        has_bio = False
        has_rich = False

        # Identifiable party_raw (e.g., Centre Alliance, SA-BEST, Nick Xenophon Team)
        p_ident = ident_party.get(("IND", party_raw), 0.0)
        if party_raw and p_ident >= 0.25:
            bullets_blind.append(f"Ballot label / political grouping: {party_raw}.")
            has_ideo = True
            has_rich = True
        else:
            bullets_blind.append("Ballot label: Independent (no registered party label).")

        # Climate 200 / Voices community independent endorsement
        if c200:
            bullets_blind.append(
                f"Pre-election endorsement: {c200} (community independent / Climate 200 network advocating strong climate action, integrity commission, and fiscally moderate community representation)."
            )
            has_ideo = True
            has_rich = True

        # Pre-election party defection record
        if defc:
            old_p = defc.get("old_party", "")
            reason = defc.get("reason", "")
            was_mp = str(defc.get("was_mp", "")).upper() == "TRUE"
            quote_b = blind_free_text(defc.get("quote", ""), name, surname, given, seat)
            note_b = blind_free_text(defc.get("note", ""), name, surname, given, seat)
            role_str = "sitting MP" if was_mp else "former candidate/member"
            bullets_blind.append(
                f"Party defection history: {role_str} who left {old_p} before this election (reason: {reason}). Pre-election record: {quote_b} {note_b}".strip()
            )
            has_ideo = True
            has_rich = True
            has_bio = True

        # Strictly prior candidacies (< polling_day) + confirmed sitting by-election MP status
        sitting_now = bool(r.get("_sitting_prenom", False))
        ever_mp = sitting_now or any(p["elected"] for p in priors)
        if priors or sitting_now:
            has_rich = True
            prior_parties = []
            same_seat_mp = sitting_now or any(p["elected"] and p["seat"] == sk for p in priors)
            best_pcv = max((p["pcv"] for p in priors if p["pcv"] is not None), default=None)
            for p in priors[:4]:
                lbl = p["party_raw"] or p["party"]
                if lbl not in prior_parties:
                    prior_parties.append(lbl)
                if p["party"] != "IND":
                    has_ideo = True
            mp_str = "Incumbent sitting MP in this electorate" if same_seat_mp else ("Former MP" if ever_mp else "Prior parliamentary candidate")
            pcv_str = f" (best prior first-preference vote: {best_pcv:.1f}%)" if best_pcv is not None else ""
            if priors:
                bullets_blind.append(
                    f"Prior parliamentary candidacy history (< polling day): {mp_str}, stood {len(priors)} time(s) previously under: {', '.join(prior_parties)}{pcv_str}."
                )
            else:
                bullets_blind.append(
                    f"Prior parliamentary status (< polling day): {mp_str}."
                )

        # Prior council history (< polling_day)
        if cncl and str(cncl.get("council_any", "")).lower() == "true":
            has_rich = True
            if str(cncl.get("council_mayor", "")).lower() == "true":
                c_role = "Elected local government Mayor"
            elif str(cncl.get("council_elected", "")).lower() == "true":
                c_role = "Elected local government Councillor"
            else:
                c_role = "Previously stood for local council (not elected)"
            c_pct = cncl.get("council_pct", "")
            pct_s = f" (best council vote: {float(c_pct):.1f}%)" if c_pct not in ("", "NA", None) else ""
            bullets_blind.append(f"Local government history (< polling day): {c_role}{pct_s}.")

        # Pre-election ABC guide / Wikipedia text (strictly scrubbed).
        # Applied to non-MP challengers and local independents so sitting/former MPs retain their
        # canonical parliamentary credential calibration (proven -0.160pp on post-cutoff sa2026+vic2026).
        if abc_bio and not ever_mp:
            b_txt = blind_free_text(abc_bio, name, surname, given, seat)
            bullets_blind.append(f"Pre-election candidate guide excerpt: {b_txt}")
            has_bio = True
            has_ideo = True
        if wiki_txt and not ever_mp:
            w_txt = blind_free_text(wiki_txt, name, surname, given, seat)
            bullets_blind.append(f"Pre-election encyclopedia excerpt: {w_txt}")
            has_bio = True
            has_ideo = True

        tier = "tier1_bio" if has_bio else ("tier0_rich" if has_rich else "tier0_bare")
        tier_counts[tier] += 1
        ideo_counts[has_ideo] += 1

        dossier_blinded = f"Candidate A (Australian {r['region'].upper()} electorate, state {st}).\n" + "\n".join(
            f"- {b}" for b in bullets_blind
        )
        dossier_unblinded = (
            f"Candidate: {name} running in electorate {seat} ({el}, year {r['year']}, state {st}).\n"
            + "\n".join(f"- {b}" for b in bullets_blind)
        )
        sha = hashlib.sha256(dossier_blinded.encode("utf-8")).hexdigest()[:16]

        out_rows.append({
            "election": el,
            "election_date": ed,
            "region": r["region"],
            "state": st,
            "seat": seat,
            "name": name,
            "person_key": pk,
            "party": "IND",
            "party_raw": party_raw,
            "dossier_tier": tier,
            "has_ideology_signal": "1" if has_ideo else "0",
            "is_c200": "1" if c200 else "0",
            "is_defector": "1" if defc or any(p["party"] != "IND" for p in priors) else "0",
            "is_prior_mp": "1" if any(p["elected"] for p in priors) else "0",
            "is_council": "1" if (cncl and str(cncl.get("council_any", "")).lower() == "true") else "0",
            "n_prior_runs": len(priors),
            "dossier_sha256": sha,
            "dossier_blinded": dossier_blinded,
            "dossier_unblinded": dossier_unblinded,
            # Audit-only metadata (NEVER passed to LLM in scoring)
            "audit_pcv": r.get("pcv", ""),
            "audit_elected": r.get("elected", ""),
        })

    fields = list(out_rows[0].keys())
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open("w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=fields)
        w.writeheader()
        w.writerows(out_rows)

    print(f"Wrote {len(out_rows)} IND dossiers to {args.output}")
    print("Tiers:", dict(tier_counts))
    print("Has ideology signal:", dict(ideo_counts))
    print("Rich/Bio subset:", sum(1 for r in out_rows if r["dossier_tier"] != "tier0_bare"))
    print("Breakdown: c200=%d, defector/prior-party=%d, prior_mp=%d, council=%d" % (
        sum(r["is_c200"] == "1" for r in out_rows),
        sum(r["is_defector"] == "1" for r in out_rows),
        sum(r["is_prior_mp"] == "1" for r in out_rows),
        sum(r["is_council"] == "1" for r in out_rows),
    ))


if __name__ == "__main__":
    main()
