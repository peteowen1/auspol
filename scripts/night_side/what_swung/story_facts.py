"""Corrects the three 'from memory' fun facts in story-vic2026.json and adds the booth facts and the odd ones
(ITG's research and suggestions, 29 Nov), each checked first: seat and booth facts against what-swung-seats / -booths,
odd facts against RAW votes (odd_facts.py on booth-raw-vic2026.csv).
  python -I story_facts.py <story json>"""
import json, csv, sys, time
p = sys.argv[1]; st = json.load(open(p, encoding="utf-8")); f = float
S = list(csv.DictReader(open("C:/night28/swung/what-swung-seats-vic2026.csv", encoding="utf-8"))); d = {s["district"]: s for s in S}
CL = ["alp", "lnp", "grn", "onp", "ind", "oth_right", "oth"]
ahead = sum(1 for s in S if f(s["fp_onp_2026"]) > f(s["fp_alp_2026"]))
rank = lambda s, c: sorted(CL, key=lambda k: -f(s["fp_%s_2026" % k])).index(c) + 1
first = sum(1 for s in S if rank(s, "onp") == 1)
fav = {s["district"]: round(100 * f(s["model_favourite_prob"])) for s in S if s["model_favourite"] == "ONP"}
be, ni, mu = d["Bendigo East"], d["Niddrie"], d["Mulgrave"]
web = "ITG web search 29 Nov (not from our files)"
F = st["fun_facts"]
ix = {x["fact"][:30]: i for i, x in enumerate(F)}
def put(prefix, new):
    i = ix[prefix]; F[i] = new
put("Labor's vote in Bendigo East f", dict(
    fact="In the former Premier's seat, Labor is running third.",
    numbers="Bendigo East, held by Jacinta Allan for 27 years (she did not stand again): Labor %.1f%% in 2022, %.1f%% so far, behind the Nationals (%.1f%%) and One Nation (%.1f%%). Our model's most likely final two is %s." % (f(be["fp_alp_2022"]), f(be["fp_alp_2026"]), f(be["fp_lnp_2026"]), f(be["fp_onp_2026"]), be["model_final_two"].replace("LNP", "Coalition").replace("ONP", "One Nation")),
    source="vic2026-seats: district Bendigo East. That it was Jacinta Allan's seat from 1999 and that she did not recontest: " + web))
put("One Nation finished ahead of L", dict(
    fact="One Nation finished ahead of Labor in %d seats and first in %d, but is ahead in %d." % (ahead, first, len(fav)),
    numbers="Favourite in %s. If they hold, they would be One Nation's first Victorian lower-house seats." % " and ".join("%s (%d%%)" % kv for kv in sorted(fav.items())),
    source="vic2026-seats: fp_onp_2026 v other fp_ columns, model_favourite. That One Nation has never won a Victorian lower-house seat: " + web))
i = ix["The Coalition's biggest booth "]; F[i].pop("from_memory", None)
F[i]["source"] += ". That Mulgrave was Daniel Andrews' seat (2002 to 2023): " + web
new = [
 dict(fact="The Premier is behind in his own seat.", numbers="Niddrie: Liberal %.1f%%, Labor's Ben Carroll %.1f%%, One Nation %.1f%% on first preferences. Our model has the Coalition ahead at %s. A model call on a provisional count, not a declared result." % (f(ni["fp_lnp_2026"]), f(ni["fp_alp_2026"]), f(ni["fp_onp_2026"]), "over 99%" if f(ni["model_favourite_prob"]) > 0.99 else "%.0f%%" % (100 * f(ni["model_favourite_prob"]))), source="vic2026-seats and raw-vic2026: Niddrie. That Ben Carroll is Premier: " + web),
 dict(fact="Not one voting centre in the state gave Labor a majority.", numbers="Its best was Spring Valley (Clarinda): 43.6% of 557 votes. Voting centres with 200 or more votes counted: 1,515.", source="vic2026-booths, 11:19am"),
 dict(fact="Labor topped 760 voting centres in 2022. It topped 146 of the same ones this time.", numbers="Of 1,323 voting centres counted in both years (200+ votes). One Nation topped 296 of them, twice as many as Labor; the Coalition 707.", source="vic2026-booths, 11:19am"),
 dict(fact="One Nation beat Labor at half the voting centres in Victoria.", numbers="752 of 1,515 voting centres with 200 or more votes.", source="vic2026-booths, 11:19am"),
 dict(fact="Six voting centres were dead heats for first between the Coalition and One Nation.", numbers="Leongatha North (Gippsland South), Hazelwood North (Morwell), Buln Buln, Ellinbank and Warragul East (Narracan), Dederang (Ovens Valley): the two parties level to the vote at each.", source="vic2026-booths, 11:19am: equal share of the same total"),
 dict(fact="Labor's vote rose at 20 of 1,323 voting centres.", numbers="The biggest rise: Stevensville (St Albans), up 8.4 points on 225 votes.", source="vic2026-booths, 11:19am, matched to 2022"),
 dict(fact="Labor is fourth or worse in 14 seats and under 10% in 13.", numbers="Lowest: Benambra, 4.1% of first preferences.", source="vic2026-seats, 11:19am"),
 dict(fact="Werribee is a three-way seat where the leader has under a quarter of the vote.", numbers="Coalition 24.3%, One Nation 23.1%, Labor 21.8%. Preston's favourite, the Greens, is on 20.6%, the lowest first-preference vote of any party ahead in a seat (Labor leads the first preferences there on 24.3%).", source="vic2026-seats, 11:19am"),
 dict(fact="The Coalition is ahead in 12 seats it did not hold where its own vote fell.", numbers="Bass -8.5, Hastings -5.8, Ripon -3.7, Eureka -3.7, Narre Warren South -3.6, Sunbury -3.2 and six more: seats being won on preferences, not on its own vote.", source="vic2026-seats, 11:19am: mswing_lnp, model_favourite, winner_2022"),
 dict(fact="One Nation out-polled the Coalition in 8 seats and is ahead in 2 of them.", numbers="Eureka, Lara, Melton, Morwell, Murray Plains, Narracan, Ripon, Sunbury. Ahead in Lara and Melton.", source="vic2026-seats, 11:19am"),
]
RAW = "raw votes, 11:45am fetch (odd_facts.py)"
odd = [
 dict(fact="Reservoir West took exactly 1,111 votes. Stawell took 999, Syndal South 888 and Cheltenham South 666.", numbers="Reservoir West (Preston) 1,111; Stawell (Lowan) 999; Syndal South (Ashwood) 888; Cheltenham South (Clarinda) and Mernda Park (Yan Yean) 666 each; Meadow Heights (Greenvale) exactly 2,000. Counts can still change on a recheck."),
 dict(fact="Kongwak is worth 19 points in Scrabble. The Greens got 19 votes there.", numbers="Also Ruffy (Euroa): 14 points, One Nation 14 votes. Canterbury (Kew): 17 points, One Nation 17 of 399 votes. Kensington (Essendon): 15 points, Coalition 15 votes. There are 33 such matches in 7,176 booth-and-party pairs, which is about what chance gives."),
 dict(fact="Lara is the lowest-scoring seat name in Scrabble, and one of the two seats One Nation is ahead in.", numbers="Lara 4 points, Euroa 5, Bass 6. The highest is Gippsland South, 23."),
 dict(fact="At Kananook, four parties finished inside a point and a half.", numbers="Kananook (Frankston), 1,052 votes: Greens 225, Labor 220, One Nation 214, Coalition 210. The tightest four-way finish at any voting centre with 300 or more votes."),
 dict(fact="At the easternmost voting centre in Victoria, one vote separates first and second.", numbers="Mallacoota: One Nation 159, Greens 158, of 574. The other corners: Merbein in the north, One Nation 49.2%; Nelson in the west, Coalition 55 of 111 votes; Sandy Point in the south, Coalition 42.5% with the Greens second."),
 dict(fact="Labor got no votes at all at six voting centres.", numbers="Kergunyah (116 votes cast) and Tallangatta Valley (Benambra), Cullulleraine (Mildura), Koyuga and Wyuna (Murray Plains), Tallygaroopna (Shepparton, 164 votes cast). The Greens got none at 30, One Nation none at 2 (Fitzroy and Canterbury). The Coalition got at least 3 votes everywhere. Voting centres with 50 or more votes."),
 dict(fact="One Nation's best word in a voting centre's name is Flat. The Greens' is Saint.", numbers="Share of the vote at voting centres whose name has the word: One Nation 26.9% at 'Flat' (4 centres) and 25.2% at 'Lake' (18), against 21.0% everywhere; Greens 23.0% at 'St' or 'Saint' (23) against 16.9%; Coalition 36.4% at 'Mount' (26) against 31.3%; Labor 24.7% at 'Springs' (7) and 23.1% at 'Heights' (25) against 17.9%. One Nation did better at 'West' (18.7%) than 'South' (15.2%). For fun: a name causes nothing."),
 dict(fact="Thirteen candidates are called Paul, and four of them lead their seat.", numbers="733 candidates: 13 Pauls, 12 Johns, 11 Tims, 10 Davids. Four of the 88 first-preference leaders are Pauls; one is a John and one a Tim."),
 dict(fact="In Lowan, sixth and seventh place are one vote apart.", numbers="583 votes to 582."),
 dict(fact="The shortest voting centre names in Victoria are Kew, Moe and Yea.", numbers="The longest: Warrnambool Education Centre."),
]
for o in odd:
    o["source"] = RAW; o["kind"] = "odd"
have = {x["fact"] for x in F}
F.extend(x for x in new + odd if x["fact"] not in have)
st["fun_facts"] = F; st["built_at"] = time.strftime("%Y-%m-%dT%H:%M:%S+1100")
st["correction"] = (st.get("correction") or "") + " 29 Nov noon: Bendigo East is the FORMER Premier's seat (Jacinta Allan did not stand again); the three facts that were 'from memory' are now sourced; booth facts and a 'kind: odd' group added, each checked on the files or on raw votes."
json.dump(st, open(p, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
print("fun_facts", len(F), "| odd", sum(1 for x in F if x.get("kind") == "odd"), "| from_memory left", sum(1 for x in F if x.get("from_memory")))
print(F[ix["One Nation finished ahead of L"]]["fact"], "|", F[ix["One Nation finished ahead of L"]]["numbers"])
