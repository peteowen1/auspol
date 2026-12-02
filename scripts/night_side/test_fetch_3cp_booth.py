"""Offline test of fetch_3cp_booth.py (no network): python -I scripts/night_side/test_fetch_3cp_booth.py"""
import os, sys, tempfile, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fetch_3cp_booth as F

PAGE = '<p><a href="/-/media/%s.xlsx">3CP results by voting centre</a> </p>'
with tempfile.TemporaryDirectory() as d:
    pages, out = os.path.join(d, "pages"), os.path.join(d, "out"); os.makedirs(pages)
    open(os.path.join(pages, "ivanhoe.html"), "w").write(PAGE % "ca49d4e635004519badccec79306281e")
    open(os.path.join(pages, "williamstown.html"), "w").write(PAGE % "6877fff415d3474d876f626aa03e74c8")
    open(os.path.join(pages, "kew.html"), "w").write("<p>Two candidate preferred results</p>")
    assert F.links(pages) == {"ivanhoe": ("/-/media/ca49d4e635004519badccec79306281e.xlsx", "ca49d4e635004519badccec79306281e"),
                              "williamstown": ("/-/media/6877fff415d3474d876f626aa03e74c8.xlsx", "6877fff415d3474d876f626aa03e74c8")}
    calls = []
    def good(url, dest):
        calls.append(url); open(dest, "wb").write(b"PK" + b"x" * 2000); return "200"
    st = F.run(pages, out, fetch=good, pause=0)
    assert len(calls) == 2 and all(v["used"] for v in st["seats"].values())
    assert os.path.exists(os.path.join(out, "ivanhoe-3cp-by-centre.xlsx")) and len(os.listdir(os.path.join(out, "raw"))) == 2
    assert not [f for f in os.listdir(out) if f.endswith(".part")]
    # a failed fetch keeps the last good file and stores the bad response raw
    def bad(url, dest):
        open(dest, "wb").write(b"<html>Access denied</html>"); return "403"
    st = F.run(pages, out, fetch=bad, pause=0)
    assert not st["seats"]["ivanhoe"]["used"]
    assert open(os.path.join(out, "ivanhoe-3cp-by-centre.xlsx"), "rb").read()[:2] == b"PK"
    assert any(f.endswith(".bad") for f in os.listdir(os.path.join(out, "raw")))
    # the VEC drops Williamstown's three-candidate count: its file is retired, Ivanhoe's stays
    # (a 503 body or a half-written page is NOT a withdrawal: the workbook is kept)
    open(os.path.join(pages, "williamstown.html"), "w").write("<html>503 Service Unavailable</html>")
    st = F.run(pages, out, fetch=good, pause=0)
    assert st["retired"] == [] and os.path.exists(os.path.join(out, "williamstown-3cp-by-centre.xlsx"))
    # a real results page without the link: kept the first run, retired when it is missing on the second
    open(os.path.join(pages, "williamstown.html"), "w").write("<h1>Williamstown District results</h1><p>Two candidate preferred results</p>")
    st = F.run(pages, out, fetch=good, pause=0)
    assert st["retired"] == [] and st["missing"] == ["williamstown"] and os.path.exists(os.path.join(out, "williamstown-3cp-by-centre.xlsx"))
    st = F.run(pages, out, fetch=good, pause=0)
    assert st["retired"] == ["williamstown"] and not os.path.exists(os.path.join(out, "williamstown-3cp-by-centre.xlsx"))
    assert os.path.exists(os.path.join(out, "ivanhoe-3cp-by-centre.xlsx"))
    # a seat whose page is missing (not re-read this cycle) is NOT retired
    os.remove(os.path.join(pages, "ivanhoe.html")); st = F.run(pages, out, fetch=good, pause=0)
    assert st["retired"] == [] and os.path.exists(os.path.join(out, "ivanhoe-3cp-by-centre.xlsx"))
    assert json.load(open(os.path.join(out, "fetch-status.json")))["seats"] == {}
print("test_fetch_3cp_booth: all passed")
