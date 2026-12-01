"""Fetch the VEC's "3CP results by voting centre" workbook for every seat on a three-candidate count (2 Dec 2026).

  python -I fetch_3cp_booth.py <district pages dir> <out dir>

The seats come from the district pages check_tcp.py saves each cycle (C:/night28/tcpcheck/district-pages): a page with a
link whose text is "3CP results by voting centre" names the workbook (/-/media/<id>.xlsx). Seats come and go as the VEC
switches a seat's count, so the pages are re-read every run.

For each such seat, one request, 1 s apart, identified by User-Agent. Always refetched (each workbook is ~25-30 KB and
there are two today; skipping on an unchanged link would miss a re-upload under the same id). Every response is kept raw
as <out>/raw/<seat>-<stamp>-<id>.xlsx, and the latest good one is <out>/<seat>-3cp-by-centre.xlsx, written to a .part
file and renamed, so the model never reads half a file. A response that is not an xlsx (zip "PK" header) is kept raw as
.bad and does not replace the latest. A seat whose page no longer links a workbook has its latest file moved to
<out>/retired/, so the night model stops reading a count the VEC has withdrawn (the Ivanhoe lesson: a withdrawn
two-candidate page carried for 495 rounds). <out>/fetch-status.json records what each run did."""
import json, os, re, subprocess, sys, time, hashlib, html, shutil

B = "https://www.vec.vic.gov.au"
UA = "auspol election-night reader (personal, non-commercial)"
LINK = re.compile(r'<a[^>]+href="(/-/media/([0-9a-f]+)\.xlsx)"[^>]*>\s*3CP results by voting centre\s*</a>', re.I)


def links(pdir):
    """seat key (page file stem) -> (path, media id), for every saved district page linking a 3CP workbook"""
    res = {}
    for f in sorted(os.listdir(pdir)):
        if not f.endswith(".html"): continue
        raw = open(os.path.join(pdir, f), "rb").read()
        try: t = raw.decode("utf-8")
        except UnicodeDecodeError: t = raw.decode("cp1252", errors="replace")
        m = LINK.search(html.unescape(t))
        if m: res[f[:-5]] = (m.group(1), m.group(2))
    return res


def fetch(url, dest):
    r = subprocess.run(["curl", "-s", "-L", "-o", dest, "-w", "%{http_code}", "--max-time", "60", "-A", UA, url], capture_output=True, text=True)
    return r.stdout.strip()


def run(pages, out, fetch=fetch, pause=1.0):
    os.makedirs(os.path.join(out, "raw"), exist_ok=True); os.makedirs(os.path.join(out, "retired"), exist_ok=True)
    stamp = time.strftime("%Y%m%d_%H%M%S")
    want = links(pages)
    status = {"run_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "pages": pages, "seats": {}, "retired": []}
    for i, (seat, (path, mid)) in enumerate(sorted(want.items())):
        if i: time.sleep(pause)
        part = os.path.join(out, "%s-3cp-by-centre.xlsx.part" % seat)
        code = fetch(B + path, part)
        data = open(part, "rb").read() if os.path.exists(part) else b""
        ok = code == "200" and data[:2] == b"PK" and len(data) > 1000
        rawf = os.path.join(out, "raw", "%s-%s-%s.xlsx%s" % (seat, stamp, mid, "" if ok else ".bad"))
        with open(rawf, "wb") as fh: fh.write(data)
        st = {"media_id": mid, "url": B + path, "http": code, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest(), "raw": rawf, "used": ok}
        if ok:
            os.replace(part, os.path.join(out, "%s-3cp-by-centre.xlsx" % seat))
        else:
            if os.path.exists(part): os.remove(part)
            print("T3F1! %s: workbook not taken (HTTP %s, %d bytes); the last good copy stays" % (seat, code, len(data)))
        status["seats"][seat] = st
    # a seat whose page no longer links a workbook: its latest file stops feeding the model. Only when the saved page is a real results
    # page (it holds the "District results" heading, so a 503 body or a half-written file is not read as a withdrawal) AND the link was
    # missing on the previous run too (check_tcp.py curls straight into the page file; one bad read must not retire a good workbook).
    prev = {}
    try: prev = json.load(open(os.path.join(out, "fetch-status.json"), encoding="utf-8")).get("missing", [])
    except Exception: pass
    status["missing"] = []
    for f in sorted(os.listdir(out)):
        m = re.match(r"(.+)-3cp-by-centre\.xlsx$", f)
        if not m or m.group(1) in want: continue
        pg = os.path.join(pages, m.group(1) + ".html")
        if not os.path.exists(pg): continue                       # a missing page is not a withdrawal
        try: real = re.search(r"(?i)district\s+results", open(pg, encoding="utf-8", errors="replace").read()) is not None
        except OSError: real = False
        if not real:
            print("T3F3! %s: saved page is not a results page (bad read?); workbook kept" % m.group(1)); continue
        if m.group(1) in prev:
            shutil.move(os.path.join(out, f), os.path.join(out, "retired", "%s-%s" % (stamp, f)))
            status["retired"].append(m.group(1)); print("T3F2 %s: page no longer links a 3CP workbook on two runs; latest file retired" % m.group(1))
        else:
            status["missing"].append(m.group(1)); print("T3F3 %s: page does not link a 3CP workbook this run; kept until it is missing again" % m.group(1))
    with open(os.path.join(out, "fetch-status.json.part"), "w", encoding="utf-8") as fh: json.dump(status, fh, indent=1)
    os.replace(os.path.join(out, "fetch-status.json.part"), os.path.join(out, "fetch-status.json"))
    print("T3F0 %s: %d seat(s) with a 3CP workbook: %s" % (stamp, len(want), ", ".join("%s %s (%s, %d bytes)" % (k, "ok" if v["used"] else "FAILED", v["http"], v["bytes"]) for k, v in status["seats"].items()) or "none"))
    return status


if __name__ == "__main__":
    run(sys.argv[1], sys.argv[2])
