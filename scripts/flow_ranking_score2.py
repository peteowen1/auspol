"""AMENDMENT 1 OF THE RANKING MODEL: the Senate sets each class's One Nation level; One Nation recency
(docs/plans/prereg-flow-ranking-model-2026-12-01.md, amendment 1; Pete, 1 Dec 2026).
  Rscript scripts/fit_flow_ranking.R            ->  pred-<election>.csv with settings d1 to d5 beside c01 to c11
  Rscript scripts/flow_ranking_shipped.R --vic-state=C:/night28/night-state-vic-2026.rds
                                                ->  shipped-<election>.csv: the SHIPPED flows (trees + One Nation
                                                    calibration + Senate anchor) at the same exclusion events
  python -I scripts/flow_ranking_score2.py [dir]

Runs scripts/flow_ranking_score.py first (same events, targets, score(); its tables are not reprinted) and adds:
  FRT1  the amendment's arms, each as the MODEL ALONE, against RANK-alone (setting c11): all events and slices
  FRT2  the decision rule of amendment 1
  FRT3  against the SHIPPED configuration, on the elections that have shipped per-seat flows; every arm (and the
        shipped flows) smoothed 0.15 toward uniform as the simulator does
  FRT4  Victoria 2026, reported only
Arms: SEN = d1, d2, d3 (Senate level weight 1, 4, 16), setting nested on earlier targets (default d2);
      REC = d4 (2-year half-life on One Nation evidence); SEN+REC = d5; d2 = the fixed setting the seat screen runs.
Bits per vote, lower is better; differences are means over elections of each election's vote-weighted difference,
SE across elections (the independent unit); negative = the first-named is better.
"""
import csv, io, os, sys, math, collections, runpy, contextlib
HERE = os.path.dirname(os.path.abspath(__file__))
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    G = runpy.run_path(os.path.join(HERE, "flow_ranking_score.py"))
first = buf.getvalue()
print("FRT0 base scorer ran: " + [l for l in first.splitlines() if l.startswith("FRQ2")][0])
PRED, TARGETS, evs_by, ALL, MP, DAY = G["PRED"], G["TARGETS"], G["evs_by"], G["ALL"], G["MP"], G["DAY"]
paired, tags, score, pair_ce, INF, BUCKETS, CHOICE = G["paired"], G["tags"], G["score"], G["pair_ce"], G["INF"], G["BUCKETS"], G["CHOICE"]
SMOOTH = 0.15

# ---- the amendment's arms, model alone -----------------------------------------------------------------------------
def nested_alone(family, default):
    """For each target, the family member with the lowest summed cross-entropy (model alone) over EARLIER targets."""
    out = {}; acc = {c: 0.0 for c in family}
    for E in TARGETS:
        seen = any(v > 0 for v in acc.values())
        out[E] = min(family, key=lambda c: acc[c]) if seen else default
        for ev in evs_by[E]:
            for c in family: acc[c] += ev["ce"][(c, INF)]
    return out
SEN_SET = nested_alone(["d1", "d2", "d3"], "d2")
FIXED = {"RANK-alone": "c11", "d1": "d1", "d2": "d2", "d3": "d3", "REC (d4)": "d4", "SEN+REC (d5)": "d5"}
for E in TARGETS:
    for ev in evs_by[E]:
        for name, c in FIXED.items():
            ev["arm"][name] = ev["ce"][(c, INF)]
            if ev["c2"]: ev["arm2"][name] = ev["c2"][(c, INF)]
        ev["arm"]["SEN"] = ev["ce"][(SEN_SET[E], INF)]
        if ev["c2"]: ev["arm2"]["SEN"] = ev["c2"][(SEN_SET[E], INF)]
def more_tags(ev):
    t = tags(ev)
    if "ONP" in ev["S"] and ev["X"] != "ONP":
        t.append("One Nation among the survivors, exactly two left" if len(ev["S"]) == 2 else "One Nation among the survivors, three or more left")
    return t
SL = collections.defaultdict(list)
for ev in ALL:
    for t in more_tags(ev): SL[t].append(ev)
NEW = ["SEN", "d2", "REC (d4)", "SEN+REC (d5)"]
ORDER = ["All events", "One Nation among the survivors", "One Nation among the survivors, exactly two left", "One Nation among the survivors, three or more left",
         "Coalition and One Nation both alive, third class excluded", "One Nation excluded", "Labor / Greens / Coalition excluded, One Nation alive",
         "Labor excluded, One Nation alive (12 events: cannot decide)", "Under 3 earlier events (incumbent's fallback)"]
n_sen = sum(1 for E in TARGETS if DAY[E] > "2016-07-02")
print("\nFRT1 THE AMENDMENT'S ARMS AGAINST RANK-alone (setting c11, the model the switch ran in Result 2). Each arm is the model")
print("    alone. First column: RANK-alone's bits per vote (lower is better). Then each arm's mean per-election change against")
print("    RANK-alone (SE); negative = better than RANK-alone. %d of the %d targets fall after the first Senate file." % (n_sen, len(TARGETS)))
print("    %-60s %6s %3s %10s | " % ("slice", "events", "el", "RANK-alone") + " | ".join("%-17s" % h for h in NEW))
rows = []
for t in ORDER:
    evs = SL[t]; line = []
    for arm in NEW:
        r = paired(evs, arm, "RANK-alone"); line.append("%+.4f (%.4f)" % (r["mu"], r["se"]))
        rows.append(dict(table="v RANK-alone", slice=t, arm=arm, events=len(evs), elections=r["n"], ref_bits=r["ref_bits"], arm_bits=r["bits"], change=r["mu"], se=r["se"], better=r["better"], worse=r["worse"]))
    print("    %-60s %6d %3d %10.4f | " % (t, len(evs), r["n"], r["ref_bits"]) + " | ".join("%-17s" % x for x in line))
print("    against the script incumbent INC, all events: " + "; ".join("%s %+.4f (%.4f)" % (a, paired(ALL, a)["mu"], paired(ALL, a)["se"]) for a in ["RANK-alone"] + NEW))
two = [ev for ev in ALL if ev["c2"]]
def pair_stat(evs, arm, ref, field="arm2"):
    per = collections.defaultdict(lambda: [0.0, 0.0])
    for ev in evs:
        w = (ev["a"].get("LNP", 0.0) + ev["a"].get("ONP", 0.0)) * ev["tot"]; z = per[ev["e"]]; z[0] += ev[field][arm] - ev[field][ref]; z[1] += w
    v = [z[0] / z[1] for z in per.values()]; mu = sum(v) / len(v); se = (sum((x - mu) ** 2 for x in v) / (len(v) - 1) / len(v)) ** 0.5
    lvl = sum(ev[field][arm] for ev in evs) / sum((ev["a"].get("LNP", 0.0) + ev["a"].get("ONP", 0.0)) * ev["tot"] for ev in evs)
    return lvl, mu, se, sum(1 for x in v if x < 0), len(v)
print("    the two-way split between the Coalition and One Nation (%d events; bits per vote reaching either), change v RANK-alone:" % len(two))
for arm in ["RANK-alone"] + NEW:
    lvl, mu, se, nb, n = pair_stat(two, arm, "RANK-alone"); print("      %-14s %.4f | %+.4f (SE %.4f), better in %d of %d" % (arm, lvl, mu, se, nb, n))
print("    SEN's setting by target (after the first Senate file): " + ", ".join("%s %s" % (e, SEN_SET[e]) for e in TARGETS if DAY[e] > "2016-07-02"))

# ---- the decision rule ---------------------------------------------------------------------------------------------
print("\nFRT2 DECISION RULE OF AMENDMENT 1 (each arm alone against RANK-alone)")
prim = SL["One Nation among the survivors"]
for arm in NEW:
    r = paired(prim, arm, "RANK-alone"); d = r["d"]
    worst = None
    for e in d:
        v = [x for k, x in d.items() if k != e]; n = len(v); mu = sum(v) / n; se = (sum((x - mu) ** 2 for x in v) / (n - 1) / n) ** 0.5
        if worst is None or mu + se > worst[1] + worst[2]: worst = (e, mu, se)
    g_all = paired(ALL, arm, "RANK-alone"); g_x = paired(SL["One Nation excluded"], arm, "RANK-alone")
    r2 = paired(SL["One Nation among the survivors, exactly two left"], arm, "RANK-alone"); r3 = paired(SL["One Nation among the survivors, three or more left"], arm, "RANK-alone")
    bad = []
    for E in sorted({ev["e"] for ev in prim}):
        per = collections.defaultdict(lambda: [0.0, 0.0])
        for ev in evs_by[E]: z = per[ev["seat"]]; z[0] += ev["arm"][arm] - ev["arm"]["RANK-alone"]; z[1] += ev["tot"]
        W = sum(z[1] for z in per.values()); m = sum(z[0] for z in per.values()) / W; n = len(per)
        se = (sum((z[1] / W) ** 2 * (z[0] / z[1] - m) ** 2 for z in per.values())) ** 0.5 * (n / max(1, n - 1)) ** 0.5
        if m > 2 * se and m > 0: bad.append("%s %+.4f (own SE %.4f)" % (E, m, se))
    print("    %-13s 1 primary (One Nation among the survivors) %+.4f (SE %.4f) -> %s" % (arm, r["mu"], r["se"], "PASS" if r["mu"] < -r["se"] else "FAIL (not better by more than 1 SE)"))
    print("    %-13s   two left %+.4f (%.4f), three or more left %+.4f (%.4f) -> %s" % ("", r2["mu"], r2["se"], r3["mu"], r3["se"], "REVERSAL: gain on two-left cells with a loss of more than 1 SE on the rest" if (r2["mu"] < 0 and r3["mu"] > r3["se"]) else "no reversal"))
    print("    %-13s 2 guards: all events %+.4f (%.4f) -> %s; One Nation excluded %+.4f (%.4f) -> %s" % ("", g_all["mu"], g_all["se"], "PASS" if not g_all["mu"] > g_all["se"] else "FAIL", g_x["mu"], g_x["se"], "PASS" if not g_x["mu"] > g_x["se"] else "FAIL"))
    print("    %-13s 3 leave one election out: weakest without %s %+.4f (%.4f) -> %s; elections worse by more than 2 own SE: %s" % ("", worst[0], worst[1], worst[2], "PASS" if worst[1] < -worst[2] else "FAIL", "; ".join(bad) if bad else "none"))
d52 = paired(prim, "SEN+REC (d5)", "d2"); print("    d5 against d2 on the primary slice: %+.4f (SE %.4f) -> the d5 seat screen %s" % (d52["mu"], d52["se"], "is SKIPPED (worse by more than 1 SE)" if d52["mu"] > d52["se"] else "runs"))

# ---- against the shipped configuration -----------------------------------------------------------------------------
SH = {}
have = [E for E in TARGETS if os.path.exists(PRED + "/shipped-%s.csv" % E)]
for E in have:
    for r in csv.DictReader(open(PRED + "/shipped-%s.csv" % E, encoding="utf-8")):
        SH.setdefault((r["election"], r["seat"], r["round"], r["from"]), {})[r["to"]] = (float(r["p"]), r["source"])
if not have:
    print("\nFRT3 no shipped-<election>.csv found: run Rscript scripts/flow_ranking_shipped.R")
else:
    sm = lambda p, S: {k: (1 - SMOOTH) * p.get(k, 0.0) + SMOOTH / len(S) for k in S}
    CMP = {"SHIPPED": None, "RANK-alone (c11)": "c11", "d2": "d2", "d3": "d3", "REC (d4)": "d4", "SEN+REC (d5)": "d5"}
    M = []; src = collections.Counter(); miss = 0
    for E in have:
        for ev in evs_by[E]:
            key = (ev["e"], ev["seat"], ev["rnd"], ev["X"]); s = SH.get(key)
            if s is None or set(s) != set(ev["S"]): miss += 1; continue
            src[next(iter(s.values()))[1]] += 1
            ev["sh"] = {}; ev["sh2"] = {} if ev["c2"] is not None else None
            for name, c in CMP.items():
                p = sm({k: v[0] for k, v in s.items()} if c is None else MP[c][key], ev["S"])
                ev["sh"][name] = score(p, ev)
                if ev["sh2"] is not None: ev["sh2"][name] = pair_ce(p, ev)
            M.append(ev)
    print("\nFRT3 AGAINST THE SHIPPED CONFIGURATION (flow trees + One Nation calibration + Senate anchor, as scripts/published_flags.R")
    print("    runs them; the seat's own cell fed its ACTUAL first preferences, else the time-forward lookup table). %d elections with" % len(have))
    print("    shipped per-seat flows: %s." % ", ".join(have))
    print("    %d events matched, %d not; shipped cell came from: %s." % (len(M), miss, ", ".join("%s %d" % kv for kv in src.most_common())))
    print("    Every arm and the shipped flows are smoothed %.2f toward uniform, as the simulator does. First column: SHIPPED bits per vote" % SMOOTH)
    print("    (lower is better). Then each arm's mean per-election change against SHIPPED (SE); negative = better than what ships.")
    names = [n for n in CMP if n != "SHIPPED"]
    print("    %-60s %6s %3s %8s | " % ("slice", "events", "el", "SHIPPED") + " | ".join("%-17s" % h for h in names))
    SLM = collections.defaultdict(list)
    for ev in M:
        for t in more_tags(ev): SLM[t].append(ev)
    for t in ORDER:
        evs = SLM[t]
        if not evs: continue
        line = []
        for arm in names:
            r = paired(evs, arm, "SHIPPED", field="sh"); line.append("%+.4f (%.4f)" % (r["mu"], r["se"]))
            rows.append(dict(table="v SHIPPED (smoothed)", slice=t, arm=arm, events=len(evs), elections=r["n"], ref_bits=r["ref_bits"], arm_bits=r["bits"], change=r["mu"], se=r["se"], better=r["better"], worse=r["worse"]))
        print("    %-60s %6d %3d %8.4f | " % (t, len(evs), r["n"], r["ref_bits"]) + " | ".join("%-17s" % x for x in line))
    twoM = [ev for ev in M if ev["sh2"] is not None]
    print("    the two-way split between the Coalition and One Nation (%d events; bits per vote reaching either), change v SHIPPED:" % len(twoM))
    for arm in ["SHIPPED"] + names:
        lvl, mu, se, nb, n = pair_stat(twoM, arm, "SHIPPED", field="sh2"); print("      %-17s %.4f | %+.4f (SE %.4f), better in %d of %d" % (arm, lvl, mu, se, nb, n))
    post = [ev for ev in SLM["One Nation among the survivors"] if DAY[ev["e"]] > "2016-07-02"]
    if post:
        print("    One Nation among the survivors, only the elections after the first Senate file (where the shipped anchor acts; %d events):" % len(post))
        print("      " + "; ".join("%s %+.4f (%.4f)" % (a, paired(post, a, "SHIPPED", field="sh")["mu"], paired(post, a, "SHIPPED", field="sh")["se"]) for a in names))
    print("    MATCH OR BEAT SHIPPED (not worse by more than 1 SE) on 'One Nation among the survivors' and on all matched events:")
    for arm in names:
        a = paired(SLM["One Nation among the survivors"], arm, "SHIPPED", field="sh"); b = paired(M, arm, "SHIPPED", field="sh")
        v = lambda r: "better by more than 1 SE" if r["mu"] < -r["se"] else ("WORSE by more than 1 SE" if r["mu"] > r["se"] else "within 1 SE")
        print("      %-17s One Nation slice: %s; all events: %s" % (arm, v(a), v(b)))

# ---- Victoria 2026 -------------------------------------------------------------------------------------------------
vf = PRED + "/vic2026.csv"; sf = PRED + "/shipped-vic2026.csv"
if os.path.exists(vf):
    V = collections.defaultdict(dict); LV = {}
    for r in csv.DictReader(open(vf, encoding="utf-8")):
        V[(r["from"], r["surv"])][r["config"]] = float(r["p"])
        if r.get("senate_level") not in (None, "", "NA"): LV[(r["from"], r["surv"])] = float(r["senate_level"])
    S = {}
    if os.path.exists(sf):
        for r in csv.DictReader(open(sf, encoding="utf-8")): S[(r["from"], r["surv"])] = (float(r["p_mean"]), float(r["p_min"]), float(r["p_max"]), int(r["seat_cells"]), int(r["seats"]))
    meas = collections.OrderedDict([(("ALP", "LNP+ONP"), "about 83%"), (("GRN", "LNP+ONP"), "about 100%"), (("LNP", "ALP+ONP"), "12%"), (("ONP", "ALP+LNP"), "0 to 3%")])
    print("\nFRT4 VICTORIA 2026, REPORTED ONLY (never fitted; decides nothing). Share of the excluded class's votes to the first-named")
    print("    survivor. Counted = Pete's booth-count figures; shipped = the published configuration today (mean over seats, range);")
    print("    Senate = the fed2025 Victorian Senate level row the d settings use; then each setting, model alone, fitted on")
    print("    everything before 28 Nov 2026. The counted column is the target.")
    for key, m in meas.items():
        sh = S.get(key)
        print("    %s excluded, %s alive, to %s: counted %s | shipped %s | Senate %s | " % (key[0], key[1], key[1].split("+")[0], m,
              ("%.1f%% (%.0f to %.0f; seat cells %d of %d)" % (100 * sh[0], 100 * sh[1], 100 * sh[2], sh[3], sh[4])) if sh else "not computed",
              ("%.1f%%" % (100 * LV[key])) if key in LV else "none") + ", ".join("%s %.0f%%" % (c, 100 * V[key][c]) for c in ("c11", "d1", "d2", "d3", "d4", "d5") if c in V[key]))
with open(PRED + "/score2-slices.csv", "w", newline="", encoding="utf-8") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
print("FRT5 done; %s/score2-slices.csv" % PRED)
