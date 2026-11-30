"""Compares three versions of election night at the same saved fetches (30 Nov 2026):
  published  what the site showed (C:/night28/videos/vic2026-timeline.json)
  hand 70%   today's model with the Coalition v One Nation split set to 70/30 by hand (C:/night28/replay70/out)
  switch     today's model with flow_shift on, from the ORIGINAL state, no hand edit (C:/night28/replay_fs/out)
Reference: the live model's favourites now (C:/night28/forecast-night.json, take 11, 3.23 million votes): a stand-in for
the result until seats are declared. Prints, per fetch: favourites by party, seats whose favourite differs from the
reference, and the sum over seats of -log(chance given to the reference favourite) (lower is better).
  python -I scripts/night_side/what_swung/replay70/compare_fs.py"""
import json, glob, os, math, collections
REF = json.load(open("C:/night28/forecast-night.json", encoding="utf-8"))
ref = {s["seat"]: s["favourite"] for s in REF["seats"]}
TL = json.load(open("C:/night28/videos/vic2026-timeline.json", encoding="utf-8")); seats = TL["seats"]
CODE = {"L": "ALP", "C": "LNP", "G": "GRN", "O": "ONP", "I": "IND", "X": "OTH"}
pub = {t["stamp"]: t for t in TL["ticks"]}
def from_file(f):
    d = json.load(open(f, encoding="utf-8")); fav = {}; ll = 0.0
    for s in d["seats"]:
        fav[s["seat"]] = s["favourite"]
        p = s["favourite_prob"] if s["favourite"] == ref.get(s["seat"]) else max(1e-3, (1 - s["favourite_prob"]) / 2)
        ll -= math.log(max(p, 1e-3))
    return fav, ll
def from_tick(t):
    fav = {seats[i]: CODE.get(c, c) for i, c in enumerate(t["leaders"])}; ll = 0.0
    for i, s in enumerate(seats):
        p = t["chance"][i] if fav[s] == ref.get(s) else max(1e-3, (1 - t["chance"][i]) / 2)
        ll -= math.log(max(p, 1e-3))
    return fav, ll
summ = lambda fav: collections.Counter(fav.values())
print("%-6s | %-26s %-4s %-6s | %-26s %-4s %-6s | %-26s %-4s %-6s" % ("time", "published (C/L/G/ON)", "diff", "logl", "hand 70%", "diff", "logl", "switch", "diff", "logl"))
tot = collections.defaultdict(float); n = 0
for f in sorted(glob.glob("C:/night28/replay_fs/out/*.json")):
    st = os.path.basename(f)[:-5]; cells = []
    for lab, src in (("pub", pub.get(st)), ("hand", "C:/night28/replay70/out/%s.json" % st), ("sw", f)):
        if src is None or (isinstance(src, str) and not os.path.exists(src)): cells.append(None); continue
        fav, ll = from_tick(src) if isinstance(src, dict) else from_file(src)
        c = summ(fav); diff = sum(1 for s in fav if fav[s] != ref.get(s))
        cells.append(("%d/%d/%d/%d" % (c["LNP"], c["ALP"], c["GRN"], c["ONP"]), diff, ll))
    if all(cells): n += 1; [tot.__setitem__(k, tot[k] + cells[i][2]) for i, k in enumerate(("pub", "hand", "sw"))]
    print("%s:%s | " % (st[9:11], st[11:13]) + " | ".join(("%-26s %-4d %-6.1f" % c) if c else "%-38s" % "-" for c in cells))
if n: print("mean -log chance of today's favourite, over %d fetches with all three (lower is better): published %.1f, hand 70%% %.1f, switch %.1f" % (n, tot["pub"] / n, tot["hand"] / n, tot["sw"] / n))
