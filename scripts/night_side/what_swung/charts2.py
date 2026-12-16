"""Second batch of share cards (Victoria 2026): F preference flows, G safest seats that changed hands, H booth map of
One Nation's vote. python -I charts2.py <out dir>. Same style and rules as charts.py."""
import csv, json, sys, os, re, math

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
out = sys.argv[1] if len(sys.argv) > 1 else "C:/night28/charts"
sys.argv = [sys.argv[0], out]
import charts as K   # reuses page(), COL, PROV (and rewrites the first five, harmlessly)

S = K.S
f = float
lk = lambda x: re.sub("[^a-z]", "", x.lower())

# F. preference flows: seats where the VEC counted the Coalition against One Nation
T = json.load(open("C:/night28/tcpcheck/tcp-seat-totals.json", encoding="utf-8"))
R = {lk(s["seat"]): s for s in json.load(open("C:/night28/raw-vic2026.json", encoding="utf-8"))["seats"]}
rows = []
for seat, c in T["seats"].items():
    cc = {x["party_class"]: x for x in c}
    tot = sum(x["votes"] for x in c)
    if set(cc) != {"LNP", "ONP"} or tot < 2000:
        continue
    fp = {}
    for p in R[lk(seat)]["primary"]:
        fp[p["party_class"]] = fp.get(p["party_class"], 0) + p["pct"]
    rest = 100 - fp.get("LNP", 0) - fp.get("ONP", 0)
    rows.append((100 * (cc["LNP"]["pct"] - fp.get("LNP", 0)) / rest, seat, tot))
rows.sort()
mean = sum(r[0] * r[2] for r in rows) / sum(r[2] for r in rows)
W, H, x0 = 1088, 420, 200
xs = lambda v: x0 + (v - 40) / (100 - 40) * (W - x0 - 60)
rh = (H - 70) / len(rows)
svg = f'<svg width="{W}" height="{H}">'
for g in (40, 50, 60, 70, 80, 90, 100):
    svg += f'<line x1="{xs(g)}" x2="{xs(g)}" y1="34" y2="{H - 30}" stroke="{"#1c1917" if g == 50 else "#e3d6c3"}" stroke-width="{2 if g == 50 else 1}"/><text x="{xs(g)}" y="{H - 10}" text-anchor="middle" class="mono mut" font-size="13">{g}%</text>'
svg += f'<text x="{xs(50)}" y="22" text-anchor="middle" font-size="15" font-weight="600">even split</text>'
svg += f'<line x1="{xs(mean)}" x2="{xs(mean)}" y1="34" y2="{H - 30}" stroke="#2146c7" stroke-width="2" stroke-dasharray="5 4"/><text x="{xs(mean)}" y="22" text-anchor="middle" font-size="15" font-weight="600">what happened: {mean:.0f}%</text>'
for i, (v, seat, tot) in enumerate(rows):
    y = 44 + i * rh + rh / 2
    svg += f'<text x="{x0 - 14}" y="{y + 5}" text-anchor="end" font-size="15">{seat}</text><line x1="{xs(50)}" x2="{xs(v)}" y1="{y}" y2="{y}" stroke="#bdb0a0" stroke-width="2"/>'
    svg += f'<circle cx="{xs(v)}" cy="{y}" r="8" fill="#2146c7" stroke="#fdf0e0" stroke-width="2"/><text x="{(xs(v) - 14) if abs(v - mean) < 3 and v < mean else (xs(v) + 14)}" y="{y + 5}" text-anchor="{"end" if abs(v - mean) < 3 and v < mean else "start"}" class="mono" font-size="14">{v:.0f}%</text>'
svg += "</svg>"
K.page("F-preference-flows", "Four in five preferences went against One Nation",
       f"Share of all other candidates’ votes (mostly Labor and Greens) that flowed to the Coalition ahead of One Nation, in the {len(rows)} seats with a count of those two.", svg,
       "Provisional: VEC two-candidate counts as at " + K.ASAT + ".")
print("F:", len(rows), "seats, mean", round(mean, 1), "min", round(rows[0][0], 1), rows[0][1], "max", round(rows[-1][0], 1), rows[-1][1])

def pc(p_):   # a chance is never printed as 100% or 0% (Pete, election night)
    return "over 99%" if p_ > 0.99 else "under 1%" if p_ < 0.01 else "%.0f%%" % (100 * p_)


# G. safest seats that changed hands
ch = sorted([s for s in S if s["changed_hands"] == "TRUE"], key=lambda s: -f(s["tcp_winner_pct_2022"]))[:10]
NAME = {"ALP": "Labor", "LNP": "Coalition", "GRN": "Greens", "ONP": "One Nation", "IND": "Independent"}
W, H, x0 = 1088, 420, 190
xs = lambda v: x0 + (v - 50) / 20 * (W - x0 - 330)
rh = (H - 50) / len(ch)
svg = f'<svg width="{W}" height="{H}">'
for g in (50, 55, 60, 65, 70):
    svg += f'<line x1="{xs(g)}" x2="{xs(g)}" y1="26" y2="{H - 26}" stroke="{"#1c1917" if g == 50 else "#e3d6c3"}" stroke-width="{2 if g == 50 else 1}"/><text x="{xs(g)}" y="{H - 6}" text-anchor="middle" class="mono mut" font-size="13">{g}%</text>'
svg += f'<text x="{xs(60)}" y="14" text-anchor="middle" class="mono mut" font-size="13">share of the final two-candidate vote in 2022</text><text x="{xs(70) + 28}" y="14" class="mono mut" font-size="13">{"won in 2026" if K._IS_FINAL else "ahead now"}</text>'
for i, s in enumerate(ch):
    y = 30 + i * rh + rh / 2
    v = f(s["tcp_winner_pct_2022"])
    svg += f'<text x="{x0 - 14}" y="{y + 5}" text-anchor="end" font-size="16" font-weight="600">{s["district"]}</text>'
    svg += f'<rect x="{xs(50)}" y="{y - 11}" width="{xs(v) - xs(50)}" height="22" fill="{K.COL[NAME[s["winner_2022"]]]}" rx="3"/><text x="{xs(v) + 8}" y="{y + 5}" class="mono" font-size="15">{v:.1f}</text>'
    nw = NAME[s["model_favourite"]]
    svg += f'<circle cx="{xs(70) + 36}" cy="{y}" r="9" fill="{K.COL[nw]}"/><text x="{xs(70) + 54}" y="{y + 5}" font-size="15">{nw} <tspan class="mono mut">{"final result" if K._IS_FINAL else pc(f(s["model_favourite_prob"])) + " chance"}</tspan></text>'
svg += "</svg>"
K.page("G-safest-seats-lost", "No seat was safe", "The ten safest seats that changed hands, by how comfortably they were won in 2022. All ten were Labor’s.", svg,
       ("Final VEC preference distributions across all 88 districts." if K._IS_FINAL else "Provisional: “ahead now” and the chance are our model’s, on " + K.VOTES + " votes counted."))
print("G:", [(s["district"], s["winner_2022"], s["tcp_winner_pct_2022"], s["model_favourite"]) for s in ch])

# H. booth map: One Nation's vote, statewide with a Melbourne inset
B = [b for b in csv.DictReader(open("C:/night28/swung/what-swung-booths-vic2026.csv", encoding="utf-8")) if b["booth_type"] == "ordinary" and b["lat"] and f(b["votes_2026"]) >= 100]
RAMP = ["#fde3c4", "#f9c586", "#f3a24a", "#e07b12", "#a8520a", "#6b3206"]   # one hue, light to dark
def col(v):
    return RAMP[min(5, int(v // 10))]
def proj(lat, lon, box, x, y, w, h):
    lo0, lo1, la0, la1 = box
    k = math.cos(math.radians((la0 + la1) / 2))
    sx = w / ((lo1 - lo0) * k); sy = h / (la1 - la0); sc_ = min(sx, sy)
    return x + (lon - lo0) * k * sc_, y + (la1 - lat) * sc_
W, H = 1088, 430
svg = f'<svg width="{W}" height="{H}">'
vic = (140.9, 150.0, -39.2, -33.95); mel = (144.55, 145.55, -38.2, -37.5)
svg += f'<text x="0" y="16" font-size="17" font-weight="600">Victoria</text><text x="700" y="16" font-size="17" font-weight="600">Melbourne</text>'
# district outlines, thinned, so the shape of the state reads (boundaries from the saved district file)
G_ = json.load(open("external/reference/benchmarks/vic2026/2026-11-28/ges/victoria-districts.geojson", encoding="utf-8"))
def rings():
    for ft in G_["features"]:
        geo = ft["geometry"]
        for poly in (geo["coordinates"] if geo["type"] == "MultiPolygon" else [geo["coordinates"]]):
            yield poly[0]
def path(box, x, y, w, h, step):
    d = []
    for r in rings():
        pts = r[::step] if len(r) > 4 * step else r
        d.append("M" + "L".join("%.1f,%.1f" % proj(la, lo, box, x, y, w, h) for lo, la in pts) + "Z")
    return "".join(d)
svg += f'<path d="{path(vic, 0, 26, 660, 400, 14)}" fill="none" stroke="#d9cbb8" stroke-width="0.7"/>'
svg += f'<clipPath id="mc"><rect x="700" y="26" width="388" height="330"/></clipPath><path clip-path="url(#mc)" d="{path(mel, 700, 26, 388, 330, 5)}" fill="none" stroke="#d9cbb8" stroke-width="0.8"/>'
for b in sorted(B, key=lambda b: f(b["fp_onp_2026"])):
    la, lo, v = f(b["lat"]), f(b["lon"]), f(b["fp_onp_2026"])
    r = max(2.2, min(6.5, math.sqrt(f(b["votes_2026"])) / 9))
    px, py = proj(la, lo, vic, 0, 26, 660, 400)
    svg += f'<circle cx="{px:.1f}" cy="{py:.1f}" r="{r * 0.8:.1f}" fill="{col(v)}" stroke="#fdf0e0" stroke-width="0.6"/>'
    if mel[0] <= lo <= mel[1] and mel[2] <= la <= mel[3]:
        px, py = proj(la, lo, mel, 700, 26, 388, 330)
        svg += f'<circle cx="{px:.1f}" cy="{py:.1f}" r="{r:.1f}" fill="{col(v)}" stroke="#fdf0e0" stroke-width="0.6"/>'
mx0, my0 = proj(mel[3], mel[0], vic, 0, 26, 660, 400); mx1, my1 = proj(mel[2], mel[1], vic, 0, 26, 660, 400)
svg += f'<rect x="{mx0:.1f}" y="{my0:.1f}" width="{mx1 - mx0:.1f}" height="{my1 - my0:.1f}" fill="none" stroke="#1c1917" stroke-width="1.5"/>'
lx, ly = 700, 392
svg += f'<text x="{lx}" y="{ly - 10}" class="mono mut" font-size="13">One Nation’s vote at each voting centre</text>'
for i, lab in enumerate(("0-10%", "10-20", "20-30", "30-40", "40-50", "50%+")):
    svg += f'<rect x="{lx + i * 62}" y="{ly}" width="60" height="14" fill="{RAMP[i]}"/><text x="{lx + i * 62 + 30}" y="{ly + 30}" text-anchor="middle" class="mono mut" font-size="12">{lab}</text>'
svg += "</svg>"
K.page("H-onp-booth-map", "Where One Nation’s vote was", f"Each dot is one of {len(B):,} voting centres with 100 or more votes counted, sized by votes. One Nation stood in 4 seats in 2022 and all 88 this time.", svg,
       ("Final VEC count: votes counted on election day at voting centres; early and postal votes are not on the map." if K._IS_FINAL else "Provisional: votes counted on the day at voting centres; early and postal votes are not on the map."))
print("H:", len(B), "booths; in Melbourne box", sum(1 for b in B if mel[0] <= f(b["lon"]) <= mel[1] and mel[2] <= f(b["lat"]) <= mel[3]))
