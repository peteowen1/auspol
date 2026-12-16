"""Turn a what-swung CSV into the JSON the site reads, and upload both. python -I publish.py <csv> <kind> <key stem> <note> [dictionary csv]
JSON: {election, kind, built_at, counted_as_at, provisional, note, columns: [{name, label, unit}], rows: [...]}"""
import csv, json, sys, time, subprocess, os, re
src, kind, stem, note = sys.argv[1:5]; dic = sys.argv[5] if len(sys.argv) > 5 else None
rows = list(csv.DictReader(open(src, encoding="utf-8")))
def num(v):
    if v in ("", "NA"): return None
    if v in ("TRUE", "FALSE"): return v == "TRUE"
    try: f = float(v); return int(f) if f.is_integer() and "." not in v and "e" not in v.lower() else f
    except ValueError: return v
rows = [{k: num(v) for k, v in r.items()} for r in rows]
lab = {}
if dic and os.path.exists(dic):
    for r in csv.DictReader(open(dic, encoding="utf-8")): lab[r["column"]] = (r["meaning"], r["unit"])
P = {"alp": "Labor", "lnp": "Coalition", "grn": "Greens", "onp": "One Nation", "ind": "independents", "oth_right": "minor right parties", "oth": "other parties"}
def auto(c):
    m = re.match(r"fp_(alp|lnp|grn|onp|ind|oth_right|oth)_(2022|2026)$", c)
    if m: return (f"First-preference vote for {P[m[1]]}, {m[2]}" + (" (votes counted so far)" if m[2] == "2026" else " (final)"), "percent")
    m = re.match(r"swing_(alp|lnp|grn|onp|ind|oth_right|oth)$", c)
    if m: return (f"Change in first-preference vote for {P[m[1]]}, 2026 so far minus 2022 final (raw: part-count against full count)", "points")
    m = re.match(r"mswing_(alp|lnp|grn|onp|ind|oth_right|oth)$", c)
    if m: return (f"Like-for-like change in first-preference vote for {P[m[1]]}: the same booths and vote types in both years", "points")
    m = re.match(r"mbase_(alp|lnp|grn|onp|ind|oth_right|oth)$", c)
    if m: return (f"The 2022 first-preference vote for {P[m[1]]} that its like-for-like change is measured from: the same booths and vote types, same weighting (mbase + mswing = the 2026 like-for-like share)", "percent")
    return None
out_cols = []
for c in rows[0].keys():
    a = lab.get(c) or auto(c)
    out_cols.append({"name": c, "label": a[0] if a else None, "unit": a[1] if a else None})
lf = os.environ.get("WS_LABELS_FILE", ""); extra = json.load(open(lf, encoding="utf-8")) if lf else {}
for oc in out_cols:
    if oc["name"] in extra: oc["label"], oc["unit"] = extra[oc["name"]]
stamp = os.environ.get("WS_STAMP", "")
is_final = os.environ.get("WS_FINAL", "") == "1"
doc = {"election": "vic2026", "kind": kind, "built_at": time.strftime("%Y-%m-%dT%H:%M:%S+1100"), "counted_as_at": stamp, "provisional": (not is_final),
       "note": note, "n_rows": len(rows), "columns": out_cols, "rows": rows}
js = os.path.splitext(src)[0] + ".json"; json.dump(doc, open(js, "w", encoding="utf-8"), separators=(",", ":"))
for f, ct in ((js, "application/json"), (src, "text/csv")):
    key = f"inthegame-data/auspol/what-swung/{stem}{os.path.splitext(f)[1]}"
    for _try in range(3):   # an upload that fails is tried again (29 Nov 5:55pm: three in a row failed and the page kept the older files)
        r = subprocess.run(["wrangler", "r2", "object", "put", key, "--file", f, "--content-type", ct, "--cache-control", "public, max-age=300", "--remote"], capture_output=True, text=True, encoding="utf-8", errors="replace", shell=True, cwd=os.path.dirname(os.path.abspath(f)))
        if "Upload complete" in ((r.stdout or "") + (r.stderr or "")): break
        time.sleep(4)
    print(key, os.path.getsize(f), "bytes:", "Upload complete" if "Upload complete" in ((r.stdout or "") + (r.stderr or "")) else "UPLOAD FAILED " + ((r.stdout or "") + (r.stderr or ""))[-200:].encode("ascii", "replace").decode())
print("unlabelled columns:", [c["name"] for c in out_cols if not c["label"]])
