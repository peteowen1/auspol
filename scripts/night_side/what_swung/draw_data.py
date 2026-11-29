"""Data for the "draw an area" map (Pete, 29 Nov 2026: "draw rings and shapes on the map and it tells you the primary
and TCP of the area you've drawn").
  python -I scripts/night_side/what_swung/draw_data.py  ->  C:/night28/swung/draw/draw-data.json
One record per election-day voting centre with votes: where it is, its first-preference votes by party, its 2022
shares where the same centre existed, and an ESTIMATED two-candidate split. The estimate: the commission has not
published two-candidate counts by voting centre since 7:48pm on election night, only seat totals, so each centre's
split is its own first preferences plus the SEAT's measured preference flow (the share of everyone else's votes that
reached candidate A, from the seat's two-candidate total and the seat's first preferences) applied to the centre's
other votes. It is exact when summed over a whole seat's counted votes and an approximation inside it.
Also the district outlines, thinned, for drawing the map."""
import csv, json, math, os, collections, time
f = float; OUT = "C:/night28/swung/draw"; os.makedirs(OUT, exist_ok=True)
PARTY = ["Labor", "Coalition", "Greens", "One Nation", "Independent", "Other"]
KLS = {"ALP": 0, "LNP": 1, "GRN": 2, "ONP": 3, "IND": 4, "OTH": 5, "OTH_RIGHT": 5}
C22 = [["alp"], ["lnp"], ["grn"], ["onp"], ["ind"], ["oth", "oth_right"]]
RAW = list(csv.DictReader(open("C:/night28/swung/booth-raw-vic2026.csv", encoding="utf-8"))); st = RAW[0]["snapshot"]
B = {(b["district"], b["booth"]): b for b in csv.DictReader(open("C:/night28/swung/what-swung-booths-vic2026.csv", encoding="utf-8")) if b["booth_type"] == "ordinary" and b["lat"]}
TOT = json.load(open("C:/night28/tcpcheck/tcp-seat-totals.json", encoding="utf-8"))
nk = lambda x: "".join(c for c in x.lower() if c.isalnum())
tot_by = {nk(k): v for k, v in TOT["seats"].items()}
seat = collections.defaultdict(lambda: [0] * 6); bb = collections.defaultdict(lambda: [0] * 6)
for r in RAW:
    v = int(f(r["votes"])); seat[r["district"]][KLS[r["kls"]]] += v
    if r["booth_type"] == "ordinary": bb[(r["district"], r["booth"])][KLS[r["kls"]]] += v
pairs = {}
for d, sv in seat.items():
    t = tot_by.get(nk(d)); T = sum(sv)
    if not t or len(t) != 2 or t[0]["party_class"] not in KLS or t[1]["party_class"] not in KLS: continue
    a, b = KLS[t[0]["party_class"]], KLS[t[1]["party_class"]]
    if a == b or a == 5 or b == 5: continue                      # a pair of two candidates in one class, or a minor party: no class-level estimate
    va, vb = t[0]["votes"], t[1]["votes"]; sh = va / (va + vb); fa, fb = sv[a] / T, sv[b] / T; rest = 1 - fa - fb
    if rest <= 0 or va + vb < 1000: continue
    flow = min(1.0, max(0.0, (sh - fa) / rest))
    pairs[d] = dict(a=PARTY[a], b=PARTY[b], a_share=round(100 * sh, 2), flow_to_a=round(100 * flow, 1), tcp_votes=va + vb, cover=round(100 * (va + vb) / T, 1), ai=a, bi=b, flow=flow)
booths = []; skipped = 0
for k, v in sorted(bb.items()):
    t = sum(v)
    if not t: continue
    if k not in B: skipped += t; continue
    b = B[k]; m = b["matched_2022"] == "TRUE" and b["votes_2022"] not in ("", "NA")
    rec = dict(d=k[0], n=k[1], la=round(f(b["lat"]), 5), lo=round(f(b["lon"]), 5), v=v)
    if m: rec["v22"] = round(f(b["votes_2022"])); rec["s22"] = [round(sum(f(b["fp_%s_2022" % c] or 0) for c in cols), 2) for cols in C22]
    p = pairs.get(k[0])
    if p: rec["ta"] = round(v[p["ai"]] + p["flow"] * (t - v[p["ai"]] - v[p["bi"]]), 1)
    booths.append(rec)
# check: within each seat, the estimate summed over ALL its election-day centres reproduces a sensible share
chk = []
for d, p in pairs.items():
    rs = [r for r in booths if r["d"] == d and "ta" in r]; t = sum(sum(r["v"]) for r in rs)
    if t: chk.append((abs(100 * sum(r["ta"] for r in rs) / t - p["a_share"]), d, round(100 * sum(r["ta"] for r in rs) / t, 1), p["a_share"]))
chk.sort(reverse=True)
G = json.load(open("external/reference/benchmarks/vic2026/2026-11-28/ges/victoria-districts.geojson", encoding="utf-8")); dist = []
for ft in G["features"]:
    geo = ft["geometry"]; polys = geo["coordinates"] if geo["type"] == "MultiPolygon" else [geo["coordinates"]]; rings = []
    for poly in polys:
        r = poly[0]; step = max(1, len(r) // 140); pts = r[::step]
        if len(pts) >= 4: rings.append([[round(x, 4), round(y, 4)] for x, y in pts])
    dist.append(dict(name=ft["properties"].get("name") or ft["properties"].get("elect_div"), rings=rings))
allv = sum(int(f(r["votes"])) for r in RAW); day = sum(sum(r["v"]) for r in booths)
doc = dict(election="vic2026", kind="draw_data", counted_as_at=st, built_at=time.strftime("%Y-%m-%dT%H:%M:%S+1100"), provisional=True, parties=PARTY, gpo=[-37.8136, 144.9631],
           election_day_votes=day, all_votes_counted=allv, tcp_totals_as_at=TOT.get("built_at"),
           note="Election-day voting centres only (%.0f%% of all votes counted so far); early and postal votes have no location. v = first-preference votes by party in the order of 'parties'. s22 = the same centre's 2022 shares (per cent) and v22 its 2022 votes, where it existed. ta = ESTIMATED two-candidate votes for the seat pair's first-named candidate (pairs[district].a): the centre's own first preferences plus the seat's measured preference flow applied to its other votes; the commission publishes two-candidate counts by seat only." % (100 * day / allv),
           pairs={d: {k: v for k, v in p.items() if k not in ("ai", "bi", "flow")} for d, p in pairs.items()},
           flows=(json.load(open(OUT + "/pair-flows.json", encoding="utf-8"))["pairs"] if os.path.exists(OUT + "/pair-flows.json") else {}),   # pair_flows.py: party-by-party flows, for a whole-area estimate
           booths=booths, districts=dist)
json.dump(doc, open(OUT + "/draw-data.json", "w", encoding="utf-8"), separators=(",", ":"), ensure_ascii=False)
print("DD1 snapshot", st, "| voting centres", len(booths), "| election-day votes", format(day, ","), "of", format(allv, ","), "| without coordinates", skipped, "| bytes", os.path.getsize(OUT + "/draw-data.json"))
print("DD2 seats with a two-candidate estimate:", len(pairs), "of", len(seat), "| without:", sorted(set(seat) - set(pairs)))
print("DD3 pairs:", collections.Counter(tuple(sorted((p["a"], p["b"]))) for p in pairs.values()).most_common())
print("DD4 election-day estimate v the seat's counted two-candidate share, largest gaps (points):", [(round(a, 1), d, e, s) for a, d, e, s in chk[:6]], "| median gap", round(sorted(c[0] for c in chk)[len(chk) // 2], 1))
print("DD5 districts", len(dist), "| outline points", sum(len(r) for d in dist for r in d["rings"]))
