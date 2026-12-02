"""Election-night guard (28 Nov 2026, 8:40pm): compare the model's projected two-candidate share in each seat with the
VEC's own seat-level two-candidate count, read from each district result page. This is the check that would have caught
tonight's preference-flow bug at 7pm. One polite pass over the 88 district pages (one at a time, 0.4 s apart), saved raw.

  python -I check_tcp.py <night json> <out dir>

Prints seats where the counted leader differs from the model's leader, and where the gap is large, and writes
<out dir>/tcp-seat-totals.json (seat -> candidates, votes, pct) for the site."""
import json, re, sys, os, time, subprocess, html

night = json.load(open(sys.argv[1], encoding="utf-8")); out = sys.argv[2]; os.makedirs(os.path.join(out, "district-pages"), exist_ok=True)
UA = "auspol election-night reader (personal, non-commercial)"
B = "https://www.vec.vic.gov.au/results/2026-results/district-election-page/results-by-district/"
lk = lambda x: re.sub("[^a-z]", "", x.lower())
import csv
CANDS = {}   # seat key -> VEC candidate list rows (name, party), for the three-candidate table
for _r in csv.DictReader(open("external/reference/vec/2026/vec-candidates-2026.csv", encoding="utf-8")):
    CANDS.setdefault(lk(_r["district"]), []).append({"name": _r["name"], "party": _r["registered_name"]})
THREE = {}
def cls(p):
    p = p.upper()
    return ("ALP" if "LABOR PARTY" in p else "LNP" if p.strip() == "LIBERAL" or "NATIONALS" in p else "GRN" if "GREENS" in p
            else "ONP" if "ONE NATION" in p else "IND" if p.strip() == "" else "OTH")
res = {}; fails = []; status = {}   # status: table2 / table_unread / no_table / three_pending / three_counting
for s in night["seats"]:
    seat = s["seat"]; slug = seat.replace(" ", "-") + "-District-results"
    if seat == "South West Coast": slug = "South-West-Coast-District-results"
    f = os.path.join(out, "district-pages", lk(seat) + ".html")
    if os.environ.get("TCP_NO_FETCH") == "1" and os.path.exists(f): code = "200"
    else: code = subprocess.run(["curl", "-s", "-o", f, "-w", "%{http_code}", "--max-time", "40", "-A", UA, B + slug], capture_output=True, text=True).stdout
    if os.environ.get("TCP_NO_FETCH") != "1": time.sleep(0.4)
    if code != "200": fails.append((seat, code)); continue
    _raw = open(f, "rb").read()
    try: t = _raw.decode("utf-8")
    except UnicodeDecodeError: t = _raw.decode("cp1252", errors="replace")   # an accented surname (Caulfield's DOLEJ..., 30 Nov) is not always UTF-8
    status[seat] = "no_table"
    t = re.sub(r"(?s)<script.*?</script>|<style.*?</style>", "", t); t = html.unescape(re.sub(r"<[^>]+>", " ", t)); t = re.sub(r"\s+", " ", t)
    m = re.search(r"Two candidate preferred results .*?Preferred votes % preferred votes (.*?) Two candidate preferred results by voting centre", t)
    if not m:
        # a three-candidate count (30 Nov: Ivanhoe and Williamstown, "We will update this pairing with a 3-candidate-
        # preferred count once recheck begins") has no two-candidate table; pending = the page still says it will start
        if re.search(r"(?i)three.candidate.preferred|3.candidate.preferred", t):
            status[seat] = "three_pending" if re.search(r"(?i)once recheck begins", t) else "three_counting"
            # THREE-CANDIDATE COUNT (30 Nov 10pm, Pete: "we ignore entirely?"): the page's 3CP totals table, read into
            # tcp-3cp.json for the night model. Candidates matched by name to the VEC list in the order the page gives them.
            m3 = re.search(r"3CP candidate totals (.*?) First preferences ([\d,]+) ([\d,]+) ([\d,]+) Preference flows ([\d,]+) ([\d,]+) ([\d,]+) 3CP ([\d,]+) ([\d,]+) ([\d,]+)", t)
            if m3:
                seg = m3.group(1); n = [int(x.replace(",", "")) for x in m3.groups()[1:]]
                cands = sorted(((seg.find(c["name"]), c) for c in CANDS.get(lk(seat), []) if seg.find(c["name"]) >= 0), key=lambda z: z[0])
                # 2 Dec 2026: the VEC's columns need not add up. Williamstown's page from 1 Dec about 10pm had first
                # preferences plus flows short of the 3CP totals by 54, 33 and 87 votes (0.4-0.8%), and requiring an exact sum
                # dropped the seat's whole count from the model while it had Labor third by 6.4 points. The 3CP totals are the
                # count the VEC publishes, so the flow is taken as total minus first preferences (the page's own flow figure
                # is kept as flow_page) and the gap is reported; only a total below its first preferences is refused.
                fl3 = [n[6 + i] - n[i] for i in range(3)]
                ok3 = len(cands) == 3 and len({z[0] for z in cands}) == 3 and all(f >= 0 for f in fl3)   # three distinct columns
                if ok3:
                    THREE[seat] = [{"candidate": c["name"], "party": c["party"], "fp": n[i], "flow": fl3[i], "flow_page": n[3 + i], "total": n[6 + i]}
                                   for i, (_, c) in enumerate(cands)]
                    gap = [n[6 + i] - n[i] - n[3 + i] for i in range(3)]
                    if any(gap): print("TCP3~ %s: first preferences plus flows differ from the 3CP totals by %s votes; flows taken as total minus first preferences" % (seat, ", ".join("%+d" % g for g in gap)))
                else: print("TCP3! %s: three-candidate table NOT used (%d candidates matched, or a 3CP total is below its first preferences)" % (seat, len(cands)))
        continue
    status[seat] = "table_unread"
    # an independent has no party text, so the first row can start with the name: the party part is optional (29 Nov:
    # Benambra, Hawthorn, Kew, Malvern, Ovens Valley and Ringwood were missing from the totals for this reason)
    # surnames are in capitals but can carry a mixed-case prefix (McKEEMAN, MacDONALD, O'BRIEN, de BRUYN): without it
    # "McKEEMAN, Lachie" was read as party "Mc", candidate "KEEMAN" (Benambra, 29 Nov)
    SUR = r"(?:Mc|Mac|O'|D'|de |De |van |Van |von |di |Di |le |Le |la |La )?[A-ZÀ-Þ][A-ZÀ-ÞĀ-ſ�'\-]+"   # accented capitals too (Caulfield, 30 Nov)
    rows = re.findall(r"(.*?)\s*(" + SUR + r"(?: " + SUR + r")*, [A-Za-z'\- ]+?) ([\d,]+) ([\d.]+)%", " " + m.group(1))
    if len(rows) == 2:
        status[seat] = "table2"
        res[seat] = [{"party": r[0].strip(), "party_class": cls(r[0]), "candidate": r[1].strip(), "votes": int(r[2].replace(",", "")), "pct": float(r[3])} for r in rows]
# A district page that did not answer this round keeps the seat's LAST GOOD totals, marked with how many rounds they
# have been carried (at most 3, about 40 minutes), instead of dropping the seat (29 Nov 7:01pm: a two-minute internet
# dropout lost 32 of 88 pages, the file was written with 56 seats, and Oakleigh and Prahran changed favourite on the
# stale booth-level count for one cycle). A seat whose page answered WITHOUT a two-candidate table is not carried.
carried = []
try:
    _old = json.load(open(os.path.join(out, "tcp-seat-totals.json"), encoding="utf-8")).get("seats", {})
except Exception:
    _old = {}
for _seat, _code in fails:
    _e = _old.get(_seat)
    if _e and len(_e) == 2 and int(_e[0].get("carried", 0)) < 3:
        _n = int(_e[0].get("carried", 0)) + 1
        res[_seat] = [dict(x, carried=_n) for x in _e]; carried.append("%s (%d)" % (_seat, _n))
if carried: print("TCP carried from the last good read (rounds):", ", ".join(carried[:40]))
# THE COMMISSION RESETS A SEAT'S TWO-CANDIDATE COUNT when it decides the two candidates it was counting are not the
# final two: the page then shows a NEW pair with 0 votes (or no table at all) until the recount starts. 29 Nov 10:41pm:
# 19 seats went to zero at once and 3 lost their table; the night model read them as "no totals" and fell back to the
# by-booth counts frozen on election night. So each seat's last count WITH votes is kept in tcp-seat-totals.lastgood.json
# and used, marked superseded with the Commission's new pair beside it, until the new count has votes. It is the old
# pair's count: still a real measurement of how preferences flowed between those two, no longer the seat's final two.
LG = os.path.join(out, "tcp-seat-totals.lastgood.json")
try: lastgood = json.load(open(LG, encoding="utf-8"))
except Exception: lastgood = {}
superseded = []; unread = []
# The old pair is served ONLY when the page positively shows the reset: a two-candidate table read cleanly with a new
# pair on zero votes, or a three-candidate count that has not begun. A page that answered but could not be read
# (table_unread), or a three-candidate count already under way (which this reader cannot read), drops the seat and says
# so loudly: serving a frozen count as current there is worse than no seat total (review, 30 Nov 10:30am).
for _s in night["seats"]:
    _seat = _s["seat"]; _e = res.get(_seat); _st = status.get(_seat)
    if _e and len(_e) == 2 and (_e[0]["votes"] + _e[1]["votes"]) > 0 and not _e[0].get("carried"):
        lastgood[_seat] = _e                                   # a live count with votes: remember it
    elif _seat in lastgood and ((_st == "table2" and _e[0]["votes"] + _e[1]["votes"] == 0) or _st == "three_pending"):
        _new = [x.get("party_class") for x in _e] if _e else ["three-candidate count pending"]
        res[_seat] = [dict(x, superseded=True, new_pair=_new) for x in lastgood[_seat]]
        superseded.append("%s (now %s)" % (_seat, " v ".join(_new)))
    elif _st in ("table_unread", "three_counting"):
        res.pop(_seat, None); unread.append("%s (%s)" % (_seat, _st))
if superseded: print("TCP reset by the Commission, last count with votes kept:", ", ".join(superseded[:40]))
if unread: print("TCP! district page answered but its count could not be read; seat left out:", ", ".join(unread))
_tl = LG + ".tmp"
with open(_tl, "w", encoding="utf-8") as _f: json.dump(lastgood, _f)
os.replace(_tl, LG)
# written to a temporary file and moved into place, so the night model never reads half a file; "failed" names the
# district pages that did not answer this round (their seats are simply absent from "seats") (review, 29 Nov 4:40pm)
_tmp = os.path.join(out, "tcp-seat-totals.json.tmp")
with open(_tmp, "w", encoding="utf-8") as _f:
    json.dump({"built_at": time.strftime("%Y-%m-%dT%H:%M:%S+1100"), "source": "VEC district result pages, seat-level two-candidate count", "seats": res,
               "failed": [x[0] for x in fails if x[0] not in res], "carried": carried, "superseded": superseded}, _f)
for _try in range(5):   # on Windows the move fails if the night model has the file open at that instant: wait and retry
    try:
        os.replace(_tmp, os.path.join(out, "tcp-seat-totals.json")); break
    except PermissionError:
        if _try == 4: print("TCP! could not move the new totals into place (file in use); the old totals file stands")
        time.sleep(0.2)
print(f"district pages read: {len(night['seats']) - len(fails)} of {len(night['seats'])}; with a two-candidate count: {len(res)}; failed: {fails[:6]}")
rows = []
for s in night["seats"]:
    c = res.get(s["seat"])
    if not c or sum(x["votes"] for x in c) < 500: continue
    ft = s["final_two"]; lead = ft["leader"]; q = ft["leader_tcp"]["q50"]
    cc = {x["party_class"]: x for x in c}
    if lead not in cc or ft["other"] not in cc: rows.append((999, s["seat"], "DIFFERENT PAIR", lead + " v " + ft["other"], [x["party_class"] for x in c], s.get("counted_pct"))); continue
    rows.append((round(cc[lead]["pct"] - q, 1), s["seat"], lead + " v " + ft["other"], "counted %.1f" % cc[lead]["pct"], "model %.1f" % q, "votes %d" % sum(x["votes"] for x in c),
                 "fav %s %.2f" % (s["favourite"], s["favourite_prob"]), "counted %s%%" % s.get("counted_pct"),
                 "LEADER DIFFERS" if (cc[lead]["pct"] < 50) != (q < 50) else ""))
print("seat-level two-candidate count vs the model's projected final share for the model's leader (counted minus model, points):")
for r in sorted(rows, key=lambda x: -abs(x[0])): print("  ", r)
d = [r[0] for r in rows if r[0] != 999]
print(f"seats compared {len(d)}; mean gap {sum(d)/len(d):+.1f}; mean absolute gap {sum(abs(x) for x in d)/len(d):.1f}; leader differs in {sum(1 for r in rows if r[-1] == 'LEADER DIFFERS')}")
with open(os.path.join(out, "tcp-3cp.json") + ".tmp", "w", encoding="utf-8") as _f:
    json.dump({"built_at": time.strftime("%Y-%m-%dT%H:%M:%S+1100"), "source": "VEC district result pages, 3-candidate-preferred indicative count", "seats": THREE}, _f)
os.replace(os.path.join(out, "tcp-3cp.json") + ".tmp", os.path.join(out, "tcp-3cp.json"))
print("TCP3 three-candidate counts: %s" % ("; ".join("%s %s" % (k, ", ".join("%s %d" % (c["party"] or "Independent", c["total"]) for c in v)) for k, v in THREE.items()) or "none"))
