"""Rebuilds the numbers in story-vic2026.json from the current what-swung files, so the written sections never sit on an
older count than the data beside them (ITG for Pete, 29 Nov 2026: the page said "as at 9:48am" at 5:40pm).
  python -I build_story.py <story json> <frozen forecast json> <night json>
What is rebuilt: counted_as_at, note, what_decided_it (all five), our_forecast, and the first twelve fun facts (the ones
tied to seat and booth files). What is kept as written: the facts added later with their own check time in `source`
(booth counts at 11:19am, the odd ones on raw votes at 11:45am), do_not_overclaim, and the correction history.
The wording is fixed; only the numbers, names and counts move. Every figure is computed below from a named file."""
import csv, json, sys, time, collections, statistics as stt
p, fz_path, night_path = sys.argv[1], sys.argv[2], sys.argv[3]
D = "C:/night28/swung/what-swung-%s-vic2026.csv"; f = float
rd = lambda k: list(csv.DictReader(open(D % k, encoding="utf-8")))
st = json.load(open(p, encoding="utf-8")); S = rd("seats"); B = rd("booths"); C = rd("cuts"); LF = {r["target"]: r for r in rd("lasso-fit")}; LV = rd("lasso-variables")
PF = rd("preference-flows"); FV = rd("forecast-v-result"); OX = rd("onp-expected")
meta = json.load(open(D.replace(".csv", ".json") % "seats", encoding="utf-8")); stamp = meta["counted_as_at"]
night = json.load(open(night_path, encoding="utf-8")); fz = json.load(open(fz_path, encoding="utf-8"))
d = {s["district"]: s for s in S}; nk = lambda x: "".join(c for c in x.lower() if c.isalpha())
CL = ["alp", "lnp", "grn", "onp", "ind", "oth_right", "oth"]; NAME = {"ALP": "Labor", "LNP": "the Coalition", "GRN": "the Greens", "ONP": "One Nation", "IND": "an independent"}
Name = {"ALP": "Labor", "LNP": "Coalition", "GRN": "Greens", "ONP": "One Nation", "IND": "Independent"}
votes = sum(int(f(s["formal_votes_2026"])) for s in S); enrol = sum(int(f(s["enrolment"])) for s in S)
h = int(stamp[9:11]); clock = "%d:%s%s" % ((h - 1) % 12 + 1, stamp[11:13], "am" if h < 12 else "pm")
cut = lambda c, g: [x for x in C if x["cut"] == c and x["group"] == g][0]
sw = cut("Statewide", "Victoria"); ty = {g: cut("Seat type", g) for g in ("Inner Melbourne", "Outer Melbourne", "Regional city or town", "Rural")}
mel = {x["group"]: x for x in C if x["cut"].startswith("Melbourne (1)")}
rank = lambda s, c: sorted(CL, key=lambda k: -f(s["fp_%s_2026" % k])).index(c) + 1
fav = collections.Counter(s["model_favourite"] for s in S); held = collections.Counter(s["winner_2022"] for s in S)
favs = lambda c: sorted(s["district"] for s in S if s["model_favourite"] == c)
def lst(xs):
    xs = list(xs); return xs[0] if len(xs) == 1 else ", ".join(xs[:-1]) + " and " + xs[-1] if xs else "none"
pl = lambda n, one, many: one if n == 1 else many
chance = lambda x: "over 99%" if x > 0.99 else "under 1%" if x < 0.01 else "%.0f%%" % (100 * x)
r2 = lambda t: max(0.0, f(LF[t]["r2_held_out"]))
# ---- 1 Labor
al = sorted((f(s["mswing_alp"]), s["district"]) for s in S); n15 = sum(1 for a, _ in al if a <= -15); up = sum(1 for a, _ in al if a >= 0)
MB = [b for b in B if b["matched_2022"] == "TRUE" and b["booth_type"] == "ordinary" and f(b["votes_2026"]) >= 300 and b["swing_alp"] not in ("", "NA")]
w1 = dict(rank=1, headline="Labor lost about half its vote, and lost it everywhere.",
  numbers="Labor's first-preference vote fell %.1f points statewide. It %s, by 15 points or more in %d of them. Among %s matched voting centres with 300+ votes it rose in %d and fell by 20 points or more in %d. The smallest fall was %.1f points (%s), the largest %.1f (%s)." % (
    -f(sw["mswing_alp"]), "fell in all 88 seats" if up == 0 else "fell in %d of 88 seats" % (88 - up), n15, format(len(MB), ","), sum(1 for b in MB if f(b["swing_alp"]) > 0), sum(1 for b in MB if f(b["swing_alp"]) <= -20), -al[-1][0], al[-1][1], -al[0][0], al[0][1]),
  why_it_matters="A uniform collapse is not about any one group of voters. Our lasso could not predict where Labor lost more from 219 Census measures (held-out R2 %.2f): the loss was close to the same everywhere." % f(LF["mswing_alp"]["r2_held_out"]),
  confidence="High. The direction and rough size will not change with the remaining votes.", source="vic2026-seats (mswing_alp), vic2026-booths (swing_alp), vic2026-lasso-fit (mswing_alp)")
# ---- 2 One Nation
on = [f(s["fp_onp_2026"]) for s in S]; first = sum(1 for s in S if rank(s, "onp") == 1); second = sum(1 for s in S if rank(s, "onp") == 2)
ahead_alp = sum(1 for s in S if f(s["fp_onp_2026"]) > f(s["fp_alp_2026"])); onf = favs("ONP")
solid_onp = [v for v in LV if v["target"] == "mswing_onp" and v["verdict"] == "solid"]
PL = {"occ_professionals": "work as professionals", "edu_year12": "finished Year 12", "edu_cert_iii_iv": "hold a trade certificate", "ind_agriculture": "work in agriculture"}
less = [PL[v["variable"]] for v in solid_onp if f(v["coef_std"]) < 0 and v["variable"] in PL]; more = [PL[v["variable"]] for v in solid_onp if f(v["coef_std"]) > 0 and v["variable"] in PL]
w2 = dict(rank=2, headline="One Nation took most of what Labor lost, but mostly where it could not win.",
  numbers="One Nation stood in all 88 seats (%d in 2022) and gained %.1f points statewide. It won 30%% or more in %d seats and 20%% or more in %d, came first on first preferences in %d and second in %d, and finished ahead of Labor in %d. Its vote was %.1f points higher in rural seats, %.1f in regional cities and towns, %.1f in outer Melbourne and %.1f in inner Melbourne. Yet it is our favourite in only %d %s (%s)." % (
    sum(1 for s in S if s["stood_onp_2022"] == "TRUE"), f(sw["mswing_onp"]), sum(1 for x in on if x >= 30), sum(1 for x in on if x >= 20), first, second, ahead_alp,
    f(ty["Rural"]["mswing_onp"]), f(ty["Regional city or town"]["mswing_onp"]), f(ty["Outer Melbourne"]["mswing_onp"]), f(ty["Inner Melbourne"]["mswing_onp"]), len(onf), pl(len(onf), "seat", "seats"), lst(onf)),
  why_it_matters="Demographics explain One Nation's vote very well: %.0f%% of the seat-to-seat variation in seats the model had not seen. It polled best where fewer people %s%s." % (
    100 * r2("mswing_onp"), " or ".join(less) if less else "hold professional jobs", (", and where more " + " or ".join(more)) if more else ""),
  confidence="High on the vote. %s and can still change." % ("The seat is close" if len(onf) == 1 else "The %d seats are close" % len(onf)),
  source="vic2026-seats (mswing_onp, fp_onp_2026, model_favourite), vic2026-cuts (Seat type), vic2026-lasso-variables (mswing_onp)")
# ---- 3 preferences
def _ratio(x):   # "four to one" style wording for a flow of x per cent
    r = x / (100 - x); return "three" if r < 3.5 else "four" if r < 4.25 else "more than four" if r < 5 else "five" if r < 5.5 else "%.0f" % r
fl = sorted((f(x["flow_to_coalition_pct"]), x["district"]) for x in PF); mfl = sum(a for a, _ in fl) / len(fl); ratio_words = _ratio(mfl)
w3 = dict(rank=3, headline="Preferences turned a three-way vote into a Coalition landslide.",
  numbers="The Coalition's own first-preference vote barely moved (%+.1f points statewide). In the %d seats where the VEC counted the Coalition against One Nation, about %.0f%% of everyone else's votes (mostly Labor and Greens) flowed to the Coalition ahead of One Nation; the lowest seat was %.0f%% (%s). Our pre-election forecast used 50%%. The Coalition is now ahead in %d seats, up from the %d it held." % (
    f(sw["mswing_lnp"]), len(fl), mfl, fl[0][0], fl[0][1], fav["LNP"], held["LNP"]),
  why_it_matters="With Labor's vote split three ways, the party most voters ranked second won. Labor and Greens voters put the Coalition ahead of One Nation by %s to one, which is why One Nation's %.0f%% of the vote is winning about %d %s." % (
    ratio_words, sum(f(s["fp_onp_2026"]) * f(s["formal_votes_2026"]) for s in S) / sum(f(s["formal_votes_2026"]) for s in S), len(onf), pl(len(onf), "seat", "seats")),
  confidence="High on the direction. The %.0f%% is measured on %d seats as at %s on %d Nov." % (mfl, len(fl), clock, int(stamp[6:8])),
  source="vic2026-preference-flows (seat-level two-candidate counts with first preferences); vic2026-seats (model_favourite, winner_2022)")
# ---- 4 Coalition
ln = [f(s["mswing_lnp"]) for s in S]; heldl = [s for s in S if s["winner_2022"] == "LNP"]
solid_lnp = [v for v in LV if v["target"] == "mswing_lnp" and v["verdict"] == "solid"]
w4 = dict(rank=4, headline="The Coalition gained in Melbourne and lost votes in the country.",
  numbers="The Coalition's vote rose in %d seats and fell in %d: %s %.1f points across Melbourne seats, %s %.1f across country seats. In rural seats it fell %.1f points while One Nation rose %.1f. In %d of the %d seats the Coalition held, its own vote fell by 10 points or more.%s" % (
    sum(1 for x in ln if x > 0), sum(1 for x in ln if x < 0), "up" if f(mel["1"]["mswing_lnp"]) >= 0 else "down", abs(f(mel["1"]["mswing_lnp"])), "up" if f(mel["0"]["mswing_lnp"]) >= 0 else "down", abs(f(mel["0"]["mswing_lnp"])),
    -f(ty["Rural"]["mswing_lnp"]), f(ty["Rural"]["mswing_onp"]), sum(1 for s in heldl if f(s["mswing_lnp"]) <= -10), len(heldl),
    (" Higher-rent seats swung to it (the one solid finding in its lasso; held-out R2 %.2f)." % f(LF["mswing_lnp"]["r2_held_out"])) if [v for v in solid_lnp if v["variable"] == "median_rent"] else ""),
  why_it_matters="The Coalition won government on Melbourne's swing and on preferences, while losing first-preference votes to One Nation in its own heartland.",
  confidence="High on the split. The lasso result is moderate.", source="vic2026-seats (mswing_lnp, metro, winner_2022), vic2026-cuts (Seat type; Melbourne v country), vic2026-lasso-variables (mswing_lnp)")
# ---- 5 Labor and the Greens
af = favs("ALP"); gap = fav["GRN"] - fav["ALP"]
w5 = dict(rank=5, headline="Labor is being passed by the Greens." if gap > 0 else "Labor is level with the Greens on seats." if gap == 0 else "Labor is only just ahead of the Greens on seats.",
  numbers="Labor held %d seats and is our favourite in %d (%s). The Greens held %d and are favourite in %d. Labor finished third or worse on first preferences in %d seats, behind the Greens in %d. Its vote is under 25%% in %d seats; in 2022 that was true of %d." % (
    held["ALP"], fav["ALP"], lst(af), held["GRN"], fav["GRN"], sum(1 for s in S if rank(s, "alp") >= 3), sum(1 for s in S if f(s["fp_grn_2026"]) > f(s["fp_alp_2026"])),
    sum(1 for s in S if f(s["fp_alp_2026"]) < 25), sum(1 for s in S if f(s["fp_alp_2022"]) < 25)),
  why_it_matters="The Greens' own vote rose only %.1f points. They are %s because Labor fell, not because they surged." % (f(sw["mswing_grn"]), "overtaking Labor" if gap >= 0 else "close to Labor"),
  confidence="Medium. Several of these seats are close and Labor could finish ahead of the Greens on seats.", source="vic2026-seats (winner_2022, model_favourite, fp_alp_2026, fp_grn_2026, fp_alp_2022)")
st["what_decided_it"] = [w1, w2, w3, w4, w5]
# ---- our forecast
fv = collections.defaultdict(dict)
for r in FV:
    fv[r["district"]][r["party_class"]] = (f(r["forecast_fp"]), f(r["result_fp"]))
mae = lambda c, ds=None: stt.mean(abs(fv[x][c][0] - fv[x][c][1]) for x in (ds or fv) if c in fv[x]); lean = lambda c, ds=None: stt.mean(fv[x][c][0] - fv[x][c][1] for x in (ds or fv) if c in fv[x])
fzf = {nk(s["seat"]): (s["favourite"], f(s["favourite_prob"])) for s in fz["seats"]}; nowf = {nk(s["district"]): s["model_favourite"] for s in S}
exp = lambda doc, c: f(doc["chamber"]["parties"][c]["expected"])
same = sum(1 for k in fzf if fzf[k][0] == nowf[k])
gave_onp = [s for s in S if fzf[nk(s["district"])][0] == "ONP" and s["model_favourite"] == "LNP"]
flips = sorted(s["district"] for s in gave_onp if f(s["fp_onp_2026"]) > f(s["fp_lnp_2026"])); rest = [s for s in gave_onp if s["district"] not in flips]
notfinal = sum(1 for s in rest if "ONP" not in s["model_final_two"])
lnpgap = sorted(fv[s["district"]]["LNP"][1] - fv[s["district"]]["LNP"][0] for s in rest) if rest else [0, 0]
gave_alp = [s["district"] for s in S if fzf[nk(s["district"])][0] == "ALP" and s["model_favourite"] == "LNP"]
miss = sorted(((fzf[nk(s["district"])][1], s["district"], fzf[nk(s["district"])][0]) for s in S if fzf[nk(s["district"])][0] != s["model_favourite"]), reverse=True)[:5]
st["our_forecast"] = dict(
  right=["One Nation's vote: our seat-level first-preference forecast for One Nation was out by %.1f points on average, with almost no lean (%+.1f)." % (mae("ONP"), lean("ONP")),
         "The Greens' vote: out by %.1f points on average." % mae("GRN"),
         "That Labor would lose government: our final forecast had Labor on about %.0f seats." % exp(fz, "ALP")],
  wrong=["The winner: we had the Coalition on about %.0f seats and One Nation on about %.0f. The Coalition is on course for about %.0f and One Nation about %.0f." % (exp(fz, "LNP"), exp(fz, "ONP"), exp(night, "LNP"), exp(night, "ONP")),
         "Preferences: our forecast used a 50-50 split of Labor and Greens voters' preferences between the Coalition and One Nation. They went %s to one to the Coalition. In the %d seats we gave One Nation that the Coalition is now winning, the 50-50 split alone flips %d (%s: One Nation would still lead there on the real first preferences at an even split). In the other %d the Coalition's first-preference vote was also %.0f to %.0f points higher than we forecast, and in %d of them One Nation is not in the final two at all." % (
           ratio_words, len(gave_onp), len(flips), lst(flips), len(rest), max(0, lnpgap[0]), lnpgap[-1], notfinal),
         "Labor's vote: across all seats we had Labor %.1f points too high and the Coalition %.1f too low on average. In the %d seats we gave Labor that the Coalition is winning, we had Labor %.1f points too high and the Coalition %.1f too low." % (
           lean("ALP"), -lean("LNP"), len(gave_alp), lean("ALP", gave_alp), -lean("LNP", gave_alp)),
         "Favourites: our final pre-election favourite is the party now ahead in %d of 88 seats; %d differ. Our most confident misses: %s." % (same, 88 - same, ", ".join("%s (%s at %.0f%%)" % (dn, Name[c], 100 * pr) for pr, dn, c in miss))],
  caveat="Scored against our model's current projection of the count, not final results. Final scoring waits for the declared results.",
  source="forecast-vic2026-final (frozen pre-election forecast) against auspol/night/vic2026.json and vic2026-forecast-v-result as at %s %d Nov" % (clock, int(stamp[6:8])))
# ---- the first twelve fun facts
F = st["fun_facts"]; assert len(F) >= 12 and F[0]["fact"].startswith("Labor's vote did not rise") and F[11]["fact"].startswith("A seat's name"), "fun fact order changed: check before rebuilding"
bq = lambda dist, booth: [b for b in B if b["district"] == dist and b["booth"] == booth][0]
ob = [b for b in B if b["booth_type"] == "ordinary" and f(b["votes_2026"]) >= 500]
mbig = [b for b in MB if f(b["votes_2026"]) >= 1000]; big = min(mbig, key=lambda b: f(b["swing_alp"]))
F[0] = dict(fact="Labor's vote did not rise in a single one of the 88 seats." if up == 0 else "Labor's vote rose in only %d of the 88 seats." % up,
            numbers="Smallest fall: %s, %.1f points (from %.1f%% in 2022). Largest: %s, %.1f points." % (al[-1][1], -al[-1][0], f(d[al[-1][1]]["fp_alp_2022"]), al[0][1], -al[0][0]), source="vic2026-seats: mswing_alp, all rows")
F[1] = dict(fact="The biggest swing at any sizeable voting centre was at %s." % big["booth"],
            numbers="%s (%s): Labor %.1f%% in 2022, %.1f%% in 2026, a fall of %.1f points on %s votes. One Nation took %.1f%% there%s." % (big["booth"], big["district"], f(big["fp_alp_2022"]), f(big["fp_alp_2026"]), -f(big["swing_alp"]), format(int(f(big["votes_2026"])), ","), f(big["fp_onp_2026"]), " from nothing" if f(big["fp_onp_2022"] or 0) == 0 else ""),
            source="vic2026-booths: matched voting centres with 1,000+ votes, largest fall in swing_alp")
top = max(ob, key=lambda b: f(b["fp_onp_2026"])); low = min(ob, key=lambda b: f(b["fp_onp_2026"]))
F[2] = dict(fact="One Nation won %s at %s." % ("more than 6 votes in 10" if f(top["fp_onp_2026"]) >= 60 else "%.0f%% of the vote" % f(top["fp_onp_2026"]), top["booth"]),
            numbers="%s (%s): One Nation %.1f%% of %s votes.%s" % (top["booth"], top["district"], f(top["fp_onp_2026"]), format(int(f(top["votes_2026"])), ","), (" The Coalition fell from %.1f%% to %.1f%% at the same booth." % (f(top["fp_lnp_2022"]), f(top["fp_lnp_2026"]))) if top["matched_2022"] == "TRUE" else ""),
            source="vic2026-booths: voting centres with 500+ votes, highest fp_onp_2026")
os_ = sorted(S, key=lambda s: f(s["fp_onp_2026"]))
F[3] = dict(fact="One Nation's worst booth was %s." % low["booth"], numbers="%s (%s): %.1f%% of %s votes. Its best seat was %s (%.1f%%), its worst %s (%.1f%%)." % (low["booth"], low["district"], f(low["fp_onp_2026"]), format(int(f(low["votes_2026"])), ","), os_[-1]["district"], f(os_[-1]["fp_onp_2026"]), os_[0]["district"], f(os_[0]["fp_onp_2026"])),
            source="vic2026-booths: voting centres with 500+ votes, lowest fp_onp_2026; vic2026-seats: fp_onp_2026")
ch = sorted([s for s in S if s["changed_hands"] == "TRUE"], key=lambda s: -f(s["tcp_winner_pct_2022"]))
desc = lambda s: "%s (%.1f%% %s) has %s ahead" % (s["district"], f(s["tcp_winner_pct_2022"]), Name[s["winner_2022"]], NAME[s["model_favourite"]])
q = f(ch[0]["model_leader_tcp_q50"])
F[4] = dict(fact="The safest seat to change hands had been won with %.0f%% of the two-candidate vote." % f(ch[0]["tcp_winner_pct_2022"]),
            numbers="%s: %s %.1f%% in 2022; %s is now ahead (%s chance, %.1f-%.1f projected). %s, and %s." % (ch[0]["district"], Name[ch[0]["winner_2022"]], f(ch[0]["tcp_winner_pct_2022"]), NAME[ch[0]["model_favourite"]], chance(f(ch[0]["model_favourite_prob"])), max(q, 100 - q), min(q, 100 - q), desc(ch[1]), desc(ch[2])),
            source="vic2026-seat-ranking: tcp_winner_pct_2022, model_favourite; provisional")
ge = d["Geelong"]; inpair = "ALP" in ge["model_final_two"]
F[5] = dict(fact="In Geelong, a seat Labor won with %.1f%%, Labor %s." % (f(ge["tcp_winner_pct_2022"]), "is fighting to stay in the final two" if inpair else "may not make the final two"),
            numbers="Our model's most likely final two in Geelong is %s. Labor's vote fell %.1f points." % (ge["model_final_two"].replace("LNP", "Coalition").replace("ALP", "Labor").replace("GRN", "Greens").replace("ONP", "One Nation"), -f(ge["mswing_alp"])),
            source="vic2026-seats: district Geelong, model_final_two, mswing_alp; provisional")
be = d["Bendigo East"]; third = rank(be, "alp")
F[6] = dict(fact="In the former Premier's seat, Labor is running %s." % {1: "first", 2: "second", 3: "third", 4: "fourth"}.get(third, "%dth" % third),
            numbers="Bendigo East, held by Jacinta Allan for 27 years (she did not stand again): Labor %.1f%% in 2022, %.1f%% so far; the Nationals %.1f%%, One Nation %.1f%%. Our model's most likely final two is %s." % (f(be["fp_alp_2022"]), f(be["fp_alp_2026"]), f(be["fp_lnp_2026"]), f(be["fp_onp_2026"]), be["model_final_two"].replace("LNP", "Coalition").replace("ONP", "One Nation").replace("ALP", "Labor").replace("GRN", "Greens")),
            source="vic2026-seats: district Bendigo East. That it was Jacinta Allan's seat from 1999 and that she did not recontest: ITG web search 29 Nov (not from our files)")
F[7] = dict(fact="One Nation finished ahead of Labor in %d seats and first in %d, but is ahead in %d." % (ahead_alp, first, len(onf)),
            numbers="Favourite in %s. If %s, %s One Nation's first Victorian lower-house %s." % (lst("%s (%s)" % (x, chance(f(d[x]["model_favourite_prob"]))) for x in onf), pl(len(onf), "it holds", "they hold"), pl(len(onf), "it would be", "they would be"), pl(len(onf), "seat", "seats")) if onf else "It is not the favourite in any seat.",
            source="vic2026-seats: fp_onp_2026 v other fp_ columns, model_favourite. That One Nation has never won a Victorian lower-house seat: ITG web search 29 Nov (not from our files)")
# only seats where One Nation did NOT stand in 2022: there its swing IS its vote. In the four where it stood, "expected"
# is an expected GAIN, and reading it as a vote made Bendigo East look 10 points under (it polled 21.6%, gained 15.7)
ox = sorted([r for r in OX if d[r["district"]]["stood_onp_2022"] != "TRUE"], key=lambda r: f(r["onp_minus_expected"]))
# "gave" is the like-for-like result the regression was fitted on (expected + difference), NOT the raw counted share in
# fp_onp_2026: the two differ in a part-counted seat, and mixing them printed "about 26%; it gave 21.6%, 10.0 under"
got = lambda r: f(r["onp_expected"]) + f(r["onp_minus_expected"])
F[8] = dict(fact="The seat that defied its demographics most was %s." % ox[0]["district"],
            numbers="On its Census profile %s 'should' have given One Nation about %.0f%%; it gave %.1f%%, %.1f points under. %s went the other way: %.1f%% against an expected %.1f%%." % (ox[0]["district"], f(ox[0]["onp_expected"]), got(ox[0]), -f(ox[0]["onp_minus_expected"]), ox[-1]["district"], got(ox[-1]), f(ox[-1]["onp_expected"])),
            source="vic2026-onp-expected: One Nation's like-for-like result (onp_expected + onp_minus_expected) against a regression on the solid lasso variables")
cl = sorted(((abs(f(s["model_leader_tcp_q50"]) - 50), s) for s in S if s["model_leader_tcp_q50"] not in ("", "NA")), key=lambda t: t[0])[:4]
def close(s):
    q = f(s["model_leader_tcp_q50"]); a, b = s["model_final_two"].split(" v "); lead, oth = (a, b) if q >= 50 else (b, a)
    return "%s: %.1f-%.1f to %s over %s (favourite: %s, %s)" % (s["district"], max(q, 100 - q), min(q, 100 - q), NAME[lead], NAME[oth], NAME[s["model_favourite"]], chance(f(s["model_favourite_prob"])))
F[9] = dict(fact="The closest seats are inside %s." % ("half a point" if cl[1][0] <= 0.5 else "a point" if cl[1][0] <= 1 else "two points"), numbers="Our projections. " + ". ".join(close(s) for _, s in cl) + ".",
            source="vic2026-seats (model_leader_tcp_q50, model_final_two, model_favourite), as at %s %d Nov; provisional" % (clock, int(stamp[6:8])))
mb = sorted([b for b in MB if b["district"] == "Mulgrave"], key=lambda b: -f(b["swing_lnp"]))[:2]
F[10] = dict(fact=F[10]["fact"], numbers="%s (Mulgrave): Coalition %.1f%% to %.1f%%, up %.1f points. %s: %.1f%% to %.1f%%." % (mb[0]["booth"], f(mb[0]["fp_lnp_2022"]), f(mb[0]["fp_lnp_2026"]), f(mb[0]["swing_lnp"]), mb[1]["booth"], f(mb[1]["fp_lnp_2022"]), f(mb[1]["fp_lnp_2026"])), source=F[10]["source"])
sto = [f(v["stability"]) for v in solid_onp]
F[11] = dict(fact=F[11]["fact"], numbers="We offered the lasso 21 nonsense columns about each seat's name (letters, Scrabble score, whether it ends in 'ton') alongside 219 Census measures. For One Nation %s was selected, and the best reached %.0f%% of refits against %.0f to %.0f%% for the real findings." % (
    "none" if int(LF["mswing_onp"]["nonsense_selected"]) == 0 else LF["mswing_onp"]["nonsense_selected"], 100 * f(LF["mswing_onp"]["noise_ceiling_stability"]), 100 * min(sto), 100 * max(sto)), source=F[11]["source"])
st["counted_as_at"] = stamp; st["built_at"] = time.strftime("%Y-%m-%dT%H:%M:%S+1100")
st["note"] = "Reasoning and fun facts for the 'What swung the election' page. PROVISIONAL: {:,} votes counted ({:.1f}% of enrolment); absent, provisional and late postal votes are still out and early-vote counts are incomplete in many seats. Swings are like-for-like (the same booths and vote types in 2022 and 2026) unless stated. 'Ahead' and 'favourite' are our model's current calls, not declared results. Each item names the file and rows it comes from so it can be checked. The numbers in 'what decided it', 'our forecast' and the first twelve fun facts are rebuilt with every refresh; later fun facts say in their source when they were checked.".format(votes, 100 * votes / enrol)
do = st.get("do_not_overclaim", [])
st["do_not_overclaim"] = [x for x in do if not x.startswith("The Indigenous-share variable")] + ["Only lasso variables marked 'solid' in vic2026-lasso-variables are findings; a variable can move between 'solid' and 'weak' from one refresh to the next (the Indigenous share for One Nation has done so). Seats with a higher Indigenous share are mostly rural seats; it says nothing about how Indigenous people voted."]
json.dump(st, open(p, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
print("STORY rebuilt on %s (%s; {:,} votes): favourites %s".format(votes) % (stamp, clock, dict(fav)))
for w in st["what_decided_it"]: print("  %d. %s | %s" % (w["rank"], w["headline"], w["numbers"][:210]))
for x in st["our_forecast"]["wrong"]: print("  wrong:", x[:230])
for i in range(12): print("  fact %d: %s | %s" % (i, F[i]["fact"], F[i]["numbers"][:170]))
