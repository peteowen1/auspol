"""Non-fatal freshness check comparing live Wikipedia's NSW 2027 candidates & retiring MPs
against the tracked snapshot in external/reference/wikipedia/nsw2027-{candidates,retiring}.csv.

Emits a GitHub Actions ::warning:: (never fails the forecast) when Wikipedia has new retiring
Legislative Assembly MPs or >=15 new announced candidates since the tracked snapshot.

Usage:
  python3 scripts/check_nsw2027_wiki_freshness.py
"""
from __future__ import annotations

import csv
import pathlib
import re
import subprocess
import sys
import tempfile
import urllib.request

URL = "https://en.wikipedia.org/w/index.php?title=Candidates_of_the_2027_New_South_Wales_state_election&action=raw"
TRACKED_CAND = pathlib.Path("external/reference/wikipedia/nsw2027-candidates.csv")
TRACKED_RET = pathlib.Path("external/reference/wikipedia/nsw2027-retiring.csv")


def read_csv_rows(path: pathlib.Path) -> list[dict[str, str]]:
    if not path.exists():
        return []
    with path.open(encoding="utf-8", newline="") as fh:
        return list(csv.DictReader(fh))


def main() -> int:
    try:
        req = urllib.request.Request(URL, headers={"User-Agent": "auspol-freshness/1.0 (https://inthegame.blog)"})
        with urllib.request.urlopen(req, timeout=20) as resp:
            live_txt = resp.read().decode("utf-8", errors="replace")
    except Exception as exc:
        print(f"WKF0 nsw2027 Wikipedia check skipped (fetch error: {exc})")
        return 0

    old_cand = read_csv_rows(TRACKED_CAND)
    old_ret = read_csv_rows(TRACKED_RET)
    old_ret_seats = {r["seat"].strip() for r in old_ret if r.get("seat")}

    # Parse retiring LA MPs using the same dual pattern as parse_wikipedia_candidates.py
    mr = re.search(r"==\s*Retiring members\s*==(.*?)\n==\s*[A-Z]", live_txt, re.S)
    live_ret_seats: set[str] = set()
    if mr:
        for ln in mr.group(1).splitlines():
            m = re.match(r"^\*\s*\[\[(?:[^|\]]*\|)?([^\]]+)\]\].*?Electoral district of ([^|\]]+)", ln)
            if not m:
                m = re.match(r"^\*\s*\[\[(?:[^|\]]*\|)?([^\]]+)\]\]\s+MP\s*\(\[\[(?:[^|\]]*\|)?([^\]]+)\]\]\)", ln)
            if m:
                live_ret_seats.add(m.group(2).strip())

    # Count live candidates via parse_wikipedia_candidates.py on a temporary copy
    live_cand_n = len(old_cand)
    with tempfile.TemporaryDirectory() as td:
        tmp_dir = pathlib.Path(td)
        # Copy parser logic cleanly by invoking on a temp wikitext copy in-place? No, read directly via env/copy
        # Run a quick count by substituting SRC in a temp script copy so tracked files stay untouched
        src_script = pathlib.Path("scripts/parse_wikipedia_candidates.py").read_text(encoding="utf-8")
        tmp_wiki = tmp_dir / "nsw2027-candidates.wikitext"
        tmp_csv = tmp_dir / "nsw2027-candidates.csv"
        tmp_wiki.write_text(live_txt, encoding="utf-8")
        patched = src_script.replace(
            'SRC = f"external/reference/wikipedia/{ELECTION}-candidates.wikitext"',
            f'SRC = r"{tmp_wiki}"',
        )
        tmp_py = tmp_dir / "parse_tmp.py"
        tmp_py.write_text(patched, encoding="utf-8")
        res = subprocess.run([sys.executable, str(tmp_py), str(tmp_csv), "nsw2027"],
                             capture_output=True, text=True)
        if res.returncode == 0 and tmp_csv.exists():
            live_cand_n = len(read_csv_rows(tmp_csv))

    new_ret = sorted(live_ret_seats - old_ret_seats)
    dcand = live_cand_n - len(old_cand)
    print(f"WKF1 nsw2027 Wikipedia check: candidates {len(old_cand)} -> {live_cand_n} ({dcand:+d}); "
          f"retiring MPs {len(old_ret_seats)} -> {len(live_ret_seats)} (new: {', '.join(new_ret) or 'none'})")
    if new_ret or dcand >= 15:
        print(f"::warning::NSW 2027 Wikipedia has new updates: {len(new_ret)} new retiring MP(s) "
              f"({', '.join(new_ret) or 'none'}) and {dcand:+d} announced candidates "
              f"({len(old_cand)} -> {live_cand_n}). Run scripts/parse_wikipedia_candidates.py + "
              f"scripts/refresh_nsw2027_candidacies.R to refresh.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
