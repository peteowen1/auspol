"""Checks the 'stranger things' facts on RAW votes (booth-raw-vic2026.csv from booth_raw.R), not rounded shares.
  python -I odd_facts.py"""
import csv, collections, re, json
R = list(csv.DictReader(open("C:/night28/swung/booth-raw-vic2026.csv", encoding="utf-8")))
for r in R:
    r["votes"] = int(float(r["votes"]))
print("snapshot", R[0]["snapshot"], "rows", len(R))
B = collections.defaultdict(lambda: collections.Counter())      # (district, booth) -> class votes, ordinary booths
CAND = collections.defaultdict(collections.Counter)             # district -> candidate votes (all types)
for r in R:
    CAND[r["district"]][r["candidate"]] += r["votes"]
    if r["booth_type"] == "ordinary":
        B[(r["district"], r["booth"])][r["kls"]] += r["votes"]
tot = {k: sum(v.values()) for k, v in B.items()}
B = {k: v for k, v in B.items() if tot[k] > 0}
print("ordinary booths with votes:", len(B), "| 50+:", sum(1 for k in B if tot[k] >= 50))
NM = {"ALP": "Labor", "LNP": "Coalition", "GRN": "Greens", "ONP": "One Nation"}
def show(d, b):
    k = (d, b); v = B.get(k)
    if not v:
        return "%s (%s): NOT FOUND" % (b, d)
    return "%s (%s): total %d | %s" % (b, d, tot[k], ", ".join("%s %d (%.2f%%)" % (c, n, 100 * n / tot[k]) for c, n in v.most_common()))
print("\nNUMBERS (claimed 1111, 999, 888, 666, 2000)")
for d, b in [("Preston", "Reservoir West"), ("Lowan", "Stawell"), ("Ashwood", "Syndal South"), ("Clarinda", "Cheltenham South"), ("Greenvale", "Meadow Heights")]:
    print(" ", show(d, b))
print("  all booths with a repeated-digit or round total:", sorted((tot[k], k[1], k[0]) for k in B if tot[k] >= 100 and (len(set(str(tot[k]))) == 1 or tot[k] % 1000 == 0)))
SC = dict(zip("abcdefghijklmnopqrstuvwxyz", [1, 3, 3, 2, 1, 4, 2, 4, 1, 8, 5, 1, 3, 1, 1, 3, 10, 1, 1, 1, 1, 4, 4, 8, 4, 10]))
scr = lambda s: sum(SC.get(c, 0) for c in s.lower())
print("\nSCRABBLE")
for d, b, c in [("Gippsland South", "Kongwak", "GRN"), ("Euroa", "Ruffy", "ONP"), ("Kew", "Canterbury", "ONP"), ("Essendon", "Kensington", "LNP")]:
    v = B.get((d, b)); print("  %s (%s): scrabble %d, %s votes %s of %s" % (b, d, scr(b), c, v[c] if v else None, tot.get((d, b))))
m = [(k[1], k[0], c, v[c]) for k, v in B.items() if tot[k] >= 50 for c in NM if v[c] == scr(k[1]) and v[c] > 0]
print("  matches (booths 50+, four parties):", len(m), "of", 4 * sum(1 for k in B if tot[k] >= 50), "booth-party pairs")
ds = sorted((scr(d), d) for d in CAND); print("  seat names lowest:", ds[:3], "highest:", ds[-3:])
print("\nFOUR-WAY:", show("Frankston", "Kananook"))
close = sorted(((sorted(v[c] for c in NM)[-1] - sorted(v[c] for c in NM)[0]) / tot[k] * 100, k) for k, v in B.items() if tot[k] >= 300)[:3]
print("  tightest four-party spread at 300+ vote booths (points):", [(round(a, 2), k) for a, k in close])
print("\nFOUR CORNERS")
G = [g for g in csv.DictReader(open("C:/night28/swung/what-swung-booths-vic2026.csv", encoding="utf-8")) if g["lat"] and g["booth_type"] == "ordinary" and (g["district"], g["booth"]) in B]
for lab, key, rev in [("north", "lat", True), ("south", "lat", False), ("east", "lon", True), ("west", "lon", False)]:
    g = sorted(G, key=lambda x: float(x[key]), reverse=rev)[0]
    print("  %s: %s | coords from: %s (%s, %s)" % (lab, show(g["district"], g["booth"]), g["coord_source"], g["lat"][:7], g["lon"][:7]))
print("\nZEROES (booths 50+)")
for c in NM:
    z = [(k[1], k[0], tot[k]) for k, v in B.items() if tot[k] >= 50 and v[c] == 0]
    mn = min((v[c], k[1], k[0], tot[k]) for k, v in B.items() if tot[k] >= 50)
    print("  %s zero at %d: %s | minimum %s" % (c, len(z), z[:6], mn))
print("\nWORDS (vote-weighted share at ordinary booths whose name has the word; statewide ordinary-booth share first)")
allv = collections.Counter()
for v in B.values():
    allv.update(v)
T = sum(allv.values()); print("  statewide ordinary:", {c: round(100 * allv[c] / T, 1) for c in NM})
def word(pat):
    ks = [k for k in B if re.search(pat, k[1])]; v = collections.Counter()
    for k in ks:
        v.update(B[k])
    t = sum(v.values()); return len(ks), t, {c: round(100 * v[c] / t, 1) for c in NM} if t else {}
for nm, pat in [("Flat", r"\bFlat\b"), ("-up/-ook", r"(up|ook)\b"), ("Lake", r"\bLakes?\b"), ("St/Saint", r"\b(St|Saint)\b"), ("Mount", r"\b(Mount|Mt)\b"), ("Springs", r"\bSprings?\b"), ("Heights", r"\bHeights\b"), ("West", r"\bWest\b"), ("South", r"\bSouth\b"), ("North", r"\bNorth\b"), ("East", r"\bEast\b")]:
    print("  %-9s %s" % (nm, word(pat)))
print("\nCANDIDATES")
names = [c for d in CAND for c in CAND[d]]
first = collections.Counter(re.split(r"[ ,]+", c.split(",")[1].strip())[0] for c in names if "," in c)
print("  candidates:", len(names), "| first names:", first.most_common(6))
leaders = [CAND[d].most_common(1)[0][0] for d in CAND]
print("  first-preference leaders called Paul:", [l for l in leaders if re.search(r", Paul\b", l)], "| John:", sum(1 for l in leaders if re.search(r", John\b", l)), "| Tim:", sum(1 for l in leaders if re.search(r", Tim\b", l)))
print("  Lowan:", CAND["Lowan"].most_common())
one = [(d, a, b) for d in CAND for (a, b) in zip(CAND[d].most_common(), CAND[d].most_common()[1:]) if a[1] - b[1] <= 1 and a[1] >= 100]
print("  adjacent candidates within 1 vote (100+ votes):", one)
bn = sorted(set(k[1] for k in B), key=lambda s: (len(s), s)); print("  shortest booth names:", bn[:6], "| longest:", sorted(bn, key=len)[-2:])
