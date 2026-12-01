"""Run: python scripts/night_side/what_swung/booth_pair_rates.py (needs numpy, scipy; not -I).
Per excluded party flow between each counted final pair, fitted on booth two-candidate counts (free rate per party, bounded 0-1,
weighted by the booth's two-candidate votes; 90% range from 300 resamples of seats)."""
import json, collections, random
import numpy as np
from scipy.optimize import lsq_linear
d = json.load(open("C:/night28/booths-vic2026.json", encoding="utf-8"))
print("snapshot", d["snapshot_stamp"])
CL = ["ALP", "LNP", "GRN", "ONP", "IND", "OTH", "OTH_RIGHT"]
obs = collections.defaultdict(list)  # pair -> (seat, w, y, x dict)
for seat, s in d["seats"].items():
    for r in s["rows"]:
        t = r.get("tcp")
        if not t or not t.get("votes") or t["votes"] < 50 or not r.get("cands"): continue
        A, B = sorted([t["a"], t["b"]]); pa = t["a_pct"] / 100 if t["a"] == A else 1 - t["a_pct"] / 100
        v = collections.Counter()
        for c in r["cands"]: v[c["cls"]] += c["votes"]
        tot = sum(v.values())
        if tot <= 0 or A not in CL or B not in CL: continue
        sh = {k: v[k] / tot for k in v}
        obs[(A, B)].append((seat, t["votes"], pa - sh.get(A, 0), {k: sh[k] for k in sh if k not in (A, B)}))
def fit(rows, xs):
    X = np.array([[r[3].get(k, 0) for k in xs] for r in rows]); y = np.array([r[2] for r in rows]); w = np.sqrt(np.array([r[1] for r in rows], float))
    return lsq_linear(X * w[:, None], y * w, bounds=(0, 1)).x
random.seed(1)
for (A, B), rows in sorted(obs.items(), key=lambda kv: -len(kv[1])):
    seats = sorted({r[0] for r in rows})
    tw = sum(r[1] for r in rows)
    xs = [k for k in CL if k not in (A, B) and sum(r[3].get(k, 0) * r[1] for r in rows) / tw > 0.01]
    if len(seats) < 2: continue
    est = fit(rows, xs)
    by = collections.defaultdict(list)
    for r in rows: by[r[0]].append(r)
    bs = []
    for _ in range(300):
        rr = [r for s in random.choices(seats, k=len(seats)) for r in by[s]]
        bs.append(fit(rr, xs))
    bs = np.array(bs)
    print(f"\n{A} v {B}: {len(seats)} seats, {len(rows)} booths/vote types, {tw:,} two-candidate votes. Share of each party's votes reaching {A}:")
    for i, k in enumerate(xs):
        mean_sh = sum(r[3].get(k, 0) * r[1] for r in rows) / tw
        print(f"   {k:10s} {100*est[i]:5.1f}%  (90% {100*np.percentile(bs[:,i],5):5.1f}-{100*np.percentile(bs[:,i],95):5.1f})  avg share of vote there {100*mean_sh:4.1f}%")
