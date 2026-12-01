"""AMENDMENT 2 OF THE RANKING MODEL: One Nation voters' own Labor / Greens v Coalition level from their Senate papers
(docs/plans/prereg-flow-ranking-model-2026-12-01.md, amendment 2; Pete, 1 Dec 2026).
  Rscript scripts/fit_flow_ranking.R --configs=e1,e2,e3 --tag=e   ->  pred-<election>-e.csv, vic2026-e.csv
  Rscript scripts/flow_ranking_shipped.R --vic-state=C:/night28/night-state-vic-2026.rds  ->  shipped-<election>.csv
  python -I scripts/flow_ranking_score3.py [dir]

Runs scripts/flow_ranking_score.py first (same events, targets and score()) and prints, with the EVENTS, SEATS (distinct
election and seat), VOTES and ELECTIONS every row rests on:
  FRU1  e1, e2, e3 (own-row weight 4, 16, 64) and OWN (weight nested on earlier targets) against d2, model alone, raw
  FRU2  every setting against the SHIPPED configuration (trees + calibration + Senate anchor, conditioned, shared,
        composite history), all smoothed 0.15 toward uniform as the simulator does
  FRU3  the decision rule of amendment 2
  FRU4  Victoria 2026, reported only, against the supported ranges from the counted two-candidate totals
Bits per vote, lower is better; changes are means over elections of each election's vote-weighted difference, SE
across elections; negative = the arm is better than the reference.
"""
import csv, io, os, sys, glob, collections, runpy, contextlib
HERE = os.path.dirname(os.path.abspath(__file__))
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    G = runpy.run_path(os.path.join(HERE, "flow_ranking_score.py"))
print("FRU0 base scorer ran: " + [l for l in buf.getvalue().splitlines() if l.startswith("FRQ2")][0])
PRED, TARGETS, evs_by, ALL, MP, DAY = G["PRED"], G["TARGETS"], G["evs_by"], G["ALL"], G["MP"], G["DAY"]
paired, tags, score, pair_ce, INF = G["paired"], G["tags"], G["score"], G["pair_ce"], G["INF"]
SMOOTH = 0.15
def nested_alone(family, default):
    out = {}; acc = {c: 0.0 for c in family}
    for E in TARGETS:
        out[E] = min(family, key=lambda c: acc[c]) if any(v > 0 for v in acc.values()) else default
        for ev in evs_by[E]:
            for c in family: acc[c] += ev["ce"][(c, INF)]
    return out
OWN = nested_alone(["e1", "e2", "e3"], "e1")
for E in TARGETS:
    for ev in evs_by[E]:
        for c in ("c11", "d2", "e1", "e2", "e3"): ev["arm"][c] = ev["ce"][(c, INF)]
        ev["arm"]["OWN"] = ev["ce"][(OWN[E], INF)]
def more_tags(ev):
    t = tags(ev)
    if ev["X"] == "ONP":
        t.append("One Nation excluded, exactly two left" if len(ev["S"]) == 2 else "One Nation excluded, three or more left")
        if ev["S"] == frozenset(("ALP", "LNP")): t.append("One Nation excluded, Labor and the Coalition left")
    return t
ORDER = ["All events", "One Nation excluded", "One Nation excluded, exactly two left", "One Nation excluded, Labor and the Coalition left",
         "One Nation excluded, three or more left", "One Nation among the survivors", "Coalition and One Nation both alive, third class excluded",
         "Labor / Greens / Coalition excluded, One Nation alive"]
def base(evs):
    return len(evs), len({(ev["e"], ev["seat"]) for ev in evs}), round(sum(ev["tot"] for ev in evs)), len({ev["e"] for ev in evs})
def table(evs_all, arms, ref, field, title_ref):
    SL = collections.defaultdict(list)
    for ev in evs_all:
        for t in more_tags(ev): SL[t].append(ev)
    print("    %-58s %6s %6s %11s %3s %9s | " % ("slice", "events", "seats", "votes", "el", title_ref) + " | ".join("%-17s" % a for a in arms))
    out = {}
    for t in ORDER:
        evs = SL[t]
        if not evs: continue
        n, s, v, e = base(evs); line = []
        for a in arms:
            r = paired(evs, a, ref, field=field); out[(t, a)] = r; line.append("%+.4f (%.4f)" % (r["mu"], r["se"]))
            ROWS.append(dict(table="v " + ref, slice=t, arm=a, events=n, seats=s, votes=v, elections=e, ref_bits=r["ref_bits"], arm_bits=r["bits"], change=r["mu"], se=r["se"], better=r["better"], worse=r["worse"]))
        print("    %-58s %6d %6d %11s %3d %9.4f | " % (t, n, s, format(v, ","), e, r["ref_bits"]) + " | ".join("%-17s" % x for x in line))
    return SL, out
ROWS = []
print("\nFRU1 AGAINST d2 (the model this extends), each setting as the model alone, raw score. Column 'd2' = d2's bits per vote")
print("    (lower is better); then each arm's mean per-election change against d2 (SE); negative = better than d2.")
SL1, R1 = table(ALL, ["e1", "e2", "e3", "OWN"], "d2", "arm", "d2")
print("    OWN's weight by target after the first Senate file: " + ", ".join("%s %s" % (e, OWN[e]) for e in TARGETS if DAY[e] > "2016-07-02"))

# ---- against the shipped configuration -----------------------------------------------------------------------------
SH = {}
have = [E for E in TARGETS if os.path.exists(PRED + "/shipped-%s.csv" % E)]
for E in have:
    for r in csv.DictReader(open(PRED + "/shipped-%s.csv" % E, encoding="utf-8")):
        SH.setdefault((r["election"], r["seat"], r["round"], r["from"]), {})[r["to"]] = float(r["p"])
if not have: raise SystemExit("FRU9! no shipped-<election>.csv: run Rscript scripts/flow_ranking_shipped.R")
sm = lambda p, S: {k: (1 - SMOOTH) * p.get(k, 0.0) + SMOOTH / len(S) for k in S}
CMP = collections.OrderedDict([("SHIPPED", None), ("c11", "c11"), ("d2", "d2"), ("e1", "e1"), ("e2", "e2"), ("e3", "e3")])
M = []; miss = 0
for E in have:
    for ev in evs_by[E]:
        key = (ev["e"], ev["seat"], ev["rnd"], ev["X"]); s = SH.get(key)
        if s is None or set(s) != set(ev["S"]): miss += 1; continue
        ev["sh"] = {name: score(sm(s if c is None else MP[c][key], ev["S"]), ev) for name, c in CMP.items()}
        ev["sh"]["OWN"] = score(sm(MP[OWN[E]][key], ev["S"]), ev)
        M.append(ev)
print("\nFRU2 AGAINST WHAT SHIPS (trees + One Nation calibration + Senate anchor, conditioned on survivors, anchor also in the shared")
print("    tables, composite history; scripts/flow_ranking_shipped.R). %d elections with shipped per-seat flows; %d events matched," % (len(have), len(M)))
print("    %d not. Every arm and the shipped flows smoothed %.2f toward uniform, as the simulator does. Column 'SHIPPED' = shipped bits" % (miss, SMOOTH))
print("    per vote (lower is better); then each arm's mean per-election change against SHIPPED (SE); negative = better than what ships.")
names = ["c11", "d2", "e1", "e2", "e3", "OWN"]
SL2, R2 = table(M, names, "SHIPPED", "sh", "SHIPPED")

# ---- the rule ------------------------------------------------------------------------------------------------------
v = lambda r: "better by more than 1 SE" if r["mu"] < -r["se"] else ("WORSE by more than 1 SE" if r["mu"] > r["se"] else "within 1 SE")
print("\nFRU3 DECISION RULE OF AMENDMENT 2")
for a in ["e1", "e2", "e3", "OWN"]:
    c1 = R2[("One Nation excluded", a)]; c2 = R1[("One Nation excluded", a)]
    g_s = R2[("One Nation among the survivors", a)]; g_a = R2[("All events", a)]; g_d = R1[("All events", a)]
    d = c2["d"]; worst = None
    for e in d:
        x = [y for k, y in d.items() if k != e]; n = len(x); mu = sum(x) / n; se = (sum((y - mu) ** 2 for y in x) / (n - 1) / n) ** 0.5
        if worst is None or mu + se > worst[1] + worst[2]: worst = (e, mu, se)
    bad = []
    for E in sorted({ev["e"] for ev in SL1["One Nation excluded"]}):
        per = collections.defaultdict(lambda: [0.0, 0.0])
        for ev in evs_by[E]: z = per[ev["seat"]]; z[0] += ev["arm"][a] - ev["arm"]["d2"]; z[1] += ev["tot"]
        W = sum(z[1] for z in per.values()); m = sum(z[0] for z in per.values()) / W; n = len(per)
        se = (sum((z[1] / W) ** 2 * (z[0] / z[1] - m) ** 2 for z in per.values())) ** 0.5 * (n / max(1, n - 1)) ** 0.5
        if m > 0 and m > 2 * se: bad.append("%s %+.4f (own SE %.4f)" % (E, m, se))
    other = max(abs(R1[(t, a)]["mu"]) for t in ("One Nation among the survivors", "Coalition and One Nation both alive, third class excluded"))
    print("    %-4s 1 One Nation excluded v SHIPPED %+.4f (SE %.4f) -> %s" % (a, c1["mu"], c1["se"], "PASS (not worse by more than 1 SE)" if not c1["mu"] > c1["se"] else "FAIL (worse than what ships by more than 1 SE)"))
    print("         2 One Nation excluded v d2 %+.4f (SE %.4f) -> %s" % (c2["mu"], c2["se"], "PASS" if c2["mu"] < -c2["se"] else "FAIL (not better than d2 by more than 1 SE)"))
    print("         3 guards v SHIPPED: One Nation among the survivors %s; all matched events %s. v d2, all events %+.4f (%.4f) -> %s. Largest move on a slice these rows cannot touch: %.6f" % (v(g_s), v(g_a), g_d["mu"], g_d["se"], "PASS" if not g_d["mu"] > g_d["se"] else "FAIL", other))
    print("         4 leave one election out (clause 2): weakest without %s %+.4f (%.4f) -> %s; elections worse than d2 by more than 2 own SE: %s" % (worst[0], worst[1], worst[2], "PASS" if worst[1] < -worst[2] else "FAIL", "; ".join(bad) if bad else "none"))

# ---- Victoria 2026 -------------------------------------------------------------------------------------------------
V = collections.defaultdict(dict); LV = {}
for f in [PRED + "/vic2026.csv"] + sorted(glob.glob(PRED + "/vic2026-*.csv")):
    if not os.path.exists(f): continue
    for r in csv.DictReader(open(f, encoding="utf-8")):
        V[(r["from"], r["surv"])][r["config"]] = float(r["p"])
        if r.get("senate_level") not in (None, "", "NA"): LV[(r["from"], r["surv"], r["config"])] = float(r["senate_level"])
S = {}
if os.path.exists(PRED + "/shipped-vic2026.csv"):
    for r in csv.DictReader(open(PRED + "/shipped-vic2026.csv", encoding="utf-8")): S[(r["from"], r["surv"])] = float(r["p_mean"])
RNG = collections.OrderedDict([(("ALP", "LNP+ONP"), ("83 to 95%", "14 seats, about 50,000 votes")), (("GRN", "LNP+ONP"), ("85 to 97%", "14 seats, about 46,000 votes")),
                               (("LNP", "ALP+ONP"), ("9 to 40%", "5 seats, about 36,000 votes; weak")), (("ONP", "ALP+LNP"), ("about 10 to 15%", "47 seats, about 285,000 votes"))])
print("\nFRU4 VICTORIA 2026, REPORTED ONLY (never fitted; decides nothing). Share of the excluded class's votes to the first-named")
print("    survivor. Range = the supported range from the counted two-candidate totals, with the seats and votes it rests on (the")
print("    earlier booth-fit 'counted' figures hit 0%/100% bounds and are not measurements). Shipped = what ships now, mean over 88")
print("    seats. Senate = the fed2025 Victorian level row. Then each setting, model alone, fitted on everything before 28 Nov 2026.")
for key, (rng, rest) in RNG.items():
    lv = [LV[k] for k in LV if k[:2] == key]
    print("    %s out, %s left, to %s: range %s (%s) | shipped %s | Senate %s | " % (key[0], key[1], key[1].split("+")[0], rng, rest,
          ("%.1f%%" % (100 * S[key])) if key in S else "not computed", ("%.1f%%" % (100 * lv[-1])) if lv else "none") +
          ", ".join("%s %.1f%%" % (c, 100 * V[key][c]) for c in ("c11", "d2", "e1", "e2", "e3") if c in V[key]))
print("    pooled counted figures (Pete): everyone else 81.6% to the Coalition in Coalition v One Nation seats; 44.4% to Labor in Labor v Coalition seats.")
with open(PRED + "/score3-slices.csv", "w", newline="", encoding="utf-8") as f:
    w = csv.DictWriter(f, fieldnames=list(ROWS[0])); w.writerows([]) or w.writeheader(); w.writerows(ROWS)
print("FRU5 done; %s/score3-slices.csv" % PRED)
