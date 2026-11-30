"""Seat-level first-preference forecasts of the other models, from the raw captures saved on election day
(external/reference/benchmarks/vic2026/2026-11-28/), scored five ways against the result so far.
  python -I rival_primaries.py <frozen forecast json>
Writes C:/night28/swung/what-swung-rival-primaries-vic2026.csv (model, district, class, forecast_fp, result_fp) and
what-swung-primary-scores-vic2026.csv. Classes: ALP, LNP, GRN, ONP, REST (everything else)."""
import csv, json, re, sys, math, collections

B = "external/reference/benchmarks/vic2026/2026-11-28/"
OUT = "C:/night28/swung/"
lk = lambda x: re.sub("[^a-z]", "", x.lower())
CL = ["ALP", "LNP", "GRN", "ONP"]
S = {lk(r["district"]): r for r in csv.DictReader(open(OUT + "what-swung-seats-vic2026.csv", encoding="utf-8"))}


def actual(k):
    v = {c: max(0.0, float(S[k]["fp_%s_2022" % c]) + float(S[k]["mswing_%s" % c])) for c in ["alp", "lnp", "grn", "onp", "ind", "oth_right", "oth"]}
    t = sum(v.values())
    return {c.upper(): 100 * v[c] / t for c in ["alp", "lnp", "grn", "onp"]}


A = {k: actual(k) for k in S}
M = collections.OrderedDict()   # model -> seat key -> class -> fp


def add(model, seat, cls, fp):
    k = lk(seat)
    if k not in S:
        raise SystemExit("seat not matched: %s / %s" % (model, seat))
    if cls in CL:
        M.setdefault(model, {}).setdefault(k, {})
        M[model][k][cls] = M[model][k].get(cls, 0.0) + fp
    else:
        M.setdefault(model, {}).setdefault(k, {})


# ours, the frozen final forecast
f = json.load(open(sys.argv[1], encoding="utf-8"))
for s in f["seats"]:
    for p in s["parties"]:
        add("Ours (final forecast)", s["seat"], p["party"], p["primary"])

# YouGov megapoll (fieldwork to 23 Nov), from the seat-poll table
for r in csv.DictReader(open("external/reference/polls/seat-polls/mrp_extra.csv", encoding="utf-8")):
    if r["election"] != "vic2026" or "YouGov" not in r["pollster"] or r["fieldwork_end"] != "2026-11-23" or not r["fp"]:
        continue
    c = {"L/NP": "LNP", "LNP": "LNP", "LIB": "LNP", "NAT": "LNP", "ALP": "ALP", "GRN": "GRN", "ONP": "ONP"}.get(r["party"], "REST")
    add("YouGov megapoll", r["seat"], c, float(r["fp"]))

# AE Forecasts: seatMeanFp, party index -> abbreviation (NAT and the negative LNP index are the Coalition)
d = json.load(open(B + "aeforecasts/election-summary-2026vic-regular.json", encoding="utf-8"))
rep = d["report"]
ab = {i: a for i, a in rep["partyAbbr"]}
for seat, row in zip(rep["seatNames"], rep["seatMeanFp"]):
    for idx, v in row:
        a = ab.get(idx, "OTH")
        add("AE Forecasts", seat, {"ALP": "ALP", "LNP": "LNP", "NAT": "LNP", "GRN": "GRN", "ONP": "ONP"}.get(a, "REST"), float(v))
AEF_DATE = d.get("date")

# First Preference: mean per candidate
for r in csv.DictReader(open(B + "firstpreference/vic2026_candidate_fp_projections.csv", encoding="utf-8")):
    c = {"LP": "LNP", "NP": "LNP", "ALP": "ALP", "GRN": "GRN", "ON": "ONP"}.get(r["Party_Code"], "REST")
    add("First Preference", r["District"], c, float(r["Mean_Pct"]))

# Poliwave: SvelteKit devalue array; each riding object's projected_percentages_round1 maps party code -> index of the value
p = json.load(open(B + "poliwave/ridings__data.json", encoding="utf-8"))
arr = p["nodes"][3]["data"]
codes = collections.Counter()
for ri in arr[arr[0]["ridings"]]:
    r = arr[ri]
    name = arr[r["name"]]
    pp = arr[r["projected_percentages_round1"]]   # round 1 = first preferences; "projected_percentages" is the final two
    for code, vi in pp.items():
        v = arr[vi]
        if not isinstance(v, (int, float)):
            continue
        codes[code] += 1
        c = {"ALP": "ALP", "LIB": "LNP", "LNP": "LNP", "NAT": "LNP", "LP": "LNP", "NP": "LNP", "GRN": "GRN", "ON": "ONP", "ONP": "ONP", "PHON": "ONP"}.get(code, "REST")
        add("Poliwave", name, c, float(v))
print("Poliwave party codes:", dict(codes.most_common(12)))

# The Swing Is On: read from its page on 29 Nov by calling the page's own model with its saved 28 Nov poll average
# (see the header of the text file); its central projection, not a pre-election capture
SIO = "external/reference/benchmarks/vic2026/2026-11-29/theswingison/seat-first-preferences-read-from-page.txt"
for line in open(SIO, encoding="utf-8"):
    if line.startswith("#") or not line.strip():
        continue
    for item in line.strip().split(";"):
        seat, vals = item.split(":")
        l, c, g, o = [float(x) for x in vals.split(",")]
        for cls, v in (("ALP", l), ("LNP", c), ("GRN", g), ("ONP", o)):
            add("The Swing Is On", seat, cls, v)


def score(P):
    num = den = se = 0.0
    n = 0
    per = {c: [] for c in CL + ["REST"]}
    for k in S:
        if k not in P:
            continue
        a = dict(A[k]); q = {c: P[k].get(c, 0.0) for c in CL}
        a["REST"] = 100 - sum(a[c] for c in CL); q["REST"] = 100 - sum(q[c] for c in CL)
        for c in CL + ["REST"]:
            e = q[c] - a[c]
            num += a[c] * e * e; den += a[c]; se += e * e; n += 1; per[c].append(e)
    mean = lambda v: sum(v) / len(v)
    return dict(seats=n // 5, weighted_rmse=round(math.sqrt(num / den), 2), plain_rmse=round(math.sqrt(se / n), 2),
                **{"lean_" + c.lower(): round(mean(per[c]), 1) for c in CL}, **{"abs_" + c.lower(): round(mean([abs(x) for x in per[c]]), 1) for c in CL})


rows = []
for model, P in M.items():
    r = dict(model=model); r.update(score(P)); rows.append(r)
rows.sort(key=lambda r: r["weighted_rmse"])
w = csv.DictWriter(open(OUT + "what-swung-primary-scores-vic2026.csv", "w", encoding="utf-8", newline=""), fieldnames=list(rows[0]))
w.writeheader(); w.writerows(rows)
for r in rows:
    print(r)
long = []
for model, P in M.items():
    for k in P:
        for c in CL:
            long.append(dict(model=model, district=S[k]["district"], party_class=c, forecast_fp=round(P[k].get(c, 0.0), 2), result_fp=round(A[k][c], 2)))
w = csv.DictWriter(open(OUT + "what-swung-rival-primaries-vic2026.csv", "w", encoding="utf-8", newline=""), fieldnames=list(long[0]))
w.writeheader(); w.writerows(long)
print("rows", len(long), "| AE Forecasts report dated", AEF_DATE)
