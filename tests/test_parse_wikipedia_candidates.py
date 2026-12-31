"""Regression tests for parse_wikipedia_candidates.py and NSW 2027 election-date parity."""
from __future__ import annotations

import csv
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]


def test_parse_wikipedia_candidates_per_candidate_sitting(tmp_path: pathlib.Path) -> None:
    """Bold sitting markup on one candidate in Other/Coalition must not bleed onto cellmates."""
    wiki = """
== Legislative Assembly ==
{| class="wikitable"
! Electorate
! Held by
! Labor
! Coalition
! Greens
! Family First
! Libertarian
! Other
|-
|[[Electoral district of Sydney|Sydney]]
|Independent
|
|
|Nick Ward
|
|
|'''[[Alex Greenwich]]''' (IND)<br>Saman Iravani (IND)<br>Christopher Thomas (SAP)
|-
|[[Electoral district of Orange|Orange]]
|Independent
|
|'''Marg Applebee''' (NAT)<br>Jane Doe (LIB)
|
|
|
|'''[[Philip Donato]] (IND)'''George Bate (SAP)
|}
== References ==
"""
    src_script = (ROOT / "scripts" / "parse_wikipedia_candidates.py").read_text(encoding="utf-8")
    tmp_wiki = tmp_path / "nsw2027-candidates.wikitext"
    tmp_csv = tmp_path / "nsw2027-candidates.csv"
    tmp_wiki.write_text(wiki, encoding="utf-8")
    patched = src_script.replace(
        'SRC = f"external/reference/wikipedia/{ELECTION}-candidates.wikitext"',
        f'SRC = r"{tmp_wiki}"',
    )
    tmp_py = tmp_path / "parse_tmp.py"
    tmp_py.write_text(patched, encoding="utf-8")

    res = subprocess.run([sys.executable, str(tmp_py), str(tmp_csv), "nsw2027"], capture_output=True, text=True)
    assert res.returncode == 0, res.stderr + res.stdout

    rows = {(r["seat"], r["name"]): (r["party_raw"], r["sitting"]) for r in csv.DictReader(tmp_csv.open(encoding="utf-8"))}
    assert rows[("Sydney", "Alex Greenwich")] == ("Independent", "TRUE")
    assert rows[("Sydney", "Saman Iravani")] == ("Independent", "FALSE")
    assert rows[("Sydney", "Christopher Thomas")] == ("Sustainable Australia", "FALSE")
    assert rows[("Sydney", "Nick Ward")] == ("Australian Greens", "FALSE")
    assert rows[("Orange", "Philip Donato")] == ("Independent", "TRUE")
    assert rows[("Orange", "George Bate")] == ("Sustainable Australia", "FALSE")
    assert rows[("Orange", "Marg Applebee")] == ("National", "TRUE")
    assert rows[("Orange", "Jane Doe")] == ("Liberal", "FALSE")


def test_nsw2027_tracked_candidates_single_sitting_per_seat() -> None:
    """Tracked NSW 2027 candidate table must never mark >1 candidate as sitting in any seat."""
    cand_csv = ROOT / "external" / "reference" / "wikipedia" / "nsw2027-candidates.csv"
    by_seat: dict[str, list[str]] = {}
    with cand_csv.open(encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            if r["sitting"] == "TRUE":
                by_seat.setdefault(r["seat"], []).append(r["name"])
    dups = {s: nms for s, nms in by_seat.items() if len(nms) > 1}
    assert not dups, f"Multiple sitting=TRUE candidates in seat(s): {dups}"


def test_nsw2027_election_date_parity() -> None:
    """fetch_statewide_poll_samples.R must agree with R/election_dates.R on nsw2027 = 2027-03-13."""
    ed = (ROOT / "R" / "election_dates.R").read_text(encoding="utf-8")
    m_ed = re.search(r'nsw2027\s*=\s*"(\d{4}-\d{2}-\d{2})"', ed)
    assert m_ed and m_ed.group(1) == "2027-03-13"

    fps = (ROOT / "scripts" / "fetch_statewide_poll_samples.R").read_text(encoding="utf-8")
    assert '"2027-03-27"' not in fps, "Stale fixed-term 2027-03-27 date still present in fetch_statewide_poll_samples.R"
    assert '"2027-03-13"' in fps, "Missing 2027-03-13 NSW election date in fetch_statewide_poll_samples.R"
