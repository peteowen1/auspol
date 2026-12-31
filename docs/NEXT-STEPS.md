# auspol — work queue

Open state only. Narrative lives in `docs/archive/backlog/journal-*.md` (the hub as
it stood before the 2026-09-19 rewrite: `archive/backlog/journal-2026-09-19-hub-snapshot.md`;
closed items of 7-19 Oct, verbatim: `archive/backlog/journal-2026-10-07-to-2026-10-15.md`).
Decisions: `docs/DECISIONS.md`. Every seat verdict: `docs/SEAT-REGISTRY.md`.
Pete's requests: `docs/PETE-ASKED-FOR.md`. Rewritten 2026-09-19 21:30; slimmed 2026-10-19.

## ACTIVE — NSW 2027 (Sat 13 Mar 2027, 10 weeks out)

- **DONE 31 Dec 2026 (SHIPPED on Pete's OK): Wave 11.3 full 20k-sim rebuild & `shipped-models` promote + NSW 2027 Wikipedia candidate refresh (`226 -> 234`).** Cleared the Jan 3 `shipped-models/MANIFEST.json` staleness gate (`age = 0` days, `promoted_at = 2026-12-31`) and eliminated all `models_flag_drift` (`0` drift: `AUSPOL_LEVEL_RECENT_METHOD_W="hier"`, `AUSPOL_ONP_FLOW_SENATE_ALL="1"`, `AUSPOL_ONP_FLOW_SENATE_OWN="0"`). Full 20k-sim Wave 11.3 rebuild (2-pass converged to `0.0000` spread/level-SD/error movement, wiring `fit_level_sd_tf.R` into `scripts/rebuild_forecasts.sh` Stage 7): **All-36 pooled LL `0.3074`** (`n = 3,018`, `88.57%` acc, down from Wave 11.2's `0.3186`), **AEF-8 LL `0.2619` vs AEF `0.3136`** (`n = 768`, `89.32%` vs `85.03%` acc, primary wRMSE `4.360` vs `5.546`, TCP MAE `3.47` vs `3.84`). Refreshed NSW 2027 Wikipedia candidates (`226 -> 234`, `+8` in `Davidson` & `Hornsby`, `14` retiring MPs, `6` verified `sitting=TRUE` MPs, `0` leaked/bogus flags; `output/candidacies.csv` `300 -> 306` NSW 2027 rows with `22,399` non-NSW2027 rows byte-identical) and BludgerTrack polls (`4,092` rows incl. `35` `nsw2027`).
- **LIVE & HARDENED 31 Dec 2026:** Added `nsw2027` to daily BludgerTrack fetch in `.github/workflows/forecast.yaml` (`--fetch=fed2028,vic2026,nsw2027`: 34 clean polls through 9 Dec 2026, +5 AE-only NSW polls upgraded to own BludgerTrack source), fixed wrong `"2027-03-27"` NSW date -> `"2027-03-13"` in `scripts/fetch_statewide_poll_samples.R`, fixed per-candidate `sitting=TRUE` parsing in `scripts/parse_wikipedia_candidates.py` (removing 4 bogus `sitting=TRUE` flags in `Orange`/`Pittwater`/`Sydney` in `nsw2027-candidates.csv`), and unified Sportsbet seat-market selection via `bk_read_sportsbet()` across benchmark scripts.
- **SA1 / AEC Donor / Teal-IND Audit (31 Dec 2026):** Booth-level SA1 Census flows were already pre-registered & refused strictly time-forward (`plans/prereg-flow-census-2026-12-01.md`: `-0.005` MAE SE `0.024` across 13 elections / 33,612 booths; raw SA1 zips also lost in 9 Dec file loss). Electorate-level Census (`output/census-features.csv`) and Climate 200/Voices endorsements (`AUSPOL_XGB_ENDORSE="1"`) are already shipped (0 `nsw2027` Climate 200/Voices endorsements announced yet — monitor ahead of late-Jan/Feb 2027). No pre-election candidate-level AEC donor or Meta Ad Library dataset exists on disk (`ausspend/aec_party_receipts.parquet` is annual post-hoc party-level).
- **LIVE & VERIFIED 27 Dec 2026 (`main` `9ced3d2d`, `Forecast refresh` daily active with `AUSPOL_PUBLISH_NSW2027=1`):** Wave 11.3 (`AUSPOL_LEVEL_RECENT_METHOD_W="hier"` + `AUSPOL_ONP_FLOW_SENATE_ALL="1"` + `AUSPOL_LIVE_LEVEL_PRED_TREND="0"` shipped Dec 19 + `vic2026` trained into primary/flow models) + refreshed NSW 2027 Wikipedia candidates (`226` across 93 seats, `14` retiring MPs, dynamic header parser) + pre-nomination retiring-MP `mp_departed` fix (`11 -> 15` seats incl. `Dubbo`, `Oatley`, `Kellyville`, `Badgerys Creek`). Non-fatal Wikipedia freshness sentinel (`scripts/check_nsw2027_wiki_freshness.py`) runs in `forecast.yaml`. Election-night rehearsal (`scripts/night_replay_nswec.R`) passed (`92.4%` at 15%, `96.7%` at 85%, `98.9%` at 100%, `48.1%` med exhaust); `nsw2027-night-inputs` tarball verified (`93` seats, `3,396` places).
- **OPEN (NSW 2027 Legislative Council / Upper House):** `scripts/build_upper_house_forecast.R` is currently `vic2026`-only (8 regions x 5 seats); NSW LC is a single 21-seat statewide STV electorate (`4.55%` quota) with `external/reference/upper-house/nsw2019` & `nsw2023` already on disk. Scope and build closer to late-Feb 2027 nominations once LC group tickets register (if Pete wants an NSW LC forecast).

## NEEDS PETE (Post-vic2026 Open Items)

- **DONE 22 Dec 2026: the `VWB10` fix and its fixture test are on dev and `main` (`2ace63a4`); the test file rerun 22 Dec, 7 passes, 0 failures. Not confirmed: that `check_like_ci.R` was run, or Eureka's odds before against after. Entry as written 9 Dec:** **LIVE AGAIN 9 Dec 2026 10:18am (down from 6:17pm Tue 8 Dec, 16 hours, "subscript out of bounds" every cycle).** Cause: the VEC emptied Eureka's two-candidate table (`C:/night28/web/20261208_181404/eureka-2cp.html`, one table, no rows) and `vec_web_parse()` read `cells[[1]]`. Fix RUNNING LIVE, UNCOMMITTED in `C:/dev/auspol-ag/R/vec_web.R` (`.vw_table_no_rows()`, message `VWB10`: that seat has no 2CP count in the snapshot); take 22 restarted itself on it (Pete's go; loop Rscript stopped by PID, the launcher's retry did the rest). First cycle `OK 20261209_100509`, 2CP 86 of 88 (was 87), uploaded 10:18:55; the JSON still stamps `8c5f896a`. ITG told. `R/vec_web.R` is identical on dev, so the same edit ports. Done when: a fixture test (one table, no rows gives no 2CP; a truncated page still stops on VWB1), committed there and on dev with `check_like_ci.R`. Not checked: Eureka's odds before against after (LNP 0.976 now). Memory 713 MB free at 9:25am: reboot before any deciding run (a reboot stops the live and side loops).
- **DONE: the Greens flow is live (take 14, since 4:33pm on 3 Dec 2026, launcher `scripts/night_side/launchers/live_take14.sh`).**
- **CHECK: the major parties' flows stay off (3 Dec 2026, 7:30pm scratch runs on the 7:12pm snapshot).** One Nation to Labor over the
  Coalition 0.039 holds (358,515 votes, 945 booths, 47 seats; seat-resampled 95% range -0.004 to 0.083) and Labor to Coalition over One
  Nation 0.84 (54,000 votes, 14 seats), but Liberal to Labor over One Nation is thin (0.06, 5 seats, range -0.04 to 0.25). Turning the
  One Nation cells on moved Clarinda (100% counted, VEC count Liberal 54.4%) from Labor 0.8% to 14% by widening the prior flow spread
  0.038 to 0.065; Broadmeadows, Bundoora and Essendon moved the same way; chamber Labor 4.36 to 4.68. Not on. Next: find why a flat
  cell widens the draws' flow spread (`fsd` in `night_apply_tcp`), and let a fully counted seat follow its count. Independents and
  others not covered. OPEN
- **Not fixed: Broadmeadows** (AussiesElect Greens 72%, ours Labor 99%): a four-way cascade with independents alive, which the
  three-survivor cells do not reach. **Greenvale** 97% on a three-way tie within 1.6 points: too sure. OPEN
- **LIVE since take 16 (5 Dec 6:20pm; take 17 adds `NIGHT_EXPECTED_BASIS=final`; take 18, 6 Dec 4:59pm, adds `NIGHT_AG_FLOW_CLASSES=OTH`), RUNNING FROM THE WORKTREE `C:/dev/auspol-ag` (branch `night-ag-flow`, `3e323599`), not this checkout:**
  `NIGHT_AG_FLOW=1` learns Labor's share over the Greens of the others' and One Nation's votes from the Labor v Greens booths. Held out: Ivanhoe 0.23 to 0.17 (count 0.13),
  Williamstown 0.23 to 0.15 (0.14). Done when: branch reviewed, merged to dev, live relaunched from `C:/dev/auspol`; then unlink the worktree's `output`/`external` junctions (JUNCTIONS-README.txt) before removing it. OPEN
- **LIVE since take 21 (6 Dec 10:16pm, `1631cbd3`, `C:/dev/auspol-ag` fast-forwarded): three-way flow and pair reach.** `NIGHT_3WAY_FLOW=1` learns where One Nation's, the others' and independents' votes end up from the VEC's three-candidate counts by voting centre (6 Dec: 0.07/0.00/0.95, 0.14/0.72/0.14, 0.21/0.64/0.15 to Labor/Greens/Liberal) and applies it in the 29 seats ending Labor, Greens, Liberal; `NIGHT_PAIR_REACH=3` stops the VEC's counted pair moving draws there when the third is within 3 points. Pete's calls. Live: Broadmeadows ALP 52.3 / GRN 47.1 (was 77.5 / 21.9), Essendon GRN 60.6 / LIB 39.2 (was LIB 88.8); Melton, Sunbury, Eureka unchanged. The One Nation number in `NIGHT_AG_FLOW` (0.12 to Labor over Greens) is contradicted by these counts and now matters only outside the 29 seats. Done when: reviewed and `check_like_ci.R` run with takes 16-21. OPEN
- **LIVE since take 22 (7 Dec 7:22am, `8c5f896a`): Labor's share to the Greens over the Liberal** (`NIGHT_GL_FLOW=1`: 0.745, seat-bootstrap se 0.086, 211 booths in 10 Greens v Liberal seats). Essendon GRN 56.4 / LIB 43.4. REVIEWED 7 Dec (two Sonnet reviewers on `c7c5e9e0..e5131190`; one Important, fixed and proven: pair reach widened to every seat when the three-way flow found nothing) and `check_like_ci.R` exit 0 (6,872 tests, package check clean) on `8c5f896a`. MERGED to `dev` 7 Dec (`2864b122`; `check_like_ci.R` exit 0 on the merged tree, 6,896 tests; a scratch cycle on it gave the branch's live output exactly). Night path checked against dev's four other-session commits 7 Dec: `night_runner.R:634` passes none of the new simulator arguments (defaults are off) and no night file reads the new switches. Pete's call 7 Dec 1:35pm: live STAYS on the worktree `C:/dev/auspol-ag` until the count is declared (other sessions edit and run jobs in `C:/dev/auspol`). Done when: count declared, live stopped or relaunched from `C:/dev/auspol`, both worktrees' junctions unlinked (JUNCTIONS-README.txt) and the worktrees removed. Then independents outside the 29 seats (Melton: Labor third by 1.2 points, Bonham says Labor passes the Liberal). OPEN
- **DONE 27 Dec 2026 (verified wired & scored):** `AUSPOL_STANDING_FLOOR=0.002` is wired into all 6 harnesses via `R/seat_state.R` (`seat_state_sim()`) and shipped in `published_flags.R` (`-0.0160` All-35 LL, `t = -3.13`, `p = 0.0017`, `29/35` wins); old `auspol-hf` worktree removed. Also restored all 25 missing untracked historical `external/elections/` & `external/reference/` CSVs from `output/candidacies.csv` (verified `max_abs_diff = 0`) and added `vic2026` to `quick_units()` (`35 -> 36` elections).
- **DONE 27 Dec 2026 (SHIPPED on Pete's call, PR #343 -> `main` `59ee2c6a` + live NSW 2027 refresh `52069730992` verified on R2 & `inthegame.blog/politics/nsw2027/`):** Promoted both `AUSPOL_LEVEL_RECENT_METHOD_W="hier"` (AEF-8 `-0.0018`, SE `0.0008`, `t = -2.25`, `6/8` wins, `wa2008` cliff cured) and `AUSPOL_ONP_FLOW_SENATE_ALL="1"` (non-Coalition `ALP v ONP` / `GRN v ONP` Senate anchors, `vic2026 -0.0037`). Live Wave 11.3 NSW 2027: **62% Hung**, Labor `44.3`, Coalition `27.6`, One Nation `10.6`, Ind `7.6`, Greens `2.9`. Screened `AUSPOL_ONP_FLOW_SENATE_OWN="1"` on AEF-8 (`768` seats, `2k` sims) -> **REFUSED** (`-0.0013` SE `0.0024`, only `3/8` wins, breached `>+0.003` guard on `sa2026 +0.0079` and `vic2026 +0.0043`; kept `"0"`). Fixed real `2022-QLD` Senate `Queensland Greens` missing-party bug (`scripts/senate_four_order.py` + per-state presence guards in `senate_cond_rates()` / `senate_onp_own_rates()`). Audited all 93 NSW 2027 seats (all 6 post-2023 by-elections, Chris Minns/Kellie Sloane leader seats, OTH primary sane at `9.8%`). [prereg hier](plans/prereg-poll-method-firm-hier-2026-12-26.md) · [prereg senate-all](plans/prereg-onp-flow-senate-all-2026-12-27.md) · [prereg senate-own](plans/prereg-onp-flow-senate-own-2026-12-27.md).
- **LIVE since take 19 (6 Dec 7:01pm, `f831aef9`, `night-final-spread` fast-forwarded into `C:/dev/auspol-ag`): absent votes kept and the late-count spread.** `NIGHT_INCLUDE_LATE=1` (the live count had dropped every absent vote, ~97,000 counted statewide) and `NIGHT_TCP_LATE_SPREAD=0.055,0.005,0.0167` (spread = unseen share x 5.5 points, measured by `C:/night28/trace_ag/late2.py`; unseen floored by `night_unseen_known()`). Pete's call on the 5pm scratch: Prahran LIB 80 to 97, Benambra LIB 55 to 91; the 5-95% band held the count in 67 of 67 seats at 1.5 points wide (4.0 before). Postal formal rate 0.96 is a starting value. Second worktree `C:/dev/auspol-fc` has junctions too (JUNCTIONS-README.txt). Done when: reviewed and `check_like_ci.R` run with the take 16 item, and the older snapshots rerun with absents in. OPEN
- **LIVE since take 15 (4 Dec 10:43am): per-seat early and postal votes** at `count_cover.by_type` (`early` / `postal`: `counted`, `expected_prev`,
  `vec_taken` / `vec_returned`, plus `vec_as_at`); 88 of 88 seats. Launcher `live_take15.sh`. Done when: ITG confirms their page reads it, and the by_type code passes review-gate and `check_like_ci.R` before a PR to `main`. OPEN

- **WALK WITH PETE: iterated preference flows (his idea, 29 Nov 11:05pm; register entry same date).** When a pair's own
  flow cell is thin or missing, build it from the three-way cell by passing the third party's share on the way that party's
  own votes split, instead of the fallback table. Start from `C:/night28/swung/flow-iterate-vic2026.csv`
  (`scripts/night_side/what_swung/flow_iterate.R`). Walk 4-5 rows in plain words before fitting anything: Greens to Coalition
  v One Nation (50.8 table, 60.5 iterated, about 84 counted), Coalition to Labor v Greens (41.1 on 8 contests, 54.5),
  One Nation to Labor v Greens (49.7 on 1 contest, 44.3), and the two measured cells where iteration overshoots (truth
  between rescale and iterated). Open design question for him: the blend weight between rescale and iterated, as a prior
  shrunk toward the direct cell by its votes (no cliff). Then score it on Victoria 2026's distributions when the VEC
  publishes them, and time-forward on past elections. Done when: walked, his call recorded, a switch in
  `published_flags.R`, six harnesses measured.
  Same walk, 30 Nov 7:10am, Pete: "surely we should always have a baseline and a shift and the confidence in the shift
  for that election grows over time". Design to bring: every pair's flow = history baseline + ONE shift per election, the
  shift starting at 0 with a prior spread sized from how much past elections' shifts varied, and pulled toward this
  count's measured shift as counted seats accumulate (partial pooling, no switch-on point). Applies at EVERY exclusion, not
  only the final two (the 30 Nov night-model change did it by hand). Points v logit: tested on this count with
  `PF_COMPARE=1 python -I scripts/night_side/what_swung/pair_flows.py` -- a tie (leave-one-seat-out gaps 2.52 v 2.62,
  0.85 v 0.87, 3.42 v 3.41, 4.11 v 4.11 points); logit recommended because it cannot leave 0-100 and needs no cap.
  **WALKED 30 Nov ~7:30am; Pete's calls (AskUserQuestion):** (1) shift: each pair its own, SHRUNK toward a party-pull
  model (one pull per party per election, pair shift = gap; pulls alone fail: this count implies +0.54 logit for
  Coalition v One Nation against +1.35 measured). (2) thin-cell baseline, his words: "Both? Test what works best -- weight
  different types as well? Eg ... early greens to ON didn't predict future flows well (probably cause early elimination
  is from less predictive voters or something?) Can weight off number of votes flowing as well ... come up with a good
  system best you can": so fit, time-forward on past elections, a blend of direct / rescaled / iterated with weights
  allowed to depend on the cell type (how early the exclusion, which party, how many votes flow) and on contest count.
  (3) carry part of an election's shift into the next forecast, the fraction measured from consecutive elections we
  hold. Build order: forecast pipeline first (NSW 2027), night model on the same code. IN PROGRESS 30 Nov: plan and
  results in `docs/plans/flows-baseline-shift-2026-11-30.md` (shift spread and carry-over measured; baseline blend:
  iteration = rescaling, recency/same-place/shrinkage help; shift updater replayed on vic2026 with booth matching, 90%
  coverage). Next: widen early per-seat spread (Labor v Coalition 61% coverage), then build behind a switch.

- **LIVE NIGHT MODEL, 30 Nov 10:10am: take 11** (`scripts/night_side/launchers/live_take11.sh`, since 7:03am): starts from
  `C:/night28/replay70/night-state-shift271.rds` (Coalition v One Nation split = history + 27.1-point measured shift,
  every exclusion; Pete's call). The VEC is recounting 22 seats from 30 Nov with new pairs; `check_tcp.py` keeps each
  seat's last count with votes (marked superseded) until the new count has votes. Count resumed 30 Nov: 3,228,328.
  Earlier state of the night, for history: 28 Nov 11:35pm (detail: DECISIONS, top entry). Live run then: `scripts/night_side/launchers/live_take5.sh`
  (`--proj-sd=max --flow-pool=on`, `NIGHT_TCP_SEAT_TOTALS` set), work folder `C:\night28\`, stays running through Sun 29 Nov
  (Pete). Six side loops beside it (raw counts, booth feed, seat 2CP totals, upper-house count, live upper-house forecast,
  per-booth model capture): `scripts/night_side/README.md`. Stop any of them by PID from the PowerShell tool only.
  The daily forecast workflow is DISABLED; re-enabling is Pete's call.
- **LEARNINGS FOR THE NEXT ELECTION (NSW, Mar 2027): `docs/reviews/vic2026-learnings-2026-11-29.md`** (Pete, 29 Nov).
  Read it before any NSW model work. First open question there: where the 3.6-point statewide miss came from
  (Labor too high, Coalition too low): TRACED 29 Nov, about 70% the polls, 30% our trend lag and seat step (section A1). Re-score it when results are declared.
- **Laptop set not to sleep on mains (Pete, 29 Nov 11:18am)** after it slept 10:13-11:05am and froze the site for 52 minutes. Undo when the count is over: `powercfg /change standby-timeout-ac 30` and `powercfg /change hibernate-timeout-ac 180` (check the old values in Settings; they were not recorded). Found with it: the stale-totals guard (`NIGHT_TCP_SEAT_MAX_AGE`, 45 min) dropped the seat totals for the one fetch after the wake and the odds wobbled for 6 minutes (Oakleigh showed Labor ahead); it should widen the flow uncertainty, not switch the totals off.
- **DONE 19 Dec 2026 (Wave 9):** `AUSPOL_LIVE_LEVEL_PRED_TREND="0"` shipped in `published_flags.R:736` (live primary trees served the blended statewide level rather than raw trend). Archived old 29 Nov rerun note.
- OPEN, Sun 29 Nov, in this order: (1) review + `check_like_ci` + PR for the night's unreviewed live fixes (`8a35595f`,
  `df096f92`; `0c431b4f` parser fixes). (2) Replay the saved fetches (`C:\night28\web\`, about 150 snapshots) through each
  fix: 8:22pm flow fix, seat-level totals, `--flow-pool`, and `--tcp-by-type` (made things worse live at 11:25pm; vic2022
  has the by-booth data to test it properly). (3) The flow model's Labor/Greens -> Coalition v One Nation flow (pre-election
  about 50%, tonight 79% in 14 seats; 6 past seats said 60-62%): step through `R/xgb_flow_override.R`, tonight's 14 seats
  more than triple the evidence. (4) `counted_pct` = 100 at the 2022 night level: a final-basis field for the site and a
  floor on uncertainty while absent, provisional and late postal votes are out. (5) `vec_2cp.wrong_pair` false for Ripon.
  (6) Seat-level and booth-level swing files for ITG's "who swung" page (send headers first; R2 publish needs Pete's yes),
  then the themed lasso/ridge on real swings. (7) Check `booths_fn.R`'s 423 fallback booth estimates against booths that
  reported later. (8) Move what survives of `scripts/night_side/` into `scripts/` with tests.
- **Status 26 Nov, 9:30pm (replaces 25 Nov 10pm; today's detail is in DECISIONS 26 Nov).** Live (main, final run 45789715805,
  8:24pm): DemosAU poll, all 88 YouGov MRP seats (table md5 4bf15725), region + seat-type correlation (PR #288), upper house
  version D (PR #289), NSW 2027 OFF the daily run (repo var). Refused, kept off: One Nation flow calibration (branch
  onp-flow-cal). Republish the upper house alone: `gh workflow run forecast.yaml -R peteowen1/auspol --ref main -f only=upper-house`.
  Rebuild worktrees `C:/dev/auspol-wt-rb*` hold the live inputs: unlink junctions before removing.
- NIGHT RUNBOOK (one page): `docs/archive/NIGHT-RUNBOOK-vic2026.md`. Fetch rate CHANGED 28 Nov 4:15pm (Pete): `--parallel=2 --every=120`, same fall-back; plus the raw-count side process (DECISIONS). Was, 27 Nov 4:40pm (Pete): `--parallel=2
  --every=180`, then `--parallel=1 --every=300` at the first `VWF5!` 999 (DECISIONS).
- OPEN after 28 Nov (Agenda C duplicate, fixed 27 Nov, DECISIONS): same check over every Vic poll (640) found 3 older pairs with
  near-identical primaries under two names within 4 days: uComms/ReachTEL 13-14 Nov 2018 (almost surely one poll),
  Essential/Galaxy 2014, Essential/Newspoll2 2017 (maybe coincidence). Rerun the check over every state's poll table.
- OPEN after 28 Nov (Liberal flow final-three, SHIPPED 27 Nov on Pete's override, PR #291): trace why better transfers
  made Victorian seats worse (vic2014 +0.0117; Melbourne/Prahran Greens wins pulled to Labor): feed actual primaries and
  score the seat model with the new flows. Review nits: `htv_seat_splits_final3()` fallback ignores `AUSPOL_HTV_EXCLUDE`;
  final-three rounds are defined by who received votes (a round sent wholly to one side is dropped). Done when traced.
- NOTE (28 Nov, overnight): the LIVE night loop now runs A3 (`--rep-sd`, PR #292) and D2 (`--proj-tails=t`, PR #293) by
  default, but the replay scripts do NOT: any replay meant to measure the live night must pass
  `--rep-sd=0.0458,0 --proj-tails=t --tcp-cand=1 --booth-knn=10,1,10,2` (B1c and lane F ON live since 28 Nov 8:45am, PR #294; vote types matched `,2` from PR #295; and `--class-split=1 --pair-cal=0.945244,0.681490 --cand-ref=copy` on vic).
  Overnight log: `docs/archive/plans/overnight-2026-11-27-night-fixes.md`. Fast screen: scratchpad `overnight/screen.sh`
  (2,000-draw states); per-stage replay timing and a parsed-snapshot cache are the speed fix (after 28 Nov).
- OPEN after 28 Nov (night projection sd, REFUSED 27 Nov, `--proj-sd` stays `old`; prereg-night-proj-sd-2026-11-27.md):
  the table is too narrow under ~1% counted (majors 6.15 real vs 3.5, n 288) but `max` only trades seats (-0.0019, SE
  0.0029). Mildura vic2022 is mainly a flow miss (independent 55% of the final two at 15% counted, finished 48%).
  Speed: `night_booth_update()` filters the booth table per seat (`Lc[Lc$district == s]`); profile one snapshot. Done
  when the replay snapshot cost is measured and the per-seat loop split once.
- OPEN after 28 Nov (night swing to uncounted seats, built OFF 26 Nov, `R/night_borrow.R`): correct the early-booth bias,
  rescore on real-feed replays. `archive/reviews/night-borrowed-swing-2026-11-26.md`.
- OPEN, after 28 Nov: One Nation allocation. The modelled version is LIVE on Pete's override of its refusal (23 Nov, DECISIONS);
  the rank rule with retrained trees stays off. Score both on vic2026 once results are in.
- OPEN, 15 Nov full review (`archive/reviews/FABLE-FULL-REVIEW-2026-11-15.md`, "Pick up from here" is the work list; DECISIONS
  2026-11-15). A1-A6, B1 shipped (seen live 17 Nov); C1 traced 16 Nov (item below). PARKED, trigger after 28 Nov
  (checked 21 Nov): C2 score the 14-day forecast (days), C3 validation stages off the publish path (edits the publish
  workflow a week out), C4 (after 28 Nov by its own text), C5 local run 6.5 min vs 79 s; A7 (1)-(2) below.
- OPEN, model, found 15 Nov (same review, item A7; each needs Pete before shipping): (1) a standing class whose adjusted
  2022 share is below its statewide fall is clipped to 0 at the base (Kew Other-right still 0%; 123 of 19,616 backtest rows);
  (2) Evelyn's Michelle O'Brien carries Michael O'Brien's "elected" flag (`given_stem()` is two letters, `R/names.R:249`;
  needs a retrain). SIZED 22 Nov: the only wrong flag of 69 in vic2026 (the other 7 without a full-name match are by-election
  winners or Will/William Fowles); she is forecast 6.2% (Family First 5.3% there in 2022), 0.26% to win, Vallence 97%, so it
  cannot move the seat. In past state elections 3 of 1,824 flagged rows join two different people (Jack/Jason O'Brien
  qld2012, Matthew/Mark Robinson qld2024, Gayle/Gabrielle Williams vic2022); a full-first-name rule must keep the nickname
  pairs it would otherwise break (Joe/Joseph Kelly, Steve/Stephen McGhie). Stays after 28 Nov; (3) TRACED 16 Nov (C1, `SMN1` log line per stage in `fit_seats_full.R`;
  DECISIONS 2026-11-16): the xgb trees take the minor total 9.32 -> 12.59, and 2.7 of that is the live candidate
  count (`AUSPOL_LIVE_N_CAND=0` gives 9.88). No change: on the 35 published backtests minors are UNDER-called
  (signed -0.69 / -1.47 / -2.66 points per class at 1 / 2 / 3+ candidates; 29 of 35 pairs under on the seat
  total). Labor's +0.3 is the One Nation fill (22.39 -> 22.81). (1) and (2) at the post-election review unless
  Pete asks sooner.
- OPEN, PARKED until after 28 Nov: 13 UNKNOWN how-to-vote card rows (fed2007/2010/2019, nsw2015, qld2012,
  sa2010/2014/2022, wa2001/2005/2008/2017/2025) still train on their results; each dated card found moves one to its card.
  Source: `external/reference/htv/coalition-card-order-researched.csv`. Route: Wayback captures of the commissions' card
  pages and PDFs, dated before polling day; retry sa2014 ids 687 and 710-756 as `edocman/?task=document.download&id=N`,
  then ECSA 2022 and WAEC 2017/2025. Cannot move vic2026 (the whole card-label change was -0.0001, SE 0.0002).
  Done when: 0 UNKNOWN rows, or each says where it was searched. What shipped 15 Nov (PR #241 Brunswick open card, PR #242
  `AUSPOL_HTV_LABELS=hybrid`) and the search history: `archive/backlog/journal-2026-11-21-queue-history.md`.
- SHIPPED 14 Nov, arm SPL (Pete's override, "Build per-side, ship live"): paid SEAT polls lose a lean toward the sponsor's
  side, each side shrunk to zero (`AUSPOL_SEAT_POLL_PAID_LEAN=1`, `archive/plans/prereg-seat-paid-lean-2026-11-14.md`). Backtest
  neutral; live today unchanged (Hawthorn's paid poll is 15 months old). OPEN after 28 Nov: score it on vic2026.
- NIGHT BACKUP READY (PR #265; command in the runbook, line ~54). Venues recheck DONE 26 Nov 5:15am; bundle left as is, 17 of 18
  files byte-identical, `places-2026.csv` differs only in accessibility text on 3 rows (DECISIONS 27 Nov). UNTESTED: the live key,
  a 330-minute run. Detail: `archive/backlog/journal-2026-11-21-queue-history.md`.
- RISK FOR 28 Nov (found 26 Nov 9:10pm): the VEC website rate-limited the LAPTOP (HTTP 999 on 32 of 174 pages at the default
  --parallel=4), so no complete snapshot and no cycle. On the night start with --parallel=4 and drop to --parallel=1 (about 5 min a
  fetch) if VWF5! 999s appear; the GitHub backup already uses --parallel=1 --retries=6 --retry-pause=120.
- OPEN, NIGHT SOURCE (before 28 Nov): the VEC REFUSED the feed (11 Nov); the night runs on the VEC WEBSITE
  (`R/vec_web.R`, `scripts/fetch_vec_web_snapshot.R`, `night_cycle(source_type = "web")`, `cand_ref = "copy"`). Still open:
  (1) the 2026 results index URL is only known on the night (the fetcher takes --index); (2) ASSUMED (Pete, 17 Nov;
  DECISIONS): the pages fill in during the count, as the VEC's first reply implied; draft not sent. Re-download the VEC venues spreadsheet the week of the election and rerun
  `scripts/build_vec_places_2026.R` + the geocoder (23 Nov, Daily Eight). Built/done detail moved 15 Nov to
  `archive/backlog/journal-2026-11-11-queue-history.md`.
  VENUES, 21 Nov: the VEC reissued the spreadsheet ("correct as at 20th Nov 12:00pm"); saved raw in
  `voting-locations/raw-20261121-1140/` and rebuilt: 1,852 election-day centres (was 1,851: Warrandyte / Ringwood Heights
  added, none removed), 310 early centres (same). Gippsland East / Bundalaguah moved venue (Primary School, 627 -> Myrtlebank
  Hall, 795 Maffra-Sale Road) but keeps its 2022 booth's map position by name: move its dot by hand. Geocoder: 0 new
  requests, 359 of 359 placed (run it as plain `python`; `-I` hides the user-installed shapely). Night cycle passes on the
  new list. Rechecked 22 Nov 12:25pm and 23 Nov 10:55pm: same file link, same `Last-Modified` (20 Nov 02:02 GMT, unchanged). The
  blog's `booths-vic2026.json` was rebuilt 23 Nov 3:23pm with all 1,852 centres. Next check: 26 Nov (item below).
  DRY RUN 21 Nov passed on the 2022 pages (one cycle 68 s, 87 of 88 seats, class split on); REPEATED 22 Nov 1:44pm on `main` 0.4.195 with
  the one command: rc 0 in 3 min 5 s, 174 pages for 87 districts, JSON of 88 seats written (312 KB), nothing uploaded; REPEATED 3:37pm on `dev` 044c2c5c with `--upload-key=auspol/night/test-vic2026.json`: rc 0, uploaded (`NWU3`), test file stamped 20261122_153733. ON `main` since 0.4.193, THE
  NIGHT COMMAND: `bash scripts/night_vic2026.sh <results index URL> <work dir> [--upload] [--every=90]` (fetcher 4 pages at
  a time + loop with every website flag; upload OFF unless `--upload`; a dead fetcher stops the loop, `NV8!`). Rehearsal
  (25 Nov, no `--upload`): add `--dry-2022 --max-cycles=1`. The index must be the page linking every district's result
  page (2022: `.../2022-state-election-results`; its `/results-by-district` child links none). UNTESTED: the 2026 index
  and page layout, `--upload` to the LIVE key (the test key works from the laptop and from the runner, 22 Nov), a keyboard Ctrl+C. Long-hand commands and findings, verbatim:
  `archive/backlog/journal-2026-11-21-queue-history.md` ("Night source, dry run detail").
- IN FLIGHT 9 Nov (Pete chose the levers): first-time-independent under-call (70 of 649 single first-timers took 15%+ and
  we gave them about a third of it; 442 took under 5%, so no blanket lift). Six levers in
  `archive/reviews/newcomer-independents-walk-2026-11-09.md` (last section). Lever 1 REFUSED twice, stays off
  (`AUSPOL_NEW_IND_SHRINK_SIGNAL`). Lever 2 SHIPPED 9 Nov (PR #211, `AUSPOL_NEW_IND_LIFT=1`). Next levers: the spread signal
  term; council data gaps. Qld 2008 is on disk but PARTIAL (councillors for 5 councils), so coverage must become per council,
  not per state-year (`build_council_history.py:218`), before it is added; the 2014 de-amalgamation elections (Noosa,
  Douglas, Livingstone, Mareeba) need fetching. OPEN for Pete: betting odds as an input (he leans no; four elections of
  odds on disk). Seat-poll weight for new INDs PARKED (vic2026 has one seat poll). `AUSPOL_MC_EXTRA=sal` has no route to
  the forecast that helps (DECISIONS 2026-11-07). Numbers and history: `archive/backlog/journal-2026-11-21-queue-history.md`.
- OPEN, TCP error vs AEF: goal met (ledger 3.654 vs AEF 3.727, n 667, PR #205); history moved verbatim 12 Nov to
  `archive/backlog/journal-2026-11-11-queue-history.md`. Still open: seat flow persistence for the states (needs state TCP
  histories). PARKED, trigger "before `AUSPOL_UPSET_FLOOR` is turned on" (now "0"): the upset-floor fit drops reused
  elections under REBUILD_ONLY (fix spec in the journal). Low: `fit_nsw.R`/`fit_federal.R`/`fit_vic.R` read same-year flows.
- **Election-night live model, map https://github.com/peteowen1/auspol/issues/148.** History, DONE list and replay evidence:
  `archive/backlog/journal-2026-11-05-election-night.md` (moved verbatim 6 Nov); plan `plans/election-night-booth-model.md`. Runbook:
  `gh release download forecast-latest -p night-state-vic-2026.rds -D <dir>`, then the fetcher and loop exactly as written
  under NIGHT SOURCE ("THE NIGHT COMMAND"; the feed-era three-flag command that stood here stops on `NW9!`). Live page https://inthegame.blog/politics/live
  (find my seat live, #166 closed 5 Nov). OPEN, in order (1-2 done 18 Nov):
  3. Navbar link: LIVE 26 Nov 10:54am (inthegame-blog #1310, ITG); our #1239 closed unmerged 25 Nov. "Called" rule 0.99 with 10% counted CONFIRMED 17 Nov on the real fed2022/fed2025/vic2022 nights
     (`archive/reviews/night-called-rule-real-nights-2026-11-17.md`): one wrong call, Melbourne fed2025 (a Liberal-flow
     miss, not the final-pair defect: see FLOW MEANS); the gate blocks Fowler 2022 and Mildura 2022 (called at 0.3% and 0.9% counted).
  4. 25 Nov trial (no 2CP): with real 2026 centre names, compare each counted early centre with its own 2022 upper-house lean,
     re-test `--early-partial=1` (off; it made the approximated replay worse), and take the expected early total from the
     VEC's published attendance. Upper-house model designed, not built (`plans/upper-house-night-model.md`).
  Dated: the Esri key (basemaps + geocoding, pay-as-you-go off) expires 27/10/2027.
- OPEN, from the 28 Oct contested-seat research (evidence and the value-odds page, which does not refresh:
  `archive/reviews/needs-pete-evidence-2026-11-08.md`): One Nation spread pooling is AFTER 28 Nov only (spread stays as is for
  vic2026, DECISIONS 2026-11-10; fixed to SA 2026 by the `sa_ratio` quantile map in `fit_seats_full.R`); re-entry inflated
  bases (other classes over-called -2.9, SE 0.84; Narracan Greens is the live case).


- DONE 28 Nov 12:34pm (`vec-early-postal-stats-20261128-1234.xlsx`, VEC file dated 9:55am 28 Nov, the final pre-poll count). Was: DATED 28 Nov (after ~8:40am, when the VEC posts each day's file; `Last-Modified` was 8:37am on 27 Nov, so an evening
  copy repeats the morning's): save the VEC early and postal vote spreadsheet again, raw, into
  `external/reference/vec-early-vote-2026/` (link on https://www.vec.vic.gov.au/voting/2026-state-election/voting-statistics);
  it is the final pre-poll count. Screen: `scripts/screen_early_vote.R`. Copies on disk: 24, 25, 26 and 27 Nov.
- OPEN, after 28 Nov: early-vote share (an xgb feature is not separable from a placebo, DECISIONS 24 Nov): add vic2026 to the
  panel and rescore; untested route = a direct post-tree Labor correction. Also from ITG's ask: `flows_to_labor` in
  scenario-vic2026.json and `n` on each `polls` row of vic-page-data.json.
- NOTE: `output/` in C:/dev/auspol is the 13 Nov rebuild, NOT the live model (live = `C:/dev/auspol-wt-rbm/output`): never
  run stage 9 from here until a full rebuild is checked. nsw2027's demographic table has no shift.
  25 Nov morning checks (early-share correction live, whatif on R2, seat TCP per scenario, upper house) DONE; text verbatim
  in `archive/backlog/journal-2026-11-25-queue-history.md`, with the superseded #1262 note (#1310 merged 26 Nov).
- OPEN, DATED (Fri 27 Nov, the capture of record): vic2026 benchmark capture. REHEARSED 26 Nov 9:35am (UTC folder 2026-11-25, 432ab86b): every scripted source fine; TAB and GES still need the Chrome steps; the betfair VBK2! warning (79-82 thin books left out) is normal (74 on 23 Nov). 24 Nov 9:16am done, every source (`docs/benchmarks/vic2026/2026-11-23/`; TAB moved to one "Vic Seats" event, read by
  `bk_tab_seats()`; 27 Nov: also rebuild `seat-odds-page.html` there, the seat odds artifact
  https://claude.ai/artifact/PJHtfKoc8xKvhjUErCb9QR; and the SITE page politics/odds.qmd: hand-write that folder's
  `majority-markets.csv` + `capture-note.txt` (copy 2026-11-23's shape, but WRITE THE RUN DATE in the note, e.g. "the run built 27 Nov 4:41am": blog #1329, the judge flagged the 24 Nov model beside today's hub), `Rscript scripts/build_seat_odds_json.R`, then
  `wrangler r2 object put inthegame-data/auspol/seat-odds-vic2026.json --file output/seat-odds-vic2026.json --content-type application/json --remote`). 17 Nov: 6 sources (TAB not
  saved: Chrome blocked the download on api.beta.tab.com.au; Betfair has no Victorian markets). On 27 Nov, if the TAB
  download is blocked again, check Chrome's download prompt for that site first. Leads from X (23 Nov): a 16 Nov 4CP
  calculator post https://x.com/NotTurnbull/status/2122215843228684574 (calculator unnamed; if it is not Jago's, add it
  as reported-only, never scored); the 20 Nov Greens odds post is Sportsbet/TAB, already captured. Leads from X (25 Nov
  bookmark triage): Dania Freidgeim's "First Preference" Vic 2026 model, with interactive seat-by-seat probabilities
  (hung 71%, Coalition majority 27%, Labor majority 2%) https://x.com/DaniaFreidgeim/status/2123683498167021757, ALREADY
  a source: `snapshot_benchmarks.R` fetches it as "firstpreference" since 24 Nov, nothing to do; the YouGov 4CP poll run through Jago's
  calculator (LNP 70, GRN 14, ALP 4, reported-only) https://x.com/rippinghottakes/status/2125017464333611290; Antony
  Green's Victorian political-geography piece, to read against our regional swings
  https://x.com/AntonyGreenElec/status/2124779398729806235. Each date: `Rscript scripts/snapshot_benchmarks.R`, plus the GES
  Chrome step (`scripts/ges_read_calls.js`; plan Amendment 1), rerun the script, commit the calls folder, rerun
  `scripts/build_data_registry.R`. Scorer BUILT 23 Oct: `Rscript scripts/score_benchmarks_vic2026.R --results=<csv>`
  (`district, winner, status`; winner as the VEC prints the party) once every district is declared; `--dry-run` passes
  its known answer now (ours 88/88 against its own favourites). Results file BUILT 17 Nov: on the night,
  `Rscript scripts/build_vec_results_2026.R --source=<web snapshot root>` (reads each page's "Elected member" block;
  undeclared districts written `pending`; VRS3!/VRS4! proven on broken snapshots), then the scorer on its output.
  Roy Morgan dropped 21 Oct (no seat winners) (`archive/plans/external-benchmark-vic2026-2026-10-20.md`).

- Builds from 26 Oct branches (`mp-slope-shrink-1025` SHIPPED 30 Oct and `ind-overcall-1025` both merged into dev; only
  `prereg-offbranches-1025` is unmerged).
  One quick_arm screen at a time:
  - `ind-overcall-1025` (`AUSPOL_IND_GAP_RESTAND`, off): REFUSED and closed 30 Oct (DECISIONS 2026-10-30;
    `archive/reviews/ind-gap-carry-walk-2026-10-30.md`). OPEN: trace the 52 seat-elections where
    the leader re-stands but no own vote showed in the base (first Corio fed2007, Kiama nsw2023), with the harness discounts.
    (4 Nov: where "52" came from is not recorded in the walk review or its rows file; rebuild the definition first.)
    Shepparton is a true re-stand (Sheed 29.4 in 2022, VEC). Prereg `archive/plans/prereg-ind-gap-restand-2026-10-25.md` (on dev).
  - `prereg-offbranches-1025` (`91bd2019` as of 11 Nov): preregs for XGB_CLASS_JUR_CAL (merges clean), OTHERS_SCALE_JUR
    (identical to the refused pooled arm at every AEF-7 target on cached history), SALIENCE_STATE (needs two as-at
    retrains; blanks for fed/WA/vic2026 rows are a jurisdiction marker risk). (Departed-rate refit: built and NOT shown
    5 Nov, DECISIONS. Federal breakdowns in the trend: tied, left off 5 Nov, DECISIONS.)
- OPEN, 26 Oct decisions not yet built: hunt the real primaries for two-candidate-only seat polls (Fowler 2022
  Laidlaw, Pittwater 2023 Freshwater, Cowper and New England 2016) into `hand_keyed_primaries.csv`; if none found,
  try inferring the primary from the two-candidate split (J4 30 Sep is the refused relative). Prereg a shrunk,
  time-forward "seat polls under-call new independents" term (5 of 10 polled new independents under-called by
  9-22 points: Mayo, Warringah, Kooyong, Mackellar, Mount Gambier). Seat polls already reach new independents:
  mean miss 23.4 before the blend, 11.6 published, 10 seats (Wakehurst published 30.0, not 13.7).
- OPEN, NIGHT MODEL (before 28 Nov). Live defaults: `pair_cal` v2 (11 Nov), the night class split (14 Nov, PR #239, #240),
  and on the website source `cand_ref = "copy"` (`.night_cand_ref_cfg()`, `R/night_runner.R`; Pete 11 Nov: on for 28 Nov, 7 returning candidates
  changed class). Class split SEEN on the website source in the 21 Nov dry run (NW23/NW24; NIGHT SOURCE item); the 25 Nov
  rehearsal repeats it on the final state (Daily Eight 25 Nov). Replays take `--resume=1`; a resume with different flags or
  AUSPOL_* settings stops (NRC3). Also open: Mirani qld2024 still wrong at full count; statewide draws shrink by the
  national mean counted, not the seat's; projection sd floors at 0.26; `--tcp-own-fp` built, OFF (needs flow uncertainty
  in the draws; `archive/plans/prereg-flow-sd-2026-10-31.md` REFUSED). Preregs: `archive/plans/prereg-night-pair-cal-2026-11-11.md`,
  `archive/plans/prereg-night-class-split-2026-11-14.md`. History (Mirani trace, the two `cand_ref` preregs):
  `archive/backlog/journal-2026-11-21-queue-history.md`, `archive/backlog/journal-2026-11-11-queue-history.md`.
- OPEN, FLOW MEANS in non-classic contests, after 28 Nov: Liberal -> Labor-over-Greens is one pooled share in every seat
  (vic2026 live 61.7%, `HTV14`); Melbourne fed2025 got 79.3% (AEC), and that miss is the night's one wrong call
  (`archive/reviews/night-called-rule-real-nights-2026-11-17.md`). The per-state shrink `AUSPOL_HTV_JUR_SHRINK` was REFUSED 17 Nov
  (`archive/plans/prereg-htv-jur-shrink-2026-11-17.md`; DECISIONS). Open: it is a SEAT-level effect (Liberal voters follow the card
  harder where the Greens are the threat); trace which vic2014 seats the per-state arm hurt before designing that one.
  Also open: the proportional One Nation fill behind Box Hill (our ALP 0.86 vs Sportsbet 0.25,
  `archive/reviews/boxhill-trace-2026-11-01.md`; no change to the One Nation spread, DECISIONS 2026-11-10). Evidence:
  `archive/reviews/night-replay-real-feed-2026-10-31.md`, `archive/reviews/night-replay-fed-2026-10-30.md`; the sized numbers by state:
  `archive/backlog/journal-2026-11-21-queue-history.md`.
- OPEN, REPLAY METHOD: federal and vic2022 replay on real nights (`scripts/night_replay_feed.R`,
  `scripts/night_replay_vec.R`); the other state replays are still simulated (one block per seat, clock = 6pm + 4h x
  step). Calls at 0.99 need 20,000 sims. Tally Room "returned" times are post-recheck, not night times.
- OPEN, small, backtest-only: the flow estimator's Greens -> Labor bias DOES shift the state blends (sized 21 Nov 1am).
  Against the answer keys (`flows-key-table.csv`), Greens estimates run high on 23 of 27 real keyed elections (fed2001 +11.1,
  nsw2023 +9.3, qld2024 +7.0, wa2025 +11.9, sa2026 +15.4 on 12 seats; vic2006-18 excluded: se 0 copies, not estimates).
  Time-forward mean bias x the blend's w gives +2.7 to +5.6 points (mean +4.2) on all 15 blended Greens rows (nsw2003/07,
  qld2004-17, sa2002-22, vic2002). Readers: the QLD and SA harnesses only; vic2026 untouched. NEXT, after the rebuild pair
  finishes (memory): screen a de-biased blend file on qld/sa pairs (memory `screen-an-input-file-change`). Trigger: after 28 Nov.
- OPEN: Vic 2026 Edge Board (https://claude.ai/artifact/8U33eGJMiAbpZFSW2dsfQu) builder now in the repo:
  `scripts/build_edge_board_vic2026.R [capture.csv] [out_dir]` (EDGE_RUN=<suffix> picks our run) writes both board datasets;
  checked 1 Nov against the published files (same selections, prices, bookie probabilities, columns; seat panel identical).
  The board's 12:07am `-boardmain` run files are gone from output/, so a refresh needs a fresh suffixed fit_seats_full.R run
  and a new Sportsbet capture first. Seat panel, filters and links shipped 1 Nov 12:25pm.
- OPEN from the 1 Nov sa2026 absent votes: the 8 Cheltenham rows reach `output/candidacies.csv` with the vic2006 rebuild
  (Data and infra); Newland +1,047 and Black +26 untraced; add build_retiring_mp_cases.R to rebuild stage 0 (low value,
  its reader is off).
- OPEN from the 30 Oct walks (https://claude.ai/artifact/USv8sffhF1zbYagBGwjdQ3, `archive/reviews/walks-wa2017-fed2019-2026-10-30.md`;
  4 Nov trace in `archive/reviews/needs-pete-evidence-2026-11-08.md`): wa2017 misses are seat-specific (Southern River, Geraldton,
  Bunbury, Wanneroo, Kimberley): what do those five share? fed2019: is the correlated statewide draw wide enough (needs
  each harness to write statewide draw quantiles, then coverage of the 35 actual levels)? Idea: a per-person trend for Cupper.

- OPEN, Pete: returning independents. Both arms REFUSED 25 Oct (`archive/plans/prereg-ind-return-2026-10-25.md`); the
  x0.61 multiplicative minor-field scale (a live-only train/serve split) was fixed by `AUSPOL_MINOR_ADDITIVE=1`,
  SHIPPED 25 Oct live only (DECISIONS). Still open: Mildura 25.6 vs Cupper's 33.9 (One Nation's fill takes the
  rest); live `FST1!` (no candidate-model split for vic2026); Kew and Hawthorn, where the bookies price independents
  far above us; Benambra (a NEW independent succeeding Hawkins).

- OPEN (bucket split, SHIPPED 6 Nov; DECISIONS): `minor-class-shares-resid-v2.csv` is built in `rebuild_forecasts.sh` (cached when
  current). vic2026 rows SHIPPED 10 Nov (DECISIONS; `MC_LIVE_EL` in the rebuild). Still open: v3 as its own screen. `archive/backlog/overnight-2026-11-04.md` item 3.

## Open from 1 Dec: more data for both models (plan: `plans/more-flow-data-2026-12-01.md`; register row in PETE-ASKED-FOR)

- (a) WRONG, corrected 1 Dec 10pm: there is no daily run; `forecast.yaml` is disabled since polling day (Pete's call
  to re-enable). The merged flow switches (PR #297, #298) reach a published forecast only on the next run.
- DATED 2 Dec: (b) the 1am vote-type deciding run's marker in
  `deciding-runs/20261201-1350-vote-type-ind/`, then Pete's ship call (three defaults to flip if yes).
- NEEDS PETE (1 Dec evening): three switches built, all default "0", results in
  `plans/prereg-onp-flow-vic-conditioned-2026-12-01.md`: `AUSPOL_ONP_FLOW_SENATE_SHARED` (bug fix: the shipped anchor
  missed the shared tables; Victoria 54.0 -> 55.7, count 60.5), `AUSPOL_ONP_FLOW_SENATE_COND` (step error -1.45 points,
  SE 0.39), `AUSPOL_ONP_FLOW_TCP_HIST` (vic2026 composites for nsw2027; Labor-excluded start 67.3 -> 68.8).
- DATED from 8 Dec, weekly: check vec.vic.gov.au/results/2026-results/election-downloads-page for the district
  distributions of preferences (none on 1 Dec 7:23am). When up: fetch (copy `scripts/fetch_preferences_vic.R`), add
  `vec-2026-vic-transfers.csv`, rebuild the flow feature file, and rerun `scripts/score_onp_senate_cond.R` and
  `scripts/onp_flow_start_nsw2027.R`; the composite rows then drop out by themselves (OTC1).
- OPEN: an anchor for the other One Nation pairings from the same Senate files (Victoria's count polarised in every
  pairing). VIC 2025 Senate against the count: Greens voters Labor above One Nation 97.3% (count ~100, model 75), One
  Nation voters Greens above Coalition 12.7% (count 6, model 26), but Coalition voters Labor above One Nation 26.5%
  (count 12, model 27) and One Nation voters Labor above Coalition 21.2% (count 0-3, model 27) would not move. Not built.
- OPEN, NEXT FIX: One Nation PRIMARY under-forecast in sa2026's One Nation seats (Ngadjuri, Hammond...): the old
  pro-One Nation flow was hiding it.
- OPEN: lane E (booth history + vote-type leans + Census for unreported booths, live model); vote-type IND/OTH_RIGHT
  feature (`AUSPOL_VOTE_TYPE_FEAT`, Pete chose build); lanes G (local-government votes) and H (by-election flows) not started.
- OPEN: pulls2 guard test (leave-one-seat-out) never finished; `NIGHT_FLOW_SHIFT=pulls2` stays off until it does.
- DONE 2 Dec (live, loop restarted 9:05am): VEC three-candidate counts decide who is third (eac485d8: stale 2CP page no longer drives pair odds; pull sized on the cascade; Williamstown parse), `seats[].vec_3cp` on the feed (d0495314), missing multi-survivor cells built from the seat's own two-way cells (1d4e42b8, NFC1). Ivanhoe LNP v GRN 0.90; Williamstown GRN win 0.99. Guards run every 5 min (`launchers/live_guards.sh`, `C:/night28/guards.log`): only Ripon flags (model probably right; commission's pick looks unlikely).
- DONE, ITG (checked 22 Dec): the counted-three-candidate block is on the site (`politics/count-finish.js`, `vic2026/seat.qmd`, `vic2026/live.qmd`). Spec was `docs/handoff-itg-vec-3cp-2026-12-02.md`, deleted once built; read it with `git show c037a10b:docs/handoff-itg-vec-3cp-2026-12-02.md`.
- OPEN: `live_f3.sh` (final-three capture) runs its own package copy `C:/night28/f3pkg` and has none of today's night-model fixes; refresh it or retire it. Transfers carry no random noise in the night state (`flow_sd` 0), so a seat decided by a 1-2 point preference question shows 0% or 100%: Pete's call. Not run on today's night code: `check_like_ci.R` (needed before a PR of eac485d8, d0495314, 1d4e42b8 to main), plus the vote-type PR.
- OPEN, for NSW 2027 live-model prep (hide-and-predict, 2 Dec, `docs/reviews/booth-flow-projection-2026-12-02.md`): projecting each unseen booth's flow from seen booths did NOT beat one seat-wide flow (84-86 seats, 461-644 seat-snapshots; no arm ships). Still to do: (1) B2 = the booth-type arm with between-unit variance (B's standard error was sampling-only: Benambra 163 mobile votes carried onto 8,000 early votes); (2) "add everything up": keep each counted booth's own 2CP and project only the unseen votes, about 0.12 points better at 85%+ counted (SE 0.04), not pre-registered; (3) the cross-seat vote-type offsets are noise early in the night (Labor v Liberal early offset +0.095 at 8:29pm, -0.052 by Sunday; the model's version was 0.185 points WORSE than no offsets under 30% counted, SE 0.095): shrink them harder or hold them until enough seats count. Models own first-preference projection per booth was not tested (oracle used).
- OPEN: ITG ask: per-booth counted estimates (per-candidate booth table with informal shipped 1 Dec).
- REFUSED 1 Dec, pre-election (each still owes a live-model verdict, see the plan): polls' preference questions, Senate
  ballots for all flows, upper-house first preferences, booth x Census flows. How-to-vote cards untestable time-forward
  until 2026 distributions publish.

## Open from 30 Nov (pre-merge review of 361 dev commits, four Sonnet reviewers; none blocks)

- DONE 31 Dec 2026: `R/vec_web.R:64` `is_split()` loosened to Unicode letters (`\p{L}`), regression-tested on `McKENZIE-WARD` and accented `DOLEJŠÍ-NOVAK`; `R/night_borrow.R:35` guards unnamed/mismatched `counted`; `R/upper_house_count.R` guards empty `seq` in `uh_fit_flows()` and emits message in `uh_stv()` when fewer seats than asked are elected; `R/seat_state.R` moves `touched_n > n_seats` guard before `rep()`; `R/htv_flow.R` honours `AUSPOL_HTV_EXCLUDE` in `htv_seat_splits_final3()`.
- OPEN `R/night_update.R` `.NIGHT_TYPE_SD` has `marked_as_voted = 236.177`, `provisional = 49.911` (points): implausible;
  lane D1 is off (refused). Check before any switch-on.
- OPEN `R/seat_sim.R` keep_stages on a Coalition-split seat folds the split-off candidate into its class bit, so a "four"
  can list three classes; and keep_stages is C++-only (NULL on the R engine, unannounced). Also no test of the seat-cluster
  factor (`has_clu`) anywhere under tests/.
- OPEN `R/upper_house_vote.R:148` an unmapped region silently gets effect 0 (only with `regional=TRUE`, not published). FIXED 30 Nov: Animal Justice keyed as Hinch's Justice Party (2f158ce0); the pre-election upper-house forecast was built with the bug and is not rebuilt.
- OPEN `R/seat_poll_blend.R` 261-268 the November YouGov MRP is re-centred with July's (0.3-0.7 points) and its 88 OTH / 56 IND
  cells drop (announced SPM5!).

## 2026-10-18 pipeline audit (READ FIRST; `archive/reviews/pipeline-overwrite-audit-2026-10-18.md`, Sonnet, read-only)

20 findings where work is overwritten, doubled or ignored, or live and backtest diverge. Closed items: journal
(`archive/backlog/journal-2026-10-16-to-2026-10-22.md`). Open ones below.
- OPEN, from the 22 Oct old-election fill diagnosis (the `AUSPOL_TRAIN_DECAY_H=4` test of it REFUSED 25 Oct,
  half-life stays 8; DECISIONS, `archive/plans/prereg-train-decay-4-2026-10-22.md`): Greens over-called in high-Greens seats by the trees (Melbourne, Griffith, Northcote);
  retiring Labor members about -2.0 (n 34); Dickson's published stage moved a correct tree LNP figure +5.5.
- OPEN, REWRITE BEFORE RUNNING: width arms A0/A1 (`archive/plans/prereg-harness-sw-draws-2026-10-19.md`) were written for
  `AUSPOL_HARNESS_SW_DRAWS=1`; what ships is `=net` (F4), so they test a superseded setting. The question they carry
  stands: is the statewide spread `AUSPOL_FP_EXTRA_SD` 2.419 (fitted on the scored elections, a mild leak) too wide
  for states? Rewrite as `net` arms with a time-forward value before any screen.
- OPEN, after 28 Nov: score vic2026 search interest (kept OFF for the election, Pete 23 Nov, DECISIONS). Snapshot to 21 Nov
  in `output/salience-v6.csv` (733 rows); walk in `deciding-runs/20261123-salience-walk/`.
- OPEN F8, F13, F17, F19 (F5, F7, F9 REFUSED; F10 and F12 SHIPPED, DECISIONS 30 Oct / `AUSPOL_LIVE_LEVEL_PRED_TREND`;
  F14, F15 were design notes, no task; F16 NOT PASSED 29 Oct; F18 walk 1 done; IND override shipped as arm H): post-xgb
  tables fitted on residuals the shares no longer carry (F8; arms R and N exhausted), HTV overwriting xgb flows (F13: no
  longer inert, `AUSPOL_HTV_CARD_P` is live for vic2026, so measure it), and the rest of the audit's list
  (`archive/reviews/pipeline-overwrite-audit-2026-10-18.md`). (F20 and its `AUSPOL_MINOR_DEFECT` gap: DONE 23 Oct, journal.)

## Open from 17 Oct

Trigger for every item in this section and the three below it (to "Dated, cannot move"): the post-election review
after 28 Nov. None blocks vic2026 (triaged 15 Nov).

- OPEN, bigger than composition spread C (parked, `archive/reviews/composition-spread-2026-10-17.md`) or error distribution E
  (`AUSPOL_ERROR_DIST`, refused then SHIPPED 17 Oct on Pete's override; see "NSW variance" under Model, open), and the place to try width + tails together: errors are HEAVY-TAILED everywhere (0.57% of non-IND-seat cells miss by 4+ sim
  sds, ~100x a bell curve; kurtosis 20). A fat-tailed per-cell error (fitted time-forward) is the general fix for
  floor seats. NB the seat-poll form of it (arm T, mixture on model error) was REFUSED 19 Oct (-0.0004, SE 0.0052).
- OPEN FFD1 is fitted on the gap FF1 checks (passes by construction; Pete's call, 15 Oct). Validate it when a
  second federal cycle has firms that both name and fold One Nation.

## Still open from 14-15 Oct (collapsed 15 Oct evening; history in DECISIONS and `archive/plans/overnight-2026-10-14.md`)

**Open work, in order:**
- OPEN sa2018 +0.025 from the new inputs: LNP -0.3 pts broadly where IND/GRN rose; which input not isolated (screen
  sa2018 with salience off). nsw2019's +0.026 is Barwon alone (SEAT-REGISTRY). Lead (15 Oct): under the leaking
  surge flag, sa2018 IND (SA-Best, +13.9 actual) was "surging" from its own result; read the surge arms first.
- OPEN wa2017 / wa2013 regressions: Hillarys and Churchlands traced in SEAT-REGISTRY; Lib/Nat two-candidate part SHIPPED
  17 Oct. The WA 2017 swing-seat lift is now traced in NEEDS PETE ("OPEN from the 30 Oct walks", 4 Nov).
- OPEN NT seat layer: over-confidence fixed by the size spread (20k: nt2016 0.80, nt2020 0.65, nt2024 1.07, from
  0.99/0.81/1.41); still weak, and new parties start at zero share.
- OPEN qld2017: One Nation / Katter seats given ~0 (emergence); qld2012 Katter polled inside Others.
- OPEN (lead, NOT a result) sitting non-major members (Sonnet, 16 Oct; scratchpad `minor-mp/`): published-path
  signed error +0.36 pts, SE 1.11, n 84 sitting minor/IND members in 29 elections: no overall over-call. Hints only:
  falling own vote -3.8 (SE 3.9, n 9); trend slope +0.26 (SE 0.17); **leader-seat bonus on a sitting minor member
  -7.8 (SE 4.1, n 4: Buderim qld2017, Traeger, Melbourne 2022/2025)**. One feature only, so a to-do, not a refusal.
  If pursued: shrunk "falling own vote" term; re-check the leader bonus for minor-role leaders (n 7, se 3.4).
- OPEN Hare-Clark candidate-level count loses on zero-probability new independents (needs a heavier tail).
- OPEN fed2007 Newspoll gaps (Jul 2005-Apr 2006, Jul-Sep 2006, Jul-Nov 2007) and Nielsen/Galaxy archives.
- OPEN fed2028 live forecast build (decided 13 Oct; 8-11 days).

## 2026-10-11 to 2026-10-12: still open (collapsed 15 Oct)

Run-order and memory notes moved to `docs/PIPELINE.md` section F (11 Nov). Refused, built and off (do not rerun without a new idea):
leader ratings as a model input, trend-replaces-blend, poll-level centring, the two-way person rule, statewide poll
weighting by track record, seat-poll precision blend, typical-vote independent models.

- OPEN leader ratings: drift from months out needs horizon scoring.
- OPEN fed2025 vs AEF (0.377 vs 0.303; Pete asked 18 Oct): base_pred minor-party growth as flat points tested and
  REFUSED (logit, proportional, growth-ratio slopes all worse; `prereg-growth-ratio-features` RESULT; journal has the
  numbers). Remaining: fed2025 drifted 0.318 (30 Sep) -> 0.377 across many changes (a snapshot bisect would separate
  leak-fix costs); 15 Labor wins called Coalition (Labor primary under-called ~10 pts in the marginals: Bennelong
  32.9 vs 45.4); 4 independents favoured who lost (Wannon, Monash, McMahon, Cowper). Live lead: a seat-type term
  (urban/regional) on the minor deviation slope, time-forward.
- OPEN statewide flow shocks, GENERAL (17 Oct, scratchpad flowvar.R, 13 transfers files, 32 elections): 0.32-0.59 of
  the variation in the flows that decide seats is BETWEEN elections (LNP->ONP 0.59, ONP->LNP 0.42, GRN->ALP 0.39,
  OTH_RIGHT->LNP 0.32); the count draws each flow's noise per seat. NEXT (needs memory; after the CE deciding run):
  per-event residuals against the SHIPPED flow model (extend scripts/score_flows_oracle.R), then prereg one shared
  draw per simulation per flow, sized time-forward and shrunk. Liberal-to-ON varies 54-85% by election.
- OPEN re-score Richmond/Footscray/Brunswick/Preston/Pascoe Vale 2022 after AUSPOL_LEVEL_RECENT; shrink the
  person-rule slope toward the ratio carry (Pete, 2026-10-11).
- OPEN speed (`archive/reviews/fast-iter-profile-2026-10-11.md`): read-set cache keys for defectors, personal prior vote,
  departed slope, salience (~25 s of a 54 s vic run); seat-poll memo keys on every switch.

## 2026-10-07 to 2026-10-08: archived handoffs

Verbatim in `archive/backlog/journal-2026-10-07-to-10-08.md`. Still OPEN from them:
- OPEN, after 28 Nov (NSW is off the daily run until then): NSW 2027 seat pages, blog side. The seat page is
  Victoria-only (`inthegame-blog/politics/vic2026/seat.qmd`); `politics/nsw2027/index.qmd:46` has `seatPage: false`
  (checked 27 Nov). Data on R2 since PR #107. Owned by the `inthegame-blog` session.
- OPEN: fed2025 seat polls deserved weight ~0.13 and got 0.55; no pre-election signal found yet. Worst case McMahon,
  Camenzuli (IND) published 29.0, actual 9.8: ONE poll, Compass Polling 8 Apr 2025 (opt-in SMS link, n=1,003, IND 41);
  base_pred 6.0 and xgb 4.9 were both under, so the 29 is the seat-poll step (AUSPOL_SEAT_POLL_IND_MAP). Polls are
  classified by method (`archive/reviews/seat-poll-methods-2026-10-18.md`); the weight prereg is PARKED 5 Nov with "Seat polls:
  PARKED" under Model, open. Dirty raw pollster labels do not reach the model (checked 23 Oct). McMahon itself is called
  right since 8 Nov (Others-lump split, arm H, DECISIONS 2026-11-08); the weight question stands.

## 2026-09-27 to 2026-10-05: archived sessions

Verbatim in `archive/backlog/journal-2026-09-27-to-10-05.md` (handover detail in `archive/HANDOVER-2026-10-05.md`). Live from them
is folded into the sections below (Model open, Hygiene, Data and infra); nothing live is left only in the journal.

## Dated, cannot move

- OPEN, DATED 28 Nov, after the count starts at 6pm (Pete's answers, 28 Nov 2:35pm): pause the daily forecast job so it
  does not publish a fresh pre-election forecast on 29 Nov: `gh workflow disable forecast.yaml`. Re-enabling it is Pete's call.
  Done already: today's forecast (built 4:41am 28 Nov) is frozen at `auspol/forecast-vic2026-final.json` on R2.
- OPEN, DATED 28-29 Nov: keep the night loop running overnight and through Sunday 29 Nov (Pete, 28 Nov). Only replayed to 2am.
- OPEN, DATED 29 Nov: for ITG's 'who swung' page, write a seat-level file (seat, class or candidate, 2022 share on new
  boundaries, 2026 share, swing, two-candidate pair and share) and a booth-level file in the `booths-vic2022.csv` shape; send
  ITG the headers first. Publishing them to R2 needs Pete's yes.

- OPEN, after 28 Nov: One Nation flow keys (24 Nov arms `AUSPOL_ONP_FLOW_KEYS` cond/cond2 REFUSED, DECISIONS 2026-11-24). Run
  `scripts/score_flows_oracle.R` with and without the switch on sa2026/qld2024/fed2025 and score both on vic2026: are the trees'
  One-Nation-leaning flows right, or offsetting under-called One Nation primaries? Done when: both scored, written in the prereg.
- **After 28 Nov: the 35-election deciding run for the MRP pattern**, which Pete chose to ship without
  (`deciding_run.ps1 -Arm "AUSPOL_SEAT_POLL_MRP_PATTERN=1" -Base "AUSPOL_SEAT_POLL_MRP_PATTERN=0"`). The baseline must pin
  the switch off now that it ships. Record the result in `archive/plans/prereg-mrp-seat-pattern-2026-11-23.md`.

- **28 Nov, once vic2026 has votes in `candidacies.csv`**: set `MC_LIVE_EL=""` in `rebuild_forecasts.sh` (the live
  bucket split row, SHIPPED 10 Nov; the fit stops with `MC0!` otherwise).
- OPEN (idea, 6 Nov, from Griffith/Ryan 2022): a state -> federal carry of a party's own strength in the overlapping state
  booths (the Greens held Maiwar and South Brisbane before winning Griffith and Ryan; polls and model both missed by 6-8
  points). Booth transposition exists (`seat_swing_port_3c.R`, `PollingPlaceID`); size it on the corpus before building.
  Same idea, other direction: federal results as a correlated signal for state seat lean (needs seat-boundary matching;
  `external/reference/boundaries/` has CED 2016). Trigger: after 28 Nov.
- **28 November 2026**: election night.

## Model, open (triaged 2026-09-19; nothing here blocks Victoria)

Trigger: the post-election review after 28 Nov, unless an item names its own.

- **(0) The day-before statewide forecast** decides the ledger; every
  seat inherits its miss. Evidence, all in
  `archive/reviews/statewide-forecast-audit-2026-09-20.md`: per-pair audit
  (`scripts/audit_statewide_forecast.R`); the log-loss gap to AEF is six
  95%+ favourites that lost (calibration by band otherwise identical,
  roadmap item 5 DONE); the TCP gap is nsw2023; nsw2023 walked end to end
  (trend right, Labor's fall = phantom vote + published/implied two-party
  gap + fundamentals). The anchor-implied arm was REFUSED 27-28 Sep (22 pairs, t -0.77;
  `archive/backlog/journal-2026-09-27-to-10-05.md:526`; `AUSPOL_ANCHOR_IMPLIED` "0"). OPEN: wa2017 and fed2019
  still to walk with Pete (questions in the review). Refused arms:
  `prereg-fundamentals-drop-fed-aligned`, `prereg-phantom-minor-vote`.

- **NSW variance / floor seats**: per-cell fat tails already SHIP (`AUSPOL_ERROR_DIST=1`, 17 Oct). COUNTED 22 Nov (Pete's 26 Oct ask;
  13 Nov rebuild, 35 elections, 2,931 seats): 21 seats (0.72%) gave the winner under 1%, 19.8% of pooled seat log loss; 16 of 21
  winners are IND or minor-right, and 99%+ favourites lost 5 of 776, so these are emergence misses, not narrow width (my read; Pete
  told 22 Nov, no decision asked). Detail: `archive/backlog/journal-2026-11-21-queue-history.md` ("Floor seats"). Trigger: post-election review.
- **One Nation in Victoria**: polls ~25%, Nepean by-election 24.5%,
  concentration fitted on one election (sa2026). `AUSPOL_ONP_CONC_SD` fixes
  sa2026 but regresses vic2022 (IND coupling); MacKillop's boundary mismatch.
  Not shipped. The Victorian ONP level sits 0.03 inside the poll-tracking
  bound (WATCH; analogue WA 2017 says trends OVER-state such surges).
- **State-deviation**: v2 refused 2026-09-19 (one landslide behind the
  state-election term). Reopens with Tasmanian state results in the corpus
  (7 of the 12 worst state-years are TAS/ACT/NT).
- **Overcalled independents**: the `ind-overcall-1025` re-stand arm REFUSED 30 Oct (see "Builds from 26 Oct branches"). Successor overcalls
  (Morwell, Mildura, Kavel, Finniss) are a separate item, not started; departed-hold refused.
- **Scenario tool** (hold the party exactly at X, others give way by regression: Pete's choices): stage 1 LIVE since
  Nov (the daily what-if: 16 `AUSPOL_FORCE_FP` scenario jobs + `whatif-sims-vic2026.json`, seat TCP per scenario, PR #276).
  OPEN after 28 Nov: the regression give-way and a live slider (`archive/plans/scenario-tool-scoping-2026-10-03.md`).
- **Early WA pairs and fed2007/2010 get no leader-seat bonus** (as-at predictions start at fed2010): extend
  the as-at corpus back if the data allows.
- **Seat polls: PARKED** after arms S, T, U refused; the weight is fitted on one or two earlier polled
  elections. Resume only with a source adding earlier polled elections. Change seats beyond the statewide miss
  (Parramatta, Heathcote): walk examples with Pete before any rule.

## Harness and pipeline hygiene

- **DONE 12 Dec: two dead files and one table function removed on `dev`** ([auspol#313](https://github.com/peteowen1/auspol/pull/313), merge `ce65943b`; Pete's pick, no caller in any repo): `R/concentration_order.R`, `R/seat_shrink.R`, `fundamentals_tf_table()`, 4 exports. Full suite on the branch: 6,935 passed, 0 failed, 55 skipped (the 55 need data files the worktree lacked). `NAMESPACE` edited by hand. **On the first run after pulling, the `ind_person` cache rebuilds once** (its key hashes every function in the package), so pull between live cycles, not during one. Kept by Pete: the four election-night functions. Not on `main`.
- DONE 31 Dec 2026: `scripts/benchmark_books.R` now provides shared `bk_read_sportsbet()` (skipping newer non-seat Sportsbet events like `"Sworn in Government"`, unit-tested in `tests/testthat/test-benchmark-books.R`), used by `snapshot_benchmarks.R`, `compare_bookmaker_odds.R`, and `value_odds_vic2026.R`. (Note: raw 27 Nov captures under `external/reference/benchmarks/vic2026/2026-11-27/` were lost in the 9 Dec file loss, so verification uses the synthetic fixture test.)
- OPEN, AFTER 28 Nov (One Nation flows, shipped k=20 on 27 Nov; DECISIONS 27 Nov): review nits from the ship: the comment at
  `R/xgb_flow_override.R` ~471 still says the calibration defaults off; `scripts/score_onp_transfers_ksweep.R` ARMS lacks "20"
  (the k=20 run used scratch `event_k20.R`) and has no per-election aggregation step. Then the real work: the trees over-send
  minor-right preferences to the Coalition (48 vs 37 actual, 786 events), a pairwise flow target, the One Nation primary
  under-call (sa2026 -2.9 pts), rescore with vic2026's own counts. Fixes 3 (no Labor card data) and 4 (smoothing) open too.
- OPEN, AFTER 28 Nov (speed, Pete 26 Nov: "only run what a change needs"; `reviews/speed-sweep-2-*-2026-11-26.md`, verified):
  (1) more `only=` modes (pages, lower-house, scenarios, nsw2027) + per-stage input hashes, 25-45 min per one-area manual run;
  (2) NSW 2027 weekly or on input change (83 s critical path, ~85 runner-min/day; Pete decides, repo var AUSPOL_PUBLISH_NSW2027);
  (3) 3 scenario offsets at once per job (build_scenarios.R:63 serial; ~8-10 min off the run); (4) fit_federal/fit_nsw weekly
  (outputs unread, 63 s); (5) actions/cache for output/cache/cross-seat; (6) save the level-independent prefix of fit_seats_full.R
  for what-ifs (verifier: level dependence not traced, check before building).
- OPEN (speed, CORRECTED 6 Nov 12:40pm) stage 4 (`fit_xgb_primary_asat.R`) 1,664 s for 31 models on a full retrain. The "287 s before"
  I compared it with was `driver.log` of 19 SEP (22 elections, ensemble 1); not the kernel leak. Cost per model grows with the corpus:
  `xgb.cv` uses ONE FOLD PER EARLIER ELECTION (sa2026: 34 folds, 401 rounds, 142 s; sa2010: 4 folds, 1 s), times `AUSPOL_XGB_ENSEMBLE=3`
  training. Its skip-if-current cache only helps when base_pred is unchanged, which a model change never is. Options, each a model
  change needing a screen: cap CV at ~5 grouped folds (est. ~5x faster on late targets; changes nrounds), or fit targets in parallel
  processes (memory). Stage 3 (533 s) not yet broken down the same way; time it from its own log before guessing again.
- Branch `fed-timing-resume-fixed` (b21fb77, unmerged, NOT through the review gate or `check_like_ci`): fixes
  the federal `PARTY_COR` loop leak (a full fed run simulates every pair with the LAST pair's matrix; dormant
  at published defaults because `AUSPOL_FORECAST_MODE=1` skips the matrix; live for fed with FORECAST_MODE=0),
  adds per-pair timing and an opt-in resume cache (`AUSPOL_FED_RESUME=1`). Ran live: outputs byte-identical.
  Untested: more than one pair, a kill mid-run. `FLOW_SD` has the same loop leak, unfixed (dormant,
  `AUSPOL_FLOW_SD_BY_SOURCE` default 0). Also `instrument-backtest-fed-timing` (ae91f62), paused. Both refs are on
  origin (checked 22 Nov). Trigger: after 28 Nov.
- Diagnosed, not built: widening simulated variance for the majors' floor
  seats (`sd_override` into the WA harness); WA personal-vote transfer helps
  Pilbara and hurts WA overall (one seed).
- OPEN (after 28 Nov): 17 remote branches still hold lines not in `main` (18 fully merged ones deleted 21 Nov, Pete's
  yes). Per branch, `git merge-tree --write-tree origin/main origin/<b>` then diff against `main`: keep, land or
  delete with Pete's yes. Only `agent/issue-40-sonnet` adds nothing. Not sized: `dev-2026-10-07-unreviewed`.
- OPEN, trigger after 28 Nov: poll weighting by type, company and age, CLOSED 4 Nov, not shipping (told Pete; DECISIONS 2026-11-04).
  All six arms refused on 38 elections (`archive/plans/prereg-poll-lean-2026-11-02.md`). Re-test sponsor lean after vic2026 (the
  first completed election with party-commissioned polls labelled); recheck seat-count conditioning on nsw2027's list. Seat-poll side
  PARKED 5 Nov (`AUSPOL_SEAT_POLL_FIRM_FLOOR` stays "0"; see "Seat polls: PARKED").
- OPEN (after 28 Nov), #192: keep every published forecast, not one per day. Today R2 has one seat-level file per day
  (`scripts/publish_forecast_history.sh`; a same-day republish replaces it). Done when: each publish adds a dated parquet
  to a `predictions-history` release and the previous one is still there. Needs a workflow edit (a session, not the worker).

## Data and infra

- OPEN (5 Nov): `output/candidacies.csv` has `elected` NA on all 459 vic2006 rows, so vic2010 gets no departed-member
  or sitting-member flags. Builder FIXED on dev (winners from `vec-2006-vic-tcp-basis.csv`, BC7v; ALP 55, LNP 32, IND 1).
  Dry run: only vic2006 `elected` (459 rows), vic2010 `historic_elected` (4 -> 79 returning) and the 8 pending sa2026
  absent-vote rows change. SCREENED 5 Nov (1,000 sims, baselines on old vs rebuilt inputs via AUSPOL_QUICK_SRC_OUTPUT,
  output/ untouched): vic2010 seat log loss 0.2281 -> 0.2335 (+0.0054, seat SE 0.0021, WORSE; Gippsland East: Ingram now
  flagged sitting, lost; Ballarat West, Brunswick not traced), sa2026 0.2368 -> 0.2364. KEPT (Pete, 5 Nov: correct data;
  the backtest trees are frozen as-at models trained before the fix). LANDED in the 10 Nov 7:34am rebuild (sitting IND
  members in `mp-slope-by-class.csv` 84 -> 87). OPEN: re-measure vic2010 after the next full rebuild retrains the trees.

Still open:
- OPEN: ITG page: a seat map (regions are in the JSON now), per-seat cards, a forecast-over-time chart.

