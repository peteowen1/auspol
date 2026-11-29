"""Bring the kit page's dated lines, scoreboard and chart tweets into line with the current what-swung files.
  python -I kit_refresh.py <kit html>
One-off replacements for the 12:18pm 29 Nov refresh sit in EDITS; the header, scoreboard and scores tweet are rebuilt
from the files every run."""
import csv, json, re, sys
p = sys.argv[1]; s = open(p, encoding="utf-8").read(); f = float
S = list(csv.DictReader(open("C:/night28/swung/what-swung-seats-vic2026.csv", encoding="utf-8")))
meta = json.load(open("C:/night28/swung/what-swung-seats-vic2026.json", encoding="utf-8")); st = meta["counted_as_at"]
h = int(st[9:11]); asat = "%d:%s%s" % ((h - 1) % 12 + 1, st[11:13], "am" if h < 12 else "pm")
v = sum(int(f(x["formal_votes_2026"])) for x in S); e = sum(int(f(x["enrolment"])) for x in S)
s, n1 = re.subn(r"count as at [0-9:]+[ap]m Sun 29 Nov", "count as at %s Sun 29 Nov" % asat, s)
s, n2 = re.subn(r"[0-9,]{9} votes counted, [0-9.]+% of enrolment", "{:,} votes counted, {:.1f}% of enrolment".format(v, 100 * v / e), s)
assert n1 == 1 and n2 == 1, (n1, n2)
P = list(csv.DictReader(open("C:/night28/swung/what-swung-primary-scores-vic2026.csv", encoding="utf-8")))
nm = {"Ours (final forecast)": "Ours, final forecast"}
rows = "\n".join('      <tr><td>%s</td><td class="num">%.2f</td><td class="num">%.2f</td><td class="num">%s</td><td class="num">%s</td><td class="num">%s</td><td class="num">%s</td><td class="num">%s</td><td class="num">%s</td></tr>' % (nm.get(r["model"], r["model"]), f(r["weighted_rmse"]), f(r["plain_rmse"]), r["lean_alp"], r["lean_lnp"], r["abs_alp"], r["abs_lnp"], r["abs_grn"], r["abs_onp"]) for r in P)
i = s.index('<table id="sc">'); a = s.index("<tbody>", i) + 7; b = s.index("</tbody>", a); s = s[:a] + "\n" + rows + "\n    " + s[b:]
sc = {r["model"]: f(r["weighted_rmse"]) for r in P}
old = re.search(r"Typical miss on a party's vote in a seat: ours [^<]*?us most of all\.", s).group(0)
s = s.replace(old, "Typical miss on a party's vote in a seat: ours %.1f points, AE Forecasts %.1f, YouGov %.1f, First Preference %.1f, Poliwave %.1f, The Swing Is On %.1f. All six had Labor too high, us most of all." % (sc["Ours (final forecast)"], sc["AE Forecasts"], sc["YouGov megapoll"], sc["First Preference"], sc["Poliwave"], sc["The Swing Is On"]))
EDITS = [
 ("where it only had 6% to lose.", "where it only had 6.5% to lose."),
 ("Count so far: Labor 18.1, Coalition 35.1.", "Count so far: Labor 18.1, Coalition 35.3."),
 ("This morning it is ahead in 7.", "It is now ahead in 7."),
 ("One Nation's vote at 1,701 Victorian voting centres.", "One Nation's vote at 1,714 Victorian voting centres."),
 ("Oakleigh (52%) and Essendon (55%) on the chart are close to coin flips.", "Oakleigh (51%) on the chart is a coin flip; Essendon is 75% and Ivanhoe 79%."),
 ("<div class=\"file\">${c[0]}</div></div>`;", "<div class=\"row\"><a class=\"copy\" style=\"text-decoration:none\" href=\"${c[0]}\" download=\"${c[0]}\">Download image</a></div><div class=\"file\">${c[0]}</div></div>`;"),
 ("Long-press or right-click an image to save it from here.", "Use the Download image button under each chart, or right-click the image and choose Save image as."),
]
for a, b in EDITS:
    if b in s:
        continue
    assert s.count(a) == 1, (s.count(a), a[:50]); s = s.replace(a, b)
open(p, "w", encoding="utf-8").write(s)
print("kit refreshed:", asat, "{:,}".format(v), {k[:6]: v2 for k, v2 in sc.items()})
