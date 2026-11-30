"""Rebuilds fun facts 13 to 32 of story-vic2026.json on the current files (ITG for Pete, 30 Nov 8:50am: they still
carried Sunday's 11:19am / 11:45am figures and contradicted the rest of What Swung). Run after build_story.py, which
rebuilds facts 1 to 12:
  python -I facts_later.py <story json>
Every number is recomputed: seat facts from what-swung-seats, booth facts from what-swung-booths, the odd ones from RAW
votes (booth-raw-vic2026.csv, booth_raw.R). The wording follows the numbers: where a claim no longer holds the sentence
changes (or the fact is dropped and the log says which), so a stale claim cannot survive a refresh. Each fact's
`source` carries the count it was computed on. Thresholds: booth facts use election-day voting centres with 200 or
more votes counted (early and postal excluded); the odd facts use ordinary voting centres with 50 or more (300 for the four-way)."""
import csv, json, sys, time, re, collections
p = sys.argv[1]; st = json.load(open(p, encoding="utf-8")); f = float
S = list(csv.DictReader(open("C:/night28/swung/what-swung-seats-vic2026.csv", encoding="utf-8"))); d = {s["district"]: s for s in S}
B = list(csv.DictReader(open("C:/night28/swung/what-swung-booths-vic2026.csv", encoding="utf-8")))
R = list(csv.DictReader(open("C:/night28/swung/booth-raw-vic2026.csv", encoding="utf-8")))
meta = json.load(open("C:/night28/swung/what-swung-seats-vic2026.json", encoding="utf-8")); stamp = meta["counted_as_at"]
def clk(s): h = int(s[9:11]); return "%d:%s%s %d Nov" % ((h - 1) % 12 + 1, s[11:13], "am" if h < 12 else "pm", int(s[6:8]))
SEATS = "vic2026-seats, %s" % clk(stamp); BOOTHS = "vic2026-booths, %s" % clk(stamp); RAW = "raw votes, %s fetch" % clk(R[0]["snapshot"])
assert len(S) == 88 and len(R) > 15000, "inputs look wrong"
NM = {"ALP": "Labor", "LNP": "Coalition", "GRN": "Greens", "ONP": "One Nation", "IND": "independent"}
CL = ["alp", "lnp", "grn", "onp", "ind", "oth_right", "oth"]; P4 = ["alp", "lnp", "grn", "onp"]
pct = lambda x: "%.1f%%" % x; n_ = lambda x: format(int(x), ",")
rank = lambda s, c: sorted(CL, key=lambda k: -f(s["fp_%s_2026" % k])).index(c) + 1
fav = lambda s: s["model_favourite"]; prob = lambda s: f(s["model_favourite_prob"])
chance = lambda s: "over 99%" if prob(s) > 0.99 else "%.0f%%" % (100 * prob(s))
onp_fav = sorted(s["district"] for s in S if fav(s) == "ONP")
words_n = dict(enumerate("zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty".split()))
W = lambda k: words_n.get(k, str(k)); Wc = lambda k: W(k)[:1].upper() + W(k)[1:]
out, dropped = [], []
def add(fact, numbers, source, kind=None):
    x = dict(fact=fact, numbers=numbers, source=source)
    if kind: x["kind"] = kind
    out.append(x)
# 13 Niddrie
ni = d["Niddrie"]
if fav(ni) != "ALP":
    add("The Premier is behind in his own seat.", "Niddrie: Liberal %s, Labor's Ben Carroll %s, One Nation %s on first preferences. Our model has %s ahead at %s. A model call on a provisional count, not a declared result." % (
        pct(f(ni["fp_lnp_2026"])), pct(f(ni["fp_alp_2026"])), pct(f(ni["fp_onp_2026"])), "the Coalition" if fav(ni) == "LNP" else NM.get(fav(ni), fav(ni)), chance(ni)),
        SEATS + ": Niddrie. That Ben Carroll is Premier: ITG web search 29 Nov (not from our files)")
else: dropped.append("13 Niddrie: Labor is now the favourite")
# booth facts
BB = [b for b in B if b["booth_type"] == "ordinary" and f(b["votes_2026"] or 0) >= 200]   # election-day centres, as the facts were first written
top = lambda b, y: max(P4 + ["ind", "oth_right", "oth"], key=lambda k: f(b["fp_%s_%s" % (k, y)] or 0))
best = max(BB, key=lambda b: f(b["fp_alp_2026"])); maj = [b for b in BB if f(b["fp_alp_2026"]) > 50]
if not maj:
    add("Not one voting centre in the state gave Labor a majority.", "Its best was %s (%s): %s of %s votes. Election-day voting centres with 200 or more votes counted: %s." % (
        best["booth"], best["district"], pct(f(best["fp_alp_2026"])), n_(f(best["votes_2026"])), n_(len(BB))), BOOTHS)
else:
    add("Labor won a majority at only %s voting centre%s in the state." % (W(len(maj)), "" if len(maj) == 1 else "s"), "Its best was %s (%s): %s of %s votes. Of %s voting centres with 200 or more votes counted." % (
        best["booth"], best["district"], pct(f(best["fp_alp_2026"])), n_(f(best["votes_2026"])), n_(len(BB))), BOOTHS)
M = [b for b in BB if b["matched_2022"] == "TRUE" and f(b["votes_2022"] or 0) >= 200]
c22 = collections.Counter(top(b, "2022") for b in M); c26 = collections.Counter(top(b, "2026") for b in M)
add("Labor topped %s voting centres in 2022. It topped %s of the same ones this time." % (n_(c22["alp"]), n_(c26["alp"])),
    "Of %s voting centres counted in both years (200+ votes). One Nation topped %s of them%s; the Coalition %s." % (n_(len(M)), n_(c26["onp"]),
    (", %s as many as Labor" % ("twice" if 1.8 <= c26["onp"] / max(1, c26["alp"]) < 2.3 else "%.1f times" % (c26["onp"] / max(1, c26["alp"])))) if c26["onp"] > c26["alp"] else "", n_(c26["lnp"])), BOOTHS + ", matched to 2022")
ob = sum(1 for b in BB if f(b["fp_onp_2026"]) > f(b["fp_alp_2026"])); sh = ob / len(BB)
add("One Nation beat Labor at %s the voting centres in Victoria." % ("half" if 0.47 <= sh <= 0.53 else "more than half" if sh > 0.53 else "%.0f%% of" % (100 * sh)),
    "%s of %s voting centres with 200 or more votes." % (n_(ob), n_(len(BB))), BOOTHS)
# raw ordinary booths
RB = collections.defaultdict(collections.Counter); CAND = collections.defaultdict(collections.Counter)
for r in R:
    v = int(f(r["votes"])); CAND[r["district"]][r["candidate"]] += v
    if r["booth_type"] == "ordinary": RB[(r["district"], r["booth"])][r["kls"]] += v
tot = {k: sum(v.values()) for k, v in RB.items()}; RB = {k: v for k, v in RB.items() if tot[k] > 0}
heat = sorted(k for k, v in RB.items() if tot[k] >= 50 and v["LNP"] == v["ONP"] > 0 and v["LNP"] == max(v.values()))
if heat:
    add("%s voting centre%s for first between the Coalition and One Nation." % (Wc(len(heat)), " was a dead heat" if len(heat) == 1 else "s were dead heats"),
        "%s: the two parties level to the vote at each." % ", ".join("%s (%s)" % (b, dd) for dd, b in heat), RAW + ": equal votes, voting centres with 50 or more")
else: dropped.append("17 dead heats: none left")
up = [b for b in M if f(b["swing_alp"]) > 0]; big = max(up, key=lambda b: f(b["swing_alp"])) if up else None
add("Labor's vote rose at %s of %s voting centres." % (n_(len(up)), n_(len(M))), ("The biggest rise: %s (%s), up %.1f points on %s votes." % (big["booth"], big["district"], f(big["swing_alp"]), n_(f(big["votes_2026"])))) if big else "None rose.", BOOTHS + ", matched to 2022")
# seat facts
four = [s for s in S if rank(s, "alp") >= 4]; u10 = [s for s in S if f(s["fp_alp_2026"]) < 10]; low = min(S, key=lambda s: f(s["fp_alp_2026"]))
add("Labor is fourth or worse in %s seats and under 10%% in %s." % (W(len(four)), W(len(u10))), "Lowest: %s, %s of first preferences." % (low["district"], pct(f(low["fp_alp_2026"]))), SEATS)
we = d["Werribee"]; wtop = sorted(CL, key=lambda k: -f(we["fp_%s_2026" % k]))[:3]
favs = [s for s in S]; lowfav = min(favs, key=lambda s: f(s["fp_%s_2026" % fav(s).lower()]))
lead = sorted(CL, key=lambda k: -f(lowfav["fp_%s_2026" % k]))[0]
if f(we["fp_%s_2026" % wtop[0]]) < 25:
    add("Werribee is a three-way seat where the leader has under a quarter of the vote.", "%s. %s's favourite, %s, is on %s, the lowest first-preference vote of any party ahead in a seat%s." % (
        ", ".join("%s %s" % (NM.get(k.upper(), k), pct(f(we["fp_%s_2026" % k]))) for k in wtop), lowfav["district"], ("the " if fav(lowfav) == "GRN" else "") + NM.get(fav(lowfav), fav(lowfav)),
        pct(f(lowfav["fp_%s_2026" % fav(lowfav).lower()])), (" (%s leads the first preferences there on %s)" % (NM.get(lead.upper(), lead), pct(f(lowfav["fp_%s_2026" % lead])))) if lead != fav(lowfav).lower() else ""), SEATS)
else:   # Werribee's leader is now over a quarter: keep the lowest-winning-vote half, with Werribee as the close three-way
    add("%s's favourite, %s, is on %s, the lowest first-preference vote of any party ahead in a seat." % (lowfav["district"], ("the " if fav(lowfav) == "GRN" else "") + NM.get(fav(lowfav), fav(lowfav)), pct(f(lowfav["fp_%s_2026" % fav(lowfav).lower()]))),
        "%sIn Werribee the top three are within %.1f points: %s." % (("%s leads the first preferences there on %s. " % (NM.get(lead.upper(), lead), pct(f(lowfav["fp_%s_2026" % lead])))) if lead != fav(lowfav).lower() else "",
        f(we["fp_%s_2026" % wtop[0]]) - f(we["fp_%s_2026" % wtop[2]]), ", ".join("%s %s" % (NM.get(k.upper(), k), pct(f(we["fp_%s_2026" % k]))) for k in wtop)), SEATS)
cs = sorted([s for s in S if fav(s) == "LNP" and s["winner_2022"] != "LNP" and f(s["mswing_lnp"]) < 0], key=lambda s: f(s["mswing_lnp"]))
add("The Coalition is ahead in %s seats it did not hold where its own vote fell." % W(len(cs)), "%s%s: seats being won on preferences, not on its own vote." % (
    ", ".join("%s %.1f" % (s["district"], f(s["mswing_lnp"])) for s in cs[:6]), (" and %s more" % W(len(cs) - 6)) if len(cs) > 6 else ""), SEATS + ": mswing_lnp, model_favourite, winner_2022")
oc = sorted(s["district"] for s in S if f(s["fp_onp_2026"]) > f(s["fp_lnp_2026"])); oa = [x for x in oc if x in onp_fav]
add("One Nation out-polled the Coalition in %s seats and is ahead in %s of them." % (W(len(oc)), W(len(oa))), "%s. Ahead in %s." % (", ".join(oc), " and ".join(oa) if oa else "none"), SEATS)
# odd facts, raw votes
rep = sorted(((tot[k], k[1], k[0]) for k in RB if tot[k] >= 100 and (len(set(str(tot[k]))) == 1 or tot[k] % 1000 == 0)), reverse=True)
if len(rep) >= 2:
    add("%s took exactly %s votes. %s." % (rep[0][1], n_(rep[0][0]), ", ".join("%s took %s" % (b, n_(t)) for t, b, _ in rep[1:4])), "; ".join("%s (%s) %s" % (b, dd, n_(t)) for t, b, dd in rep[:6]) + ". Counts can still change on a recheck.", RAW, "odd")
else: dropped.append("23 repeated-digit totals: fewer than two")
SC = dict(zip("abcdefghijklmnopqrstuvwxyz", [1, 3, 3, 2, 1, 4, 2, 4, 1, 8, 5, 1, 3, 1, 1, 3, 10, 1, 1, 1, 1, 4, 4, 8, 4, 10])); scr = lambda s: sum(SC.get(c, 0) for c in s.lower())
P4U = ["ALP", "LNP", "GRN", "ONP"]
mt = sorted([(scr(k[1]), k[1], k[0], c, v[c]) for k, v in RB.items() if tot[k] >= 50 for c in P4U if v[c] == scr(k[1]) and v[c] > 0], reverse=True)
pairs = 4 * sum(1 for k in RB if tot[k] >= 50)
# ONE Scrabble card (Pete via ITG, 30 Nov: "2 scrabble fun facts feels weird - put all the scrabble ones in one card")
sn = sorted((scr(x), x) for x in d)
tail = (", the one seat One Nation is ahead in" if onp_fav == [sn[0][1]] else (", one of the %s seats One Nation is ahead in" % W(len(onp_fav))) if sn[0][1] in onp_fav else "")
if mt:
    h = mt[0]
    add("%s is worth %d points in Scrabble, and %s got exactly %d votes there." % (h[1], h[0], ("the " if h[3] == "GRN" else "") + NM[h[3]], h[4]),
        "%sThe lowest-scoring seat name is %s, %d points%s; the highest is %s, %d. %d voting centres' votes for a party match their Scrabble score, out of %s booth-and-party pairs: about what chance gives." % (
            ("Also " + "; ".join("%s (%s): %d points, %s %d votes" % (b, dd, s_, NM[c], v) for s_, b, dd, c, v in mt[1:3]) + ". ") if len(mt) > 1 else "",
            sn[0][1], sn[0][0], tail, sn[-1][1], sn[-1][0], len(mt), n_(pairs)), RAW, "odd")
else:
    add("%s is the lowest-scoring seat name in Scrabble, %d points%s." % (sn[0][1], sn[0][0], tail), "The highest is %s, %d." % (sn[-1][1], sn[-1][0]), RAW, "odd")
# NEW odd facts (Pete via ITG, 30 Nov: "get creative with others"), each from the raw votes
pal = sorted(((tot[k], k[1], k[0]) for k in RB if tot[k] >= 1000 and str(tot[k]) == str(tot[k])[::-1] and len(set(str(tot[k]))) > 1), reverse=True)   # repdigits (1,111) are the fact above
if pal:
    add("%s counted %s votes, which reads the same backwards." % (pal[0][1], n_(pal[0][0])), "%s%d election-day voting centres of 1,000 or more votes have a palindrome total." % (
        ("Also " + ", ".join("%s (%s) %s" % (b, dd, n_(t)) for t, b, dd in pal[1:4]) + ". ") if len(pal) > 1 else "", len(pal)), RAW, "odd")
allc = sorted(((v, c, dd) for dd in CAND for c, v in CAND[dd].items() if v > 0))
ncand = sorted(((len([c for c in CAND[dd] if CAND[dd][c] > 0]), dd) for dd in CAND))
person = lambda c: (c.split(",")[1].strip() + " " + c.split(",")[0].strip().title()) if "," in c else c
add("The candidate with the fewest votes in Victoria has %s; the most has %s." % (n_(allc[0][0]), n_(allc[-1][0])),
    "Fewest: %s (%s). Most: %s (%s). %s has the most crowded ballot, %d candidates; %s the fewest, %d." % (
        person(allc[0][1]), allc[0][2], person(allc[-1][1]), allc[-1][2], ncand[-1][1], ncand[-1][0], ncand[0][1], ncand[0][0]), RAW, "odd")
lone = sorted(((tot[k], k[1], k[0]) for k in RB if 0 < tot[k] < 50))
if lone:
    add("The smallest voting centre in Victoria counted %s vote%s." % (n_(lone[0][0]), "" if lone[0][0] == 1 else "s"), "%s (%s). %d election-day voting centres counted fewer than 50." % (lone[0][1], lone[0][2], len(lone)), RAW, "odd")
cl = sorted(((max(v[c] for c in P4U) - min(v[c] for c in P4U)) / tot[k] * 100, k) for k, v in RB.items() if tot[k] >= 300)[0]
v = RB[cl[1]]; o4 = sorted(P4U, key=lambda c: -v[c])
add("At %s, four parties finished inside %s." % (cl[1][1], "a point" if cl[0] <= 1 else "a point and a half" if cl[0] <= 1.5 else "%.1f points" % cl[0]),
    "%s (%s), %s votes: %s. The tightest four-way finish at any voting centre with 300 or more votes." % (cl[1][1], cl[1][0], n_(tot[cl[1]]), ", ".join("%s %d" % (NM[c], v[c]) for c in o4)), RAW, "odd")
G = [g for g in B if g["lat"] and g["booth_type"] == "ordinary" and (g["district"], g["booth"]) in RB]
def corner(key, rev):
    g = sorted(G, key=lambda x: f(x[key]), reverse=rev)[0]; k = (g["district"], g["booth"]); vv = RB[k]; o = vv.most_common(2); return g, k, vv, o
ge, ke, ve, oe = corner("lon", True); gap = oe[0][1] - oe[1][1]
cn = []
for lab, key, rev in (("in the north", "lat", True), ("in the west", "lon", False), ("in the south", "lat", False)):
    g, k, vv, o = corner(key, rev); cn.append("%s %s, %s %s" % (g["booth"], lab, NM.get(o[0][0], o[0][0]), pct(100 * o[0][1] / tot[k])))
add("At the easternmost voting centre in Victoria, %s separate%s first and second." % (("one vote" if gap == 1 else "%s votes" % W(gap)), "s" if gap == 1 else ""),
    "%s: %s %d, %s %d, of %s. The other corners: %s." % (ge["booth"], NM.get(oe[0][0], oe[0][0]), oe[0][1], NM.get(oe[1][0], oe[1][0]), oe[1][1], n_(tot[ke]), "; ".join(cn)), RAW, "odd")
z = {c: sorted((k[1], k[0], tot[k]) for k, vv in RB.items() if tot[k] >= 50 and vv[c] == 0) for c in P4U}
if z["ALP"]:
    add("Labor got no votes at all at %s voting centre%s." % (W(len(z["ALP"])), "" if len(z["ALP"]) == 1 else "s"), "%s. The Greens got none at %d, One Nation none at %d, %s. Voting centres with 50 or more votes." % (
        ", ".join("%s (%s, %d cast)" % x for x in z["ALP"]), len(z["GRN"]), len(z["ONP"]), ("the Coalition none at %d" % len(z["LNP"])) if z["LNP"] else "and the Coalition got votes everywhere"), RAW, "odd")
else: dropped.append("28 Labor zeroes: none")
allv = collections.Counter()
for vv in RB.values(): allv.update(vv)
T = sum(allv.values())
def word(pat):
    ks = [k for k in RB if re.search(pat, k[1])]; vv = collections.Counter()
    for k in ks: vv.update(RB[k])
    t = sum(vv.values()); return len(ks), {c: 100 * vv[c] / t for c in P4U} if t else {}
WD = [("Flat", r"\bFlat\b"), ("Lake", r"\bLakes?\b"), ("Saint", r"\b(St|Saint)\b"), ("Mount", r"\b(Mount|Mt)\b"), ("Springs", r"\bSprings?\b"), ("Heights", r"\bHeights\b"), ("West", r"\bWest\b"), ("South", r"\bSouth\b")]   # the word list the fact was first written on
WS = {nm: word(pt) for nm, pt in WD}; WS = {nm: x for nm, x in WS.items() if x[0] >= 4}
bw = {c: max(WS, key=lambda nm: WS[nm][1][c]) for c in P4U}; base = {c: 100 * allv[c] / T for c in P4U}
add("One Nation's best word in a voting centre's name is %s. The Greens' is %s." % (bw["ONP"], bw["GRN"]), "Share of the vote at voting centres whose name has the word, against everywhere: %s. Words on 4 or more voting centres. For fun: a name causes nothing." % (
    "; ".join("%s %s at '%s' (%d centres) against %s" % (NM[c], pct(WS[bw[c]][1][c]), bw[c], WS[bw[c]][0], pct(base[c])) for c in P4U)), RAW, "odd")
names = [c for dd in CAND for c in CAND[dd]]; first = collections.Counter(re.split(r"[ ,]+", c.split(",")[1].strip())[0] for c in names if "," in c)
leaders = [CAND[dd].most_common(1)[0][0] for dd in CAND]; lf = collections.Counter(re.split(r"[ ,]+", l.split(",")[1].strip())[0] for l in leaders if "," in l)
nm1, k1 = first.most_common(1)[0]
add("%s candidates are called %s, and %s of them lead%s their seat." % (Wc(k1) if k1 <= 10 else ("Thirteen" if k1 == 13 else str(k1)), nm1, W(lf[nm1]), "s" if lf[nm1] == 1 else ""),
    "%s candidates: %s. First-preference leaders: %s." % (n_(len(names)), ", ".join("%d %ss" % (k, n) for n, k in first.most_common(4)), ", ".join("%d %s" % (k, n) for n, k in lf.most_common(3))), RAW, "odd")
one = sorted((a[1], dd, i + 1, a[1], b[1]) for dd in CAND for i, (a, b) in enumerate(zip(CAND[dd].most_common(), CAND[dd].most_common()[1:])) if a[1] - b[1] <= 1 and a[1] >= 100)
if one:
    _, dd, pos, a_, b_ = one[-1]; ordn = {1: "first", 2: "second", 3: "third", 4: "fourth", 5: "fifth", 6: "sixth", 7: "seventh", 8: "eighth", 9: "ninth"}
    add(("In %s, %s and %s place are one vote apart." if a_ - b_ == 1 else "In %s, %s and %s place are level.") % (dd, ordn.get(pos, str(pos)), ordn.get(pos + 1, str(pos + 1))), "%s votes to %s." % (n_(a_), n_(b_)), RAW, "odd")
else: dropped.append("31 one-vote gap: none left")
bn = sorted(set(k[1] for k in RB), key=lambda s: (len(s), s)); sh3 = [x for x in bn if len(x) == len(bn[0])]
add("The shortest voting centre names in Victoria are %s." % (", ".join(sh3[:-1]) + " and " + sh3[-1] if len(sh3) > 1 else sh3[0]), "The longest: %s." % sorted(bn, key=len)[-1], RAW, "odd")
F = st["fun_facts"]; assert len(F) >= 12
st["fun_facts"] = F[:12] + out
st["fun_facts_note"] = "All facts are recomputed on every refresh (1 to 12 by build_story.py, the rest by facts_later.py); each carries the count it was computed on in its source."
st["built_at"] = time.strftime("%Y-%m-%dT%H:%M:%S+1100")
json.dump(st, open(p, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
print("FL1 facts 13 on rebuilt: %d (total %d) on seats %s, raw %s | dropped: %s" % (len(out), len(st["fun_facts"]), stamp, R[0]["snapshot"], "; ".join(dropped) or "none"))
