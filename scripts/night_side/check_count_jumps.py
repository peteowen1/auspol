"""Flag a voting-centre count that is REDISTRIBUTED between snapshots (Pete, 2 Dec 2026, Benambra: the VEC moved about 700
two-candidate votes from the Liberal to the Independent in one early voting centre; the centre's total barely changed).

A row (an ordinary booth, an early voting centre, postal ...) on a seat's saved 2CP or first-preference page is compared
with the same row in the previous snapshot. Votes ADDED to a row raise its columns and its total together and are normal.
Votes MOVED between columns are not: moved = the smaller of the votes gained and the votes lost across the row's columns. A row whose
unexplained movement is at least JUMP_MIN votes is reported (JMP1!) - a correction or a data-entry error, either of which
the model and the site would otherwise follow without anyone knowing.

Read-only: reads C:/night28/web/<stamp>/<seat>-2cp.html and -fp.html, writes C:/night28/count-jumps.json (atomic) and
count-jumps-state.json (so each jump is reported once). Run by live_guards.sh every 5 minutes.
  python scripts/night_side/check_count_jumps.py [--web DIR] [--out DIR] [--min 300] [--back 6]
Offline test: python -I scripts/night_side/test_check_count_jumps.py
"""
import argparse, html, json, os, re, sys, tempfile

JUMP_MIN = 300
ROW = re.compile(r"\| ([^|\d][^|]{1,60}?) \| ((?:[\d,]+ \| ){3,11}[\d,]+)(?= \|)")  # lookahead: the next row needs this separator


def page_text(path):
    t = open(path, encoding="utf-8", errors="replace").read()
    t = re.sub(r"<script.*?</script>|<style.*?</style>", "", t, flags=re.S)
    t = html.unescape(re.sub(r"<[^>]+>", "|", t))
    return re.sub(r"[\s|]*\|[\s|]*", " | ", t)


def rows(path):
    """{row label: [numbers]} for every table row with at least five numbers (the last is the row total)."""
    out = {}
    for m in ROW.finditer(page_text(path)):
        v = [int(x.replace(",", "")) for x in m.group(2).split(" | ") if x]
        if len(v) >= 5 and v[-1] >= 100:
            out[m.group(1).strip()] = v
    return out


def unexplained(old, new):
    """Votes moved between columns: the smaller of the votes gained and the votes lost across the row's columns (the last
    number, the row total, is left out). Votes only ADDED to a row never lose anywhere, so they score 0."""
    if len(old) != len(new):
        return 0
    d = [b - a for a, b in zip(old[:-1], new[:-1])]
    return float(min(sum(x for x in d if x > 0), -sum(x for x in d if x < 0)))


def jumps(web, stamps, minv=JUMP_MIN):
    """Jumps between each consecutive pair of `stamps` (oldest first), every seat page present in both."""
    found = []
    for a, b in zip(stamps, stamps[1:]):
        for f in sorted(os.listdir(os.path.join(web, b))):
            if not f.endswith(("-2cp.html", "-fp.html")):
                continue
            pa = os.path.join(web, a, f)
            if not os.path.exists(pa):
                continue
            try:
                ra, rb = rows(pa), rows(os.path.join(web, b, f))
            except Exception as e:  # one unreadable page must not stop the guard
                print("JMP9! could not read %s %s: %s" % (b, f, e)); continue
            for lab in rb:
                if lab in ra:
                    u = unexplained(ra[lab], rb[lab])
                    if u >= minv:
                        found.append(dict(seat_page=f, row=lab, from_stamp=a, to_stamp=b, moved=round(u), was=ra[lab], now=rb[lab]))
    return found


def _atomic(path, obj):
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), suffix=".tmp")
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        json.dump(obj, fh, indent=1)
    os.replace(tmp, path)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--web", default="C:/night28/web"); ap.add_argument("--out", default="C:/night28")
    ap.add_argument("--min", type=int, default=JUMP_MIN); ap.add_argument("--back", type=int, default=6)
    a = ap.parse_args()
    stamps = sorted(d for d in os.listdir(a.web) if os.path.isdir(os.path.join(a.web, d)))
    if len(stamps) < 2:
        print("JMP9! fewer than two snapshots in %s: nothing compared" % a.web); return 1
    recent = stamps[-(a.back + 1):]
    found = jumps(a.web, recent, a.min)
    sp = os.path.join(a.out, "count-jumps-state.json")
    try:
        seen = set(json.load(open(sp, encoding="utf-8")))
    except Exception:
        seen = set()
    new = [j for j in found if "|".join((j["seat_page"], j["row"], j["to_stamp"])) not in seen]
    for j in new:
        print("JMP1! %s, %s: %d votes MOVED between columns (total %d -> %d) between %s and %s; was %s now %s. A correction or a data-entry error: check the VEC page, and the model's odds for the seat follow it."
              % (j["seat_page"].rsplit("-", 1)[0], j["row"], j["moved"], j["was"][-1], j["now"][-1], j["from_stamp"], j["to_stamp"], j["was"], j["now"]))
    seen.update("|".join((j["seat_page"], j["row"], j["to_stamp"])) for j in found)
    _atomic(sp, sorted(seen)); _atomic(os.path.join(a.out, "count-jumps.json"), dict(checked=recent[-1], jumps=found))
    print("JMP0 %d snapshot pair(s) checked, %d jump(s), %d new" % (len(recent) - 1, len(found), len(new)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
