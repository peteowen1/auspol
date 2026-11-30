"""A second round of fun facts, computed from raw votes and the what-swung files (Pete, 29 Nov 6pm: "be creative").
  python -I new_facts.py
Raw candidate votes per booth: C:/night28/swung/booth-raw-vic2026.csv (booth_raw.R). Coordinates and 2022 shares:
what-swung-booths. Seats: what-swung-seats. Nothing is written; this prints the numbers for checking."""
import csv, collections, math, statistics as st
f = float
R = list(csv.DictReader(open("C:/night28/swung/booth-raw-vic2026.csv", encoding="utf-8")))
for r in R: r["votes"] = int(f(r["votes"]))
S = list(csv.DictReader(open("C:/night28/swung/what-swung-seats-vic2026.csv", encoding="utf-8"))); d = {s["district"]: s for s in S}
B = list(csv.DictReader(open("C:/night28/swung/what-swung-booths-vic2026.csv", encoding="utf-8")))
print("raw snapshot", R[0]["snapshot"], "| votes", format(sum(r["votes"] for r in R), ","))
P4 = ["ALP", "LNP", "GRN", "ONP"]; NM = {"ALP": "Labor", "LNP": "Coalition", "GRN": "Greens", "ONP": "One Nation"}
tot = collections.Counter(); bt = collections.defaultdict(collections.Counter)
for r in R:
    tot[r["kls"]] += r["votes"]; bt[r["booth_type"]][r["kls"]] += r["votes"]
T = sum(tot.values())
print("\n1 STATEWIDE VOTES so far:", {k: (format(v, ","), round(100 * v / T, 1)) for k, v in tot.most_common()})
fav = collections.Counter(s["model_favourite"] for s in S)
print("2 VOTES PER SEAT AHEAD:", {NM[k]: (fav[k], format(round(tot[k] / fav[k]), ",")) for k in P4 if fav[k]})
print("  seat share v vote share:", {NM[k]: ("%.0f%% of seats" % (100 * fav[k] / 88), "%.1f%% of votes" % (100 * tot[k] / T)) for k in P4})
a26 = sorted(((f(s["fp_alp_2022"]) + f(s["mswing_alp"])), s["district"]) for s in S); a22 = sorted(f(s["fp_alp_2022"]) for s in S)
best = a26[-1]; print("3 LABOR'S BEST SEAT now (like-for-like result):", best, "| raw", d[best[1]]["fp_alp_2026"], "| seats where Labor's 2022 vote was HIGHER than that:", sum(1 for x in a22 if x > best[0]), "of 88 | Labor 2022 statewide 37.0")
print("  Labor's 2022 median seat:", round(st.median(a22), 1), "| 2026 median:", round(st.median([x for x, _ in a26]), 1), "| seats over 30% now:", sum(1 for x, _ in a26 if x > 30), "| over 40% in 2022:", sum(1 for x in a22 if x > 40))
low = sorted((f(s["fp_%s_2026" % s["model_favourite"].lower()]), s["district"], s["model_favourite"], s["model_favourite_prob"]) for s in S)
print("4 LOWEST first-preference vote of a party ahead in its seat:", low[:5], "| ahead with under 30%:", sum(1 for x in low if x[0] < 30), "| under 35%:", sum(1 for x in low if x[0] < 35))
# booths
bb = collections.defaultdict(collections.Counter)
for r in R:
    if r["booth_type"] == "ordinary": bb[(r["district"], r["booth"])][r["kls"]] += r["votes"]
bb = {k: v for k, v in bb.items() if sum(v.values()) >= 200}
sw = {k: 100 * tot[k] / T for k in P4}
def dist_state(v):
    t = sum(v.values()); return math.sqrt(sum((100 * v[k] / t - sw[k]) ** 2 for k in P4))
bw = sorted((dist_state(v), k, {p: round(100 * v[p] / sum(v.values()), 1) for p in P4}, sum(v.values())) for k, v in bb.items())[:3]
print("5 VICTORIA IN ONE BOOTH (closest to the statewide four-party result; statewide", {k: round(x, 1) for k, x in sw.items()}, "):"); [print("   ", x) for x in bw]
topb = collections.Counter(max(P4 + ["IND", "OTH", "OTH_RIGHT"], key=lambda p: v[p]) for v in bb.values()); print("6 WHO TOPPED each voting centre (200+ votes):", dict(topb), "of", len(bb))
G = {(b["district"], b["booth"]): b for b in B if b["lat"] and b["booth_type"] == "ordinary"}
GPO = (-37.8136, 144.9631)
def km(la, lo):
    p1, p2 = math.radians(GPO[0]), math.radians(la); dl = math.radians(lo - GPO[1])
    return 6371 * 2 * math.asin(math.sqrt(math.sin((p2 - p1) / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2))
pts = [(km(f(G[k]["lat"]), f(G[k]["lon"])), v, k, f(G[k]["lat"]), f(G[k]["lon"])) for k, v in bb.items() if k in G]
print("7 DISTANCE from the Melbourne GPO, voting centres with coordinates:", len(pts))
bands = [(0, 5), (5, 10), (10, 20), (20, 40), (40, 100), (100, 200), (200, 1000)]
for lo_, hi in bands:
    c = collections.Counter(); n = 0
    for dk, v, *_ in pts:
        if lo_ <= dk < hi: c.update(v); n += 1
    t = sum(c.values()); print("   %3d-%4d km: %4d centres, %7s votes | %s" % (lo_, hi, n, format(t, ","), ", ".join("%s %.1f" % (NM[p], 100 * c[p] / t) for p in P4)))
xs = [dk for dk, v, *_ in pts]; ws = [sum(v.values()) for _, v, *_ in pts]
for p in P4:
    ys = [100 * v[p] / sum(v.values()) for _, v, *_ in pts]; mx = sum(x * w for x, w in zip(xs, ws)) / sum(ws); my = sum(y * w for y, w in zip(ys, ws)) / sum(ws)
    b_ = sum(w * (x - mx) * (y - my) for x, y, w in zip(xs, ys, ws)) / sum(w * (x - mx) ** 2 for x, w in zip(xs, ws))
    lx = [math.log10(max(x, 1)) for x in xs]; mlx = sum(x * w for x, w in zip(lx, ws)) / sum(ws)
    bl = sum(w * (x - mlx) * (y - my) for x, y, w in zip(lx, ys, ws)) / sum(w * (x - mlx) ** 2 for x, w in zip(lx, ws))
    r_ = sum(w * (x - mlx) * (y - my) for x, y, w in zip(lx, ys, ws)) / math.sqrt(sum(w * (x - mlx) ** 2 for x, w in zip(lx, ws)) * sum(w * (y - my) ** 2 for y, w in zip(ys, ws)))
    print("   %-10s %+.1f points per 100 km (straight line) | %+.1f points for every tenfold increase in distance (r %.2f)" % (NM[p], 100 * b_, bl, r_))
print("8 WHERE THE AVERAGE VOTER OF EACH PARTY VOTED (vote-weighted, election-day voting centres):")
for p in P4 + ["ALL"]:
    w = [(sum(v.values()) if p == "ALL" else v[p]) for _, v, *_ in pts]; W = sum(w)
    la = sum(x[3] * wi for x, wi in zip(pts, w)) / W; lo = sum(x[4] * wi for x, wi in zip(pts, w)) / W
    md = sum(x[0] * wi for x, wi in zip(pts, w)) / W; srt = sorted(zip([x[0] for x in pts], w)); acc = 0; med = None
    for dk, wi in srt:
        acc += wi
        if acc >= W / 2: med = dk; break
    near = min(pts, key=lambda x: (x[3] - la) ** 2 + ((x[4] - lo) * math.cos(math.radians(la))) ** 2)
    print("   %-10s centre of its vote: %.3f, %.3f = %.0f km from the GPO, nearest voting centre %s (%s) | average voter %.0f km out, median %.0f km" % (NM.get(p, "Everyone"), la, lo, km(la, lo), near[2][1], near[2][0], md, med))
print("9 HOW PEOPLE VOTED BY WHEN/HOW (share of each kind of vote counted so far):")
for k, c in sorted(bt.items(), key=lambda x: -sum(x[1].values())):
    t = sum(c.values()); print("   %-18s %9s votes | %s" % (k, format(t, ","), ", ".join("%s %.1f" % (NM[p], 100 * c[p] / t) for p in P4)))
print("10 SIZE: biggest and smallest voting centres")
allb = collections.defaultdict(collections.Counter)
for r in R:
    if r["booth_type"] == "ordinary": allb[(r["district"], r["booth"])][r["kls"]] += r["votes"]
srt = sorted(((sum(v.values()), k, v.most_common(2)) for k, v in allb.items() if sum(v.values()) > 0)); print("   smallest:", srt[:3]); print("   biggest:", srt[-2:])
lab22 = [b for b in B if b["booth_type"] == "ordinary" and b["matched_2022"] == "TRUE" and f(b["votes_2026"]) >= 200]
print("11 LABOR MAJORITIES: voting centres where Labor had 50%+ in 2022:", sum(1 for b in lab22 if f(b["fp_alp_2022"]) >= 50), "of", len(lab22), "| in 2026:", sum(1 for b in lab22 if f(b["fp_alp_2026"]) >= 50), "| 40%+ then:", sum(1 for b in lab22 if f(b["fp_alp_2022"]) >= 40), "now:", sum(1 for b in lab22 if f(b["fp_alp_2026"]) >= 40))
MCG = 100024; exp = 0.3703 * T
print("12 MCG: Labor has %s votes of %s counted; at its 2022 like-for-like share (37.0%%) it would have %s: %s fewer = %.1f MCGs (capacity %s)" % (format(tot["ALP"], ","), format(T, ","), format(round(exp), ","), format(round(exp - tot["ALP"]), ","), (exp - tot["ALP"]) / MCG, format(MCG, ",")))
print("   One Nation's %s votes = %.1f MCGs; One Nation minus Labor = %s" % (format(tot["ONP"], ","), tot["ONP"] / MCG, format(tot["ONP"] - tot["ALP"], ",")))
tie = [(k, v["ALP"], sum(v.values())) for k, v in bb.items() if v["ALP"] == v["GRN"] and v["ALP"] > 0]; print("13 LABOR = GREENS to the vote at", len(tie), "voting centres:", tie[:5])
thr = sorted((max(v[p] for p in P4) / sum(v.values()) * 100, k, max(P4, key=lambda p: v[p]), sum(v.values())) for k, v in bb.items()); print("14 LOWEST winning share at a voting centre:", [(round(a, 1), k, p, n) for a, k, p, n in thr[:3]], "| HIGHEST:", [(round(a, 1), k, p, n) for a, k, p, n in thr[-3:]])
onp_first_booths = sorted(((v["ONP"] / sum(v.values()) * 100, km(f(G[k]["lat"]), f(G[k]["lon"])), k) for k, v in bb.items() if k in G and max(P4, key=lambda p: v[p]) == "ONP"), key=lambda x: x[1])
print("15 CLOSEST voting centre to the GPO that One Nation topped:", [(round(a, 1), round(b_), k) for a, b_, k in onp_first_booths[:3]])
grn_far = sorted(((km(f(G[k]["lat"]), f(G[k]["lon"])), v["GRN"] / sum(v.values()) * 100, k) for k, v in bb.items() if k in G and max(P4, key=lambda p: v[p]) == "GRN"), reverse=True)
print("16 FURTHEST voting centre from the GPO that the Greens topped:", [(round(a), round(b_, 1), k) for a, b_, k in grn_far[:3]])
alp_far = sorted(((km(f(G[k]["lat"]), f(G[k]["lon"])), v["ALP"] / sum(v.values()) * 100, k) for k, v in bb.items() if k in G and max(P4, key=lambda p: v[p]) == "ALP"), reverse=True)
print("17 FURTHEST voting centre from the GPO that Labor topped:", [(round(a), round(b_, 1), k) for a, b_, k in alp_far[:3]], "| Labor-topped centres beyond 50 km:", sum(1 for a, *_ in alp_far if a > 50), "of", len(alp_far))
