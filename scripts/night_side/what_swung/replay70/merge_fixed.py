"""The "fixed flow" timeline for ITG's video (Pete, 29 Nov 2026: "one with our forecast but with the fixed ONP flow").
  python -I scripts/night_side/what_swung/replay70/merge_fixed.py  ->  C:/night28/videos/vic2026-timeline-fixed-flow.json
Ticks up to 10:29pm on 28 Nov are RE-RUNS: the night model as it stands now, from the pre-election state with the
Coalition-versus-One-Nation flow at 70% (replay70.sh; about one fetch every 15 minutes). Ticks after 10:29pm are the
files AS PUBLISHED, taken from vic2026-timeline.json: from then the live model read the seat-level two-candidate
totals, so the flow was already measured, not assumed. Each tick says which it is in `source`."""
import json, glob, os, collections, time
CODE = {"ALP": "L", "LNP": "C", "GRN": "G", "ONP": "O", "IND": "I", "OTH": "X", "OTH_RIGHT": "X"}
TL = json.load(open("C:/night28/videos/vic2026-timeline.json", encoding="utf-8")); seats = TL["seats"]
iso = lambda s: "%s-%s-%sT%s:%s:%s+11:00" % (s[0:4], s[4:6], s[6:8], s[9:11], s[11:13], s[13:15])
votes_at = {t["stamp"]: t.get("raw_votes", t["votes_counted"]) for t in TL["ticks"]}
ticks = []
for f in sorted(glob.glob("C:/night28/replay70/out/*.json")):
    d = json.load(open(f, encoding="utf-8")); st = os.path.basename(f)[:-5]
    S = sorted(d["seats"], key=lambda s: s["seat"]); assert [s["seat"] for s in S] == seats, st
    fav = [s["favourite"] for s in S]; cnt = collections.Counter(fav); pr = collections.Counter()
    for s in S:
        for p in s["parties"]: pr[p["party"]] += float(p.get("primary") or 0)
    fp = {k: round(v / len(S), 2) for k, v in pr.items()}
    ticks.append(dict(at=iso(st), stamp=st, source="rerun", votes_counted=votes_at.get(st), fixed_leaders="".join(CODE.get(x, "X") for x in fav), fixed_chance=[round(float(s["favourite_prob"]), 2) for s in S],
                      fixed_ahead={k: cnt.get(k, 0) for k in ("LNP", "ALP", "GRN", "ONP", "IND")}, fixed_expected={k: round(float(v["expected"]), 1) for k, v in d["chamber"]["parties"].items() if k in ("LNP", "ALP", "GRN", "ONP", "IND")},
                      fixed_projected_fp=dict(LNP=fp.get("LNP", 0), ALP=fp.get("ALP", 0), GRN=fp.get("GRN", 0), ONP=fp.get("ONP", 0), OTHER=round(fp.get("IND", 0) + fp.get("OTH", 0) + fp.get("OTH_RIGHT", 0), 2))))
last_rerun = ticks[-1]["stamp"] if ticks else ""
for t in TL["ticks"]:
    if t["stamp"] > max(last_rerun, "20261128_222900"):
        ticks.append(dict(at=t["at"], stamp=t["stamp"], source="published", votes_counted=votes_at.get(t["stamp"]), fixed_leaders=t["leaders"], fixed_chance=t["chance"], fixed_ahead=t["ahead"], fixed_expected=t["expected"], fixed_projected_fp=t["projected_fp"]))
doc = dict(election="vic2026", kind="timeline_fixed_flow", built_at=time.strftime("%Y-%m-%dT%H:%M:%S+1100"), seats=seats, codes=TL["codes"], result_2022=TL["result_2022"], votes_counted_now=TL["votes_counted_now"],
           flow_used="70% of other parties' preferences to the Coalition over One Nation (Pete's pre-election call), in place of the 31 to 68% (mean 45%) the forecast carried",
           model_changes=[m for m in TL["model_changes"] if m["at"] > "2026-11-28T22:29"],
           note="What the site would have shown with the Coalition-versus-One-Nation preference flow at 70% from the start. Ticks with source 'rerun' are the night model as it stands now re-run on the VEC fetch saved at that time (about every 15 minutes to 10:29pm on 28 Nov, every 30 minutes to 3am on 29 Nov, hourly after), from the pre-election state with that one flow changed; they also carry every other fix made since (wider uncertainty, the counted-share measure, the seat-total fixes of Saturday night and Sunday), so they differ from the published file by more than the flow. The first tick is the pre-election forecast with the 70% flow and no votes. Between 7:48pm and 10:29pm on 28 Nov the re-run reads the by-booth two-candidate count frozen at 7:48pm, as the published model did. After 10:29pm it reads seat-level two-candidate totals rebuilt from the archived night file for that fetch (the pair and counted share per seat as read then; vote counts approximated, because the totals files were not archived). Any tick with source 'published' is the file as published, used only after the newest re-run.",
           ticks=ticks)
json.dump(doc, open("C:/night28/videos/vic2026-timeline-fixed-flow.json", "w", encoding="utf-8"), separators=(",", ":"))
print("FX1 ticks", len(ticks), "| rerun", sum(1 for t in ticks if t["source"] == "rerun"), "| published", sum(1 for t in ticks if t["source"] == "published"), "| bytes", os.path.getsize("C:/night28/videos/vic2026-timeline-fixed-flow.json"))
pub = {t["stamp"]: t for t in TL["ticks"]}
print("FX2 seats ahead, fixed-flow re-run against the file published at the same fetch (Coalition, Labor, Greens, One Nation, independent):")
for t in ticks:
    p = pub.get(t["stamp"]); a = t["fixed_ahead"]
    print("   %s  fixed %2d %2d %2d %2d %d   published %s" % (t["at"][11:16], a["LNP"], a["ALP"], a["GRN"], a["ONP"], a["IND"], ("%2d %2d %2d %2d %d" % (p["ahead"]["LNP"], p["ahead"]["ALP"], p["ahead"]["GRN"], p["ahead"]["ONP"], p["ahead"]["IND"])) if p else "(no file published for this fetch)"))
onp = [(t["at"][11:16], [seats[i] for i, c in enumerate(t["fixed_leaders"]) if c == "O"]) for t in ticks if t["source"] == "rerun"]
print("FX3 One Nation ahead in, by re-run tick:"); [print("   ", a, len(b), ", ".join(b[:14])) for a, b in onp]
