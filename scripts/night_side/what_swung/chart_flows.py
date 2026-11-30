"""Share card M: where the 2022 vote went, a flow chart from vote_flows.R (Pete, 30 Nov 2026).
  python -I chart_flows.py [out dir=C:/night28/charts]  ->  M-flows.html/.png
Reads C:/night28/swung/flows/vote-flows-vic2026.json. Flows are shares of the 2022 formal vote; the two ends are the
real 2022 and 2026 statewide first-preference shares."""
import json, os, sys, subprocess
out = sys.argv[1] if len(sys.argv) > 1 else "C:/night28/charts"; os.makedirs(out, exist_ok=True)
CHROME = "C:/Program Files/Google/Chrome/Application/chrome.exe"
SUF = "-split" if os.environ.get("FLOW_SPLIT") == "1" else ""   # FLOW_SPLIT=1: the Liberal/Nationals version
d = json.load(open("C:/night28/swung/flows/vote-flows-vic2026%s.json" % SUF, encoding="utf-8"))
ORDER = [k for k in ["VSOC", "GRN", "ALP", "OTH", "LNP", "LIB", "NAT", "ONP"] if any(r["from"] == k for r in d["flows"])]
NAME = {"VSOC": "Victorian Socialists", "GRN": "Greens", "ALP": "Labor", "OTH": "Others and independents", "LNP": "Coalition", "LIB": "Liberal", "NAT": "Nationals", "ONP": "One Nation"}
COL = {"VSOC": "#9b1239", "GRN": "#2b8a3e", "ALP": "#d6202b", "OTH": "#8a8f98", "LNP": "#1f4fa8", "LIB": "#1f4fa8", "NAT": "#5b8fd6", "ONP": "#e07000"}
F = {}
for r in d["flows"]: F[(r["from"], r["to"])] = r["flow"]
s22 = {k: sum(F.get((k, t), 0) for t in ORDER) for k in ORDER}; s26 = {k: sum(F.get((f, k), 0) for f in ORDER) for k in ORDER}
W, H = 1200, 1000; TOP, BOT = 200, 880; X0, X1, BW = 330, 800, 26; GAP = 14
scale = (BOT - TOP - GAP * (len(ORDER) - 1)) / 100.0
def stack(sh):
    y, pos = TOP, {}
    for k in ORDER: pos[k] = y; y += sh[k] * scale + GAP
    return pos
P22, P26 = stack(s22), stack(s26)
o22 = dict(P22); o26 = dict(P26); ribbons = []; labels = []
for f in ORDER:          # ribbons leave each 2022 bar in the 2026 order, and arrive at each 2026 bar in the 2022 order
    for t in ORDER:
        v = F.get((f, t), 0)
        if v < 0.15: o22[f] += v * scale; continue
        h = v * scale; ya = o22[f]; o22[f] += h
        ribbons.append((f, t, v, ya, h))
arr = {}
for t in ORDER:
    for f in ORDER:
        v = F.get((f, t), 0)
        if v < 0.15: o26[t] += v * scale; continue
        arr[(f, t)] = o26[t]; o26[t] += v * scale
svg = ['<svg width="%d" height="%d" viewBox="0 0 %d %d" xmlns="http://www.w3.org/2000/svg"><defs>' % (W, BOT + 20, W, BOT + 20)]
for i, (f, t, v, ya, h) in enumerate(ribbons):
    svg.append('<linearGradient id="g%d" x1="0" x2="1"><stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient>' % (i, COL[f], COL[t]))
svg.append("</defs>")
for i, (f, t, v, ya, h) in enumerate(ribbons):
    yb = arr[(f, t)]; xa, xb = X0 + BW, X1; mx = (xa + xb) / 2
    svg.append('<path d="M%.1f,%.1f C%.1f,%.1f %.1f,%.1f %.1f,%.1f L%.1f,%.1f C%.1f,%.1f %.1f,%.1f %.1f,%.1f Z" fill="url(#g%d)" opacity="%.2f"/>' % (
        xa, ya, mx, ya, mx, yb, xb, yb, xb, yb + h, mx, yb + h, mx, ya + h, xa, ya + h, i, 0.82 if f == t else 0.62))
    if v >= 3.5: svg.append('<text x="%.1f" y="%.1f" class="fl">%.1f%%</text>' % (xa + 10, ya + h / 2 + 6, v))
for k in ORDER:
    for (x, p, s, side) in ((X0, P22, s22, "l"), (X1, P26, s26, "r")):
        h = max(2, s[k] * scale)
        svg.append('<rect x="%d" y="%.1f" width="%d" height="%.1f" fill="%s"/>' % (x, p[k], BW, h, COL[k]))
        ty = p[k] + h / 2 + 7
        if side == "l": svg.append('<text x="%d" y="%.1f" text-anchor="end" class="pl">%s <tspan class="pv">%.1f%%</tspan></text>' % (x - 14, ty, NAME[k], s[k]))
        else: svg.append('<text x="%d" y="%.1f" class="pl">%s <tspan class="pv">%.1f%%</tspan></text>' % (x + BW + 14, ty, NAME[k], s[k]))
svg.append('<text x="%d" y="%d" text-anchor="middle" class="hd">2022 VOTE</text><text x="%d" y="%d" text-anchor="middle" class="hd">2026 VOTE</text></svg>' % (X0 + BW / 2, TOP - 18, X1 + BW / 2, TOP - 18))
st = d["snapshot"]; h = int(st[9:11]); asat = "%d:%s%s %d Nov" % ((h - 1) % 12 + 1, st[11:13], "am" if h < 12 else "pm", int(st[6:8]))
changed = 100 - sum(F.get((k, k), 0) for k in ORDER)
alp_keep = 100 * F[("ALP", "ALP")] / s22["ALP"]
html = """<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=DM+Serif+Display&family=Libre+Franklin:wght@400;600;700&family=IBM+Plex+Mono:wght@400;600&display=swap"><style>
html,body{margin:0}body{width:%dpx;height:%dpx;background:#fdf0e0;color:#1c1917;font-family:"Libre Franklin",system-ui,sans-serif;position:relative;overflow:hidden}
.top{height:10px;background:#1c1917}.wrap{padding:26px 56px 0;position:absolute;top:10px;left:0;right:0}
.eyebrow{font-family:"IBM Plex Mono",monospace;font-size:14px;letter-spacing:.12em;text-transform:uppercase;color:#7a6f63}
h1{font-family:"DM Serif Display",Georgia,serif;font-weight:400;font-size:44px;line-height:1.08;margin:8px 0 4px}
.sub{font-size:19px;color:#57504a;margin:0}
svg{position:absolute;top:0;left:0}svg text{font-family:"Libre Franklin",system-ui,sans-serif}
.pl{font-size:20px;font-weight:700;fill:#1c1917}.pv{font-weight:400;fill:#57504a}.fl{font-family:"IBM Plex Mono",monospace;font-size:14px;font-weight:600;fill:#fff}
.hd{font-family:"IBM Plex Mono",monospace;font-size:14px;letter-spacing:.1em;fill:#7a6f63}
.foot{position:absolute;left:56px;right:56px;bottom:20px;display:flex;justify-content:space-between;gap:24px;font-family:"IBM Plex Mono",monospace;font-size:12px;color:#7a6f63;line-height:1.45}
.brand{font-family:"DM Serif Display",Georgia,serif;font-size:20px;color:#1c1917;white-space:nowrap}.brand b{color:#c2410c;font-weight:400}
</style></head><body><div class="top"></div>%s<div class="wrap"><div class="eyebrow">Victoria 2026 &middot; first preferences &middot; count as at %s</div>
<h1>Where the 2022 vote went</h1><p class="sub">An estimated <b>%.0f%% of 2022 votes changed party</b>. Labor kept %.0f%% of its own. Shares of the 2022 vote.</p></div>
<div class="foot"><span>An estimate, not a survey: %s voting centres and district early and postal votes counted in both years, each set against its own 2022 result, assuming the same people vote there. Three fits (statewide, by region, by seat type) blended by how well each predicts districts left out of it, scaled to the real totals. The big flows are firmer than the small ones.</span><span class="brand">In The Game<b>.</b> &nbsp;inthegame.blog</span></div></body></html>""" % (
    W, H, "".join(svg), asat, changed, alp_keep, format(d["units"], ","))
hp = os.path.join(out, "M-flows%s.html" % SUF); open(hp, "w", encoding="utf-8").write(html)
png = os.path.join(out, "M-flows%s.png" % SUF)
subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=2", "--window-size=%d,%d" % (W, H),
                "--virtual-time-budget=4000", "--screenshot=" + png, "file:///" + hp], check=True, capture_output=True)
print("wrote", png, os.path.getsize(png), "| changed %.1f%%, Labor kept %.0f%%" % (changed, alp_keep))
