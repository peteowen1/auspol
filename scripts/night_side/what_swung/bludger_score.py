"""Score William Bowe's pre-election BludgerTrack seat projection (Poll Bludger, file of 26 Nov 2026 9:57pm AEDT) against the
count so far, beside our final pre-election forecast (ITG for Pete, 30 Nov 2026).
  python -I bludger_score.py  ->  C:/night28/swung/what-swung-seat-calls-vic2026.csv, what-swung-tcp-scores-vic2026.csv
(a) Seat calls: each model's leading party against the live model's current favourite (provisional; "decided" = 95%+).
(b) Two-candidate share: each model's pre-election share for the pair the VEC is counting, against the VEC's count
    (tcp-seat-totals.json), on seats where both models give that pair. BludgerTrack models Labor, Coalition and One Nation
    only, so seats counting the Greens or an independent are outside it."""
import csv, json, re, collections
B = "external/reference/benchmarks/vic2026/2026-11-26/bludgertrack/map.xml"
x = open(B, encoding="utf-8", errors="replace").read()
CL = {"ALP": "ALP", "LIB": "LNP", "NAT": "LNP", "LNC": "LNP", "LNP": "LNP", "ON": "ONP", "ONP": "ONP", "GRN": "GRN", "IND": "IND"}
bt = {}
for m in re.finditer(r'<Seat\b([^>]*)>(.*?)</Seat>', x, re.S):
    a = dict(re.findall(r'(\w+)="([^"]*)"', m.group(1))); body = dict(re.findall(r"<(\w+)>([^<]*)</\1>", m.group(2)))
    bt[a["Name"]] = dict(lead=CL.get(a["LeadParty"], a["LeadParty"]), status=a.get("LeadStatus"), **{k: float(v) for k, v in body.items()})
fz = {s["seat"]: s for s in json.load(open("C:/night28/forecast-vic2026-final.json", encoding="utf-8"))["seats"]}
nt = {s["seat"]: s for s in json.load(open("C:/night28/forecast-night.json", encoding="utf-8"))["seats"]}
tc = json.load(open("C:/night28/tcpcheck/tcp-seat-totals.json", encoding="utf-8")); TC = tc["seats"]; stamp = json.load(open("C:/night28/forecast-night.json", encoding="utf-8"))["night"]["snapshot_stamp"]
assert len(bt) == 88 and len(fz) == 88, (len(bt), len(fz))
rows = []
for seat in sorted(bt):
    now = nt[seat]; ours = fz[seat]
    rows.append(dict(district=seat, now_favourite=now["favourite"], now_prob=round(now["favourite_prob"], 3), decided=now["favourite_prob"] >= 0.95,
                     ours_call=ours["favourite"], ours_prob=round(ours["favourite_prob"], 3), bludger_call=bt[seat]["lead"], bludger_status=bt[seat]["status"]))
def hits(key, sub): return sum(1 for r in sub if r[key] == r["now_favourite"])
dec = [r for r in rows if r["decided"]]
print("SC1 seat calls against the live favourite (%s fetch): all 88 / the %d seats now at 95%%+" % (stamp, len(dec)))
for k, nm in (("ours_call", "In The Game final forecast"), ("bludger_call", "BludgerTrack")):
    print("  %-28s %2d of 88 | %2d of %d" % (nm, hits(k, rows), hits(k, dec), len(dec)))
print("  calls by party:", "ours", dict(collections.Counter(r["ours_call"] for r in rows)), "| BludgerTrack", dict(collections.Counter(r["bludger_call"] for r in rows)), "| now", dict(collections.Counter(r["now_favourite"] for r in rows)))
# (b) two-candidate share for the counted pair, from the first-named class's point of view
PK = {("ALP", "LNP"): "ALPvLNC", ("ALP", "ONP"): "ALPvON", ("LNP", "ONP"): "LNCvON"}
t_rows = []
for seat, z in TC.items():
    if seat not in bt or not isinstance(z, list) or len(z) != 2: continue
    a, b = sorted(c["party_class"] for c in z)
    if (a, b) not in PK or sum(c["votes"] for c in z) < 2000: continue
    cnt = 100 * sum(c["votes"] for c in z if c["party_class"] == a) / sum(c["votes"] for c in z)
    blu = 100 * bt[seat][PK[(a, b)]]
    our = None
    for t in fz[seat].get("final_twos") or []:
        if sorted([t["a"], t["b"]]) == [a, b] and t.get("a_tcp"):
            q = t["a_tcp"]["q50"]; our = q if t["a"] == a else 100 - q
    t_rows.append(dict(district=seat, pair="%s v %s" % (a, b), count_votes=sum(c["votes"] for c in z), count_share_first=round(cnt, 2),
                       bludger_share_first=round(blu, 2), ours_share_first=None if our is None else round(our, 2)))
both = [r for r in t_rows if r["ours_share_first"] is not None]
mae = lambda k: sum(abs(r[k] - r["count_share_first"]) for r in both) / len(both)
print("TS1 two-candidate share for the VEC's counted pair, mean absolute miss in points (lower is better), %d seats both models give that pair (%d with a count of 2,000+ votes in a Labor/Coalition/One Nation pair): ours %.2f, BludgerTrack %.2f" % (len(both), len(t_rows), mae("ours_share_first"), mae("bludger_share_first")))
for pr in sorted({r["pair"] for r in both}):
    s = [r for r in both if r["pair"] == pr]
    print("  %-10s %2d seats: ours %.2f, BludgerTrack %.2f" % (pr, len(s), sum(abs(r["ours_share_first"] - r["count_share_first"]) for r in s) / len(s), sum(abs(r["bludger_share_first"] - r["count_share_first"]) for r in s) / len(s)))
for fn, R in (("what-swung-seat-calls-vic2026.csv", rows), ("what-swung-tcp-scores-vic2026.csv", t_rows)):
    w = csv.DictWriter(open("C:/night28/swung/" + fn, "w", newline="", encoding="utf-8"), fieldnames=list(R[0].keys())); w.writeheader(); w.writerows(R)
print("wrote", len(rows), "seat calls,", len(t_rows), "two-candidate rows")
