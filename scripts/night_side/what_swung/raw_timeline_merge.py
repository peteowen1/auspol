"""Adds the RAW count to each tick of vic2026-timeline.json, for the video "without our forecast" (ITG for Pete).
  python -I scripts/night_side/what_swung/raw_timeline_merge.py     (after raw_timeline.R; rewrites the timeline file in place)
Per tick: raw_votes (first-preference votes counted at that fetch), raw_fp (statewide shares of those votes: LNP, ALP,
GRN, ONP, IND, OTHER), raw_leaders (88 codes in `seats` order, "-" where the seat had no votes) and raw_basis ("2", "1"
or "-" per seat). The leader rule: the two-candidate count leader where the VEC had a two-candidate count for the seat
at that fetch, otherwise the first-preference leader on the votes counted. The two-candidate reading is the one the
night model took at the time (the archived night file's vec_2cp): by-booth counts until 7:48pm on 28 Nov, frozen from
then until 10:29pm, and the seat-level totals after that. First preferences are from the saved VEC pages themselves."""
import csv, json, gzip, glob, os, collections
TLF = "C:/night28/videos/vic2026-timeline.json"; TL = json.load(open(TLF, encoding="utf-8")); seats = TL["seats"]
CODE = {"ALP": "L", "LNP": "C", "GRN": "G", "ONP": "O", "IND": "I", "OTH": "X", "OTH_RIGHT": "X"}
nk = lambda x: "".join(c for c in x.lower() if c.isalnum()); key = {nk(s): i for i, s in enumerate(seats)}
tcp = {}   # stamp -> {seat index: leader class}
for f in sorted(glob.glob("external/reference/benchmarks/vic2026-night/own-night/auspol_night_vic2026.json/*.json.gz")):
    try: d = json.load(gzip.open(f, "rt", encoding="utf-8"))
    except Exception: continue
    st = (d.get("night") or {}).get("snapshot_stamp")
    if not st: continue
    m = {}
    for s in d["seats"]:
        v = s.get("vec_2cp")
        if v and v.get("vec_share_a") is not None and nk(s["seat"]) in key: m[key[nk(s["seat"])]] = v["a"] if float(v["vec_share_a"]) >= 0.5 else v["b"]
    tcp[st] = m
missing = 0; prev = None
for t in TL["ticks"]:
    f = "C:/night28/swung/rawtl/%s.csv" % t["stamp"]
    if not os.path.exists(f): missing += 1; continue
    by = collections.defaultdict(collections.Counter)
    for r in csv.DictReader(open(f, encoding="utf-8")): by[key[nk(r["district"])]][r["kls"]] += int(float(r["votes"]))
    tot = collections.Counter(); lead = []; basis = []; first = []
    for i in range(len(seats)):
        c = by.get(i, {}); n = sum(c.values()); tot.update(c)
        first.append(CODE.get(max(c, key=lambda k: c[k]), "X") if n else "-")
        if n == 0: lead.append("-"); basis.append("-"); continue
        two = tcp.get(t["stamp"], {}).get(i)
        if two: lead.append(CODE.get(two, "X")); basis.append("2")
        else: lead.append(CODE.get(max(c, key=lambda k: c[k]), "X")); basis.append("1")
    T = sum(tot.values())
    t["raw_votes"] = T; t["raw_leaders"] = "".join(lead); t["raw_basis"] = "".join(basis)
    t["raw_fp"] = ({k: round(100 * tot[k] / T, 2) for k in ("LNP", "ALP", "GRN", "ONP", "IND")} | {"OTHER": round(100 * (tot["OTH"] + tot["OTH_RIGHT"]) / T, 2)}) if T else None
    t["raw_ahead"] = {k: sum(1 for x in lead if x == c) for k, c in (("LNP", "C"), ("ALP", "L"), ("GRN", "G"), ("ONP", "O"), ("IND", "I"))}
    # first-preference leader in every seat, whatever the two-candidate count says: the Commission's chosen pair is
    # sometimes not the real final two (Labor v One Nation with the Coalition left out, in several outer-Melbourne seats), so a "2" leader can be
    # the leader of the wrong contest. raw_first_leaders has no such problem and no preferences in it at all.
    t["raw_first_leaders"] = "".join(first); t["raw_first_ahead"] = {k: sum(1 for x in first if x == c) for k, c in (("LNP", "C"), ("ALP", "L"), ("GRN", "G"), ("ONP", "O"), ("IND", "I"))}
    if prev is not None and T < prev: t["raw_votes_fell"] = True     # the VEC occasionally revises a count down
    prev = T
TL["note"] += " RAW COUNT (raw_ keys): raw_votes is the true number of first-preference votes counted at that fetch and raw_fp the shares of those votes, from the saved VEC pages. raw_leaders is the party leading each seat on the count alone ('-' = no votes yet): the two-candidate count leader where the VEC had one for the seat at that fetch (raw_basis '2'), otherwise the first-preference leader (raw_basis '1'). The two-candidate reading is by-booth until 7:48pm on 28 Nov, frozen from then to 10:29pm, and the seat totals after. A first-preference leader is not a prediction: a party can lead on first preferences and lose on preferences. raw_ahead counts seats by raw_leaders. raw_first_leaders and raw_first_ahead are the first-preference leader in every seat with no two-candidate count used at all: the Commission's chosen pair is sometimes not the real final two (Labor v One Nation with the Coalition left out, in several outer-Melbourne seats), so a '2' leader can be the leader of the wrong contest."
json.dump(TL, open(TLF, "w", encoding="utf-8"), separators=(",", ":"))
have = [t for t in TL["ticks"] if "raw_votes" in t]
print("RM1 ticks", len(TL["ticks"]), "| with a raw count", len(have), "| missing a parsed fetch", missing, "| bytes", os.path.getsize(TLF))
for i in (0, len(have) // 8, len(have) // 4, len(have) // 2, 3 * len(have) // 4, len(have) - 1):
    t = have[i]; print("   %s votes %9s | raw ahead %s | model ahead %s | basis 2CP %d, first prefs %d, none %d | fp %s" % (t["at"][5:16], format(t["raw_votes"], ","), t["raw_ahead"], t["ahead"], t["raw_basis"].count("2"), t["raw_basis"].count("1"), t["raw_basis"].count("-"), t["raw_fp"]))
print("RM2 ticks where the count fell:", [t["at"][5:16] for t in have if t.get("raw_votes_fell")][:10], "| last raw_votes", have[-1]["raw_votes"], "v votes_counted_now", TL["votes_counted_now"])
