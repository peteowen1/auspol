"""THE RANKING MODEL FOR PREFERENCE FLOWS, SCORED ON THE 30 NOV FRAMEWORK (docs/plans/prereg-flow-ranking-model-2026-12-01.md).
  Rscript scripts/fit_flow_ranking.R            ->  C:/night28/swung/flowshift/ranking/pred-<election>.csv (the model's splits)
  python -I scripts/flow_ranking_score.py [dir] ->  prints every table; <dir>/score-by-election.csv, <dir>/score-slices.csv

Same events, same targets, same score() as scripts/flow_baseline_blend.py (its event build, tables(), parts() and
score() are copied unchanged below): each exclusion event of target election E is predicted from elections with an
EARLIER polling day, and scored by the vote-weighted cross-entropy of where the excluded votes went (bits per vote,
lower is better; exhausted votes left out; probability floor 0.001).

Arms (fixed in the prereg):
  INC         the 30 Nov script's incumbent: direct cell if 3+ events, else rescale, else pooled; votes-weighted
  W30         30 Nov reference: weights votes^0.5, 4-year half-life, same place x3; direct cell shrunk n/(n+k) toward
              rescale (else pooled); k nested per cell type
  PL1         ranking model with ONE group, House only (settings c01, c02), direct cell shrunk toward the model
  MIXH        two groups, House only (c05, c06)
  RANK        groups + Senate ballots (c07 to c11): THE PRIMARY ARM
  RANK-alone  RANK's setting with no direct cell (k = infinity)
"Nested": for target E the setting, then k per cell type, with the lowest summed cross-entropy over EARLIER targets.
"""
import csv, glob, math, collections, os, sys, time
T0 = time.time()
D = "C:/dev/auspol/external/elections"; DATES = "C:/night28/swung/flowshift/election-dates.csv"
PRED = sys.argv[1] if len(sys.argv) > 1 else "C:/night28/swung/flowshift/ranking"
FILES = [f for f in glob.glob(D + "/*transfers.csv") if "detail" not in f]
DAY = {r["election"]: r["day"] for r in csv.DictReader(open(DATES, encoding="utf-8"))}
agg = collections.defaultdict(lambda: collections.defaultdict(float))
for f in FILES:
    for r in csv.DictReader(open(f, encoding="utf-8")):
        if r["to"] in ("EXH", "EXHAUSTED", ""): continue
        v = float(r["votes"] or 0)
        if v > 0: agg[(r["election"], r["seat"], r["round"], r["from"])][r["to"]] += v
yr = lambda d: int(d[:4]) + (int(d[5:7]) - 1) / 12 + (int(d[8:10]) - 1) / 365
EV = []
for (e, seat, rnd, X), v in agg.items():
    if e not in DAY: raise SystemExit("FRQ0! no polling day for " + e)
    S = frozenset(v)
    if len(S) < 2: continue
    tot = sum(v.values()); EV.append(dict(e=e, seat=seat, rnd=rnd, reg="".join(c for c in e if c.isalpha()), day=DAY[e], t=yr(DAY[e]), X=X, S=S, a={k: x / tot for k, x in v.items()}, tot=tot))
ELS = sorted({x["e"] for x in EV}, key=lambda e: DAY[e])
print("FRQ1 events %d over %d elections, %s votes moved, %d files | %.0f s" % (len(EV), len(ELS), format(round(sum(x["tot"] for x in EV)), ","), len(FILES), time.time() - T0))
assert len(EV) > 9000 and len(ELS) >= 30
MAJ = {"ALP", "LNP", "GRN", "ONP"}
bucket = lambda ev: ("late" if len(ev["S"]) == 2 else "middle" if len(ev["S"]) == 3 else "early") + ("/major" if ev["X"] in MAJ else "/minor")
INC = (1.0, 999.0, 1.0); WV = (0.5, 4.0, 3.0); INF = float("inf")
K = (0.5, 1, 2, 4, 8, 16, 32, INF)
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
    rs, wr = collections.defaultdict(float), 0.0
    for T in ALLC:
        if T in S: continue
        sup = cell.get((X, S | {T}))
        if not sup or sup[0] <= 0: continue
        sh = {k: sup[1][k] / sup[0] for k in S | {T}}; n = sup[2]
        r = norm(sh, S)
        for k in S: rs[k] += n * r[k]
        wr += n
    pr = {k: rs[k] / wr for k in S} if wr else None
    p0 = norm(pool.get(X, {}), S)
    return pd, pr, p0
def score(p, ev):
    return -sum(x * math.log2(max(p.get(k, 0.0), 1e-3)) for k, x in ev["a"].items()) * ev["tot"]
def shrink(pd, n, prior, k, S):
    if pd is None or k == INF: return prior
    w = n / (n + k); return {kk: w * pd[kk] + (1 - w) * prior[kk] for kk in S}
def pair_ce(p, ev, A="LNP", B="ONP"):
    """Binary cross-entropy (bits x votes to A or B) of the split between A and B, for the Coalition v One Nation slice."""
    a, b = ev["a"].get(A, 0.0), ev["a"].get(B, 0.0); q = p.get(A, 0.0) / max(p.get(A, 0.0) + p.get(B, 0.0), 1e-12)
    q = min(max(q, 1e-3), 1 - 1e-3)
    return -(a * math.log2(q) + b * math.log2(1 - q)) * ev["tot"]

TARGETS = [e for e in ELS if sum(1 for x in ELS if DAY[x] < DAY[e]) >= 3]
CONFIGS = ["c%02d" % i for i in range(1, 12)] + ["d%d" % i for i in range(1, 6)]   # d1 to d5: prereg amendment 1, scored by scripts/flow_ranking_score2.py
CONFIGS += ["e%d" % i for i in range(1, 4)]                                           # e1 to e3: amendment 2, scripts/flow_ranking_score3.py
SETS = {"PL1": ["c01", "c02"], "MIXH": ["c05", "c06"], "RANK": ["c07", "c08", "c09", "c10", "c11"], "PL1+Senate (reported)": ["c03", "c04"]}
DEFAULT = {"PL1": "c01", "MIXH": "c05", "RANK": "c07", "PL1+Senate (reported)": "c03"}
# the model's predictions: MP[config][(election, seat, round, from)] = {to: p}
MP = {c: {} for c in CONFIGS}
for E in TARGETS:
    f = PRED + "/pred-%s.csv" % E
    if not os.path.exists(f): raise SystemExit("FRQ0! %s missing: run Rscript scripts/fit_flow_ranking.R" % f)
    for f2 in [f] + sorted(glob.glob(PRED + "/pred-%s-*.csv" % E)):   # partial runs (fit_flow_ranking.R --configs --tag) sit beside the full file
        for r in csv.DictReader(open(f2, encoding="utf-8")):
            MP[r["config"]].setdefault((r["election"], r["seat"], r["round"], r["from"]), {})[r["to"]] = float(r["p"])
evs_by = collections.defaultdict(list)
for ev in EV: evs_by[ev["e"]].append(ev)
# PASS 1: every candidate prediction's score for every target event. ev["ce"][key], key = "INC", ("W30", k), (config, k)
n_ev = 0
for E in TARGETS:
    train = [ev for ev in EV if ev["day"] < DAY[E]]; tE = yr(DAY[E]); regE = "".join(c for c in E if c.isalpha())
    assert all(ev["day"] < DAY[E] for ev in train) and not any(ev["e"] == E for ev in train)
    cellI, poolI = tables(train, tE, regE, INC); cellW, poolW = tables(train, tE, regE, WV)
    for ev in evs_by[E]:
        S = ev["S"]; n_ev += 1
        pdI, prI, p0I = parts(ev, cellI, poolI); pdW, prW, p0W = parts(ev, cellW, poolW)
        ev["n"] = pdI[1]
        pinc = pdI[0] if (pdI[0] is not None and pdI[1] >= 3) else (prI or p0I)
        ce = {"INC": score(pinc, ev)}
        onp2 = ("ONP" in S and "LNP" in S and ev["X"] not in ("ONP", "LNP"))
        c2 = {"INC": pair_ce(pinc, ev)} if onp2 else None
        for k in K:
            p = shrink(pdW[0], pdW[1], prW or p0W, k, S); ce[("W30", k)] = score(p, ev)
            if onp2: c2[("W30", k)] = pair_ce(p, ev)
        key = (ev["e"], ev["seat"], ev["rnd"], ev["X"])
        for c in CONFIGS:
            pm = MP[c].get(key)
            if pm is None or set(pm) != set(S): raise SystemExit("FRQ0! no model prediction (or wrong survivors) for %s under %s" % (key, c))
            if abs(sum(pm.values()) - 1) > 1e-6: raise SystemExit("FRQ0! model split does not sum to 1 for %s" % (key,))
            for k in K:
                p = shrink(pdW[0], pdW[1], pm, k, S); ce[(c, k)] = score(p, ev)
                if onp2: c2[(c, k)] = pair_ce(p, ev)
        ev["ce"] = ce; ev["c2"] = c2; ev["b"] = bucket(ev)
print("FRQ2 scored %d events in %d targets under %d model settings | %.0f s" % (n_ev, len(TARGETS), len(CONFIGS), time.time() - T0))
# PASS 2: nested choice. SUM[E][bucket][key] = summed cross-entropy
BUCKETS = sorted({ev["b"] for E in TARGETS for ev in evs_by[E]})
SUM = {E: collections.defaultdict(lambda: collections.defaultdict(float)) for E in TARGETS}
for E in TARGETS:
    for ev in evs_by[E]:
        z = SUM[E][ev["b"]]
        for key, v in ev["ce"].items(): z[key] += v
CHOICE = {}     # CHOICE[arm][E] = (config or "W30", {bucket: k})
def choose(E_i, family_configs, default):
    earlier = TARGETS[:E_i]
    acc = {c: {b: {k: sum(SUM[e2][b].get((c, k), 0.0) for e2 in earlier if b in SUM[e2]) for k in K} for b in BUCKETS} for c in family_configs}
    seen = {b: any(b in SUM[e2] for e2 in earlier) for b in BUCKETS}
    if not earlier: return default, {b: 4 for b in BUCKETS}
    best = min(family_configs, key=lambda c: sum(min(acc[c][b].values()) for b in BUCKETS if seen[b]))
    return best, {b: (min(K, key=lambda k: acc[best][b][k]) if seen[b] else 4) for b in BUCKETS}
ARMS = ["W30", "PL1", "MIXH", "RANK", "RANK-alone", "PL1+Senate (reported)"]
for i, E in enumerate(TARGETS):
    CHOICE.setdefault("W30", {})[E] = choose(i, ["W30"], "W30")
    for arm in ("PL1", "MIXH", "RANK", "PL1+Senate (reported)"): CHOICE.setdefault(arm, {})[E] = choose(i, SETS[arm], DEFAULT[arm])
    CHOICE.setdefault("RANK-alone", {})[E] = (CHOICE["RANK"][E][0], {b: INF for b in BUCKETS})
for E in TARGETS:
    for ev in evs_by[E]:
        ev["arm"] = {"INC": ev["ce"]["INC"]}; ev["arm2"] = {"INC": ev["c2"]["INC"]} if ev["c2"] else None
        for arm in ARMS:
            c, kb = CHOICE[arm][E]; ev["arm"][arm] = ev["ce"][(c, kb[ev["b"]])]
            if ev["c2"]: ev["arm2"][arm] = ev["c2"][(c, kb[ev["b"]])]
# SLICES
def tags(ev):
    X, S, n = ev["X"], ev["S"], ev["n"]; t = ["All events"]
    if X == "ONP": t.append("One Nation excluded")
    if "ONP" in S and X != "ONP": t.append("One Nation among the survivors")
    if "ONP" in S and "LNP" in S and X not in ("ONP", "LNP"): t.append("Coalition and One Nation both alive, third class excluded")
    if "ONP" in S and X in ("ALP", "GRN", "LNP"): t.append("Labor / Greens / Coalition excluded, One Nation alive")
    if "ONP" in S and X == "ALP": t.append("Labor excluded, One Nation alive (12 events: cannot decide)")
    if n == 0: t.append("No earlier event of the exact cell")
    if n < 3: t.append("Under 3 earlier events (incumbent's fallback)")
    if n < 10: t.append("Under 10 earlier events")
    t.append("Cell type: " + ev["b"])
    return t
def paired(evs, arm, ref="INC", field="arm"):
    """Per-election vote-weighted difference arm - ref, its mean over elections and SE across elections."""
    per = collections.defaultdict(lambda: [0.0, 0.0, 0.0, 0.0])
    for ev in evs:
        z = per[ev["e"]]; z[0] += ev[field][arm] - ev[field][ref]; z[1] += ev["tot"]; z[2] += ev[field][arm]; z[3] += ev[field][ref]
    d = {e: z[0] / z[1] for e, z in per.items()}
    v = list(d.values()); n = len(v); mu = sum(v) / n
    se = (sum((x - mu) ** 2 for x in v) / (n - 1) / n) ** 0.5 if n > 1 else float("nan")
    V = sum(z[1] for z in per.values())
    return dict(d=d, mu=mu, se=se, n=n, better=sum(1 for x in v if x < -1e-12), worse=sum(1 for x in v if x > 1e-12),
                bits=sum(z[2] for z in per.values()) / V, ref_bits=sum(z[3] for z in per.values()) / V, votes=V)
ALL = [ev for E in TARGETS for ev in evs_by[E]]
print("\nFRQ3 ALL EVENTS: %d events, %s votes, %d elections. Bits per vote (lower is better); change = mean over elections of" % (len(ALL), format(round(sum(ev["tot"] for ev in ALL)), ","), len(TARGETS)))
print("    each election's vote-weighted difference against INC, SE across elections; negative = better than the incumbent.")
print("    %-24s %-8s | %-18s | %s" % ("arm", "bits", "change v INC (SE)", "elections better / worse"))
res = {}
for arm in ["INC"] + ARMS:
    r = paired(ALL, arm); res[arm] = r
    print("    %-24s %.4f   | %+.4f (%.4f)   | %d / %d" % (arm, r["bits"], r["mu"], r["se"], r["better"], r["worse"]))
print("FRQ4 against the 30 Nov reference and the one-group model (same statistic; negative = the first arm is better):")
for a, b in (("RANK", "W30"), ("RANK", "PL1"), ("RANK", "MIXH"), ("MIXH", "PL1"), ("PL1", "W30"), ("RANK-alone", "RANK"), ("RANK-alone", "W30")):
    r = paired(ALL, a, b); print("    %-12s v %-6s %+.4f (SE %.4f), better in %d, worse in %d" % (a, b, r["mu"], r["se"], r["better"], r["worse"]))
# decision clauses
r = res["RANK"]; d = r["d"]
print("\nFRQ5 DECISION RULE (primary arm RANK against INC)")
print("    1 primary: %+.4f against SE %.4f -> %s" % (r["mu"], r["se"], "PASS (better by more than 1 SE)" if r["mu"] < -r["se"] else "FAIL"))
worst = None
for e in d:
    v = [x for k, x in d.items() if k != e]; n = len(v); mu = sum(v) / n; se = (sum((x - mu) ** 2 for x in v) / (n - 1) / n) ** 0.5
    if worst is None or mu + se > worst[1] + worst[2]: worst = (e, mu, se)
print("    2 leave one election out: weakest when %s is dropped: %+.4f (SE %.4f) -> %s" % (worst[0], worst[1], worst[2], "PASS" if worst[1] < -worst[2] else "FAIL"))
tot_gain = sum(x * sum(ev["tot"] for ev in evs_by[e]) for e, x in d.items())
shares = sorted(((x * sum(ev["tot"] for ev in evs_by[e]) / tot_gain, e) for e, x in d.items()), reverse=True)[:4]
print("      largest shares of the vote-weighted gain (reported, not a refusal): " + ", ".join("%s %.0f%%" % (e, 100 * s) for s, e in shares))
g3 = []
for sl in ("One Nation excluded", "One Nation among the survivors"):
    rr = paired([ev for ev in ALL if sl in tags(ev)], "RANK"); ok = not (rr["mu"] > rr["se"]); g3.append(ok)
    print("    3 One Nation guard, %s: %+.4f (SE %.4f, %d elections) -> %s" % (sl, rr["mu"], rr["se"], rr["n"], "PASS (not worse by more than 1 SE)" if ok else "FAIL"))
bad = []
for E in TARGETS:   # clause 4: an election worse by more than 2 SE of its own paired seat differences
    per = collections.defaultdict(lambda: [0.0, 0.0])
    for ev in evs_by[E]: z = per[ev["seat"]]; z[0] += ev["arm"]["RANK"] - ev["arm"]["INC"]; z[1] += ev["tot"]
    W = sum(z[1] for z in per.values()); m = sum(z[0] for z in per.values()) / W; n = len(per)
    se = (sum((z[1] / W) ** 2 * (z[0] / z[1] - m) ** 2 for z in per.values())) ** 0.5 * (n / max(1, n - 1)) ** 0.5
    if m > 2 * se: bad.append("%s %+.4f (own SE %.4f, %d seats)" % (E, m, se, n))
print("    4 no election worse by more than 2 SE of its own seat differences -> %s" % ("PASS" if not bad else "FAIL: " + "; ".join(bad)))
rw = paired(ALL, "RANK", "W30")
print("    5 worth wiring, RANK v W30: %+.4f (SE %.4f) -> %s" % (rw["mu"], rw["se"], "PASS (not worse by more than 1 SE)" if not (rw["mu"] > rw["se"]) else "FAIL"))
rp = paired(ALL, "RANK", "PL1"); pw = paired(ALL, "PL1", "W30")
print("    attribution: RANK better than W30 by more than 1 SE: %s; than PL1: %s" % ("yes" if rw["mu"] < -rw["se"] else "NO", "yes" if rp["mu"] < -rp["se"] else "NO"))
print("    anchor: PL1 v W30 %+.4f (SE %.4f) -> %s" % (pw["mu"], pw["se"], "ok" if pw["mu"] <= 2 * pw["se"] else "BUG CHECK NEEDED (PL1 worse than W30 by more than 2 SE)"))
# slices
print("\nFRQ6 SLICES. Bits per vote (lower is better) for INC, then each arm's mean per-election change against INC (SE);")
print("    negative = better than the incumbent. Elections = those with such events.")
SL = collections.defaultdict(list)
for ev in ALL:
    for t in tags(ev): SL[t].append(ev)
rows = []
hdr = ["W30", "PL1", "MIXH", "RANK", "RANK-alone"]
print("    %-58s %6s %11s %3s %7s | " % ("slice", "events", "votes", "el", "INC") + " | ".join("%-16s" % h for h in hdr))
for t in sorted(SL, key=lambda t: (t.startswith("Cell type"), -len(SL[t]))):
    evs = SL[t]; line = []
    for arm in hdr:
        rr = paired(evs, arm); line.append("%+.4f (%.4f)" % (rr["mu"], rr["se"]))
        rows.append(dict(slice=t, arm=arm, events=len(evs), votes=round(rr["votes"]), elections=rr["n"], inc_bits=rr["ref_bits"], arm_bits=rr["bits"], change=rr["mu"], se=rr["se"], better=rr["better"], worse=rr["worse"]))
    print("    %-58s %6d %11s %3d %7.4f | " % (t, len(evs), format(round(rr["votes"]), ","), rr["n"], rr["ref_bits"]) + " | ".join("%-16s" % x for x in line))
two = [ev for ev in ALL if ev["c2"]]
print("FRQ7 THE TWO-WAY SPLIT between the Coalition and One Nation where both are alive and a third class is excluded")
print("    (%d events; bits per vote reaching either, lower is better; change against INC, SE across elections):" % len(two))
for arm in ["INC"] + hdr:
    per = collections.defaultdict(lambda: [0.0, 0.0])
    for ev in two:
        w = (ev["a"].get("LNP", 0.0) + ev["a"].get("ONP", 0.0)) * ev["tot"]; z = per[ev["e"]]; z[0] += ev["arm2"][arm] - ev["arm2"]["INC"]; z[1] += w
    v = [z[0] / z[1] for z in per.values()]; mu = sum(v) / len(v); se = (sum((x - mu) ** 2 for x in v) / (len(v) - 1) / len(v)) ** 0.5
    lvl = sum(ev["arm2"][arm] for ev in two) / sum((ev["a"].get("LNP", 0.0) + ev["a"].get("ONP", 0.0)) * ev["tot"] for ev in two)
    print("    %-12s %.4f | %+.4f (SE %.4f), better in %d of %d" % (arm, lvl, mu, se, sum(1 for x in v if x < 0), len(v)))
    rows.append(dict(slice="Two-way Coalition v One Nation split", arm=arm, events=len(two), votes=0, elections=len(v), inc_bits=float("nan"), arm_bits=lvl, change=mu, se=se, better=sum(1 for x in v if x < 0), worse=sum(1 for x in v if x > 0)))
# settings
E = TARGETS[-1]
print("FRQ8 settings the nested choice lands on for the LAST target (%s): " % E + "; ".join("%s -> %s, k %s" % (arm, CHOICE[arm][E][0], ", ".join("%s %s" % (b, CHOICE[arm][E][1][b]) for b in BUCKETS)) for arm in ("W30", "PL1", "MIXH", "RANK")))
print("    RANK's setting by target: " + ", ".join("%s %s" % (e, CHOICE["RANK"][e][0]) for e in TARGETS))
print("FRQ9 each fixed setting with its own nested k (not an arm; shows which ingredient moves the score), change v INC (SE):")
for c in CONFIGS:
    for i, E in enumerate(TARGETS):
        ch = choose(i, [c], c)
        for ev in evs_by[E]: ev["arm"]["_" + c] = ev["ce"][(c, ch[1][ev["b"]])]; ev["arm"]["_a" + c] = ev["ce"][(c, INF)]
    rr = paired(ALL, "_" + c); ra = paired(ALL, "_a" + c)
    print("    %s  with direct cell %.4f %+.4f (%.4f) | model alone %.4f %+.4f (%.4f)" % (c, rr["bits"], rr["mu"], rr["se"], ra["bits"], ra["mu"], ra["se"]))
with open(PRED + "/score-slices.csv", "w", newline="", encoding="utf-8") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
with open(PRED + "/score-by-election.csv", "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f); w.writerow(["election", "votes", "INC"] + ARMS + ["rank_setting"])
    for E in TARGETS:
        V = sum(ev["tot"] for ev in evs_by[E]); w.writerow([E, round(V)] + ["%.5f" % (sum(ev["arm"][a] for ev in evs_by[E]) / V) for a in ["INC"] + ARMS] + [CHOICE["RANK"][E][0]])
vf = PRED + "/vic2026.csv"
if os.path.exists(vf):
    print("\nFRQ10 VICTORIA 2026, REPORTED ONLY (never fitted, decides nothing): the model fitted on everything before 28 Nov 2026,")
    print("    share of the excluded class's votes to the first-named party; Pete's booth-count figures beside it.")
    meas = {("ALP", "LNP+ONP"): "about 83% (production model 55%)", ("GRN", "LNP+ONP"): "about 100% (51%)", ("LNP", "ALP+ONP"): "12% (27%)", ("ONP", "ALP+LNP"): "0 to 3% (27%)"}
    V = collections.defaultdict(dict)
    for r in csv.DictReader(open(vf, encoding="utf-8")): V[(r["from"], r["surv"])][r["config"]] = float(r["p"])
    for key, m in meas.items():
        print("    %s excluded, %s alive, to %s: measured %s | " % (key[0], key[1], key[1].split("+")[0], m) + ", ".join("%s %.0f%%" % (c, 100 * V[key][c]) for c in CONFIGS if c in V[key]))
print("FRQ11 done in %.0f s; %s/score-by-election.csv, score-slices.csv" % (time.time() - T0, PRED))
