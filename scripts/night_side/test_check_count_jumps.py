"""Offline test of check_count_jumps.py: python -I scripts/night_side/test_check_count_jumps.py"""
import os, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_count_jumps as C

def page(evc2, extra=""):
    return ("<table><tr><td>Early voting centres</td></tr><tr><td>Benambra - EVC 1</td><td>5,724</td><td>5,818</td><td>0</td><td>781</td><td>12,323</td></tr>"
            "<tr><td>Benambra - EVC 2</td>" + "".join("<td>%s</td>" % x for x in evc2) + "</tr>" + extra + "</table>")

with tempfile.TemporaryDirectory() as d:
    def snap(stamp, evc2, extra=""):
        os.makedirs(os.path.join(d, stamp), exist_ok=True)
        open(os.path.join(d, stamp, "benambra-2cp.html"), "w").write(page(evc2, extra))
    snap("s1", ["4,318", "5,210", "1", "450", "9,979"])
    snap("s2", ["5,020", "4,511", "0", "468", "9,999"])          # the real Benambra move: +702 / -699, total +20
    snap("s3", ["5,020", "4,511", "0", "468", "9,999"])          # unchanged
    snap("s4", ["5,420", "4,811", "0", "500", "10,731"], "<tr><td>Postal votes</td><td>0</td><td>0</td><td>0</td><td>0</td><td>0</td></tr>")  # votes ADDED only
    j = C.jumps(d, ["s1", "s2"])
    assert len(j) == 1 and j[0]["row"] == "Benambra - EVC 2" and 650 <= j[0]["moved"] <= 750, j
    assert C.jumps(d, ["s2", "s3"]) == []
    assert C.jumps(d, ["s3", "s4"]) == [], "votes added to a row are not a redistribution"
    assert C.unexplained([10, 10, 20], [10, 10, 20]) == 0 and C.unexplained([1, 2], [1, 2, 3]) == 0
    assert C.unexplained([5, 5, 5, 15], [9, 7, 6, 22]) == 0, "all columns up: added votes"
    assert C.unexplained([4318, 5210, 1, 450, 9979], [5020, 4511, 0, 468, 9999]) == 700
    # run twice: a jump is reported once
    out = os.path.join(d, "out"); os.makedirs(out)
    import io, contextlib
    argv = ["x", "--web", d, "--out", out, "--back", "3"]
    def run():
        buf = io.StringIO(); sys.argv = argv
        with contextlib.redirect_stdout(buf): C.main()
        return buf.getvalue()
    first, second = run(), run()
    assert "JMP1!" in first and "JMP1!" not in second and "JMP0" in second, (first, second)
print("test_check_count_jumps: all passed")
