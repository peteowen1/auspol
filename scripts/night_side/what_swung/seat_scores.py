"""One row per forecaster: seat calls, log loss and Brier on the seat winner, and two-candidate errors, scored on the
count so far (ITG for Pete, 1 Dec 2026: "Add another table for more metrics ... Logloss in tcp odds? And RMSE in tcp margin?").
  python -I seat_scores.py  ->  C:/night28/swung/what-swung-seat-scores-vic2026.csv
Inputs: the frozen pre-close captures docs/benchmarks/vic2026/2026-11-28/<source>-calls.csv (3:35-3:50pm polling day;
bookmaker prices made into probabilities by scripts/snapshot_benchmarks.R with oddsdata::implied_probs(..., "power"),
which removes the bookmaker's margin), BludgerTrack (bludger_score.py), and the two-candidate rows what-swung-tcp-scores.
Outcome: the live model's favourite, only in seats where it is at 95%+ (PROVISIONAL until the VEC declares).
Log loss: -ln(probability the forecaster gave the current favourite), clamped at 1e-4; Brier: (1 - that probability)^2;
both averaged over the decided seats the forecaster priced, lower is better. Calls: the forecaster's top party (ties
excluded and not counted). tcp_mae: mean absolute miss of the two-candidate share for the VEC's counted pair, points;
tcp_rmse_margin: root mean square miss of the margin (2 x share - 100), points."""
import csv, json, math, collections
D = "docs/benchmarks/vic2026/2026-11-28/"
SRC = [("ours", "In The Game"), ("aeforecasts", "AE Forecasts"), ("ges", "Global Election Sim"), ("poliwave", "Poliwave"),
       ("firstpreference", "First Preference"), ("theswingison", "The Swing Is On"), ("sportsbet", "Sportsbet"), ("tab", "TAB"), ("betfair", "Betfair")]
# OUR FINAL FORECAST RE-RUN AFTER THE FACT (Pete, 1 Dec): the published polling-day state with only the Coalition v One
# Nation flow cells rebuilt under AUSPOL_ONP_FLOW_SENATE=1 (scripts/night_side/what_swung/rerun_senate_flow.R, which
# first reproduces the published cells, seat probabilities and final-two shares exactly with the switch at 0). Scored
# the same way, listed second, beside the real row; the real row is unchanged. Primary-vote scores are unchanged by it
# (flows do not move primaries), so the primary-vote table gets no such row.
RERUN_D = "docs/benchmarks/vic2026/rerun-2026-12-01/"
RERUN = ("Ours, re-run with fixes (after the fact)", RERUN_D + "ours-rerun-calls.csv", RERUN_D + "ours-rerun-tcp-pairs.csv",
         "Re-run 1 Dec after the election with one change: Coalition v One Nation preference flows anchored on 2025 Senate "
         "ballots (AUSPOL_ONP_FLOW_SENATE). Pre-election data only; primaries and everything else as published.")
SRC.insert(1, (RERUN[1], RERUN[0]))
nt = json.load(open("C:/night28/forecast-night.json", encoding="utf-8")); stamp = nt["night"]["snapshot_stamp"]
NOW = {s["seat"]: (s["favourite"], s["favourite_prob"]) for s in nt["seats"]}
DEC = {k: v[0] for k, v in NOW.items() if v[1] >= 0.95}
rows = []
def calls_of(probs):   # district -> top class, None on a tie
    out = {}
    for d, pc in probs.items():
        top = sorted(pc.items(), key=lambda z: -z[1])
        out[d] = None if len(top) > 1 and abs(top[0][1] - top[1][1]) < 1e-9 else top[0][0]
    return out
for key, name in SRC:
    R = list(csv.DictReader(open(key if key.endswith(".csv") else D + key + "-calls.csv", encoding="utf-8")))
    probs = collections.defaultdict(dict); has_p = all(r["prob"] not in ("", "NA") for r in R)
    for r in R:
        probs[r["district"]][r["call_class"]] = float(r["prob"]) if has_p else 1.0
    calls = calls_of(probs) if has_p else {r["district"]: r["call_class"] for r in R}
    cs = [d for d in DEC if d in calls and calls[d] is not None]
    row = dict(model=name, calls_right=sum(1 for d in cs if calls[d] == DEC[d]), calls_n=len(cs), log_loss=None, brier=None, prob_n=None,
               tcp_mae=None, tcp_rmse_margin=None, tcp_n=None, note=RERUN[3] if name == RERUN[0] else "")
    if has_p:
        ps = [probs[d].get(DEC[d], 0.0) for d in DEC if d in probs]
        row.update(log_loss=round(sum(-math.log(max(p, 1e-4)) for p in ps) / len(ps), 4), brier=round(sum((1 - p) ** 2 for p in ps) / len(ps), 4), prob_n=len(ps))
    rows.append(row)
bl = list(csv.DictReader(open("C:/night28/swung/what-swung-seat-calls-vic2026.csv", encoding="utf-8")))
bc = {r["district"]: r["bludger_call"] for r in bl}
rows.insert(2, dict(model="BludgerTrack (Poll Bludger)", calls_right=sum(1 for d in DEC if bc.get(d) == DEC[d]), calls_n=sum(1 for d in DEC if d in bc),
                    log_loss=None, brier=None, prob_n=None, tcp_mae=None, tcp_rmse_margin=None, tcp_n=None, note=""))
tc = list(csv.DictReader(open("C:/night28/swung/what-swung-tcp-scores-vic2026.csv", encoding="utf-8")))
tc = [r for r in tc if r["ours_share_first"] not in ("", "None")]
# the re-run's share for the same counted pair, from the first-named class's point of view (as bludger_score.py does
# for ours: the final-two pair's a_tcp q50, flipped when the pair's leader is the second-named class)
nk = lambda s: "".join(c for c in s.lower() if c.isalpha())
rp = {}
for r in csv.DictReader(open(RERUN[2], encoding="utf-8")):
    if r["a_tcp_q50"] not in ("", "NA"):
        rp[(nk(r["seat"]), tuple(sorted([r["a"], r["b"]])))] = (r["a"], float(r["a_tcp_q50"]))
for r in tc:
    a, b = r["pair"].split(" v ")
    z = rp.get((nk(r["district"]), (a, b)))
    r["rerun_share_first"] = None if z is None else (z[1] if z[0] == a else 100 - z[1])
miss = [r["district"] for r in tc if r["rerun_share_first"] is None]
if miss: print("SS2! re-run gives no final-two share for the counted pair in %d of %d seats ours scores: %s" % (len(miss), len(tc), ", ".join(miss)))
for name, col in (("In The Game", "ours_share_first"), (RERUN[0], "rerun_share_first"), ("BludgerTrack (Poll Bludger)", "bludger_share_first")):
    e = [float(r[col]) - float(r["count_share_first"]) for r in tc if r[col] is not None]
    for row in rows:
        if row["model"] == name:
            row.update(tcp_mae=round(sum(abs(x) for x in e) / len(e), 2), tcp_rmse_margin=round(math.sqrt(sum((2 * x) ** 2 for x in e) / len(e)), 2), tcp_n=len(e))
w = csv.DictWriter(open("C:/night28/swung/what-swung-seat-scores-vic2026.csv", "w", newline="", encoding="utf-8"), fieldnames=list(rows[0].keys())); w.writeheader(); w.writerows(rows)
print("SS1 %s fetch, %d decided seats (live favourite 95%%+)" % (stamp, len(DEC)))
for r in rows: print("  ", r)
