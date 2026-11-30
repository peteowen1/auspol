"""Share card L: final forecasts against the count, statewide first preferences (Pete, 30 Nov 2026, after a pollster's
MAE table on X). Our row is the final published forecast (C:/night28/forecast-vic2026-final.json, built 4:41am polling
day, statewide[].forecast_level); the result is the count now (C:/night28/raw-vic2026.json); the pollsters' final
figures are typed from @AnalyseDis's table (30 Nov). MAE = mean absolute miss over the five columns, in points.
  python -I chart_mae.py [out dir=C:/night28/charts]  ->  L-mae.html/.png"""
import json, os, sys, subprocess, collections
out = sys.argv[1] if len(sys.argv) > 1 else "C:/night28/charts"; os.makedirs(out, exist_ok=True)
CHROME = "C:/Program Files/Google/Chrome/Application/chrome.exe"
raw = json.load(open("C:/night28/raw-vic2026.json", encoding="utf-8"))
c = collections.Counter(); T = 0
for s in raw["seats"]:
    for p in s["primary"]:
        k = p["party_class"] if p["party_class"] in ("LNP", "ALP", "ONP", "GRN") else "OTH"
        c[k] += p["votes"]; T += p["votes"]
COLS = ["LNP", "ALP", "ONP", "GRN", "OTH"]; NAME = ["Coalition", "Labor", "One Nation", "Greens", "Other"]
act = [100 * c[k] / T for k in COLS]
fc = json.load(open("C:/night28/forecast-vic2026-final.json", encoding="utf-8"))
ours = {x["party"]: x["forecast_level"] for x in fc["statewide"]}
rows = [("In The Game forecast", [ours[k] for k in COLS], True)]
POLL = [("YouGov", [31, 20, 21, 16, 12]), ("Newspoll", [33, 20, 18, 17, 12]), ("Freshwater", [34, 21, 23, 15, 7]),
        ("DemosAU", [34, 19, 16, 16, 15]), ("Resolve", [31, 20, 25, 13, 11]), ("Roy Morgan", [31, 22.5, 20, 13, 13.5]),
        ("RedBridge", [33, 22, 23, 15, 7]), ("Lighthouse", [28, 22, 26, 15, 9]), ("Agenda C", [33, 25, 24, 11, 7])]
rows += [(n, v, False) for n, v in POLL]
mae = lambda v: sum(abs(a - b) for a, b in zip(v, act)) / 5
rows.sort(key=lambda r: mae(r[1]))
st = raw.get("snapshot_stamp") or ""; h = int(st[9:11]) if len(st) >= 13 else 0
asat = "%d:%s%s %d Nov" % ((h - 1) % 12 + 1, st[11:13], "am" if h < 12 else "pm", int(st[6:8])) if st else ""
fmt = lambda x: ("%.1f" % x).rstrip("0").rstrip(".") if abs(x - round(x)) < 1e-9 else "%.1f" % x
tr = "".join(
    '<tr%s><td class="n">%s</td>%s<td class="m">%.2f</td></tr>' % (' class="us"' if us else "", n,
        "".join('<td>%s<small>%s</small></td>' % (fmt(v), ("%+.1f" % (v - a)).replace("-", "&minus;")) for v, a in zip(vals, act)), mae(vals))
    for n, vals, us in rows)
html = """<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=DM+Serif+Display&family=Libre+Franklin:wght@400;600;700&family=IBM+Plex+Mono:wght@400;600&display=swap"><style>
html,body{margin:0}body{width:1200px;height:675px;background:#fdf0e0;color:#1c1917;font-family:"Libre Franklin",system-ui,sans-serif;position:relative;overflow:hidden}
.top{height:10px;background:#1c1917}.wrap{padding:26px 56px 0}
.eyebrow{font-family:"IBM Plex Mono",monospace;font-size:14px;letter-spacing:.12em;text-transform:uppercase;color:#7a6f63}
h1{font-family:"DM Serif Display",Georgia,serif;font-weight:400;font-size:40px;line-height:1.08;margin:8px 0 4px}
.sub{font-size:17px;color:#57504a;margin:0 0 12px}
table{border-collapse:collapse;width:100%;font-size:17px}th{font-family:"IBM Plex Mono",monospace;font-size:12.5px;letter-spacing:.08em;text-transform:uppercase;color:#7a6f63;font-weight:400;text-align:right;padding:4px 10px;border-bottom:2px solid #1c1917}
th:first-child,td.n{text-align:left}td{text-align:right;padding:4px 10px;border-bottom:1px solid #e6d6c0;font-variant-numeric:tabular-nums}
td small{font-family:"IBM Plex Mono",monospace;font-size:11.5px;color:#9a8f83;margin-left:6px}td.m{font-family:"IBM Plex Mono",monospace;font-weight:600}
tr.act td{font-weight:700;border-bottom:2px solid #1c1917}tr.us td{background:#c2410c;color:#fff}tr.us td small{color:#fde3cf}
.foot{position:absolute;left:56px;right:56px;bottom:20px;display:flex;justify-content:space-between;gap:24px;font-family:"IBM Plex Mono",monospace;font-size:12px;color:#7a6f63}
.brand{font-family:"DM Serif Display",Georgia,serif;font-size:20px;color:#1c1917;white-space:nowrap}.brand b{color:#c2410c;font-weight:400}
</style></head><body><div class="top"></div><div class="wrap"><div class="eyebrow">Victoria 2026 &middot; first preferences &middot; count as at """ + asat + """</div>
<h1>Our final forecast missed by less than any final poll</h1>
<p class="sub">Average miss across the five columns, in points (lower is better). Small numbers are each figure's miss.</p>
<table><thead><tr><th></th>""" + "".join("<th>%s</th>" % n for n in NAME) + """<th>Average miss</th></tr></thead><tbody>
<tr class="act"><td class="n">Count so far</td>""" + "".join("<td>%.1f</td>" % a for a in act) + """<td></td></tr>""" + tr + """</tbody></table></div>
<div class="foot"><span>Forecast: In The Game's final statewide forecast, published 4:41am on polling day. Polls: each pollster's final figures. Count: %s formal votes.</span><span class="brand">In The Game<b>.</b> &nbsp;inthegame.blog</span></div></body></html>""" % format(T, ",")
hp = os.path.join(out, "L-mae.html"); open(hp, "w", encoding="utf-8").write(html)
png = os.path.join(out, "L-mae.png")
subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=2", "--window-size=1200,675",
                "--virtual-time-budget=4000", "--screenshot=" + png, "file:///" + hp], check=True, capture_output=True)
print("wrote", png, os.path.getsize(png), "| ours %.2f" % mae(rows[[r[2] for r in rows].index(True)][1]), "| rank", 1 + [r[2] for r in rows].index(True), "of", len(rows))
