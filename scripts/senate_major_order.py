"""Collapse an AEC Senate "formal preferences" file (one row per ballot paper) to: first-preference group x whether
the ballot ranks Labor above the Coalition.

    python -I scripts/senate_major_order.py <zip> <firstprefs_csv> <state> <out_csv>

Lane C of docs/plans/more-flow-data-2026-12-01.md (prereg docs/plans/prereg-flow-polls-uh-2026-12-01.md, source 6).
Streams the zip (never the whole file in memory). Handles both layouts:
  * 2019 onward: one column per group (A:Name, ...) then one per candidate.
  * 2016: a single "Preferences" field, groups first then candidates, with no names; group names and the
    candidate-to-group order come from the AEC's SenateFirstPrefsByStateByVoteTypeDownload-<event>.csv.
Ballot reading is the same as scripts/parse_senate_formal_prefs.py: BTL counts if its marks run 1..k with k >= 6
(groups ordered by the first appearance of each group's candidate), otherwise the ATL run 1..k.

Output columns: state, first_group, first_name, kind (ATL/BTL), order, n, where order is
  ALP>COAL  Labor ranked above every Coalition group      COAL>ALP  a Coalition group ranked above Labor
  ALP       only Labor ranked                              COAL      only a Coalition group ranked
  none      neither ranked (Senate exhaust)
The Labor and Coalition groups are found by name (printed, so a wrong match shows). Prints the ballot count, to be
checked against the formal total in the first-preferences file.
"""
import csv, io, re, sys, zipfile
from collections import Counter

zpath, fpath, state, out = sys.argv[1:5]

ALP_RE = re.compile(r"\bLabor\b|^A\.L\.P\.$")   # NT 2022 lists Labor as "A.L.P."
COAL_RE = re.compile(r"^(Liberal(?! Democ)|The Nationals|Nationals|National Party|Liberal National|Country Liberal|LNP|NT CLP)",
                     re.I)


def is_alp(name):
    return bool(ALP_RE.search(name or ""))


def is_coal(name):
    return bool(COAL_RE.search((name or "").strip()))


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


# Group names and candidate order from the first-preferences file (needed for 2016; a cross-check later).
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
    # unnamed groups in the header: fall back to the first-preferences file's party name
    gname = [nm if nm.strip() else fp_groups.get(L, "") for L, nm in zip(glet, gname)]
names = dict(zip(glet, gname))
names["UG"] = "Ungrouped"
alp = {L for L in glet if is_alp(names[L])}
coal = {L for L in glet if is_coal(names[L])}
print(f"{state}: layout {'2016' if layout2016 else '2019+'}, groups {ng}, candidates {len(clet)}")
print("  Labor groups:", {L: names[L] for L in alp})
print("  Coalition groups:", {L: names[L] for L in coal})
if len(alp) != 1 or not coal:
    sys.exit(f"SMO! {state}: expected one Labor group and at least one Coalition group")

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
    ra = next((i for i, g in enumerate(order) if g in alp), None)
    rc = next((i for i, g in enumerate(order) if g in coal), None)
    if ra is None and rc is None:
        o = "none"
    elif rc is None:
        o = "ALP"
    elif ra is None:
        o = "COAL"
    else:
        o = "ALP>COAL" if ra < rc else "COAL>ALP"
    cnt[(order[0], kind, o)] += 1

with open(out, "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["state", "first_group", "first_name", "kind", "order", "n"])
    for (g, k, o), n in sorted(cnt.items()):
        w.writerow([state, g, names.get(g, ""), k, o, n])
used = nb - nunus
print(f"  ballots {nb}, BTL {nbtl}, unusable {nunus}, used {used}; first-preferences file formal total {fp_total}"
      f" ({'match' if nb == fp_total else 'DIFFERENT by ' + str(nb - fp_total)})")
