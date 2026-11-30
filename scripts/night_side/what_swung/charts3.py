"""Two more share cards (Pete, 30 Nov 2026: "can we add charts / better charts for the gallagher and williamstown posts"):
  J  the Gallagher index: Victoria 2026 against Australia's records and the world's highest we could check
  K  Williamstown: the race for the final two, votes after each exclusion (the agent's central preference estimate)
  python -I charts3.py [out dir=C:/night28/charts]   -> J-gallagher.html/.png, K-williamstown.html/.png
Same style as charts.py. Inputs: C:/night28/swung/agent-gallagher/gallagher_all.csv and findings (world rows are the
agent's arithmetic on Wikipedia result tables), C:/night28/swung/agent-williamstown/sim-results.json."""
import csv, json, os, sys, subprocess
out = sys.argv[1] if len(sys.argv) > 1 else "C:/night28/charts"; os.makedirs(out, exist_ok=True)
CHROME = "C:/Program Files/Google/Chrome/Application/chrome.exe"
meta = json.load(open("C:/night28/swung/what-swung-seats-vic2026.json", encoding="utf-8")); st = meta["counted_as_at"]
h = int(st[9:11]); ASAT = "%d:%s%s %d Nov" % ((h - 1) % 12 + 1, st[11:13], "am" if h < 12 else "pm", int(st[6:8]))
CSS = """html,body{margin:0}body{width:1200px;height:675px;background:#fdf0e0;color:#1c1917;font-family:"Libre Franklin",system-ui,sans-serif;position:relative;overflow:hidden}
.top{height:10px;background:#1c1917}.wrap{padding:30px 56px 0}
.eyebrow{font-family:"IBM Plex Mono",monospace;font-size:14px;letter-spacing:.12em;text-transform:uppercase;color:#7a6f63}
h1{font-family:"DM Serif Display",Georgia,serif;font-weight:400;font-size:42px;line-height:1.08;margin:10px 0 6px}
.sub{font-size:18px;color:#57504a;margin:0 0 10px}
.foot{position:absolute;left:56px;right:56px;bottom:22px;display:flex;justify-content:space-between;gap:24px;font-family:"IBM Plex Mono",monospace;font-size:12.5px;color:#7a6f63;border-top:1px solid #e3d6c3;padding-top:10px}
.brand{font-family:"DM Serif Display",Georgia,serif;font-size:20px;color:#1c1917;white-space:nowrap}.brand b{color:#c2410c;font-weight:400}
svg text{font-family:"Libre Franklin",system-ui,sans-serif;fill:#1c1917}svg .mono{font-family:"IBM Plex Mono",monospace}svg .mut{fill:#7a6f63}"""
HEAD = ('<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=DM+Serif+Display&family=Libre+Franklin:wght@400;500;600&family=IBM+Plex+Mono:wght@400;500&display=swap"><style>'
        + CSS + '</style></head><body><div class="top"></div><div class="wrap"><div class="eyebrow">Victoria 2026 · after the count · as at ' + ASAT + '</div>')
FOOT = '<div class="foot"><span>%s</span><span class="brand">In The Game<b>.</b> &nbsp;inthegame.blog</span></div>'
COL = {"Labor": "#d32f2f", "Coalition": "#2146c7", "One Nation": "#f08a1c", "Greens": "#1f9d3a"}
def page(name, title, sub, svg, foot):
    hp = os.path.join(out, name + ".html")
    open(hp, "w", encoding="utf-8").write(HEAD + f"<h1>{title}</h1><p class=\"sub\">{sub}</p>{svg}</div>" + FOOT % foot + "</body></html>")
    png = os.path.join(out, name + ".png")
    subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=2", "--window-size=1200,675",
                    "--virtual-time-budget=4000", "--screenshot=" + png, "file:///" + hp], check=True, capture_output=True)
    print("wrote", png, os.path.getsize(png))
# J: Gallagher
A = {r["election"]: float(r["gallagher"]) for r in csv.DictReader(open("C:/night28/swung/agent-gallagher/gallagher_all.csv", encoding="utf-8"))}
NM = {"qld2012": "Queensland 2012", "wa2025": "Western Australia 2025", "sa2026": "South Australia 2026", "nt2016": "Northern Territory 2016", "wa2021": "Western Australia 2021"}
aus = sorted(((A[k], NM[k]) for k in NM), reverse=True)
med = sorted(v for k, v in A.items() if not k.startswith("vic2026"))
med = (med[len(med) // 2] + med[(len(med) - 1) // 2]) / 2
vic = A["vic2026_fav"]
# rows: (index, name, votes cast, kind). Sweep and reference rows from agent-gallagher2/all_rows.csv (Gallagher's dataset via
# the Internet Archive where published, else computed from Wikipedia result tables); Australian rows from agent-gallagher.
G2 = {r["election"]: r for r in csv.DictReader(open("C:/night28/swung/agent-gallagher2/all_rows.csv", encoding="utf-8"))}
def g2(name, label, kind):
    r = G2[name]; return (float(r["index"]), label, int(float(r["total_votes"])) if r["total_votes"] else None, kind)
rows = [g2("Prince Edward Island 1935", "Prince Edward Island 1935", "w"), g2("Grenada 2013", "Grenada 2013", "w"), g2("Grenada 2018", "Grenada 2018", "w"),
        g2("Prince Edward Island 1993", "Prince Edward Island 1993", "w"), (vic, "Victoria 2026", 3218868, "v"), g2("Delhi 2015", "Delhi 2015", "w"),
        g2("New Brunswick 1987", "New Brunswick 1987", "w"), (A["qld2012"], "Queensland 2012", 2445966, "a"), (med, "Typical Australian election", None, "m"),
        g2("United Kingdom 2024", "United Kingdom 2024", "r"), g2("Canada 2021", "Canada 2021", "r"), g2("United Kingdom 2019", "United Kingdom 2019", "r"),
        g2("New Zealand 2023", "New Zealand 2023", "r"), g2("United States House 2024", "US House 2024", "r")]
rows.sort(key=lambda r: -r[0])
def vlab(n):
    if n is None: return ""
    return "%.1fm votes" % (n / 1e6) if n >= 1e6 else "%dk votes" % round(n / 1000)
x0, W, y, rh = 300, 1060, 4, 27; sc = (W - x0 - 190) / 45
svg = f'<svg width="1088" height="{len(rows) * rh + 28}" viewBox="0 0 1088 {len(rows) * rh + 28}">'
for g in (0, 10, 20, 30, 40):
    svg += f'<line x1="{x0 + g * sc}" x2="{x0 + g * sc}" y1="0" y2="{len(rows) * rh + 4}" stroke="#e3d6c3"/><text x="{x0 + g * sc}" y="{len(rows) * rh + 22}" text-anchor="middle" class="mono mut" font-size="12">{g}</text>'
FILL = {"w": "#a8998a", "v": "#c2410c", "a": "#2146c7", "m": "#9db0e6", "r": "#57504a"}
for v, n, votes, k in rows:
    bold = ' font-weight="600"' if k == "v" else ""
    svg += f'<text x="{x0 - 10}" y="{y + 18}" text-anchor="end" font-size="15"{bold}>{n}</text><rect x="{x0}" y="{y + 3}" width="{max(v * sc, 2)}" height="{rh - 7}" rx="3" fill="{FILL[k]}"/>'
    svg += f'<text x="{x0 + max(v * sc, 2) + 7}" y="{y + 18}" class="mono" font-size="14"{bold}>{v:.1f}<tspan class="mut" font-size="12" font-weight="400">  {vlab(votes)}</tspan></text>'
    y += rh
svg += "</svg>"
page("J-gallagher", "Least proportional in Australia&#8217;s records. Not the world&#8217;s.",
     'Gallagher index: the gap between vote shares and seat shares; 0 is perfectly proportional. <span style="color:#a8998a">&#9632;</span> landslides elsewhere <span style="color:#2146c7">&#9632;</span> Australia <span style="color:#57504a">&#9632;</span> recent national elections',
     svg, "Victoria: model favourites, provisional count. Others: Gallagher&#8217;s dataset or our sums on Wikipedia tables. Not an exhaustive search; Australia: 42 elections we hold, most since 2004.")
# K: Williamstown
S = json.load(open("C:/night28/swung/agent-williamstown/sim-results.json", encoding="utf-8"))["scenarios"]["central"]["rows"]
start = {"LNP": 8053, "ALP": 7806, "GRN": 6200, "ONP": 5824}
steps = [("First\npreferences", start)] + [({"REP": "Republican\nout", "FF": "Family First\nout", "VS": "Socialists\nout", "BRIFFA": "Briffa\nout", "WEST": "West Party\nout", "ONP": "One Nation\nout"}.get(r[1], r[1]), r[3]) for r in S if r[1] != "GRN"]
P = [("LNP", "Coalition", "Liberal"), ("ALP", "Labor", "Labor"), ("GRN", "Greens", "Greens"), ("ONP", "One Nation", "One Nation")]
x0, x1, top, bot, lo, hi = 70, 900, 10, 360, 5000, 15000
xs = lambda i: x0 + i * (x1 - x0) / (len(steps) - 1); ys = lambda v: bot - (v - lo) / (hi - lo) * (bot - top)
svg = '<svg width="1088" height="420" viewBox="0 0 1088 420">'
for g in range(lo, hi + 1, 2500):
    svg += f'<line x1="{x0}" x2="{x1}" y1="{ys(g)}" y2="{ys(g)}" stroke="#e3d6c3"/><text x="{x0 - 8}" y="{ys(g) + 5}" text-anchor="end" class="mono mut" font-size="13">{g // 1000}{"k" if g else ""}</text>'
for i, (lab, _) in enumerate(steps):
    for j, part in enumerate(lab.split("\n")):
        svg += f'<text x="{xs(i)}" y="{bot + 22 + 15 * j}" text-anchor="middle" class="mono mut" font-size="12.5">{part}</text>'
for code, col, nm in P:
    pts = [(xs(i), ys(v[code])) for i, (_, v) in enumerate(steps) if code in v]
    svg += '<polyline fill="none" stroke="%s" stroke-width="3" points="%s"/>' % (COL[col], " ".join("%.1f,%.1f" % p for p in pts))
    for px, py in pts: svg += f'<circle cx="{px:.1f}" cy="{py:.1f}" r="4.5" fill="{COL[col]}" stroke="#fdf0e0" stroke-width="2"/>'
    lastv = [v[code] for _, v in steps if code in v][-1]
    svg += f'<text x="{pts[-1][0] + 12}" y="{pts[-1][1] + 5}" font-size="16" font-weight="600" fill="{COL[col]}">{nm} {lastv:,.0f}</text>'
w = steps[-2][1]; gap = w["ALP"] - w["GRN"]
gx = xs(len(steps) - 2)
svg += f'<line x1="{gx}" x2="{gx}" y1="{ys(w["ALP"]) + 6}" y2="{ys(w["GRN"]) - 6}" stroke="#1c1917" stroke-width="1.5" stroke-dasharray="3 3"/>'
svg += f'<text x="{gx}" y="{ys(w["GRN"]) + 26}" text-anchor="middle" font-size="14" class="mut">gap {gap:,.0f}</text>'
fin = [r for r in S if r[1] == "GRN"][0][3]
svg += f'<text x="{x0 + 20}" y="28" font-size="17" font-weight="600">With West Party out, the Greens are {gap:,.0f} votes short of Labor</text><text x="{x0 + 20}" y="52" font-size="15" class="mut">Final two in this estimate: Labor {100 * fin["ALP"] / (fin["ALP"] + fin["LNP"]):.1f}% v Liberal</text>'
svg += f'<text x="{x0 + 20}" y="76" font-size="15" class="mut">Our live model&#8217;s final two: Labor v Liberal 91%, Greens v Liberal 9%, Labor v Greens 0%</text>'
svg += "</svg>"
page("K-williamstown", "Williamstown: the Greens&#8217; only path runs past Labor",
     "Votes after each candidate is knocked out, central estimate. To make the final two the Greens need about 4 in 10 of the Socialists&#8217;, Briffa&#8217;s and West Party&#8217;s votes; the estimate gives them 3 in 10.",
     svg, "Our estimate of where preferences go (past flows; no how-to-vote cards found). First preferences: Electoral Commission, 36,941 votes. It is recounting 22 seats from today; this may be one.")
