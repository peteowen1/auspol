"""Final three per seat for the site (Pete via ITG, 29 Nov 2026). Reads the night JSON written by the SIDE model run
(night_loop_f3.R: the live model's code with the count's three-candidate stage kept) and writes a small side file.

  python -I f3_extract.py <night json from the f3 run> <out json>

Per seat: final_three = {parties: [{party, share: {q05, q50, q95}, p_excluded, p_excluded_count} x3], p_set, runs}.
  share            percent of the three-way vote at the three-candidate stage, over the runs whose last three are these.
  p_excluded_count how often that party is the smallest of the three in the simulated COUNT (so cut next).
  p_excluded       the same question answered from the published final_twos (1 - chance of being in the final two,
                   over pairs inside this three, rescaled to sum to 1), so the card agrees with the final twos beside it.
                   The two differ where the VEC is counting a pair the simulated count thinks is the less likely one:
                   the published odds give the VEC's chosen pair extra weight (night pair calibration)."""
import json, sys, time
d = json.load(open(sys.argv[1], encoding="utf-8")); out = {}
for s in d["seats"]:
    f = s.get("final_three")
    if not f: continue
    names = [p["party"] for p in f["parties"]]
    if len(set(names)) < 3:      # two candidates of one class in the last three: the published pairs cannot be mapped
        for p in f["parties"]: p["p_excluded_count"] = p["p_excluded"]
        cs = s.get("count_stages") or {}
        f["stages"] = {k: cs.get(k) for k in ("4", "3", "2")} if cs else None; f["paths"] = cs.get("paths") if cs else None
        f["same_class_in_three"] = True; out[s["seat"]] = f; continue
    inn = {n: 0.0 for n in names}; tot = 0.0
    for t in s.get("final_twos") or []:
        if t["a"] in inn and t["b"] in inn and t["a"] != t["b"]:
            inn[t["a"]] += t["p_pair"]; inn[t["b"]] += t["p_pair"]; tot += t["p_pair"]
    for p in f["parties"]:
        p["p_excluded_count"] = p["p_excluded"]
        p["p_excluded"] = round(1 - inn[p["party"]] / tot, 4) if tot > 0 else p["p_excluded_count"]
    f["p_pairs_inside_three"] = round(tot, 4)
    cs = s.get("count_stages") or {}
    f["stages"] = {k: cs.get(k) for k in ("4", "3", "2")} if cs else None; f["paths"] = cs.get("paths") if cs else None
    top = (s.get("final_two") or {}).get("p_pair")
    f["top_final_two_p"] = top
    out[s["seat"]] = f
json.dump({"election": "vic2026", "kind": "final_three", "snapshot_stamp": d["night"]["snapshot_stamp"],
           "built_at": time.strftime("%Y-%m-%dT%H:%M:%S+1100"),
           "note": "Model estimate, not a count. From a side run of the live model's code on the same fetch; shares are of the three-way vote at the stage where three candidates remain. p_excluded agrees with the published final_twos; p_excluded_count is the simulated count before the VEC-pair weighting.",
           "seats": out}, open(sys.argv[2], "w", encoding="utf-8"))
print(f"final three: {len(out)} seats, stamp {d['night']['snapshot_stamp']}")
