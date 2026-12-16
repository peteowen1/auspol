"""Share-card charts for 'What swung the election' (Victoria 2026), in the site's style. Pete, 29 Nov 2026.
  python -I charts.py <out dir>
Reads C:/night28/swung/what-swung-seats-vic2026.csv and what-swung-cuts-vic2026.csv; writes one 1200x675 HTML per chart
(render to PNG with headless Chrome). Text is always ink; party colour is on the marks only."""
import csv, sys, os

out = sys.argv[1] if len(sys.argv) > 1 else "C:/night28/charts"
os.makedirs(out, exist_ok=True)
S = list(csv.DictReader(open("C:/night28/swung/what-swung-seats-vic2026.csv", encoding="utf-8")))
C = list(csv.DictReader(open("C:/night28/swung/what-swung-cuts-vic2026.csv", encoding="utf-8")))
f = float
import json as _json
_meta = _json.load(open("C:/night28/swung/what-swung-seats-vic2026.json", encoding="utf-8"))
_st = _meta["counted_as_at"]                       # 20261216_110614
_h = int(_st[9:11]); _m = _st[11:13]
_MON = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][int(_st[4:6]) - 1]
ASAT = "%d:%s%s %d %s" % ((_h - 1) % 12 + 1, _m, "am" if _h < 12 else "pm", int(_st[6:8]), _MON)
VOTES = "%.2f million" % (sum(float(s_["formal_votes_2026"]) for s_ in S) / 1e6)
_fit = {r_["target"]: float(r_["r2_held_out"]) for r_ in csv.DictReader(open("C:/night28/swung/what-swung-lasso-fit-vic2026.csv", encoding="utf-8"))}
ONP_R2 = "%.0f%%" % (100 * _fit["mswing_onp"])
CSS = """html,body{margin:0}body{width:1200px;height:675px;background:#fdf0e0;color:#1c1917;font-family:"Libre Franklin",system-ui,sans-serif;position:relative;overflow:hidden}
.top{position:absolute;inset:0 0 auto 0;height:10px;background:#1c1917}.wrap{padding:40px 56px 0 56px}
.eyebrow{font-family:"IBM Plex Mono",monospace;font-size:14px;letter-spacing:.12em;text-transform:uppercase;color:#7a6f63}
h1{font-family:"DM Serif Display",Georgia,serif;font-weight:400;font-size:44px;line-height:1.08;margin:10px 0 6px}
.sub{font-size:18px;color:#57504a;margin:0 0 14px}
.foot{position:absolute;left:56px;right:56px;bottom:24px;display:flex;justify-content:space-between;font-family:"IBM Plex Mono",monospace;font-size:13px;color:#7a6f63;border-top:1px solid #d9cbb8;padding-top:11px}
.brand{font-family:"DM Serif Display",Georgia,serif;font-size:20px;color:#1c1917}.brand b{color:#c2410c;font-weight:400}
svg text{font-family:"Libre Franklin",system-ui,sans-serif;fill:#1c1917}svg .mono{font-family:"IBM Plex Mono",monospace}svg .mut{fill:#7a6f63}"""
_IS_FINAL = (_meta.get("provisional") is False)
HEAD = ('<!doctype html><html><head><meta charset="utf-8"><link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=DM+Serif+Display&family=Libre+Franklin:wght@400;500;600&family=IBM+Plex+Mono:wght@400;500&display=swap"><style>'
        + CSS + '</style></head><body><div class="top"></div><div class="wrap"><div class="eyebrow">Victoria 2026 · what swung the election · ' + ('final count ' if _IS_FINAL else 'count as at ') + ASAT + '</div>')
FOOT = '<div class="foot"><span>%s</span><span class="brand">In The Game<b>.</b> &nbsp;inthegame.blog</span></div>'
COL = {"Labor": "#d32f2f", "Coalition": "#2146c7", "One Nation": "#f08a1c", "Greens": "#1f9d3a", "Independent": "#6b7280"}
PROV = ("Final VEC count: " if _IS_FINAL else "Provisional: ") + VOTES + " votes counted. Like-for-like: the same booths in 2022 and 2026."


def page(name, title, sub, svg, foot):
    open(os.path.join(out, name + ".html"), "w", encoding="utf-8").write(HEAD + f"<h1>{title}</h1><p class=\"sub\">{sub}</p>{svg}</div>" + FOOT % foot + "</body></html>")


def sgn(v):
    return ("+" if v > 0 else "−") + f"{abs(v):.1f}"


# A. Labor fell in every seat
v = sorted((f(s["mswing_alp"]), s["district"]) for s in S)
W, H, x0, top = 1088, 410, 46, 40
bw = (W - x0) / 88
sc = (H - top - 30) / 36
svg = f'<svg width="{W}" height="{H}">'
for g in (0, -10, -20, -30):
    y = top - g * sc
    svg += f'<line x1="{x0}" x2="{W}" y1="{y}" y2="{y}" stroke="{"#1c1917" if g == 0 else "#e3d6c3"}" stroke-width="{2 if g == 0 else 1}"/><text x="{x0 - 8}" y="{y + 5}" text-anchor="end" class="mono mut" font-size="13">{g}</text>'
for i, (val, nm) in enumerate(v):
    svg += f'<rect x="{x0 + i * bw + 1}" y="{top + 1}" width="{bw - 2}" height="{-val * sc}" fill="#d32f2f" rx="2"/>'
svg += f'<text x="{x0 + bw + 6}" y="{top - v[0][0] * sc + 4}" font-size="15" font-weight="600">← {v[0][1]} {sgn(v[0][0])}</text>'
svg += f'<text x="{W - 2}" y="{top - 14}" text-anchor="end" font-size="15" font-weight="600">{v[-1][1]} {sgn(v[-1][0])} ↓</text>'
svg += f'<text x="{(x0 + W) / 2}" y="{H - 2}" text-anchor="middle" class="mono mut" font-size="13">each bar is one of the 88 seats, biggest fall on the left · points</text></svg>'
page("A-labor-every-seat", "Labor’s vote fell in all 88 seats", "Change in Labor’s first-preference vote since 2022. " + ("Not one seat went up." if all(f(s_["mswing_alp"]) < 0 for s_ in S) else "It rose in %d." % sum(1 for s_ in S if f(s_["mswing_alp"]) >= 0)) + " In %d, it fell by 15 points or more." % sum(1 for s_ in S if f(s_["mswing_alp"]) <= -15), svg, PROV)

# B. by seat type
ty = ["Inner Melbourne", "Outer Melbourne", "Regional city or town", "Rural"]
R = {c["group"]: c for c in C if c["cut"] == "Seat type"}
svg = '<svg width="1088" height="420">'
pw = 1088 / 4
for k, t in enumerate(ty):
    r = R[t]
    xx = k * pw
    svg += f'<text x="{xx + 8}" y="24" font-size="21" font-weight="600">{t}</text><text x="{xx + 8}" y="46" class="mono mut" font-size="13">{r["n_seats"]} seats</text>'
    zero = xx + pw * 0.38
    s2 = (pw * 0.34) / 36
    svg += f'<line x1="{zero}" x2="{zero}" y1="62" y2="400" stroke="#1c1917" stroke-width="2"/>'
    for j, (p, key) in enumerate((("Labor", "mswing_alp"), ("Coalition", "mswing_lnp"), ("One Nation", "mswing_onp"), ("Greens", "mswing_grn"))):
        val = f(r[key])
        y = 74 + j * 82
        w = abs(val) * s2
        x = zero - w if val < 0 else zero
        svg += f'<text x="{xx + 8}" y="{y - 4}" font-size="14" class="mut">{p}</text><rect x="{x}" y="{y + 2}" width="{w}" height="34" fill="{COL[p]}" rx="3"/>'
        svg += f'<text x="{(zero + 8) if val < 0 else (x + w + 6)}" y="{y + 26}" text-anchor="start" class="mono" font-size="18" font-weight="500">{sgn(val)}</text>'
svg += "</svg>"
page("B-by-seat-type", "Same collapse, four different elections", "Change in first-preference vote since 2022, by type of seat. Labor fell everywhere; who gained depended on where you live. Points.", svg, PROV)

# C. One Nation v professionals
pts = [(f(s["occ_professionals"]), f(s["fp_onp_2026"]), s["district"]) for s in S]
W, H, x0 = 1088, 420, 60
y0 = H - 44
xmin, xmax = min(p[0] for p in pts) - 1, max(p[0] for p in pts) + 1
xs = lambda x: x0 + (x - xmin) / (xmax - xmin) * (W - x0 - 20)
ys = lambda y: y0 - (y / 48) * (y0 - 14)
svg = f'<svg width="{W}" height="{H}">'
for g in (0, 10, 20, 30, 40):
    svg += f'<line x1="{x0}" x2="{W - 20}" y1="{ys(g)}" y2="{ys(g)}" stroke="#e3d6c3"/><text x="{x0 - 8}" y="{ys(g) + 5}" text-anchor="end" class="mono mut" font-size="13">{g}%</text>'
for g in range(10, 50, 10):
    if xmin < g < xmax:
        svg += f'<text x="{xs(g)}" y="{y0 + 20}" text-anchor="middle" class="mono mut" font-size="13">{g}%</text>'
for x, y, n in pts:
    svg += f'<circle cx="{xs(x)}" cy="{ys(y)}" r="7" fill="#f08a1c" stroke="#fdf0e0" stroke-width="2"/>'
top_prof = max(pts)[2]
lab = {"Murray Plains": (12, 5, "start"), "Brunswick": (0, -18, "middle"), "Narracan": (12, -4, "start"), "Polwarth": (0, 24, "middle"), top_prof: (0, -14, "middle")}
for x, y, n in pts:
    if n in lab:
        dx, dy, a = lab[n]
        svg += f'<text x="{xs(x) + dx}" y="{ys(y) + dy}" text-anchor="{a}" font-size="14" font-weight="600">{n}</text>'
svg += f'<text x="{(x0 + W) / 2}" y="{H - 2}" text-anchor="middle" class="mono mut" font-size="13">share of workers who are professionals (2021 Census) →</text><text x="{x0}" y="12" class="mono mut" font-size="13">One Nation first-preference vote</text></svg>'
page("C-onp-professionals", "The fewer professionals, the more One Nation", "Each dot is a seat. Census measures explain " + ONP_R2 + " of where One Nation polled well, in seats our model had not seen.", svg,
     "Provisional: " + VOTES + " votes counted. An association across seats, not about individual voters.")

# D. polls v result
_lt = {r_["stage"]: r_ for r_ in csv.DictReader(open("C:/night28/swung/what-swung-level-trace-vic2026.csv", encoding="utf-8"))}
_pl, _us, _re = _lt["Final polls, mean of last 8"], _lt["Our seat forecasts added up"], _lt["RESULT A: 2022 + like-for-like swing"]
rows = [(nm, round(f(_pl[k]), 1), round(f(_us[k]), 1), round(f(_re[k]), 1)) for nm, k in (("Coalition", "LNP"), ("Labor", "ALP"), ("One Nation", "ONP"), ("Greens", "GRN"))]
W, H, x0 = 1088, 420, 170
xs = lambda v_: x0 + (v_ - 10) / (40 - 10) * (W - x0 - 250)
svg = f'<svg width="{W}" height="{H}">'
for g in (10, 15, 20, 25, 30, 35, 40):
    svg += f'<line x1="{xs(g)}" x2="{xs(g)}" y1="30" y2="{H - 64}" stroke="#e3d6c3"/><text x="{xs(g)}" y="20" text-anchor="middle" class="mono mut" font-size="13">{g}%</text>'
for j, (p, pl, us, re) in enumerate(rows):
    y = 72 + j * 76
    hi = max(pl, us, re)
    svg += f'<text x="0" y="{y + 7}" font-size="22" font-weight="600">{p}</text><line x1="{xs(min(pl, us, re))}" x2="{xs(hi)}" y1="{y}" y2="{y}" stroke="#bdb0a0" stroke-width="3"/>'
    svg += f'<circle cx="{xs(pl)}" cy="{y}" r="10" fill="#fdf0e0" stroke="#1c1917" stroke-width="3"/><circle cx="{xs(re)}" cy="{y}" r="12" fill="{COL[p]}" stroke="#fdf0e0" stroke-width="2"/>'
    svg += f'<rect x="{xs(us) - 6}" y="{y - 6}" width="12" height="12" fill="#7a6f63" stroke="#fdf0e0" stroke-width="2" transform="rotate(45 {xs(us)} {y})"/>'
    d = pl - re
    svg += f'<text x="{xs(40) + 22}" y="{y + 7}" class="mono" font-size="19" font-weight="500">{re:.1f}%</text><text x="{xs(40) + 96}" y="{y + 6}" class="mono mut" font-size="14">polls {abs(d):.1f} {"too high" if d > 0 else "too low"}</text>'
ly = H - 20
svg += f'<circle cx="12" cy="{ly - 5}" r="8" fill="#fdf0e0" stroke="#1c1917" stroke-width="3"/><text x="28" y="{ly}" font-size="15">final polls (average of the last 8)</text>'
svg += f'<rect x="298" y="{ly - 12}" width="13" height="13" fill="#7a6f63" transform="rotate(45 304.5 {ly - 5.5})"/><text x="322" y="{ly}" font-size="15">our forecast</text>'
svg += f'<circle cx="444" cy="{ly - 5}" r="9" fill="#1c1917"/><text x="460" y="{ly}" font-size="15">{"final result (in party colour)" if _IS_FINAL else "the count so far (in party colour)"}</text></svg>'
page("D-polls-v-result", "Every final poll had Labor too high", "Statewide first-preference vote. All eight final polls overstated Labor and understated the Coalition. Our forecast then added a little more of the same.", svg,
     ("Final VEC count: " if _IS_FINAL else "Provisional: ") + "the result is the 2022 vote plus the like-for-like swing on " + VOTES + " votes counted.")

# E. seats then and now
import collections as _c
_NM = {"ALP": "Labor", "LNP": "Coalition", "GRN": "Greens", "ONP": "One Nation", "IND": "Independent"}
then = [(_NM[k], v) for k, v in _c.Counter(s_["winner_2022"] for s_ in S).most_common()]
now = [(_NM[k], v) for k, v in _c.Counter(s_["model_favourite"] for s_ in S).most_common()]
_lab_then = dict(then)["Labor"]; _lab_now = dict(now).get("Labor", 0); _grn_now = dict(now).get("Greens", 0)
W = 1088
svg = f'<svg width="{W}" height="410">'
svg += f'<text x="{W / 2 + 8}" y="16" class="mono mut" font-size="13">45 seats for a majority</text>'
for j, (lab_, arr) in enumerate((("Won in 2022", then), ("Won in 2026" if _IS_FINAL else "Ahead now", now))):
    y = 58 + j * 176
    x = 0
    svg += f'<text x="0" y="{y - 12}" font-size="22" font-weight="600">{lab_}</text>'
    for p, nn in arr:
        w = nn / 88 * W
        svg += f'<rect x="{x + 1}" y="{y}" width="{w - 2}" height="84" fill="{COL[p]}" rx="4"/>'
        if nn >= 4:
            edge = x + w > W - 60 and nn < 10
            svg += f'<text x="{(x + w) if edge else (x + w / 2)}" y="{y + 110}" text-anchor="{"end" if edge else "middle"}" font-size="17">{p} <tspan class="mono" font-weight="600">{nn}</tspan></text>'
        elif p == "One Nation":
            svg += f'<text x="{x + w / 2 - 6}" y="{y + 134}" text-anchor="end" font-size="15">{p} <tspan class="mono" font-weight="600">{nn}</tspan></text><line x1="{x + w / 2}" x2="{x + w / 2}" y1="{y + 88}" y2="{y + 128}" stroke="#7a6f63"/>'
        else:
            svg += f'<text x="{W}" y="{y + 162}" text-anchor="end" font-size="15">{p} <tspan class="mono" font-weight="600">{nn}</tspan></text><line x1="{x + w / 2}" x2="{x + w / 2}" y1="{y + 88}" y2="{y + 146}" stroke="#7a6f63"/>'
        x += w
    svg += f'<line x1="{W / 2}" x2="{W / 2}" y1="{y - 8}" y2="{y + 92}" stroke="#1c1917" stroke-width="2" stroke-dasharray="4 4"/>'
svg += "</svg>"
page("E-seats-then-now", "From %d seats to %d" % (_lab_then, _lab_now), ("Lower-house seats. Labor governed with %d. It finished with %d; the Greens won %d." if _IS_FINAL else "Lower-house seats. Labor governed with %d. It is now ahead in %d; the Greens are ahead in %d.") % (_lab_then, _lab_now, _grn_now), svg,
     ("Final VEC results across all 88 districts (" + VOTES + " matched votes)." if _IS_FINAL else "Provisional: “ahead now” is our model’s favourite in each seat on " + VOTES + " votes; several are close."))
print("written 5 charts to", out)
