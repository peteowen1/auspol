"""Writes the "what predicts each party" section of the kit page from the lasso outputs (vote and swing), and the
page's contents bar.
  python -I kit_lasso.py <kit html>
Replaces <section id="lasso"> if it is there, else inserts it before <section id="cards">. The measures table holds the
20 most often picked measures for each party and target (what-swung-lasso[-primary]-top), with a verdict on every row;
the reader filters it on the page."""
import csv, sys, html, re
p = sys.argv[1]; s = open(p, encoding="utf-8", newline="").read(); NL = "\r\n" if "\r\n" in s else "\n"
D = "C:/night28/swung/what-swung-lasso%s-%s-vic2026.csv"
rd = lambda sfx, k: list(csv.DictReader(open(D % (sfx, k), encoding="utf-8")))
PLAIN = {"occ_professionals": "Works as a professional", "edu_cert_iii_iv": "Has a trade certificate (Cert III or IV)", "edu_year12": "Finished Year 12",
         "indigenous": "Aboriginal or Torres Strait Islander", "ind_agriculture": "Works in agriculture", "ind_utilities": "Works in electricity, gas or water",
         "occ_managers": "Works as a manager", "ind_public_admin_safety": "Works in public administration or safety", "ind_rental_real_estate": "Works in real estate",
         "occ_sales": "Works in sales", "ind_arts_recreation": "Works in arts or recreation", "median_rent": "Median weekly rent"}
FIX = {"Religion: anglican": "Anglican", "Religion: christian all": "Christian (any denomination)", "Travelled to work by bicycle only": "Cycles to work",
       "Did voluntary work through an organisation in the last 12 months": "Volunteers through an organisation", "Occupied private dwellings of other type": "Lives in a caravan, cabin or improvised home",
       "Registered marital status: Married": "Married", "Registered marital status: Never married": "Never married", "Dwellings owned outright": "Home owned outright",
       "Highest year of school completed is Year 12 or equivalent": "Finished Year 12", "Highest non-school qualification is Certificate III or IV": "Has a trade certificate (Cert III or IV)"}
def plain(v):
    k = v["variable"]
    if k in PLAIN: return PLAIN[k]
    if k.startswith("fun_"): return "NONSENSE CHECK: " + k[4:].replace("_", " ")
    l = (v["label"] or k).split(";")[0].split("[")[0].split("(")[0].strip().replace("_SAR_Ch", "").replace("_", " ").strip()
    l = FIX.get(l, l)
    l = re.sub(r"^Employed persons in industry: ", "Works in ", l); l = re.sub(r"^Employed persons working as ", "Works as ", l)
    l = re.sub(r"^Speaks (\w)", lambda m: "Speaks " + m.group(1).upper(), l); l = re.sub(r"^Religion: (\w)", lambda m: "Religion: " + m.group(1).upper(), l)
    return l
NAME = {"alp": "Labor", "lnp": "Coalition", "onp": "One Nation", "grn": "Greens"}
VERD = {"solid": "Reliable", "weak": "Near miss", "unstable": "In the model, rarely picked", "not in the final model": "Not in the final model", "noise": "Nonsense check", "not reliable": "Model explains nothing"}
rows = []; fits = []; bars = {}
for kind, sfx in (("Vote", "-primary"), ("Swing since 2022", "")):
    F = rd(sfx, "fit"); T = rd(sfx, "top")
    for f in F:
        party = NAME[f["target"].split("_")[1]]; r2 = max(0.0, float(f["r2_held_out"]))
        mine = [v for v in T if v["target"] == f["target"]]
        fits.append((party, kind, r2, sum(1 for v in mine if v["verdict"] == "solid"), sum(1 for v in mine if v["verdict"] == "weak"), float(f["sd_swing"]), float(mine[0]["bar"])))
        for v in mine:
            rows.append((party, kind, plain(v), VERD[v["verdict"]], float(v["stability"]), float(v["coef_std"]), float(v["simple_correlation"]), int(v["rank"])))
e = html.escape
fit_rows = NL.join('      <tr><td>%s</td><td>%s</td><td class="num">%.0f%%</td><td class="num">%d</td><td class="num">%d</td><td class="num">%.0f%%</td><td class="num">%.1f</td></tr>' % (e(a), e(b), 100 * c, d, w, 100 * bar, g) for a, b, c, d, w, g, bar in fits)
var_rows = NL.join('      <tr data-party="%s" data-kind="%s" data-v="%s"><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td class="num">%.0f%%</td><td class="num">%s</td><td class="num">%+.2f</td><td class="num">%d</td></tr>'
                   % (e(a), e(b), e(vd), e(a), e(b), e(c), e(vd), 100 * st, ("%+.1f" % cf) if cf else "0", r, rk) for a, b, c, vd, st, cf, r, rk in rows)
fd = {(a, b): c for a, b, c, d, w, g, bar in fits}
L = "inthegame.blog/politics/vic2026/live?v=2"
tweets = [
 "The best predictor of the Greens vote in a Victorian seat is not age or degrees. It is how many people ride a bike to work. We gave a model 219 Census measures and that is the one it leaned on most. " + L,
 "Where Labor polls well in Victoria still follows the Census: demographics explain %.0f%% of it. How much Labor LOST does not: %.0f%%. It lost about the same everywhere, rich or poor, city or country. " % (100 * fd[("Labor", "Vote")], 100 * fd[("Labor", "Swing since 2022")]) + L,
 "Census measures explain %.0f%% of where One Nation polled well in Victoria. The three that matter most: fewer professionals, more trade certificates, fewer people who finished Year 12. " % (100 * fd[("One Nation", "Vote")]) + L,
 "The Coalition's vote in Victoria is the old map: managers, real estate, sales. Its gain since 2022 is something else. The one measure that predicts where it gained is rent: the higher the rent, the bigger the swing. " + L,
]
tw = NL.join('  <div class="side" style="margin-bottom:16px"><div class="tweet" id="lz%d">%s</div><div class="row"><button class="copy" data-for="lz%d" id="clz%d">Copy tweet</button><span class="count" data-count="lz%d"></span></div></div>' % (i, e(t), i, i, i) for i, t in enumerate(tweets))
opt = lambda xs: "".join('<option>%s</option>' % e(x) for x in xs)
sec = NL.join([
 '<section id="lasso">',
 '  <div class="eyebrow">What predicts each party</div>',
 '  <h2>The Census predicts where parties poll well, and for Labor it does not predict where they lost</h2>',
 '  <p>A lasso model was given 219 Census measures for each of the 88 seats, twice per party: once to predict the party’s vote, once to predict its change since 2022. “Explained” is how much of the seat-to-seat difference it predicts in seats it was not shown; higher is better.</p>',
 '  <div class="tw"><table class="srt">',
 '    <thead><tr><th><button>Party</button></th><th><button>Predicting</button></th><th><button>Explained</button></th><th><button>Reliable</button></th><th><button>Near misses</button></th><th><button>Bar for reliable</button></th><th><button>Spread across seats (points)</button></th></tr></thead>',
 '    <tbody>', fit_rows, '    </tbody></table></div>',
 '  <h3>The 20 most often picked measures for each party</h3>',
 '  <p class="note"><strong>Picked</strong> is how often the measure was chosen across 200 refits, each on a random half of the seats; higher is safer. <strong>Reliable</strong> means it is in the final model and was picked at least 60% of the time, or 20 points more often than the best nonsense column if that is higher (the bar for each model is in the table above). <strong>Near miss</strong> means it is in the final model and beat the nonsense columns, but fell short of that bar. <strong>Points</strong> is the change in the party’s vote (or swing) for a seat one standard step higher on the measure, other measures held fixed; 0 means the final model left it out. Associations across seats, not statements about individual voters.</p>',
 '  <div class="row" id="lzf">',
 '    <label>Party <select id="lzp"><option value="">All</option>%s</select></label>' % opt(["Labor", "Coalition", "One Nation", "Greens"]),
 '    <label>Predicting <select id="lzk"><option value="">Both</option>%s</select></label>' % opt(["Vote", "Swing since 2022"]),
 '    <label>Show <select id="lzv"><option value="rn">Reliable and near misses</option><option value="r">Reliable only</option><option value="all">All 20 for each</option></select></label>',
 '    <span class="count" id="lzn"></span>',
 '  </div>',
 '  <div class="tw"><table class="srt" id="lzt">',
 '    <thead><tr><th><button>Party</button></th><th><button>Predicting</button></th><th><button>Census measure</button></th><th><button>Verdict</button></th><th><button>Picked</button></th><th><button>Points</button></th><th><button>Simple correlation</button></th><th><button>Rank</button></th></tr></thead>',
 '    <tbody>', var_rows, '    </tbody></table></div>',
 '  <p class="note">Rows marked “Nonsense check” are made-up columns about the seat’s name (its Scrabble score, whether it ends in “ton”), fed in to show what chance looks like. In Labor’s vote model one of them was picked 55% of the time, which is why Labor’s bar is higher. Labor’s and the Greens’ swing models explain nothing, so none of their rows is a finding.</p>',
 tw,
 '</section>', '', ''])
if '<section id="lasso">' in s:
    # replace the lasso section ONLY (up to its own closing tag): cutting through to the next known section deleted a
    # section that had been added between them (the rings, 29 Nov)
    i = s.index('<section id="lasso">'); j = s.index('</section>', i) + len('</section>')
    while s[j:j + 1] in (chr(13), chr(10)): j += 1
    s = s[:i] + sec + s[j:]
else:
    j = s.index('<section id="cards">'); s = s[:j] + sec + s[j:]
SORT = '// any table with class "srt": click a header to sort; numbers sort as numbers; a second click reverses' + NL + 'document.querySelectorAll("table.srt").forEach(t=>{const body=t.querySelector("tbody");t.querySelectorAll("th").forEach((th,i)=>th.querySelector("button").addEventListener("click",()=>{const dir=th.getAttribute("aria-sort")==="ascending"?"descending":"ascending";t.querySelectorAll("th").forEach(x=>x.removeAttribute("aria-sort"));th.setAttribute("aria-sort",dir);const val=r=>{const x=r.children[i].textContent.trim();const n=parseFloat(x.replace(/[%,+]/g,""));return /^[+-]?[0-9.,]+%?$/.test(x)?n:x.toLowerCase()};[...body.rows].sort((a,b)=>{const x=val(a),y=val(b);return (typeof x==="number"&&typeof y==="number"?x-y:String(x).localeCompare(String(y)))*(dir==="ascending"?1:-1)}).forEach(r=>body.appendChild(r))}))});' + NL
if 'table.srt' not in s:
    k = s.rindex("// X counts every link as 23 characters"); s = s[:k] + SORT + s[k:]
FILT = '// the measures table: three filters, applied together' + NL + '(function(){const P=document.getElementById("lzp"),K=document.getElementById("lzk"),V=document.getElementById("lzv"),N=document.getElementById("lzn"),T=document.getElementById("lzt");if(!T)return;const go=()=>{let n=0;[...T.tBodies[0].rows].forEach(r=>{const v=r.dataset.v;const ok=(!P.value||r.dataset.party===P.value)&&(!K.value||r.dataset.kind===K.value)&&(V.value==="all"||v==="Reliable"||(V.value==="rn"&&v==="Near miss"));r.hidden=!ok;if(ok)n++});N.textContent=n+" of "+T.tBodies[0].rows.length+" rows shown"};[P,K,V].forEach(x=>x.addEventListener("change",go));go()})();' + NL
if '"lzt"' not in s.split("<script>")[-1]:
    k = s.rindex("// X counts every link as 23 characters"); s = s[:k] + FILT + s[k:]
# contents bar: one link per section, sticky under the top of the page
TOC = [("what-if", "What if"), ("videos", "Videos"), ("scores", "Scoreboard"), ("lasso", "What predicts each party"), ("rings", "Ten rings"), ("cards", "The thread"), ("facts", "Fun facts"), ("check", "Checks")]
nav = '<nav id="toc" aria-label="Contents">' + "".join('<a href="#%s">%s</a>' % (a, e(b)) for a, b in TOC if '<section id="%s">' % a in s) + '</nav>'
s = re.sub(r'<nav id="toc".*?</nav>\r?\n', "", s, flags=re.S)
h = s.index("</header>") + len("</header>"); s = s[:h] + NL + nav + s[h:]
CSS = '#toc{position:sticky;top:0;z-index:5;display:flex;gap:6px 14px;flex-wrap:wrap;padding:10px 0;background:var(--bg);border-bottom:1px solid var(--line);font-size:14px}#toc a{color:var(--fg);text-decoration:none;padding:3px 0;border-bottom:2px solid transparent}#toc a:hover,#toc a:focus-visible{border-bottom-color:var(--accent)}section{scroll-margin-top:64px}#lzf label{font-size:14px;color:var(--mut)}#lzf select{font:inherit;color:var(--fg);background:var(--panel);border:1px solid var(--line);border-radius:6px;padding:5px 8px;margin-left:4px}tr[hidden]{display:none}'
if "#toc{" not in s:
    k = s.index("</style>"); s = s[:k] + CSS + NL + s[k:]
open(p, "w", encoding="utf-8", newline="").write(s)
print("lasso section written: %d fit rows, %d measure rows, %d tweets; contents links %d" % (len(fits), len(rows), len(tweets), nav.count("<a ")))
import collections; print(collections.Counter(r[3] for r in rows).most_common())
for r in rows:
    if r[3] == "Near miss": print("   near miss:", r[0], "|", r[1], "|", r[2], "| picked %.0f%%" % (100 * r[4]))
