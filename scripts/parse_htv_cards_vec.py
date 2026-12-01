"""Parse the VEC's registered how-to-vote cards into one row per card, district and candidate.

Lane A of docs/plans/more-flow-data-2026-12-01.md. Reads the PDFs and manifest that scripts/fetch_htv_cards_vec.py
saved raw, and the VEC candidate list for the election, and writes

  external/reference/htv/<election>/card-orders.csv   one row per (card, district, candidate): the number the card
                                                       puts in that candidate's box (NA when the card leaves it blank)
  external/reference/htv/<election>/card-status.csv   one row per (card, district): full / partial / open / none

The full ranking is stored, not one pair; pair orders (Labor above the Greens?) are derived later in R
(R/flow_htv.R). A card is "full" only when the numbers found run exactly 1..n with n the district's candidate count
(the check fails on a broken card: see --selftest). Image-only cards have no text layer and come out "none"; this
script does no OCR, so coverage is reported by registering party.

Usage:  python -I scripts/parse_htv_cards_vec.py vic2022|vic2026 [--selftest]
"""
import csv
import glob
import os
import re
import subprocess
import sys

HTV = os.path.join("external", "reference", "htv")


def page_texts(pdf):
    """Text of each page, -layout so a number stays on the line of the name it belongs to."""
    out = subprocess.run(["pdftotext", "-layout", pdf, "-"], capture_output=True)
    if out.returncode != 0:
        return []
    return out.stdout.decode("utf-8", errors="ignore").split("\f")


def surname(name):
    return name.split(",")[0].strip()


def find_numbers(text, cands):
    """Map candidate surname -> the number printed before it on the same line segment (no 3-space column gap and no
    digit between the number and the name), or None."""
    found = {}
    for nm in cands:
        s = surname(nm)
        pat = (r"(?<![\d/])(\d{1,2})(?![\d/])(?:(?!\s{3})[^\d\n]){0,70}?(?<![A-Za-z])" + r"\s*".join(map(re.escape, s.split()))
               + r"\s*,")
        hits = [int(m.group(1)) for m in re.finditer(pat, text, flags=re.I)]
        found[nm] = hits[0] if len(set(hits)) == 1 else (None if not hits else ("AMBIG", sorted(set(hits))))
    # Second pass for cards whose text layer interleaves the name with the party name printed over it ("2 PE A R u E
    # str Y ali R an A G , re E en l s ena" is PEREYRA, Elena / Australian Greens): a line segment starting with a
    # number belongs to the one still-unmatched candidate whose surname letters appear in it, in order, within a
    # window at most three times the surname's length. Used only for names the first pass did not place, only with a
    # number the first pass did not use, and only when exactly one candidate fits.
    used = {v for v in found.values() if isinstance(v, int)}
    segs = []
    for line in text.split("\n"):
        for m in re.finditer(r"(?<![\d/])(\d{1,2})[ \t]{1,2}((?:(?!\s{3}).)+)", line):
            segs.append((int(m.group(1)), re.sub(r"[^A-Z]", "", m.group(2).upper())))
    for num, letters in segs:
        if num in used:
            continue
        fits = []
        for nm in cands:
            if found[nm] is not None:
                continue
            s = re.sub(r"[^A-Z]", "", surname(nm).upper())
            if len(s) < 3:
                continue
            m = re.search(".{0,0}" + ".*?".join(map(re.escape, s)), letters)
            if m and len(m.group(0)) <= 3 * len(s):
                fits.append(nm)
        if len(fits) == 1:
            found[fits[0]] = num
            used.add(num)
    return found


def resolve(found, n):
    """Return (status, ranks dict). full: numbers exactly 1..n; one blank allowed when the only missing number is
    the one left (a card that prints '1' beside the party name rather than the candidate)."""
    ranks = {k: v for k, v in found.items() if isinstance(v, int)}
    vals = list(ranks.values())
    if len(vals) != len(set(vals)) or any(v < 1 or v > n for v in vals):
        return "partial", ranks
    missing_c = [k for k in found if k not in ranks]
    missing_v = sorted(set(range(1, n + 1)) - set(vals))
    if not missing_c:
        return ("full" if sorted(vals) == list(range(1, n + 1)) else "partial"), ranks
    if len(missing_c) == 1 and len(missing_v) == 1:
        ranks[missing_c[0]] = missing_v[0]
        return "full", ranks
    if len(vals) <= 1:
        return ("open" if vals == [1] or not vals else "partial"), ranks
    return "partial", ranks


def load_candidates(election):
    year = election[3:]
    f = os.path.join("external", "reference", "vec", year, f"vec-candidates-{year}.csv")
    by = {}
    with open(f, encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            party = r["registered_name"].strip() or ("Independent" if r["independent"] == "yes" else "")
            by.setdefault(r["district"], []).append((r["name"], party))
    return by


def card_dir(election):
    if election == "vic2022":
        return os.path.join(HTV, "raw", "vic2022", "vec-cards"), ""
    d = sorted(glob.glob(os.path.join(HTV, "raw", election, "vec-cards-*", "manifest.csv")))[-1]
    return os.path.dirname(d), "cards"


def parse(election):
    base, sub = card_dir(election)
    cands = load_candidates(election)
    # manifest.csv (full fetch) or manifest-skip.csv (Labor and Liberal cards skipped); take the one with more rows
    mans = []
    for mf in ("manifest.csv", "manifest-skip.csv"):
        if os.path.exists(os.path.join(base, mf)):
            with open(os.path.join(base, mf), encoding="utf-8") as fh:
                mans.append((mf, list(csv.DictReader(fh))))
    mf, man = max(mans, key=lambda x: len(x[1]))
    print(f"manifest {mf}: {len(man)} rows ({sum(r['status'] == 'skipped' for r in man)} skipped, not downloaded)")
    by_file = {}
    for r in man:
        if not r["file"]:
            continue
        by_file.setdefault(r["file"], []).append(r)
    orders, status = [], []
    for fname, rows in sorted(by_file.items()):
        pdf = os.path.join(base, sub, fname)
        pages = page_texts(pdf) if os.path.exists(pdf) else []
        has_text = any(len(p.strip()) > 50 for p in pages)
        for r in rows:
            d = r["district"]
            cl = cands.get(d)
            if not cl:
                status.append(dict(election=election, district=d, file=fname, registration=r["registration"],
                                   registered_by=r["registered_by"], card_type=r["card_type"], status="no_candidate_list",
                                   n_cands=0, n_found=0, page=""))
                continue
            names = [c[0] for c in cl]
            best = ("none", {}, -1, None)
            for i, p in enumerate(pages):
                st, rk = resolve(find_numbers(p, names), len(names))
                score = (st == "full") * 1000 + len(rk)
                if score > best[2]:
                    best = (st, rk, score, i + 1)
            st, rk, _, pg = best
            if not has_text:
                st = "no_text"
            elif not rk:
                st = "none"
            status.append(dict(election=election, district=d, file=fname, registration=r["registration"],
                               registered_by=r["registered_by"], card_type=r["card_type"], status=st,
                               n_cands=len(names), n_found=len(rk), page=pg or ""))
            if st in ("full", "partial", "open"):
                first = [k for k, v in rk.items() if v == 1]
                for nm, party in cl:
                    orders.append(dict(election=election, district=d, file=fname, registration=r["registration"],
                                       registered_by=r["registered_by"], card_status=st,
                                       card_first=first[0] if len(first) == 1 else "",
                                       candidate=nm, party=party, rank=rk.get(nm, "")))
    out = os.path.join(HTV, election)
    os.makedirs(out, exist_ok=True)
    write(os.path.join(out, "card-orders.csv"), orders)
    write(os.path.join(out, "card-status.csv"), status)
    summ = {}
    for s in status:
        summ[s["status"]] = summ.get(s["status"], 0) + 1
    print(f"{election}: {len(status)} card x district rows; status {summ}; {len(orders)} order rows")
    # coverage by registering party
    cov = {}
    for s in status:
        k = s["registered_by"]
        c = cov.setdefault(k, [0, 0])
        c[0] += 1
        c[1] += s["status"] == "full"
    print("coverage by registering party (full / card x district rows):")
    for k, (n, f) in sorted(cov.items(), key=lambda kv: -kv[1][0]):
        print(f"  {k[:45]:45s} {f:4d} / {n:4d}")


def write(path, rows):
    if not rows:
        print("nothing to write:", path)
        return
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)
    print("wrote", path, len(rows))


def selftest():
    names = ["SMITH, Ann", "JONES, Bob", "DE VRIES, Cy", "LEE, Di"]
    good = "3 SMITH, A\n 1 GREENS JONES, Bob\n4 LIBERAL de VRIES, C      Place a\n2 LEE, D\n"
    st, rk = resolve(find_numbers(good, names), 4)
    assert st == "full" and rk["DE VRIES, Cy"] == 4 and rk["JONES, Bob"] == 1, (st, rk)
    # the party-box '1': one blank name, the one missing number fills it
    st, rk = resolve(find_numbers("3 SMITH, A\n   JONES, Bob\n4 de VRIES, C\n2 LEE, D\n", names), 4)
    assert st == "full" and rk["JONES, Bob"] == 1, (st, rk)
    # broken cards must NOT pass as full: a duplicated number, a number past n, two blanks
    for bad in ["3 SMITH, A\n1 JONES, B\n3 de VRIES, C\n2 LEE, D\n", "5 SMITH, A\n1 JONES, B\n4 de VRIES, C\n2 LEE, D\n",
                "SMITH, A\n1 JONES, B\nde VRIES, C\n2 LEE, D\n"]:
        st, _ = resolve(find_numbers(bad, names), 4)
        assert st != "full", ("broken card passed as full", bad)
    # a column gap between a number and a name must not join them
    st, rk = resolve(find_numbers("7                SMITH, A\n", names), 4)
    assert "SMITH, Ann" not in rk, rk
    # an interleaved name/party text layer is placed by the second pass; the remaining blank takes the missing number
    garbled = "2 LE A E u E str Y ali R an A G , re E en\n1 SMITH, A\n3 JO N E S lib eral, Bob\n"
    st, rk = resolve(find_numbers(garbled, names), 4)
    assert st == "full" and rk["LEE, Di"] == 2 and rk["JONES, Bob"] == 3 and rk["DE VRIES, Cy"] == 4, (st, rk)
    print("selftest ok: good cards full, three broken cards refused, column gap respected, interleaved names placed")


if __name__ == "__main__":
    if "--selftest" in sys.argv:
        selftest()
    else:
        parse(sys.argv[1])
