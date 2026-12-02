"""MODEL v COUNT CONSISTENCY (Pete, 2 Dec 2026: "if we don't have the full truth on our website we're being misleading").
The model may DISAGREE with the Commission's count only when it says so and why; it may never silently contradict it.
Every cycle, compare what the Commission has counted with what the published model JSON says, seat by seat, and flag every
contradiction loudly (MVC1!). Exit code 1 when any seat is flagged.

  python scripts/night_side/check_model_v_count.py [night_json]   (default <night>/forecast-night.json)

Checks (each uses ONLY counted facts the Commission published, never our estimate):
  MVC1  THREE-CANDIDATE COUNT v FINAL-TWO ODDS. A seat with a counted 3CP sample (tcp-3cp.json): the candidate with the fewest
        3CP votes is the one the count says goes out third. If the model gives the final two WITHOUT that candidate less than
        50% while the counted gap between 2nd and 3rd is more than 3 standard errors of the sample (n votes), flag it.
  MVC2  FROZEN SEAT. The 3CP file is newer than the model's built_at by more than 20 minutes, or the seat's counted_pct and votes
        have not moved while the 3CP sample grew by 20%+ since the last check (state kept in <night>/model-v-count-state.json).
  MVC3  TWO-CANDIDATE COUNT v PAIR. A seat with a counted two-candidate total (tcp-seat-totals.json) whose pair the model gives
        under 5% of its draws (wrong_pair or p_pair tiny) and the counted share is not within 2 points of 50: flag.
  MVC5  FINAL-THREE FILE v COUNT. <night>/f3/final-three-vic2026.json (F3_FILE overrides): missing or older than 30 minutes,
        or a seat with a counted 3CP sample whose likeliest third-out party (highest p_excluded) is not the counted third
        (under MVC1's 3-standard-error test; a closer count is a note).
Writes <night>/model-v-count.json (the list of flags) for the site and for humans."""
import json, os, sys, math, datetime, re

NIGHT = os.environ.get("BB_NIGHT", "C:/night28")
path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(NIGHT, "forecast-night.json")
def party_class(p):
    """EXACTLY check_tcp.py's cls() (external/reference/benchmarks/vic2026-night/check_tcp.py:20), the classifier that wrote these rows:
    a blank registered party is IND, anything unmatched is OTH. Never None, so no seat is skipped for its parties."""
    p = (p or "").upper()
    return ("ALP" if "LABOR PARTY" in p else "LNP" if p.strip() == "LIBERAL" or "NATIONALS" in p else "GRN" if "GREENS" in p
            else "ONP" if "ONE NATION" in p else "IND" if p.strip() == "" else "OTH")
flags = []; notes = []
import time
def rd(p, must=False):
    """None = the file does not exist (nothing published yet). A file that exists but cannot be read or parsed is a FLAG (MVC9), after one retry
    for a mid-write read: an unreadable count must never read as 'nothing to check'."""
    if not os.path.exists(p):
        if must: flags.append(dict(code="MVC9", seat="*", msg="%s is missing" % p))
        return None
    for attempt in (0, 1):
        try: return json.load(open(p, encoding="utf-8"))
        except Exception as e:
            if attempt == 0: time.sleep(2)
            else: flags.append(dict(code="MVC9", seat="*", msg="%s exists but cannot be read: %s" % (os.path.basename(p), str(e)[:100])))
    return None
F = rd(path, must=True); T3 = rd(os.path.join(NIGHT, "tcpcheck", "tcp-3cp.json")); T2 = rd(os.path.join(NIGHT, "tcpcheck", "tcp-seat-totals.json"))
if not F:
    for f in flags: print("%s! %s: %s" % (f["code"], f["seat"], f["msg"]))
    sys.exit(2)
seats = {s["seat"]: s for s in F["seats"]}
state_f = os.path.join(NIGHT, "model-v-count-state.json"); state = rd(state_f) or {}
def parse_iso(x): return datetime.datetime.fromisoformat(x)
try: bt = parse_iso(F["built_at"])
except Exception as e:
    flags.append(dict(code="MVC9", seat="*", msg="model built_at unreadable: %s" % str(e)[:80])); bt = datetime.datetime.now().astimezone()
if T3:
    try: t3t = parse_iso(T3["built_at"])
    except Exception as e:
        flags.append(dict(code="MVC9", seat="*", msg="3CP built_at unreadable: %s" % str(e)[:80])); t3t = bt
    for seat, rows in (T3.get("seats") or {}).items():
      try:
        s = seats.get(seat)
        if not s: flags.append(dict(code="MVC1", seat=seat, msg="seat has a counted 3CP but is absent from the model JSON")); continue
        if len(rows) != 3: flags.append(dict(code="MVC9", seat=seat, msg="counted 3CP has %d candidates, expected 3" % len(rows))); continue
        tot = [(r["total"], r["party"], r.get("candidate")) for r in rows]; n = sum(t for t, _, _ in tot)
        if n <= 0: flags.append(dict(code="MVC9", seat=seat, msg="counted 3CP has no votes")); continue
        tot.sort(key=lambda r: r[0]); (t_low, p_low, _), (t_mid, p_mid, _), (t_hi, p_hi, _) = tot
        if len({party_class(p) for _, p, _ in tot}) < 3:      # two candidates in one class (e.g. two independents) cannot be matched to the model's classes
            flags.append(dict(code="MVC9", seat=seat, msg="two of the three counted candidates share a party class: %s" % [p for _, p, _ in tot])); continue
        cl = party_class
        p2, p_third = t_mid / n, t_low / n
        se = math.sqrt(max(p2 * (1 - p2) / n + p_third * (1 - p_third) / n + 2 * p2 * p_third / n, 1e-12))   # SE of a difference of two shares in one sample
        z = (p2 - p_third) / se
        # probability the model gives to a final two that INCLUDES the counted-third candidate
        if not s.get("final_twos"): flags.append(dict(code="MVC9", seat=seat, msg="model has no final_twos for a seat with a counted 3CP")); continue
        bad = sum(ft["p_pair"] for ft in s.get("final_twos", []) if cl(p_low) in (ft["a"], ft["b"]))
        if z > 3 and bad > 0.5:
            flags.append(dict(code="MVC1", seat=seat, msg="the commission's counted three-candidate sample (%d votes) has %s (%.1f%%) behind %s (%.1f%%) by %.1f points (z=%.1f) so %s should go out third, but the model gives a final two that includes %s %.0f%% of the time" % (n, p_low, 100 * p_third, p_mid, 100 * p2, 100 * (p2 - p_third), z, p_low, p_low, 100 * bad), z=round(z, 1), model_p=round(bad, 3)))
        age = (t3t - bt).total_seconds() / 60
        last = state.get(seat, {})
        if age > 20:
            flags.append(dict(code="MVC2", seat=seat, msg="model output is %.0f minutes older than the latest three-candidate count" % age))
        if last and n >= 1.2 * last.get("n3", n) and s.get("counted_pct") == last.get("counted_pct") and (s.get("counted_est") or {}).get("votes_covered") == last.get("covered"):
            flags.append(dict(code="MVC2", seat=seat, msg="the three-candidate sample grew %d -> %d votes but the model's counted share (%s%%) and votes covered did not move: frozen" % (last["n3"], n, s.get("counted_pct"))))
        state[seat] = dict(n3=n, counted_pct=s.get("counted_pct"), covered=(s.get("counted_est") or {}).get("votes_covered"))
      except Exception as e:
        flags.append(dict(code="MVC9", seat=seat, msg="check crashed on this seat: %s" % str(e)[:120]))
# MVC5 FINAL-THREE FILE v COUNT (2 Dec 2026). The site's Final three / Final two bars read a SEPARATE side file,
# final-three-vic2026.json, written by the capture loop (launchers/live_f3.sh) from a copy of the package. That copy went
# stale for three days (it lacked the 2 Dec three-candidate fixes) and showed Ivanhoe's Greens out third while the count had
# Labor out. Flag when the file is missing or older than 30 minutes, or when a seat with a counted 3CP sample is absent from
# it or names a different party as the likeliest to go out third (highest p_excluded) than the count, under the same
# sample test as MVC1 (gap between 2nd and 3rd more than 3 standard errors; a closer count is a note, not a flag).
F3_FILE = os.environ.get("F3_FILE", os.path.join(NIGHT, "f3", "final-three-vic2026.json"))
F3 = rd(F3_FILE)
if F3 is None and not os.path.exists(F3_FILE):
    flags.append(dict(code="MVC5", seat="*", msg="final-three file %s is missing" % F3_FILE))
if F3:
    f3_age = (time.time() - os.path.getmtime(F3_FILE)) / 60
    if f3_age > 30:
        flags.append(dict(code="MVC5", seat="*", msg="final-three file is %.0f minutes old (snapshot %s): the capture loop has stopped or is failing" % (f3_age, F3.get("snapshot_stamp"))))
    for seat, rows in ((T3 or {}).get("seats") or {}).items():
        try:
            if len(rows) != 3: continue                      # MVC9 above already says so
            tot = sorted((r["total"], party_class(r["party"])) for r in rows); n = sum(t for t, _ in tot)
            if n <= 0 or len({c for _, c in tot}) < 3: continue
            (t_low, c_low), (t_mid, c_mid), _ = tot
            p2, p3 = t_mid / n, t_low / n
            z = (p2 - p3) / math.sqrt(max(p2 * (1 - p2) / n + p3 * (1 - p3) / n + 2 * p2 * p3 / n, 1e-12))
            f = (F3.get("seats") or {}).get(seat)
            if not f or not f.get("parties"):
                flags.append(dict(code="MVC5", seat=seat, msg="seat has a counted 3CP but no final three in the final-three file")); continue
            out = max(f["parties"], key=lambda p: p.get("p_excluded", 0))
            if out["party"] != c_low:
                m = "final-three file has %s out third (%.0f%%) but the commission's counted 3CP (%d votes) has %s third, %.1f points behind %s (z=%.1f)" % (
                    out["party"], 100 * out.get("p_excluded", 0), n, c_low, 100 * (p2 - p3), c_mid, z)
                (flags if z > 3 else notes).append(dict(code="MVC5", seat=seat, msg=m, z=round(z, 1)))
        except Exception as e:
            flags.append(dict(code="MVC9", seat=seat, msg="final-three check crashed on this seat: %s" % str(e)[:120]))
def check_two(seat, rows):
    s = seats.get(seat)
    if not s:
        flags.append(dict(code="MVC9", seat=seat, msg="seat has a counted 2CP but is absent from the model JSON")); return
    if len(rows) != 2: return
    a, b = rows[0]["party_class"], rows[1]["party_class"]
    pp = sum(ft["p_pair"] for ft in s.get("final_twos", []) if {ft["a"], ft["b"]} == {a, b})
    sh = rows[0]["pct"]
    # a pair the commission has WITHDRAWN ("We are removing the 2-candidate-preferred totals ...") is not its pick any more. Honoured only when
    # the saved page is fresh (written within 30 minutes of the totals file it contradicts) and the notice is in the page's visible text;
    # the suppression is always recorded in `notes` (written to model-v-count.json, counted in MVC0), never silent.
    pg = os.path.join(NIGHT, "tcpcheck", "district-pages", "".join(c for c in seat.lower() if c.isalnum()) + ".html")
    withdrawn = False
    try:
        raw = open(pg, encoding="utf-8", errors="replace").read()
        vis = re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", re.sub(r"(?is)<(script|style)[^>]*>.*?</(script|style)>", " ", raw)))
        fresh = False
        try:
            if T2.get("built_at"): fresh = abs(os.path.getmtime(pg) - parse_iso(T2["built_at"]).timestamp()) < 1800
        except Exception as e:                       # fail closed: an unparseable stamp never suppresses a flag
            flags.append(dict(code="MVC9", seat=seat, msg="cannot compare page and totals times: %s" % str(e)[:80]))
        if re.search(r"We (are removing|have removed) the 2-candidate-preferred totals", vis):
            if fresh: withdrawn = True
            else: flags.append(dict(code="MVC9", seat=seat, msg="the saved page says the pair was withdrawn but it is older than the totals file: not honoured"))
    except (OSError, ValueError) as e:
        if not isinstance(e, FileNotFoundError): flags.append(dict(code="MVC9", seat=seat, msg="district page not readable: %s" % str(e)[:80]))
    if withdrawn:
        notes.append(dict(code="MVC4", seat=seat, msg="the commission has withdrawn its two-candidate count (%s v %s); model gives that pair %.1f%%; not checked" % (a, b, 100 * pp)))
        return
    if pp < 0.05 and abs(sh - 50) > 2:
        flags.append(dict(code="MVC3", seat=seat, msg="the commission is counting %s v %s (%.1f%%/%.1f%%), its pick of the final two, but the model gives that pair %.1f%% of its draws" % (a, b, sh, 100 - sh, 100 * pp)))
if T2:
    for seat, rows in (T2.get("seats") or {}).items():
        try: check_two(seat, rows)
        except Exception as e: flags.append(dict(code="MVC9", seat=seat, msg="2CP check crashed on this seat: %s" % str(e)[:120]))
def _atomic(path, obj, **kw):
    json.dump(obj, open(path + ".part", "w", encoding="utf-8"), **kw); os.replace(path + ".part", path)
_atomic(state_f, state)
out = dict(checked_at=datetime.datetime.now().astimezone().isoformat(timespec="seconds"), model_built_at=F["built_at"], flags=flags, notes=notes)
_atomic(os.path.join(NIGHT, "model-v-count.json"), out, indent=1)
print("MVC0 %d seats with a counted 3CP, %d with a counted 2CP; %d flag(s), %d note(s)" % (len((T3 or {}).get("seats") or {}), len((T2 or {}).get("seats") or {}), len(flags), len(notes)))
for n in notes: print("%s! %s: %s" % (n["code"], n["seat"], n["msg"]))
for f in flags: print("%s! %s: %s" % (f["code"], f["seat"], f["msg"]))
sys.exit(1 if flags else 0)
