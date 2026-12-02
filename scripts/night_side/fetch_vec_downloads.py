"""Fetch the files on the VEC's election downloads page that the night model and its checks read (2 Dec 2026,
docs/plans/vec-everything-live-2026-12-02.md items 2 and 4).

  python -I fetch_vec_downloads.py <out dir>

One request for the downloads page, then one per file, 1 s apart, identified by User-Agent. The links are found by their
text each run ("Postal and early voting summary report", "Candidate information spreadsheet"), because the /-/media/<id>
changes when the VEC re-uploads. Every response is kept raw and timestamped under <out>/raw/; the latest good copy of each
file is <out>/<name>.xls, written to .part and renamed. A response that is not an Excel file (OLE "\\xd0\\xcf" or zip "PK"
header) is kept raw as .bad and does not replace the latest. <out>/fetch-status.json records the run."""
import hashlib, json, os, re, subprocess, sys, time, html

B = "https://www.vec.vic.gov.au"
PAGE = B + "/results/2026-results/election-downloads-page"
UA = "auspol election-night reader (personal, non-commercial)"
WANT = {"postal-early": "Postal and early voting summary report", "candidates": "Candidate information spreadsheet"}


def find_links(page_html):
    """name -> (path, id, ext) for each WANT label linked on the page"""
    t = html.unescape(page_html); res = {}
    for name, label in WANT.items():
        m = re.search(r'<a[^>]+href="(/-/media/([0-9a-f]+)\.(xlsx?))"[^>]*>\s*' + re.escape(label) + r'\s*</a>', t, re.I)
        if m: res[name] = (m.group(1), m.group(2), m.group(3))
    return res


def curl(url, dest):
    r = subprocess.run(["curl", "-s", "-L", "-o", dest, "-w", "%{http_code}", "--max-time", "60", "-A", UA, url], capture_output=True, text=True)
    return r.stdout.strip()


def is_excel(b): return b[:2] == b"PK" or b[:4] == b"\xd0\xcf\x11\xe0"


def run(out, fetch=curl, pause=1.0):
    os.makedirs(os.path.join(out, "raw"), exist_ok=True)
    stamp = time.strftime("%Y%m%d_%H%M%S")
    pg = os.path.join(out, "raw", "election-downloads-page-%s.html" % stamp)
    code = fetch(PAGE, pg)
    status = {"run_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "page_http": code, "files": {}}
    raw = open(pg, "rb").read() if os.path.exists(pg) else b""
    links = find_links(raw.decode("utf-8", errors="replace")) if code == "200" else {}
    for name in WANT:
        if name not in links:
            status["files"][name] = {"found": False}
            print("VDL1! %s: no '%s' link on the downloads page (HTTP %s)" % (name, WANT[name], code)); continue
        path, mid, ext = links[name]
        time.sleep(pause)
        part = os.path.join(out, "%s.%s.part" % (name, ext))
        c = fetch(B + path, part)
        data = open(part, "rb").read() if os.path.exists(part) else b""
        ok = c == "200" and is_excel(data) and len(data) > 1000
        rawf = os.path.join(out, "raw", "%s-%s-%s.%s%s" % (name, stamp, mid, ext, "" if ok else ".bad"))
        with open(rawf, "wb") as fh: fh.write(data)
        if ok: os.replace(part, os.path.join(out, "%s.%s" % (name, ext)))
        else:
            if os.path.exists(part): os.remove(part)
            print("VDL2! %s: not taken (HTTP %s, %d bytes); the last good copy stays" % (name, c, len(data)))
        status["files"][name] = {"found": True, "media_id": mid, "url": B + path, "http": c, "bytes": len(data),
                                 "sha256": hashlib.sha256(data).hexdigest(), "raw": rawf, "used": ok}
    with open(os.path.join(out, "fetch-status.json.part"), "w", encoding="utf-8") as fh: json.dump(status, fh, indent=1)
    os.replace(os.path.join(out, "fetch-status.json.part"), os.path.join(out, "fetch-status.json"))
    print("VDL0 %s: %s" % (stamp, ", ".join("%s %s" % (k, ("ok %d bytes" % v["bytes"]) if v.get("used") else "FAILED") for k, v in status["files"].items())))
    return status


if __name__ == "__main__":
    run(sys.argv[1])
