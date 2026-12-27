"""Collapse an AEC Senate "formal preferences" file (one row per ballot paper) to: first-preference group x the order in
which the ballot ranks the four main groups (Labor, Coalition, Greens, One Nation), unranked ones left out.

    python -I scripts/senate_four_order.py <zip> <firstprefs_csv> <state> <out_csv>

Pete, 1 Dec 2026 (docs/plans/prereg-flow-carry-2026-12-01.md amendment 4): the starting split of every class's
preferences between the Coalition and One Nation comes from Senate ballots, by first-preference class and state, from
the latest federal election before the target. Keeping the whole four-party order (not just Coalition v One Nation)
keeps every pair answerable from the same file. Ballot reading, layouts and group matching are those of
scripts/senate_major_order.py (lane C); One Nation and the Greens are matched by name here and printed.

Output columns: state, first_group, first_name, kind (ATL/BTL), order (e.g. "COAL>ALP>ONP"; "" when none of the four
is ranked), n. Prints the ballot count against the formal total in the first-preferences file.
"""
import csv, io, re, sys, zipfile
from collections import Counter

zpath, fpath, state, out = sys.argv[1:5]

PATS = {
    "ALP": re.compile(r"\bLabor\b|^A\.L\.P\.$"),
    "COAL": re.compile(r"^(Liberal(?! Democ)|The Nationals|Nationals|National Party|Liberal National|Country Liberal|LNP|NT CLP)", re.I),
    "GRN": re.compile(r"^(The )?(Australian |Queensland |NSW |Victorian |South Australian |Tasmanian |WA |ACT |NT )?Greens\b|^The Greens|Greens \(WA\)|^Australian Greens", re.I),
    "ONP": re.compile(r"One Nation", re.I),
}


def num(s):
    s = s.strip()
    if s == "":
        return None
    if s.isdigit():
        return int(s)
    return 1 if s in ("/", "*", "X", "x", "V", "v") else -1


def run(marks):
    pos, dup = {}, set()
    for i, m in enumerate(marks):
        if m is None or m < 1:
            continue
        if m in pos:
            dup.add(m)
        else:
            pos[m] = i
    k, seq = 0, []
    while (k + 1) in pos and (k + 1) not in dup:
        k += 1
        seq.append(pos[k])
    return seq


def letter_key(L):
    return (L == "UG", len(L), L)


fp_groups, fp_cands, fp_total = {}, [], 0
with open(fpath, encoding="utf-8-sig", newline="") as fh:
    next(fh)
    for row in csv.DictReader(fh):
        if row["StateAb"] != state:
            continue
        fp_total += int(row["TotalVotes"])
        grp = row.get("Ticket") or row.get("Group")
        if row["BallotPosition"] == "0":
            fp_groups[grp] = row["PartyName"]
        else:
            fp_cands.append((grp, int(row["BallotPosition"]), row["PartyName"]))

z = zipfile.ZipFile(zpath)
name = [n for n in z.namelist() if n.endswith(".csv")][0]
fh = io.TextIOWrapper(z.open(name), encoding="utf-8-sig", newline="")
r = csv.reader(fh)
hdr = next(r)
layout2016 = hdr[-1].strip() == "Preferences"
if layout2016:
    glet = sorted(fp_groups, key=letter_key)
    gname = [fp_groups[L] for L in glet]
    clet = [c[0] for c in sorted(fp_cands, key=lambda c: (letter_key(c[0]), c[1]))]
    ng = len(glet)
else:
    cols = hdr[6:]
    seen = set()
    ng = 0
    for c in cols:
        L = c.split(":", 1)[0]
        if L in seen:
            break
        seen.add(L)
        ng += 1
    glet = [c.split(":", 1)[0] for c in cols[:ng]]
    gname = [c.split(":", 1)[1] for c in cols[:ng]]
    clet = [c.split(":", 1)[0] for c in cols[ng:]]
    gname = [nm if nm.strip() else fp_groups.get(L, "") for L, nm in zip(glet, gname)]
names = dict(zip(glet, gname))
names["UG"] = "Ungrouped"
grp_of = {}
for L in glet:
    for p, rx in PATS.items():
        if rx.search((names[L] or "").strip()):
            grp_of[L] = p
            break
print(f"{state}: layout {'2016' if layout2016 else '2019+'}, groups {ng}, candidates {len(clet)}")
for p in PATS:
    print(f"  {p} groups:", {L: names[L] for L in glet if grp_of.get(L) == p})
if sum(1 for v in grp_of.values() if v == "ALP") != 1 or not any(v == "COAL" for v in grp_of.values()):
    sys.exit(f"SFO! {state}: expected one Labor group and at least one Coalition group")

cnt = Counter()
nb = nbtl = nunus = 0
width = ng + len(clet)
for row in r:
    if layout2016:
        if not row or row[0].startswith("-"):
            continue
        vals = row[5].split(",")
    else:
        vals = row[6:]
    if len(vals) < width:
        vals = vals + [""] * (width - len(vals))
    nb += 1
    a = [num(v) for v in vals[:ng]]
    b = [num(v) for v in vals[ng:width]]
    bs = run(b)
    if len(bs) >= 6:
        nbtl += 1
        order = []
        for i in bs:
            g = clet[i]
            if g not in order:
                order.append(g)
        kind = "BTL"
    else:
        s = run(a)
        if not s:
            nunus += 1
            continue
        order = [glet[i] for i in s]
        kind = "ATL"
    four = []
    for g in order:
        p = grp_of.get(g)
        if p and p not in four:
            four.append(p)
    cnt[(order[0], kind, ">".join(four))] += 1

with open(out, "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["state", "first_group", "first_name", "kind", "order", "n"])
    for (g, k, o), n in sorted(cnt.items()):
        w.writerow([state, g, names.get(g, ""), k, o, n])
used = nb - nunus
print(f"  ballots {nb}, BTL {nbtl}, unusable {nunus}, used {used}; first-preferences file formal total {fp_total}"
      f" ({'match' if nb == fp_total else 'DIFFERENT by ' + str(nb - fp_total)})")
