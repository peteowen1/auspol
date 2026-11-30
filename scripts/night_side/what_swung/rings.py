"""Who wins each ring around Melbourne (Victoria 2026, count still provisional). Pete, 29 Nov 2026.
  python -I scripts/night_side/what_swung/rings.py
Election-day voting centres are sorted by great-circle distance from the Melbourne GPO and cut into rings that each hold
about the same number of election-day votes (a centre is never split; centres at the same distance stay together).
Reads C:/night28/swung/booth-raw-vic2026.csv and what-swung-booths-vic2026.csv; writes what-swung-rings-vic2026.csv/.json
in C:/night28/swung/. Prints the table and the checks."""
import csv, json, math, collections, datetime

RAW = "C:/night28/swung/booth-raw-vic2026.csv"
BOO = "C:/night28/swung/what-swung-booths-vic2026.csv"
OUT = "C:/night28/swung/what-swung-rings-vic2026"
GPO = (-37.8136, 144.9631)
PARTIES = ["ALP", "LNP", "GRN", "ONP", "IND", "OTH"]
NAME = {"ALP": "Labor", "LNP": "Coalition", "GRN": "Greens", "ONP": "One Nation", "IND": "Independent", "OTH": "Other"}
KEY22 = {"ALP": "fp_alp_2022", "LNP": "fp_lnp_2022", "GRN": "fp_grn_2022", "ONP": "fp_onp_2022", "IND": "fp_ind_2022"}
KEY26 = {k: v.replace("2022", "2026") for k, v in KEY22.items()}


def hav(lat, lon):
    la1, lo1, la2, lo2 = map(math.radians, (GPO[0], GPO[1], lat, lon))
    a = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2 * 6371.0088 * math.asin(math.sqrt(a))


def pclass(k):
    return "OTH" if k in ("OTH", "OTH_RIGHT") else k


def fnum(x):
    return float(x) if x not in ("", None) else 0.0


# ---- load
R = list(csv.DictReader(open(RAW, encoding="utf-8")))
snapshot = R[0]["snapshot"]
all_votes = sum(int(fnum(r["votes"])) for r in R)
ord_votes_all = sum(int(fnum(r["votes"])) for r in R if r["booth_type"] == "ordinary")
cen = collections.defaultdict(lambda: collections.Counter())
for r in R:
    if r["booth_type"] == "ordinary":
        cen[(r["district"], r["booth"])][pclass(r["kls"])] += int(fnum(r["votes"]))
B = {}
for b in csv.DictReader(open(BOO, encoding="utf-8")):
    if b["booth_type"] == "ordinary":
        B[(b["district"], b["booth"])] = b

C = []   # centres with coordinates
nocoord = []
for k, cnt in cen.items():
    b = B.get(k)
    if b is None or b["lat"] in ("", None) or b["lon"] in ("", None):
        nocoord.append((sum(cnt.values()), k))
        continue
    C.append({"key": k, "district": k[0], "name": k[1], "d": hav(fnum(b["lat"]), fnum(b["lon"])), "cnt": cnt,
              "votes": sum(cnt.values()), "b": b, "matched": b["matched_2022"].strip().upper() == "TRUE"})
C.sort(key=lambda c: (c["d"], c["district"], c["name"]))
TOTC = sum(c["votes"] for c in C)


def cut(n):
    """Split the distance-sorted centres into n groups of near-equal votes; tied distances stay together."""
    groups = []                                    # list of lists of centres at an identical distance
    for c in C:
        if groups and abs(groups[-1][0]["d"] - c["d"]) < 1e-9:
            groups[-1].append(c)
        else:
            groups.append([c])
    cum, s = [], 0
    for g in groups:
        s += sum(c["votes"] for c in g)
        cum.append(s)
    cuts, prev = [], 0
    for k in range(1, n):
        target = k * TOTC / n
        best = min(range(prev, len(groups) - (n - k)), key=lambda i: abs(cum[i] - target))
        cuts.append(best + 1)
        prev = best + 1
    cuts.append(len(groups))
    rings, lo = [], 0
    for hi in cuts:
        rings.append([c for g in groups[lo:hi] for c in g])
        lo = hi
    return rings


def share(cnt):
    t = sum(cnt.get(p, 0) for p in PARTIES)
    return {p: 100.0 * cnt.get(p, 0) / t for p in PARTIES}


def summarise(rings):
    out = []
    for i, g in enumerate(rings):
        cnt = collections.Counter()
        for c in g:
            cnt.update(c["cnt"])
        sh = share(cnt)
        order = sorted(PARTIES, key=lambda p: -cnt[p])
        m = [c for c in g if c["matched"]]
        mv26 = sum(fnum(c["b"]["votes_2026"]) for c in m)
        mv22 = sum(fnum(c["b"]["votes_2022"]) for c in m)
        s22 = {p: sum(fnum(c["b"][KEY22[p]]) * fnum(c["b"]["votes_2022"]) for c in m) / mv22 for p in KEY22} if mv22 else {}
        s26 = {p: sum(fnum(c["b"][KEY26[p]]) * fnum(c["b"]["votes_2026"]) for c in m) / mv26 for p in KEY26} if mv26 else {}
        for s in (s22, s26):
            if s:
                s["OTH"] = 100 - sum(s[p] for p in KEY22)    # Other = the rest (oth + oth_right), so shares sum to 100
        first22 = max(s22, key=s22.get) if s22 else None
        big = sorted(g, key=lambda c: -c["votes"])[:4]
        out.append({"ring": i + 1, "n_centres": len(g), "votes": sum(c["votes"] for c in g), "d_min": g[0]["d"], "d_max": g[-1]["d"],
                    "cnt": cnt, "share": sh, "first": order[0], "second": order[1], "lead": sh[order[0]] - sh[order[1]],
                    "examples": [{"centre": c["name"], "district": c["district"], "votes": c["votes"]} for c in big],
                    "matched_centres": len(m), "matched_vote_share": 100.0 * sum(c["votes"] for c in m) / sum(c["votes"] for c in g),
                    "s22": s22, "s26": s26, "change": {p: s26[p] - s22[p] for p in s22} if s22 and s26 else {}, "first22": first22})
    for i, r in enumerate(out):                      # contiguous published boundaries: midpoints between rings
        r["km_from"] = 0.0 if i == 0 else (out[i - 1]["d_max"] + r["d_min"]) / 2
        r["km_to"] = (r["d_max"] + out[i + 1]["d_min"]) / 2 if i < len(out) - 1 else r["d_max"]
    return out


def jr(r, full=True):
    d = {"ring": r["ring"], "km_from": round(r["km_from"], 2), "km_to": round(r["km_to"], 2), "nearest_centre_km": round(r["d_min"], 2),
         "furthest_centre_km": round(r["d_max"], 2), "centres": r["n_centres"], "votes": r["votes"],
         "first": NAME[r["first"]], "second": NAME[r["second"]], "lead_points": round(r["lead"], 1)}
    for p in PARTIES:
        d["votes_" + NAME[p].lower().replace(" ", "_")] = r["cnt"][p]
        d["share_" + NAME[p].lower().replace(" ", "_")] = round(r["share"][p], 1)
    d["matched_centres"] = r["matched_centres"]
    d["matched_vote_share"] = round(r["matched_vote_share"], 1)
    d["first_2022"] = NAME[r["first22"]] if r["first22"] else None
    for p in PARTIES:
        n = NAME[p].lower().replace(" ", "_")
        d["share_%s_2022_matched" % n] = round(r["s22"][p], 1) if r["s22"] else None
        d["share_%s_2026_matched" % n] = round(r["s26"][p], 1) if r["s26"] else None
        d["change_%s" % n] = round(r["change"][p], 1) if r["change"] else None
    d["examples"] = "; ".join("%s (%s)" % (e["centre"], e["district"]) for e in r["examples"])
    return d


rings10 = summarise(cut(10))
rings20 = summarise(cut(20))


def crossover(rs, a, b):
    """Moving outward, the first ring where a's share exceeds b's: returns the ring's km range."""
    for r in rs:
        if r["share"][a] > r["share"][b]:
            return {"ring": r["ring"], "km_from": round(r["km_from"], 1), "km_to": round(r["km_to"], 1),
                    "share_%s" % NAME[a].lower().replace(" ", "_"): round(r["share"][a], 1),
                    "share_%s" % NAME[b].lower().replace(" ", "_"): round(r["share"][b], 1)}
    return None


cross = {"method": "20 rings of about 5% of election-day votes each; the first ring, moving outward from the GPO, where the share is higher. "
                   "The distance given is that ring's inner edge to outer edge in km, so the crossover lies in that band.",
         "one_nation_passes_greens": crossover(rings20, "ONP", "GRN"), "one_nation_passes_labor": crossover(rings20, "ONP", "ALP")}

# ---- note
NOTE = ("Election-day voting centres only: %s of the %s votes counted so far (%.1f%%). Early and postal votes have no location and are not in any ring. "
        "Rings hold about a tenth of those election-day votes each, cut by distance from the Melbourne GPO. "
        "The 2022 comparison uses only voting centres that existed in both elections (matched centres); the share of each ring's votes covered is given per ring. "
        "'First' means first on first-preference votes in that ring, not a seat result. The count is provisional.") % (
    format(ord_votes_all, ","), format(all_votes, ","), 100.0 * ord_votes_all / all_votes)
meta = {"election": "Victoria 2026", "kind": "rings", "counted_as_at": snapshot, "built_at": datetime.datetime.now().isoformat(timespec="seconds"),
        "provisional": True, "note": NOTE, "gpo": list(GPO), "rings": [jr(r) for r in rings10], "rings20": [jr(r) for r in rings20], "crossovers": cross,
        "election_day_votes_all": ord_votes_all, "election_day_votes_with_coordinates": TOTC, "all_votes_counted": all_votes}
json.dump(meta, open(OUT + ".json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)
rows = [jr(r) for r in rings10]
with open(OUT + ".csv", "w", encoding="utf-8", newline="") as fh:
    w = csv.DictWriter(fh, fieldnames=list(rows[0].keys()))
    w.writeheader(); w.writerows(rows)

# ---- print
print("snapshot", snapshot, "| all votes", format(all_votes, ","), "| election-day", format(ord_votes_all, ","),
      "(%.1f%%)" % (100.0 * ord_votes_all / all_votes), "| centres with coordinates", len(C), "votes", format(TOTC, ","))
print("\nRing  km range     centres   votes   " + "  ".join("%-6s" % NAME[p][:6] for p in PARTIES) + "  first (lead)   first 2022   matched")
for r in rings10:
    print("%-4d %5.1f-%-6.1f %6d %8s   %s  %-10s %4.1f  %-10s  %d centres, %.0f%% of votes" % (
        r["ring"], r["km_from"], r["km_to"], r["n_centres"], format(r["votes"], ","),
        "  ".join("%5.1f " % r["share"][p] for p in PARTIES), NAME[r["first"]], r["lead"], NAME[r["first22"]] if r["first22"] else "-",
        r["matched_centres"], r["matched_vote_share"]))
print("\nExamples:")
for r in rings10:
    print(" ring %d: %s" % (r["ring"], "; ".join("%s (%s, %s)" % (e["centre"], e["district"], format(e["votes"], ",")) for e in r["examples"])))
print("\n2022 vs 2026 on matched centres (Labor, Coalition, Greens, One Nation, Independent, Other; points change):")
for r in rings10:
    print(" ring %d 2022 %s | change %s" % (r["ring"], " ".join("%5.1f" % r["s22"][p] for p in PARTIES), " ".join("%+5.1f" % r["change"][p] for p in PARTIES)))
print("\nCrossovers:", json.dumps(cross, indent=1))

print("\n==== CHECKS ====")
ok = lambda b: "PASS" if b else "FAIL"
sv = sum(r["votes"] for r in rings10)
print("1 ring votes sum %s == centres-with-coordinates total %s: %s" % (format(sv, ","), format(TOTC, ","), ok(sv == TOTC)))
nc = sum(v for v, _ in nocoord)
print("  election-day votes at centres WITHOUT coordinates: %s (%d centres, %.2f%% of election-day); largest: %s" % (
    format(nc, ","), len(nocoord), 100.0 * nc / ord_votes_all, "; ".join("%s / %s %s" % (k[1], k[0], format(v, ",")) for v, k in sorted(nocoord, reverse=True)[:5]) or "none"))
print("  reconciliation: %s + %s = %s vs raw election-day %s: %s" % (format(TOTC, ","), format(nc, ","), format(TOTC + nc, ","), format(ord_votes_all, ","), ok(TOTC + nc == ord_votes_all)))
sh = [100.0 * r["votes"] / TOTC for r in rings10]
print("2 ring sizes %% of votes: %s -> %s" % (" ".join("%.1f" % s for s in sh), ok(all(8 <= s <= 12 for s in sh))))
print("3 shares sum to 100 in every ring (max error %.3f): %s" % (max(abs(sum(r["share"].values()) - 100) for r in rings10), ok(all(abs(sum(r["share"].values()) - 100) < 0.01 for r in rings10))))
print("4a innermost ring first party is Greens (%s): %s" % (NAME[rings10[0]["first"]], ok(rings10[0]["first"] == "GRN")))
print("4b One Nation share rises inner -> outer (%.1f -> %.1f): %s" % (rings10[0]["share"]["ONP"], rings10[-1]["share"]["ONP"], ok(rings10[-1]["share"]["ONP"] > rings10[0]["share"]["ONP"])))
print("4c outermost ring led by Coalition or One Nation (%s): %s" % (NAME[rings10[-1]["first"]], ok(rings10[-1]["first"] in ("LNP", "ONP"))))
print("4d Labor below 30%% in every ring (max %.1f): %s" % (max(r["share"]["ALP"] for r in rings10), ok(all(r["share"]["ALP"] < 30 for r in rings10))))
# independent recomputation straight from the raw rows with a different code path
for ri, party in ((0, "GRN"), (9, "ONP")):
    r = rings10[ri]
    keys = {c["key"] for c in cut(10)[ri]}
    num = den = 0
    for row in R:
        if row["booth_type"] == "ordinary" and (row["district"], row["booth"]) in keys:
            v = int(fnum(row["votes"])); den += v
            if row["kls"] == party:
                num += v
    print("5 ring %d %s share: ring table %.3f vs raw-file recompute %.3f (%d/%d): %s" % (ri + 1, NAME[party], r["share"][party], 100.0 * num / den, num, den, ok(abs(100.0 * num / den - r["share"][party]) < 1e-9)))
print("\nwrote", OUT + ".csv", OUT + ".json")
