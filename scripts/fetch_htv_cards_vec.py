"""Fetch the VEC's registered how-to-vote cards (district / lower house) and save every response raw.

Lane A of docs/plans/more-flow-data-2026-12-01.md (Pete, 1 Dec 2026). Two sources:

  vic2022  the VEC how-to-vote card archive page, already saved at
           external/reference/htv/raw/vic2022/vec-htv-2022.html; each card is a PDF on the VEC's blob store.
  vic2026  the live page https://www.vec.vic.gov.au/voting/2026-state-election/how-to-vote-cards; each district's
           table comes from /api/sitecore/HtvcResults/GetTable (the same request the page's htvc.js makes), and
           each card from the ViewCard link in that table.

Every page, table and PDF is written exactly as received before any parsing (CLAUDE.md: keep raw scraped data).
A manifest.csv beside the PDFs records district, registration number, who registered it, date, card type, URL, file.
Re-running skips files already on disk. Throttled to one request per 0.3 s.

Usage:  python -I scripts/fetch_htv_cards_vec.py vic2022|vic2026 [--districts=Williamstown,Ivanhoe]
"""
import csv
import hashlib
import html
import os
import re
import sys
import time
import urllib.parse
import urllib.request

ROOT = os.path.join("external", "reference", "htv", "raw")
UA = "Mozilla/5.0 (research script; election forecast)"
PAUSE = 0.3
SKIP = None  # --skip=REGEX: registrants not downloaded (status "skipped"); manifest goes to manifest-skip.csv


def get(url, headers=None):
    h = {"User-Agent": UA}
    if headers:
        h.update(headers)
    req = urllib.request.Request(url, headers=h)
    with urllib.request.urlopen(req, timeout=60) as r:
        body = r.read()
    time.sleep(PAUSE)
    return body


def safe_name(s):
    return re.sub(r"[^A-Za-z0-9._-]+", "_", s).strip("_")[:120]


def download(url, path):
    if os.path.exists(path) and os.path.getsize(path) > 0:
        return "cached"
    body = get(url)
    if not body.startswith(b"%PDF"):
        # keep what came back anyway, under a name that says it is not a PDF
        with open(path + ".notpdf", "wb") as f:
            f.write(body)
        return "notpdf"
    if b"%%EOF" not in body[-2048:]:
        with open(path + ".truncated", "wb") as f:
            f.write(body)
        return "truncated"
    with open(path, "wb") as f:
        f.write(body)
    return "ok"


def vic2022(only=None):
    page = os.path.join(ROOT, "vic2022", "vec-htv-2022.html")
    t = open(page, encoding="utf-8", errors="ignore").read()
    out_dir = os.path.join(ROOT, "vic2022", "vec-cards")
    os.makedirs(out_dir, exist_ok=True)
    rows = []
    # each district: <h2 class="h4">X District</h2> <table> ... rows of (registration, <a href=url>party</a>, date)
    blocks = re.split(r'<h2 class="h4">', t)
    for b in blocks[1:]:
        m = re.match(r"\s*([^<]+?)\s*</h2>", b)
        if not m:
            continue
        area = html.unescape(m.group(1)).strip()
        if not area.endswith(" District"):
            continue
        district = area[: -len(" District")]
        if only and district not in only:
            continue
        tbl = b.split("</table>", 1)[0]
        for tr in re.findall(r"(?s)<tr>(.*?)</tr>", tbl):
            tds = re.findall(r"(?s)<td>(.*?)</td>", tr)
            if len(tds) < 3:
                continue
            a = re.search(r'(?s)href="([^"]+)"[^>]*>(.*?)</a>', tds[1])
            if not a:
                continue
            url = html.unescape(a.group(1))
            rows.append({"district": district, "registration": re.sub(r"\s+", " ", tds[0]).strip(),
                         "registered_by": re.sub(r"\s+", " ", html.unescape(a.group(2))).strip(),
                         "date": re.sub(r"\s+", " ", tds[2]).strip(), "card_type": "", "url": url})
    print(f"vic2022 archive: {len(rows)} district card rows, {len(set(r['url'] for r in rows))} distinct cards, "
          f"{len(set(r['district'] for r in rows))} districts")
    status = {}
    for r in rows:
        u = r["url"]
        if u not in status and SKIP and re.search(SKIP, r["registered_by"]):
            status[u] = ("", "skipped")
        if u not in status:
            q = u.replace("\\", "/")
            tail = urllib.parse.unquote(q.rsplit("/", 2)[-1])
            guid = q.rsplit("/", 2)[-2]
            fname = safe_name(guid[:8] + "_" + tail)
            if not fname.lower().endswith(".pdf"):
                fname += ".pdf"
            fetch_url = urllib.parse.quote(u, safe=":/")
            try:
                st = download(fetch_url, os.path.join(out_dir, fname))
            except Exception as e:  # record and carry on; a missing card shows in the manifest
                st = "error: " + str(e)[:80]
            status[u] = (fname, st)
        r["file"], r["status"] = status[u]
    write_manifest(os.path.join(out_dir, "manifest-skip.csv" if SKIP else "manifest.csv"), rows)


def vic2026(only=None):
    stamp = time.strftime("%Y-%m-%d")
    out_dir = os.path.join(ROOT, "vic2026", "vec-cards-" + stamp)
    os.makedirs(out_dir, exist_ok=True)
    os.makedirs(os.path.join(out_dir, "tables"), exist_ok=True)
    os.makedirs(os.path.join(out_dir, "cards"), exist_ok=True)
    base = "https://www.vec.vic.gov.au"
    idx = os.path.join(out_dir, "index.html")
    if not os.path.exists(idx):
        with open(idx, "wb") as f:
            f.write(get(base + "/voting/2026-state-election/how-to-vote-cards"))
    t = open(idx, encoding="utf-8").read()
    turl = re.search(r'data-table-url="([^"]+)"', t).group(1)
    areas = {}
    for m in re.finditer(r'data-area-id="(\{[^"]+\})"\s+data-area-name="([^"]+) District"\s+data-area-type="district"', t):
        areas[m.group(2)] = m.group(1)
    counts = {m.group(1): int(m.group(2)) for m in re.finditer(
        r'data-area-name="([^"]+) District"[^>]*>\s*<span class="htvc-area-title">[^<]*</span>\s*</a>\s*'
        r'<span class="htvc-area-card-count">\s*Number of registered cards:\s*(\d+)', t)}
    print(f"vic2026 index: {len(areas)} districts; card counts read for {len(counts)}")
    rows = []
    status = {}
    for d, aid in sorted(areas.items()):
        if only and d not in only:
            continue
        tp = os.path.join(out_dir, "tables", safe_name(d) + ".html")
        if not os.path.exists(tp):
            q = urllib.parse.urlencode({"areaType": "district", "areaItemId": aid,
                                        "category": "District cards by registration date"})
            with open(tp, "wb") as f:
                f.write(get(base + turl + "?" + q, {"X-Requested-With": "XMLHttpRequest"}))
        tt = open(tp, encoding="utf-8").read()
        if "Registration date" not in tt:   # empty or cut short (another run writing it): fetch it again
            q = urllib.parse.urlencode({"areaType": "district", "areaItemId": aid,
                                        "category": "District cards by registration date"})
            body = get(base + turl + "?" + q, {"X-Requested-With": "XMLHttpRequest"})
            with open(tp, "wb") as f:
                f.write(body)
            tt = body.decode("utf-8")
        hdr =[re.sub(r"\s+", " ", x).strip().lower() for x in re.findall(r"(?s)<th(?:\s[^>]*)?>(.*?)</th>", tt)]
        col = {k: hdr.index(k) for k in ("registration date", "registered by", "registration number", "htvc type")}
        n_here = 0
        for tr in re.findall(r"(?s)<tr>(.*?)</tr>", tt.split("<tbody>", 1)[-1]):
            tds = [re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", x))).strip()
                   for x in re.findall(r"(?s)<td>(.*?)</td>", tr)]
            a = re.search(r'href="([^"]*ViewCard[^"]*)"', tr)
            if len(tds) < 4 or not a:
                continue
            url = base + html.unescape(a.group(1))
            n_here += 1
            if url not in status and SKIP and re.search(SKIP, tds[col["registered by"]]):
                status[url] = ("", "skipped")
            if url not in status:
                blob = urllib.parse.parse_qs(urllib.parse.urlparse(url).query).get("blobPath", [""])[0]
                fname = safe_name(blob.replace("/", "_"))
                if not fname.lower().endswith(".pdf"):
                    fname += ".pdf"
                try:
                    st = download(url, os.path.join(out_dir, "cards", fname))
                except Exception as e:
                    st = "error: " + str(e)[:80]
                status[url] = (fname, st)
            rows.append({"district": d, "registered_by": tds[col["registered by"]], "date": tds[col["registration date"]],
                         "registration": tds[col["registration number"]], "card_type": tds[col["htvc type"]], "url": url, "file": status[url][0], "status": status[url][1]})
        if d in counts and counts[d] != n_here:
            print(f"  HTVF1! {d}: index says {counts[d]} cards, table gave {n_here}")
    write_manifest(os.path.join(out_dir, "manifest-skip.csv" if SKIP else "manifest.csv"), rows)


def write_manifest(path, rows):
    keys = ["district", "registration", "registered_by", "date", "card_type", "url", "file", "status"]
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=keys)
        w.writeheader()
        for r in rows:
            w.writerow({k: r.get(k, "") for k in keys})
    st = {}
    for r in rows:
        st[r["status"].split(":")[0]] = st.get(r["status"].split(":")[0], 0) + 1
    print(f"manifest {path}: {len(rows)} rows; status {st}")


if __name__ == "__main__":
    global_skip = None
    which = sys.argv[1]
    only = None
    for a in sys.argv[2:]:
        if a.startswith("--skip="):
            SKIP = a.split("=", 1)[1]
        if a.startswith("--districts="):
            only = set(x.strip() for x in a.split("=", 1)[1].split(","))
    {"vic2022": vic2022, "vic2026": vic2026}[which](only)
