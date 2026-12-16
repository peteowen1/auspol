# NSW 2027 Election-Night & Post-Count Freshness Checklist

Lessons baked in from the **16 Dec 2026 Victoria 2026 staleness audit** (where 5 independent loops stopped on 5 different dates: 30 Nov, 8 Dec, 9 Dec, 10 Dec, and 16 Dec, causing Broadmeadows to show a 16 Dec Greens win above an 8 Dec `final-three` panel saying Greens were cut in 12%/99%, and `live`/`what-swung`/`charts`/`videos` to stay stuck on `PAUSED`, `Provisional`, and hardcoded `Nov`).

## Already Built (Live & Tested, 16 Dec 2026)

1. **Shared election lifecycle contract in `inthegame-blog/politics/live-forecast.js`:**
   - Canonical `electionStatus(doc)` (`"pre" | "live" | "counting_week" | "final"`) with `nsw2027` registered (`start: "2027-03-27 18:00"`, `tz: "Australia/Sydney"`, `commission: "NSWEC"`).
   - `isSidecarFresh(sidecar, mainDoc, maxLagHours = 24)` blocks stale or speculative sidecars automatically whenever `status === "final"` or `sidecar` lags `mainDoc` by more than `maxLagHours`.
   - `liveNote(doc)` formats `live`, `counting_week` (no red `PAUSED` banner), and `final` (`Final NSWEC result · <date>`) cleanly and stops 60s polling once `final`.
2. **Self-guarding sidecar renderer in `inthegame-blog/politics/count-finish.js`:**
   - `countFinish.mount(..., { mainDoc })` auto-hides the speculative `"How the count could finish"` panel if `final === true` or `isSidecarFresh()` returns `false`.
3. **Pre-upload & live site integrity gate in `scripts/night_side/check_site_integrity.py` (+ `tests/test_check_site_integrity.py`):**
   - Run via `python scripts/night_side/check_site_integrity.py --election nsw2027 --live` (verified PASS on `vic2026` across 10 R2 files, 0 errors; 6/6 unit tests pass).
   - Catches sidecar stamp lag (>24h), `provisional=True` on final files, lingering `final-three` rows on final, winner disagreements across `night`/`tcp-totals`/`what-swung-seats`, live-night `final-three` contradictions on `>=99%` seats, and hardcoded wrong-month strings (`Nov` on Dec, `Mar` on Apr).

## Pre-Election Tasks Before 27 March 2027 (NSW 2027)

- [ ] **Single fail-fast bundle publisher (`set -euo pipefail`):** Build `scripts/night_side/publish_nsw2027_bundle.sh` (or `.py`) so `night`, `raw`, `tcp`, `booths`, `draw`, `what-swung`, `cards`, and `videos` all rebuild from one snapshot folder, pass `check_site_integrity.py`, and abort R2 upload if any step fails (never re-uploading old CSVs with a new stamp).
- [ ] **Twice-daily `counting_week` Windows Scheduled Task:** Register a scheduled task (`10:00am` and `5:00pm` daily from Sun 28 Mar until return of writs) that checks NSWEC for new votes or newly declared seats, runs the single fail-fast bundle with `night.status = "counting_week"`, and auto-flips to `night.status = "final"` (`night.final = true`) once all 93/93 Legislative Assembly districts are declared (plus one final pass when the 21 Legislative Council seats declare).
- [ ] **Test NSWEC parser on BOTH election-night AND final declared 2023 snapshots:** Verify `night_replay_nswec.R` and TCP/preference-distribution parsers handle NSWEC's final declared XML/HTML table structure (preventing the VEC `"Two candidate preferred results"` -> `"Preference distribution results"` silent-0-row breakage).
- [ ] **Version static `what-swung` reference inputs:** Bundle `winners_2023`, `census-wide-nsw2027`, `places-geo-nsw2027`, and `rival-forecasts` into one versioned GitHub Release (`nsw2027-night-inputs`) so post-election rebuilds weeks later never fail on missing local `external/` files.
- [ ] **Wire `status === "counting_week"` and `status === "final"` into NSW 2027 site pages:** Ensure `politics/nsw2027/live.qmd`, `seat.qmd`, `what-swung.qmd`, and `draw.qmd` read `liveForecast.electionStatus(doc)` from day 1 (zero hardcoded month names, zero 20-min `PAUSED` alarm during counting week).
- [x] **No temp-directory night scripts (completed 16 Dec 2026):** Replaced the lost election-night temp scratchpad (`mk_live2.R`) with tracked `scripts/night_side/upper_live_blend.R`, updated `scripts/night_side/launchers/live_upperfc2.sh` to use repo-relative paths, and added `upper_live` vs `raw_upper` lag enforcement to `scripts/night_side/check_site_integrity.py`. For NSW 2027, every live/counting-week estimator must be committed under `scripts/night_side/` before election night — never run production feeds out of `AppData/Local/Temp/`.
