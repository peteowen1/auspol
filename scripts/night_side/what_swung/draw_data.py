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
ev = collections.defaultdict(lambda: [0] * 6)      # early voting centre rows, (voter district, centre) -> votes by party
oth = collections.defaultdict(lambda: [0] * 6)     # vote types with no place, (district, type) -> votes by party
by_type = collections.Counter()
for r in RAW:
    v = int(f(r["votes"])); seat[r["district"]][KLS[r["kls"]]] += v; by_type[r["booth_type"]] += v
    if r["booth_type"] == "ordinary": bb[(r["district"], r["booth"])][KLS[r["kls"]]] += v
    elif r["booth_type"] == "early": ev[(r["district"], r["booth"])][KLS[r["kls"]]] += v
    else: oth[(r["district"], r["booth_type"])][KLS[r["kls"]]] += v
# VOTE TYPES (Pete, 30 Nov 2026, via ITG: "add other forms of voting"). Early voting centres are placed from the VEC's
# early-centre list (early-centres-2026.csv, geocoded by GEO_SET=early scripts/geocode_vec_places_2026.py into
# early-centres-2026-geo.csv). A district page lists every centre that took its voters' votes, including centres in
# another district ("Melbourne - EVC 2" on Albert Park's page), so one centre can have several rows at one position.
EG = "external/reference/vec/2026/voting-locations/early-centres-2026-geo.csv"
EGEO, EGEO_N = {}, {}
if os.path.exists(EG):
    for g in csv.DictReader(open(EG, encoding="utf-8")):
        if g["ok"] == "True" and g["la"]:
            EGEO[(g["district"], g["booth"])] = (f(g["la"]), f(g["lo"])); EGEO_N.setdefault(g["booth"], (f(g["la"]), f(g["lo"])))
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
evc, early_unplaced = [], collections.defaultdict(lambda: [0] * 6)
for k, v in sorted(ev.items()):
    t = sum(v)
    if not t: continue
    evc.append(dict(d=k[0], n=k[1], v=v))
    pos = EGEO.get(k) or EGEO_N.get(k[1])
    if not pos:
        early_unplaced[k[0]] = [a + b for a, b in zip(early_unplaced[k[0]], v)]; continue
    rec = dict(d=k[0], n=k[1], t="early", la=round(pos[0], 5), lo=round(pos[1], 5), v=v)
    p = pairs.get(k[0])
    if p: rec["ta"] = round(v[p["ai"]] + p["flow"] * (t - v[p["ai"]] - v[p["bi"]]), 1)
    booths.append(rec)
# district_other: every district x every type with no place, zero rows kept so they fill in as the VEC counts them;
# "early" here holds only early votes at a centre that could not be placed. No two-candidate count by vote type: the
# VEC's by-booth two-candidate pages stopped at 7:50pm on election night and carry zeros for every type.
TYPES = ["postal", "absent", "provisional"] + sorted({t for _, t in oth} - {"postal", "absent", "provisional"})
district_other = [dict(d=d, type=ty, v=oth.get((d, ty), [0] * 6)) for d in sorted(seat) for ty in TYPES]
district_other += [dict(d=d, type="early", v=v) for d, v in sorted(early_unplaced.items())]
# check: within each seat, the estimate summed over ALL its election-day centres reproduces a sensible share
chk = []
for d, p in pairs.items():
    rs = [r for r in booths if r["d"] == d and "ta" in r and "t" not in r]; t = sum(sum(r["v"]) for r in rs)
    if t: chk.append((abs(100 * sum(r["ta"] for r in rs) / t - p["a_share"]), d, round(100 * sum(r["ta"] for r in rs) / t, 1), p["a_share"]))
chk.sort(reverse=True)
G = json.load(open("external/reference/benchmarks/vic2026/2026-11-28/ges/victoria-districts.geojson", encoding="utf-8")); dist = []
for ft in G["features"]:
    geo = ft["geometry"]; polys = geo["coordinates"] if geo["type"] == "MultiPolygon" else [geo["coordinates"]]; rings = []
    for poly in polys:
        r = poly[0]; step = max(1, len(r) // 140); pts = r[::step]
        if len(pts) >= 4: rings.append([[round(x, 4), round(y, 4)] for x, y in pts])
    dist.append(dict(name=ft["properties"].get("name") or ft["properties"].get("elect_div"), rings=rings))
# labels (Pete via ITG, 30 Nov): per district, the name readers know for each small-party class, from the count's own
# candidates (as R/night_labels.R, but WITHOUT the night class split: these first preferences keep every candidate of a
# class together, so "Victorian Socialists and 1 other" is what the bar here holds). Big four keep their usual names.
cv = collections.defaultdict(lambda: collections.Counter()); cparty = {}
for r in RAW:
    if r["kls"] in ("IND", "OTH", "OTH_RIGHT") and r["candidate"]:
        # this file's "Other" column holds OTH and OTH_RIGHT together, so one label covers both
        k2 = "IND" if r["kls"] == "IND" else "OTH"
        cv[(r["district"], k2)][r["candidate"]] += int(f(r["votes"] or 0)); cparty[(r["district"], r["candidate"])] = (r["party"] or "").strip()
labels = collections.defaultdict(dict)
for (d, k), c in sorted(cv.items()):
    top, n = c.most_common(1)[0][0], len(c); pn = cparty.get((d, top), "")
    if k == "IND" or not pn:
        sur = top.split(",")[0].strip(); nm = "Independent (%s)" % (sur[:1] + sur[1:].lower())
    else: nm = pn
    if n > 1: nm += " and %d other%s" % (n - 1, "" if n == 2 else "s")
    labels[d][k] = nm
allv = sum(int(f(r["votes"])) for r in RAW); day = sum(sum(r["v"]) for r in booths if "t" not in r)
early_placed = sum(sum(r["v"]) for r in booths if r.get("t") == "early")
votes_by_type = {"day": by_type.get("ordinary", 0), "early": by_type.get("early", 0), **{t: by_type.get(t, 0) for t in TYPES}}
assert sum(votes_by_type.values()) == allv, (votes_by_type, allv)
doc = dict(election="vic2026", kind="draw_data", counted_as_at=st, built_at=time.strftime("%Y-%m-%dT%H:%M:%S+1100"), provisional=True, parties=PARTY, gpo=[-37.8136, 144.9631],
           election_day_votes=day, all_votes_counted=allv, early_votes=by_type.get("early", 0), early_votes_placed=early_placed,
           other_votes=sum(v for t, v in by_type.items() if t not in ("ordinary", "early")), votes_by_type=votes_by_type,
           vote_types_note="From the VEC district results by voting centre pages, fetch %s: booths[].t absent = election-day centre, \"early\" = early voting centre (one row per voter district at the centre's position; positions geocoded from the VEC early-centre list, OpenStreetMap). district_other = per district, vote types with no place (postal, absent, provisional; \"early\" = early votes at a centre we could not place). evc = every early-centre row by voter district. No two-candidate count by vote type exists: the VEC's by-booth two-candidate pages stopped at 7:50pm on 28 Nov." % st, tcp_totals_as_at=TOT.get("built_at"),
           note="Election-day voting centres only (%.0f%% of all votes counted so far); early and postal votes have no location. v = first-preference votes by party in the order of 'parties'. s22 = the same centre's 2022 shares (per cent) and v22 its 2022 votes, where it existed. ta = ESTIMATED two-candidate votes for the seat pair's first-named candidate (pairs[district].a): the centre's own first preferences plus the seat's measured preference flow applied to its other votes; the commission publishes two-candidate counts by seat only." % (100 * day / allv),
           pairs={d: {k: v for k, v in p.items() if k not in ("ai", "bi", "flow")} for d, p in pairs.items()},
           flows=(json.load(open(OUT + "/pair-flows.json", encoding="utf-8"))["pairs"] if os.path.exists(OUT + "/pair-flows.json") else {}),   # pair_flows.py: party-by-party flows, for a whole-area estimate
           booths=booths, district_other=district_other, evc=evc, labels=labels, districts=dist)
json.dump(doc, open(OUT + "/draw-data.json", "w", encoding="utf-8"), separators=(",", ":"), ensure_ascii=False)
print("DD1 snapshot", st, "| voting centres", len(booths), "| election-day votes", format(day, ","), "of", format(allv, ","), "| without coordinates", skipped, "| bytes", os.path.getsize(OUT + "/draw-data.json"))
print("DD5 vote types", votes_by_type, "| early centres placed", len([r for r in booths if r.get("t") == "early"]), "rows of", len(evc), "|", format(early_placed, ","), "of", format(by_type.get("early", 0), ","), "early votes")
print("DD2 seats with a two-candidate estimate:", len(pairs), "of", len(seat), "| without:", sorted(set(seat) - set(pairs)))
print("DD3 pairs:", collections.Counter(tuple(sorted((p["a"], p["b"]))) for p in pairs.values()).most_common())
print("DD4 election-day estimate v the seat's counted two-candidate share, largest gaps (points):", [(round(a, 1), d, e, s) for a, d, e, s in chk[:6]], "| median gap", round(sorted(c[0] for c in chk)[len(chk) // 2], 1))
print("DD5 districts", len(dist), "| outline points", sum(len(r) for d in dist for r in d["rings"]))
