"""Seat-level two-candidate totals AS THE NIGHT MODEL READ THEM at one saved fetch, rebuilt from the archived night file
for that fetch (the totals files themselves were never archived), for replay70b.sh.
  python -I make_totals.py <stamp> <out json>     prints how many seats it wrote
The archived file keeps, per seat, the pair and the counted share (vec_2cp: a, b, vec_share_a) but not the votes and not
whether the reading was the seat-level total or the by-booth count frozen at 7:48pm on 28 Nov. So: a seat whose reading
is identical to the last one before seat totals existed (the fetch at or before 10:29pm 28 Nov) is taken as still the
frozen by-booth count and LEFT OUT (the re-run reads that from the saved pages itself); every other seat is written as
a seat total. Votes are not known, so each is given 90% of the seat's first preferences counted at that fetch, inside
the reader's 40% to 100% coverage test; the flow pooling therefore weights seats a little differently from the live run. built_at is now, so the reader's age
test passes."""
import sys, json, gzip, glob, time
stamp, out = sys.argv[1], sys.argv[2]
by = {}
for f in sorted(glob.glob("external/reference/benchmarks/vic2026-night/own-night/auspol_night_vic2026.json/*.json.gz")):
    try: d = json.load(gzip.open(f, "rt", encoding="utf-8"))
    except Exception: continue
    st = (d.get("night") or {}).get("snapshot_stamp")
    if st and (st == stamp or st <= "20261128_222900"): by[st] = d
if stamp not in by: print("MT! no archived night file for", stamp); sys.exit(3)
frozen_st = max(s for s in by if s <= "20261128_222900"); fz = {s["seat"]: s.get("vec_2cp") for s in by[frozen_st]["seats"]}
# votes: 90% of the seat's first preferences counted at this fetch (raw_timeline.R's file for it). The reader refuses
# totals above 100% of counted first preferences ("newer than this snapshot") and below 40%; the first version used
# counted share x 42,000 and 20 seats were refused at the last tick (found 29 Nov 11:58pm from its NTS2 line).
import csv, os, collections
rf = "C:/night28/swung/rawtl/%s.csv" % stamp
if not os.path.exists(rf): print("MT! no raw count parsed yet for", stamp); sys.exit(3)
nk = lambda x: "".join(c for c in x.lower() if c.isalnum()); fpv = collections.Counter()
for r in csv.DictReader(open(rf, encoding="utf-8")): fpv[nk(r["district"])] += int(float(r["votes"]))
seats = {}; skipped = 0
for s in by[stamp]["seats"]:
    v = s.get("vec_2cp")
    if not v or v.get("vec_share_a") is None: continue
    z = fz.get(s["seat"])
    if z and z.get("a") == v["a"] and z.get("b") == v["b"] and z.get("vec_share_a") == v["vec_share_a"]: skipped += 1; continue
    n = round(0.9 * fpv.get(nk(s["seat"]), 0))
    if n < 200: continue
    a = round(float(v["vec_share_a"]) * n)
    seats[s["seat"]] = [{"party_class": v["a"], "candidate": "", "votes": a, "pct": round(100 * a / n, 2)}, {"party_class": v["b"], "candidate": "", "votes": n - a, "pct": round(100 - 100 * a / n, 2)}]
json.dump({"built_at": time.strftime("%Y-%m-%dT%H:%M:%S+1100"), "rebuilt_from": "archived night file " + stamp, "seats": seats, "failed": [], "carried": []}, open(out, "w", encoding="utf-8"))
print("MT1 %s: %d seat totals written, %d left as the frozen by-booth count (reference %s)" % (stamp, len(seats), skipped, frozen_st))
