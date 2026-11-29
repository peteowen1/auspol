"""Card I: ten rings around Melbourne (Victoria 2026), in the site's style. Pete, 29 Nov 2026.
  python -I scripts/night_side/what_swung/chart_rings.py
Reads C:/night28/swung/what-swung-rings-vic2026.json (written by rings.py); writes C:/night28/charts/I-rings.html and
renders I-rings.png (2400x1350) with headless Chrome. Text is ink; party colour is on the marks only."""
import json, os, subprocess

OUT = "C:/night28/charts"
CHROME = "C:/Program Files/Google/Chrome/Application/chrome.exe"
os.makedirs(OUT, exist_ok=True)
M = json.load(open("C:/night28/swung/what-swung-rings-vic2026.json", encoding="utf-8"))
RINGS = M["rings"]
st = M["counted_as_at"]
h = int(st[9:11]); mi = st[11:13]
ASAT = "%d:%s%s %d Nov" % ((h - 1) % 12 + 1, mi, "am" if h < 12 else "pm", int(st[6:8]))
COL = {"Labor": "#d32f2f", "Coalition": "#2146c7", "One Nation": "#f08a1c", "Greens": "#1f9d3a", "Independent": "#6b7280", "Other": "#cfc3b2"}
ORDER = ["Labor", "Coalition", "Greens", "One Nation", "Independent", "Other"]
KEY = {p: "share_" + p.lower().replace(" ", "_") for p in ORDER}
ed_pct = 100.0 * M["election_day_votes_all"] / M["all_votes_counted"]

CSS = """html,body{margin:0}body{width:1200px;height:675px;background:#fdf0e0;color:#1c1917;font-family:"Libre Franklin",system-ui,sans-serif;position:relative;overflow:hidden}
.top{position:absolute;inset:0 0 auto 0;height:10px;background:#1c1917}.wrap{padding:34px 56px 0 56px}
.eyebrow{font-family:"IBM Plex Mono",monospace;font-size:14px;letter-spacing:.12em;text-transform:uppercase;color:#7a6f63}
h1{font-family:"DM Serif Display",Georgia,serif;font-weight:400;font-size:44px;line-height:1.08;margin:8px 0 4px}
.sub{font-size:18px;color:#57504a;margin:0 0 8px}
.foot{position:absolute;left:56px;right:56px;bottom:22px;display:flex;justify-content:space-between;font-family:"IBM Plex Mono",monospace;font-size:13px;color:#7a6f63;border-top:1px solid #d9cbb8;padding-top:10px}
.brand{font-family:"DM Serif Display",Georgia,serif;font-size:20px;color:#1c1917}.brand b{color:#c2410c;font-weight:400}
svg text{font-family:"Libre Franklin",system-ui,sans-serif;fill:#1c1917}svg .mono{font-family:"IBM Plex Mono",monospace}svg .mut{fill:#7a6f63}svg .w{fill:#fff;font-weight:600}"""

# km labels: each boundary rounded once so neighbouring rings share it
b = [RINGS[0]["km_from"]] + [r["km_to"] for r in RINGS]
b = [round(x) for x in b]
W = 1088
LX, BX, BW = 0, 172, 620
AX, BX2 = 812, 980              # "first in 2026" column, "first in 2022" column
y0, ph, bh = 38, 38, 28
svg = f'<svg width="{W}" height="{y0 + 10 * ph + 36}">'
svg += f'<text x="{LX}" y="16" class="mono mut" font-size="13">RING · KM FROM GPO</text>'
svg += f'<text x="{BX}" y="16" class="mono mut" font-size="13">SHARE OF FIRST-PREFERENCE VOTES, 2026 (%)</text>'
svg += f'<text x="{AX}" y="16" class="mono mut" font-size="13">FIRST, 2026 (LEAD)</text>'
svg += f'<text x="{BX2}" y="16" class="mono mut" font-size="13">FIRST, 2022*</text>'
for i, r in enumerate(RINGS):
    y = y0 + i * ph
    lab = ("0 to %d km" % b[1]) if i == 0 else ("%d to %d km" % (b[i], b[i + 1]))
    svg += f'<text x="{LX}" y="{y + 19}" font-size="17" font-weight="600">{i + 1}</text><text x="{LX + 28}" y="{y + 19}" class="mono" font-size="15">{lab}</text>'
    x = BX
    lead = r["first"]
    for p in ORDER:
        s = r[KEY[p]]
        w = BW * s / 100.0
        stroke = ' stroke="#1c1917" stroke-width="3"' if p == lead else ""
        svg += f'<rect x="{x:.1f}" y="{y}" width="{w:.1f}" height="{bh}" fill="{COL[p]}"{stroke}/>'
        if w >= 28:
            cls = "" if p == "Other" else ' class="w"'
            svg += f'<text x="{x + w / 2:.1f}" y="{y + 19}" text-anchor="middle" font-size="14"{cls}>{s:.0f}</text>'
        x += w
    svg += f'<rect x="{AX}" y="{y + 5}" width="16" height="16" fill="{COL[lead]}"/><text x="{AX + 24}" y="{y + 19}" font-size="16" font-weight="600">{lead}</text><text x="{AX + 118}" y="{y + 19}" class="mono mut" font-size="14">+{r["lead_points"]:.1f}</text>'
    f22 = r["first_2022"]
    svg += f'<rect x="{BX2}" y="{y + 5}" width="16" height="16" fill="{COL[f22]}"/><text x="{BX2 + 24}" y="{y + 19}" font-size="16">{f22}</text>'
lx = BX
ly = y0 + 10 * ph + 22
for p in ORDER:
    svg += f'<rect x="{lx}" y="{ly - 12}" width="14" height="14" fill="{COL[p]}"/><text x="{lx + 20}" y="{ly}" font-size="15">{p}</text>'
    lx += 20 + 9 * len(p) + 22
svg += "</svg>"
sub = "Voting centres cut by distance from the Melbourne GPO into ten rings, each a tenth of election-day votes. Outline = first."
foot = "Provisional count. Election-day voting centres only (%.0f%% of votes). *Same centres in 2022." % ed_pct
html = ('<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=DM+Serif+Display&family=Libre+Franklin:wght@400;500;600&family=IBM+Plex+Mono:wght@400;500&display=swap"><style>'
        + CSS + '</style></head><body><div class="top"></div><div class="wrap"><div class="eyebrow">Victoria 2026 · count as at ' + ASAT + '</div>'
        + f'<h1>Ten rings around Melbourne</h1><p class="sub">{sub}</p>{svg}</div>'
        + f'<div class="foot"><span>{foot}</span><span class="brand">In The Game<b>.</b> &nbsp;inthegame.blog</span></div></body></html>')
hp = OUT + "/I-rings.html"
open(hp, "w", encoding="utf-8").write(html)
png = OUT + "/I-rings.png"
subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=2", "--window-size=1200,675",
                "--virtual-time-budget=4000", "--screenshot=" + png, "file:///" + hp], check=True, capture_output=True)
print("wrote", hp, png, os.path.getsize(png), "bytes")
