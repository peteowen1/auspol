"""Card I: ten rings around Melbourne (Victoria 2026), in the site's style. Pete, 29 Nov 2026.
  python -I scripts/night_side/what_swung/chart_rings.py
The card's rings are cut at ROUND distances (Pete: "round the numbers a bit ... like 100k to 180k"): the equal-vote
decile boundaries from rings.py (7.8, 12.7, 18.0, 23.2, 30.0, 41.1, 60.2, 102.1, 181.5 km) moved to 8, 13, 18, 23, 30, 40,
60, 100 and 180 km, and every number on the card is RECOMPUTED on those cuts from the raw votes, so a label never
describes a slightly different ring. Each ring's votes are printed (to the nearest thousand): they are close to a tenth
each but no longer exactly equal. Writes C:/night28/charts/I-rings.html, renders I-rings.png (2400x1350) with headless
Chrome, and writes the round-cut rings to C:/night28/swung/what-swung-rings-round-vic2026.json."""
import csv, json, math, os, subprocess, collections, time

OUT = "C:/night28/charts"; CHROME = "C:/Program Files/Google/Chrome/Application/chrome.exe"; os.makedirs(OUT, exist_ok=True)
CUTS = [8, 13, 18, 23, 30, 40, 60, 100, 180]
GPO = (-37.8136, 144.9631); f = float
COL = {"Labor": "#d32f2f", "Coalition": "#2146c7", "One Nation": "#f08a1c", "Greens": "#1f9d3a", "Independent": "#6b7280", "Other": "#cfc3b2"}
ORDER = ["Labor", "Coalition", "Greens", "One Nation", "Independent", "Other"]
KLS = {"ALP": "Labor", "LNP": "Coalition", "GRN": "Greens", "ONP": "One Nation", "IND": "Independent", "OTH": "Other", "OTH_RIGHT": "Other"}
C22 = {"Labor": ["alp"], "Coalition": ["lnp"], "Greens": ["grn"], "One Nation": ["onp"], "Independent": ["ind"], "Other": ["oth", "oth_right"]}
def km(la, lo):
    p1, p2 = math.radians(GPO[0]), math.radians(la); dl = math.radians(lo - GPO[1])
    return 6371 * 2 * math.asin(math.sqrt(math.sin((p2 - p1) / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2))
RAW = list(csv.DictReader(open("C:/night28/swung/booth-raw-vic2026.csv", encoding="utf-8"))); st = RAW[0]["snapshot"]
ALL = sum(int(f(r["votes"])) for r in RAW)
B = {(b["district"], b["booth"]): b for b in csv.DictReader(open("C:/night28/swung/what-swung-booths-vic2026.csv", encoding="utf-8")) if b["booth_type"] == "ordinary" and b["lat"]}
bb = collections.defaultdict(collections.Counter)
for r in RAW:
    if r["booth_type"] == "ordinary": bb[(r["district"], r["booth"])][KLS[r["kls"]]] += int(f(r["votes"]))
day = sum(sum(v.values()) for v in bb.values()); lost = sum(sum(v.values()) for k, v in bb.items() if k not in B)
assert lost == 0, "election-day votes at voting centres without coordinates: %d" % lost
ring_of = lambda d: sum(1 for c in CUTS if d >= c)
RINGS = [dict(votes=collections.Counter(), centres=0, v22=collections.Counter(), w22=0.0) for _ in range(10)]
for k, v in bb.items():
    if not sum(v.values()): continue
    b = B[k]; r = RINGS[ring_of(km(f(b["lat"]), f(b["lon"])))]; r["votes"].update(v); r["centres"] += 1
    if b["matched_2022"] == "TRUE" and b["votes_2022"] not in ("", "NA"):
        w = f(b["votes_2022"]); r["w22"] += w
        for p, cols in C22.items(): r["v22"][p] += w * sum(f(b["fp_%s_2022" % c] or 0) for c in cols) / 100
out = []
for i, r in enumerate(RINGS):
    t = sum(r["votes"].values()); sh = {p: 100 * r["votes"][p] / t for p in ORDER}; srt = sorted(ORDER, key=lambda p: -sh[p])
    out.append(dict(ring=i + 1, km_from=0 if i == 0 else CUTS[i - 1], km_to=CUTS[i] if i < 9 else None, votes=t, centres=r["centres"], share_of_election_day_votes=round(100 * t / day, 1),
                    first=srt[0], second=srt[1], lead_points=round(sh[srt[0]] - sh[srt[1]], 1), first_2022=max(ORDER, key=lambda p: r["v22"][p]), **{"share_" + p.lower().replace(" ", "_"): round(sh[p], 1) for p in ORDER}))
assert sum(o["votes"] for o in out) == day and all(6 <= o["share_of_election_day_votes"] <= 14 for o in out), [o["share_of_election_day_votes"] for o in out]
assert out[0]["first"] == "Greens" and out[-1]["first"] in ("Coalition", "One Nation") and all(o["share_labor"] < 30 for o in out)
json.dump(dict(election="vic2026", kind="rings_round", counted_as_at=st, built_at=time.strftime("%Y-%m-%dT%H:%M:%S+1100"), provisional=True, cuts_km=CUTS, gpo=list(GPO),
               note="Election-day voting centres only (%.0f%% of all votes counted so far); early and postal votes have no location. Rings are cut at round distances from the Melbourne GPO chosen to hold about a tenth of those votes each; 'first' is first on first-preference votes in the ring, not a seat result; first_2022 is on the same voting centres where they existed in 2022." % (100 * day / ALL),
               rings=out), open("C:/night28/swung/what-swung-rings-round-vic2026.json", "w", encoding="utf-8"), indent=1)
h = int(st[9:11]); _mon = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][int(st[4:6]) - 1]; ASAT = "%d:%s%s %d %s" % ((h - 1) % 12 + 1, st[11:13], "am" if h < 12 else "pm", int(st[6:8]), _mon)
CSS = """html,body{margin:0}body{width:1200px;height:675px;background:#fdf0e0;color:#1c1917;font-family:"Libre Franklin",system-ui,sans-serif;position:relative;overflow:hidden}
.top{position:absolute;inset:0 0 auto 0;height:10px;background:#1c1917}.wrap{padding:34px 56px 0 56px}
.eyebrow{font-family:"IBM Plex Mono",monospace;font-size:14px;letter-spacing:.12em;text-transform:uppercase;color:#7a6f63}
h1{font-family:"DM Serif Display",Georgia,serif;font-weight:400;font-size:44px;line-height:1.08;margin:8px 0 4px}
.sub{font-size:18px;color:#57504a;margin:0 0 8px}
.foot{position:absolute;left:56px;right:56px;bottom:22px;display:flex;justify-content:space-between;font-family:"IBM Plex Mono",monospace;font-size:13px;color:#7a6f63;border-top:1px solid #d9cbb8;padding-top:10px}
.brand{font-family:"DM Serif Display",Georgia,serif;font-size:20px;color:#1c1917}.brand b{color:#c2410c;font-weight:400}
svg text{font-family:"Libre Franklin",system-ui,sans-serif;fill:#1c1917}svg .mono{font-family:"IBM Plex Mono",monospace}svg .mut{fill:#7a6f63}svg .w{fill:#fff;font-weight:600}"""
W = 1088; LX, BX, BW = 0, 186, 606; AX, BX2 = 812, 980; y0, ph, bh = 38, 38, 28
svg = f'<svg width="{W}" height="{y0 + 10 * ph + 36}">'
svg += f'<text x="{LX}" y="16" class="mono mut" font-size="13">KM FROM MELBOURNE CBD</text>'
svg += f'<text x="{BX}" y="16" class="mono mut" font-size="13">SHARE OF FIRST-PREFERENCE VOTES, 2026 (%)</text>'
svg += f'<text x="{AX}" y="16" class="mono mut" font-size="13">FIRST, 2026 (LEAD)</text><text x="{BX2}" y="16" class="mono mut" font-size="13">FIRST, 2022*</text>'
for i, r in enumerate(out):
    y = y0 + i * ph
    lab = ("%d to %d km" % (r["km_from"], r["km_to"])) if r["km_to"] else ("%d km and beyond" % r["km_from"])
    svg += f'<text x="{LX}" y="{y + 19}" font-size="17" font-weight="600">{i + 1}</text><text x="{LX + 28}" y="{y + 12}" class="mono" font-size="14">{lab}</text>'
    svg += f'<text x="{LX + 28}" y="{y + 27}" class="mono mut" font-size="11.5">{round(r["votes"], -3):,} votes</text>'
    x = BX; lead = r["first"]
    for p in ORDER:
        s = r["share_" + p.lower().replace(" ", "_")]; w = BW * s / 100.0
        stroke = ' stroke="#1c1917" stroke-width="3"' if p == lead else ""
        svg += f'<rect x="{x:.1f}" y="{y}" width="{w:.1f}" height="{bh}" fill="{COL[p]}"{stroke}/>'
        if w >= 28: svg += f'<text x="{x + w / 2:.1f}" y="{y + 19}" text-anchor="middle" font-size="14"{"" if p == "Other" else " class=" + chr(34) + "w" + chr(34)}>{s:.0f}</text>'
        x += w
    ld = r["lead_points"]; ldt = ("by %.1f" % ld) if ld < 1 else "by %.0f" % ld   # under a point keeps its decimal
    svg += f'<rect x="{AX}" y="{y + 5}" width="16" height="16" fill="{COL[lead]}"/><text x="{AX + 24}" y="{y + 19}" font-size="16" font-weight="600">{lead}</text><text x="{AX + 112}" y="{y + 19}" class="mono mut" font-size="13">{ldt}</text>'
    f22 = r["first_2022"]; svg += f'<rect x="{BX2}" y="{y + 5}" width="16" height="16" fill="{COL[f22]}"/><text x="{BX2 + 24}" y="{y + 19}" font-size="16">{f22}</text>'
lx = BX; ly = y0 + 10 * ph + 22
for p in ORDER:
    svg += f'<rect x="{lx}" y="{ly - 12}" width="14" height="14" fill="{COL[p]}"/><text x="{lx + 20}" y="{ly}" font-size="15">{p}</text>'; lx += 20 + 9 * len(p) + 22
svg += "</svg>"
sub = "Election-day voting centres by distance from the centre of Melbourne, in ten rings of roughly equal votes. The outlined party is first."
foot = "Final VEC count. Election-day voting centres only (%.0f%% of all votes). *The same centres in 2022." % (100 * day / ALL)
html = ('<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=DM+Serif+Display&family=Libre+Franklin:wght@400;500;600&family=IBM+Plex+Mono:wght@400;500&display=swap"><style>'
        + CSS + '</style></head><body><div class="top"></div><div class="wrap"><div class="eyebrow">Victoria 2026 · final count ' + ASAT + '</div>'
        + f'<h1>Ten rings around Melbourne</h1><p class="sub">{sub}</p>{svg}</div>'
        + f'<div class="foot"><span>{foot}</span><span class="brand">In The Game<b>.</b> &nbsp;inthegame.blog</span></div></body></html>')
# RINGS_DARK=1: the same card in dark mode (Pete, 30 Nov: "without GPO ... and in dark mode"), written beside the light one
# as I-rings-dark.html/.png; party colours are the site's dark-theme ones (Draw the Vote), labels inside bars go dark
DARK = os.environ.get("RINGS_DARK") == "1"
if DARK:
    for a, b in (("#fdf0e0", "#171412"), ("#1c1917", "#f3ece2"), ("#7a6f63", "#a89c8f"), ("#57504a", "#c9bfb2"), ("#d9cbb8", "#3a332d"), ("#e3d6c3", "#3a332d"),
                 (COL["Labor"], "#f07a74"), (COL["Coalition"], "#7d96f2"), (COL["Greens"], "#5cc878"), (COL["One Nation"], "#f2a14a"),
                 (COL["Independent"], "#9aa3b2"), (COL["Other"], "#7d7266"), ("fill:#fff;font-weight:600", "fill:#171412;font-weight:600")):
        html = html.replace(a, b)
    html = html.replace('<div class="top"></div>', '<div class="top" style="background:#c2410c"></div>')
hp = OUT + ("/I-rings-dark.html" if DARK else "/I-rings.html"); open(hp, "w", encoding="utf-8").write(html); png = OUT + ("/I-rings-dark.png" if DARK else "/I-rings.png")
subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=2", "--window-size=1200,675",
                "--virtual-time-budget=4000", "--screenshot=" + png, "file:///" + hp], check=True, capture_output=True)
print("wrote", png, os.path.getsize(png), "bytes; election-day votes", format(day, ","), "of", format(ALL, ","))
for o in out: print("  %2d %-18s %7s votes (%4.1f%%) %3d centres | L %4.1f C %4.1f G %4.1f ON %4.1f I %4.1f O %4.1f | first %s by %.1f | 2022 %s" % (o["ring"], ("%d-%s km" % (o["km_from"], o["km_to"] or "+")), format(o["votes"], ","), o["share_of_election_day_votes"], o["centres"], o["share_labor"], o["share_coalition"], o["share_greens"], o["share_one_nation"], o["share_independent"], o["share_other"], o["first"], o["lead_points"], o["first_2022"]))
