"""Why was our Labor forecast the highest of the six models? (Pete, 29 Nov 2026)
  python -I labor_lean.py
Reads what-swung-rival-primaries (each model's forecast first-preference vote per seat beside the result so far) and the
seats file. Prints: each model's statewide Labor level; the Labor miss split into a statewide part and a seat-pattern
part; the miss by kind of seat; and the seats where we sat furthest above the other models."""
import csv, collections, statistics as st
f = float
R = list(csv.DictReader(open("C:/night28/swung/what-swung-rival-primaries-vic2026.csv", encoding="utf-8")))
S = {s["district"]: s for s in csv.DictReader(open("C:/night28/swung/what-swung-seats-vic2026.csv", encoding="utf-8"))}
models = list(dict.fromkeys(r["model"] for r in R))
A = {m: {} for m in models}; RES = {}
for r in R:
    if r["party_class"] == "ALP" and r["forecast_fp"] not in ("", "NA"):
        A[r["model"]][r["district"]] = f(r["forecast_fp"]); RES[r["district"]] = f(r["result_fp"])
print("seats with a Labor forecast per model:", {m[:10]: len(A[m]) for m in models})
common = sorted(set.intersection(*[set(A[m]) for m in models]))
w = {d: f(S[d]["formal_votes_2022"]) for d in common}; W = sum(w.values())
wm = lambda x: sum(x[d] * w[d] for d in common) / W
print("common seats:", len(common), "| result so far, Labor statewide (2022-vote weighted): %.1f" % wm(RES))
print("\n1. LEVEL: each model's Labor vote added up over the same %d seats (result %.1f). Lower miss is better." % (len(common), wm(RES)))
print("   %-24s level   miss   seat-pattern error after removing the level miss (RMSE, points; lower is better)" % "model")
for m in models:
    lv = wm(A[m]); miss = lv - wm(RES)
    pat = (sum(w[d] * (A[m][d] - RES[d] - miss) ** 2 for d in common) / W) ** 0.5
    print("   %-24s %5.1f  %+5.1f  %5.2f" % (m, lv, miss, pat))
others = [m for m in models if not m.startswith("Ours")]; us = [m for m in models if m.startswith("Ours")][0]
oth = {d: st.mean(A[m][d] for m in others) for d in common}
print("\n2. WHERE: Labor miss (forecast minus result, points; positive = too high) by kind of seat. n = seats.")
def cut(label, key):
    g = collections.defaultdict(list)
    for d in common:
        g[key(d)].append(d)
    print("   " + label)
    for k in sorted(g, key=str):
        ds = g[k]; ww = sum(w[d] for d in ds)
        print("     %-26s n=%2d  ours %+5.1f  other five %+5.1f  gap %+5.1f | Labor 2022 %.1f, result %.1f" % (k, len(ds), sum(w[d] * (A[us][d] - RES[d]) for d in ds) / ww, sum(w[d] * (oth[d] - RES[d]) for d in ds) / ww, sum(w[d] * (A[us][d] - oth[d]) for d in ds) / ww, sum(w[d] * f(S[d]["fp_alp_2022"]) for d in ds) / ww, sum(w[d] * RES[d] for d in ds) / ww))
cut("by seat type", lambda d: S[d]["seat_type"])
cut("by who held it", lambda d: S[d]["winner_2022"])
q = sorted(common, key=lambda d: f(S[d]["fp_alp_2022"])); n = len(q)
band = {d: "Labor 2022: %s" % ("1 lowest quarter", "2", "3", "4 highest quarter")[min(3, 4 * i // n)] for i, d in enumerate(q)}
cut("by Labor's 2022 vote", lambda d: band[d])
q = sorted(common, key=lambda d: f(S[d]["fp_onp_2026"]))
band2 = {d: "One Nation 2026: %s" % ("1 lowest quarter", "2", "3", "4 highest quarter")[min(3, 4 * i // n)] for i, d in enumerate(q)}
cut("by One Nation's vote this time", lambda d: band2[d])
print("\n3. SLOPE: regress each model's Labor forecast on Labor's 2022 vote across seats (result first). A slope nearer the result's is better.")
def slope(y):
    xs = [f(S[d]["fp_alp_2022"]) for d in common]; ys = [y[d] for d in common]; mx, my = st.mean(xs), st.mean(ys)
    b = sum((a - mx) * (c - my) for a, c in zip(xs, ys)) / sum((a - mx) ** 2 for a in xs); return b, my - b * mx
print("   %-24s slope %.2f, intercept %+.1f" % (("result so far",) + slope(RES)))
for m in models:
    print("   %-24s slope %.2f, intercept %+.1f" % ((m,) + slope(A[m])))
print("\n4. SEATS where we were furthest above the other five on Labor (ours, other five, result):")
for d in sorted(common, key=lambda d: -(A[us][d] - oth[d]))[:12]:
    print("   %-20s ours %5.1f  others %5.1f  result %5.1f  | %s, held by %s, One Nation %s" % (d, A[us][d], oth[d], RES[d], S[d]["seat_type"], S[d]["winner_2022"], S[d]["fp_onp_2026"]))
print("   seats where we were BELOW the other five on Labor: %d of %d" % (sum(1 for d in common if A[us][d] < oth[d]), len(common)))
