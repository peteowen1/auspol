"""THIN-CELL BASELINE FOR PREFERENCE FLOWS, SCORED TIME-FORWARD (step 1 of docs/plans/flows-baseline-shift-2026-11-30.md).
  python -I scripts/flow_baseline_blend.py   ->  C:/night28/swung/flowshift/blend-*.csv, prints the comparison

Pete, 30 Nov 2026: "Both? Test what works best -- weight different types as well? Eg ... early greens to ON didn't
predict future flows well (probably cause early elimination is from less predictive voters or something?) Can weight
off number of votes flowing as well ... come up with a good system best you can".

An EVENT is one excluded class X in one seat and round, with the classes that received its votes (the survivors S; the
exhausted pile is left out, so optional-preferential elections score on the votes that stayed in). The target is how
those votes split across S. Every prediction for election E uses only events from elections with an EARLIER polling
day. Four candidate predictions for an event:
  direct    the cell X|S: past events with exactly this excluded class and survivor set
  rescale   cells X|S+T for one more survivor T: drop T's share, rescale the rest (averaged over T by event count)
  iterate   the same cells, but T's share passed on the way T's own votes split over S (cell T|S)
  pooled    everything X ever gave, restricted to S and rescaled (the last fallback)
INCUMBENT (an approximation of build_flow_matrix() as the forecast uses it, not a call to it): direct if it rests on
3 or more events, else rescale if available, else pooled; every past event weighted by its votes, all elections equal.
BLEND: p = w*direct + (1-w)*(m*iterate + (1-m)*rescale), w = n/(n+k), n = events behind the direct cell; falls back to
whichever of the parts exist, then to pooled. Past events weighted by votes^alpha (alpha 0 = every exclusion counts the
same, Pete's "weight off number of votes"), by 0.5^(age/half-life) and by g when from the same jurisdiction.
Parameters (alpha, half-life, g, k, m) are chosen SEPARATELY for each cell type (survivors 2 / 3 / 4+ = late / middle /
early exclusion, crossed with major / minor excluded party) and, for scoring election E, ONLY on the scores of earlier
target elections (nested time-forward). Score: vote-weighted cross-entropy (bits per vote; lower is better) and the
vote-weighted share error (points: half the summed absolute error over survivors; lower is better).
"""
import csv, glob, math, collections, itertools, os, time
T0 = time.time()
D = "C:/dev/auspol/external/elections"; OUT = "C:/night28/swung/flowshift"; os.makedirs(OUT, exist_ok=True)
FILES = [f for f in glob.glob(D + "/*transfers.csv") if "detail" not in f]
DAY = {r["election"]: r["day"] for r in csv.DictReader(open(OUT + "/election-dates.csv", encoding="utf-8"))}
agg = collections.defaultdict(lambda: collections.defaultdict(float))
for f in FILES:
    for r in csv.DictReader(open(f, encoding="utf-8")):
        if r["to"] in ("EXH", "EXHAUSTED", ""): continue
        v = float(r["votes"] or 0)
        if v > 0: agg[(r["election"], r["seat"], r["round"], r["from"])][r["to"]] += v
yr = lambda d: int(d[:4]) + (int(d[5:7]) - 1) / 12 + (int(d[8:10]) - 1) / 365
EV = []
for (e, seat, rnd, X), v in agg.items():
    if e not in DAY: raise SystemExit("BB0! no polling day for " + e)
    S = frozenset(v)
    if len(S) < 2: continue
    tot = sum(v.values()); EV.append(dict(e=e, reg="".join(c for c in e if c.isalpha()), day=DAY[e], t=yr(DAY[e]), X=X, S=S, a={k: x / tot for k, x in v.items()}, tot=tot))
ELS = sorted({x["e"] for x in EV}, key=lambda e: DAY[e])
print("BB1 events %d over %d elections, %s votes moved, %d files | %.0f s" % (len(EV), len(ELS), format(round(sum(x["tot"] for x in EV)), ","), len(FILES), time.time() - T0))
assert len(EV) > 9000 and len(ELS) >= 30
MAJ = {"ALP", "LNP", "GRN", "ONP"}
bucket = lambda ev: ("late" if len(ev["S"]) == 2 else "middle" if len(ev["S"]) == 3 else "early") + ("/major" if ev["X"] in MAJ else "/minor")
ALPHA = (0.0, 0.5, 1.0); HL = (999.0, 8.0, 4.0); G = (1.0, 3.0); K = (0.5, 1, 2, 4, 8, 16, 32); M = (0.0, 0.25, 0.5, 0.75, 1.0)
VAR = list(itertools.product(ALPHA, HL, G)); INC = (1.0, 999.0, 1.0)
def tables(train, tE, regE, var):
    al, hl, g = var; cell = {}; pool = collections.defaultdict(lambda: collections.defaultdict(float)); pw = collections.defaultdict(float)
    for ev in train:
        w = ev["tot"] ** al * 0.5 ** ((tE - ev["t"]) / hl) * (g if ev["reg"] == regE else 1.0)
        c = cell.get((ev["X"], ev["S"]))
        if c is None: c = cell[(ev["X"], ev["S"])] = [0.0, collections.defaultdict(float), 0]
        c[0] += w; c[2] += 1
        for k, x in ev["a"].items(): c[1][k] += w * x; pool[ev["X"]][k] += w * x
        pw[ev["X"]] += w
    return cell, pool
def norm(d, S):
    s = sum(d.get(k, 0.0) for k in S)
    return {k: d.get(k, 0.0) / s for k in S} if s > 0 else {k: 1.0 / len(S) for k in S}
ALLC = ("ALP", "LNP", "GRN", "ONP", "IND", "OTH", "OTH_RIGHT")
def parts(ev, cell, pool):
    X, S = ev["X"], ev["S"]; c = cell.get((X, S))
    pd = ({k: c[1][k] / c[0] for k in S}, c[2]) if c and c[0] > 0 else (None, 0)
    rs, its, wr, wi = collections.defaultdict(float), collections.defaultdict(float), 0.0, 0.0
    for T in ALLC:
        if T in S: continue
        sup = cell.get((X, S | {T}))
        if not sup or sup[0] <= 0: continue
        sh = {k: sup[1][k] / sup[0] for k in S | {T}}; n = sup[2]
        r = norm(sh, S)
        for k in S: rs[k] += n * r[k]
        wr += n
        tt = cell.get((T, S))
        if tt and tt[0] > 0:
            for k in S: its[k] += n * (sh[k] + sh[T] * tt[1][k] / tt[0])
            wi += n
    pr = {k: rs[k] / wr for k in S} if wr else None
    pi = norm({k: its[k] / wi for k in S}, S) if wi else None
    p0 = norm(pool.get(X, {}), S)
    return pd, pr, pi, p0
def score(p, ev):
    ce = -sum(x * math.log2(max(p.get(k, 0.0), 1e-3)) for k, x in ev["a"].items())
    err = 50 * sum(abs(p.get(k, 0.0) - ev["a"].get(k, 0.0)) for k in ev["S"])
    return ce * ev["tot"], err * ev["tot"]
def blend(pd, n, pr, pi, p0, k, m, S):
    o = {kk: m * pi[kk] + (1 - m) * pr[kk] for kk in S} if (pr and pi) else (pi or pr or p0)
    if pd is None: return o
    w = n / (n + k); return {kk: w * pd[kk] + (1 - w) * o[kk] for kk in S}
# R[E][bucket][(var,k,m)] = [ce, err, votes]; INCUMBENT[E][bucket] = [ce, err, votes]; thin/thick split for the report
R = {}; INCUMBENT = {}; THIN = collections.defaultdict(lambda: collections.defaultdict(lambda: [0.0, 0.0, 0.0]))
TARGETS = [e for e in ELS if sum(1 for x in ELS if DAY[x] < DAY[e]) >= 3]
evs_by = collections.defaultdict(list)
for ev in EV: evs_by[ev["e"]].append(ev)
for E in TARGETS:
    train = [ev for ev in EV if ev["day"] < DAY[E]]; tE = yr(DAY[E]); regE = "".join(c for c in E if c.isalpha())
    R[E] = collections.defaultdict(lambda: collections.defaultdict(lambda: [0.0, 0.0, 0.0])); INCUMBENT[E] = collections.defaultdict(lambda: [0.0, 0.0, 0.0])
    for var in VAR:
        cell, pool = tables(train, tE, regE, var)
        for ev in evs_by[E]:
            b = bucket(ev); pd, pr, pi, p0 = parts(ev, cell, pool); S = ev["S"]
            if var == INC:
                pinc = pd[0] if (pd[0] is not None and pd[1] >= 3) else (pr or p0)
                c_, e_ = score(pinc, ev); z = INCUMBENT[E][b]; z[0] += c_; z[1] += e_; z[2] += ev["tot"]
                th = "thin (direct cell under 10 events)" if pd[1] < 10 else "thick (10+ events)"
                z = THIN[("inc", th)][E]; z[0] += c_; z[1] += e_; z[2] += ev["tot"]
            for k in K:
                for m in M:
                    p = blend(pd[0], pd[1], pr, pi, p0, k, m, S); c_, e_ = score(p, ev); z = R[E][b][(var, k, m)]; z[0] += c_; z[1] += e_; z[2] += ev["tot"]
                    if var == INC and k == 4 and m == 0.5:   # a fixed reference blend, for the thin/thick split
                        th = "thin (direct cell under 10 events)" if pd[1] < 10 else "thick (10+ events)"
                        z = THIN[("blend k4 m.5", th)][E]; z[0] += c_; z[1] += e_; z[2] += ev["tot"]
    print("BB2 %-8s scored %5d events | %.0f s" % (E, len(evs_by[E]), time.time() - T0), flush=True)
# nested choice: for target E and bucket b, the (var,k,m) with the lowest cross-entropy summed over EARLIER targets
BUCKETS = sorted({bucket(ev) for ev in EV}); rows = []; tot_inc = [0.0, 0.0, 0.0]; tot_bl = [0.0, 0.0, 0.0]; chosen_log = []
for i, E in enumerate(TARGETS):
    for b in BUCKETS:
        if b not in INCUMBENT[E]: continue
        earlier = TARGETS[:i]
        cand = collections.defaultdict(float)
        for e2 in earlier:
            for key, z in R[e2][b].items(): cand[key] += z[0]
        if cand: best = min(cand, key=cand.get)
        else: best = None
        zi = INCUMBENT[E][b]; zb = R[E][b][best] if best else zi
        for j in range(3): tot_inc[j] += zi[j]; tot_bl[j] += zb[j]
        rows.append(dict(election=E, bucket=b, votes=round(zi[2]), inc_bits=zi[0] / zi[2], blend_bits=zb[0] / zb[2], inc_err=zi[1] / zi[2], blend_err=zb[1] / zb[2],
                         alpha=best[0][0] if best else None, half_life=best[0][1] if best else None, same_place=best[0][2] if best else None, k=best[1] if best else None, m=best[2] if best else None))
with open(OUT + "/blend-by-election.csv", "w", newline="", encoding="utf-8") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
print("\nBB3 time-forward, every target election from %s (%d elections, %s votes); lower is better on both" % (TARGETS[0], len(TARGETS), format(round(tot_inc[2]), ",")))
print("    incumbent: %.4f bits per vote, share error %.2f points" % (tot_inc[0] / tot_inc[2], tot_inc[1] / tot_inc[2]))
print("    blend    : %.4f bits per vote, share error %.2f points" % (tot_bl[0] / tot_bl[2], tot_bl[1] / tot_bl[2]))
# by bucket, and how many elections the blend beat the incumbent on
print("BB4 by cell type: votes | incumbent bits, blend bits | incumbent error, blend error | elections blend better / scored")
for b in BUCKETS:
    rr = [r for r in rows if r["bucket"] == b]; V = sum(r["votes"] for r in rr)
    if not V: continue
    f = lambda key: sum(r[key] * r["votes"] for r in rr) / V
    print("    %-14s %11s | %.4f %.4f | %5.2f %5.2f | %d / %d" % (b, format(V, ","), f("inc_bits"), f("blend_bits"), f("inc_err"), f("blend_err"), sum(1 for r in rr if r["blend_bits"] < r["inc_bits"] - 1e-9), len(rr)))
# per election, seat-clustered is not available here; election is the independent unit: paired difference and its SE
de = collections.defaultdict(lambda: [0.0, 0.0])
for r in rows: de[r["election"]][0] += (r["blend_bits"] - r["inc_bits"]) * r["votes"]; de[r["election"]][1] += r["votes"]
d = [x[0] / x[1] for x in de.values()]; mu = sum(d) / len(d); se = (sum((x - mu) ** 2 for x in d) / (len(d) - 1) / len(d)) ** 0.5
print("BB5 blend minus incumbent, mean over %d elections (each counted once): %+.4f bits per vote (SE %.4f); better in %d, worse in %d" % (len(d), mu, se, sum(1 for x in d if x < 0), sum(1 for x in d if x > 0)))
print("BB6 thin v thick direct cells (incumbent v the fixed blend k=4, m=0.5, incumbent weighting), bits per vote:")
for th in ("thin (direct cell under 10 events)", "thick (10+ events)"):
    zi = [sum(THIN[("inc", th)][e][j] for e in TARGETS) for j in range(3)]; zb = [sum(THIN[("blend k4 m.5", th)][e][j] for e in TARGETS) for j in range(3)]
    if zi[2]: print("    %-36s %11s votes | incumbent %.4f, blend %.4f | error %.2f, %.2f" % (th, format(round(zi[2]), ","), zi[0] / zi[2], zb[0] / zb[2], zi[1] / zi[2], zb[1] / zb[2]))
print("BB7 settings the nested choice lands on for the LAST target (%s), by cell type:" % TARGETS[-1])
for r in rows:
    if r["election"] == TARGETS[-1]: print("    %-14s votes^%s, half-life %s years, same place x%s, k %s, iterate share %s" % (r["bucket"], r["alpha"], "none" if r["half_life"] == 999.0 else r["half_life"], r["same_place"], r["k"], r["m"]))
# WHICH PART DOES THE WORK? The same nested time-forward choice, restricted to parts of the grid.
def nested(allowed):
    tot = [0.0, 0.0]; per = collections.defaultdict(lambda: [0.0, 0.0])
    for i, E in enumerate(TARGETS):
        for b in BUCKETS:
            if b not in INCUMBENT[E]: continue
            cand = collections.defaultdict(float)
            for e2 in TARGETS[:i]:
                for key, z in R[e2][b].items():
                    if allowed(key): cand[key] += z[0]
            z = R[E][b][min(cand, key=cand.get)] if cand else INCUMBENT[E][b]
            tot[0] += z[0]; tot[1] += z[2]; per[E][0] += z[0] - INCUMBENT[E][b][0]; per[E][1] += z[2]
    d = [x[0] / x[1] for x in per.values()]; mu = sum(d) / len(d); se = (sum((x - mu) ** 2 for x in d) / (len(d) - 1) / len(d)) ** 0.5
    return tot[0] / tot[1], mu, se, sum(1 for x in d if x < 0)
print("BB9 which part does the work (nested time-forward choice within each restriction; bits per vote, lower is better;")
print("    difference = mean over elections against the incumbent, election counted once):")
for lab, f in (("all equal weights, rescale only, shrink k fitted", lambda key: key[0] == INC and key[2] == 0.0),
               ("all equal weights, rescale + iterate fitted", lambda key: key[0] == INC),
               ("weights fitted (votes, recency, place), rescale only", lambda key: key[2] == 0.0),
               ("weights fitted, iterate only", lambda key: key[2] == 1.0),
               ("everything fitted", lambda key: True),
               ("everything fitted, no recency decay", lambda key: key[0][1] == 999.0),
               ("everything fitted, no same-place boost", lambda key: key[0][2] == 1.0),
               ("everything fitted, votes weighted fully (alpha 1)", lambda key: key[0][0] == 1.0)):
    t, mu, se, nb = nested(f)
    print("    %-54s %.4f | %+.4f (SE %.4f), better in %d of %d" % (lab, t, mu, se, nb, len(TARGETS)))
print("BB8 done in %.0f s; per election and type: %s/blend-by-election.csv" % (time.time() - T0, OUT))
