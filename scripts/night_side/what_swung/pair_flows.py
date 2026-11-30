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
out = {}
# METHOD (29 Nov 9:30pm, after Pete: "100% seems impossible ... doesnt our model estimate flows? can we use that"):
# the party-by-party rates are NOT fitted freely across seats any more. A free fit gave One Nation 0% to Labor and the
# Greens 100% to Labor: a regression across seats cannot separate the parties (their votes move together from seat to
# seat), so it pushes rates to the limits to soak up other differences between seats. Instead each pair starts from
# rates MEASURED ON BALLOTS at earlier elections (the same history the forecast's flow model reads), which fixes how
# the parties differ from one another, and this election's seat totals move them all by ONE shift per pair, the shift
# that best reproduces the counted seat results. So history says "Greens send more to Labor than One Nation does";
# this election says how far the whole set sits from history.
#   Labor v Coalition: preference flows counted by the AEC at the 2025 federal election (Greens 88.2% to Labor, One
#     Nation 25.5%, independents 66.9%, others 56.5% and 35.2% for minor right, pooled here by their Victorian vote).
#   Labor v One Nation and Coalition v One Nation: the forecast's history of exclusions at 16 to 18 earlier elections
#     (final forecast log, ONC0 lines: Greens 83.6% to Labor over One Nation, Coalition 31.8%; Greens 56.9% to the
#     Coalition over One Nation, Labor 61.8%, and so on).
#   Labor v Greens: no ballot history to hand, so every other party starts at the same rate (the shift then makes it
#     the pair's own pooled rate). Coalition v Greens: the Labor v Coalition history read by side (Labor's votes treated
#     as the Greens' are there, One Nation's mirrored). Both are marked rough on the page.
HIST = {(0, 1): {2: 0.882, 3: 0.255, 4: 0.669, 5: 0.47}, (0, 3): {1: 0.318, 2: 0.836, 4: 0.516, 5: 0.40}, (1, 3): {0: 0.618, 2: 0.569, 4: 0.523, 5: 0.40},
        (0, 2): {1: 0.35, 3: 0.60, 4: 0.45, 5: 0.35}, (1, 2): {0: 0.20, 3: 0.80, 4: 0.40, 5: 0.45},
        (2, 3): {0: 0.85, 1: 0.30, 4: 0.55, 5: 0.50}}   # Greens v One Nation: no seat had it and no ballot history; starting values only (mine), so the reader can pick any two parties
# PETE'S CALL, 29 Nov 9:25pm (his words: "one nation would be more likely to give to labor than greens, and labor would
# give more than 8% to libs v greens"). Neither pair has ballot history in our files, so these two rows are starting
# values set from his direction, which the counted seats then shift: Labor v Greens: One Nation 60% to Labor, well above
# the Coalition's 35% (the seven counted seats put everyone else at 37% to Labor overall, so somebody is sending
# most of their votes to the Greens; the Coalition is the big block there). Coalition v Greens: Labor 20% to the
# Coalition (was 12% from reading the Labor v Coalition history by side), One Nation 80%. He gave a direction, not
# numbers: the 60 and the 20 are mine and are his to change.
SRC = {(0, 1): "AEC counted flows, 2025 federal election", (0, 3): "exclusions at 16 to 18 earlier elections", (1, 3): "exclusions at 16 to 18 earlier elections",
       (0, 2): "no ballot history: starting values set by Pete's direction", (1, 2): "no ballot history: starting values set by Pete's direction", (2, 3): "no seat had this contest: starting values only"}
clip = lambda x: min(1.0, max(0.0, x))
for (a, b), rows in sorted(obs.items(), key=lambda kv: -len(kv[1])):
    others = [i for i in range(6) if i not in (a, b)]; name = "%s v %s" % (PARTY[a], PARTY[b])
    if (a, b) not in HIST:
        print("PF0 %-26s %2d seats: a pair with an independent is not offered for a whole area (an independent is a person)" % (name, len(rows))); continue
    W = sum(r["w"] for r in rows); prior = HIST[(a, b)]
    def sse(dl): return sum(r["w"] * (r["share"] - r["fp"][a] - sum(clip(prior[o] + dl) * r["fp"][o] for o in others)) ** 2 for r in rows)
    shift = min((k / 1000.0 for k in range(-700, 701)), key=sse)
    rate = [clip(prior[o] + shift) for o in others]
    pred = [r["fp"][a] + sum(rate[i] * r["fp"][others[i]] for i in range(len(others))) for r in rows]
    err = [100 * (p_ - r["share"]) for p_, r in zip(pred, rows)]; rmse = math.sqrt(sum(r["w"] * e * e for r, e in zip(rows, err)) / W)
    err0 = [100 * (r["fp"][a] + sum(prior[o] * r["fp"][o] for o in others) - r["share"]) for r in rows]; rmse0 = math.sqrt(sum(r["w"] * e * e for r, e in zip(rows, err0)) / W)
    pooled = sum(r["w"] * (r["share"] - r["fp"][a]) for r in rows) / sum(r["w"] * (1 - r["fp"][a] - r["fp"][b]) for r in rows)
    if os.environ.get("PF_COMPARE") == "1" and len(rows) >= 4:
        # additive points shift against a logit shift (Pete, 30 Nov 7:10am: "is pure number shift better or logit shift?"),
        # scored in sample and LEAVE ONE SEAT OUT (the shift fitted without the seat, then that seat predicted)
        lg = lambda p: math.log(min(max(p, 1e-4), 1 - 1e-4) / (1 - min(max(p, 1e-4), 1 - 1e-4))); ex = lambda z: 1 / (1 + math.exp(-z))
        rate_add = lambda o, d: clip(prior[o] + d); rate_log = lambda o, d: ex(lg(prior[o]) + d)
        def pred_r(r, f, d): return r["fp"][a] + sum(f(o, d) * r["fp"][o] for o in others)
        def best(rs, f, grid): return min(grid, key=lambda d: sum(r["w"] * (r["share"] - pred_r(r, f, d)) ** 2 for r in rs))
        GA = [k / 1000.0 for k in range(-700, 701)]; GL = [k / 200.0 for k in range(-1000, 1001)]
        for lab, f, G in (("points", rate_add, GA), ("logit ", rate_log, GL)):
            d = best(rows, f, G); ins = math.sqrt(sum(r["w"] * (100 * (pred_r(r, f, d) - r["share"])) ** 2 for r in rows) / W)
            loo = math.sqrt(sum(r["w"] * (100 * (pred_r(r, f, best([q for q in rows if q is not r], f, G)) - r["share"])) ** 2 for r in rows) / W)
            print("PFC %-26s %2d seats | %s shift %+.3f | rates %s | gap in sample %.2f, leave one seat out %.2f points" % (name, len(rows), lab, d, " ".join("%s %.0f" % (PARTY[o][:4], 100 * f(o, d)) for o in others), ins, loo))
    print("PF1 %-26s %2d seats | shift %+.1f points from history (%s)" % (name, len(rows), 100 * shift, SRC[(a, b)]))
    for i, o in enumerate(others): print("      %-12s history %5.1f%%  ->  used %5.1f%% to %s" % (PARTY[o], 100 * prior[o], 100 * rate[i], PARTY[a]))
    print("      all others pooled, counted %.1f%% | gap to the counted seat share: typical %.1f points (history unshifted %.1f), largest %.1f (%s)" % (100 * pooled, rmse, rmse0, max(abs(e) for e in err), rows[max(range(len(rows)), key=lambda k: abs(err[k]))]["d"]))
    out[name] = dict(a=PARTY[a], b=PARTY[b], seats=len(rows), to_a=[1.0 if i == a else 0.0 if i == b else round(rate[others.index(i)], 4) for i in range(6)], history=[None if i in (a, b) else prior[i] for i in range(6)],
                     shift_points=round(100 * shift, 1), history_source=SRC[(a, b)], pooled_others_to_a=round(pooled, 4), typical_gap_points=round(rmse, 2), districts=sorted(r["d"] for r in rows), rough=(a, b) in ((0, 2), (1, 2)))
for (a, b), prior in HIST.items():      # a pair no seat counted: offered on its starting values alone, marked rough
    name = "%s v %s" % (PARTY[a], PARTY[b])
    if name not in out:
        out[name] = dict(a=PARTY[a], b=PARTY[b], seats=0, to_a=[1.0 if i == a else 0.0 if i == b else prior[i] for i in range(6)], history=[None if i in (a, b) else prior[i] for i in range(6)],
                         shift_points=0.0, history_source=SRC[(a, b)], pooled_others_to_a=None, typical_gap_points=None, districts=[], rough=True)
        print("PF1 %-26s  0 seats | starting values only: %s" % (name, {PARTY[i]: prior[i] for i in prior}))
if os.environ.get("PF_COMPARE") == "1": raise SystemExit(0)   # comparison only: leave the map's file alone
os.makedirs("C:/night28/swung/draw", exist_ok=True)
json.dump(dict(built_at=time.strftime("%Y-%m-%dT%H:%M:%S+1100"), tcp_totals_as_at=TOT.get("built_at"), counted_as_at=RAW[0]["snapshot"], parties=PARTY, pairs=out,
               note="to_a[i] = the estimated share of party i's first-preference votes that end with the pair's first-named party, measured across the seats where the commission counted that pair. 1 for the party itself, 0 for its opponent."),
          open("C:/night28/swung/draw/pair-flows.json", "w", encoding="utf-8"), indent=1)
print("PF2 pairs offered:", list(out))
