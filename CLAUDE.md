# auspol: working notes

A forecast of Australian elections. Live target: Victoria, 28 November 2026.
Architecture in `ARCHITECTURE.md`, work queue in `docs/NEXT-STEPS.md`, and
every hard-coded number in `docs/CONSTANTS.md`. Incident stories and numbers
behind several rules below: `docs/reference/claude-md-incident-detail.md`.

## Before every push to a branch with an open PR (and before opening one), run this

```
powershell.exe -Command 'Rscript "scripts/check_like_ci.R"'
```

This is not the test suite. CI runs the tests with **no anchor data** and
`R CMD check --as-cran` with **warnings as errors**. Every developer machine has
a populated `external/aus-polling-analyser/` clone, so `devtools::test()`
passing locally proves neither. Two PRs opened red for want of this (a hidden
dependency on the anchor clone; an `.Rd` documenting a default the code had
moved), and three CI failures were `.Rd` files stale against a changed
signature, the third from `--tests-only` on a push to a branch whose PR was
already open. The rule is about the push, not about the PR being opened.

- The slow half (`R CMD check --no-tests`) skips itself when every file the
  package build includes is byte-identical to the last clean check
  (`output/.check-like-ci-last-clean.txt`). `--force-check` runs it anyway;
  `--with-check-tests` also runs the tests inside the check, as CI does.
- `--tests-only` skips the slow half while iterating; never use it before a push
  to a branch with an open PR.
- Changing an exported function's signature: run `devtools::document()` in the
  same commit (a stale `.Rd` is a WARNING, which CI treats as an error).

## Every request from Pete goes in `docs/PETE-ASKED-FOR.md`

Read that file at the start of any session. It is the register of what he asked
for and whether it is in the model. A request leaves the register when it
SHIPS, or when he has been told in a message (not a commit, not a plan file)
that it is not happening and why. "In a plan" is not shipped. "Built but flagged
off" is not shipped.

Why (2026-09-11): three requests were never delivered, one being demographics
as model features, asked for with *"if you leave any vars out let me know dont
just silently do it"*. It was left out silently. The failure is never a refusal;
it is judging something unready, folding that into a plan, and never saying
plainly "I am not doing what you asked, and here is why".

## A negative result is only reportable from the strongest version you can build

Before saying a model, feature or design "doesn't work", state what you gave it
against what was available. A subset is not a result, it is a to-do. (On
2026-09-11 "we cannot predict who surges" used 7 of the 25 features the primary
model already had; with all of them AUC went 0.751 to 0.936. Pete had to ask
four times.) Building the full version costs minutes; a wrong negative gets
written into a plan and closes a line of work.

1. When Pete says "fit an xgboost on it", fit it (`xgb.cv`, early stopping),
   report it beside the alternative, and let the measurement decide. Do not
   argue from `n`.
2. Name the feature count in the result: "AUC 0.75 using 7 of the 25 features".
3. If the convenient input is a summary file, go back to the source
   (`output/xgb-primary-v6-features.csv` exists so that excuse is gone).
4. A refusal needs the same evidence bar as a ship.

Same root, one level up: **ask what the system already has.**
`fit_xgb_primary_v6.R` was found feeding the party's ACTUAL statewide share at
the election being predicted, and was read as "the harness's design". The
pipeline already predicts that quantity (`state_mean` in `fit_seats_full.R`,
stage one; `AUSPOL_LEVEL_MODE`, default `"pred"`, now controls it). Before
accepting a limitation: grep for what computes the quantity across `R/` and
`scripts/`, re-read `ARCHITECTURE.md`, and treat "deliberate design" as a claim
needing a source. A code comment is evidence someone coded it that way, never
that Pete chose it; say which of the three it is.

## The rule this codebase keeps relearning

**Prove a check fails on a deliberately broken input before trusting it to
pass.** None of the real bugs here announced themselves; each produced plausible
output while something quietly did not run, match or apply. Worked examples:
"Recurring hazards" in `ARCHITECTURE.md`. Traps that have bitten:

- **data.table NSE**: a function argument or local sharing a name with a column,
  used bare inside `dt[...]`, binds to the column (eleven times so far; e.g.
  `raw[raw$election == election]` became always-TRUE). data.table scopes the
  columns into the WHOLE `i` expression. Never use a bare column-name symbol
  inside `[`, even with `$` on one side: copy the argument to a differently
  named local and compute masks outside the brackets. Also `party[party$seat ==
  seat, ]` fails when `party` is both table and column, and a column named `key`
  collides with `data.table()`'s `key=`. Cases: the incident-detail file.
- **Absence of evidence read as certainty**: a lookup row's `0%` for a
  destination that never co-occurred, renormalised over whoever is left, gives
  them the entire transfer (One Nation won Richmond that way). Smooth toward
  uniform; a zero from a sparse table is not a measurement.
- **A size floor is not a completeness check**: a truncated download of exactly
  65536 bytes passed a `> 2000` guard, parsed to zero rows and dropped a seat.
  Check for the closing tag, not the length.
- **`[[` on a missing name in an atomic vector THROWS**, so an `is.null()` guard
  beside it never fires. Use single brackets and test for `NA`.
- **Removing by name removes every duplicate**: `v[setdiff(names(v), x)]` drops
  all entries called `x` (15 of 100 votes vanished unreported). Validate unique
  names at the boundary.
- **Leakage**: a backtest may use only what was knowable before the election
  being predicted: flows, hyperparameters, `as_of` dates. Six instances so far.
  **Leave-one-out is NOT time-forward**: it still trains on every LATER
  election. A "results" file is an outcome even when the column is called
  `swing` (`state_poll_dev` subtracted the ACTUAL national swing and shipped for
  two weeks carrying each federal election's national polling error). Check
  what every subtracted reference IS.
- **Guards that cannot fail**: `all()` over an empty set is `TRUE`, `which()`
  drops `NA`, `NA <= 0` is `NA`, `data.table` silently drops a column assigned
  `NULL`, and a check with an `| is.na(x)` escape passes on exactly the input it
  exists to catch.
- **`load_seats(Y)$incumbent` is who holds the seat NOW, not who won election
  Y-1, and its party labels are not ours.** By-elections contaminate it (Bega,
  Kiama, Pittwater), and the anchor files the Shooters, Fishers and Farmers as
  `IND` where we map them to `OTH_RIGHT`. For "who won last time" use declared
  results. One source of truth: party classification comes from our own
  `classify_party()` over primary vote data, never from someone else's field.
- **An experiment that never ran looks exactly like one with no effect.** Do not
  put a file edit and the runs that depend on it in one backgrounded command: an
  edit died on an `AssertionError` and the runs behind it used the unmodified
  script, giving byte-identical output read as "this input does not matter".
  Every diagnostic must print what it applied, and that is read before the result.
- **Grepping for check codes**: patterns anchored on an adjacent quote miss
  `cat(sprintf("\nG3 ...`. The registry is a table in `ARCHITECTURE.md`.
- **A column constant within a subgroup is a label for that subgroup, and a tree
  will use it.** Filler values (`state_elec_gap = 999` on non-federal rows, 2026-09-12)
  moved 96% of non-federal predictions by up to 5.87 points. If a feature exists
  for only part of the corpus, fit that part separately or do not add it.
- **A percentile of a mostly-tied variable reports "is this the mode?"**
  `jump` is 51-81% exactly zero, so noise ranked above the 81st percentile.
  Before percentile-ranking anything print percent exactly zero, distinct
  values, and the largest tied block. Now ranked among non-zero values only
  (`R/salience_surge.R`, `AUSPOL_SALIENCE_PCTILE_NZ`;
  `docs/reviews/salience-percentile-fix-2026-09-12.md`).

## Before saying we don't have data, READ `docs/DATA-REGISTRY.md` and `docs/DATA-DICTIONARY.md`

Both are generated from disk (`scripts/build_data_registry.R`,
`scripts/build_data_dictionary.R`); rerun the script, never hand-edit. The
registry answers "do we have this file" (every election, raw commission
download, the candidate corpus, known gaps, with file sizes so a zero-byte file
cannot pass). The dictionary answers "do we have this field" and has a "Columns
we download and DROP" section. The second question keeps going wrong: the file
is in the registry, so it says yes, and the field is gone anyway.

- **Never aggregate a source down to the columns you need today.** Write every
  column through and select later. The same holds for anything scraped: store
  the raw response, not the summary. (Google Trends, 2026-08-26: only an 8-week
  mean was cached, then the campaign rise turned out to be the statistic that
  mattered, and by then Google had throttled us out. Cache the series, derive
  the statistic.)
- Data was declared missing three times on 2026-08-25 while on disk (booth
  results and boundaries in `external/reference/`; candidate-level federal first
  preferences in `external/reference/aec/`; the AEC `Swing` column in that same
  file). "We don't have X" gets written into a plan and reasoned from.
- Check the registry first, then the filesystem, then conclude (`ls` on one
  directory is not a search). Regenerate the registry in the same commit
  whenever you fetch or build data.
- Candidate NAMES live only in `output/candidacies.csv`
  (`scripts/build_candidacies.R`); every per-seat results file carries
  `seat, party, votes` only.

## Fit constants with SHRINKAGE, never a hard `min_n` cliff

Pete's rule, 2026-09-09: *"Can't we always just build shrinkage into our
regressions so we never overfit? I'd rather have someone there if there's some
signal than have just one flat figure."*

A threshold that discards a cell below `min_n` and trusts it fully above is
indefensible (n=41 believed outright, n=39 ignored). Partial-pool instead:

```
w      = tau^2 / (tau^2 + se_i^2)      # tau^2 = between-cell variance
shrunk = mu + w * (est_i - mu)
```

`AUSPOL_CONSERVE_SHRINK_K` (n/(n+3)) is a shipped example. The main reason is
that shrinkage makes a weak signal safe to INCLUDE rather than refuse: a term
with three clusters shrinks back to the prior and costs nearly nothing (a
surge-conditioned slope had been abandoned on 3 events for want of power). It
also stops a false binary between a well-measured single observation and a noisy
pooled fit (SA One Nation concentration 0.346 vs corpus 0.474: pooled 0.365;
`docs/reviews/onp-concentration-validated-2026-09-09.md`).

**Limits**: it trades variance for bias, assumes exchangeable cells, and its
weight is itself estimated, unstable with few groups. When the BETWEEN-group
variance is barely estimable it will UNDER-separate groups that genuinely differ
(losing defectors vs sitting members, n=12, Wilcoxon p = 0.408, is absence of
evidence). The corrective for a suspicious shrinkage result is an OUTCOME check
(does the shrunk value predict better on the target cells?), not a bigger
significance test. See `docs/plans/prereg-defector-pooling-2026-09-09.md`.

## Constants and pre-registration

Every constant is inventoried in `docs/CONSTANTS.md` with whether it can come
from data; a constant missing from that file is a bug in that file. Full
pre-registration rules and the incidents behind them:
[`docs/PRE-REGISTRATION-RULES.md`](docs/PRE-REGISTRATION-RULES.md). Read it
before writing a criterion. Headlines:

- Commit the grid, criterion and decision rule **before running**.
- Name what would make an apparent win unacceptable, in advance.
- **Scope the metric to the change**: a targeted fix validates on its named
  targets (primary); election-wide is the do-no-harm guard. Reversed, a fix
  affecting `k` of `n` seats needs `n/k` times the effect to clear an aggregate bar.
- **Metric order for seat probabilities: log loss, then Brier, then reliability
  by band.** Calibration slope is reported, never decisive (it missed a change
  that cut log loss 29%).
- Size the primary metric's own noise (MDE) against the expected effect first;
  one with MDE above any plausible effect can only refuse.
- Dry-run every criterion on two or three cases whose answer you know.
- Write every tolerance in standard errors, clustered on the actual independent unit.
- An unavoidable amendment is a visible addition with the original clause left
  unedited.

## A fix to one harness is a fix to ALL of them

There are six candidate-seat backtest harnesses (`backtest_candidate_fed.R`,
`_vic.R`, `_nsw.R`, `_sa.R`, `_wa.R`, `_qld.R`). They share a structure but not
a file. **Any improvement, parameter or bug fix applied to one must be applied
to all six and measured on all six in the same session**, not "noted for later".
A harness missing a parameter produces numbers that look like findings and get
written up (2026-08-21: `shrink` missing from the SA harness meant four days of
SA calibration figures described a model we do not publish; 2026-08-25: flow
fixes went into SA only).

1. `grep` the other five for the thing you add; absent there means part of this change.
2. Run all six and report the metric before and after for each.
3. If a fix cannot apply somewhere, say why in the commit; a silent gap reads
   as an oversight.

`docs/MODEL-REGISTRY.md` (generated by `scripts/build_model_registry.R`, never
hand-edited; regenerate before trusting a parity claim) lists every published
switch and whether each harness and the published script honours it. Two
reading traps: columns run `fit_seats` (published) **first**, then `fed | nsw |
qld | sa | vic | wa`; and a row of `NO`s can be correct wiring, so check the last
column (the `R/` files that read the switch). It parses code, so comments don't
count as reads, but it cannot see a hardcoded constant beside a read.

Harness facts that change how a number reads (more in the incident-detail file):

- `_fed.R` is the largest (7 pairs, 1,036 seat-elections vs WA's 361): prefer
  federal first, WA second, when a criterion must resolve anything.
- "Measured on NSW/QLD" means one pair: `AUSPOL_NSW_PAIR` (2019 or 2023, default
  2023), `AUSPOL_QLD_PAIR` (2020 or 2024, default 2024). Both need running.
  `_vic.R` runs its three pairs in one go.
- WA scores 2005 to 2008 on only 67% of seats (redistribution renames them) and
  `wa2001` falls back to pooled flows; coverage is printed per pair, and a pair
  scored on two thirds of its seats is not comparable with one scored on all.
- Every harness carries its own copy of the surge training pair list and they
  differ (Queensland's had `sa2026` renamed `qld2024` and trained without the
  four One Nation winners until 2026-09-07). Diff against
  `scripts/fit_salience_surge_v2.R`, the list with the reasoning attached;
  membership is deliberate.
- **Every log-loss number is clamped at `eps = 1e-6` before the log.** A seat at
  probability exactly zero contributes `-log(eps)`, so moving the floor to 1e-9
  moved vic2014 from 0.4662 to 0.5608 with no model change. Pooled log loss is
  set as much by how many seats sit at the floor as by anything else.
- `scripts/pool_backtests.R` gives the pooled table (22 pairs, 2,050
  seat-elections) from the newest file per pair, with its timestamp and code tag.
  Run it instead of adding up six logs. Queensland scores 0.3350 against AE
  Forecasts' 0.3578.
- Two arms in one command exceed the 10-minute background-task cap. Run one arm
  per launch (`AUSPOL_FED_PAIRS` takes federal a pair at a time); a killed run
  loses every arm behind it. A sweep is minutes now (`src/seat_sim_core.cpp`),
  so exploratory arms run at `AUSPOL_N_SIMS=5000`; only the deciding run needs 20,000.

### Screen with `scripts/quick_arm.R` first; the full 20k run is for the SHIPPING decision

```
Rscript scripts/quick_arm.R "AUSPOL_X=1 AUSPOL_Y=0" [--pairs=vic2022,nsw2023|all] [--sims=1000] [--base="AUSPOL_Z=1"]
```

**Iterate on AEF-7, ship on all 22** (Pete, 2026-10-11). With no `--pairs` the
screen runs the seven AEF-7 elections (fed2022, fed2025, nsw2023, qld2024,
sa2026, vic2022, wa2025; 681 of 2,120 seats). The shipping decision needs all 22
(`--pairs=all`), run outside the session. The refusals that mattered came from
outside AEF-7 (wa2013 +0.061, nsw2019 +0.045); the other 15 are the held-out
guard against tuning to seven elections. For statewide-level ideas,
`scripts/screen_level_share.R` (~10 s, all 22) comes first; it can stop an idea,
never clear one.

Do not rerun all six harnesses at 20,000 sims to learn whether a tweak is worth
pursuing. Profiled 2026-10-07: simulation is ~20% of a harness run, the other 80%
is fitting with no hot spot, so fewer sims alone buys little. The screen instead
runs one harness run per ELECTION, caches a baseline shared by every arm, and
runs baseline and arm on the same seed at the same low N (an untouched pair is
byte-identical and scores exactly 0). It works in a scratch directory under
`%TEMP%` and never writes to `output/`. A single pair with a cached baseline
takes about a minute; all 22 about 7 minutes per arm (baseline built once).
Checked against full 20k runs on three verdicts: same sign and size.

**Its limit:** it compares arm to baseline at N sims, not to the 20k snapshot,
and floors winner probabilities at `0.5/N`, so a change that moves only seats
with winner probability under ~1/N is invisible. "WORSE" is a reason to stop;
"within 1 SE" is not a clearance for anything acting in the far tails. Run the
full 20k arm (`AUSPOL_REBUILD_ONLY`, from stage 6) before shipping.

**Baseline reuse after a code edit is OPT-IN (`--reuse`), per harness.** A cached
baseline from older code is adopted for harness h only if h's code is unchanged
or a canary (its latest election re-run at the baseline config) is
byte-identical. Opt-in because a canary can miss an edit that moves only
another election of the same harness (vic2018 canary passed while vic2022 had
changed). `--base-only` refreshes baselines and exits; `--no-reuse` always wins.
The deciding run never reuses.

**The deciding run is a detached local job:** `powershell.exe -File
scripts\deciding_run.ps1 -Arm "AUSPOL_X=1" -Label name [-At 22:30] [-Base ..]
[-Sims 20000] [-Pairs ..]` registers a one-shot Scheduled Task that runs
`quick_arm.R --slots=1 --no-reuse` at full size from a detached worktree
snapshot of HEAD (it refuses uncommitted code; later edits cannot reach it).
Results land in `deciding-runs/<stamp>-<label>/` (gitignored) with one marker:
`DONE`, `FAILED`, `PENDING` (never started: the machine was logged off) or
`RUNNING` (no live pid in `started.txt` means it was killed). Check every
folder's marker next session, not only the newest `DONE`. `-Pairs` defaults to
`all`; `DONE` requires the scored election count to equal the one asked for.
Never touches `output/`.

**A full rebuild runs the same way, at a quiet hour:** `powershell.exe -File
scripts\scheduled_rebuild.ps1 [-At 02:00] [-MinFreeGB 8] [-Deadline 06:00]
[-From 1] [-Now]` waits for free memory, then runs `rebuild_forecasts.sh` IN
THIS CHECKOUT (it must write the real `output/`), refusing uncommitted code. It
never publishes (stage 9 stays a deliberate step); past its deadline it writes
FAILED "missed its window". Markers in `deciding-runs/<stamp>-rebuild/`.

## The seat model is the candidate model. There is no second seat model.

`fit_seats_full.R` / `simulate_seat_contests()` is the forecast. The two-party
path (`simulate_seats()` in `R/seats.R`, `fit_seats.R`,
`test_seat_probability_calibration.R`) is **retired**: it cannot elect a minor
party, and South Australia elected four One Nation members in March 2026.

- Never improve, tune, measure or reason about the two-party seat model; a
  finding that only moves it is not a finding.
- Anything it can still do that the candidate model cannot gets PORTED, then the
  two-party version is deleted, not kept as a cross-check.
- Check which model a constant reaches before working on it: `fed_swing` and
  `SEAT_SWING_COEF` live in `simulate_seats()` and `fit_seats_full.R` never
  reads them; `AUSPOL_FLOW_SHIFT` moves `fl$flow_alp`, which only reaches the
  statewide two-party anchoring and leaves published seat output byte-identical.

Pete gave this rule three times in conversation and it drifted three times on
2026-08-20 (a coefficient refit, a seat-type test and an exposure analysis all
built on the retired path).

## The published configuration lives in `scripts/published_flags.R`, and nowhere else

Every `AUSPOL_*` switch and the value the published forecast runs at. Both
`fit_seats_full.R` and the six harnesses (via `scripts/harness_defaults.R`)
apply it to every switch the caller left unset, so a harness run with no
environment measures what ships, and a run that sets anything has to name it.
**When you add a switch to `fit_seats_full.R`, add it to `published_flags.R` in
the same commit.** A `Sys.getenv("AUSPOL_...", default)` anywhere else is
documentation; the registry is the behaviour. (2026-09-06: a day of headline
numbers came from a harness "shipped config" with surge-v2 OFF and the v1
salience ratio ON, the opposite of the forecast; the two lists drifted both ways.)

A switch missing from `CAL_TAG` is NOT a filename-collision bug:
`.arm_fingerprint` hashes every set `AUSPOL_*` variable, so arms differing only
in an un-fingerprinted switch still get different filenames. `CAL_TAG` is for a
human reading the filename. Compute both hashes before claiming otherwise
(asserted wrongly three times on 2026-09-16/17).

## A primary-vote fix must be tested in `base_pred` AND the xgb layer, always

`base_pred` (`dev_slope()`, `R/dev_slope.R`) is the pre-xgb swing baseline every
harness builds first, and it dominates the shipped ensemble's SHAP
decomposition (+16 to +22 points of a row's prediction, against single digits
for most xgb features). An xgb feature layered on an unconditioned baseline is
a small correction fighting a big one: it can pass every test (pooled RMSE, a
placebo-controlled delta, a real p-value) while barely moving the number for the
seat it was built for. `seat_outperf` and the minor-to-minor defector discount
shipped on 2026-09-16 with SHAP near zero (+0.4 vs `base_pred`'s +22.2) because
the discount machinery was wired into the harnesses' xgb-feature calls only,
never their `base_pred` calls. Trace:
`docs/reviews/base-pred-blind-to-tonights-fixes-2026-09-16.md`.

So before calling a fix shipped, check the specific seat(s) it targets end to
end (actual predicted primary vote against actual), and test a proposed fix
edited into `base_pred` AND as an xgb feature, not one or the other.

## Two trend-model paths: know which one you are looking at

`trend_as_at()` (default volatility, equal pollster weights) **is what gets
published**. `fit_vic.R` fits per-cycle volatility and per-pollster noise
factors, and its output is required-but-not-read. The fuller model was measured
and is **not** better: per-cycle volatility 0.2% held-out gain for 33x the
runtime; within-cycle per-pollster noise 0.6% WORSE; pollster track record,
noise from earlier cycles, and both together all refused
(`docs/plans/prereg-statewide-poll-sample-weights-2026-10-09.md`; sample sizes
exist for only 15.5% of statewide polls). Two reviewers have reached opposite
conclusions about which one publishes, so state it when touching either.

## Two XGB-primary override paths: same trap, different mechanism

`R/xgb_primary_override.R` holds two functions that both "override the primary
shares with the XGB challenger":

- **`xgb_primary_override()`** (`AUSPOL_XGB_PRIMARY`): the six backtest harnesses
  only. Substitutes a STATIC cached file
  (`output/xgb-primary-v6-oof-predictions.csv`, written by
  `scripts/fit_xgb_primary_v6.R`), so a later fix to `dev_slope()`,
  `screened_slopes()` or `candidate_returns()` has zero effect on a backtest
  under this flag until the cache is regenerated (the 4-step non-circular
  retrain, `docs/reviews/xgb-primary-circularity-2026-09-13.md`).
- **`xgb_primary_predict_live()`** (`AUSPOL_XGB_PRIMARY_LIVE`): the published
  Victoria forecast only (`fit_seats_full.R`). Sets `base_margin` from THIS
  RUN'S freshly computed `shares`, so a primary-vote fix reaches the published
  number on the next run with no retrain.

A fix can be live in production and invisible to a backtest at
`AUSPOL_XGB_PRIMARY=1`, correctly. (2026-09-18: `AUSPOL_HONOUR_DEPARTED` was
reported as not reaching the published forecast from a backtest alone; wrong.)
Before claiming a fix does or doesn't reach "the published number", grep
`fit_seats_full.R` for which function it calls; `fit_seats_full.R` never calls
`xgb_primary_override()`.
