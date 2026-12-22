# auspol 0.4.216

Live election-night model: preference flows learned from the counted booths (3 Dec 2026). Off by default; nothing live changes until the switch is set.

- **Removed four exported functions nothing called**: `education_order()` and `concentration_allocate()` (R/concentration_order.R), `seat_shrink_vector()` (R/seat_shrink.R, its header said nothing calls it) and `fundamentals_tf_table()`. Each had no caller and no test in this repo or its sister repos. `NAMESPACE` and `man/` edited by hand (`devtools::document()` does not run here).

- **Election night: `NIGHT_CLASS_FLOW=1`** estimates each excluded class's flow from every counted booth (a pooled regression per final pair), shrinks it toward the cell's own pre-election split by votes (`NIGHT_CLASS_FLOW_KAPPA` = 20,000) and writes it into the flow cells before the simulation. Greens only by default (`NIGHT_CLASS_FLOW_CLASSES=GRN`): at Melton the Greens' share to Labor in the three-way cell goes from 68% to 83% and One Nation's chance from 20% to 62%. The major parties' flows are built but off (their booth estimates look extreme). Skipped when `flow_shift` is on.

# auspol 0.4.215

Live election-night model: project only the unseen votes, show how much of each seat is counted, and trust the counted flow when the pre-election draws are thin (3 Dec 2026).

- **Election night: only the votes still to come are projected** (`NIGHT_TCP_UNSEEN=1`). Counted votes keep their own two-candidate result; the unseen votes take the draw's first preferences and a vote-weighted mix of the flow counted so far and the draw's pre-election flow.
- **Election night: `count_cover` per seat in the night JSON**: share of first preferences counted, kind of count (two, three or four candidates), its votes and share, and expected votes. The site's booth tables read it.
- **Election night: a count-jump guard** (every 5 minutes) flags a voting-centre row whose votes moved between columns between snapshots (Benambra, 2 Dec).
- **Election night: the pre-election flow's spread widens when few draws hold the pair** (`NIGHT_TCP_FLOW_TAU2` = 0.028, 0 turns it off). Melton's prior sd went from 0.015 to 0.060, so its blended flow moved from 0.414 to 0.469 against a counted 0.520. Set from 86 seats on 3 Dec (5 and 6 seats in the thin bins), tuned on the same data.

# auspol 0.4.214

Live election-night model: the Commission's counted three-candidate samples, and guards that stop us ignoring the Commission's data (2 Dec 2026). One change to the published forecast.

- **Published forecast: the independents' postal and absent-vote feature** (`AUSPOL_VOTE_TYPE_FEAT=1`, Pete's call over a not-clear screen: 35 elections, seat log loss 0.3068 -> 0.3068 SE 0.0002, AEF-7 +0.0004 SE 0.0005, share error on changed cells -1% SE 225).
- **Election night: a seat on the VEC's three-candidate count now follows it.** A withdrawn two-candidate page no longer moves a seat's final-two odds (Ivanhoe showed Liberal v Labor 70% for hours with the Greens ahead on 30,599 counted votes; now Liberal v Greens 90%); the three-candidate pull is solved on the seat's own exclusion cascade; Williamstown's count, dropped for a 33-87 vote gap in the VEC's columns, is read (Greens now 99% to win, were Labor 71%).
- **Election night: flows missing for Labor going out with Greens, Coalition and One Nation all alive** are built from each seat's own two-way cells (2,532 cells in 88 seats).
- **Election night: the VEC's three-candidate counts by voting centre** are fetched every 6 minutes (raw, timestamped), read by the model (take 12, `NIGHT_TCP_3CP_BOOTH=1`) and published: `seats[].vec_3cp` and `3cp-booths-vic2026.json`.
- **Guards** (every 5 minutes): a sentinel that inventories every heading and data-file link on the VEC pages and alerts on anything no code reads; a check that flags any seat where the Commission's counted result contradicts our final-two odds. The final-three capture loop is rebuilt from current code and checked by the same guard.
- Built, not in the model: the VEC postal and early voting summary reader; Senate-to-House gap (`AUSPOL_ONP_FLOW_SENATE_GAP`, refused); preference ranking model (`AUSPOL_FLOW_RANKING`, off). Booth-by-booth flow projection tested and refused.


# auspol 0.4.213

One Nation preference flows, second pass (1 Dec 2026 evening). Three changes to the published forecast; the rest is off.

- **Published forecast: the Senate anchor now reaches every Coalition v One Nation flow** (`AUSPOL_ONP_FLOW_SENATE_SHARED=1`, Pete's call). The 0.4.212 anchor moved only per-seat cells, so Greens, independent and other votes kept the old table split. Victoria 2026 after the fact: Greens to the Coalition over One Nation 50.8% -> 72.3% (count ~100%); Liberals and Nationals now anchored jointly.
- **Published forecast: Senate rate matched to the remaining candidates** (`AUSPOL_ONP_FLOW_SENATE_COND=1`): where Labor or the Greens also survive, the Senate rate uses ballots that skip them. Past step-level error 16.39 -> 14.94 points (12 elections, 11 better).
- **Published forecast: Victoria 2026's counted results join the One Nation flow history** for later targets (`AUSPOL_ONP_FLOW_TCP_HIST=1`, `external/elections/tcp-composite-flows.csv`, until the VEC publishes distributions). NSW 2027 Labor-excluded start 67.3% -> 68.8%.
- Victoria's 14 Coalition v One Nation seats after the fact: mean Coalition two-candidate share 54.0 -> 55.5 (count 60.5). AEF-7 seat log loss +0.0003 (SE 0.0004).
- Built and off: Senate-to-House gap (`AUSPOL_ONP_FLOW_SENATE_GAP`, refused), preference ranking model (`AUSPOL_FLOW_RANKING`, flow level -0.0233 bits SE 0.0096, seats a tie; next arm in progress).

# auspol 0.4.212

More data for both models (1 Dec 2026). One change to the published forecast; the rest is off or night-only.

- **Published forecast: Coalition v One Nation preference flows start from Senate ballots** (`AUSPOL_ONP_FLOW_SENATE=1`, Pete's call). Each party's voters' Coalition-over-One-Nation order comes from the latest federal election's Senate ballots before the target, then moves toward past contests; only the Coalition + One Nation share is split, other survivors untouched. Victoria 2026 after the fact: 56.4% -> 72.0% of Labor's preferences (count ~80%); re-run seat calls 51 -> 61 of 77.
- **Election night: our estimate of the final two and three on the votes counted so far** (`counted_est` per seat; reading only).
- **Election night, future elections: vote-type history** (a seat's early/postal/absent gap against its booths tends to reverse) ON by default for elections after 28 Nov 2026, tables in `external/reference/night-history/`; polling-booth history stays off.
- Election night, built and off: full distributions of preferences (`NIGHT_DOP`), three-candidate counts by booth (`NIGHT_TCP_3CP_BOOTH`), party pulls v2 (`NIGHT_FLOW_SHIFT=pulls2`).
- Pre-election, built and off: carry-over flows (`AUSPOL_FLOW_CARRY`, refused), how-to-vote cards (`AUSPOL_FLOW_HTV`, untestable yet), independents' vote-type feature (`AUSPOL_VOTE_TYPE_FEAT`, deciding run pending).
- Booth table: every candidate's votes and informal votes per booth and vote type.

# auspol 0.4.211

The Victorian election count, 28-30 Nov 2026.

- **Election night: two-candidate counts are used at any size** (the untested 40% cover threshold is gone); a part-counted booth or vote type is read from its own counted batch and weighted by votes actually counted; the page's raw count stays the VEC's own count.
- **Election night: postal and early votes' preference flows differ from election-day booths by pair** (estimated across seats each cycle, shrunk; `NIGHT_TCP_TYPE_OFFSET=0` turns it off), and seats are pooled with their own upper-house region (`NIGHT_FLOW_GROUP_FILE`).
- **Parser: a hyphenated given name split by the VEC page is rejoined** when it is on the VEC candidate list (Oakleigh's Greens candidate was read as a party called "Han"); every parsed candidate is checked against the list each cycle (`VWB9!`).
- `simulate_seat_contests(keep_stages = TRUE)` records the sets of four and three candidates still in; night labels name each class as readers know it (`night_class_labels()`).
- `night_flow_shift_est()` / `night_flow_pulls_est()`: per-pair preference-flow shift updater (built, off).
- Upper house: Animal Justice is no longer keyed as Derryn Hinch's Justice Party.

# auspol 0.4.210

Changes the election-night model only.

- **Election night: each vote type still to come is matched to the polling booths whose past results look most like its own** (lane F `types = "knn"`, ON by default as `--booth-knn=10,1,10,2`; `--loop=--booth-knn=10,1,10,0` goes back to polling booths only). An uncounted early, postal or absent block takes its usual swing plus the deviation of those similar counted booths, so Mildura's early vote (40% of the seat) follows the town booths. Screened level overall (0.0000, SE 0.0003; failed its pre-registered clause) and switched on by Pete's override; Mildura 2022 at 8 / 9pm 0.86 / 0.29 -> 0.74 / 0.21 for the losing independent.

# auspol 0.4.209

Changes the election-night model only.

- **Election night: the counted two-candidate flow is read against each finalist's leading candidate, not the whole party class** (lane B1c, ON by default in the night loop; `--tcp-cand=off` or `--loop=--tcp-cand=off` turns it off). Where two independents stand, the one not in the final two now counts with the other candidates whose preferences are flowing. Replays on the three real nights: 121 named seat-nights -0.0032 seat log loss (SE 0.0024); without Mildura and Melbourne -0.0011 (SE 0.0013); all-seat nights Victoria 2022 -0.0033 (SE 0.0033), federal 2022 -0.0004 (SE 0.0003), federal 2025 -0.0002 (SE 0.0003). Every night better, wrong 0.99 calls unchanged, seats right at the end Victoria 87 to 88 (federal unchanged); Mildura 2022 7pm to 9pm far better. Its preregistered clause refused it because the two development seats carried the pass; switched on for Pete's approval. `docs/plans/prereg-night-lane-b-2026-11-27.md`.
- **Election night: each uncounted polling booth gets its own best-guess swing** from the counted booths most like it (their 2018 shares and size), pulled towards the seat's swing when no counted booth is similar (lane F, `--booth-knn`, ON by default as polling booths only, `10,1,10,0`; `--loop=--booth-knn=off` turns it off). Its pre-registered version (vote types too) missed the bar (-0.0004, SE 0.0005); switched on by Pete's override with B1c after a joint screen on the three real nights: seat log loss under 15% counted -0.0010 (SE 0.0008), every night better, 3 more seats right; Mildura 2022 at 7 / 8 / 9pm 0.95 / 0.94 / 0.45 -> 0.85 / 0.86 / 0.29 for the losing independent.
- Built and left OFF (refused): same-class candidates moved by their own flow (B1, `--same-class`), flow errors pooled across seats of one final-pair type (B2, `--flow-pool`), the counted flow mixed by vote type (B3, `--tcp-by-type`).

# auspol 0.4.208

Changes the election-night model only.

- **Election night: fat-tailed blend of the afternoon forecast and the booth projection** (lane D2, ON by default in the night loop; `--proj-tails=normal` or `--loop=--proj-tails=normal` turns it off). A projection far from the afternoon forecast is down-weighted instead of trusted outright (Student-t error, same variance as before). Full replays on the three real nights: seat log loss under 15% counted -0.0008 (SE 0.0008, 1.04 SE), every night better, wrong calls and seats right unchanged. Mildura 2022 at 7pm moves the wrong way (0.92 to 0.95 for the losing candidate). `docs/plans/prereg-night-lane-d-2026-11-28.md`.
- Built and left OFF: extra uncertainty for vote types not yet reported (`--type-sd`; refused).

# auspol 0.4.207

Changes the election-night model only (no change to the published afternoon forecast).

- **Election night: wider uncertainty when the first booths counted are unlike the rest of the seat** (lane A3, ON by default in the night loop; `--rep-sd=off` or the night command's `--loop=--rep-sd=off` turns it off). Replayed on the three real nights (Victoria 2022, federal 2022 and 2025): seat log loss under 15% counted -0.0012 (SE 0.0008), no night worse, fewer confident wrong calls; Mildura 2022 at 7pm goes from 0.98 to 0.92 for the candidate who lost. `docs/plans/prereg-night-lane-a-2026-11-27.md`.
- Replays of Victorian nights now project uncounted ordinary booths, as the live night does (they never did).
- `scripts/night_vic2026.sh --loop=FLAG` passes a model flag to the night loop.
- Built and left OFF: booth-strength swing (A1), vote-type swing pooling (A2), a fitted projection sd (`--proj-sd`).

# auspol 0.4.206

Changes the published Victorian seat forecast in Labor-v-Greens contests.

- **Liberal preferences between Labor and the Greens now come from final-three counts** (`AUSPOL_HTV_FINAL3=1`). When the Liberal is excluded with Labor and the Greens the last two, the share to Labor is fitted from earlier counts of exactly that kind, instead of one share pooled over every Liberal exclusion. Greens-contested Victorian seats go from 61.7% to 67.1% to Labor; Brunswick (open Liberal card) is unchanged. Better on 44 actual transfers in 12 elections; worse on Victorian seat calls in the backtest (+0.0042 log loss); shipped on Pete's call. `docs/plans/prereg-htv-final3-2026-11-27.md`.

# auspol 0.4.205

No change to the published forecast; a new data file for the site and a new comparison source.

- **Each daily run exports its simulations for the "type every primary" what-if page** (`scripts/build_whatif_sims.R`, `output/whatif-sims-vic2026.json`, uploaded to R2). Votes and seats for five groups, one row per simulation. Optional in the workflow: a failure warns and never stops the publish.
- **First Preference (electionfirstpreference.com) joins the forecast comparison** (`snapshot_benchmarks.R`, `build_seat_odds_json.R`).
- Analysis only: pollsters' published two-party figures were no closer than past preference flows on 27 elections; national federal voting intention does not predict state poll misses on 28; One Nation's upper-to-lower-house vote ratio fitted at 0.85 for the upper-house forecast under design.

# auspol 0.4.204

Changes the published seat forecast for Victoria once the release carries the new `demo-resid-vic2026.csv` (Labor's primary by seat; no statewide change).

- **Labor's primary is shifted by how early each seat voted at the previous election** (`AUSPOL_DEMO_RESID_EARLY`, shipped 24 Nov on Pete's call). Where a lot of a seat voted early in person last time the model has rated Labor too high, and where few did, too low. The shift is one slope, fitted only on earlier elections with the census columns held fixed, shrunk toward zero by its own uncertainty, and applied beside the census correction. On 16 elections against a shuffled placebo: Labor squared error -0.258 (SE 0.096), seat log loss 0.2279 to 0.2269. For vic2026 the average seat moves 0.33 points and one favourite changes (Ringwood). `docs/plans/prereg-early-share-labor-2026-11-24.md`.
- **Nothing else about early voting is in the model.** This election's early or postal surge, the vote-type mix, postal applications and the day-by-day shape were all screened on 22 elections and showed no usable signal (`scripts/screen_early_vote.R`).
- **The promote step stops if the shift's input is missing**, where it used to write the table without the shift and print one line.
- `AUSPOL_ONP_FLOW_KEYS` (One Nation preference keys from the history rate): built, tested, refused; off.

# auspol 0.4.203

No change to the published forecast; election-night backup and log lines.

- **The election-night backup survives the VEC website's request limit.** A GitHub runner fetching every 90 s was refused (HTTP 999) on every page for 45 minutes on 24 Nov. The fetcher now keeps a snapshot's pages and retries the missing ones after `--retry-pause` (backup: 120 s, up to 6 times; laptop unchanged), and cools down after a wholesale refusal (`VWF7!`). The backup defaults to one page at a time every 5 minutes. Rehearsal on the 2022 pages: 4 of 4 snapshots, all uploaded.
- **The MRP seat-pattern log codes end in a digit (`SPM1`-`SPM4`)**, so the daily run's log keeps them.

# auspol 0.4.202

Changes the published seat forecast (seat-poll blend only; no statewide change).

- **MRP releases vote on how seats differ, not on party levels, and decay at their own fitted half-life** (`AUSPOL_SEAT_POLL_MRP_PATTERN`, shipped 23 Nov on Pete's call). Each MRP release is re-centred on our own level, so it moves seats relative to one another; MRP polls get their own half-life (vic2026: 37 days; other polls 64, one half-life of 21 before). YouGov's July Victorian MRP (88 seats, `scripts/parse_yougov_mrp_seats.R`) is now read. AEF-7 seat log loss 0.2526 -> 0.2421 (SE 0.0101). Live: no seat changes favourite; expected seats Coalition +0.7, Labor -0.9, One Nation +0.2.

# auspol 0.4.201

No change to the published forecast; election-night file only.

- **The election-night file carries every final-two pair at 1%+ of draws** (`seats[].final_twos`, the afternoon file's shape: a, b, p_pair, a_tcp q05/q50/q95), recomputed each cycle from the night's updated draws by `night_final_twos()`, and `final_two$leader_tcp` gives the leader's 2CP range over the draws with that pair. So the seat panel reads both files the same way (Pete, 23 Nov).

# auspol 0.4.200

No change to the model; fixes the daily run for 0.4.199.

- **The daily run downloads the four tables One Nation's seat model fits on** (census features, Senate by federal division, and the two Senate-by-district tables), and `promote_rebuild.R` ships them. The first run after 0.4.199 stopped without them; the site kept the morning's forecast. A first fix with two of the four would have dropped every state election from the fit without an error (caught in review).

# auspol 0.4.199

Changes the published forecast.

- **One Nation's seat allocation is the modelled version** (`AUSPOL_ONP_ALLOC="model"`, `AUSPOL_ONP_IN_TRAINING="1"`, 23 Nov, Pete's override): each seat's One Nation share comes from its Senate vote and Year 12 completion, fitted on earlier elections, with no forced spread, and the trees are trained on it. Its fair test refused it (One Nation cells -1.4%, SE 2.7%, not lower without qld2020; seat log loss +0.0004, SE 0.0007); Pete shipped it over that. `docs/plans/prereg-onp-direct-model-2026-11-22.md` Amendment 3.
- **Every final-two pair in 1%+ of runs** (`seats[].final_twos` in `forecast-vic2026.json`: a, b, p_pair, a_tcp q05/q50/q95, conditional on the pair; `seat-tcp-pairs-*.csv`; `TCP2`). The first pair per seat is `final_two` (checked in all 88 seats). For the seat panel (Pete, 23 Nov).

# auspol 0.4.198

No change to the published numbers.

- **The forecast names every switch that moved since its trees were trained** (`FJ9!` in the daily log, `models_flag_drift` in `forecast-vic2026.json`). Until 23 Nov the site ran on trees promoted 13 Nov while switches that change what the trees learn from were flipped; the age warning fired daily and was not read. Advisory only: it never stops the forecast.
- **The shipped manifest records the switch values the rebuild used**, not the settings file's (`scripts/promote_rebuild.R`, plus `differs_from_file`). The 23 Nov manifest had recorded `AUSPOL_BYELECTION_PERSON` 0 for trees trained at 1.

# auspol 0.4.197

Changes the published forecast.

- **By-election person rule ON** (`AUSPOL_BYELECTION_PERSON="1"`, 23 Nov): a non-major lead candidate who stood at the seat's by-election and lost keeps half that share plus half their own previous general-election vote, instead of the general-election vote alone overwriting the by-election half blend. Its pre-registered rebuild pair passed all four checks (by-election seats' squared error -1463.9, SE 1395.9; still lower without any one election, worst -70.2 without nsw2019; pooled seat log loss 0.3164 -> 0.3125, SE 0.0039), and Pete agreed beforehand that it ships if they did. Almost all of the gain is Murray nsw2019 (Helen Dalton); AEF-7 is slightly worse (+0.0009, SE 0.0006). Live: Werribee moves from Labor (42%) to One Nation (57%). The trees shipped with it are the ones trained with the rule on. `docs/plans/prereg-byelection-person-2026-11-22.md`.

# auspol 0.4.196

No change to the published forecast. Election-night tooling only.

- **The Actions backup runs the website night** (22 Nov): `.github/workflows/night-backup.yaml` gains sources `web` (the night; needs the VEC results index URL) and `web-2022` (rehearsal on the 2022 pages, test key only), both running `scripts/night_vic2026.sh`. The feed-era "source live" could not run, so a dead laptop on 28 Nov had no fallback. Passed on a GitHub runner on the 2022 pages (run 44984447331: two cycles, each uploaded to the test key, 87 of 88 seats).
- **The night fetcher retries only the failed pages** (`scripts/fetch_vec_web_snapshot.R`, `VWF6`, `--retries`, default 3 rounds after 5/15/30 s) and says why pages failed (`VWF5!`). One failed page of 174 used to void the whole snapshot; the VEC site answers a GitHub runner with HTTP 999 on 56-74 pages a fetch. A clean fetch makes no extra requests.
- **`scripts/night_vic2026.sh`**: `--upload-key=KEY` (a non-live file under `auspol/night/`), `--parallel=N`, and `python3` where there is no `python`. **`scripts/publish_night_inputs.sh`** bundles the machine-local inputs the website night reads onto the `night-inputs` release; rerun it after the venues, candidate or enrolment files change.

# auspol 0.4.195

No change to the published forecast: the new switch ships off.

- **`AUSPOL_ONP_IN_TRAINING`, off** (22 Nov, Pete: "why is the model worse, it feels like it should be better"): at "1", stage 1 of `rebuild_forecasts.sh` runs One Nation's allocation instead of pinning it off, so the as-at trees train on a base that already carries it, and `post_xgb_switches()` stops listing the two One Nation switches. The 22 Nov screen had swapped the direct model in under trees trained on a flat One Nation number; this is the fair test. Three rebuilds (model in training, rank in training, shipped) run 24 Nov. `docs/plans/prereg-onp-direct-model-2026-11-22.md`, Amendment 1.
- **`scripts/score_onp_alloc.R`**: scores a rebuild pair on One Nation's seat primary (squared error on the moved cells with a jackknife SE over elections, leave-one-election-out, the sa2026 / qld2024 seat log loss clause, seats One Nation won). Dry-run: refuses an identical pair; scores a doctored arm at the hand-computed -623.4.

# auspol 0.4.194

No change to the published forecast: both new switches ship off.

- **By-election de-swing passes its pre-registered rebuild pair and stays on** (22 Nov): squared error on the 57 by-election seats' primary votes -248.9 of 8,598.1 (SE 180.9, 23 elections), still lower with any one election dropped, pooled seat log loss 0.3170 to 0.3164 over 2,931 seats. `docs/plans/prereg-byelection-deswing-2026-11-19.md` RESULT.
- **By-election person rule, off** (`AUSPOL_BYELECTION_PERSON` "0"): a lead candidate's previous general-election vote overwrote the by-election half blend (Murray nsw2019: Helen Dalton 31.5% at the by-election, 4.2 used, 38.8 polled). With the switch on, a non-major lead candidate who lost the seat's by-election gets the same half blend on their own vote. Live walk: Werribee One Nation 30% to 57%, nothing else of note. A rebuild pair scores it on 23 Nov. `docs/plans/prereg-byelection-person-2026-11-22.md`.
- **One Nation direct model, off and refused** (`AUSPOL_ONP_ALLOC` "rank"; Pete's request): "model" takes a no-history seat's One Nation relativity from its Senate share and Year 12 completion, fitted on earlier elections, instead of a shape handed out by rank and forced to a spread. Better scored alone (RMSE 2.53 to 2.43, 10 elections); through the full model squared error on 751 changed cells is 2% worse (1.7 SE) and seat log loss flat. `docs/plans/prereg-onp-direct-model-2026-11-22.md`, `docs/reviews/onp-demographics-and-spread-2026-11-22.md`.
- **`quick_arm.R` starts in 17 seconds, not 28 minutes**: `quick_tree_sig()` reads sizes and times with `file.size()` and `file.mtime()` instead of `file.info()`, which opens every file on Windows; the digest is identical.

# auspol 0.4.193

- **Election night in one command** (PR #262, 21 Nov): `bash scripts/night_vic2026.sh <results index URL> <work dir>` starts the VEC website fetcher and the night loop with every flag the website source needs (the 21 Nov dry run of the three-flag runbook stopped on `NW9!` for want of `--turnout`). Upload to the live page is off unless `--upload` is passed; `--dry-2022` rehearses on the 2022 pages and refuses `--upload`; a fetcher that dies stops the loop at once (`NV8!`). Untested until the 2026 results pages exist: the 2026 index URL, and `--upload`.
- **Data registry builds in 20 seconds, not 10 to 33 minutes**: `scripts/build_data_registry.R` reads sizes with `file.size()` instead of `file.info()`, which opens every file on Windows (2,404 s against 7.5 s over 34,006 files, sizes identical, registry byte-identical).

# auspol 0.4.192

- **Election-night fetcher takes four pages at a time** (PR #261, Pete, 21 Nov): `scripts/fetch_vec_web_snapshot.R --parallel=4` (the default) fetches the VEC results pages in groups of four; a full fetch of the 2022 pages is 85 s against 297 s for the pages alone one at a time, with every page identical. A failed or malformed page costs that page, never the loop. Links to other hosts (`//host/...`) are no longer followed as VEC paths. Found in a dry run of the night on the website source (one cycle 68 s, class split on). No forecast number changes.

# auspol 0.4.191

- **By-election de-swing SHIPPED** (PR #260, Pete's override, 19 Nov): `AUSPOL_BYELECTION_DESWING=1` in `published_flags.R` and as the code's default. Werribee: Liberal 63% to 28%, Labor 10% to 42% (primary Labor 25.7 to 30.9, Liberal 28.0 to 24.0); Mulgrave 96% to 95%; expected seats Liberal/National -0.3, Labor +0.3. Shipped before its pre-registered rebuild pair (20 Nov) is scored; that result is reported against the prereg criteria (Amendment 2).

# auspol 0.4.190

- **By-election de-swing arm, off** (PR #259, 19 Nov): `AUSPOL_BYELECTION_DESWING` ("0") moves a by-election back to the previous general election's terms by the statewide poll swing to its date before the half blend, because the base then applies the full statewide change to the blended row (`byelection_prior(deswing =)`, `byelection_deswing_on()`; prints `BYS1`). Live with it on: Werribee Liberal 63% to 28%, Labor 10% to 42%. Not shipped: the pre-registered rebuild pair is scored first (`docs/plans/prereg-byelection-deswing-2026-11-19.md`, scorer `scripts/score_byelection_deswing.R`). No published number changes.
- Edge Board: Essendon's note now says the independent is about 2%.

# auspol 0.4.189

- **Victorian forecast runs without search interest** (PR #258, Pete, 19 Nov): `AUSPOL_SALIENCE_LIVE_VIC=0` drops the vic2026 rows of `salience-v6.csv` at every reader, including the frozen seat-poll table the daily run reads (`salience_live_filter()`, `salience_live_vic_on()`; prints `SLF1`/`SLF2`). Search interest alone gave three challenger independents 32-65% where similar past candidates won 2 of 23. Expected seats: Labor 23.4 to 25.1, Liberal/National 39.1 to 40.5, One Nation 15.8 to 14.9, independents 1.9 to 0.2; Essendon's independent 65% to 2%. No backtest number changes. Review of the 21 seats where we disagree with the bookmakers: `docs/reviews/market-gaps-vic2026-2026-11-19/`.

# auspol 0.4.188

- **Release downloads retry** (PR #257): the daily forecast and the night backup give each `gh release download` three tries, 15 s apart (`scripts/gh_retry.sh`). The 19 Nov 4:34am run died on one failed GitHub call for a file that was there. A genuinely missing file still stops the run. No forecast number changes.

# auspol 0.4.187

- **Forecast JSON says which seats' independents are split** (PR #255): each seat carries `ind_split`, from the same `class_split_args()` the forecast uses, so the seat page warns only where the Independent figure is still a sum. Left out (with `FJ8!`) when it cannot be determined. No forecast number changes.

# auspol 0.4.186

- **Independents split where two have a record** (PR #254): a seat's independents are no longer always simulated as one candidate. Where two or more of them have a record (sitting MP, councillor, or an earlier 5%+ vote), the junior's expected vote is split off at the count (`AUSPOL_CLASS_SPLIT=1`, `_MODE=pts_carry`, `_GATE=cred2`). Essendon's independent chance falls from 0.85 to 0.65 and Sydenham's from 0.014 to 0.003; no other seat moves. Shipped on Pete's override of one pre-registered guard (won seats +0.0058, SE 0.0050). The daily run downloads the frozen fits from `shipped-models`.

# auspol 0.4.185

- **Election-night checks and a refused switch** (PR #253): the 0.99-with-10%-counted called rule makes no wrong calls to 8pm on the real replayed nights; Melbourne fed2025's one wrong call is traced to a Liberal preference-flow miss (60.3% used, 79.3% actual). The federal and Victorian replays now write each seat's `counted` share. A per-state level in the Liberal how-to-vote card shares (`htv_jur_adjust()`, `AUSPOL_HTV_JUR_SHRINK`) was built and refused on its pre-registration (both Victorian elections worse), so it ships off. No forecast number changes.

# auspol 0.4.184

- **A results file for scoring the Victorian forecasts after 28 Nov** (PR #252): `scripts/build_vec_results_2026.R` turns a VEC results website snapshot into the `district, winner, status` file `scripts/score_benchmarks_vic2026.R` reads, using the "Elected member" block on each district's pages (`vec_web_elected()`, new export). A district naming nobody is `pending`, never guessed; it stops when the two pages disagree (`VRS3!`), the member is not on that district's ballot, or a blank party contradicts the candidate list (`VRS4!`). `scripts/ges_read_calls.js` reads a darker National shade (Lowan, Ovens Valley). No forecast number changes.

# auspol 0.4.183

- **The 2018 Victorian booth tables no longer carry phantom booths** (PR #251): the VEC's 2018 voting-centre pages have blank rows of a raw non-breaking space, which `scripts/fetch_booths_vic2022.R` read as an "ordinary" booth with no votes in every district (992 first-preference and 352 two-candidate rows; 10 reached the Narracan election-night reference). Rebuilt from the cached pages: only those rows go, vote totals identical. `scripts/build_data_registry.R` walks each `external/reference/` folder once instead of three times (same output). No forecast number changes.

# auspol 0.4.182

- **Poll layering says when a date-window match carries different numbers, and which of our rows the trend does not read** (PR #250, review A5): `poll_layer()` pairs one firm's polls within 4 days whatever their numbers. `PZ6` names each matched pair whose majors differ by more than 3 points and which row was kept; `PZ7` lists our rows not read (suspect, or lost a disputed pair). Both go in the daily run summary. Log only: the poll set is unchanged. On the 15 Nov polls the vic2026 cycle has none.

# auspol 0.4.181

- **The page data carries each poll's own two-party figure** (PR #249, review Issue 5, Pete's B1): `polls_tpp` (`date`, `firm`, `v`) in `vic-page-data.json` and `nsw2027-page-data.json`, from `R/poll_tpp_dots.R`, so the site can plot the published figures beside its two-party line, which is implied from the primary trends and past flows (Vic 47.55 against the latest six polls' 44.5). No existing field changes.

# auspol 0.4.180

- **`SMN1` prints the mean seat share after every stage of the live forecast** (PR #248, review C1): it found that the xgb trees take vic2026's minor total from 9.32 to 12.59 against an 11.0 level, 2.7 points of it from the live candidate count (PR #245). Left as is: the 35 published backtests under-call minor classes, more so with more candidates (DECISIONS 2026-11-16). No forecast number changes.

# auspol 0.4.179

- **The forecast JSON carries the statewide vote the forecast uses** (PR #247, review A6, Pete's B2): a new `statewide` block gives each party's `forecast_level` (the `FP0` level every seat starts from, from `output/statewide-level-<tag>.csv`) and `seats_mean` (the plain average of the seat primaries, minor classes folded into OTH). The site's tiles showed the poll trend, 0.9 points off for Labor on 15 Nov. `FJ7` stops the build on a level file from another run. No forecast number changes.

# auspol 0.4.178

- **Seat cards name the candidate the class's vote belongs to** (PR #246): where a class has several candidates, `scripts/build_forecast_json.R` named the first on the ballot, so Essendon showed Ava Adams as the 85% Independent favourite while the vote is Oscar Yildiz's (23.5 in Pascoe Vale 2018). Order is now sitting member, best earlier vote share in `output/candidacies.csv`, then ballot; 21 of 576 vic2026 cards change (`FJ6`). No forecast number changes.
- **The daily run alarms on a NEW validation failure even when it publishes** (review A1-A3): the alarm step ran only on red runs, so `fit_nsw.R` failed unseen from 13 Nov. It now runs on every daily run and cannot turn one red. `.github/known-failures.txt` accepts the NSW One Nation poll-noise check (3.04 vs 3.0; Pete's B3, removable after 28 Nov) and drops the passing NL3 lines. Manual dispatches skip the what-if jobs unless asked (`scenarios` input); five daily warnings for switches published off are gone; `scripts/test_failure_signature.sh` passes again (its 5e grep broke in the 9 Oct code rename).

# auspol 0.4.177

- **The live trees get the real number of candidates per class and seat** (PR #245, `AUSPOL_LIVE_N_CAND=1`, Pete: "Ship it" after a live walk): `xgb_primary_predict_live()` served `n_cand_now = 1` for every live row while every training and backtest row carries the real count; 110 of vic2026's 616 seat-classes have more than one candidate. Once the nomination list is final the count comes from `output/candidacies.csv` (`XNC1`); a provisional list keeps 1. Live walk, same polls and seed: expected seats ALP 24.53 -> 23.34, LNP 39.72 -> 39.03, ONP 14.90 -> 15.77, IND 1.48 -> 2.16; P(LNP majority) 30.1% -> 27.9%; Essendon IND 39.8% -> 84.7%. No backtest number moves.

# auspol 0.4.176

- **The site's candidate names come from the VEC's final list** (PR #244): `scripts/build_forecast_json.R` read names from a Wikipedia table last regenerated 16 Oct, which left 219 of 572 seat-party cells with a vote unnamed on the 15 Nov forecast and named a Liberal in Croydon who did not nominate. It now reads the commission's rows of `output/candidacies.csv` (572 of 572 named), keeps `sitting` from the Wikipedia table (67 of 67), adds a `candidates` array per party row, and stops (`FJ5!`) when under 95% of ALP/LNP/GRN/ONP cells are named. No forecast number changes. Also adds the 15 Nov full review (`docs/reviews/FABLE-FULL-REVIEW-2026-11-15.md`).

# auspol 0.4.175

- **The vic2026 benchmark capture reads every Betfair chunk and drops books that are not markets** (PR #243): Betfair now lists all 88 seats, fetched 10 markets a request; the three capture readers (`snapshot_benchmarks.R`, `compare_bookmaker_odds.R`, `value_odds_vic2026.R`) read only the newest file and would have scored 9 seats. They now share `scripts/benchmark_books.R`. Books with one price (which devigged to certainty), over 150%, or a 1.01-style placeholder are dropped and counted (`VBK2!`): 15 Nov Betfair keeps 2 of 88 seats, Sportsbet all 88. Seat names match ignoring hyphens ("South West Coast"); "Green" is the Greens. Scripts only; the forecast is unchanged.

# auspol 0.4.174

- **The Liberal card shares learn from the cards, not from each election's result** (PR #242, `AUSPOL_HTV_LABELS=hybrid`, Pete: correctness fix on a tie): the card label per election and seat where a dated card exists, the result-based label only where none does, and a third fitted share for open cards (NSW 2011/2019/2023, vic2018 Northcote and Brunswick, vic2026 Brunswick). 18 elections with a card row: -0.0001 (SE 0.0002). Live: no seat moves 2+ points. `docs/plans/prereg-htv-card-labels-2026-11-15.md`.

# auspol 0.4.173

- **vic2026 Liberal how-to-vote card is known: Labor above the Greens** (PR #241): read from the VEC's registered cards (6 of 7 inner-Melbourne cards; Brunswick open). Replaces the 0.67 card mix. A seat-level open card now keeps that seat's learned flows. Live: Pascoe Vale Labor 0.347 -> 0.426, Northcote 0.163 -> 0.205, Footscray 0.262 -> 0.301, Preston 0.818 -> 0.843; expected seats ALP +0.27, GRN -0.27.

# auspol 0.4.172

- **Federal night replay matches the on-screen pair case-folded** (PR #240): "Van MANEN" against "VAN MANEN" had cost 8 divisions a night their two-candidate count (Forde fed2025 among them). The night class split restated on the fixed replays still passes (pooled -0.0084, SE 0.0095; without Monash +0.0011, SE 0.0010); the live `.NIGHT_PAIR_CAL` refit is identical. Replay harness only.

# auspol 0.4.171

- **Election night counts two candidates of one class separately** (PR #239, live default, Pete: "Ship for 28 Nov"): the junior candidate's share comes from the counted booth figures (`R/night_class_split.R`, NW23/NW24). Three replayed nights: pooled night log loss -0.0076 (SE 0.0096); Monash fed2025's Liberal winner 0.005 -> 0.469. `docs/plans/prereg-night-class-split-2026-11-14.md`.

# auspol 0.4.170

- **Paid seat polls lose their lean toward the sponsor** (PR #238, arm SPL, `AUSPOL_SEAT_POLL_PAID_LEAN=1`, Pete's override): learned time-forward from seat results net of independent seat polls, each side shrunk to zero on its own (`R/seat_paid_lean.R`, SPQ1/SPQ2). Looking back, fed2025 Coalition-paid polls overstated the Coalition +4.7 net; placebo 18/20; backtest neutral; live vic2026 unchanged today. `docs/plans/prereg-seat-paid-lean-2026-11-14.md`.

# auspol 0.4.169

- **Paid polls: a sponsor side with no fitted lean gets the pooled one** (PR #237): a first Climate 200 poll, or one with no independent polls near it, now has the pooled shrunk lean taken off rather than none, and the noise fit skips a paid poll missing part of its side. Live vic2026 and all 38 scored elections unchanged.

# auspol 0.4.168

- **Seat-poll read no longer errors on a scraped row with no pollster** (PR #236): the hand-keyed dedup treated the missing name as an unknown match and stopped; now it is no match and the hand-keyed rows are kept. None in today's data.

# auspol 0.4.167

- **Paid polls count for less** (PR #235, arm PPC, `AUSPOL_PAID_POLL_CORRECT=1`): a statewide poll paid for by a party or advocacy group is compared with the independent polls fielded within 21 days of it. The lean toward its sponsor's side (+0.24 points, SE 0.55, shrunk to about 0) is taken out and it counts x0.64 for its extra noise (`R/paid_poll.R`, log line PDP1). Placebo 18/20; all 38 scored elections unchanged; live vic2026 One Nation +0.14. `docs/plans/prereg-paid-poll-correction-2026-11-13.md`.

# auspol 0.4.166

- **Lighthouse's Vic poll counted once** (PR #234): the anchor's "Lighthouse" and Wikipedia's "Lighthouse/Growth Intelligence Centre" are now one firm in the poll layer (`firm_alias.csv`), so the 19 Oct-1 Nov poll stops entering the trend twice. Only vic2026 changes (640 -> 639 poll rows); live after the next stage 9.

# auspol 0.4.165

- **Seat-poll guard override** (PR #233): if Wikipedia really drops a live seat poll, `Rscript scripts/fetch_seat_polls.R --refresh-live --accept-fewer` accepts the lower count once (never zero); the SPF1 stop message names it. Stage 9 never passes the flag. Forecast unchanged.

# auspol 0.4.164

- **One command for a vic2026 salience snapshot** (PR #232): `bash scripts/salience_vic2026_snapshot.sh <window end>` runs the main fetch, the ladder, the builder and the link on one date, and stops unless the anchor is `leaders.csv`'s vic2026 head of government (SVS0-SVS5). The builder's new VJ8 line names every candidate with a positive rise who was searched in most weeks before the campaign, usually a namesake (David John, Berwick, on 11 Nov). Output unchanged.

# auspol 0.4.163

- **Candidate salience is linked by a ladder, not the Premier** (PR #231): next to the Premier almost every candidate's Google Trends series rounded to 0 or 1, so linked rises came in about 5 steps. `scripts/fetch_salience_vic2026_ladder.R` queries the batch representatives 5 at a time in loudness order, 2 shared with the next query, and `scripts/build_vic2026_salience_jump.R` chains the scale through them (VJ6 link quality, VJ7 ties): 229 distinct values among 238 positive rises, 561 candidates linked. In the live forecast 4 favourites change (Cranbourne, Essendon, Bentleigh, Eltham) and expected seats move under 1. Also: the geocoder places all 359 venue lookups (11 by hand, 29 flagged approximate), and the DS3b log line names surge-v2 as the reason the blend is off.

# auspol 0.4.162

- **Candidate salience in the live Victorian forecast** (PR #230): the 11 Nov search-interest snapshot is linked into `output/salience-v6.csv` (663 vic2026 rows, rank-mapped onto the backtest scale) and shipped at stage 9, which now stops if the rows are missing (PRS1); the daily run fails without them. Close seats move most (Hawthorn and Benambra independents).

# auspol 0.4.161

- **Council history coverage** (PR #229): the council-to-district overlap table is rebuilt when stale, a seat counts as covered only where an overlapping council has results that year, and Queensland 2008 results are included. Retrained trees move the live Victorian forecast by up to 5 points (Footscray now leans Greens). Also: seat polls refresh from Wikipedia before each publish (guards SPF0/SPF1), a hand-keyed poll the scrape also has counts once, and a night-replay resume with different settings stops (NRC3).

# auspol 0.4.160

- **Final-two tables keep a same-class pairing** (Liberal v National, two independents): `tcp_scenarios()` no longer drops the row, the seat ranges in `fit_seats_full.R` and the night runner leave the leader-win fields empty for it, and the forecast JSON writes numeric NA as null.

# auspol 0.4.159

- **Pakenham seat poll** (DemosAU/TKW for the Herald Sun, n=484): fieldwork 4-8 Nov, and grouped as an independent poll (`direct_indep`) rather than stakeholder-sponsored; a typo'd client field had filed it as sponsored. Changes Pakenham's published forecast.

# auspol 0.4.158

- **Pollster pages**: "Lighthouse" and "Lighthouse/Growth Intelligence Centre" are one firm and get one page (`SAME_FIRM` in `scripts/build_pollster_pages.R`; check PPG6). Forecast unchanged.

# auspol 0.4.157

- **NSW 2007 result corrected on load**: the anchor file swaps Labor (38.98) and the Coalition (36.99); `apply_eventual_result_fixes()` (check EVR1, `AUSPOL_EVENTUAL_FIXES`, on) corrects it and stops on any unexpected value. Forecast byte-identical on all 35 elections; displayed figures change.
- **Night loop warns on a quiet source**: `night_stale_check()` prints NWL3 after `--stale-min` (default 20) minutes with no new snapshot.
- **Night replays and the cand_ref scorer** match district names the way the live night does (`.night_seat_names()`); vic2022 rerun keeps pair_cal passing and the called rule unchanged.

# auspol 0.4.156

- **Party pages**: `scripts/build_party_pages.R` writes each party's record by jurisdiction and election (seats, first preferences, backtest and live numbers; state branches are separate parties). The forecast run uploads `party-pages.json` for inthegame.blog. Every federal Country Liberal label is filed as CLP (Solomon 2004 had counted as a Liberal win), with a check that fails if one is not.
- **Poll columns by full party name refused** (`AUSPOL_POLL_SERIES_CLASS` stays `"code"`; Pete, 12 Nov): all 35 elections, seat log loss +0.0025 (SE 0.0016), share error +15%.

# auspol 0.4.155

- **Election night reads the VEC results website** (the VEC refused the live feed, 11 Nov). `R/vec_web.R` parses each district's "results by voting centre" pages, `scripts/fetch_vec_web_snapshot.R` saves them, and `night_cycle(source_type = "web")` runs on them; on 2022's final count the booth tables match the feed path cell for cell. 2026 enrolment and voting centres come from the VEC's own files (`scripts/build_vec_enrolment_2026.R`, `scripts/build_vec_places_2026.R`), and every input's district names now match the model's seats ("South-West Coast").
- **The night trusts the commission's counted pair by a calibrated amount** (`pair_cal`, prereg PASS on three real nights), and on the website a returning candidate's own previous booth votes join their class's reference (`cand_ref = "copy"`, Pete's choice for 28 Nov).
- **Pollster pages**: `scripts/build_pollster_pages.R` writes each pollster's history, stats and what the published trend does with its polls; the forecast run uploads `pollster-pages.json` for inthegame.blog.

# auspol 0.4.154

- **Victoria's small-party vote is split by the 2026 field, not 2022's mix** (Pete, 10 Nov, "Ship it"). The per-candidate minor-party model now also predicts vic2026 from the VEC's final list, so the unpolled bucket splits IND 0.27, minor right 0.24, other 0.50 instead of falling back to vic2022's ratio. `rebuild_forecasts.sh` builds it (`MC_LIVE_EL`); every earlier election is unchanged. Walk on the live forecast: no favourite changes, the biggest win-probability move is 0.4 points (Ashwood), the biggest share move 0.23 points (Kew Liberal).

# auspol 0.4.153

- **Seats lose a non-standing party before the trees as well as after** (`AUSPOL_NOM_ZERO_PRE_XGB="1"`, audit F18; Pete, 10 Nov, "Switch it on"). The trees were trained on a base with absent parties already zeroed and their share sent by flows; the live base now matches. Walk 2 on the VEC final list: the 47 seats with nothing zeroed are unchanged to the last digit, 40 of 41 affected seats move under 1 point, no favourite changes. Mildura (Ali Cupper not standing) moves most: LNP 46.3 -> 50.2, ONP 36.3 -> 34.8, OTH 2.2 -> 0.4.
- **An "Independent X" ballot label is an independent, not party X** (`classify_party()`). "Independent Liberal" by-election candidates were filed as the Coalition; in the candidate corpus one row moves (sa2022 Taylor, "Independent People Animals Freedom", minor right -> independent).

# auspol 0.4.152

- **The VEC's final candidate list is live for Victoria** (`AUSPOL_NOM_LIVE="vic2026"`; Pete, 9 Nov). 734 Lower House candidates loaded from the VEC's district pages (`scripts/fetch_vec_candidates_web.R`, checked against the VEC's all-candidates spreadsheet), and classes with no candidate in a seat are zeroed (32 independent and 8 minor-right cells; Ali Cupper did not nominate in Mildura). The switch now takes election labels, so the NSW 2027 forecast keeps its provisional list. Also a hand-keyed DemosAU/TKR Pakenham seat poll.

# auspol 0.4.151

- **First-time independents with a pre-election signal get a lift** (`AUSPOL_NEW_IND_LIFT="1"`; Pete, 9 Nov, "Ship it"). A first-time sole independent with Climate 200 money, a Voices endorsement or a council seat gets +2.4 to +5.1 points (vic2026 +3.73), fitted time-forward on how far earlier elections' published calls fell short, as the last share step everywhere. Deciding run, 20k sims, 35 elections: squared share error on the cells it moves -790 (SE 687), seat log loss +0.0000, AEF-7 -0.0001. Live: Ringwood and Williamstown councillors ~3.5 -> ~7%, no seat changes hands. Sharedetail carries the pre-lift share so the lift never refits on its own correction. The signal-split new-independent shrink (`AUSPOL_NEW_IND_SHRINK_SIGNAL`, `_CAP`) was refused twice and stays off.

# auspol 0.4.149

- **Two rebuild crashes fixed** (9 Nov, the first full rebuild with the completed by-election table, measured NSW exhaust and seat flow persistence). Stage 1: the NSW harness drops One Nation's measured exhaust rate when One Nation has no column (nsw2019 before the One Nation new-seat rule), printing `BN0c`; any other missing class still stops. Stage 7: `fit_spread_by_composition.R` retries a Gamma fit that overflows from the default start (8 of 37 targets) from the error-ratio start and names them in `CMP2`. Published the same day: 35 elections seat log loss 0.3211 -> 0.3163 (n 2,931), AEF-7 0.2536 -> 0.2525 (AEF 0.2825).

# auspol 0.4.148

- **By-election results completed**: 77 by-elections that had no candidate rows (24 changed hands; Frome 2009, whose sitting member Geoff Brock was forecast at 2.8% in 2010, actual 37.7) now come from Wikipedia (`scripts/fetch_byelection_results.R`, raw pages kept, each page checked against its declared winner). Screen, 35 elections: seat log loss 0.3031 -> 0.2991 (-0.0040, SE 0.0028); sa2010 -0.155, nt2024 -0.125; leave-one-election-out worst -0.0015. `AUSPOL_BYELECTION_RESULTS` points the readers at another copy for screens.
- The data registry lists every `external/reference/` folder (33, was 12).

# auspol 0.4.147

- **Seat flow persistence in the federal backtests** (`AUSPOL_SEAT_FLOW_PERSIST="1"`; Pete, 8 Nov, over a screen refusal): each seat's Labor-vs-Coalition transfers shift by a time-forward weight (~0.35-0.45) times how far its flow beat or missed our prediction last election. Screen: fed2022/fed2025 seat log loss -0.0031/-0.0092 and TCP error about -0.12 each; fed2013/16/19 worse; pooled -0.0004 (SE 0.0026). Inputs frozen in git. A per-seat shrinkage variant was screened and was not better.

# auspol 0.4.146

- **NSW exhaust rates now come from NSWEC's own counts** (`AUSPOL_NSW_EXHAUST_SRC="measured"`, `AUSPOL_NSW_EXHAUST_MEAS_MAJORS="0"`; Pete, 8 Nov, over a 1.4-SE nsw2023 TCP guard miss): the share of votes exhausted at each minor-party exclusion, from the latest NSW election before the target (`scripts/build_nsw_exhaust_measured.R`, now run in rebuild stage 6). nsw2019 gets exhaustion for the first time (from 2015). 20k: seat log loss nsw2019 0.3344 -> 0.3283, nsw2023 0.1849 -> 0.1842; TCP error nsw2019 -0.605, nsw2023 +0.019.
- **Leak fix:** NSW exhaust rates are time-forward (`AUSPOL_NSW_EXHAUST_TF="1"`); 0.4.143-0.4.145 read the target election's own row of the flow file.
- **The compiled seat simulator now handles NSW exhaustion**, so NSW backtests no longer fall back to the slower R loop (nsw2019 859 s, nsw2023 1,040 s at 20k simulations; about 28 minutes per rebuild). Byte-identical to the R loop with and without the Coalition split. No forecast number changes.

# auspol 0.4.145

- **The AEF-7 ledger's two-candidate (TCP) error now scores both models on the same seats** (Pete, 7 Nov): each side's margin for the pairing that actually happened, wherever both have one. Ours 3.654 vs AE Forecasts 3.727 over 667 seats. The old figure, where each side counted only seats its own top pick got right (ours 610, AEF 600), stays as `tcp_mae_pick` (3.616 vs 3.635).
- The TCP reference gains 10 seats new at the 2023 NSW and 2025 WA redistributions, from the commissions' own counts.

# auspol 0.4.144

- Fixed: with `AUSPOL_NSW_EXHAUST` on, a full rebuild stopped at nsw2015 and nsw2011, whose preference data carry no exhaust rates. Those elections now run without exhaustion, with a `BN0x!` warning, exactly as before 0.4.143. Rebuilt 7 Nov 10:30pm: AEF-7 seat log loss 0.2566 (AE Forecasts 0.2825); 35 elections 0.3213; AEF-7 TCP error on common seats 3.587 vs 3.593.

# auspol 0.4.143

- **NSW optional-preferential exhaustion in the seat simulation ships** (`AUSPOL_NSW_EXHAUST="1"`, Pete, 7 Nov). Minor-party ballots can now stop before reaching either finalist, so NSW final-two margins are no longer too narrow (actual on predicted slope, nsw2023 1.41 -> 1.27). Screen: nsw2023 TCP mean absolute error -0.345 (SE 0.171, 79 seats), nsw2019 -0.560; 20k: seat log loss on both NSW pairs 0.2618 -> 0.2566 (SE 0.0006). NSW harness only; no primary vote moves. `AUSPOL_ANCHOR_EXHAUST` stays off: inert under the shipped recipe. `docs/plans/prereg-nsw-exhaust-tcp-2026-11-07.md`.
- Fixed: the NSW exhaust path died on a `NAT` rate the simulator refuses since 83964fdd.
- New: `scripts/build_nsw2019_tcp_official.R` (nsw2019 final two from NSWEC's pages, 93 of 93 seats), `scripts/score_tcp_arm.R` (TCP error, baseline vs arm); `quick_arm.R` and `deciding_run.ps1` keep each run's TCP scenarios.

# auspol 0.4.142

- **The party leader's seat bonus now applies before the seat-poll blend** (`AUSPOL_LEADER_BEFORE_BLEND="1"`, Pete, 7 Nov), where it was fitted. Rebuild: AEF-7 seat log loss 0.2585 -> 0.2572 (AE Forecasts 0.2825); 35 elections 0.3224 -> 0.3216. Published 7 Nov 4:19pm. The spillover to other seats comes from the state poll pool; override recorded in `docs/plans/prereg-leader-before-blend-2026-11-06.md`.
- `AUSPOL_MC_ROUNDS_FROM=<oof csv>` in `fit_minor_candidates.R` (screens only): reuses each election's boosting rounds and skips `xgb.cv`, 440 s -> 73 s.

# auspol 0.4.141

- **The Liberal how-to-vote card order now comes from a researched table** (`AUSPOL_HTV_TABLE="researched"`, Pete, 6 Nov, a correctness fix on a tie): 36 elections from sources dated before polling day (`external/reference/htv/coalition-card-order-researched.csv`). NSW 2019 and 2023 were open tickets, not Greens-last, so they no longer get a Labor-above override. 11 affected elections: -0.0012 seat log loss (SE 0.0029). The live Victorian forecast is unchanged (no 2026 card yet; the 0.67 mix still applies).
- `AUSPOL_LEADER_BEFORE_BLEND` (off, screened, 20k run 7 Nov): the leader-seat bonus before the seat-poll blend, where it was fitted.
- `AUSPOL_MC_LIVE=<election>` in `fit_minor_candidates.R`: per-candidate predictions for an election with nominations and no votes.

# auspol 0.4.140

- `AUSPOL_CLASS_SPLIT` (off): two candidates of one minor class (independents, OTH, OTH_RIGHT) counted as separate runners, extending the Liberal/National split's count. Screened twice on all 35 elections and refused both times (+0.0022, then +0.0016 on better predictions): it fixes Waite, Monash and Morphett but costs the seats an independent actually won. Closed for now (Pete, 6 Nov). `docs/plans/prereg-class-split-2026-11-06.md`.
- `AUSPOL_MC_EXTRA=sal` (off): the per-candidate model with campaign search interest and Climate 200 / Voices backing. Independents' prediction error 7.86 -> 7.57 points; not shipped.
- `scripts/score_class_split.R`: scores a class-split arm on its prereg's terms.

# auspol 0.4.139

- `scripts/scheduled_rebuild.ps1`: run the full rebuild from Task Scheduler at a quiet hour (default 02:00), once enough memory is free (default 8 GB, until 06:00). Never publishes; a late wake-up after its deadline does not run.

# auspol 0.4.138

- `rebuild_forecasts.sh` skips the 6.4-minute bucket split build when its file is newer than everything it reads (prints the decision; a missing input or `AUSPOL_MC_FORCE=1` forces it).

# auspol 0.4.137

- **Three switches shipped (Pete, 6 Nov).** The backtests read each party's statewide trend at its own last poll (`AUSPOL_STATEWIDE_ENDPOINT="party"`); the ALP and LNP departed-member slopes are partially pooled toward the two-party slope (`AUSPOL_DEPARTED_POOL="1"`, your 27 Oct ask, shipped over one tripped guard); the unpolled bucket is split by the file `fit_minor_candidates.R` rebuilds each run (`minor-class-shares-resid-v2.csv`). Seat log loss: -0.0009 (SE 0.0004), -0.0020 (SE 0.0015), -0.0009 (SE 0.0010). The published numbers move at the next full rebuild.
- `rebuild_forecasts.sh` builds the bucket split file before stage 1.

# auspol 0.4.136

- **New switch `AUSPOL_STATEWIDE_ENDPOINT` (off; published numbers unchanged).** `"party"` makes the backtests read each party's statewide trend at its own last poll, as the live forecast does, instead of dropping parties missing from the newest poll (11 of 32 targets; nsw2023 One Nation 4.6 -> 0). Screen on the 11 affected elections: seat log loss -0.0007 (SE 0.0004). Shipping waits on Pete and a tree retrain.
- Tests: the poll-date switch end to end (`test-poll-date-ours.R`) and the BludgerTrack breakdowns reader.

# auspol 0.4.135

- **Polls are dated at their real fieldwork midpoint** where our copy matches AE's (`AUSPOL_POLL_DATE_OURS`, on). AE dated Resolve's two-month state polls about two weeks early. A tie on 38 elections (first-preference error -0.003, SE 0.004); Victoria moves 0.01 points or less.
- `scripts/build_fed_state_breakdowns.R --with-bt` can add BludgerTrack's federal state breakdowns (off: they made three backtests slightly worse).

# auspol 0.4.134

- **Backtest preference flows are now dated by the target election's own cycle** (`statewide_draws_as_at()`, new `.cycle_flow_as_of()`). A data.table name clash dated every target's flows 1969, so backtests used each election's recorded flows instead of the time-forward estimate. Seat probabilities are unchanged (the flows only reach the trend's two-party figure under the published recipe); the backtests' reported two-party numbers move, e.g. nsw2023 implied 55.20 -> 53.97.

# auspol 0.4.133

- **`build_candidacies.R` records the vic2006 winners** (from each seat's final two; ALP 55, LNP 32, IND 1), so vic2010 gets its departed- and sitting-member flags (4 returning members flagged before, 79 after a rebuild). `output/candidacies.csv` itself is not rebuilt yet.

# auspol 0.4.132

- **New arm `AUSPOL_DEPARTED_POOL` (off; the published forecast is unchanged)**: when a Labor or Coalition member leaves, each party's departed-member slope is pooled toward the two parties' combined slope, with the between-party spread taken from earlier elections, in place of the flat 1 below 40 seats. Screens pass (AEF-7 not worse; the eight affected elections 1.55 SE better); the all-elections run decides it. `docs/plans/prereg-departed-slope-pool-2026-11-05.md`.

# auspol 0.4.131

- **Election night: Narracan's booth swing is measured against its 2018 booths** (`output/booths-vic2026-ref.csv`; its 2022 poll was a supplementary with no Labor or Nationals candidate). Rows spliced in from an older election feed the swing only: `night_turnout_table()` and `night_early_frac()` leave them out.

# auspol 0.4.130

- **Fetchers send the repo URL as their contact, not Pete's email** (eight scripts, including the daily Wikipedia poll fetch).
- **Federal polls' state breakdowns end at 6 Oct for good**: Wikipedia deleted those sections on 24 Oct. `build_fed_state_breakdowns.R` now refuses to write fewer or older polls than are on disk.
- The vic2026 search-interest anchor is the current Premier, Ben Carroll.

# auspol 0.4.129

- **Poll lean by company, sponsor and method, all refused**: `poll_lean_table()`, `poll_sponsor_class()`, `poll_method_class()` and the anchor-strength and recent-poll-class switches (`AUSPOL_ANCHOR_SD_MULT`, `AUSPOL_LEVEL_RECENT_CLS`), each off at its published value; none passed on 38 elections. `poll_wiki_path()` is the one place the Wikipedia poll table is found.
- The MP-slope tables now match the 1 Nov rebuild (sa2026 absent votes), which the daily forecast had not been reading.

# auspol 0.4.128

- **Liberal how-to-vote card fit reads one table everywhere**: the published forecast read a partial set of transfer files (Liberal->Labor 35%, backtests 37.9%, What-If job 40%, which failed every What-If publish from 31 Oct). The shipped coalition-split table is now the only source when present.
- Breakout mixture scope switches (`AUSPOL_BREAKOUT_MIX_CLASSES`, `AUSPOL_BREAKOUT_MIX_NEW_ONLY`), off.

# auspol 0.4.127

- **South Australia 2026 absent votes** (138,549, 12%) now in every sa2026 share; Cheltenham's reversed duplicate absent batch dropped (`BC2r`). Published 1 Nov: 35 elections 0.3256, sa2026 0.2482 -> 0.2420.
- **Freshness gate**: an old local copy stops a run; quiet pollsters only warn (`PFQ1!`), NA-safe.

# auspol 0.4.126

- **Recency-weighted how-to-vote card rows ON** (`AUSPOL_HTV_RECENCY_HL = "8"`): 35 elections -0.0001 (SE 0.0000), moved seats -0.0053.
- **Stale local poll guards**: `anchor_clone_age()` and an `ANC1` line every run (`ANC1!` past 2 days); `poll_layer()` takes the newer poll table and prints it (`PZ0`); `scripts/refresh_local_poll_inputs.sh`.
- **True poll snapshot** on the release (`scripts/build_poll_snapshot.R`): the polls the run read, with Source/Origin.

# auspol 0.4.125

- **Liberal how-to-vote card probability** (`AUSPOL_HTV_CARD_P = "vic=0.67"`, live only): with no published 2026 card, the forecast simulates both cards and mixes the draws (HTV2; `htv_card_p()`, `htv_mix_sims()`); the night state and `night_run_update()` mix the same way. Footscray ALP 0.72 -> 0.64, Pascoe Vale 0.56 -> 0.50. Add the vic2026 card row when published.
- `AUSPOL_HTV_RECENCY_HL` (off, prereg `plans/prereg-htv-recency-2026-10-31.md`): recency weights on the card flow rows.
- Night 2CP: optional per-draw flow from each draw's own primaries (`night_apply_tcp(own_fp =)`, `--tcp-own-fp`, off).
- `AUSPOL_FLOW_SD` refused (no seat moves more than 0.021 over 35 elections).

# auspol 0.4.124

- **Surge mixture OFF** (`AUSPOL_SALIENCE_SURGE_V2 = "0"`): it added ~+36 points to a third of draws in high-salience seats, sitting MPs included (Spender 2025 34.2 -> 69.3 in 19% of draws). 35 elections at 20k: +0.0002 (SE 0.0028), every clause passed (`docs/plans/prereg-surge-off-2026-10-31.md`). Independents keep the 17 Oct spread.
- **Night 2CP flow floor back to 0.01** (0.065 never helped on the real-night replays); **`scripts/night_replay_vec.R`** replays Victoria 2022 from the VEC's hourly snapshots through the live conversion.
- `scripts/score_surge_off.py` (prereg clause scorer), `scripts/fetch_state_commissions.py` (raw fetcher).

# auspol 0.4.123

- **Election-night fixes ON by default** (`night_run_update()`, `night_cycle()`; flags `--surge-fade`, `--tcp-center`, `--tcp-flow-floor`): the pre-election surge fades as each seat is counted, the two-candidate update centres on the median draw, and the flow sd floor is 0.065 (measured; was 0.01). Real-night replays of fed2022 and fed2025 from the AEC's archived feed: seats wrong at 3am 4 -> 1 and 7 -> 4; Wentworth 2022 never called -> called 7:45pm (`docs/reviews/night-replay-real-feed-2026-10-31.md`). NW17 stops on a non-finite floor.
- **Real-night replay** `scripts/night_replay_feed.R` (AEC feed parser `scripts/parse_aec_mediafeed.py`); win probabilities can no longer sum above 1 after the 2CP update.
- **`AUSPOL_STATE_FLOWS_AEC`** (OFF): AEC same-state federal flows for state statewide flows; no effect on any seat (statewide flows reach only the draws' anchoring), so not shipped.

# auspol 0.4.122

- **Booth lean for a party new to a seat on election night** (`night_council_lean()`, `project_seat_from_booths(lean =)`, runner `--council-lean=output/council-fp-2022.csv`): a party with no lower-house booth history in a seat (One Nation in 2026) is projected from each booth's previous upper-house vote plus its counted swing, not its raw counted share. vic2022 replay with each class made "new": projection RMSE 3.03 -> 2.41 points (real history 2.45). Named parties only.
- **Partly counted early vote** (`night_early_frac()`, `project_seat_from_booths(early_frac =)`): built and tested, worse on an approximated replay (RMSE 0.95 -> 1.15), so OFF (`--early-partial=1`); re-test on the 25 Nov trial.
- **Night replay explainer tooling**: `scripts/night_replay_detail.R` (per-seat, per-update detail), `scripts/score_night_replay.R`.
- Docs: wa2017 / fed2019 walk-throughs; independent-gap carry walk (line closed).

# auspol 0.4.121

- **VEC final candidate list** (`scripts/fetch_vec_candidates.R`, `build_candidacies.R` BC10v): parses the VEC's Candidates set-up file (from 10 Nov) and makes it vic2026's list, replacing the Wikipedia/ABC union. Proven on the VEC's 2022 file: all 731 vic2022 candidacies matched with the same class (`scripts/check_vec_candidates_vic2022.R`). Refuses a truncated file, anything but 88 districts, and two same-key candidates in one district. Dry run of the build and of `AUSPOL_NOM_LIVE=1` passed on a stand-in list.
- **Seat trace** (`AUSPOL_TRACE_SEAT=<seat>`, diagnostic): `fit_seats_full.R` prints one seat's row after every stage (TRS0/TRS1) and the tree contributions per class (TRS2, in its own error handler). Mildura traced: Cupper 33.9 -> 21.3.
- **Arms built and left off:** `AUSPOL_IND_GAP_RESTAND` (merged from its branch; yes/no form refused on AEF-7), `AUSPOL_SWING_FORM=hybrid` (logit move for a falling class in `dev_slope()`; refused on AEF-7, +0.0036, SE 0.0028).
- **Three Mildura questions measured** (`docs/reviews/`): the trees' cut on returning independents, One Nation's proportional fill, the small-share floor. All kept as shipped.
- vic2026 benchmark capture 30 Oct (all eight sources).

# auspol 0.4.120

Covers 0.4.117-0.4.119 too, which were version bumps with no entry.

- **MP-slope pool SHIPPED** (`AUSPOL_MP_SLOPE_POOL=1`, `R/mp_slope_pool.R`, `scripts/fit_mp_slope.R`): each class's sitting-member slope is shrunk toward the all-class slope, w = tau^2/(tau^2+se^2), time-forward, one rule in `fit_seats_full.R` and all seven harnesses. Removes live's `n_member >= 8` cutoff. All 35: seat log loss +0.00014 (SE 0.00020); the live Victorian forecast is byte-identical (no sitting minor or independent member). `output/mp-slope-pooled.csv` is git-tracked for CI.
- **Night JSON swing** (`night_booth_results(conv, ref)`, `night_seat_swing()`, `night_seat_swing_safe()`, `night_build_json(swing =)`): `sn` per booth and `swing` per seat, Labor minus Coalition first preferences in points, so the live map's arrows draw. Equal to the page builder's booth swing on all 1,325 vic2022 booths; a damaged reference table drops the swing only (NW14).
- **Switch registry enforced** (`scripts/non_model_switches.R`, `mr4_scan()`, `tests/testthat/test-switch-registry.R`): every `AUSPOL_*` switch read in code is registered in `published_flags.R` (29 added at their existing defaults, AEF-7 byte-identical) or listed as run, diagnostic, builder or retired; CI fails otherwise.
- **Daily forecast on time** (`.github/workflows/forecast.yaml`): started by the inthegame-blog worker with `daily=true`; the late GitHub schedule is a gated fallback that skips when the day's run exists.
- **Night backup** (`.github/workflows/night-backup.yaml`): fetches the time-forward flow manifest and reads the flow tag from `published_flags.R`.
- Arms built and left off: level conservation (`R/level_conserve.R`, refused; its weights fix), F16 row-shift-exact (not passed), F18 pre-tree nomination zero (`AUSPOL_NOM_LIVE_FILE` test override). Test: `seat_sd` inert under the shipped `level_sd`.

# auspol 0.4.116

- **Night state from the published forecast** (`scripts/fit_seats_full.R`): every run saves `output/night-state-<stem>.rds`, everything its final simulation takes, so the election-night runner starts from exactly that forecast (`night_runner.R --state=`). Simulating from the saved state alone reproduces the published seat probabilities and seat totals exactly. The daily workflow uploads it to the `forecast-latest` release; polling day's copy is the one used on the night. Until now only the backtest harness could save one, so 2026 had none.

# auspol 0.4.115

- **Per-booth results in the night JSON** (`night_booth_results()`, `night_booth_results_safe()`, `night_build_json(booths =)`): each reported ordinary booth's first preferences (Labor, Coalition, Greens, other) and the VEC's two-candidate count once posted, by district, for the live page's map. Any error in it drops the block (NW13) and the seats still publish.

# auspol 0.4.114

- **Night JSON for the live page** (`night_build_json()`): each party's seat-count histogram, each candidate's afternoon first preference, and the VEC's raw two-candidate count per seat beside the flow projection and the model's estimate. `scripts/night_replay_json.R` writes a replayed vic2022 night as the runner would.
- **Night upload** (`scripts/night_publish_r2.sh`, `night_loop.R --upload-key`): each good cycle goes to R2 `auspol/night/<name>.json` with a 30-second cache; refuses damaged, afternoon or stale files and any key outside `auspol/night/`.

# auspol 0.4.113

- **Election-night update** (`night_booth_update()`, `night_tcp_obs()`, `night_apply_tcp()`): the afternoon forecast updated from counted booths through the shipped simulator, with the VEC's 2CP count as evidence on the preference flow and pooled vote-type gaps. vic2022 replay seat log loss 0.2643 (afternoon) -> 0.1133 at 10% counted, 0.0929 at 50%. Switches default off; the published forecast is unchanged.
- **Election-night runner** (`night_cycle()`, `scripts/night_runner.R`, `scripts/night_loop.R`): VEC feed snapshot -> raw archive -> booth tables -> update + simulate -> atomic JSON. Refuses to publish on a seat/feed mismatch, a damaged or stale snapshot, no turnout file, or a seat with no listed voting centres (NW1-NW12). Counted share from enrolment x the seat's previous night-vote rate.
- **Upper-house results** 2022 and 2018 (`scripts/fetch_council_results.R`, `output/council-*`).

# auspol 0.4.112

- **Port 3C shipped** (`AUSPOL_SEAT_SWING_PORT_3C="2"`): the seat-swing port no longer treats a federal Coalition line-up change as a swing the state seat shares. Null on the 20k deciding run over 2,931 seats; Bendigo West Nationals 0.54 -> 0.19. Post-xgb (stage 1 pins it to 0). Republished from stage 6.
- **VEC election-night feed reader** (`vec_feed_latest()`, `vec_feed_read_lh()`): newest snapshot and the verbose Assembly XML into tidy tables, for the live model (#148). Adds `xml2` to Imports.

# auspol 0.4.111

- **Value-odds page** (`scripts/value_odds_vic2026.R`, template `scripts/value-page-template.html`): our published Victoria 2026 seat probabilities against every Sportsbet, TAB and Betfair price on a capture date, with edge, a value table and a click-through per seat. `snapshot_benchmarks.R` runs it after each capture (VB19). Scraped names are escaped.
- **Port 3C screened** (`AUSPOL_SEAT_SWING_PORT_3C`, still off): no measurable effect over all 35 elections, controls byte-identical; Pete chose to ship after the 20k deciding run. Contested-seat research in `docs/reviews/*-2026-10-28.md`.

# auspol 0.4.110

- **`AUSPOL_ROW_SHIFT_EXACT`** (audit F16, off): the salience and seat-poll blends can keep the cells they moved exact and scale only the others, instead of rescaling the whole row. Rows where the moved cells reach ~100 beside unmoved cells, or that have an NA cell, fall back to the rescale (RSX1).
- **`AUSPOL_NOM_ZERO_PRE_XGB`** (audit F18, off): zero the classes with no standing candidate before the live trees as well as after; stops on any failure while on.

# auspol 0.4.109

- **Census table v2.** `scripts/build_census_features.R` retired; `build_census_features_vintage.R` builds from raw files, puts qld2017 on the 2021 reaggregation, adds previous-election rows for every pair, and stops (CW11) on any census published after polling day. Rebuilt and published 27 Oct: pooled seat log loss 0.3245 -> 0.3241, AEF-7 0.2643 -> 0.2638.
- **Scenario CI.** R install steps time out at 10 minutes and retry once after releasing the orphaned dpkg lock; CSC7 compares within 0.005 instead of 1e-8.
- **Forecast cron** at 17:37 UTC (was 20:00, where runs started 2-7 hours late).

# auspol 0.4.108

- **Same-person sitting-member rule shipped** (`AUSPOL_RETURNING_MEMBER_RULE` default `"1"`): `historic_elected` now marks the member holding the seat when the election was called (previous general-election winner or a later by-election winner), not any surname/initial match at any earlier election. Candidacies rebuilt and the trees retrained; published 2026-10-26.
- **What-if scenarios carry the forced vote into the pre-blend level (LLP2)**, so scenarios run with `AUSPOL_LIVE_LEVEL_PRED_TREND=1`; a +0.0 scenario is byte-identical to the published forecast.
- **CI fetches the One Nation Senate tables** (`onp-senate-vic2026.csv`, `onp-senate-nsw2027.csv`) from `shipped-models` and fails if missing or empty; `promote_rebuild.R` writes the NSW one.
- `state_swing_adjustment()` removed (no callers). `scripts/build_vic2026_salience_corpus.R` retired: it wrote raw search level as `jump`, ~1000x the backtest scale.

# auspol 0.4.107

- **`fp_now` first-preference shares add to 100.0** on the Victorian and every `build_trend_page_data.R` page (issue #131; they summed to 97.5 for Victoria and 98.2 for NSW because each party's trend is fitted alone). The exported endpoint means are rescaled to 100 and rounded by largest remainder (`R/fp_now.R`), the 95% half-widths scaled by the same factor and centred on the rounded mean; the build stops unless the sum is 100 +/- 0.1 (log line `TP4`). Display only: the trend series, the headline two-party estimate and the seat forecast are unchanged. Rescaling, not a joint refit, because a refit would move published numbers.

# auspol 0.4.106

- **Victorian 2026 external benchmark**: rival seat calls (AE Forecasts, the Global Election Simulator, Jago's calculator on our shares) captured on fixed freeze dates by `scripts/snapshot_benchmarks.R`, and a scorer built before any result (`scripts/score_benchmarks_vic2026.R`). A GES map colour the reader does not recognise now stops the capture instead of becoming an independent call.
- **The model registry parses the code** rather than grepping text, so comments and longer switch names no longer count as reads (audit F20). The backtests now honour `AUSPOL_MINOR_DEFECT` as the forecast does; nothing changes at the published settings.

# auspol 0.4.105

- **The seat context is rebuilt in every rebuild** (Pete, 20 Oct: "Ship the fix"). The old file was stale at 24 of 35 elections, so the shipped incumbent/retiring fill missed 11 of them. Pooled seat log loss +0.0014 (SE 0.0014): the 11 newly filled elections -0.0073, the other 24 +0.0040 from retraining alone. The first-term flag is rebuilt from our candidate corpus (97.3% agreement with the anchor's seat file), and 41 by-elections were added.
- **Backtest file tags are an md5 hash**, and the SA backtest refuses to overwrite another election's results. The old tag gave sa2010 and sa2022 the same file name in one rebuild, and that tripped the rebuild's stability check.
- Built and off, all refused at 20,000 simulations: contest features in the trees (`AUSPOL_XGB_CONTEST`), the contest base for new-to-seat One Nation (`AUSPOL_CONTEST_BASE`), and the first-term flag filled from our corpus (`AUSPOL_SEAT_CONTEXT_SOPH`).

# auspol 0.4.104

- **The forecast no longer counts the statewide polling miss twice** (`AUSPOL_SW_NET_LIVE`, `AUSPOL_HARNESS_SW_DRAWS="net"`, audit F4): the seat-level spread is re-derived net of the statewide draws, and the state backtests now simulate the same statewide spread the forecast publishes. 35 elections at 20,000 simulations: seat log loss -0.0014 (SE 0.0006); shipped on Pete's override of the no-election-worse clause (sa2014, wa2021). Victoria: same favourite in all 88 seats, slightly more decisive odds.
- `AUSPOL_FP_EXTRA_SD`: the statewide widening (2.419) is now a switch, unchanged by default.
- Built and off: the error shape standardised by the composition factor too (`AUSPOL_ERROR_DIST_COMP`, audit F9), screen pending.

# auspol 0.4.103

- **The surge feature no longer learns from future elections** (`AUSPOL_SURGE_H_TF`): each election's search-interest surge chance comes from earlier elections only, and fed2025 gets real values instead of a filler 0. Overall neutral (35 elections +0.0005, SE 0.0009); kept on Pete's call.
- **The live xgb layer reads the prior-election votes it was trained on** (`AUSPOL_LIVE_SEATPREV_RAW`, audit F11). No live win probability moves by more than 0.05.
- **Seat-poll corrections file**: Wikipedia's Melbourne RedBridge 2024 row had its three figures in the wrong columns; the published figures replace it, and a self-contradiction check found no other real error in 1,017 polls.
- Built and off: heavy-tailed seat-poll error (refused), the demographic correction delivered in full (not yet screened).

# auspol 0.4.102

- **Seat polls weighed by how good they are** (arm H, eleven `AUSPOL_SEAT_POLL_*` switches): each poll by its own quality, recency and sample (opt-in polls start near zero), a firm's releases share one floor, every election's polls carry a shared miss, a poll only counts for parties or candidates it names, independents are measured by direct seat polls, and a candidate's rise in search interest gives them more room. 20k deciding run, 35 elections: polled seats -0.0136 (SE 0.0021), all seats 0.3190 -> 0.3176 (SE 0.0008), AEF-7 0.2676 -> 0.2622. McMahon 2025, where one opt-in poll had the independent at 41: Labor 0.27 -> 0.92 to win.
- **The live forecast now matches what was trained and scored** (pipeline audit F1-F3): the xgb layer gets a per-class statewide level, the live base gets the minor-defector discount, and the major-defector discount is fitted rather than fixed at 0.282.
- **Liberal and National counted as two candidates** where both stand; **seats with a strong independent** get a wider, heavier-tailed spread; a list of the 10 latest polls on the site.
- Pre-registration rules: one standard decision rule; a large gain in one election is no longer a reason to refuse.

# auspol 0.4.101

- **35 scored elections** (was 22): vic2010, wa2021, nsw2011/2015, qld2012/2015/2017, sa2010/2014/2018, nt2016/2020/2024, scored each election x sqrt(formal votes); training rule P4 (demean + decay); leak fixes to the conserve fit and MP slopes.
- **Seat-size spread** (`AUSPOL_SIZE_SD`): small seats get a wider per-cell sd, fitted time-forward on seat size. 20k deciding run, 35 elections: seat log loss 0.3319 -> 0.3249 (SE 0.0039); NT favourites had been called 0.945 and won 8 of 19.
- **Own poll sources**: Poll Bludger and BludgerTrack layers, pollster archives for fed2007 (`AUSPOL_POLL_ARCHIVE`), and a thin-cycle statewide estimate in place of the 8-poll cliff (`AUSPOL_THIN_CYCLE`).
- **Tasmania and the ACT** on a Hare-Clark path (`R/hare_clark.R`), pooled log loss 0.496 against a naive 0.974, with ticket-changers carrying part of their vote (`AUSPOL_HC_DEFECTOR`).
- Census rows dated after polling day are blanked; an unnamed pollster no longer crashes the daily forecast.

# auspol 0.4.100

- **The poll trend reads our own poll source**, our Wikipedia scrape layered over AE Forecasts' file (`AUSPOL_POLL_SOURCE=layered`, Pete's call). It corrects AE's swapped rows (RedBridge Victoria 2-8 Oct 2026 had the Greens and One Nation swapped) and adds polls AE lacks (Resolve 6-10 Oct). Each scraped row is checked against its own published two-party figure. Over 22 elections seat log loss is unchanged within noise (0.3171 -> 0.3173, SE 0.0028). The daily job refetches the live Victorian, NSW and federal pages. Moving off AE entirely is the next step.

# auspol 0.4.99

- The daily forecast job refetches the three live leadership polling pages (Victoria, NSW, federal) and refreshes their leader ratings, so the pages' leader charts stay current without a republish. Never fatal: on failure the published table is used.

# auspol 0.4.98

- **Leader ratings on the forecast pages** (Pete, 2026-10-12): preferred premier/PM, satisfaction and net satisfaction for every leader the polls ask about, plus AE's government-leader approval, under a new `leaders` key in the page data (`leader_page_data()`, `scripts/build_leader_ratings.R`). Display only: leader approval was tested as a forecast input and refused (`docs/plans/prereg-leader-approval-miss-2026-10-12.md`). The current federal term's leadership polling page is now fetched.
- The page data escapes `<`, `>` and `&`, because scraped pollster names now reach a `<script>` block.

# auspol 0.4.97

- **Federal polls now count a little toward a state election** (`AUSPOL_LEVEL_FED_R=0.15`, Pete's choice). A federal poll's state breakdown joins the recent-poll level at 0.15 of a state poll of the same age, corrected by the state-minus-federal gap over the last 90 days. Seat-neutral over 22 elections (log loss +0.0001, SE 0.0001). Live Victoria moves 0.1 point or less; live NSW about 1 point, because it has few recent state polls. The data comes from `output/fed-state-breakdowns.csv` (`scripts/build_fed_state_breakdowns.R`, rebuild stage 5b), which the daily forecast downloads.
- Measured and refused: making the poll trend responsive enough to replace the recent-poll blend (`AUSPOL_TREND_SIGMAS`, `AUSPOL_TREND_RW_MULT`, `AUSPOL_TREND_SZC`, all off). A faster trend only catches up with the blend and is worse 90 days out.

# auspol 0.4.96

- The 20-day level decay is now measured: over 22 elections it beats no blend, seat log loss 0.3163 -> 0.3110 (SE 0.0037). No change to the forecast.
- New flow experiments, all off by default: recency-weighted flow rates (`AUSPOL_FLOW_RATE_HL`) and flow trees trained on time-forward rates (`AUSPOL_FLOW_TF`, models from `scripts/fit_xgb_flows_tf.R`). A misconfigured arm now stops instead of quietly scoring a different model.
- New `scripts/score_flows_oracle.R` scores preference flows with the primary vote taken out. The time-forward trees cut flow error from 14.21 to 11.75 points over 18 elections; whether to ship them is undecided.
- The Victorian page no longer runs the retired two-party seat model to draw its pendulum. The page is unchanged.
- **The time-forward flow trees ship** (`AUSPOL_FLOW_TF=1`, tag `tf2`, 2-year half-life). Preference flows are learned only from elections before the one predicted, recent ones counting more. One Nation to Liberal in Victoria moves from 64% to 72%. The rebuild trains them at stage 4c and the daily forecast downloads the Victorian model; a published rebuild must precede the merge to main.

# auspol 0.4.95

- The day-before level now weights every poll of the campaign by age (half-life 20 days, Pete's choice) instead of a hard 28-day window. Not separately measured at 20 days; the 10-day version tied the window.
- New `scripts/check_poll_coverage.R` compares AE Forecasts' poll files with Wikipedia (4 genuine final-month gaps found).
- `quick_arm.R` can reuse a cached baseline across code edits after a canary check (`--reuse`, opt-in).

# auspol 0.4.94

- The day-before statewide level for Labor, the Coalition and the Greens now leans on the last 28 days of polls (`AUSPOL_LEVEL_RECENT`), because the poll trend lagged late movement: Victoria 2022 had the Coalition at 31.4 against polls of 34.1 and a result of 34.5, which pushed Labor's two-candidate share 5-8 points too high in Richmond, Footscray, Brunswick, Preston and Pascoe Vale. Over 22 elections seat log loss 0.3239 -> 0.3172, AEF-7 ledger 0.2732 -> 0.2682; shipped on Pete's override (1.7 SE, and NSW 2019 worse by 0.045). No live effect until polls land in the final 28 days.

# auspol 0.4.93

- An independent with a small personal vote elsewhere is no longer handed the seat's generic independent level: their own record can lower their starting vote (`AUSPOL_IND_PERSON`, shipped on Pete's override after it missed its pre-registered bar). Malvern 2022 independent 8.6 -> 1.7 (actual 1.6). Seat log loss over 22 elections unchanged (0.3239); AEF-7 ledger 0.2733 -> 0.2732. Victoria 2026 today: Broadmeadows independent 5.4 -> 3.9.

# auspol 0.4.92

- Candidate names scraped with web-page codes (`O&#39;BRIEN`) are decoded, and the candidate file build stops if any survive. No forecast number changes: name matching already ignored punctuation.
- The AEF-7 ledger gives the table more room: scores and notes collapse, and the candidate table keeps Election and Seat in view.

# auspol 0.4.91

- The forecast runs about 10 seconds faster: seat-poll data is read once per run instead of once per call (the seat-poll step 28 to 17 seconds). Every output is byte-identical.

# auspol 0.4.90

- New: `output/published-predictions.csv` holds every published prediction in one file: every party in every seat across all 22 elections, with candidate, our primary, the actual, the miss, our win probability and AE Forecasts' primary where they have one. Rebuilt with the ledger.
- The AEF-7 ledger has an "Every candidate" view sorted by miss, since the biggest misses are often not the winner, and the public copy no longer garbles its symbols.
- `fit_seats_full.R` prints how long each stage took (SQ1/SQ2).

# auspol 0.4.89

- The NSW 2027 forecast now applies the leader-seat bonus: Chris Minns in Kogarah and Kellie Sloane in Vaucluse, +2.76 points each, the same fitted bonus Victoria's leaders get. The leaders list had stopped at NSW 2023.

# auspol 0.4.88

- No change to the published forecast. Four ideas for independents and statewide polls were built, measured and refused; their switches stay off: weighting statewide polls by sample size (only 16.8% of polls report one), by pollster track record, or by noise estimated from earlier elections; a typical-vote start for new independents (`AUSPOL_IND_TYPICAL`); a two-part independent mixture (`AUSPOL_IND_MIXTURE`, seat log loss +0.0332 over 22 elections); and a dedicated independent model.
- Fixes found in review: the poll-scoring table's `year` column held each poll's vote share (understated a reported standard error, no verdict changed); the federal backtest's mixture arm used the wrong seat names when several elections ran in one process; the statewide poll scraper now stops on polls dated in the future.

# auspol 0.4.87

- Seat polls fade with age instead of being cut off at 90 days. Each poll in a seat counts by how recent it is (its weight halves every 34 days for Victoria 2026, fitted on earlier elections) and how precise it is (seat sample size, plus a noise floor fitted separately for MRP, direct and sponsored polls). Warringah 2019's poll, 98 days out, now counts; so do 350 other polls the window dropped.
- The seat-poll blend weight starts from Pete's prior of 0.75 instead of 0, so the first elections with seat polls use them (Mayo 2016: Sharkie 3.2 -> 18.6, actual 34.9).
- A pollster release labelled MRP counts as MRP even when it covers fewer than 20 seats (YouGov's final 2025 release).
- Together, on the six elections with seat polls (20,000 simulations): seat log loss 0.2705 -> 0.2675, 5 of 6 better. The other 16 elections do not change.
- Seat-poll file: sample-size ranges read as their midpoint (500-700 had become 500700) and "Mid-May"-style dates parse (six polls had no date and were dropped).
- New: `scripts/biggest_misses.R` ranks the biggest primary, two-party and seat log-loss misses from the newest published run, with each seat's registry verdict.

# auspol 0.4.86

- Every diagnostic check code now means one thing: 156 codes that meant different things in different files were renamed, and a test stops a new collision. Printed labels only; no forecast number changes.
- `docs/MODEL-REGISTRY.md` explains every switch; none is left unexplained.

# auspol 0.4.85

- The ITG New South Wales page gets the data for its three hidden sections: district regions (`external/reference/nsw/nsw-district-regions.csv`, 9 regions), the poll-trend chart (`nsw2027-page-data.json`, from `scripts/build_trend_page_data.R`) and the per-seat pages' 2023 results and booths (`web/nsw2023-results.json`, `web/nsw2023-booths.json`). No forecast number changes.
- `scripts/check_like_ci.R` no longer reruns the slow package check just because a merged PR bumped the version.

# auspol 0.4.84

- The what-if publish step runs in plain Python (`scripts/combine_scenarios.py`) instead of R, so it no longer waits up to 16 minutes for an R install. Same numbers as the R version (0 of 144 differences on the test set) and the same checks.

# auspol 0.4.83

- New South Wales gets the what-if slider's scenarios (`scenario-nsw2027.json`, daily while NSW publishes) and a district map (`web/nsw2027-districts.topojson`, 93 districts) for the ITG NSW page.

# auspol 0.4.82

- `scripts/published_flags.R` now lists every switch the published forecast reads: 12 that the code read with no entry there were added at the values they already ran at, and 13 defaults in `fit_seats_full.R` that contradicted the published value were corrected. The forecast is byte-identical.

# auspol 0.4.81

- New South Wales 2027 is published daily (turned on 2026-10-08), now to R2 as well as the release, so the ITG page can read it. First run: Labor 46.9 expected seats of 93, a 54% chance of a majority, hung parliament 46%.
- `docs/CONSTANTS.md` code references refreshed: 14 of its `file:line` citations had drifted.

# auspol 0.4.80

- The daily what-if publish step installs only the two packages it uses, cutting about ten minutes from each morning's run.

# auspol 0.4.79

- The what-if slider's scenarios are rebuilt every day: after the forecast publishes, eight parallel jobs rerun it with One Nation, Labor, the Coalition or the Greens forced to nine statewide levels, read both ways, and `scripts/combine_scenarios.R` publishes `scenario-vic2026.json` for the ITG page. The "polling" run at today's level must match the published forecast exactly, or nothing is published.

# auspol 0.4.78

- What-if runs (`AUSPOL_FORCE_FP`) now move the other parties the way the model's own statewide simulations move them, for any of One Nation, Labor, Coalition or Greens. Each point of One Nation costs the Coalition about 0.53 and Labor 0.17. Every run writes these rates to `output/statewide-draw-betas-<target>.csv`.
- Two readings, set by `AUSPOL_FORCE_FP_RULE`: `draws` holds the party at exactly X in every simulation ("if One Nation gets X%"), `draws-polled` keeps the usual uncertainty around X ("if One Nation is polling X%"). The older South Australia rule is still there as `sa`. The published forecast is unchanged.

# auspol 0.4.77

- New South Wales 2027 has every feature table Victoria has: census rows for the demographic correction and council history (44 of 194 provisional candidacies have a council record). A publishing path is built but OFF (`AUSPOL_PUBLISH_NSW2027`): promotion ships the NSW tables and election files, and the daily workflow runs the NSW forecast after Victoria has published everywhere.
- The daily run's council features now read each election's own table; they had read Victoria's by name, which would have left New South Wales with none.
- Every forecast run prints the preference flows it actually uses (`FL0`), because the flow file's number is not the one used: the model re-estimates it from earlier elections.

# auspol 0.4.76

- A seat poll whose Liberal and National columns were one merged cell on Wikipedia no longer counts the Coalition twice (`AUSPOL_SEAT_POLL_COALITION_DEDUP`). Nicholls 2022 read as Coalition 82% and pulled the forecast to 55.3 against an actual 44.2; it was the only such poll in 1,210. Fixing it raises the seat-poll weight later elections learn, which costs Victoria-style MRP-heavy elections a little (federal 2025 share error +3%).
- A seat-poll weight learned from a single seat now counts as no information (weight 0) instead of certainty. Federal 2019 had used weight 1.0 from one 2016 poll in Mayo; its seat log loss improves 0.2402 -> 0.2318.
- Departed independents: the corpus-wide 0.38 retention rate (15 cases, measured on later elections too) is replaced by a rate fitted only on earlier elections (`AUSPOL_DEPARTED_SUCCESSOR`). Ledger 0.2741 -> 0.2739.
- `scripts/quick_arm.R` screens a model change in minutes: only the affected elections, at low simulation counts, against a cached baseline on the same seed.
- The published seat script runs for any target election (`AUSPOL_TARGET`, default Victoria 2026, which is byte-identical). New South Wales 2027 now runs end to end with a provisional candidate list, every by-election since 2023, and a corrected two-party prior. It is not published yet.
- Tested and not shipped: seat polls from public pollsters only, polls read relative to their own release, a clustered leader-seat bonus, a sitting-independent first-defence term, and a trend that follows surging parties faster (the August poll-lag verdict stands).

# auspol 0.4.75

- An independent nobody has heard of (the only independent in the seat, with no earlier vote anywhere) is shrunk by a factor learned from earlier elections in the same state, capped so it only ever lowers. In practice this is Victoria, where such candidates had been over-called by about 3 points each in 2014, 2018 and 2022 (live Victoria 2026: factor 0.74 on 13 candidates). Backtest: changed cells' squared error 1,200 -> 1,035; seat log loss 0.2742 -> 0.2741. An uncapped version, raising these candidates where they were under-called (federal, NSW), was tested and refused: those groups mix a few strong candidates with many weak ones.
- The AEF-7 ledger's winner-primary column showed the base projection instead of the published forecast (Goldstein 2022: 3.1 shown, 27.1 published). Fixed; the ledger page also carries a v59 changelog entry.
- The daily forecast can no longer be stopped by a missing input for the new-independent shrink: the file it needs is published and downloaded, and a failure is printed and skipped.
- Tested and not shipped: a state-level defector rate with cross-seat matching.

# auspol 0.4.74

- A major party (Labor, Coalition, Greens) returning to a seat it skipped last time starts from its own share at the last election it contested that seat, swung by the statewide change, instead of zero. Live Victoria 2026: Narracan Labor (no candidate at the 2023 supplementary election) 4.4% -> 10.0%. Backtest: Richmond 2022 Liberals 0.0 -> 5.2 (actual 18.8); seat log loss 0.2738 -> 0.2742 (within 1 SE). Applied after the xgb layer through the frozen as-at models, as the live forecast does, so the backtest models are not retrained on it.
- New measurement path (`AUSPOL_XGB_BASE_DELTA`): a fix to the base projection is scored by re-predicting only the changed seats through the frozen as-at models. A rebuild with nothing changed reproduces every number exactly; before this, retraining moved unrelated elections and refused every small targeted fix.
- Tested and not shipped: the general re-entry prior (One Nation over-filled in Queensland 2020) and a state-level defector rate with cross-seat matching (defectors keep either about a quarter or nearly all of their vote, and nothing yet separates the two).

# auspol 0.4.73

- Built, off, not shipped (`AUSPOL_DEFECTOR_STATE = "0"`, pre-registration pending): the state-level defector carry without the `min_n = 5` cliff (target level's median shrunk toward the all-level median by n/(n+3)), a sitting member of one seat who stands non-major in another seat of the same jurisdiction treated as a defector (Bowler, Kalgoorlie 2008; D'Orazio, Morley), and the old seat's class giving up what they carry. Shared functions only: `fit_defector_discount()`, `personal_prior_vote()`; the six harnesses and `fit_seats_full.R` get it with no edit.
- A seat poll's "other" figure is split across One Nation, the minor right and other minor parties in proportion to what the pre-election forecast expects of each beyond what the poll already names. Fixes a regression from 0.4.72: Kennedy 2022 (Katter, filed as "other" by the poll) 19.5 -> 47.3 (actual 46.1). Seat log loss 0.2757 -> 0.2738 (AE Forecasts 0.2825); fed2025 slightly worse (+0.0048).
- Re-entry prior wired into every harness and the live forecast, OFF: the WA harness's own copy trained on later elections and now uses the shared time-forward fit. Both the general prior and a majors-only carry were tested and refused (One Nation over-filled in Queensland 2020; retrain noise larger than a four-cell fix).
- Tested and not shipped: per-jurisdiction "others" scale, class-by-jurisdiction xgb calibration. Reviews of major-party error, statewide spread (calibrated) and the Victorian majors shortfall.

# auspol 0.4.72

- Independents are read from their seat polls. When a poll files the independent under "other", that figure counts as the independent's where the seat's independent is endorsed or sitting; independents get their own time-forward seat-poll weight; the Mayo 2016 and Wakehurst primaries are added from published polls. Goldstein 2022 13.5 -> 27.1 (actual 34.5), Wakehurst 2023 14.4 -> 26.7 (35.9); seat log loss 0.2809 -> 0.2757 (AE Forecasts 0.2825). Shipped on Pete's override of two pre-registered near-misses (fed2025 slightly worse). No change to Victoria 2026 until its seats are polled.
- Tested and not shipped: a breakout mixture (ungated and gated), a state-level defector rate, a non-major "sophomore surge", wider uncertainty for personal-vote rows, and state Google Trends salience.
- `poll_data_age()` respects its as-at date.

# auspol 0.4.71

- Built, off, not shipped (`AUSPOL_BREAKOUT_MIX = "0"`, pre-registration pending): a breakout mixture in the seat simulation. A non-major class predicted under 15 gets a time-forward, calibrated probability of reaching 20+ (`breakout_p_for()`); in that share of draws its primary comes from earlier breakouts' shares (`breakout_share_dist()`) and the rest of the seat is scaled down. `simulate_seat_contests()` gains `breakout_p`/`breakout_q` (both engines; `NULL` is byte-identical). Wired into the six harnesses and `fit_seats_full.R` through `breakout_mix_args()`.

- Backtests no longer choose whose personal history counts by the actual result: a class's leading candidate is the one with the best prior vote in the seat, then the sitting member, then name order. This was a look-ahead leak; fixing it moved seat log loss 0.2796 -> 0.2874 and exposed the over-carry below.
- Members who leave a major party: a federal target now gets its own shrunk carry of their old vote (about 0.16-0.23 instead of 0.31-0.44; `AUSPOL_DEFECT_BY_LEVEL = "2"`). Defector cells' squared error -23%; seat log loss 0.2874 -> 0.2827 (AE Forecasts 0.2825). State targets, including Victoria 2026, are unchanged.
- Western Australian candidates are classified from the full party name (wa2001 One Nation restored; agreement with the official results in every seat). "Stop The Greens" is no longer classed as Greens.
- A non-major by-election winner is credited the level sitting non-major members typically hold at their next election (about 40%, `fit_sitting_minor_level()`), and a major that lost the seat at a by-election keeps its 'member departed' flag (`AUSPOL_BYELEC_LEVEL`, `AUSPOL_BYELEC_DEPARTED`). Lyne 2010 9.0 -> 32.1 (actual 47.8), Orange 2019 17.5 -> 33.8 (56.2); seat log loss 0.2827 -> 0.2822. Victoria 2026 unchanged.
- A personal vote won in another seat or jurisdiction (as an independent, or by a sitting non-major member or by-election winner) now follows the person at a fitted, shrunk carry of about 0.47, and can only raise a class (`AUSPOL_CROSS_SEAT_VOTE`). Fowler 2022 (Dai Le) 5.2 -> 14.0, Cowper 2016 (Oakeshott) 6.9 -> 13.9; seat log loss 0.2822 -> 0.2809. Live: Essendon independent (Oscar Yildiz) credited 11.1.
- Different people who share a surname and first initial are no longer joined (Tony and Trevor Smith, Casey 2022).
- Western Australia gets the federal-swing seat nudge, for WA elections only (`AUSPOL_SEAT_SWING_PORT_WA = "2"`).
- One salience permit per class leader instead of the first row; the as-at forecasts table applies v61 nomination zeroing with each harness's own flows.

# auspol 0.4.70

- Nomination zeroing runs `late`, after the last step that can bring a zero back (`AUSPOL_NOM_ZERO_ORDER = "late"`, the `nom_zero_order()` default; Pete's override of clause R2). It reaches the published Victorian forecast only once the VEC final list is loaded (`AUSPOL_NOM_LIVE = 1`, after nominations close on 9 Nov). Until then the gate stays shut.
- Provisional vic2026 candidate list: the union of Wikipedia and ABC, one row per person per seat. Expected seats move by at most 0.22, and one seat changes its most likely winner (Macedon, LNP to ALP). The newest ABC list is chosen by the stamp in its file name, so a same-day refetch is used.
- Scenario tool for holding a party at a chosen share.
- Tested and not shipped: the departed-hold, which holds a departed leader's decayed share fixed (`AUSPOL_DEPARTED_HOLD`, off), and the time-forward refit of the departed rate.

# auspol 0.4.69

- v61: every party with no candidate standing in a seat is zeroed after the xgb override (it had written phantom shares back, e.g. Labor 33.4 in Narracan 2022, which Labor did not contest), and its share goes where that party's voters go, by the preference-flow matrix (`AUSPOL_NOM_ZERO = "2"`, all six harnesses). 22-election log loss 0.3434 -> 0.3413; primary RMSE over the 1,313 affected seats 3.984 -> 3.774.
- Tested and not shipped: proportional redistribution of the freed share (log loss worse); fuller council history (self-run NSW councils, council-chosen mayors).

# auspol 0.4.68

- v60: a state signal pooled from seat polls shifts every seat in a federal state (`AUSPOL_STATE_POLL_POOL`, on; federal only, Victoria unchanged). fed2025 seat log loss 0.3570 -> 0.3453, all of it Tasmania; shipped on Pete's override of the pre-registered clause.
- Tested and not shipped: every pollster's state crosstabs, raw and made relative (both worse on fed2025). The 1,095 sourced readings stay as reference data.
- `restore_snapshot.sh` no longer moves the hand-built state-deviation and endorsement tables aside.

# auspol 0.4.67

- v59: Climate 200 / Voices endorsement as model features (`AUSPOL_XGB_ENDORSE`, on). Backed candidates' primary error 10.58 -> 9.18 RMSE; Victoria seat log loss 0.2696 -> 0.2654; all-row RMSE 4.095 -> 4.044. Live: Hawthorn independent 0.11 -> 0.24.
- Package defaults now match `scripts/published_flags.R` (18 switches), and the CI drift guard scans `R/`.

# auspol 0.4.66

- The production model trains on the as-at backtest models' own feature list, so council history now reaches the live Victoria forecast (it was in the backtests only). v58's gain correctly attributed: stage 3 had built the model's features under code defaults rather than the published configuration.

# auspol 0.4.65

No change to the forecast.

- `booth_features()` and `upset_floor_*()`: two tested-and-refused experiments, kept behind switches that are off (`AUSPOL_XGB_BOOTH`, `AUSPOL_UPSET_FLOOR`).
- The live seed-ensemble log line is `XG4c`, so the daily run's log shows it.

# auspol 0.4.64

v58.

- Seed ensemble (`AUSPOL_XGB_ENSEMBLE = 3`): the xgb layer averages three seed-varied fits, in the backtests and the production model; refit noise on Victoria roughly halved.
- `council_features()`: council election history (mayor, councillor, stood and lost, council share) for every state and federal candidate, from every state's council results; NA where no council data exists.
- Every rebuild stage now runs the published configuration (the fit scripts apply `published_flags.R`); v57's xgb layer had missed the state notional feature.
- Faster rebuilds: the time-forward fundamentals fit is cached on disk; stage 7 lists the output folder once.

# auspol 0.4.63

v57. The backtests now score every district, including the ones a redistribution redrew or renamed:

- `state_notional_prior()` and `STATE_REDISTRIBUTIONS`: on a state pair preceded by a redistribution, the previous result is rebuilt on the new boundaries from booth results (`scripts/build_state_notionals.py`, run at the start of every rebuild). Switch: `AUSPOL_STATE_NOTIONAL`, on.
- `state_notional_baselines()` feeds the same notionals to the xgb notional feature.
- Narracan 2022 is scored from its January 2023 supplementary election, and the AEF-7 ledger stops if any seat AE Forecasts forecast is missing: 681 of 681 compared, up from 660.
- `senate_features()`: Senate geography per party class (switched off; refused).

# auspol 0.4.62

No change to the forecast. Data for the ITG seat pages:

- `simulate_seat_contests(keep_fp = TRUE)` returns each draw's primaries (both engines, no extra random numbers); the forecast JSON adds per-party `primary_q` and per-seat `final_two` (likeliest pair, the leader's two-candidate share range, swing to flip).
- `web/vic2022-results.json` and `web/vic2022-booths.json`: Victoria 2022 by district and by booth, from the VEC's own pages, uploaded to R2 daily.
- `check_like_ci.R` skips R CMD check when the package files are unchanged; the forecast JSON has strict "most seats" and the tie share.

# auspol 0.4.61

**Ledger v56**: the statewide level comes from the poll trend without the fundamentals anchor, in the backtests and the live forecast alike (`AUSPOL_LEVEL_RECIPE = "live"`, `AUSPOL_LIVE_LEVEL_ANCHOR = "0"`). All 22 elections: seat log loss -0.0024, primary RMSE 4.21 -> 4.16; ledger 0.2741 against AE Forecasts' 0.2851. Live Victoria moves from a Coalition lead to a dead heat (Labor 33.8, Coalition 33.9 expected seats).

- `forecasts-seats.csv` now includes NSW, Queensland and SA seats; `compare_rebuilds.R` warns when a state is missing.
- The reduced-sims floor in `pool_backtests.R` and `build_forecasts_table.R` now fires.
- Refused and kept off: departed-member blend at full size and with a gap-dependent weight.

# auspol 0.4.60

**Ledger v55**: the leader-seat bonus is applied at full size. It was added and then the whole row rescaled, which handed about half back (`.shift_cell()`). Leaders' gap to the forecast 1.72 -> 0.29 points; seat log loss 0.2761 against AE Forecasts' 0.2851.

- By-elections a major skipped can be filled back in (`AUSPOL_BYELECTION_FILL`, off: refused, only Lyne improved).
- The ledger never picks a reduced-sims file; `restore_snapshot.sh` moves aside files a later run wrote.

# auspol 0.4.59

**Ledger v54**: the state-deviation correction runs once (it ran in rebuild stage 1 as well, and learned from the previous rebuild's file), so full rebuilds now reproduce. Seat log loss 0.2757 against AE Forecasts' 0.2851.

- Rebuilds run harnesses from a queue and snapshot what they write (`scripts/restore_snapshot.sh`).
- The ledger compares primary votes like for like (same seats, four classes).
- NSW 2023 seat polls are parsed; the transpose saves its federal booth map.
- Refused and kept behind flags: joint seat-poll blend, anchor alone, departed-member federal-booth blend.

# auspol 0.4.58

**Ledger v53**: the demographic correction and leader-seat bonus are applied once (v52 applied them in rebuild stage 1 as well, inside `base_pred`), and every post-xgb correction learns from this run's as-at predictions (`current_seat_predictions()`). Seat log loss 0.2722 against AE Forecasts' 0.2851.

# auspol 0.4.57

**Ledger v52** (seat log loss 0.2717 against AE Forecasts' 0.2851; primary RMSE 4.17).

- Demographic correction for Labor and Greens (`AUSPOL_DEMO_RESID=2`), live via `demo-resid-vic2026.csv`.
- Leader's own-seat bonus (`AUSPOL_LEADER_SEAT=1`), per role, partially pooled; leaders from `scripts/fetch_leaders.R`.
- Leak fix: `level_pred` built time-forward and rebuilt on every run.
- Refused and recorded: poll trend without the fundamentals anchor.

# auspol 0.4.56

No change to the published forecast. Seat-poll experiments, each measured and refused, kept behind flags:

- `AUSPOL_SEAT_POLL_SOURCES=public`: public pollsters only (sponsor from `client`).
- `AUSPOL_SEAT_POLL_MATCH=perpoll`: compare each poll only on the classes it names (`seat_poll_implied()`).

# auspol 0.4.55

**Ledger v51: statewide fundamentals and trend mix learn only from earlier elections** (leak fix; seat log loss 0.2719 -> 0.2760 against AE Forecasts' 0.2851, shipped as pre-registered).

- `fundamentals_tf()`, `projection_mix_tf()` (`AUSPOL_FUND_TIME_FORWARD=1`); the live Victoria forecast is unchanged.
- Seat polls carry their sponsor in `client`, recovered from Wikipedia footnotes.
- Refused and recorded: dropping `fed_aligned` from the fundamentals, retested time-forward.

# auspol 0.4.54

**Ledger v49 and v50 reach `main`** (seat log loss 0.2719 against AE Forecasts' 0.2851).

- **Seat-poll blend** (`AUSPOL_SEAT_POLL_BLEND=1`, v50): polled seats' primaries
  move toward their seat polls by a weight learned from earlier elections only
  (`R/seat_poll_blend.R`); its table ships with the models for the daily run.
- **Booth-recovered federal swing:** 2025 booths with no AEC comparison are
  matched to 2022 by booth ID (`transpose_fed_swing.R`), correcting the live
  Bendigo seats.
- Surge-v2 hazard trains only on earlier elections in every harness (v49 leak fix).
- Refused and recorded: calibration temperature on v49; separate MRP/direct
  poll weights.

# auspol 0.4.53

**Ledger v44 to v49 reach `main`.** Ledger seat log loss 0.2812 against AE
Forecasts' 0.2851 (lower is better), after four leak fixes that each made the
score honest rather than better.

- **Seat-swing port v2** (`AUSPOL_SEAT_SWING_PORT=2`, v48): each Victorian,
  NSW, Queensland and SA seat's transposed federal swing moves its
  Labor-v-Coalition vote by a coefficient learned from earlier state cycles
  only, applied after the xgb override. Its table ships with the models
  (`seat-swing-port-vic2026.csv`); without it the live run reports `SP2!!`
  and runs unported rather than failing.
- **Leak fixes:** `state_poll_dev` used the actual national swing (v44);
  fitted constants were leave-target-out, now earlier-elections-only via
  `elections_before()` / `fit_pairs_for()` (v45, v47); the surge-v2 hazard
  trained on later elections in four harnesses (v49).
- The AEC's 2025 booth two-party file reports a booth's whole share as its
  swing where no 2022 comparison exists; `transpose_fed_swing.R` drops those.
- Candidate-model bucket split (v44, backtests), seat-context fill (v46),
  live level anchor.
- New data: Wikipedia seat polls (federal 2016-2025), older poll state
  breakdowns, state regional splits, retirements 2004-2026.

# auspol 0.4.48

**The daily live forecast had not published for over a week.** Every
`forecast.yaml` run on record failed after the Victorian forecast had
completed, because a NSW 2027 poll-tracking check (`NL3`) made `run_all.R`
exit non-zero; and the CI run had no `output/candidacies.csv`, so every
candidate-identity mechanism was silently off there.

- `candidacies.csv` ships with the models (`promote_rebuild.R`, the
  `shipped-models` release) and the workflow downloads and row-checks it.
- A validation-only failure in `run_all.R` is now a workflow warning; the
  publish step is gated on the Victorian outputs having been written by
  this run.
- Narracan's January 2023 supplementary election is its 2022 baseline, so
  the live forecast simulates all 88 seats and calls 45 a majority;
  `build_page.R` asserts all 88 instead of hand-assigning Narracan.
- The AEF-7 ledger is public: `scripts/build_aef7_ledger_html.R` (rebuild
  stage 8) writes `output/aef7-ledger.html`, uploaded with `docs/PIPELINE.md`
  to the `shipped-models` release; README links every published output.
- The forecast JSON and CSVs are also uploaded to the `inthegame-data` R2
  bucket for the blog's Politics page (needs two repo secrets Pete has to add).

# auspol 0.4.47

**Productionisation.** The daily live forecast was found running on models
promoted 2026-09-11, eight days behind the code.

- `scripts/promote_rebuild.R` promotes the rebuild driver's models and
  scoreboard; `rebuild_forecasts.sh` stage 9 (`AUSPOL_PUBLISH=1`) publishes
  them to the `shipped-models` release; the daily workflow warns past 3 days
  and fails past 14 when the manifest is stale.
- Live-forecast fix: under `AUSPOL_FLOW_ASAT` a future election (vic2026)
  now uses the all-data flow model instead of falling to the pooled table.
- `scripts/build_forecast_json.R` (a `run_all.R` stage): the forecast as one
  JSON document (seats, chamber odds, P(hung), P(One Nation balance of
  power), 88-seat chamber with the non-simulated seat named) plus a
  per-build history table, published to a `forecast-latest` release.

# auspol 0.4.46

- `AUSPOL_BYELECTION_MP` (shipped): the by-election winner is the seat's
  sitting member for every candidate-identity test (`byelection-winners.csv`,
  89 by-elections; `byelection_winner_rows()`, `candidate_returns()`). Black
  sa2026 had paid Speirs +5 points as the "returning member" of the IND class.
  12 changed-member seats' cell error 5.39 -> 4.87 (SE 0.27).
- `AUSPOL_MINOR_DEFECT_CONSERVE` (shipped): a minor-to-minor defector's origin
  class keeps a fitted leave-target-out share (median 0.38, n=26) of their
  vote; the path had removed all of it. 26 origin cells 3.98 -> 2.56 (SE 0.69).
- By-election results table completed (44 by-elections, every window back to
  2008); ledger v37 flat (0.2673), v38 with the two rules 0.2657 (AEF 0.2851).
- Ledger: the AEF favourite's probability column now shows `pred_p`, not
  P(actual winner). ABC seat-guide scraper persists after every pair.
- Hub slimmed 71KB -> 38KB (`docs/backlog/journal-2026-09-13-to-18.md`).

# auspol 0.4.45

**Two inputs the model never had, and one more slope tier, all pre-registered
and measured base_pred-only before the full rebuild decided the ledger.**

- `AUSPOL_HTV_FLOW` (shipped): the Liberal how-to-vote card order for
  ALP-v-Greens seats (`external/reference/htv/liberal-alp-grn-order.csv`,
  `R/htv_flow.R`) selects the Liberal-excluded ALP:GRN flow row, 36% or 61%
  to ALP, fitted leave-target-out. Real-pairing 2CP error on those seats
  6.19 -> 5.08 points. vic2026 needs its row when the cards are published.
- `AUSPOL_BYELECTION_PRIOR = "blend"` (shipped): a by-election between the two
  general elections where both majors stood is blended half-and-half into the
  seat's prior (`external/reference/byelections/byelection-results.csv`, 26
  by-elections, `R/byelection_prior.R`). Full replacement refused (+0.59);
  the blend 2.78 -> 2.44 on 17 seats.
- `AUSPOL_MAJOR_SLOPE` (shipped): every non-departed ALP/LNP cell regresses
  toward the statewide level (fitted ~0.95/0.89).
- `AUSPOL_FLOW_ASAT` (shipped): flow xgb models trained on earlier elections
  only (`scripts/fit_xgb_flows_asat.R`, stage 4b, resumable, config-hashed).
- `scripts/rebuild_forecasts.sh` runs harnesses two at a time under 10GB free.
- Ledger v34 -> v35: pooled seat log loss 0.2689 -> 0.2667 (AEF 0.2851).

# auspol 0.4.44

**The AEF-7 ledger is now built by the production pipeline, frozen "as at"
each election (Pete's rule, 2026-09-18), and three fixes found on it shipped.**

- `scripts/rebuild_forecasts.sh`: one command, eight stages, 23 minutes at
  20,000 sims. `scripts/fit_xgb_primary_asat.R` trains one primary xgb model
  per election on earlier elections only (`election_dates()`, new export);
  `scripts/fit_xgb_flows_asat.R` does the same for the flow model
  (`AUSPOL_FLOW_ASAT`). Forecasts persist to `output/forecasts.csv` and
  `output/forecasts-seats.csv`. The leave-one-out caches both models
  replaced trained on later elections.
- `scripts/ledger_inputs.R`: every ledger column for a pair comes from the
  harness run `pool_backtests.R` scored; the pool refuses base_pred-only or
  in-flight win files. The first as-at ledger had mixed three vintages,
  and its weighted primary RMSE card had compared AEF against our pre-xgb
  baseline.
- `AUSPOL_MAJOR_DEPARTED` (shipped): an ALP/LNP class whose sitting member
  did not re-stand gets a fitted leave-target-out slope (~0.60/0.65) on its
  deviation from the statewide level; majors had no tier at all. Departed
  cells were over-predicted by 2.8 points (n=361); error -0.71 (SE 0.11).
  `candidate_returns()` gains `mp_departed`; `fit_major_departed_slope()`.
- `AUSPOL_MAJOR_SLOPE` (shipped): every other ALP/LNP cell gets a fitted
  slope (~0.95/0.89); majors predicted under 15 were landing 3.4 higher.
- `AUSPOL_DEPARTED_ORIGIN` (built, OFF): a departed defector's vote routed
  to the party they came from; Morwell 1.86 -> 1.03 but 15 cases missed the
  criterion by 0.06 SE.
- Three candidate-identity fixes from earlier the same day: leader-level
  same/new slopes (`leader_same`), `salience_screen(min_jump = 0.03)`,
  person-level `prev_party` for OTH_RIGHT.
- Ledger v32 -> v34: pooled seat log loss 0.2735 -> 0.2689 (AEF 0.2851);
  `docs/SEAT-REGISTRY.md` and `docs/PIPELINE.md` are new.

# auspol 0.4.43

**base_margin shipped, overriding the 0.4.42 refusal above -- FAILS the
pre-registered all-23-pair seat log loss bar (0.2841 -> 0.2880, worse) but
ships anyway on Pete's explicit call to decide by AEF7 pooled primary RMSE
instead (a policy change, not a re-measurement): 3.6082 vs the previous
model's 3.6715, and 3.7603 vs 3.7914 pooled across all 23 pairs. The ALP
regression the 0.4.42 refusal found (qld2020, wa2001, wa2013) is real and
unresolved by this decision -- it is accepted, not fixed.**

- `AUSPOL_XGB_BASE_MARGIN` default flipped from `"0"` to `"2"` in both
  `fit_xgb_primary_v6.R` and `fit_xgb_primary_v6_final.R`.
  `AUSPOL_XGB_PRIMARY_OOF` repointed at v6's own output; v7
  (`fit_xgb_primary_v7.R`) is bypassed for primary-vote shipping.
- Fixing the live-serving trainer to set `base_margin` surfaced a second,
  unrelated, pre-existing gap: `seat_outperf` (shipped into the backtest
  2026-09-16) had never reached live serving at all. Fixed -- live today
  for 20 vic2026 seats with a retiring major-party incumbent. See
  `docs/reviews/seat-outperf-missing-from-live-model-2026-09-17.md`.
- Added `AUSPOL_WA_PAIR`/`AUSPOL_VIC_PAIR` per-pair restriction flags
  (the last two of six backtest harnesses without one) and
  `scripts/compare_arm_outputs.R`, a zero-movement-bucket-first comparison
  tool. See `docs/plans/repo-speedup-2026-09-17.md`.

# auspol 0.4.42

**base_margin residual-modeling experiment: refused. No model change. A real AEF-gap finding kept.**

- Tested training `fit_xgb_primary_v6.R` on the residual to `base_pred`
  (xgboost `base_margin`) instead of as a plain feature. Refused: pooled
  seat log loss 0.2841 → 0.2880, concentrated in 2 of 23 pairs (sa2026,
  wa2021), with ALP — not the predicted IND — carrying the real cost.
- Kept: both the current model and the base_margin variant already beat
  AEF pooled on the 7 comparable pairs (ahead by 0.0113 / 0.0180), and
  the worst-vs-AEF seat count narrows from 13 to 8 of 660 under
  base_margin. `AUSPOL_XGB_BASE_MARGIN` stays, default off, for a
  possible class-scoped follow-up.

# auspol 0.4.41

**Major-defector conservation: measured, decisive, no model change. Fixes a live train/serve bug found along the way.**

- Non-conserving (a major-party defector's unclaimed vote evaporating,
  matching the minor-to-minor treatment) is 209% worse RMSE on the fixed
  33-case set (8.59 → 26.54), worse in every jurisdiction except NSW. Kept
  conserving (current behaviour). `AUSPOL_DEFECT_CONSERVE` added and
  registered, default "1", refused arm kept inert for reuse.
- Fixed `fit_seats_full.R` (the published Victoria 2026 forecast) sharing
  one `own_prev` object between the base_pred blend and the xgb-layer
  feature, applying `major_discount` to both when training's xgb feature
  never applies it and always applies `minor_discount` instead — a real,
  currently-live mismatch (5 minor-to-minor defector cases already in
  vic2026's candidate list were affected). Split into two correctly-scoped
  objects.

# auspol 0.4.40

**Minor-defector-discount rate pre-registration: refused, correctly. No model change.**

- Ran the pre-registered 2×2 grid (`min_prior` 5-vs-10 × median-vs-geomean)
  deciding whether the shipped 0.30-0.34 rate should move toward 0.50. Two
  candidates cleared the primary RMSE bar (6.5%, 11.3%) but both failed the
  concentration refusal check (90-96% of the gain in 5 of 34 cases) —
  overfitting, not a real estimator improvement. Shipped rate unchanged.
- Adds `fit_minor_defector_discount()`'s `agg` parameter as reusable
  machinery (default `"median"`, no behavior change for existing callers).

# auspol 0.4.39

**`seat_prev_pcv` NA-fill shipped, and a stale-snapshot bug fixed along the way.**

- `AUSPOL_XGB_SEATPREV_NAFILL`: NA-fill `seat_prev_pcv` instead of 0-fill when
  a party had no prior-election vote for a seat (16.7% of rows, concentrated
  in ONP/IND/OTH_RIGHT). Measured through the real production pipeline (v6 →
  v7's `v7f` arm → shipped snapshot), all 23 pairs: pooled seat log loss
  0.2817 → 0.2811, Brier -0.0005. A first pass measured against the wrong
  artifact and overstated the gain ~5-6x — corrected before shipping.
- Fixed `output/xgb-primary-shipped-oof-predictions.csv` being 3 days stale
  (the live Victoria forecast was missing `seat_outperf` and the
  minor-to-minor defector discount) and a train/serve mismatch in
  `xgb_primary_predict_live()`, which still hardcoded the old 0-fill.

# auspol 0.4.38

**`output/aef-primary-all.csv` gets a generating script.**

- `scripts/build_aef_fp.R` parses AE Forecasts' cached `seatFpBands` field
  (same 15-point percentile-band shape as `seatTcpBands`, already parsed by
  `scripts/build_aef_tcp.R`) into `output/aef7-fp.csv`. Reproduces the
  existing `output/aef-primary-all.csv` — already joined against our own
  predictions in `build_aef_comparison.R` — exactly across all 3,671 rows,
  which had no generating script anywhere in the repo before this.

# auspol 0.4.37

**The Victorian candidate list arrives, and three components stop falling back.**

- **Victoria 2026 candidates from Wikipedia** — 379 candidacies across all 88
  districts, 67 sitting members, 62 matched to prior Victorian winners.
  Nominations do not close until November, so the list is ~52% complete against
  vic2022's 731 and **absence means "not yet announced", never "not
  contesting"**. Parsed from raw wikitext: a summariser reading the rendered
  table reported the Greens candidate for Albert Park as the Coalition's,
  because the Coalition cell is empty and it closed the gap.
- **`DS2` 0 → 87 seat-classes with a returning candidate, `DS2o` 0 → 22,
  `DS3` flat → 30 seats.** `DS2` was inert because Wikipedia writes "Nina
  Taylor" and every other Victorian row is "TAYLOR, Nina", and `surname_of()`
  takes the first token absent a comma — the same person with opposite keys.
  Worth **4.4 Labor seats** once fixed.
- **`historic_elected` derived for state elections** behind
  `AUSPOL_HISTORIC_ELECTED_BACKFILL`. The AEC ships `HistoricElected` federally
  only, so all 21 state elections recorded zero returning members — false about
  the world, and it made the column a federal/state label inside the model.
  1,023 of 9,264 state candidacies now flagged.
- Shipped **against a slightly worse backtest**, deliberately: isolated A/B
  pooled primary RMSE 3.8078 → 3.8219. vic2026 is the target and never a
  training pair, so its 62 returning members can only move the live forecast
  and never the RMSE — the backtest cannot see the gain it is weighed against.

**Against AE Forecasts** (expected seats, their NAT folded into our LNP):
LNP 41.63 vs **32.86**, ALP 28.12 vs **34.09**, ONP 9.00 vs **14.51**,
GRN 4.60 vs **5.32**, IND 4.38 vs **0.22**. 19 of 87 seats called differently.

**Refused, with the result recorded**: allocating a minor party's seat spread
by education rank. Pooled per-seat RMSE roughly doubles (3.3546 → 7.3936) and a
`born_aus_pct` placebo matches it, so the ranking contributed nothing and the
damage was discarding the existing prediction. It did establish when the
shipped concentration mechanism is valid: sa2026 One Nation is the only
class-pair of 92 where reallocation helps, and it has the lowest CV of any One
Nation pair — the quantile map imposes a normal shape and only helps where the
truth is already near-normal. See
`docs/plans/prereg-class-concentration-v2-2026-09-15.md`.

# auspol 0.4.36

**The nightly forecast was not the model we measure.** `published_flags.R`
ships `AUSPOL_XGB_PRIMARY_LIVE=1` and `AUSPOL_XGB_FLOWS=1`, but neither trained
model existed on a runner — they are far too big for git and live in the
`shipped-models` release — so both components fell back and said so on every
run since the flags shipped (`XG4!`, `XF9!`, `XF4!!`). Announced nightly in the
step summary, unread.

- The workflow now fetches the models before running, from an **allowlist**:
  `shipped-models` also holds *outputs* (`seat-probs-vic-2026.csv`,
  `victoria-2026.html`), and pulling those into `output/` would seed a run with
  a previous forecast's results, which `build_page.R` would publish if
  `fit_seats_full.R` failed. The step loads both models with `xgb.load()`
  rather than trusting that a download succeeded.
- **`xgb-flows-v1-final.model` was missing from the release entirely**, so the
  flows override could not have worked on CI even with a fetch step.
- **`xgb-primary-v6-final.model` was stale against the rename.** Built
  2026-09-11, it expected `pred_share`, `x`, `level_now`; the rename on
  2026-09-14 made the code build `base_pred`, `seat_prev_pcv`, `level_pred`, so
  the live override broke that morning and was invisible because CI could not
  load the model at all. Rebuilt: 40 columns that map back to the old 40 in the
  same order, so it is the same feature set relabelled.
- **Effect on the headline: ALP 32.84 → 39.95 seats.** That is the difference
  between the two XGBoost components falling back and being applied. Nothing
  wrong was published — the workflow deliberately does not publish — but the
  nightly artifact differed materially from the configuration all along.
- Noted, not chased: CI gives 39.95 where a Windows machine gives 39.49 on the
  same seed, data and models. The same platform-level numerics as the `conv=52`
  story below.

**The poll-tracking check was wired into every fit script except the one that
publishes, and the published Victorian trend has been breaching it.**

- **`S7`: `poll_tracking_check()` now runs on the PUBLISHED trend**, in
  `fit_seats_full.R`. It had been in `fit_vic.R` (`L3`), `fit_federal.R`
  (`FL3`) and `fit_nsw.R` (`NL3`) since 2026-08-18 — all three of which fit
  with `sigmas = "per_cycle"`, while the published call takes the defaults. A
  green `L3` therefore asserted on a model this repo does not ship.
- **The two paths give different answers for the same party on the same
  polls**, and on data four weeks stale they sat on opposite sides of the
  bound — One Nation 2.44 points off its polls in the fit `L3` checks against
  **2.85 in the fit that ships**. On current data (to 2026-08-12) it is 2.44
  against **2.47, both inside 2.5**. Which side the published fit lands on is
  decided by a couple of polls, so "`L3` is green" has never been evidence
  about it. The published number, 20.57 against a 90-day poll mean of 23.04
  over 12 polls, is what `state_mean` hands to every Victorian seat.
- Like `L3` it reports rather than halting, writes `output/S7-BREACH.txt` (a
  third, separate marker so a published-cycle breach can never be masked by an
  NSW one), and `run_all.R` exits non-zero after the page is built.
- **Not currently breaching**, at 0.03 inside the bound — the closest any
  party has come without crossing. An earlier draft of this entry called it a
  live breach at 2.85; that came from a poll clone 19 commits and four weeks
  stale, and the error is recorded in `docs/NEXT-STEPS.md` because it changed
  a verdict rather than a decimal.
- `S7` also fires on a party *dropped* from the published fit for falling
  under `min_polls`. Nothing else on that path would notice: the published
  path never calls `refold_unfitted()`, so a dropped party simply vanishes.
  Victoria 2026 did exactly this at 6–7 One Nation polls.
- **Two review findings, both fixed before merge.** `S7-BREACH.txt` is now
  written on every run with a `#run <timestamp> default_run=<TRUE|FALSE>`
  header, because a two-state marker could not distinguish "never ran" from
  "ran clean" from "ran on a config nobody publishes". And the read is
  deliberately **not** gated on `quick`, unlike `NL3`: `build_page.R` is not a
  `slow` stage, so `--quick` skips `fit_seats_full.R` **and still republishes
  the page** from the seat-probs the marker describes — the first version
  would have republished a breaching page and exited 0 with no message.
- `S7` is wrapped in `tryCatch` and a check that throws is recorded as a
  breach. This stage publishes, so a crashing check would take the page down
  for the exact reason the report-don't-halt design exists; and treating
  "could not run" as a pass would be the silent failure `S7` exists to catch.
- `trend_as_at(with_series = TRUE)` now also returns `polls` and `fits`, the
  two arguments the check takes.

**The gap is not a new fault and there is no fix pending.** Refitting at each
One Nation poll date shows it converging as polls accumulate — −3.97 at 8
polls, −4.13 at 15, −2.85 at 19, **−2.47 at 20**. It sat outside the bound for
most of the cycle and has just come inside it, so the direction of travel is
the reassuring part rather than the current margin. `S7` catches a year-old
condition that was invisible because nothing checked the published path. At
6–7 polls One Nation was dropped from the published fit entirely
(`min_polls = 8`), with OTH absorbing it.

The behaviour itself was pre-registered, measured on 139 party-cycles and
endorsed in `docs/reviews/poll-lag-2026-08-19.md`: minor parties are shaded
down systematically (OTH −1.19 on 33 cycles), following the polls instead is
not better (1.03 clustered SE, inside the 2 SE band), and in the one
historically analogous case — WA 2017 One Nation, prior 0.00, polls 10.3,
fitted 7.8 — the **actual was 4.9**, so the lag helped and was nowhere near
enough. The day-0 anchor was never the mechanism; `ANCHOR_K` was built and
refused on precisely that theory.

What is left is a judgement `docs/plans/prereg-poll-tracking-bound-scaling.md`
already handed to Pete, now with a second instance: whether the bound should
scale with how thin a party's polling is. That experiment aborted at 19 cycles
against a pre-registered floor of 20 and cannot re-run until another election
completes. Raising the bound, raising `min_polls`, and lowering the gate are
all explicitly forbidden by it.

# auspol 0.4.35

**Two model changes ship, three arms measured and refused, and sa2026's worst
miss traced to the seat model rather than anything downstream of it.**

- **Redistribution-adjusted (notional) prior for federal seats**, on by
  default (`AUSPOL_NOTIONAL=2`, `AUSPOL_XGB_NOTIONAL=1`). Antony Green's own
  booth-respread method, leakage-free. Shipped on the methodological argument,
  explicitly not on the metric -- the pooled effect is near-neutral. Reach is
  narrower than the flag suggested and is now stated in `published_flags.R`:
  the FEDERAL BACKTEST only, since `fit_seats_full.R` has no notional path and
  the mechanism cannot produce Victorian data at all.
- **`ret_exp`** (independent-candidate retention) shipped, confirmed at two
  seeds before shipping rather than on a single run.
- **Frome -> Ngadjuri** seat continuity across SA's 2025 redistribution.
- **Three arms measured and REFUSED**, flags present and defaulted off: NSW
  optional-preferential exhaustion (nsw2023 log loss 0.2699 -> 0.2943), the
  salience percentile correction (repairs vic2022 and gives the best sa2026 of
  any config, but costs 2.6 points of mean absolute error on teal primaries --
  the thing the feature exists for), and the raw trend/fundamentals split.
- **sa2026's One Nation miss traced end to end.** Four independent SHAP checks
  put ~89% of tree gain on `base_pred`, and `dev_slope()` turns out to be
  rank-preserving by construction -- Narungga went 5.4% to 37.7% and no slope
  value reproduces that. An existing, unused fix (`AUSPOL_ONP_CONC_SD`) is
  worth 0.4339 -> 0.3577 seat log loss there, replicated at two seeds and
  surviving a full retrain, but costs vic2022 and is left OFF pending a
  decision. `docs/reviews/sa2026-onp-base-pred-diagnosis-2026-09-14.md`.
- **Column rename**, behaviour-neutral and verified so: `level_now` ->
  `level_pred` (it held a forecast in one mode and an actual result in
  another), `pred_share` -> `base_pred`, `x` -> `seat_prev_pcv`.
- **Three bugs found by the review gate and fixed**, each one a silent
  failure rather than a crash: `exhaust` did nothing when a name matched no
  party while still reporting itself active; `build_notional_baselines.R`
  overwrote five of its six pairs on the documented re-run command; and the
  rename left `globalVariables()` stale (`R CMD check` notes 3 -> 2).

# auspol 0.4.34

**Docs cleanup and a mirrored WA salience fix.**

- **`fit_xgb_primary_v7.R`'s `SAL_PAIRS` filter now excludes only `wa2001`**
  (predates Google Trends entirely), matching the fix already shipped in
  `fit_xgb_primary_v6.R` (0.4.32). v7 is experimental and unwired from any
  harness or `published_flags.R`, so this is a consistency fix, not a
  measured result.
- **Corrected the scope of the `build_candidacies.R` CI gap** documented in
  0.4.33: the real issue is roughly 14 `stop()` sites across seven
  `external/reference/` subdirectories CI never populates, not just VIC
  2010 -- the first diagnosis was itself run against an unrepresentative
  local test. Queued as its own dedicated session.
- **`docs/NEXT-STEPS.md` trimmed** from 63k to 49.5k characters: two fully
  superseded session-history blocks archived to
  `docs/backlog/journal-2026-09-10-to-11.md`, every still-open item kept.

# auspol 0.4.33

**The nightly "Forecast refresh" GitHub Action had been failing every run
since 2026-09-03. Every check-code line ("CV0!", "S5!", ...) was also
invisible in its run summary the whole time.**

- **The workflow crash, fixed.** `estimate_statewide_cov.R` read
  `aec-fed-firstprefs.csv` eagerly, but the workflow deliberately never
  fetches it in CI. A missing federal file threw uncaught and halted the
  whole pipeline before `fit_seats_full.R`/`build_page.R` ever ran. Fixed
  in two passes: the first fix (lazy federal read) was verified against a
  local data cache unrepresentative of real CI, and only closed part of the
  problem -- the real CI environment has just 1 usable election pair, which
  hit a second, different crash a few lines further down (a leave-one-out
  guard). The corrected fix adds a `MIN_PAIRS = 4` floor that falls back to
  the independence assumption (no correlation) when there's too little data
  to fit anything real -- the script's own documented pre-feature behaviour,
  not a guess. Verified against a properly reconstructed CI simulation (9
  files moved aside, not 1) before trusting it.
- **`share_of()` no longer silently returns an all-zero share** on a
  zero-row input (a corrupt or truncated file that still reads
  successfully) -- it now errors, caught by the existing per-pair guard
  instead of surfacing later as a misleading, differently-worded failure.
- **Every "CODE!" check line is now visible in the run summary.** The
  extraction regex (in `run_all.R` and the workflow YAML, previously two
  independently hand-maintained copies) required a literal space after the
  code, so `S5!`, `CV0!`, `PS0!` and similar lines were silently dropped --
  the "incomplete grep for check codes" hazard this repo has now hit five
  times. Also missed 3-letter code prefixes. Both fixed; the YAML's
  hand-kept letter list replaced with the same pattern `run_all.R` uses.

# auspol 0.4.32

**The training-data circularity fix left only a comment. Now it's enforced.**

- **`pool_sharedetail.R` refuses contaminated sharedetail, not just warns.**
  Each of the six harnesses now records `AUSPOL_XGB_PRIMARY`'s value as an
  `xgb_primary_on` column; a pair whose newest file has it at 1 -- or has no
  record of it at all (predates this fix) -- is refused, not silently
  pooled. `AUSPOL_POOL_ALLOW_CONTAMINATED=1` is the named escape hatch for a
  genuine non-training read. Verified with a real contaminate-then-restore
  test, not just a synthetic one.
- **Review-gate fix, same session**: the escape hatch's own diagnostic print
  lived inside the refused-path's guard, so using it produced a false "all
  pairs verified clean" line on the exact run that had contamination.
  Fixed; the hatch path now logs honestly.

# auspol 0.4.31

**A "no data for WA" conclusion was wrong within the same session it was
written -- the data existed, a grep just missed it. Pooled seat log loss
0.2926 -> 0.2915.**

- **WA salience data wired into `v6`.** `fit_xgb_primary_v6.R` excluded the
  entire WA region from salience/surge features on a comment accurate for
  v1-v4 that never got revisited. `fetch_salience_v6.R` has covered every WA
  election since 2026-08-27, and `output/salience-v6.csv` has carried real
  data for six of seven WA pairs since 2026-09-10. Fixed: excludes only
  `wa2001` now (10 Feb 2001 predates Google Trends' public data entirely).
  Measured over all 23 pairs: pooled seat log loss 0.2926 -> **0.2915**, 11
  improved / 9 worse / 3 unchanged, no catastrophic regression.
- **`all_election_pairs()` gains `sa2022`**, the fifth place it was missing
  from. Measured cleanly this time (`v6` held fixed, since this function
  feeds re-entry modelling independent of `v6`'s training): every one of the
  23 pairs scored bit-for-bit identical to the pre-change baseline -- a
  verified null, kept for completeness.

# auspol 0.4.30

**sa2022 was scored for months but never trained on, because every sa2018
surname was being read as a first name. Pooled seat log loss 0.3207 to 0.3115.**

- **sa2022 into the model.** It was scored by `backtest_candidate_sa.R` and
  absent from the xgb primary feature corpus, the SD model, `level-pred.csv`,
  `mp-slope-by-target.csv` and the party-correlation fit. Its 0.9409 seat log
  loss -- the worst pair in the corpus, carrying 2 of its 4 seats where the
  actual winner was given <= 1e-4 -- sat in the headline pooled figure as though
  it measured the model. It measured our fallback paths.
- **The root cause, four layers down.** `build_candidacies.R` set sa2018's
  `surname` and `given` to `NA`, pushing consumers onto the combined `name`
  field -- and sa2018 is the only election stored in natural "Given Surname"
  order, because ECSA never served a 2018 results file and it comes from
  Wikipedia prose. `surname_of()` takes the leading token when there is no
  comma, so every sa2018 surname resolved to a first name and
  `candidate_returns("sa2018", "sa2022")` matched **0 of 219**. No returning
  non-majors meant no MP-slope rows, no slopes, and a harness that refused to
  run the pair at all. Now 52 of 219 (23.7%), inside the 15-26% band
  `R/candidate_returns.R` records as normal.
- **Measured over all 23 pairs**, SD off both sides: sa2022 0.9409 -> 0.6463,
  pooled over 2,097 seat-elections 0.3207 -> **0.3115**. 16 pairs improved and 7
  worsened; 5 of 6 jurisdictions improved. sa2026 (+0.0410) and fed2016
  (+0.0113) are the regressions still open.
- **Demographics as model features, delivered and measured.**
  `scripts/build_census_features.R` joins seven census features onto 2,097
  seat-pairs at 95% coverage. Year 12 completion against One Nation's sa2026
  vote is r = -0.922 over 47 seats, the strongest correlation in the corpus --
  and it still fails out of fold (3.8740 baseline against 3.8854 raw, 3.8718
  within-pair z, 3.8769 within-pair percentile), because that is a
  *within-sa2026* correlation and leave-one-pair-out cannot see it. Not shipped.
  Six income and housing medians were deliberately excluded and named: they
  exist federally and not in the state reaggregations, and a column real for 7
  pairs and filler for 15 becomes a jurisdiction label.
- **The per-cell primary SD model stays off.** Measured on 22 pairs: it gains
  0.0325 on sa2026 and 0.0265 on nsw2019, where the model has no other
  mechanism, and loses on federal (1,036 seat-elections). fed2022 gets worse,
  0.3034 -> 0.3062 -- the teals already have the salience gate, and
  `combine_sd_override()` takes an elementwise maximum, so extra width only
  dilutes a point estimate that is roughly right.
- **Guards that could not fire, fixed.** `fit_mp_slope.R` printed "22 of 23
  pairs contributed rows" and carried on; it now names the missing targets and
  stops. `pool_sharedetail.R`'s n_sims guard failed open on any file without a
  `-n` token -- which is every full-quality run -- and now resolves the absent
  token to an explicit `DEFAULT_SIMS` constant. `R/salience_surge.R`'s
  non-zero-count floor zeroed a whole pair's salience signal silently and now
  prints `SS9!`.
- **`state_swing_adjustment()` documented and corrected.** It carried `@export`
  with no NAMESPACE entry or `.Rd`, and a docstring reading as a validated
  feature while implementing the single-fitted-slope design that was measured
  and rejected.

# auspol 0.4.29

**The backtest was reading the target election's own statewide result. It no
longer does, and the honest pooled seat log loss is 0.3117.**

- **The statewide leak, removed.** `fit_xgb_primary_v6.R` fed the model
  `level_now` -- the party's ACTUAL statewide share at the election being
  predicted. `AUSPOL_LEVEL_MODE` now defaults to `"pred"`: a projection from
  the poll trend plus leave-one-out fundamentals as at the day before polling
  day, mean absolute error 2.06 points per class. Pooled seat log loss over 22
  pairs and 3 seeds moves 0.3001 (leaked) to **0.3117** (honest), a gap about
  8x the seed-to-seed noise. Concentrated where the mechanism predicts:
  sa2026, the One Nation surge election, goes 0.4200 to 0.5564.

  **Deleting the feature was measured and refused as the fix** -- it removed
  the model's only route to knowing what was happening nationally and cost
  sa2026 0.6309. Predicting it recovers about 84% of the information.

  It also closed a train/serve mismatch that predated this work: the live path
  always used the predicted statewide, so the published forecast never leaked
  -- it was trained on the actual and served the prediction.

- **XGBoost preference flows shipped** (`AUSPOL_XGB_FLOWS = "1"`). Worth
  -0.0068 pooled on top of the xgb primary, better in 12 of 22 pairs. **Not
  significant**: t = -1.67, p = 0.111 clustered on pairs. Shipped on the
  standing "overall better, one or two regressions acceptable" rule rather
  than because it cleared a bar; both regressions are diagnosed and neither is
  a defect to chase.

- **Western Australia's poll file calls the Liberals `LIB`**; every other
  region says `LNP`. Unmapped, the Liberal Party was folded into "Other" and
  reconstructed from its share of the prior election's minor bucket. wa2017
  predicted ALP 16.5 against an actual 42.2 and LNP 61.0 against 36.6, while
  the Greens came out at 8.9 against 8.9 -- the two-party total was right and
  the split inverted, which is why it read as a sign error rather than a
  naming one. Predicted-statewide error across 22 pairs: 3.24 to 2.06 points.

- **Four more bugs, all in code that had shipped**: duplicate statewide draw
  columns in the federal harness (9 for 7 parties, so the rescale never
  reached the simulation and the bug its own comment called fixed was still
  live); a statewide that stopped summing to 100 when folding; an `NA`
  statewide when a folded class had not contested the prior election; and
  pooling scripts that never checked whether an arm's overrides had actually
  run -- they fail open, so an inert arm pooled as "this model is worth
  nothing".

- **New**: `R/forecast_statewide.R` (the federal forecast-mode core, extracted
  so five more harnesses cannot each re-acquire its bugs),
  `scripts/build_level_pred.R`, `scripts/promote_arm.R` and
  `scripts/publish_shipped_release.R` (models and results now go to the
  `shipped-models` release with a manifest carrying the git SHA and a checksum
  per model).

- **Known, not fixed**: four harnesses still take their swing target from the
  actual statewide; `AUSPOL_XGB_SURGE` is wired into South Australia only and
  its live path is an unimplemented stub; WA breaks out `NAT` separately and
  nothing merges it into `LNP`'s trend.

# auspol 0.4.28

**A surging class could never be picked as its own seat's surge recipient,
and census coverage went from three jurisdictions to six-plus-two-vintages.**

- **SA2026 One Nation fix**: `surge_hazard_for()` scored a target election's
  candidates through a population unconditionally filtered to
  `governed == TRUE` -- correct for FITTING the hazard model, but
  `governed_population()` deliberately marks every candidate of a surging
  class `governed = FALSE`, so a genuine party-wide surge (One Nation in
  SA2026, the flagship case behind this fix) could never be selected as a
  seat's recipient, no matter how strong its real signal was.
  `surge_training_population()` gains `require_governed` (default `TRUE`,
  every existing caller unaffected); scoring now uses the target election's
  full population. SA2026: recipient selection goes from structurally 0-for-
  47 to 5-for-47 (1 of 4 real winners matched); seat log loss holds flat
  (0.4098 vs shipped 0.4088). This changes the DEFAULT surge-v2 behaviour,
  already published.
- **A latent crash fixed before it could happen**: the same surge-v2 block
  referenced a variable before it existed -- dead code until real candidate
  salience data starts flowing, which happens when Victorian nominations
  close (9 Nov 2026). Found and fixed before that date, not after.
- **sa2018** South Australian election data fetched, verified, wired into
  the SA harness as a prior-only pair.
- **Census (ABS) extended from NSW/VIC/SA-2021-only to all six
  jurisdictions plus federal, plus a 2016 vintage** -- including catching a
  real data bug (SA's "MacKillop" vs ABS's "Mackillop", a case mismatch not
  a boundary change) and a real boundary-vintage mismatch (ABS silently
  re-issues old boundary files under later timestamps -- confirmed for
  WA/QLD's 2016 boundaries, which turned out to be 2018 boundaries under a
  2016 label).
- **xgb-primary-vote challenger investigated (v1-v6), not shipped.** Best
  variant beats shipped pooled seat log loss (0.3403 -> ~0.3071) but has a
  severe live-forecast side effect (near-total erasure of independent/
  minor-right predicted vote share) not yet fully solved by real
  pre-nomination salience data. `AUSPOL_XGB_PRIMARY_LIVE` stays `"0"`.

# auspol 0.4.24

**The surge reached the wrong candidate, and one registry now says what
ships.** Pooled seat log loss over all 17 forecast elections (1,549
seat-elections) 0.3717 -> 0.3422.

- **`scripts/published_flags.R` is the published configuration**, applied by
  `fit_seats_full.R` and all five harnesses to every switch a caller leaves
  unset. A bare harness run measures what ships. This immediately showed that
  the previous session's headline (fed2025 0.2886, ahead of AE Forecasts) had
  been measured with surge-v2 off and a national salience ratio the forecast
  never reads; what ships scored 0.3103.
- **A candidate's vote moves with the person.** `personal_prior_vote()`
  reports which class a returning candidate's vote came from and how much
  moved; `remove_transferred_votes()` takes it out of that class. One vote is
  no longer counted twice (Hunter 2022: One Nation kept 17.6 while the
  independent base took 24.3, for one 21.6% vote). Kennedy 2013 and Hunter
  2022 fixed; SA 0.3865 -> 0.3409, NSW 0.3251 -> 0.3085.
- **The emergence surge goes to the candidate its hazard was fitted for.**
  `simulate_seat_contests()` had awarded it to the largest non-major class in
  the seat, which in every teal seat is the Greens; the salience work of the
  previous fortnight was therefore paying the wrong candidate. Directed at
  the salient class: fed2022 0.4819 -> 0.3862, fed2010 0.4047 -> 0.3281,
  fed2016 0.3566 -> 0.3154, nsw2023 0.3085 -> 0.2970, sa2026 0.3409 ->
  0.3281. Named cost: Clark 2022 and Melbourne 2013 fall about 0.025, where
  the hazard names a Green.
- **The per-draw simulation core is compiled** (`src/seat_sim_core.cpp`),
  byte-identical to the R loop and about 15 times faster: a full 17-election
  sweep is minutes rather than an hour. The R loop stays as the reference
  implementation, and the identity is asserted by test.
- **Seat-share RMSE** is reported beside log loss by every harness
  (`seat_share_rmse()`), and every output filename carries the git commit, so
  a code change cannot overwrite a baseline's files.
- Refused and recorded, not deleted: a per-seat insurgency shrink, a rule
  decaying a departed leader's vote (it trades New England 2013 for
  Wentworth 2022), and a straight scale on the surge hazard.

# auspol 0.4.22

**We can now measure ourselves against a real forecaster, and doing so found
that most of what this repo believed about its own accuracy was measured on a
configuration it does not ship.**

Australian Election Forecasts publishes eight archived elections -- final
forecast and official result -- through a REST API. `scripts/fetch_aeforecasts.R`
acquires them. Their bar over 728 seat-elections: accuracy 87.9%, Brier 0.0908,
log loss 0.2802, calibration slope 1.14; seat-level TCP MAE 3.69pp over 722
seats.

**FIVE MEASUREMENTS OF THE WRONG THING**, every one a harness disagreeing with
the model it claimed to measure, none of which announced itself. The backtest
harnesses passed neither `statewide_draws` nor `shrink` while `fit_seats_full.R`
passes both; the independent-model scoring passed neither either; and the new
forecast mode folded parties into OTH in a matrix it then rebuilt, deleting
their votes instead of merging them.

The consequences run both ways. **"Our seat probabilities are wildly off" was
wrong** -- in the shipping configuration the calibration slope is 1.090, against
AE Forecasts' 1.14, and no seat sits in the 99-100% band at all where 58% did
before. The forecast-mode refusal is **overturned** by the fold fix and now
passes its pre-registered rule. And all four historical independent-emergence
refusals were scored against a baseline at slope 0.260; re-measured properly,
that model moved from 2.52 SE worse to 1.49 SE better and still failed a 2 SE
bar -- a cleaner refusal than the four before it.

**Where we stand**: excluding seats an independent won, our log score is 0.255
against their 0.247 -- level on 266 of 286 seats. **97% of the gap is twenty
independent-won seats.** We hold incumbent independents fine, better than them in
four, and score 0.000 on an independent winning for the first time. The cause is
structural and not the obvious one: every teal seat already had an independent
standing (Goldstein 1.3% to 35.3%), so the failure is not an absent candidate
class but a previous independent on 1.3% and a next one on 35.3%.

Six pre-registrations, six refusals, nothing invented afterwards: Western
Australia (fetched, eight elections, -1.57 SE), its three-cornered arm (-0.49
SE), survivor multiplicity (refused on a coverage floor before scoring), bucket
narrowing (infeasible -- no pollster reports the sub-parties), candidate-count
weighting (blocked until Victorian nominations close on 9 November 2026), and
the independent re-measurement.

Also fixed: Palmer United was classified OTH while "United Australia Party" --
same man, same movement -- was OTH_RIGHT, worth 5.56% of the 2013 federal vote
and a seat whose winner read as "OTH"; a diagnostic run could overwrite the
published forecast while printing PASS; the retired two-party model is gone from
the published script, its S5 check ported onto two identities that need no
second model; four copies of the leakage date-filter became one tested function;
and two guards that could not fire were made real or removed.

Nothing published changes -- verified byte-identical throughout.

# auspol 0.4.21

Documentation only. **Both remedies for the catch-all-bucket finding were
investigated and closed by measurement, before either got a plan written.**

The finding: 44.5% of Victorian exclusion rounds have a class fielding more than
one candidate, dominated by `OTH_RIGHT`, `OTH` and `IND`.

**Narrowing the buckets is infeasible.** The seat model needs a statewide share
for every class it simulates and that share comes from polls, and Victorian
polls in the live cycle report exactly five series: ALP, LNP, GRN and OTH at 54
each, ONP at 19, with UAP and DEM at zero. Nobody reports Family First,
Australian Christians, Legalise Cannabis or the Shooters separately, so a
narrower class cannot be given a share and cannot be simulated. The
classification is coarse because the INPUTS are coarse; the party inclusion floor
is not the obstacle and lowering it would not create a series nobody collects.

**Weighting by candidate count is blocked, and the reason is a date.** It needs
how many candidates each class will field per seat in 2026, and the only
available predictor -- the seat's own previous count -- is WORSE than assuming
one candidate: across six consecutive federal pairs, MAE 0.56 against 0.42
overall, and worst in the three buckets where the mechanism lives (OTH_RIGHT
1.27 against 1.11, IND 1.06 against 0.59). Victorian nominations close on
9 November 2026, 19 days before polling day, and at that point the count is a
fact rather than a prediction. **Revisit after nominations close and before the
election.**

Recorded plainly because it is a live approximation: `simulate_seat_contests()`
has no concept of a candidate -- it simulates classes. A seat's `OTH_RIGHT` share
is the combined vote of every minor-right candidate who stood, and the
elimination treats it as one competitor. No votes are dropped; FRAGMENTATION is.
Three minor-right candidates on 4% each are simulated as one competitor on 12%,
surviving eliminations it would really have lost.

Every number in both documents was re-derived from source during review rather
than read, since these documents are load-bearing and nothing ever fails to
reveal a wrong sentence. Two corrections came out of it: the nomination date is
pinned and flagged as writ-dependent, and a characterisation that could have been
read as "the model drops the other candidates' votes" is replaced with what the
code actually does.

# auspol 0.4.20

**A pre-registered experiment on the flow matrix, gated, run and refused** --
and the defect the refusal turned out to be hiding.

The matrix keys each cell on the excluded party plus the SET of surviving party
classes. Our classes are coarse buckets, so a round where three minor-right
candidates receive votes keys identically to one where a single candidate does:
the bucket collects three candidates' worth of preferences and the matrix reads
that as the bucket being popular.

**Gate 1 measured the exposure at 20.4% of rounds** across Victoria, South
Australia and Queensland, against a 10% floor fixed before measuring -- and
**44.5% in Victoria alone**, the jurisdiction being forecast. It is not the
Coalition, which is the road that led here: the classes that double up are
`OTH_RIGHT` (133 Victorian rounds), `OTH` (67), `IND` (47), and only then `LNP`
(34). Queensland alone would have stopped the work at 5.9%, because its
Coalition is a single merged party and structurally cannot show the contest this
started from.

**Refusal M2 then fired before any arm was scored.** Conditioning on candidate
multiplicity more than doubles the cell count (115 to 265) and scatters the
evidence: 161 more exclusion events fall below `min_n` and are answered by the
pooled rate, so the share of events in usable cells drops from 97% to 86%
against a 90% floor. The matrix becomes more precise where it still has data and
less informed everywhere else, and a single log score cannot separate those.
`min_n` was NOT lowered to rescue it, and the arm was NOT scored anyway.

**The review of that refusal found the more serious problem.** A multiplicity
matrix could not have been read by anything downstream:
`simulate_seat_contests()` skips any cell whose survivor labels are not party
classes, and a multiplicity key reads `ALP|GRN1+LNP1`. All 102 usable cells
would have been skipped and the simulation would have used the pooled rate for
100% of exclusions while reporting nothing -- so the arm would have scored flat
and been recorded as "multiplicity does not help". A false negative from unwired
plumbing, which is this repo's own recorded hazard: an experiment that never ran
looks exactly like an experiment with no effect.

It now fails loudly. `build_flow_matrix()` stamps `multiplicity` on the object
it returns, `simulate_seat_contests()` aborts on a stamped matrix, and
`distribute_preferences()` -- which sees only the conditional list and cannot
read the stamp -- checks the key shape and aborts on a survivor label ending in
a digit. Every guard has a test proving it fails on the input it exists to catch
and accepts a plain matrix.

The exposure finding survives the refusal: M2 says this remedy costs too much
coverage, not that the problem is imaginary. The remedies now look different --
narrow the buckets so `OTH_RIGHT` is not one class doing the work of six, or
weight by candidate count inside the existing cell, which costs no coverage at
all. Both need their own plans.

Kept in the code: the three fetchers emit `to_n`, the per-round per-class
candidate count, so the next plan here need not redo three parsers to ask its
question. `build_flow_matrix()`'s `multiplicity` argument defaults to `FALSE`
and the published forecast is byte-identical.

# auspol 0.4.19

**The Western Australian flow question is closed after a third refusal**, and
the three results together say more than any one of them.

| arm | t | improved in |
|---|---:|---:|
| WA minus Coalition-origin exclusions | -2.23 SE | 1 of 9 |
| WA whole | -1.57 SE | 3 of 9 |
| WA minus three-cornered seats | **-0.49 SE** | 4 of 9 |

Dropping the seats where a Liberal and a National both contested recovered about
**1.08 SE of the 1.57**, so the Liberal-versus-National diagnosis was
substantially right: WA runs the two against each other, the pair surviving the
late rounds is often two Coalition candidates, and nearly every transfer
resolves to LNP by construction. It was not the whole story, and the pre-
registered bar -- deliberately raised to 2.5 SE on multiplicity grounds, with
the earlier plan's "adopt anyway under 2 SE" clause dropped -- was not met.

Refusal T3 fired as its plan said it expected to: `ALP -> GRN` moves from 9.3 to
12.7 points away from Victoria, because Labor is rarely excluded in WA and the
Greens are usually already out when it is. Another fact about **which candidates
survive**, not about how anyone preferences.

**No fourth filter.** Three arms scored against a pre-registered criterion is
enough; a fourth cut of the same data for the same decision is multiplicity.
`AUSPOL_WA_FLOWS` stays off by default and nothing published changes. The eight
Western Australian elections stay fetched and validated -- district-level One
Nation vote across a fourth jurisdiction is worth having on its own terms.

**The next question is on record before it runs.** The matrix is keyed on party
class and survivor SET, so a contest whose survivors are two LNP candidates
should occupy its own cell rather than contaminating others. Every finding here
fits that reading and not "West Australians are unusual". Its testable form:
condition on the survivor MULTISET, and it should improve the forecast **with
Western Australia excluded entirely** -- the one version of the test nothing
above can confound.

Mechanically, the fetcher now emits a `three_cornered` marker per seat and
prints the counts, which the pre-registration required: a flag that silently
marked nothing would have made this arm a copy of the already-refused whole-WA
arm, indistinguishable by score alone. The filter aborts if the marker is
missing or marks nothing, both guards are proven to fail on deliberately broken
input, and the marker is stripped before the pool reaches the flow matrix.

# auspol 0.4.18

**Western Australia is fetched, measured against a pre-registration, and
REFUSED.** Eight Legislative Assembly elections now sit in `external/elections/`,
validated against the WAEC's own declared seat counts -- all 20 election-class
pairs agree exactly. Their transfers were then measured into the flow matrix and
turned down: **-1.57 SE** across nine elections, with the pre-registered
fallback worse still at **-2.23 SE**, and refusal W2 firing at 36.4% against a
30% bar written in advance. `AUSPOL_WA_FLOWS` defaults off, so the published
forecast is unchanged.

The reason is worth more than the data. Western Australia runs Liberal *against*
National in rural seats, so the pair surviving the late rounds is frequently two
Coalition candidates and almost every transfer resolves to LNP by construction:
`ALP -> LNP` is 68.0% there against Victoria's 23.8%. **A difference in the
shape of the contest, not in voter behaviour** -- which is precisely what
pooling flows across jurisdictions assumes away. Queensland passed the same test
at +1.55 SE, so this is the first time that assumption has been measured and
found to cost something.

The first pass ran on a transfer pool missing 42 exclusion rounds and on federal
data predating the classification fix below; all twelve arms were re-run on one
vintage and the conclusion held. Both sets of numbers are recorded in
`docs/reviews/wa-flows-2026-08-21.md` rather than tidied away.

**A bare party code no longer means OTH.** The WAEC publishes a code and no
party name, and `classify_party()` works mostly on names, so bare codes reached
no rule and landed in OTH -- a real class, so nothing failed. The first run
reported "OTH won 6 seats" for what were the Nationals. Codes are now expanded
to names before classification, an unknown code aborts, and three checks make a
repeat visible: names must be the commission's own, our winners must reproduce
its declared seat counts, and the code-to-class table prints every run.

**`Palmer United Party` was classified OTH while `United Australia Party` -- the
same movement under the same man -- was classified OTH_RIGHT.** Word order was
the only difference. That is 5.56% of the 2013 federal vote, and Fairfax is a
seat whose winner read as "OTH". Fixed with Rise Up Australia; fed2013's OTH
share falls **6.86% to 0.99%**. Three further classifier gaps went with it:
codes `IND`/`SFF`/`NATS` reached no name rule, "Liberals For Climate" matched
the `liberal` rule and became Coalition, and the DLP word boundary was written
``, which in an R string is the BACKSPACE character -- an alternative that
could never fire.

**A diagnostic run can no longer overwrite the published forecast.**
`fit_seats_full.R`'s publish guard listed six environment flags by hand and
missed six, so `AUSPOL_SHRINK=0` wrote over `output/seat-probs-vic-2026.csv`
with a materially different, over-confident forecast while the check printed
PASS. `AUSPOL_PARTY_COR=off` was worse: the only line that would have revealed
it sits inside a branch skipped exactly when the flag is off. The list is now
derived from a table, the run prints which flags differ, and a non-default run
**refuses to write the published filenames** rather than reporting after the
fact.

**One date filter, tested, instead of four copies.** The rule that a backtest
may only use data that existed before the election it predicts lived in four
byte-identical copies across the harnesses; one had rotted into a gate that was
defined and never called while still writing under a `-qld` filename, so that
arm was byte-identical to its baseline and would have read as "Queensland makes
no difference to New South Wales". Now `pool_external_flows()` and
`pool_configured_flows()` in `R/external_flows.R`, with tests, proven by
reproducing the pre-refactor federal run byte-for-byte.

Also fixed: `AUSPOL_PARTY_COR=raw` and `=shrunk` both tagged `-cor` so one arm
overwrote the other; `AUSPOL_FLOW_UNC` reached no filename at all and could
never complete; the WA fetcher dropped 42 exclusion rounds behind a collector
variable whose comment claimed it was reported; `score_wa_flows.R` reported
"the same run scored twice" when neither arm existed; and the seat count
reaching the simulation is now a floor rather than a printed line. Seven
constants missing from `docs/CONSTANTS.md` are inventoried, two of them on the
published path.

# auspol 0.4.17

**The published seat forecast is now the candidate-level model.** The two-party
model becomes a cross-check only: it cannot elect a minor party, which is the
whole reason the candidate model exists, yet it was still driving the headline
seat total and the pendulum. Its outputs are now required rather than optional,
so a run without them stops instead of publishing a different model's number
under the same label.

The candidate model covers **87 seats, not 88**. Narracan has no ordinary first
preferences to swing -- its 2022 election failed when a candidate died and the
January 2023 supplementary went uncontested by Labor -- so it is assigned to the
Coalition, stated on the page, and guarded so a second missing seat stops the
build. The pendulum's position (2022 two-party vote) and its shading
(probability against whoever actually runs second) now answer different
questions, which the caption says rather than leaving the chart looking broken.

**ADOPTED: `FP_EXTRA_SD = 2.419`**, a first-preference variance correction added
in quadrature, replacing a multiplicative inflation the residuals directly
refuted (`cor(|error|, posterior sd) = -0.036, p = 0.68`). Published effect:
ALP 90% range 24-51 to **23-51**, One Nation 0-7 to **0-8**, Labor majority
29.7% to **28.7%**; medians unchanged. The directional check was not a
formality -- a similar change was refused hours earlier for raising One Nation's
win probability in 71 of 87 seats, and this one *lowers* its probability of
winning any seat, 0.926 to 0.897.

**CLOSED as a non-defect: the One Nation lag.** Following recent polls instead
of the trend would have been no better (MAE 1.755 against 1.862, a 1.03
clustered-SE difference). The one case in the record shaped like Victoria 2026 --
WA 2017, prior 0.00, polls 10.3, fitted 7.8, actual 4.9 -- had the trend lag the
polls and still finish 2.9 too high. This also retires the theory `ANCHOR_K` was
built and refused on: the day-0 anchor was never the mechanism.

**Fixed, from review.** `run_all.R` keeps only check-code lines from each stage
and discards the rest, so the env-var switches on `fit_seats_full.R` were
invisible in the pipeline log, the Actions summary and the artifacts -- a
leftover `AUSPOL_FP_SD_MODE=growth` would have changed the published forecast
silently. Now emitted as check code `S6`. Also closed: a vacuous `all()` over an
empty class set, and a staleness guard that watched only the driver script and
not the `R/` library it loads.

# auspol 0.4.16

Documentation and tooling; no model change.

**Third attempt at One Nation's seat-allocation uncertainty, refused.** Putting
the noise in WHICH seat gets which share -- rather than in the shares -- keeps
the multiset identical in 200 of 200 draws and the statewide total exact. All
four acceptance criteria passed. It was refused on the pre-registered
one-sidedness bar: the party's win probability rose in 57 seats and fell in 13
(4.4x against a 3x bar), a large improvement on the previous 71:1 and still not
symmetric.

**Why, confirmed empirically rather than argued:** seats that lost probability
had a mean central win probability of 0.154 and share 28.6%; seats that gained
had 0.017 and 19.1%. Gains land on long shots in the convex region of the
win-probability curve, losses on the competitive seats. Preserving the statewide
total does not make a reassignment neutral, because the curve is not linear.

`simulate_seat_contests()` gains `party_draws`, per-draw seat shares for one
party. Inert unless passed; byte-identical output when omitted.

Withdrawn from the previous write-up: a reported +0.108 rise in One Nation's
mean seat count does not reproduce (-0.065 on re-derivation, ranging -0.095 to
+0.498). It was Monte Carlo noise. The refusal rested on the one-sidedness
ratio, which is robust.

# auspol 0.4.15

**One Nation's seat allocation is measured for the first time.** Scored against
South Australia 2026's 47 districts it has an RMSE of 5.045 points (r = +0.779,
beating a flat allocation by 2.5). The code has always said "trust the ONP
TOTAL, not any one seat"; now there is a number.

**Giving it a matching seat sd was NOT adopted.** One Nation's win probability
rose in 71 of 87 seats and fell in 1: adding symmetric noise to a party that is
behind almost everywhere is a one-way ratchet, since upside crosses the winning
threshold and downside costs nothing where it was already losing. The
pre-registered criteria did not catch this -- B3 measured seat-count width,
which does not track per-seat share uncertainty across 88 seats.

`simulate_seat_contests()` gains a per-party `seat_sd`, inert by default and
byte-identical for scalar callers. A named vector that does not cover every
party is refused rather than broadcast -- the first version silently applied
`c(ONP = 5.5)` to all parties with the name discarded.

`CLAUDE.md` now requires every pre-registration to name, in advance, the
directional side effects that would disqualify an apparent win. Twice in three
experiments the real decision came from something found after the results.

# auspol 0.4.14

Two pre-registered experiments, both ending in **do not adopt**, and a guard
that could not fail.

**The independents fix failed its own acceptance criterion and was reverted.**
Exempting a live independent's seat from the `OTH` scaling lifted South-West
Coast's independent from 16.3% to 23.1% -- the category error is real -- but
One Nation is projected at 26.7% in that seat, so the independent is still third
and still excluded. A1 required 10% win probability and got 0.06%. The binding
constraint is the One Nation seat allocation, not the scaling.

**NSW's red build is diagnosed.** `fit_nsw.R:132` gives per-cycle volatility
only to parties with 15+ polls in the cycle; One Nation has 8, so it is fitted
with the generic default random walk while every other party gets its own. Its
fitted 19.52 sits below every poll since February. Victoria's One Nation has 19
polls, clears the floor, and its gap closed on its own to 2.39 -- same party,
same surge, opposite outcomes, decided by a threshold. `NL3` is not relaxed.

**`build_page.R`'s staleness guard now checks the producing script**, not just
the poll data. A reverted experiment left a seat-probability CSV that was newer
than the polls and so passed the old guard, and publishing it would have shown a
0.06% independent chance the code cannot produce.

# auspol 0.4.13

Documentation only; no model change.

**Independents cannot win a seat, and it is a construction defect.** Across
20,000 draws they win in 6, across 3 of the 87 seats the model covers.
`fit_seats_full.R` scales `IND` to the forecast `OTH` total because it is one of
the two classes the trend does not model, while One Nation is projected
separately from 0.22% to ~20%. In Mildura that turns an independent's 41.2% into
25.2% and One Nation's nothing into 31.1%, so the independent falls to third and
is excluded during the count -- the seat reads LNP 0.991 / ONP 0.009 with no
`IND` entry. A personal, seat-specific vote is not a statewide minor-party
bucket.

Zero independents is a defensible forecast for 2026, since the Mildura and
Shepparton members both lost in 2022. Zero by construction is not. A fix needs
pre-registering, and the obvious repair -- carrying the vote forward unscaled --
would over-call seats where the independent has retired.

Also recorded: primaries use a uniform additive swing under `pmax(0, ...)`, so
Labor's ~12-point fall projects exactly 0.0% in Mildura and Shepparton.

# auspol 0.4.12

**"Others" now means one thing per cycle.** When a party is polled but not
fitted, `refold_unfitted()` adds its reported share back into `OTH` on the rows
that break it out, so the column stops mixing two definitions within a cycle.
Total first-preference MAE 1.8617 -> 1.8246 against a pre-registered 0.02 bar.
Not just inflation: where the fit was already above the actual it made things
worse, which is what a definition fix does and an artefact does not. The
published Victorian forecast is unchanged.

**The party-inclusion floor was tested and stays at 8.** Lowering it is
monotonically worse. Raising it to 15 beat the bar and was refused because it
would drop One Nation from NSW 2027 at 21.0% -- a refusal criterion added AFTER
the result and NOT pre-registered, so that outcome is flagged as provisional
rather than settled.

**`fit_federal.R` could not run at all**, and the pipeline reported the crash as
a routine check failure. Stage failures are now classified by
`classify_stage_failure()` on positive evidence, returning "unclassified" rather
than guessing -- the two previous versions guessed and were wrong in opposite
directions, the second of which would have labelled S5, G2, G3 and G7 as
crashes.

Victoria 2026's One Nation poll-tracking gap has fallen to 2.39 against a bound
of 2.5 on fresher polling, so the published cycle no longer breaches. NSW 2027
still does, at 5.15.

# auspol 0.4.11

**The endpoint-sum check is replaced by a per-party one.** `L3`/`FL3`/`NL3`
required each cycle's fitted first preferences to sum to 100 +/- 5; NSW failed
at 94.1 and kept the scheduled job red. The sum was the wrong question -- the
model fits parties independently with shrinkage, forcing the shares to sum was
measured at 0.33 MAE, and a sum cannot say which party is off or by how much.
They now assert each party's fitted endpoint sits within 2.5 points of its own
last 90 days of polling, a bound derived by a rule committed before it was
computed (`docs/plans/prereg-per-party-poll-check.md`).

Every breach is One Nation, and the size orders by how many polls name the
party: federal passes at 0.85 on 45 polls, Victoria breaches at 2.78 on 10, NSW
at 5.15 on 3. Federal is the control -- the model tracks the party fine when it
has data.

The check also caught something that had been true all along with nothing
reporting it: **NSW 2023 polls One Nation at 5.67 and never fits it.** A party
under a script's inclusion floor used to have no row in either check, so it was
absent rather than flagged. `poll_tracking_check()` now iterates the union of
fitted and polled parties.

`fit_vic.R` reports its breach rather than halting, because it is the target
stage and halting publishes nothing -- but it now records the breach to
`output/L3-BREACH.txt` and `run_all.R` fails on that after the page is built.
Previously the run went red only because NSW happened to breach the same check;
that dependency is gone. The page's One Nation note is rendered from the check's
own output rather than hand-typed.

# auspol 0.4.10

**The "Others" bias is a fifth the size it was reported to be.** The −3.60 that
motivated `docs/plans/prereg-others-bias.md` does not reproduce: on the 33 past
cycles whose recorded results actually sum to 100 it is **−1.02**. The rest
came from cycles averaging 111, which double-count parties into the listed
Others row. `scripts/test_others_bias.R` checks this reproduction FIRST and
refuses to read T1-T3 as answers when it fails, which is what caught it.

Of the three pre-registered causes, only the shared-pollster-miss test points
anywhere: the fit lands 0.87 points from the final month of polling while that
polling is 2.11 points from the result. Its 0.5 firing bar was not
pre-registered and the measured 0.41 clears it narrowly, so the ratio is the
result rather than the verdict -- but both branches of the decision rule leave
the trend model untouched, so the action does not depend on it. The page gains
a caveat beside the Others figure; the model is unchanged.

`load_eventual_results()` now drops identical duplicate rows and refuses rows
that share a key while disagreeing. `eventual-results.csv` carried WA 1993
twice, all six rows duplicated verbatim, double-counting that cycle in every
mean over the table -- something the loader's row-count floor could never
catch, since duplicates push the count up.

# auspol 0.4.9

**The duplicate-check-code guard was passing vacuously.** Codes were given
region prefixes (`L3` Victoria, `FL3` federal, `NL3` NSW) so no two scripts
claim the same one, but `run_all.R`'s filter still matched a single letter and
a digit, dropping every renamed code before the extractor and the registry saw
it. A failing stage also returned before registration, so its codes never
registered at all -- which is why NSW's `N1`-`N3` and `NF1` were invisible.
Both fixed, and proven by injecting a real collision rather than assumed.

A validation stage that fails no longer halts the run, so a broken 2027 NSW
cycle does not block the 2026 Victorian forecast. The run still exits
non-zero, the failure now carries its cause into the summary, and a stage that
crashes before reaching its checks is labelled differently from one whose
pre-registered check failed on the merits.

`ARCHITECTURE.md`'s check registry listed `V1`-`V4`, `H1`-`H4`, `B2` and `B3`,
which no script emits, and omitted `FF1`, `FO1` and `N1`-`N3`, which do.
Replaced with a per-script table of codes actually emitted.

`docs/plans/prereg-others-bias.md` replaces the planned trend-coupling work:
the sum-to-100 failure was measured to be an Others bias, not a coupling
problem.

# auspol 0.4.8

**The candidate-level model is now the published seat forecast.** The two-party
seat step is kept as a running cross-check rather than archived.

## The page

Two new blocks:

- **Seats by party** — bars with 90% ranges and a majority line. ALP 41
  (24–51), LNP 38 (29–54), GRN 5 (3–7), ONP 3 (0–7).
- **Seats in play** — 29 seats where the favourite is under 80% or a minor
  party has a real chance.

Every bar is directly labelled. The palette validator puts One Nation orange
against Greens green at ΔE 6.1 under protanopia — inside the band legal only
with secondary encoding — and One Nation's contrast against the surface at
2.97:1. Labels discharge both, so nothing on either chart depends on telling
two hues apart. Red against green is fine; orange against green is the risky
pair, which is the opposite of the intuition.

## S5, a check that is proven to fail

The two-party model cannot represent a non-major winner, which is why it no
longer publishes, but it is the only independent estimate of Labor's seat
count and costs seconds. S5 compares the two every run: median gap at most 5
seats, ratio of 90% widths between 0.7 and 1.4.

Verified against the real before-and-after: the pre-fix run gives a width ratio
of 0.57 and FAILS; the corrected run gives 0.96 and PASSES. The medians agreed
in both, so a median-only check would have passed the broken run.

## Fixes

- **The page had been shipping mojibake.** Every en-dash rendered as `â€"`
  because the document declared no character set. The declaration must be the
  **first line** — it is only honoured within the first 1024 bytes and this
  document has no `<head>`. Placed at line 116 it was ignored, the page rebuilt
  and `G1` passed with the mojibake unchanged. Nothing automated catches this:
  `G1` verifies blocks drew, `R CMD check` never reads HTML, and a parser
  accepts mojibake happily. Found by opening the built page and reading it.
- **A poisoned CI cache could have disabled the candidate model and S5
  silently.** The combined `actions/cache` saves in a post step that runs even
  after an earlier step fails, so a partway fetch failure would cache the
  partial directory under a key that does not change until the fetch scripts
  do. Split into restore and save gated on success, and the skip message now
  carries its check code so it reaches the run summary.
- **S5 was comparing different seat universes**, 87 against 88 — Narracan has
  no ordinary 2022 first preferences. A real divergence could have hidden
  behind the offset.
- **The new seat outputs bypassed `build_page.R`'s staleness guard**, so a
  leftover from an earlier run could have published old probabilities under
  today's date. Present-but-stale is now an error.
- The duplicate `pull_request` CI trigger is removed. It fired on the same
  commit as `push` three seconds apart and hung 4 times out of 4, once for 37
  minutes, while `push` succeeded 4 times out of 4.

# auspol 0.4.7

The candidate-level seat simulation moves from a session scratchpad into the
package. **No published number changes**: `simulate_seats()` and the page are
untouched.

## New exported functions

- **`build_flow_matrix()`** — turns observed transfers into preference rates
  keyed on the excluded party **and the set of survivors**, because where a
  party's preferences go depends on who is still standing. Cells below `min_n`
  are withheld rather than returned, and every cell appears in a coverage
  table with its event count, so a rate resting on two exclusions is
  distinguishable from one resting on fifty.
- **`distribute_preferences()`** — runs a single seat's count: exclude the
  lowest, transfer at the estimated rate, repeat to a final two.
- **`simulate_seat_contests()`** — simulates every seat many times and returns
  a per-seat win probability by party.

Together these let a Green, an independent or One Nation win a seat. The
published two-party model gives those outcomes probability exactly zero, not
because they are unlikely but because a two-party margin is the only thing it
knows about a seat.

**None of the three needs external data.** The VEC and ECSA election data
cannot be committed pending the licence question, so the functions were
designed to take a plain transfers table and be fully testable without it.
55 tests across the three files; 300 in the suite.

Performance: 87 seats × 2,000 simulations in **9.7 seconds**, so a
20,000-simulation run is about 100 seconds. Parties are held as integer indices
and the survivor set as a bitmask; seven million named-vector lookups would
have made this slow enough that nobody re-runs it.

## Fixes

Two defects found by the pre-PR review of this same code, both reproduced
before fixing and both covered by tests verified to fail against the pre-fix
version:

- **`simulate_seat_contests()` crashed** on any flow cell naming a party that
  does not contest the seats being projected. `pidx` is an atomic vector, so
  `pidx[["missing"]]` throws rather than returning `NULL`, which made the
  adjacent `is.null()` guard dead code. Historical transfer data routinely
  contains exclusions of parties absent from a given seat set.
- **`distribute_preferences()` silently lost votes** when `shares` carried a
  duplicate name. Exclusion removes by name, so two entries labelled `IND` were
  deleted in one pass while only the smaller was redistributed — 15 of 100
  votes vanished and the count terminated a round early. Duplicates are now
  refused with the offending names reported.

## Deliberately not included

The One Nation seat allocation. Its ordering beats a uniform allocation by only
0.12 MAE and its magnitude is borrowed from South Australia's observed spread,
making it the weakest link in the prototype result. It needs its own
pre-registered treatment before anything publishes.

# auspol 0.4.6

A working seat-by-seat simulation in which minor parties can win, plus a
labelling fix to the marginal-seats output.

## The headline

The published model cannot represent a minor party winning a seat: it
simulates 83 of 88 as Labor-versus-Coalition and assumes the other five are
held, with no uncertainty. A prototype simulation now covers **87 districts
candidate-level**, distributing preferences the way the count runs — lowest
excluded, transferred at rates measured from real counts conditional on who
remains, until two are left.

| party | median seats | 90% range |
|---|---:|---|
| ALP | 41 | 32–48 |
| LNP | 35 | 29–42 |
| GRN | 5 | 4–7 |
| ONP | 5 | 1–12 |

25 seats have a minor party above 10%. The Greens hold their four and gain
Pascoe Vale at 55%; One Nation's best is Melton at 86%. Yan Yean is the
tossup, a genuine three-way at LNP 44 / ALP 31 / ONP 25.

> **Superseded.** These probabilities came from a run that rebuilt the
> statewide distribution instead of inheriting the projection, making it about
> 40% too confident. Corrected figures are in
> `docs/reviews/seat-sim-working-2026-08-18.md`; Melton is 57%, not 86%.

**Not published**, and not a replacement for the two-party model. It runs from
data fetched into a scratchpad and the VEC licence question is unresolved.

## Data

**ECSA has a public JSON API** — no key, no browser. The acquisition plan
written before checking had assumed the Angular results site required browser
automation and deprioritised South Australia for it. Reading the app's own JS
bundle found the endpoint in minutes; `HAChange/2026-03-21/0` returns 2.3 MB
carrying `finalDistribution` for all 47 districts. **294 exclusion events**,
against 97 across 16 districts from the Wikipedia sample the work had been
stuck on.

## Fixes

- **`simulate_seats()` now returns `alp_tpp_proj`**, the seat's 2022 two-party
  share plus the projected statewide swing, and `scripts/fit_seats.R` prints
  `alp_2022` and `alp_proj` with the swing stated above the table. The single
  unlabelled column made a seat on 57.2 beside a 50.2% win probability look
  like a bug; on a −7.0 point swing it is exactly right.
- **Per-party statewide uncertainty is taken from the fitted trend** rather
  than a flat assumed 2.0 points, scaled by the factor the two-party sd grows
  by to election day (×1.89 at 102 days out), with draws renormalised so the
  parties trade against each other. The answer barely moved, which says the
  assumption had been fair but underived.

## Two bugs worth recording

- **A sparse fallback row invented an answer.** With no observed cell for Labor
  excluded while the Greens and One Nation stand, the pooled Labor row was used
  — and it shows Greens 0.0%, because that configuration never arose in South
  Australia. Renormalising over the survivors handed every Labor ballot to One
  Nation, which is why the first run had One Nation winning Richmond. Absence
  of evidence had become certainty of zero. Every row is now smoothed toward
  uniform.
- **The SA-fitted One Nation allocation does not transfer to Victoria**, which
  settles a question that had been left open for Pete. Its intercept could not
  put One Nation below about 15% in any seat, and South Australia contains no
  seat resembling Brunswick to fit against. Replaced with ordering from
  Victorian federal 2025 divisions and magnitude from SA's observed spread at a
  comparable statewide level.

# auspol 0.4.5

Measurement and corrections. No model behaviour changes, no forecast number
moves. One new script.

## Added

- **`scripts/audit_flow_record.R`** — reports carried-forward duplicates in the
  observed preference-flow record, under two explicit definitions, with the
  `as_of` date printed. Exists because the first audit of this was ad hoc and a
  later run of the same logic disagreed with figures already written into
  `docs/reviews/`. An audit whose answer depends on when it ran is not an audit.

## Measured

All 88 VEC districts fetched and parsed: **452 exclusion events across 76
districts, every one reconciling exactly** against the excluded candidate's
pile. Candidate-level, so each minor party and independent is excluded
separately. The data is **not committed** — the VEC publishes no licence and
its copyright page 404s, and `R/paths.R` already states this convention for the
anchor's data.

- **The model's Greens preference flow is 4.3 points too generous to Labor**:
  79.2 measured across 29 districts and 211,842 ballots, against 83.5 used.
  Not changed — the estimator producing 83.5 was chosen by pre-registered
  temporal backtest, and substituting one election's observation after the fact
  is what that pre-registration prevents.
- **13.4% of the observed flow record is carried-forward duplicates.** Western
  Australian Nationals sit at exactly 5.0 for ten consecutive elections.
  Victorian Others is 49.25 three times. One is demonstrably wrong: Victorian
  2022 Greens, recorded 81.94, measured 79.2.
- **The estimator survives cleaning.** `mean_last5` wins all three
  pre-registered variants. But `last_in_region` sat 0.048 MAE off the winner on
  the raw target set and fell to 0.727 behind — second place to sixth — once
  carried-forward targets were removed. Its second place was substantially an
  artefact of duplicated data.
- **The OTH bucket blends opposite behaviours**: independents flow to Labor at
  61.1%, minor-right at 35.4%, against a single assumed 48.872. Per-seat implied
  flow ranges 37.1–58.7. This affects nothing published — `simulate_seats()`
  reads the anchor's notional margins, which come from the actual count — but it
  is a prerequisite for any primary-vote rebuild.

## Corrected

Three sizing errors, all found and fixed this cycle:

1. **"Correcting the Victorian flow record is worth 0.564 points of published
   two-party vote."** It is worth **zero**. `estimate_flow()` averages the five
   most recent observed elections pooled across regions, and Victoria 2022 is
   the *seventh* most recent Greens observation — the estimate is built from
   SA 2026, FED 2025, WA 2025, QLD 2024 and NSW 2023.
2. **"Contamination explains why the linear trend ranks sixth."** Tested and
   false: it ranks 6, 5, 7 across the three variants.
3. **The contamination figures themselves, twice** — first counting rows the
   observed-election filter never uses, then counting the 2026 Victorian rows
   (the election being forecast) as observed.

## Withdrawn earlier, recorded here

The claim that this project's preference handling beats AE Forecasts and
theswingison. The comparison was made on the wrong axis: ours estimates a
scalar share to Labor, theirs is keyed on who has been excluded and who
remains. Measured flows swing by tens of points with that configuration.

# auspol 0.4.4

Corrections only. No code behaviour changes, no forecast number moves.

## Claims withdrawn

Prompted by Pete, 2026-08-18: this project claimed to beat its two reference
implementations while not simulating seats at all.

- **"Our preference flows beat AE Forecasts and theswingison."** Withdrawn from
  `docs/NEXT-STEPS.md`, `docs/reviews/seat-methodology-critique-2026-08-16.md`
  and the package source at the top of `R/flow_model.R`. The comparison was
  made on the wrong axis: what we estimate is a **scalar per party, its share
  to Labor** — a two-party quantity — while theswingison's twelve rules are
  keyed on who has been excluded and who remains, which is how a seat is
  decided. A hand-authored rule modelling the right mechanism beats a
  well-estimated number for the wrong one. What survives is narrower and true:
  ours is the best estimator *of the scalar*, and the scalar is the
  approximation.

- **"Simulating every seat changes the seat count by almost nothing."**
  Withdrawn, along with the "correctness work, not accuracy work" framing that
  followed from it. It rested on an invented 50/50 split of Liberal preferences
  between One Nation and Labor — the transfer deciding every ONP-vs-ALP seat,
  and never measured. Measured from SA 2026 distributions it is **62.7% to One
  Nation**. The seat-count effect is now recorded as **unknown**.

- **"Their poll aggregation is weaker than ours."** Downgraded to its parts.
  We do remove systematic house effects, via a poll-count-weighted soft
  sum-to-zero prior (`R/trend.R:119-124`) — real and shipped. That theirs does
  not remove them rests on a reading of their published method that was never
  independently verified. And **our accuracy has never been compared against
  either reference, on any output.** Every comparison in these docs was a
  mechanism argument promoted to a verdict with no measurement in between.

## Evidence added

The estimated preference flow matrix now lives in
`docs/reviews/onp-allocation-sa-2026-08-17.md` with provenance: 97 exclusion
events from 16 SA 2026 districts, 28 conditional cells with event counts and
vote totals, and the arithmetic behind the 62.7% figure. Those numbers had been
quoted in two files with the derivation recorded in neither.

Measured conditional flows, against the model's fixed values:

| transfer | to Labor | model's fixed value |
|---|---:|---:|
| GRN excluded, ALP vs LNP remain | 74.5% | 83.5 |
| GRN excluded, ALP vs ONP remain | 81.5% | 83.5 |
| ONP excluded, ALP vs LNP remain | 57.0% | 33.7 |
| ONP excluded, ALP/GRN/LNP remain | 19.3% | 33.7 |

The same section records what the matrix cannot settle: most cells are n ≤ 2,
49 transfers in an 88-seat trial run resolved to no observed cell at all, OTH
is still collapsed to one bucket rather than the separate candidates a real
ballot carries, and everything is estimated from a single state and a single
election. Settling the seat count needs distribution-of-preferences data across
many elections — the real blocker on the rebuild.

# auspol 0.4.3

One fix. No forecast number moves — the defect was latent, not active.

## Fixes

- **The published seat total and the diagnostic seat total could diverge.**
  `scripts/fit_seats.R` added a non-classic Labor-held term to the seat count
  and `scripts/build_page.R` did not, so the published page would have
  under-counted Labor by one for every non-classic seat it held. The two
  agreed only because no non-classic seat is Labor-held in 2026 and the
  constant evaluates to zero.

  Fixed by moving the arithmetic into `simulate_seats()` rather than adding
  the missing line to the second caller — duplicating it across sister scripts
  is what allowed the drift. The function now returns **`alp_total`** (the
  publishable figure) and `alp_nonclassic` alongside `seats_won`, which keeps
  its old meaning of classic seats only and is retained for the S1/S4
  calibration and R2/R3 regional-layer diagnostics that genuinely want it.

  The regression test was verified to **fail on the pre-fix code** — 4
  failures, confined to the new test — and asserts the reverse case as well,
  so the correction cannot inflate a seat count where no non-classic seat is
  Labor-held.

  `fit_seats.R` output is unchanged: median 39, 50% 33–45, 90% 23–51,
  P(majority) 26.0%.

- **`?simulate_seats` documented the new field under the wrong argument.** The
  roxygen paragraph saying which of the two totals to publish sat directly
  under `@param region_sd` with no separating tag, so roxygen folded it into
  that argument's description. `R CMD check` cannot detect this — it is not a
  signature or default mismatch — so it would have shipped as documentation
  describing `alp_total` as though it explained regional effects. Caught by the
  pre-PR review gate.

# auspol 0.4.2

Docs only. No code changes, no forecast recomputed — but one published figure
was already wrong and is corrected.

## Corrections

- **Four stale seat figures in `docs/NEXT-STEPS.md`.** It read ALP 35 of 88,
  50% 29–41, 90% 19–49, P(majority) 14.2%. The published values are **39,
  33–45, 23–51 and 26%** (`output/vic-page-data.json`, reproducible from
  `scripts/fit_seats.R`). These were the pre-flow-update numbers: when the
  preference-flow estimator moved published two-party 46.8 → 47.8, the TPP line
  was updated and the seat line was not. The queue therefore described a
  materially more pessimistic forecast than the model produces, with
  P(majority) at roughly half its true value. Caught by the pre-PR review gate
  — after the stale figure had already propagated into two new documents,
  because they cited the hub rather than `output/`.

## Measurements recorded

Five pre-registered tests on whether the seat model should simulate every seat
from primary votes, each committed before its run: two adopted, one negative,
one void, one inconclusive. Full evidence in
`docs/reviews/onp-allocation-sa-2026-08-17.md` and
`docs/reviews/oth-flow-composition-2026-08-17.md`.

- **Adopted:** a One Nation surge is allocated across seats by a *linear* form
  on the prior minor-right vote (leave-one-seat-out MAE 4.171 against uniform
  allocation's 6.306, validated on SA 2026). The *proportional* form
  pre-registered first failed outright at 9.298 — the predictor correlates
  0.735 with the truth and the link function destroyed it.
- **Negative:** prior LNP share predicts nothing at seat level (LOO correlation
  −0.006), despite the One Nation surge genuinely coming out of the Liberal
  vote statewide.
- **Sized:** the `classic` flag (`R/seats.R:55-56`) reads 2022's final-two
  pairs forward. On a first-pass simulation One Nation reaches the final two in
  39–44 of 88 seats and Labor fails to in 23–24. But minor-right voters send
  only 0.348 of their non-Labor preferences to One Nation against a threshold
  near 0.5, so it contends in half the chamber and loses on preferences. The
  rebuild is **correctness work, not accuracy work**.
- **Inconclusive:** whether the single OTH flow suits a bucket One Nation has
  been pulled out of. Both registered estimands proved void and disagreed by
  4.2 points in opposite directions; aggregate distribution tables carry no
  vote provenance, so the quantity is not recoverable from them at all. The
  concern stands, unevaluated.

## Incidental

- Victoria did not redistribute — all 88 district names in `2026vic.txt` match
  the 2022 results — so seat-level first preferences apply directly and the
  previously queued booth-level acquisition is not needed for this work.
- First independent check of two preference flows, from a different state and
  data path: GRN 86.7% against the model's 83.5%, ONP 32.4% against 33.7%.
- Recorded unfixed: `scripts/fit_seats.R:173-175` adds `alp_extra` to the seat
  total while `scripts/build_page.R:242-244` does not. They agree only because
  it currently evaluates to 0.

# auspol 0.4.1

No forecast numbers change. Every fix here closes a gap between what the model
does and what the machinery around it claimed it does.

## Fixes

- **`G7`: the published fit is now checked.** `fit_vic.R`'s `L2`/`L3`
  structural checks run on `fit_vic.R`'s own fit, which uses per-cycle sigmas
  and per-pollster noise factors the published one does not. Since the page
  moved to its own fit, those checks were guarding a model nobody publishes:
  the published fit could have had a band below zero or first preferences
  summing to 80 with every L-check still reporting PASS. `G7` applies the same
  test where the published fit is made, and is verified to fail on both.
- `G7` itself shipped unable to fail, and was fixed: an `| is.na(lo95)` clause
  meant an *unverifiable* band counted as a pass.
- **Two binomial reference sample sizes, deliberately.** `BINOMIAL_REF_N`
  (2500) wherever a check halts a run or the page makes a claim about a named
  firm; `BINOMIAL_SENSITIVE_N` (1500) where a signal is only reported. The
  scorecard previously used the sensitive value for a **published** claim about
  named polling companies, which is the aggressive setting on the one output
  where a false positive costs someone else. No literal survives outside the
  definitions, including in printed messages — one said "n=1500" while
  computing with 2500.
- **Scorecard prose.** *Variability* was described as scatter against sampling
  error; it is a relative peer comparison where 1.00 is the average firm. The
  absolute measure exists but writes to a file the page never reads.
- The page now states which pollster figures the forecast uses: it separates
  lean from the trend, and does **not** weight polls by variability.
- `ARCHITECTURE.md` records the `G`-code registry, since three separate greps
  for those codes came back incomplete and one of those misses is why `B1`
  meant two different things.

# auspol 0.4.0

Every hard-coded number in the model is now inventoried, and the ones that
could be estimated have been.

## Constants

- `docs/CONSTANTS.md` -- the complete inventory: every constant in `R/` and
  `scripts/`, what it does, whether it *can* come from data, and its status.
  A constant missing from that file is a bug in that file.
- **`szc_sd_pts` 0.3 -> 1.5** -- how far the polling industry as a whole may
  sit from the truth. Two independent lines agree: the consensus of final
  polls against the result across 147 party-elections gives sd 1.61, and
  held-out error over a pre-registered grid falls 2.0850 to 2.0588.
- **`sigma_house_pts` stays at 3** -- the outright minimum of a smooth U, so
  the hand-set value was right. Tested rather than assumed.
- `tune_prior()` / `report_tuning()` -- shared machinery for moving a constant
  from asserted to estimated, so each new one costs a grid and a
  pre-registration rather than a copied script.
- Three constants (`k0` twice, `clip`) **cannot** be judged by forecast error,
  because none of them reaches the forecast. Recorded with what they need
  instead.

## Measured negative results

- **The fuller trend model does not forecast better.** Per-cycle volatility
  gained 0.0041 held-out MAE against a 0.02 bar, for 33x the runtime, with
  alternating signs by horizon. The published forecast loses nothing by using
  the simpler model.

## Performance

- The backtest computed the full posterior variance ~200 times and read only
  the means. `fit_trend(want_var = )` makes that optional: **40% faster on the
  hot path, identical to machine precision**; the pipeline drops 122 s to 96 s.

## Fixes

- The page drew its chart from one model fit and its headline from another --
  first preferences up to 0.54 points from the fit the headline was built on,
  so a reader adding them up could not reproduce the result. One fit now feeds
  the chart, the first preferences and the headline.
- `overrides` passed through the new `...` plumbing raised an argument-matching
  error that `tryCatch` swallowed into a `NULL`, which the backtest recorded as
  "too few polls" -- a bug removing election-horizon pairs with a reassuring
  reason attached.
- `house_effects$sd` was silently dropped rather than set to `NA` when the
  variance solve was skipped; `data.table` removes a column assigned `NULL`.
- `scale_breaches()` returned `NA` on a band-less fit, so its caller's length
  check did not short-circuit and the validity guard was silently disabled.
- `tune_prior()` accepted a parameter name belonging to a different function,
  which would have tuned the wrong quantity and reported a confident verdict
  about an unintended experiment.

# auspol 0.3.0

The forecast's assumptions are now estimated from the record rather than taken
as given.

## Preference flows are estimated, not assumed

- `estimate_flow()` / `estimate_flows_for()` / `is_observed_election()` —
  where a minor party's preferences go is the largest lever on a two-party
  figure (at 21% of the vote, one point of flow moves it 0.21), and it was a
  constant read from a hand-maintained file. It is now the mean of the party's
  five most recent observed elections, pooled across regions, and it moves as
  elections are held.
- **The estimator was chosen by strict temporal backtest**, every election
  predicted using only elections held strictly earlier, across 103 elections.
  Eleven candidates. A linear trend — the obvious choice, and the one this was
  first built around — came sixth (MAE 5.282 against 4.815). Leave-one-out had
  endorsed it, wrongly: it lets a later election inform an earlier prediction. Every recency-weighted
  scheme also lost, and monotonically in the half-life, because exponential
  decay never fully discards a 1998 flow of 54% while behaviour has drifted to
  26%.
- `scripts/backtest_flows.R` re-runs that comparison on every pipeline run and
  fails as check **G3** if the adopted estimator stops winning. The choice is
  itself made from data, so it needs re-testing as new elections land rather
  than being correct once and unexamined after.
- Victoria: One Nation 25.5 → 33.7, Greens 81.9 → 83.5, Others 49.3 → 48.9.
  Labor's published two-party moves 46.8 → 47.8.
- A state-versus-federal difference in One Nation flows was tested and
  rejected: +1.10 points, se 1.90, p = 0.57, and worse out of sample.

## Fixes

- Preference-flow leakage in the historical backtest, arriving through a new
  door: estimation counts elections that have "already happened", which
  defaulted to *today*, so backtesting 2018 used flows informed by 2022 and
  2025. Caught because the fitted mix weight moved when recorded historical
  flows cannot. `as_of` is now pinned to each cycle's start.
- data.table NSE shadowing, for the third time here: a filter written
  `flows[flows$party == party, ]` binds the bare name to the column, matches
  every row, and hands every party the pooled mean of all 202 estimates.

# auspol 0.2.1

## Publishing

- The page now names a recent change of government leader, the date, and how
  many polls have been taken since — computed from the data, so it cannot go
  stale, and shown only while the change is recent enough to be
  under-observed. Victoria changed premier on 2026-07-28, four months out,
  and the forecast had three polls covering it while saying nothing about
  that. The model has no leader term by measurement, not oversight: one
  tested as a fundamentals predictor across 56 elections came back at
  p = 0.52.
- `tools/check-page.js` runs the published page's own JavaScript against a
  stub DOM and fails the build if any block did not draw, reported as check
  `B1`. The page had no test at all, having once shipped with three of four
  charts silently missing; the per-block guards added afterwards stopped one
  failure cascading and thereby made a single missing chart quieter still.
  Validated against a page corrupted into the exact shape that caused the
  original incident.

## Running it

- The forecast refreshes daily on a schedule and deliberately does not
  publish: it runs, checks, reports the numbers and every pre-registered
  check, and uploads the page for a human to look at.

# auspol 0.2.0

The forecast is published, the pipeline runs in one command, and both are
checked on every push.

## Publishing

- `scripts/build_page.R` + `scripts/page-template.html` produce a
  self-contained `output/victoria-2026.html`: no external requests, so it
  renders offline and under a strict content-security policy. It leads with
  the pendulum and publishes the calibration record, the four rejected
  improvements, the pollster scorecard and five caveats alongside the
  headline numbers.

## Running it

- `scripts/run_all.R` runs every stage in the one order that works, each in
  its own R process, echoing every pre-registered check and stopping on the
  first failure. `--quick` skips the two slowest cycles; `--stale-ok`
  proceeds on old data. About five minutes.
- `check_poll_freshness()` / `poll_data_age()` — every poll comes from a
  third party's hand-maintained CSVs, and nothing previously noticed if that
  clone stopped being updated. Warns past 21 days, stops past 60, and
  distinguishes "our copy is old" from "no new polls published" using the
  source file's own modification time.

## Checking it

- CI runs `R CMD check` (`--as-cran`, warnings are errors) and the tests on
  every push, with a floor on assertions executed so an all-skipped run
  cannot pass silently.
- `ARCHITECTURE.md` records the load-bearing decisions and the five hazard
  classes that have bitten this codebase.

## Fixes

- The page shipped with three of four charts silently not drawing: jsonlite
  serialises a data.table as an array of row objects and the template read
  them as column arrays, so one throw took out the rest. Drawing blocks are
  now isolated and a failed one says so visibly.
- A missing projection would have rendered a fabricated "0% chance of a Labor
  majority", because JavaScript coerces `null` to `0` in arithmetic. Missing
  values now render as an em dash, and the build asserts finiteness first.
- A region whose poll dates fail to parse was silently exempt from the
  stale-data gate, since `which()` drops `NA` rather than matching it.
- `run_all.R` dropped every stage `warning()` — the mechanism this package
  uses for "a human should look".
- `skip_if_no_anchor()` rebuilt a path by hand instead of resolving through
  `anchor_data_path()`, so a CI dry-run reported green while checking a
  different directory.

# auspol 0.1.0

First release with a complete forecast pipeline: **polls → trend → projection
→ seats**, with prediction intervals validated as calibrated. Live target is
Victoria, 28 November 2026.

## Model

- `fit_trend()` — Jackman-style latent voting intention: daily random walk
  plus pollster house effects. All-Gaussian, so the posterior is exact via one
  sparse solve; seconds per cycle, no MCMC.
- Hyperparameters estimated rather than assumed. `estimate_trend_sigmas()`
  maximises the exact log marginal likelihood; `estimate_cycle_sigmas()`
  re-estimates per cycle, shrunk toward the pooled value, because a party's
  volatility belongs to the cycle and not to its whole history.
- Vote shares modelled on a **logit or points scale, chosen per party** by
  comparable log evidence. The transform's Jacobian is included, without which
  the two are densities in different units and not comparable at all.
- `estimate_firm_factors()` — per-pollster noise weighting.
- `unfold_others()` / `fit_cycle_unfolded()` — corrects polls that fold a
  party (typically One Nation) into the "Others" line, detected arithmetically
  and imputed only where that party was actually measured.
- `fit_trend(nu = )` — optional Student-t observation noise by iteratively
  reweighted least squares. Off by default; see below.

## Forecast

- `fit_fundamentals()` — expected result from history alone (previous result,
  long-run average, incumbency, years in office, federal alignment) by ridge
  regression, penalty chosen leave-one-election-out. Two-party MAE 3.05
  against 4.93 for "assume the last result".
- `project_result()` — mixes trend and fundamentals by days-to-election. The
  trend at each horizon is refitted on only the polls available then.
- `simulate_seats()` — statewide draw, regional block effect, per-seat
  residual.
- `pollster_scorecard()` — per-pollster lean, noise against the binomial
  sampling floor, and final-poll accuracy.

## Measured negative results

Four principled additions were built, tested out of sample, and are documented
in `docs/NEXT-STEPS.md` so they are not rebuilt:

- Fat-tailed poll noise: MAE 2.791 against 2.779. Not enabled.
- Asymmetric error distribution: excess kurtosis −0.23, not warranted.
- Per-horizon bias correction: worse at all five horizons. **Removed.**
- Regional swing structure: real, but worth +5% on seat-count spread.

## Notes

- Every stage carries pre-registered checks that halt the fit scripts. They
  caught the majority of real bugs in this release, all of which produced
  plausible output rather than an error.
- Reviewed before release; findings fixed in `8be7750`, including a
  preference-flow leak in the historical backtest.
- `R CMD check` clean with zero notes; 263 tests.
