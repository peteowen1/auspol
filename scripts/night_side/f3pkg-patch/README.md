# f3pkg: the final-three capture copy of the package

Status as at 2 Dec 2026: live. Rebuilt from dev 864bff23 at 10am, 2 Dec.

The site's Final three and Final two bars read `auspol/night/final-three-vic2026.json`. The live loop does not write that file.
A separate capture loop writes it:

- `launchers/live_f3.sh` runs `night_loop_f3.R` (this folder's parent; the running copy is
  `external/reference/benchmarks/vic2026-night/night_loop_f3.R`) about every 9 minutes, one fresh Rscript per cycle.
- `night_loop_f3.R` loads a COPY of the package, `C:/night28/f3pkg` (override with `F3PKG_DIR`). The copy carries the patches in this folder.
- `f3_extract.py` turns the run's night JSON into `C:/night28/f3/final-three-vic2026.json`.
- `live_f3.sh` then uploads that file to R2 with wrangler, on every good cycle.

**The copy does not update itself.** The first copy was made on 29 Nov and stayed in place until 2 Dec. It lacked that morning's
three-candidate fixes, so it showed Ivanhoe as Coalition v Labor 93% while the count and the live model had Liberal v Greens
0.90. `check_model_v_count.py` now flags this (MVC5): the file is older than 30 minutes, or a seat with a counted 3CP has a
different party out third than the count.

## The patches (all read-only: no seat's numbers may change)

| Patch | What it adds |
|-------|--------------|
| `seat_sim_core.cpp.patch` | The classes and votes alive when the count reaches four and three candidates. These are returned as one nested list, `f3cap`, because Rcpp's `List::create` takes at most 20 arguments. Dev's own `keep_stages` capture is left as it is. |
| `seat_sim.R.patch` | Passes `f3cap` out as `sim$final3`. |
| `htv_flow.R.patch` | `htv_mix_sims()` mixes `final3` rows the same way it mixes `tcp_winner`. Without it, the card-mixed draws take their final three from the first card run only. |
| `night_runner.R.patch` | Adds `final_three` and `count_stages` to each seat in the JSON, plus the two helper functions that build them. |

## Rebuilding after any change to R/, src/ or NAMESPACE that the live loop has picked up

1. Back up the current copy: `cp -a C:/night28/f3pkg C:/night28/f3pkg-backup-<date>`.
2. Build a new copy: `bash scripts/night_side/f3pkg-patch/rebuild_f3pkg.sh C:/dev/auspol C:/night28/f3pkg-new`. It copies R/, NAMESPACE,
   DESCRIPTION, inst/ and src/ as one set from the checkout the live loop runs. Then it applies the patches and writes the commit to
   `F3PKG-SOURCE.txt`. If a patch no longer applies (`F3P3!`), re-do its hunks by hand in the new copy. Then regenerate the patch
   with `diff -u --label <path> --label <path>`, using LF-normalised copies of the dev file and the patched file.
3. Compile it during the capture loop's 7-minute sleep, which starts right after a `MODELCAP` line in `C:/night28/modelcap.log`:
   `devtools::load_all("C:/night28/f3pkg-new")` in a script file. This takes about 30 s.
4. Prove it is read-only. Run one cycle by hand with `F3PKG_DIR=C:/night28/f3pkg-new`, with `MODELCAP_DIR`, `--out` and
   `--archive` all pointed at a scratch folder and the launcher's other flags unchanged. Then compare the scratch JSON with
   `C:/night28/forecast-night.json` for the same `snapshot_stamp`. **Every seat must be identical except `final_three` and
   `count_stages`** (same seed, state and inputs). Run `f3_extract.py` into a scratch file and check the seats with a counted 3CP.
5. Swap it in right after a `MODELCAP` line, while no f3 Rscript is running:
   `mv C:/night28/f3pkg C:/night28/f3pkg-prev-<date> && mv C:/night28/f3pkg-new C:/night28/f3pkg`.
   The next cycle picks it up. Check its `F3` and `MODELCAP` lines and the seats in the new file.

## Settings must match the live take

The side run is only useful if it is the live model run with the capture added. `night_loop_f3.R` therefore forces the
current live take's flags and environment variables itself, whatever the running launcher passes. On 2 Dec that was take 12:
`--tcp-pair-cal=fitted`, `NIGHT_FLOW_GROUP_FILE`, `NIGHT_COUNTED_EXPECTED=1`, `NIGHT_TCP_SEAT_TOTALS`, `NIGHT_TCP_3CP_BOOTH=1`
and `NIGHT_TCP_3CP_BOOTH_DIR`. The launcher started on 29 Nov still passes take 8's `--tcp-pair-cal=off`.
**When a new live take changes a flag or an environment variable, change it in `night_loop_f3.R` too**, and rebuild the copy
if the take also brought new code. The state file is the live loop's own copy, `C:/night28/night-state-vic-2026.rds`.
