"""NEW-DATA SENTINEL (Pete, 2 Dec 2026: the VEC published three-candidate counts in Ivanhoe and our site ignored them for hours,
so the page said the opposite of the count: "when the electoral commission releases new data like this we don't ignore it").

Every cycle, read the pages the live loop saves from the commission (VEC district pages in <night>/tcpcheck/district-pages/ by
default; any other folder of saved .html pages can be named) and list every HEADING (h1-h4, caption) and every table-column
heading on them. Anything not in scripts/night_side/known-vec-sections.json is NEW DATA THE MODEL HAS NEVER BEEN BUILT TO READ.
It is reported loudly (log code SRC1!, a JSON file the loop and a human can read), with the seats it appears on.

  python scripts/night_side/source_sentinel.py [pages_dir] [--accept]
    writes <night>/source-sentinel.json; exit code 1 when anything new appears.
    --accept: add today's headings to the known list (done by a person after the model reads them, with the reader named in
    the entry's "read_by": the code that consumes it). An entry with read_by = null is KNOWN BUT UNREAD and still alerts.

The known list stores, per heading, who reads it. 'read_by' null means we have seen it and nobody consumes it: it keeps alerting
every cycle until a reader exists or a person marks it "ignored: <reason>". That is the point: no silent ignoring."""
import json, os, re, sys, html, glob, datetime, subprocess, time

NIGHT = os.environ.get("BB_NIGHT", "C:/night28")
HERE = os.path.dirname(os.path.abspath(__file__))
KNOWN = os.path.join(HERE, "known-vec-sections.json")
args = [a for a in sys.argv[1:] if not a.startswith("--")]
pages = args[0] if args else os.path.join(NIGHT, "tcpcheck", "district-pages")
accept = "--accept" in sys.argv

TAG = re.compile(r"<(h[1-4]|caption|th|summary|legend)[^>]*>(.*?)</\1>", re.S | re.I)
# names, candidate columns and counts vary by seat: reduce to the shape, not the content
def norm(x, tag=""):
    x = html.unescape(re.sub(r"<[^>]+>", "", x)); x = re.sub(r"\s+", " ", x).strip()
    if tag.lower() in ("th", "caption"):    # candidate columns only: "CARBINES, Anthony Australian Labor Party" (SURNAME, Given Party)
        x = re.sub(r"^[A-Z][A-Z' -]+, [A-Z][A-Za-z' .-]+$", "<candidate column>", x)
    x = re.sub(r"(?i)^[A-Za-z' -]+ district results$", "<seat> District results", x)
    x = re.sub(r"\d[\d,.]*%?", "#", x)
    return x

found = {}
for f in sorted(glob.glob(os.path.join(pages, "*.html"))):
    seat = os.path.splitext(os.path.basename(f))[0]
    t = open(f, encoding="utf-8", errors="replace").read()
    for tag, x in TAG.findall(t):
        k = "%s: %s" % (tag.lower(), norm(x, tag))
        if k.endswith(": ") and tag.lower() == "th": continue        # the empty corner cell of a table: carries no information
        if len(k) > 160 or k.endswith(": "):
            k = "%s: <unclassifiable heading, %s>" % (tag.lower(), "empty" if k.endswith(": ") else "over 160 characters")
        found.setdefault(k, []).append(seat)

# DOWNLOADABLE FILES (2 Dec 2026: the VEC's "3CP results by voting centre" spreadsheet sat one link away from the three-candidate table the model
# read, unfetched for 14 hours). Every link to a data file on the saved district pages and on the VEC's election-downloads page is inventoried
# by shape (seat names and file ids removed). The downloads page is re-fetched here at most every 10 minutes (one request).
IDX_DIR = os.path.join(NIGHT, "vec-index"); os.makedirs(IDX_DIR, exist_ok=True)
IDX_PAGE = os.path.join(IDX_DIR, "election-downloads-page.html")
try:
    if not os.path.exists(IDX_PAGE) or time.time() - os.path.getmtime(IDX_PAGE) > 600:
        r = subprocess.run(["curl", "-s", "-L", "-A", "Mozilla/5.0", "--max-time", "40", "-o", IDX_PAGE + ".tmp", "-w", "%{http_code}",
                            "https://www.vec.vic.gov.au/results/2026-results/election-downloads-page"], capture_output=True, text=True)
        if r.stdout.strip() == "200" and os.path.exists(IDX_PAGE + ".tmp") and os.path.getsize(IDX_PAGE + ".tmp") > 100000: os.replace(IDX_PAGE + ".tmp", IDX_PAGE)
        else: print("SRC4! could not refresh the VEC downloads page (http %s): inventory uses the saved copy" % r.stdout.strip())
except Exception as e:
    print("SRC4! downloads page refresh failed (%s): inventory uses the saved copy" % str(e)[:100])
LINK = re.compile(r'<a[^>]+href="([^"]+)"[^>]*>(.*?)</a>', re.S | re.I)
DATA = re.compile(r"(?i)\.(xlsx?|csv|zip|json|xml)(\?|$)|/-/media/|/api/sitecore/Downloads/|/Downloads/")
def link_key(href, label):
    from urllib.parse import unquote
    label = re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", "", label))).strip()
    h = unquote(html.unescape(href))
    h = re.sub(r"/-/media/[0-9a-fA-F-]{32,36}", "/-/media/<id>", h)
    h = re.sub(r"fileName=.*?([A-Za-z -]*Results by Voting Centre\.xls)", r"fileName=<seat> District-\1".replace("District-Results", "District-Results"), h)
    h = re.sub(r"(fileName=<seat> District-)(?:.*?District-)?", r"\1", h)
    label = re.sub(r"(?i)^[A-Za-z' -]+ District$", "<seat> District", label)
    label = re.sub(r"(?i)^[A-Za-z' -]+ Region$", "<region> Region", label)
    return "link: %s -> %s" % (label[:70], h[:110])
for f in sorted(glob.glob(os.path.join(pages, "*.html"))) + [IDX_PAGE]:
    if not os.path.exists(f): continue
    seat = os.path.splitext(os.path.basename(f))[0]
    for href, label in LINK.findall(open(f, encoding="utf-8", errors="replace").read()):
        if DATA.search(href) and not href.startswith("#"):
            k = link_key(href, label)
            if re.search(r"(?i)^link: (3CP results by voting centre|Primary results for .* District|Latest results by voting centre) ", k) or True:
                found.setdefault(k, []).append(seat)

known = json.load(open(KNOWN, encoding="utf-8")) if os.path.exists(KNOWN) else {}
new = {k: v for k, v in found.items() if k not in known}
unread = {k: v for k, v in found.items() if k in known and known[k].get("read_by") is None}
link_ids = {}
for f in sorted(glob.glob(os.path.join(pages, "*.html"))) + [IDX_PAGE]:
    if not os.path.exists(f): continue
    for href, label in LINK.findall(open(f, encoding="utf-8", errors="replace").read()):
        if DATA.search(href) and not href.startswith("#"):
            link_ids.setdefault(link_key(href, label), set()).add(html.unescape(href)[:160])
prev_ids = {}
try: prev_ids = json.load(open(os.path.join(NIGHT, "source-sentinel.json"), encoding="utf-8")).get("link_ids", {})
except FileNotFoundError: pass
except Exception as e: print("SRC4! previous sentinel file unreadable (%s): link-change check skipped this cycle" % str(e)[:80])
changed = [k for k, v in link_ids.items() if k in prev_ids and len(prev_ids[k]) and set(prev_ids[k]) != v and len(v) < 20]
out = {"checked_at": datetime.datetime.now().astimezone().isoformat(timespec="seconds"), "pages_dir": pages, "pages": len(glob.glob(os.path.join(pages, "*.html"))), "link_ids": {k: sorted(v)[:200] for k, v in link_ids.items()},
       "new": {k: {"seats": sorted(set(v))[:12], "n_seats": len(set(v))} for k, v in new.items()},
       "known_unread": {k: {"seats": sorted(set(v))[:12], "n_seats": len(set(v)), "note": known[k].get("note")} for k, v in unread.items()}}
_tmp = os.path.join(NIGHT, "source-sentinel.json.part")
json.dump(out, open(_tmp, "w", encoding="utf-8"), indent=1); os.replace(_tmp, os.path.join(NIGHT, "source-sentinel.json"))
print("SRC0 %d pages, %d distinct headings, %d new, %d known but unread" % (out["pages"], len(found), len(new), len(unread)))
for k, v in new.items(): print("SRC1! NEW DATA the model was never built to read: '%s' on %d seat(s), e.g. %s" % (k, len(set(v)), ", ".join(sorted(set(v))[:4])))
for k in changed: print("SRC5! the file behind a known link changed (new id or URL): %s" % k)
for k, v in unread.items(): print("SRC2! known but UNREAD by any code: '%s' on %d seat(s)%s" % (k, len(set(v)), (" (%s)" % known[k].get("note")) if known[k].get("note") else ""))
if accept:
    for k in new: known[k] = {"read_by": None, "first_seen": out["checked_at"], "note": "accepted without a reader: still alerts until read_by or ignored is set"}
    json.dump(known, open(KNOWN, "w", encoding="utf-8"), indent=1, sort_keys=True); print("SRC3 known list now %d entries" % len(known))
if out["pages"] == 0:
    print("SRC6! no saved pages in %s: nothing was inventoried (the loop that saves them has stopped?)" % pages); sys.exit(1)
sys.exit(1 if (new or unread) else 0)
