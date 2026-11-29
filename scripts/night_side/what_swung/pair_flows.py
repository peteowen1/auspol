"""Preference flows by party for a chosen final pair, measured on this election's seat two-candidate totals, so a
two-candidate estimate can be made for ANY area, including seats where that pair was not the one counted (Pete, 29 Nov
2026: "it should be for the WHOLE shape ... estimate TCP of lab v coalition in the whole shape").
  python -I scripts/night_side/what_swung/pair_flows.py  ->  C:/night28/swung/draw/pair-flows.json
For a pair (A, B), over the seats where the commission is counting A against B:
   A's two-candidate share - A's first-preference share = sum over the other parties p of rate_p x p's first-preference share
with each rate_p (the share of p's votes that reach A rather than B) held between 0 and 1, fitted by least squares
weighted by the seat's two-candidate votes. Printed for each pair: the rates, how many seats, and how far the fitted
seat shares sit from the counted ones. A rate fitted on few seats, or for a party with few votes in them, is weak:
the seat count and the party's mean vote in those seats are printed beside it."""
import csv, json, collections, itertools, math, time, os
f = float
PARTY = ["Labor", "Coalition", "Greens", "One Nation", "Independent", "Other"]
KLS = {"ALP": 0, "LNP": 1, "GRN": 2, "ONP": 3, "IND": 4, "OTH": 5, "OTH_RIGHT": 5}
RAW = list(csv.DictReader(open("C:/night28/swung/booth-raw-vic2026.csv", encoding="utf-8")))
TOT = json.load(open("C:/night28/tcpcheck/tcp-seat-totals.json", encoding="utf-8"))
nk = lambda x: "".join(c for c in x.lower() if c.isalnum()); tot_by = {nk(k): v for k, v in TOT["seats"].items()}
seat = collections.defaultdict(lambda: [0] * 6)
for r in RAW: seat[r["district"]][KLS[r["kls"]]] += int(f(r["votes"]))
obs = collections.defaultdict(list)
for d, sv in seat.items():
    t = tot_by.get(nk(d))
    if not t or len(t) != 2 or t[0]["party_class"] not in KLS or t[1]["party_class"] not in KLS: continue
    a, b = KLS[t[0]["party_class"]], KLS[t[1]["party_class"]]
    if a == b or 5 in (a, b) or t[0]["votes"] + t[1]["votes"] < 1000: continue
    if a > b: a, b = b, a; t = [t[1], t[0]]
    T = sum(sv); obs[(a, b)].append(dict(d=d, fp=[v / T for v in sv], share=t[0]["votes"] / (t[0]["votes"] + t[1]["votes"]), w=t[0]["votes"] + t[1]["votes"]))
def solve(M, y):   # tiny Gaussian elimination
    n = len(y); A = [row[:] + [y[i]] for i, row in enumerate(M)]
    for i in range(n):
        p = max(range(i, n), key=lambda r: abs(A[r][i]))
        if abs(A[p][i]) < 1e-12: return None
        A[i], A[p] = A[p], A[i]
        for r in range(n):
            if r != i:
                m = A[r][i] / A[i][i]; A[r] = [x - m * z for x, z in zip(A[r], A[i])]
    return [A[i][n] / A[i][i] for i in range(n)]
def fit(rows, others):
    # bounded least squares by trying every way of pinning rates at 0 or 1 (at most 3^4 = 81 cases) and keeping the best
    best = None
    for state in itertools.product((None, 0.0, 1.0), repeat=len(others)):
        free = [i for i, s in enumerate(state) if s is None]
        yy = [r["share"] - r["fp"][r["_a"]] - sum(s * r["fp"][others[i]] for i, s in enumerate(state) if s is not None) for r in rows]
        if free:
            M = [[sum(r["w"] * r["fp"][others[i]] * r["fp"][others[j]] for r in rows) for j in free] for i in free]
            v = [sum(r["w"] * r["fp"][others[i]] * y for r, y in zip(rows, yy)) for i in free]
            sol = solve(M, v)
            if sol is None or any(x < -1e-9 or x > 1 + 1e-9 for x in sol): continue
        else: sol = []
        rate = list(state)
        for i, x in zip(free, sol): rate[i] = min(1.0, max(0.0, x))
        sse = sum(r["w"] * (r["share"] - r["fp"][r["_a"]] - sum(rate[i] * r["fp"][others[i]] for i in range(len(others)))) ** 2 for r in rows)
        if best is None or sse < best[0] - 1e-15: best = (sse, rate)
    return best
out = {}; K_PRIOR = 3.0
# SHRINKAGE, not a seat-count cliff (Pete, 29 Nov: "wheres the greens?"; and his standing rule: shrink a thin estimate
# toward a prior rather than refuse it). Every pair is fitted with K_PRIOR pseudo-seats per party pulling that party's
# rate toward a prior, so a pair counted in 46 seats barely moves and one counted in 1 seat is mostly its prior.
# The prior: for a pair on opposite sides (Labor or Greens against the Coalition or One Nation), the rates measured for
# Labor v Coalition, read by side (a left party's votes go left at the Greens-to-Labor rate, a right party's go right at
# the One Nation-to-Coalition rate, independents and others as measured there); for a pair on the same side, and for
# Labor v Coalition itself, the pair's own pooled rate for everyone else. Pairs with an independent are not offered:
# an independent is a person, and one seat's independent says little about another's.
SIDE = {0: "L", 2: "L", 1: "R", 3: "R"}
def prior_for(a, b, others, pooled, lvc):
    if lvc is None or a not in SIDE or b not in SIDE or SIDE[a] == SIDE[b]: return [pooled] * len(others)
    left_keeps = lvc[2]; right_keeps = 1 - lvc[3]      # Greens to Labor; One Nation to the Coalition
    pr = []
    for o in others:
        if o in SIDE: to_own = left_keeps if SIDE[o] == "L" else right_keeps; pr.append(to_own if SIDE[o] == SIDE[a] else 1 - to_own)
        else: pr.append(lvc[o] if SIDE[a] == "L" else 1 - lvc[o])
    return pr
LVC = None
for (a, b), rows in sorted(obs.items(), key=lambda kv: -len(kv[1])):
    others = [i for i in range(6) if i not in (a, b)]
    for r in rows: r["_a"] = a
    name = "%s v %s" % (PARTY[a], PARTY[b])
    if 4 in (a, b):
        print("PF0 %-26s %2d seats: a pair with an independent is not offered for a whole area" % (name, len(rows))); continue
    W = sum(r["w"] for r in rows); mw = W / len(rows)
    pooled0 = sum(r["w"] * (r["share"] - r["fp"][a]) for r in rows) / sum(r["w"] * (1 - r["fp"][a] - r["fp"][b]) for r in rows)
    prior = prior_for(a, b, others, min(1.0, max(0.0, pooled0)), LVC)
    pseudo = []
    for i, o in enumerate(others):
        m = sum(r["w"] * r["fp"][o] for r in rows) / W; fp = [0.0] * 6; fp[o] = max(m, 0.02)
        # the prior's weight falls as the pair has more seats: K x K / (K + n) seats' worth (2.25 seats at n = 1, 0.9 at 7,
        # 0.18 at 46). A flat 3 seats' worth dragged the well-measured Labor v Coalition rates toward its pooled rate
        # (Greens to Labor 83% -> 67%) and made its fit worse (1.5 -> 2.0 points), because a party's rate is pinned
        # only by how its vote VARIES across seats, which is far less information than the seat count suggests.
        pseudo.append(dict(d="(prior)", fp=fp, share=prior[i] * fp[o], w=K_PRIOR * mw * K_PRIOR / (K_PRIOR + len(rows)), _a=a))
    sse, rate = fit(rows + pseudo, others)
    pred = [r["fp"][a] + sum(rate[i] * r["fp"][others[i]] for i in range(len(others))) for r in rows]
    err = [100 * (p - r["share"]) for p, r in zip(pred, rows)]; rmse = math.sqrt(sum(r["w"] * e * e for r, e in zip(rows, err)) / W)
    pooled = sum(r["w"] * (r["share"] - r["fp"][a]) for r in rows) / sum(r["w"] * (1 - r["fp"][a] - r["fp"][b]) for r in rows)
    if (a, b) == (0, 1): LVC = {o: rate[i] for i, o in enumerate(others)}
    print("PF1 %-26s %2d seats | share of each other party's votes reaching %s (prior in brackets):" % (name, len(rows), PARTY[a]))
    for i, o in enumerate(others): print("      %-12s %5.1f%%  [%5.1f%%]  (mean vote in these seats %.1f%%)" % (PARTY[o], 100 * rate[i], 100 * prior[i], 100 * sum(r["w"] * r["fp"][o] for r in rows) / W))
    print("      all others pooled %.1f%% | fitted v counted seat share: typical gap %.1f points, largest %.1f (%s)" % (100 * pooled, rmse, max(abs(e) for e in err), rows[max(range(len(rows)), key=lambda k: abs(err[k]))]["d"]))
    out[name] = dict(a=PARTY[a], b=PARTY[b], seats=len(rows), to_a=[1.0 if i == a else 0.0 if i == b else round(rate[others.index(i)], 4) for i in range(6)],
                     pooled_others_to_a=round(pooled, 4), typical_gap_points=round(rmse, 2), districts=sorted(r["d"] for r in rows), rough=len(rows) < 8)
os.makedirs("C:/night28/swung/draw", exist_ok=True)
json.dump(dict(built_at=time.strftime("%Y-%m-%dT%H:%M:%S+1100"), tcp_totals_as_at=TOT.get("built_at"), counted_as_at=RAW[0]["snapshot"], parties=PARTY, pairs=out,
               note="to_a[i] = the estimated share of party i's first-preference votes that end with the pair's first-named party, measured across the seats where the commission counted that pair. 1 for the party itself, 0 for its opponent."),
          open("C:/night28/swung/draw/pair-flows.json", "w", encoding="utf-8"), indent=1)
print("PF2 pairs offered:", list(out))
