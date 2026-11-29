"""Data files behind the share-card charts, for the what-swung page (ITG, 29 Nov 2026).
  python -I chart_data.py <frozen forecast json>
Writes to C:/night28/swung/: forecast-v-result, preference-flows, what-if (and label files beside this script)."""
import csv, json, re, sys, os

HERE = os.path.dirname(os.path.abspath(__file__))
lk = lambda x: re.sub("[^a-z]", "", x.lower())
out = "C:/night28/swung/"
S = {lk(r["district"]): r for r in csv.DictReader(open(out + "what-swung-seats-vic2026.csv", encoding="utf-8"))}

# forecast v result per seat and party
f = json.load(open(sys.argv[1], encoding="utf-8"))
rows = []
for s in f["seats"]:
    r = S[lk(s["seat"])]
    for p in s["parties"]:
        c = p["party"].lower()
        if c not in ("alp", "lnp", "grn", "onp"):
            continue
        act = max(0.0, float(r["fp_%s_2022" % c]) + float(r["mswing_%s" % c]))
        rows.append(dict(district=r["district"], region=r["region"], seat_type=r["seat_type"], party_class=p["party"], forecast_fp=round(p["primary"], 2),
                         result_fp=round(act, 2), miss=round(act - p["primary"], 2), forecast_favourite=s["favourite"], ahead_now=r["model_favourite"]))
w = csv.DictWriter(open(out + "what-swung-forecast-v-result-vic2026.csv", "w", encoding="utf-8", newline=""), fieldnames=list(rows[0]))
w.writeheader(); w.writerows(rows)
print("forecast v result rows", len(rows))

# preference flows: seats where the VEC counted the Coalition against One Nation
T = json.load(open("C:/night28/tcpcheck/tcp-seat-totals.json", encoding="utf-8"))
R = {lk(s["seat"]): s for s in json.load(open("C:/night28/raw-vic2026.json", encoding="utf-8"))["seats"]}
fl = []
for seat, c in T["seats"].items():
    cc = {x["party_class"]: x for x in c}
    tot = sum(x["votes"] for x in c)
    if set(cc) != {"LNP", "ONP"} or tot < 2000:
        continue
    fp = {}
    for p in R[lk(seat)]["primary"]:
        fp[p["party_class"]] = fp.get(p["party_class"], 0) + p["pct"]
    rest = 100 - fp["LNP"] - fp["ONP"]
    fl.append(dict(district=seat, tcp_votes=tot, fp_lnp=round(fp["LNP"], 2), fp_onp=round(fp["ONP"], 2), others_share=round(rest, 2), tcp_lnp=cc["LNP"]["pct"],
                   flow_to_coalition_pct=round(100 * (cc["LNP"]["pct"] - fp["LNP"]) / rest, 1), assumed_before_pct=50))
fl.sort(key=lambda x: x["flow_to_coalition_pct"])
w = csv.DictWriter(open(out + "what-swung-preference-flows-vic2026.csv", "w", encoding="utf-8", newline=""), fieldnames=list(fl[0]))
w.writeheader(); w.writerows(fl)
print("flows", len(fl), "seats; totals built", T["built_at"])

# what-if with plain labels
lab = {"A  ": "As published, the day before", "A+ ": "As published, with the counted preference flow", "B  ": "Statewide vote corrected",
       "B+ ": "Statewide vote corrected, with the counted preference flow", "C  ": "Every seat’s primaries set to the result",
       "C+ ": "Every seat’s primaries set to the result, with the counted preference flow"}
match = {"A  ": 53, "A+ ": 59, "B  ": 77, "B+ ": 78, "C  ": 78, "C+ ": 83}
W = []
for r in csv.DictReader(open(out + "what-swung-counterfactual-vic2026.csv", encoding="utf-8")):
    k = r["scenario"][:3]
    W.append(dict(order=len(W) + 1, version=lab[k], coalition_seats=float(r["LNP"]), labor_seats=float(r["ALP"]), one_nation_seats=float(r["ONP"]), greens_seats=float(r["GRN"]),
                  independent_seats=float(r["IND"]), p_coalition_majority=float(r["LNP 45+"]), coalition_seats_q05=float(r["LNP_q05"]), coalition_seats_q95=float(r["LNP_q95"]),
                  favourites_matching_live=match[k], headline_ladder=k in ("A  ", "B  ", "B+ ")))
n = json.load(open("C:/night28/forecast-night.json", encoding="utf-8"))["chamber"]["parties"]
W.append(dict(order=7, version="Our live model now", coalition_seats=n["LNP"]["expected"], labor_seats=n["ALP"]["expected"], one_nation_seats=n["ONP"]["expected"],
              greens_seats=n["GRN"]["expected"], independent_seats=n["IND"]["expected"], p_coalition_majority=1.0, coalition_seats_q05="", coalition_seats_q95="",
              favourites_matching_live=88, headline_ladder=True))
w = csv.DictWriter(open(out + "what-swung-what-if-vic2026.csv", "w", encoding="utf-8", newline=""), fieldnames=list(W[0]))
w.writeheader(); w.writerows(W)
print("what-if rows", len(W), [(x["version"][:26], x["coalition_seats"]) for x in W])

L = {}
L["forecast-v-result"] = {"district": ["Seat", "label"], "region": ["Upper-house region", "label"], "seat_type": ["Seat type (our definition)", "label"], "party_class": ["Party class", "label"],
                          "forecast_fp": ["Our final pre-election forecast of the first-preference vote", "percent"], "result_fp": ["Result so far: the 2022 vote plus the like-for-like swing", "percent"],
                          "miss": ["Result minus forecast (positive = we were too low)", "points"], "forecast_favourite": ["Our pre-election favourite in the seat", "label"],
                          "ahead_now": ["Party our live model has ahead now", "label"]}
L["preference-flows"] = {"district": ["Seat", "label"], "tcp_votes": ["Votes in the VEC’s Coalition v One Nation count so far", "votes"], "fp_lnp": ["Coalition first-preference vote so far", "percent"],
                         "fp_onp": ["One Nation first-preference vote so far", "percent"], "others_share": ["Everyone else’s share of first preferences", "percent"],
                         "tcp_lnp": ["Coalition share of the two-candidate count so far", "percent"],
                         "flow_to_coalition_pct": ["Share of everyone else’s votes that reached the Coalition ahead of One Nation: (two-candidate share minus first-preference share) / others’ share", "percent"],
                         "assumed_before_pct": ["What our pre-election forecast assumed, about", "percent"]}
L["what-if"] = {"order": ["Row order", "number"], "version": ["Which version of the forecast", "label"], "coalition_seats": ["Coalition expected seats of 88", "seats"], "labor_seats": ["Labor expected seats", "seats"],
                "one_nation_seats": ["One Nation expected seats", "seats"], "greens_seats": ["Greens expected seats", "seats"], "independent_seats": ["Independent expected seats", "seats"],
                "p_coalition_majority": ["Share of simulations with 45 or more Coalition seats", "0-1"], "coalition_seats_q05": ["Low end of the Coalition’s 90% range", "seats"],
                "coalition_seats_q95": ["High end of the Coalition’s 90% range", "seats"], "favourites_matching_live": ["Seats (of 88) whose favourite matches the live model’s; higher is better", "count"],
                "headline_ladder": ["TRUE for the four rows of the simple ladder: published, vote corrected, plus flow, live", "TRUE/FALSE"]}
L["onp-expected"] = {"district": ["Seat", "label"], "region": ["Upper-house region", "label"], "seat_type": ["Seat type (our definition)", "label"], "fp_onp_2026": ["One Nation first-preference vote in the votes counted so far (raw)", "percent"], "onp_result": ["One Nation like-for-like change since 2022 (expected + difference): what the regression was fitted on; equal to its vote in the 84 seats where it did not stand in 2022", "points"],
                     "onp_expected": ["One Nation change expected from the seat's Census profile (plain regression on the solid lasso variables)", "points"],
                     "onp_minus_expected": ["onp_result minus expected (positive = One Nation beat its demographics)", "points"], "occ_professionals": ["Workers who are professionals", "percent"],
                     "edu_year12": ["Finished Year 12", "percent"], "edu_cert_iii_iv": ["Highest qualification a Certificate III or IV (trade)", "percent"],
                     "indigenous": ["Aboriginal and/or Torres Strait Islander residents", "percent"], "ind_agriculture": ["Workers in agriculture", "percent"]}
L["level-trace"] = {"stage": ["Stage", "label"], "LNP": ["Coalition statewide first-preference vote", "percent"], "ALP": ["Labor", "percent"], "GRN": ["Greens", "percent"], "ONP": ["One Nation", "percent"],
                    "OTH": ["Everyone else", "percent"]}
for k, v in L.items():
    json.dump(v, open(os.path.join(HERE, "labels-%s.json" % k), "w", encoding="utf-8"))
