"""STEP 3 PROTOTYPE: the preference shift that firms up through the count, replayed over election night (plan:
docs/plans/flows-baseline-shift-2026-11-30.md). Pete, 30 Nov 2026: baseline + a shift per pair whose confidence grows
as seats are counted, starting from a value carried from earlier elections (same place 0.43 + elsewhere 0.23).
  python -I scripts/night_side/what_swung/shift_replay.py   ->  C:/night28/swung/flowshift/shift-replay.csv
For each saved fetch and each pair A v B: every seat whose counted two-candidate pair is A v B gives one observation,
  counted share to A  =  fp_A + sum over other classes o of fp_o * expit(logit(history_o) + shift)
(fp = first-preference shares counted at THAT fetch, from raw_timeline.R; the two-candidate share is the one the night
model read at that fetch, from its archived file: by-booth to 7:48pm 28 Nov, frozen to 10:29pm, seat totals after).
Each seat's error: sqrt(spread^2 + counting noise^2), spread = 1.5 points (how far seats sit from one common shift;
the final count's typical gap was 0.8 to 3.4 points by pair), counting noise = 50/sqrt(votes counted) points.
Prior on the shift: Student t, 3 degrees of freedom (heavy tails, so a shift several times the usual size can still be
reached quickly), centre = the carried value, scale = the pair's historical spread (flow_shift_history.R, tf).
Posterior on a grid; reported: mean and 90% interval, and the Coalition-v-One-Nation rate it implies for Labor voters.
Baselines here are pair-flows.json's history figures, not the time-forward cell baseline the carried value is measured
against: close, not identical, so the carried value is an approximation of what the real build would use.
"""
import csv, json, gzip, glob, math, os, collections
OUT = "C:/night28/swung/flowshift"
PF = json.load(open("C:/night28/swung/draw/pair-flows.json", encoding="utf-8")); PARTY = PF["parties"]
CLS = {"Labor": ["ALP"], "Coalition": ["LNP"], "Greens": ["GRN"], "One Nation": ["ONP"], "Independent": ["IND"], "Other": ["OTH", "OTH_RIGHT"]}
CODE = {"Labor": "ALP", "Coalition": "LNP", "Greens": "GRN", "One Nation": "ONP"}
PAIRS = ["Coalition v One Nation", "Labor v Coalition", "Labor v One Nation", "Labor v Greens"]
TAU = {"LNP v ONP": 0.33, "ALP v LNP": 0.21, "ALP v ONP": 0.28, "ALP v GRN": 0.27}   # flow_shift_history.R tf, 30 Nov
H = list(csv.DictReader(open(OUT + "/flow-shift-history-tf.csv", encoding="utf-8")))
DAY = "2026-11-28"; cut3 = "2023-11-28"
def carried(code):
    rows = [r for r in H if r["pair"] == code and r["day"] < DAY]
    same = [r for r in rows if r["region"] == "vic"]; s = float(same[-1]["shift"]) if same else 0.0
    rec = [r for r in rows if r["region"] != "vic" and r["day"] >= cut3]
    e = sum(float(r["shift"]) * float(r["votes"]) for r in rec) / sum(float(r["votes"]) for r in rec) if rec else 0.0
    return 0.43 * s + 0.23 * e, s, e, (same[-1]["election"] if same else "none"), [r["election"] for r in rec]
nk = lambda x: "".join(c for c in x.lower() if c.isalnum())
lg = lambda p: math.log(p / (1 - p)); ex = lambda z: 1 / (1 + math.exp(-z))
t3 = lambda z: -2.0 * math.log(1 + z * z / 3)            # log density of Student t, 3 df, up to a constant
GRID = [i / 100 for i in range(-300, 301)]
# archived night files: stamp -> {seat: (a, b, share_a)}
TCP = {}
for f in sorted(glob.glob("C:/dev/auspol/external/reference/benchmarks/vic2026-night/own-night/auspol_night_vic2026.json/*.json.gz")):
    try: d = json.load(gzip.open(f, "rt", encoding="utf-8"))
    except Exception: continue
    st = (d.get("night") or {}).get("snapshot_stamp")
    if st: TCP[st] = {nk(s["seat"]): (s["vec_2cp"]["a"], s["vec_2cp"]["b"], float(s["vec_2cp"]["vec_share_a"])) for s in d["seats"] if s.get("vec_2cp") and s["vec_2cp"].get("vec_share_a") is not None}
stamps = sorted(s for s in TCP if os.path.exists("C:/night28/swung/rawtl/%s.csv" % s))
print("SR1 fetches with both a night file and a raw count: %d (%s to %s)" % (len(stamps), stamps[0], stamps[-1]))
prior = {}
for p in PAIRS:
    A, B = p.split(" v "); code = CODE[A] + " v " + CODE[B]; c, s, e, se_, rec = carried(code); prior[p] = (c, TAU[code])
    print("SR2 %-24s carried %+.2f = 0.43 x %+.2f (%s) + 0.23 x %+.2f (elsewhere: %s) | prior scale %.2f, t with 3 df" % (p, c, s, se_, e, ", ".join(rec), TAU[code]))
rows = []; SPREAD = 1.5
# MATCHED=1 (default): before seat totals existed (to 10:29pm 28 Nov) use booth_matched.R's files, so the first
# preferences and the two-candidate count describe the same voters; MATCHED=0 reproduces the first prototype.
MATCHED = os.environ.get("MATCHED", "1") == "1"; MB = {}; EARLY = float(os.environ.get("EARLY", "0"))
for fm in glob.glob(OUT + "/matched/*.csv"):
    stm = os.path.basename(fm)[:-4]; dd = {}
    for r in csv.DictReader(open(fm, encoding="utf-8")):
        k = nk(r["district"]); x = dd.setdefault(k, dict(a=r["tcp_a"], b=r["tcp_b"], ta=float(r["tcp_a_votes"] or 0), tb=float(r["tcp_b_votes"] or 0), fp={}, centres=max(1, int(float(r["centres"] or 1)))))
        x["fp"][r["kls"]] = x["fp"].get(r["kls"], 0.0) + float(r["fp_votes"])
    MB[stm] = dd
print("SR1b booth-matched fetches loaded: %d (used: %s)" % (len(MB), MATCHED))
for st in stamps:
    fp = collections.defaultdict(lambda: collections.defaultdict(float))
    for r in csv.DictReader(open("C:/night28/swung/rawtl/%s.csv" % st, encoding="utf-8")): fp[nk(r["district"])][r["kls"]] += float(r["votes"])
    for p in PAIRS:
        A, B = p.split(" v "); a_c, b_c = CODE[A], CODE[B]; hist = PF["pairs"][p]["history"]
        obs = []
        if MATCHED and st <= "20261128_222900" and st in MB:
            # booth-matched: first preferences and the two-candidate count from the SAME voting centres (booth_matched.R)
            for seat, m in MB[st].items():
                if {m["a"], m["b"]} != {a_c, b_c}: continue
                n = m["ta"] + m["tb"]; fpn = sum(m["fp"].values())
                if n < 300 or fpn <= 0: continue
                y = 100 * (m["ta"] if m["a"] == a_c else m["tb"]) / n
                share = {q: sum(m["fp"].get(k, 0.0) for k in CLS[q]) / fpn for q in PARTY}
                # EARLY: extra per-seat spread while few voting centres are in (the first centres are not typical of the
                # seat): EARLY/sqrt(centres) points on top of SPREAD; 0 reproduces the booth-matched run of 30 Nov 10am
                obs.append((y, share, math.sqrt(SPREAD ** 2 + (EARLY / math.sqrt(m["centres"])) ** 2 + (50 / math.sqrt(n)) ** 2)))
            TCPS = {}
        else:
            TCPS = TCP[st]
        for seat, (a, b, sh) in TCPS.items():
            if {a, b} != {a_c, b_c}: continue
            v = fp.get(seat); n = sum(v.values()) if v else 0
            if n < 300: continue
            y = 100 * (sh if a == a_c else 1 - sh)
            share = {q: sum(v.get(k, 0.0) for k in CLS[q]) / n for q in PARTY}
            obs.append((y, share, math.sqrt(SPREAD ** 2 + (50 / math.sqrt(n)) ** 2)))
        c, tau = prior[p]
        def lp(dl):
            out = t3((dl - c) / tau)
            for y, share, sd in obs:
                pred = 100 * (share[A] + sum(share[q] * ex(lg(hist[i]) + dl) for i, q in enumerate(PARTY) if q not in (A, B)))
                out += -0.5 * ((y - pred) / sd) ** 2
            return out
        L = [lp(g) for g in GRID]; mx = max(L); W = [math.exp(x - mx) for x in L]; Z = sum(W)
        mean = sum(g * w for g, w in zip(GRID, W)) / Z; cum = 0.0; lo = hi = None
        for g, w in zip(GRID, W):
            cum += w / Z
            if lo is None and cum >= 0.05: lo = g
            if hi is None and cum >= 0.95: hi = g
        lab = ex(lg(hist[0]) + mean) if hist[0] is not None else None
        rows.append(dict(stamp=st, pair=p, seats=len(obs), votes_counted=round(sum(sum(v.values()) for v in fp.values())), shift=round(mean, 3), lo90=lo, hi90=hi,
                         labor_rate=round(lab, 3) if lab is not None else None))
with open(os.environ.get("OUTCSV", OUT + "/shift-replay.csv"), "w", newline="", encoding="utf-8") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
print("SR3 shift through the night (logit; 90% interval). Coalition v One Nation: positive = toward the Coalition; final-count fit +1.35")
WANT = ["20261128_1830", "20261128_1900", "20261128_1930", "20261128_2000", "20261128_2100", "20261128_2230", "20261129_0000", "20261129_0600", "20261129_1200", "20261129_2100"]
for p in PAIRS:
    print("  " + p)
    rr = [r for r in rows if r["pair"] == p]
    for wnt in WANT:
        r = min(rr, key=lambda r: abs(int(r["stamp"][6:8]) * 1440 + int(r["stamp"][9:11]) * 60 + int(r["stamp"][11:13]) - (int(wnt[6:8]) * 1440 + int(wnt[9:11]) * 60 + int(wnt[11:13]))))
        extra = " | Labor voters to the Coalition %.0f%%" % (100 * r["labor_rate"]) if p == "Coalition v One Nation" else ""
        print("    %s %s  %2d seats  %+.2f  (%+.2f to %+.2f)%s" % (r["stamp"][6:8] + "/" + r["stamp"][4:6], r["stamp"][9:11] + ":" + r["stamp"][11:13], r["seats"], r["shift"], r["lo90"], r["hi90"], extra))
