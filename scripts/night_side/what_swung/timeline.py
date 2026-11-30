"""The count as it developed, one tick per published night file (ITG for Pete, 29 Nov 2026: "a map and bars of how the
election developed overnight ... ticks every time new data came in").
  python -I scripts/night_side/what_swung/timeline.py  ->  C:/night28/videos/vic2026-timeline.json
Source: the archive of every night file as it was published at the time (external/reference/benchmarks/vic2026-night/
own-night/auspol_night_vic2026.json/*.json.gz, one per model cycle since 6:18pm 28 Nov). Nothing is re-run: each tick
is what the site showed then, including the periods when the model itself was being corrected (listed in `model_changes`
with their times, from moves_watch.py). One tick per VEC fetch (a fetch re-published twice keeps its later file).
Per tick: when, the mean share counted, seats ahead by party, expected seats, the party ahead in each of the 88 seats
(one letter code per seat, in the order of `seats`), and the statewide first-preference shares the model was projecting.
Votes counted per tick are NOT in the night files; `votes_counted` is filled from the booth arrival record (each unit's
votes as they stand now, added at the fetch where the unit first reported), so it is approximate: it under-counts early
on (units grew after they first reported) and equals the true total at the end."""
import gzip, json, glob, os, csv, collections, time
A = "external/reference/benchmarks/vic2026-night/own-night/auspol_night_vic2026.json"
SKIP = {"20261129_110619"}   # the fetch after the laptop slept: the model ignored stale two-candidate totals for one cycle
CODE = {"ALP": "L", "LNP": "C", "GRN": "G", "ONP": "O", "IND": "I", "OTH": "X", "OTH_RIGHT": "X"}
CHANGES = [("2026-11-28T18:31", "wider uncertainty on projections"), ("2026-11-28T20:22", "preference flow measured only on booths with a two-candidate count"),
           ("2026-11-28T22:29", "preference flow read from the VEC's seat-level two-candidate totals"), ("2026-11-28T23:01", "preference flow borrowed from seats with the same final pair"),
           ("2026-11-29T02:33", "counted share measured against expected votes"), ("2026-11-29T07:36", "no extra weight on the pair the VEC chose to count"),
           ("2026-11-29T09:03", "seat-level two-candidate totals added for six seats where the VEC counts an independent"),
           ("2026-11-29T19:06", "a two-minute internet dropout: 32 seats fell back to older two-candidate data for one cycle (Oakleigh and Prahran flipped and flipped back)")]
iso = lambda s: "%s-%s-%sT%s:%s:%s+11:00" % (s[0:4], s[4:6], s[6:8], s[9:11], s[11:13], s[13:15])
seen = collections.Counter()
for r in csv.DictReader(open("C:/night28/booth-seen.csv", encoding="utf-8")):
    if r["first_seen"]: seen[r["first_seen"]] += int(float(r["votes"] or 0))
stamps_seen = sorted(seen); ticks = []; seats = None
for f in sorted(glob.glob(os.path.join(A, "*.json.gz"))):
    try: d = json.load(gzip.open(f, "rt", encoding="utf-8"))
    except Exception: continue
    st = (d.get("night") or {}).get("snapshot_stamp")
    if not st or st in SKIP: continue
    S = sorted(d["seats"], key=lambda s: s["seat"])
    if seats is None: seats = [s["seat"] for s in S]
    if [s["seat"] for s in S] != seats: continue
    fav = [s["favourite"] for s in S]; cnt = collections.Counter(fav)
    # statewide first preferences the model was projecting: plain mean of the 88 seats' projected primaries
    pr = collections.Counter()
    for s in S:
        for p in s["parties"]: pr[p["party"]] += float(p.get("primary") or 0)
    fp = {k: round(v / len(S), 2) for k, v in pr.items()}
    tick = dict(at=iso(st), stamp=st, counted_pct=d["night"].get("mean_counted_pct"), votes_counted=sum(v for k, v in seen.items() if k <= st),
                ahead={k: cnt.get(k, 0) for k in ("LNP", "ALP", "GRN", "ONP", "IND")}, expected={k: round(float(v["expected"]), 1) for k, v in d["chamber"]["parties"].items() if k in ("LNP", "ALP", "GRN", "ONP", "IND")},
                projected_fp=dict(LNP=fp.get("LNP", 0), ALP=fp.get("ALP", 0), GRN=fp.get("GRN", 0), ONP=fp.get("ONP", 0), OTHER=round(fp.get("IND", 0) + fp.get("OTH", 0) + fp.get("OTH_RIGHT", 0), 2)),
                leaders="".join(CODE.get(x, "X") for x in fav), chance=[round(float(s["favourite_prob"]), 2) for s in S])
    if ticks and ticks[-1]["stamp"] == st: ticks[-1] = tick
    else: ticks.append(tick)
raw_total = sum(s["formal_votes"] for s in json.load(open("C:/night28/raw-vic2026.json", encoding="utf-8"))["seats"])
os.makedirs("C:/night28/videos", exist_ok=True)
doc = dict(election="vic2026", kind="timeline", built_at=time.strftime("%Y-%m-%dT%H:%M:%S+1100"), seats=seats, codes={"L": "ALP", "C": "LNP", "G": "GRN", "O": "ONP", "I": "IND", "X": "OTH"},
           result_2022={"ALP": 56, "LNP": 28, "GRN": 4}, votes_counted_now=raw_total, model_changes=[dict(at=a + ":00+11:00", what=b) for a, b in CHANGES],
           note="One tick per VEC fetch, from the night file as it was PUBLISHED at that time (nothing re-run). leaders[i] is the party ahead in seats[i]; chance[i] its chance then. counted_pct is the model's mean share counted across seats; its basis changed at 2:33am on 29 Nov (from 'every unit has reported something' to 'votes against expected votes'), so it DROPS there: use votes_counted for a monotone bar. votes_counted is approximate (each unit's votes as they stand now, added when the unit first reported; votes_counted_now is the true current total). projected_fp is the model's projected statewide first preference at the time (plain mean of seats), not the raw count. Moves at the times in model_changes came with a correction to the model, not only new votes. The laptop slept 10:13 to 11:05am on 29 Nov: no ticks then.",
           ticks=ticks)
json.dump(doc, open("C:/night28/videos/vic2026-timeline.json", "w", encoding="utf-8"), separators=(",", ":"))
print("TL1 ticks", len(ticks), "| first", ticks[0]["at"], ticks[0]["ahead"], "| last", ticks[-1]["at"], ticks[-1]["ahead"], "| bytes", os.path.getsize("C:/night28/videos/vic2026-timeline.json"))
print("TL2 votes_counted first/last (approx):", ticks[0]["votes_counted"], ticks[-1]["votes_counted"], "| true now", raw_total)
for i in (0, len(ticks) // 6, len(ticks) // 3, len(ticks) // 2, 2 * len(ticks) // 3, len(ticks) - 1): t = ticks[i]; print("   ", t["at"][5:16], t["counted_pct"], t["votes_counted"], t["ahead"], t["projected_fp"])
gaps = sorted(((ticks[i + 1]["stamp"], ticks[i]["stamp"]) for i in range(len(ticks) - 1)), key=lambda p: -(int(p[0][9:11]) * 60 + int(p[0][11:13]) + (1440 if p[0][:8] > p[1][:8] else 0) - int(p[1][9:11]) * 60 - int(p[1][11:13])))[:3]
print("TL3 longest gaps between ticks:", gaps)
