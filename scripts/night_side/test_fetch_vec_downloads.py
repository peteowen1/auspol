"""Offline test of fetch_vec_downloads.py: python -I scripts/night_side/test_fetch_vec_downloads.py"""
import os, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fetch_vec_downloads as F

PAGE = ('<li><a href="/-/media/19326aa361284a49a69b08194421da96.xlsx">Voting locations spreadsheet</a></li> '
        '<li><a href="/-/media/f487c2abe7274ed4b5bb60daa2b001ad.xls">Candidate information spreadsheet</a> | '
        '<a href="/-/media/958b669c22504a06b0c5af2e4d461a3d.pdf">candidate information PDF</a></li> '
        '<li><a href="/-/media/f700d051774e42838d13284696b32d85.xls">Postal and early voting summary report</a></li>')
assert F.find_links(PAGE) == {"postal-early": ("/-/media/f700d051774e42838d13284696b32d85.xls", "f700d051774e42838d13284696b32d85", "xls"),
                              "candidates": ("/-/media/f487c2abe7274ed4b5bb60daa2b001ad.xls", "f487c2abe7274ed4b5bb60daa2b001ad", "xls")}
with tempfile.TemporaryDirectory() as d:
    def good(url, dest):
        open(dest, "wb").write(PAGE.encode() if url == F.PAGE else b"\xd0\xcf\x11\xe0" + b"x" * 5000); return "200"
    st = F.run(d, fetch=good, pause=0)
    assert all(v["used"] for v in st["files"].values()) and os.path.exists(os.path.join(d, "postal-early.xls"))
    def bad_file(url, dest):
        open(dest, "wb").write(PAGE.encode() if url == F.PAGE else b"<html>404</html>"); return "200" if url == F.PAGE else "404"
    st = F.run(d, fetch=bad_file, pause=0)
    assert not st["files"]["candidates"]["used"] and open(os.path.join(d, "candidates.xls"), "rb").read()[:2] == b"\xd0\xcf"
    def no_link(url, dest):
        open(dest, "wb").write(b"<html>page changed</html>"); return "200"
    st = F.run(d, fetch=no_link, pause=0)
    assert st["files"]["postal-early"] == {"found": False} and os.path.exists(os.path.join(d, "postal-early.xls"))
    assert not [f for f in os.listdir(d) if f.endswith(".part")]
print("test_fetch_vec_downloads: all passed")
