"""Which fetches moved a seat (Pete via ITG, 29 Nov 2026: "any recent booth reports that were important").
  python -I moves_watch.py <archive dir of night JSON .gz> <booth-seen.csv> <out json>
For every pair of consecutive archived night files, each seat whose favourite changed, whose favourite's chance moved 10
points or more, or which crossed 99%, with the booths and vote types that FIRST reported in that fetch (booth-seen.csv,
written by feed_watch.R). It is per fetch, not per booth: when several booths land together the move belongs to all of
them. A move in the first file after a model change (the list below) is flagged model_change: it is a correction to
the model, not news from the count."""
import gzip, json, csv, sys, os, glob, time, re

arch, seen_csv, out = sys.argv[1], sys.argv[2], sys.argv[3]
# first night file built at or after each of these (Sydney time) carries a model change, not just new votes
MODEL_CHANGES = [("2026-11-28T18:31", "wider uncertainty on projections"), ("2026-11-28T20:22", "preference flow measured only on booths with a two-candidate count"),
                 ("2026-11-28T22:29", "preference flow read from the VEC's seat-level two-candidate totals"),
                 ("2026-11-28T23:01", "preference flow borrowed from seats with the same final pair"),
                 ("2026-11-29T02:33", "counted share measured against expected votes"),
                 ("2026-11-29T07:36", "no extra weight on the pair the VEC chose to count"),
                 ("2026-11-29T09:03", "seat-level two-candidate totals added for six seats where the VEC counts an independent"),
                 ("2026-11-30T06:47", "preferences between the Coalition and One Nation split 70/30 at every exclusion, not only between the final two"),
                 ("2026-11-30T07:03", "that split set party by party: past flows plus the shift measured in this count")]
# fetches left out altogether: the laptop slept 10:13 to 11:05am on 29 Nov, so at the 11:06 fetch the seat-level
# two-candidate totals were 65 minutes old and the model ignored them for that one cycle (NTS1!). Its odds were an
# artefact; the next fetch is compared with the last good one before the sleep.
SKIP = {"20261129_110619"}


def iso(stamp):   # 20261128_182154 -> 2026-11-28T18:21:54+1100
    return "%s-%s-%sT%s:%s:%s+1100" % (stamp[0:4], stamp[4:6], stamp[6:8], stamp[9:11], stamp[11:13], stamp[13:15])


files = sorted(glob.glob(os.path.join(arch, "*.json.gz")))
snaps = []
for f in files:
    try:
        d = json.load(gzip.open(f, "rt", encoding="utf-8"))
    except Exception:
        continue
    st = (d.get("night") or {}).get("snapshot_stamp")
    if not st or st in SKIP:
        continue
    built = os.path.basename(f)[:16].replace("T", "T").replace("-", ":", 0)
    b = os.path.basename(f)   # 2026-11-28T18-18-55+1100.json.gz
    built = b[:10] + "T" + b[11:13] + ":" + b[14:16]
    seats = {s["seat"]: (s["favourite"], float(s["favourite_prob"]), {p["party"]: float(p["win_prob"]) for p in s["parties"]}) for s in d["seats"]}
    if snaps and snaps[-1]["stamp"] == st:
        snaps[-1] = dict(stamp=st, built=built, seats=seats)   # the same fetch re-run: keep the later build
    else:
        snaps.append(dict(stamp=st, built=built, seats=seats))

seen = {}
for r in csv.DictReader(open(seen_csv, encoding="utf-8")):
    if not r["first_seen"]:
        continue
    seat, typ, booth = (r["k"].split("|") + ["", ""])[:3]
    seen.setdefault(seat, []).append((r["first_seen"], booth, typ, int(float(r["votes"] or 0))))

NAME = {"ALP": "Labor", "LNP": "Coalition", "GRN": "Greens", "ONP": "One Nation", "IND": "Independent", "OTH": "Other", "OTH_RIGHT": "Other (right)"}
moves = []
pending = list(MODEL_CHANGES)
for a, b in zip(snaps, snaps[1:]):
    change = None
    while pending and b["built"] >= pending[0][0]:
        change = pending.pop(0)[1]
    for seat, (fb, pb, wb) in b["seats"].items():
        if seat not in a["seats"]:
            continue
        fa, pa, wa = a["seats"][seat]
        before = wa.get(fb, 0.0)                      # the chance, before this fetch, of the party that is favourite after it
        flags = []
        if fa != fb:
            flags.append("favourite_changed")
        if abs(pb - before) >= 0.10:
            flags.append("moved_10_points")
        if pb >= 0.99 > before:
            flags.append("crossed_99")
        if not flags:
            continue
        arrived = [dict(booth=bo or ty, type=ty, votes=v) for (fs, bo, ty, v) in seen.get(seat, []) if a["stamp"] < fs <= b["stamp"]]
        arrived.sort(key=lambda x: -x["votes"])
        moves.append(dict(time=iso(b["stamp"]), previous_fetch=iso(a["stamp"]), seat=seat, favourite_before=fa, favourite_after=fb,
                          chance_before=round(before, 3), chance_after=round(pb, 3), flags=flags, arrived=arrived[:8], n_arrived=len(arrived),
                          votes_arrived=sum(x["votes"] for x in arrived), model_change=change,
                          summary="%s: %s %d%% to %d%%%s" % (seat, NAME.get(fb, fb), round(100 * before), round(100 * pb),
                                                              (" (was %s ahead)" % NAME.get(fa, fa)) if fa != fb else "")))
moves.sort(key=lambda m: m["time"], reverse=True)
doc = dict(election="vic2026", kind="seat_moves", built_at=time.strftime("%Y-%m-%dT%H:%M:%S+1100"), fetches=len(snaps), n_moves=len(moves),
           note="One row per seat per fetch where our model's favourite changed, the favourite's chance moved 10 points or more, or the seat crossed 99%. 'arrived' lists the booths and vote types that first reported in that fetch (up to 8, largest first; the votes are as they stand now); a move belongs to the whole fetch, not to one booth, and a move with nothing arrived came from updated counts in booths already reporting or from the two-candidate count. Where model_change is not null the move came with a change to our model, so it is a correction, not news from the count. chance_before is the chance, before the fetch, of the party that is favourite after it.",
           moves=moves)
json.dump(doc, open(out, "w", encoding="utf-8"), separators=(",", ":"))
real = [m for m in moves if not m["model_change"]]
print("fetches %d, moves %d (%d not tied to a model change); newest: %s" % (len(snaps), len(moves), len(real), "; ".join(m["summary"] + " at " + m["time"][11:16] for m in real[:4])))
