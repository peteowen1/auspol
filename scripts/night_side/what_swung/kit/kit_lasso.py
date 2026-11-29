"""Writes the "what predicts each party's vote" section of the kit page from the two lasso outputs (vote and swing).
  python -I kit_lasso.py <kit html>
Replaces <section id="lasso"> if it is there, else inserts it before <section id="cards">. Only 'solid' rows are shown."""
import csv, sys, html
p = sys.argv[1]; s = open(p, encoding="utf-8", newline="").read(); NL = "\r\n" if "\r\n" in s else "\n"
D = "C:/night28/swung/what-swung-lasso%s-%s-vic2026.csv"
rd = lambda sfx, k: list(csv.DictReader(open(D % (sfx, k), encoding="utf-8")))
PLAIN = {"occ_professionals": "Works as a professional", "edu_cert_iii_iv": "Has a trade certificate (Cert III or IV)", "edu_year12": "Finished Year 12",
         "indigenous": "Aboriginal or Torres Strait Islander", "ind_agriculture": "Works in agriculture", "ind_utilities": "Works in electricity, gas or water",
         "occ_managers": "Works as a manager", "ind_public_admin_safety": "Works in public administration or safety", "ind_rental_real_estate": "Works in real estate",
         "occ_sales": "Works in sales", "religion_anglican": "Anglican", "religion_christian_all": "Christian (any denomination)", "ind_arts_recreation": "Works in arts or recreation",
         "median_rent": "Median weekly rent"}
def plain(v):
    k = v["variable"]
    if k in PLAIN: return PLAIN[k]
    l = (v["label"] or k).split(";")[0].split("[")[0].split("(")[0].strip()
    for a, b in (("Travelled to work by bicycle only", "Cycles to work"), ("Speaks ", "Speaks "), ("Born in ", "Born in "), ("Employed persons in industry: ", "Works in "), ("Employed persons working as ", "Works as ")):
        if l.startswith(a): l = b + l[len(a):] if a != b else l
    l = l.replace("_SAR_Ch", "").replace("_", " ").strip()
    FIX = {"Religion: anglican": "Anglican", "Religion: christian all": "Christian (any denomination)", "Speaks serbian at home": "Speaks Serbian at home", "Speaks khmer at home": "Speaks Khmer at home"}
    return FIX.get(l, l)
NAME = {"alp": "Labor", "lnp": "Coalition", "onp": "One Nation", "grn": "Greens"}
rows = []; fits = []
for kind, sfx in (("Vote", "-primary"), ("Swing since 2022", "")):
    F = rd(sfx, "fit"); V = rd(sfx, "variables")
    for f in F:
        party = NAME[f["target"].split("_")[1]]; r2 = max(0.0, float(f["r2_held_out"]))
        solid = [v for v in V if v["target"] == f["target"] and v["verdict"] == "solid"]
        fits.append((party, kind, r2, len(solid), float(f["sd_swing"])))
        for v in solid:
            rows.append((party, kind, plain(v), float(v["coef_std"]), float(v["stability"]), float(v["simple_correlation"])))
e = html.escape
fit_rows = NL.join('      <tr><td>%s</td><td>%s</td><td class="num">%.0f%%</td><td class="num">%d</td><td class="num">%.1f</td></tr>' % (e(a), e(b), 100 * c, d, g) for a, b, c, d, g in fits)
var_rows = NL.join('      <tr><td>%s</td><td>%s</td><td>%s</td><td class="num">%+.1f</td><td class="num">%.0f%%</td><td class="num">%+.2f</td></tr>' % (e(a), e(b), e(c), d, 100 * g, h) for a, b, c, d, g, h in rows)
fd = {(a, b): c for a, b, c, d, g in fits}
L = "inthegame.blog/politics/vic2026/live?v=2"
tweets = [
 "The best predictor of the Greens vote in a Victorian seat is not age or degrees. It is how many people ride a bike to work. We gave a model 219 Census measures and that is the one it leaned on most. " + L,
 "Where Labor polls well in Victoria still follows the Census: demographics explain %.0f%% of it. How much Labor LOST does not: %.0f%%. It lost about the same everywhere, rich or poor, city or country. " % (100 * fd[("Labor", "Vote")], 100 * fd[("Labor", "Swing since 2022")]) + L,
 "Census measures explain %.0f%% of where One Nation polled well in Victoria. The three that matter most: fewer professionals, more trade certificates, fewer people who finished Year 12. " % (100 * fd[("One Nation", "Vote")]) + L,
 "The Coalition's vote in Victoria is the old map: managers, real estate, sales. Its gain since 2022 is something else. The one measure that predicts where it gained is rent: the higher the rent, the bigger the swing. " + L,
]
tw = NL.join('  <div class="side" style="margin-bottom:16px"><div class="tweet" id="lz%d">%s</div><div class="row"><button class="copy" data-for="lz%d" id="clz%d">Copy tweet</button><span class="count" data-count="lz%d"></span></div></div>' % (i, e(t), i, i, i) for i, t in enumerate(tweets))
sec = NL.join([
 '<section id="lasso">',
 '  <div class="eyebrow">What predicts each party</div>',
 '  <h2>The Census predicts where parties poll well, and for Labor it does not predict where they lost</h2>',
 '  <p>A lasso model was given 219 Census measures for each of the 88 seats, twice per party: once to predict the party’s vote, once to predict its change since 2022. “Explained” is how much of the seat-to-seat difference it predicts in seats it was not shown; higher is better.</p>',
 '  <div class="tw"><table class="srt">',
 '    <thead><tr><th><button>Party</button></th><th><button>Predicting</button></th><th><button>Explained</button></th><th><button>Reliable measures</button></th><th><button>Spread across seats (points)</button></th></tr></thead>',
 '    <tbody>', fit_rows, '    </tbody></table></div>',
 '  <p class="note">Each row below is one Census measure the model picked reliably. “Points” is the change in the party’s vote (or swing) for a seat one standard step higher on the measure, with the other measures held fixed; plus means more of it goes with a higher vote. “Picked” is how often it was chosen across 200 refits on half the seats; higher is safer. Associations across seats, not statements about individual voters.</p>',
 '  <div class="tw"><table class="srt">',
 '    <thead><tr><th><button>Party</button></th><th><button>Predicting</button></th><th><button>Census measure</button></th><th><button>Points</button></th><th><button>Picked</button></th><th><button>Simple correlation</button></th></tr></thead>',
 '    <tbody>', var_rows, '    </tbody></table></div>',
 '  <p class="note">Labor’s vote model needs care: a nonsense column fed in as a noise check (the Scrabble score of the seat’s name) was picked in 55% of refits, so only its strongest measures are shown. Labor’s and the Greens’ swing models found nothing reliable.</p>',
 tw,
 '</section>', '', ''])
if '<section id="lasso">' in s:
    i = s.index('<section id="lasso">'); j = s.index('<section id="cards">'); s = s[:i] + sec + s[j:]
else:
    j = s.index('<section id="cards">'); s = s[:j] + sec + s[j:]
SORT = '// any table with class "srt": click a header to sort; numbers sort as numbers; a second click reverses' + NL + 'document.querySelectorAll("table.srt").forEach(t=>{const body=t.querySelector("tbody");t.querySelectorAll("th").forEach((th,i)=>th.querySelector("button").addEventListener("click",()=>{const dir=th.getAttribute("aria-sort")==="ascending"?"descending":"ascending";t.querySelectorAll("th").forEach(x=>x.removeAttribute("aria-sort"));th.setAttribute("aria-sort",dir);const val=r=>{const x=r.children[i].textContent.trim();const n=parseFloat(x.replace(/[%,+]/g,""));return /^[+-]?[0-9.,]+%?$/.test(x)?n:x.toLowerCase()};[...body.rows].sort((a,b)=>{const x=val(a),y=val(b);return (typeof x==="number"&&typeof y==="number"?x-y:String(x).localeCompare(String(y)))*(dir==="ascending"?1:-1)}).forEach(r=>body.appendChild(r))}))});' + NL
if 'table.srt' not in s:
    k = s.rindex("// X counts every link as 23 characters"); s = s[:k] + SORT + s[k:]
open(p, "w", encoding="utf-8", newline="").write(s)
print("lasso section written: %d fit rows, %d measure rows, %d tweets" % (len(fits), len(rows), len(tweets)))
for a in rows[:40]: print("  ", a)
