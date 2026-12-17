# Candidate-level seat simulation --------------------------------------------
#
# [simulate_seats()] applies a statewide two-party swing to each seat's margin.
# That cannot represent a seat won by anyone other than Labor or the Coalition,
# because a two-party margin is the only thing it knows about a seat.
#
# This works from each seat's FIRST PREFERENCES instead and runs the count:
# exclude the lowest, distribute at rates from [build_flow_matrix()], repeat.
# A Green, an independent or One Nation can therefore win, and the model is
# able to be wrong about it rather than silent.
#
# Performance note. 87 seats x 20,000 simulations x roughly four exclusions is
# about seven million transfers, and doing that with named-vector lookups is
# far too slow. Parties are held as integer indices and the survivor set as a
# bitmask, so a cell lookup is one integer key into a preallocated list. This
# matters because a simulation that takes an hour stops being re-run, and a
# model nobody re-runs stops being checked.

#' Simulate every seat from first preferences
#'
#' @param shares Matrix or data.frame, one row per seat, one column per party,
#'   holding each seat's CENTRAL projected first-preference share. Row names
#'   (or a `seat` column) name the seats.
#' @param matrix From [build_flow_matrix()].
#' @param party_sd Named numeric: statewide uncertainty per party, in points.
#'   Applied once per simulation and shared by every seat, so parties move
#'   together across the state as they actually do. Ignored when
#'   `statewide_draws` is supplied.
#' @param statewide_draws Optional `n_sims` x parties matrix of statewide
#'   shares, one row per simulation. Supply this when the statewide
#'   distribution is already known and calibrated — drawing each party
#'   independently here and renormalising destroys the Labor-versus-Coalition
#'   covariance, which measured at **60% of the projection's own two-party
#'   spread** and made the seat range roughly 40% too tight.
#' @param party_draws Optional named list of `n_sims` x `nseat` matrices,
#'   one per party, replacing that party's BASE seat share on each draw.
#'   For a party whose seat shares are allocated rather than measured, the
#'   uncertainty is in WHICH seat gets which share, not in the shares
#'   themselves -- so each row should carry the same multiset of values in
#'   a different order. Adding independent noise to each share instead is
#'   a one-way ratchet for a party that is behind in most seats: upside
#'   crosses the winning threshold, downside costs nothing where it was
#'   already losing. Measured at 71 seats up against 1 down; see
#'   docs/reviews/onp-seat-uncertainty-2026-08-19.md.
#' @param sd_override Optional numeric matrix, the same shape and dimnames as
#'   `shares`, replacing the per-cell deviation sd wherever it is not `NA`.
#'   `NA` means "no opinion, keep `level_sd`". Requires `level_sd`. Exists
#'   because `level_sd` is binomial-shaped and so gives a major on 30% more
#'   uncertainty than a top-percentile insurgent on 13.9%, which is backwards
#'   for the seats this model loses; `salience_sd_matrix()` builds one from the
#'   salience bands. `NULL` is byte-identical to the previous behaviour.
#' @param level_sd Optional `c(a, b)` making the per-seat deviation depend on the
#'   LEVEL of a party's share: `sd = a + b * sqrt(p * (1 - p))`, with `p` the
#'   party's projected share in that seat. `NULL`, the default, keeps the flat
#'   `seat_sd` and is byte-identical to the previous behaviour.
#'
#'   Why it exists: a flat 3.5 points is one number for every level, and
#'   measured over 9,015 seat-party observations across 17 election pairs the
#'   real spread runs 2.3 at 2% to 5.4 at 50%. Flat is therefore too WIDE at the
#'   bottom, giving no-hopers more chance than they have, and too NARROW at the
#'   top, making the leader more certain than they are. Too narrow at high
#'   shares is overconfidence about who wins, which is what federal calibration
#'   slopes of 0.18-0.38 look like.
#'
#'   The fitted seat-level form is `1.10 + 8.67 * sqrt(p(1-p))`. That is the
#'   TOTAL residual (`1.68 + 7.85 * sqrt(p(1-p))`) with the statewide component
#'   removed in variance, because `party_sd` is added separately here and
#'   feeding the total in would count it twice.
#'
#'   It is much flatter than binomial -- `sqrt(p(1-p))` alone would predict 9.8
#'   at 50% against 6.4 observed -- because a seat's vote is not a random sample.
#'
#'   Not adopted by default: see `docs/plans/prereg-level-dependent-variance.md`.
#' @param seat_sd Per-seat idiosyncratic deviation, in points. A single number
#'   applies to every party; a named vector gives each party its own, which
#'   matters when one party's seat share is ALLOCATED rather than measured. One
#'   Nation polled 0.22% in Victoria in 2022, so its seat shares are constructed
#'   by ordering on Greens share and quantile-mapping onto South Australia --
#'   an estimate with a measured RMSE of 5.0 points against SA's actual result,
#'   against 3.5 for a party projected from its own prior seat vote. Giving both
#'   the same figure claims the constructed number is as reliable as the
#'   measured one. See docs/plans/prereg-onp-seat-uncertainty.md.
#' @param n_sims Number of simulations.
#' @param shrink Probability that a simulated seat is decided by a coin toss
#'   between its final two rather than by the count. Zero reproduces the
#'   previous behaviour exactly. May be a single number applied to every seat,
#'   or ONE VALUE PER SEAT -- either in seat order, or named by seat, in which
#'   case it is matched by name and a missing seat is an error rather than a
#'   silent recycle.
#'
#'   PREFER THE PER-SEAT FORM. A scalar caps every seat at `1 - shrink/2`:
#'   at 0.10 the highest probability the model can emit is 0.9598, and on the
#'   federal corpus no seat sits above 0.99 where the unshrunk model had 529.
#'   The risk that cap absorbs is not spread evenly. Eight of the nine federal
#'   misses above `pred_p` 0.9999 were a non-major taking a seat called safe for
#'   a major, and the measured non-major win rate runs from 0.0% where the best
#'   non-major polled under 5% last time to 77.8% where it polled over 30%. So a
#'   flat rate charges 672 low-risk seats for a risk carried by a few dozen.
#'   See `scripts/fit_insurgency_risk.R`.
#'
#'   THIS IS A CALIBRATION FIX, NOT A MODELLING FLOURISH. Scored on 1,187 seats
#'   across 10 elections, this model's calibration slope was below 1 in nine of
#'   them: a seat it called at 95% won about 70% of the time. A shrink of 0.10,
#'   fitted leave-one-election-out and identical in all ten folds, cuts the
#'   held-out log score by more than a post-hoc temperature on the output does
#'   (+3.36 SE), and unlike a temperature it applies PER DRAW -- so the
#'   seat-count histogram and the per-seat probabilities stay consistent with
#'   each other, which was the condition blocking the temperature from shipping.
#'
#'   It works mainly by putting a floor under catastrophic misses. A seat given
#'   a near-zero probability that is then won costs log(0.05) rather than
#'   log(0.016), and the log score is dominated by exactly those seats.
#'   See docs/reviews/calibration-2026-08-21.md.
#' @param party_cor Optional correlation matrix between parties' statewide
#'   deviations, with parties as dimnames and a unit diagonal. NULL draws them
#'   independently, which is what this did before and is not defensible: a
#'   simulation where one party runs hot has to take those votes from someone.
#'   Estimated across ten election pairs by
#'   `scripts/estimate_statewide_cov.R`. Scale still comes from `party_sd`.
#' @param smooth Passed to the transfer step; see [distribute_preferences()].
#' @param shrink_k EXPERIMENTAL, default 0 (disabled, exact previous
#'   behaviour). When > 0, replaces the flat `smooth` weight on a MATCHED
#'   conditional cell with `shrink_k / (n + shrink_k)`, where `n` is that
#'   cell's own event count from `build_flow_matrix()`'s `coverage` table --
#'   a well-measured cell (hundreds of events) is barely smoothed toward
#'   uniform; a thin one (a handful of events) is smoothed close to the old
#'   fixed weight or harder. Scoped deliberately to conditional cells only:
#'   the POOLED fallback path (`fallback_smooth`, above) is a different,
#'   already-flagged-dangerous question (a pooled rate is not a measurement
#'   of THIS contest at all) and is untouched by this parameter.
#'   Forces `engine = "r"` when > 0 -- the compiled core does not implement
#'   per-cell shrinkage, and silently ignoring the parameter under
#'   `engine = "cpp"` would be an experiment that never ran. **Tested across
#'   all 22 backtest pairs and REFUSED** -- every tested k made pooled seat
#'   log loss worse (0.339 baseline vs. 0.340-0.354). Kept as an inert,
#'   off-by-default scaffold for a narrower future attempt, not an untried
#'   idea -- see `docs/reviews/flow-cell-shrinkage-REFUSED-2026-09-10.md`
#'   for the result and `docs/plans/prereg-flow-cell-shrinkage-2026-09-10.md`
#'   for the original pre-registration.
#' @param conditional_override EXPERIMENTAL, default `NULL` (disabled, exact
#'   previous behaviour). A list, one entry per seat (matched to `seat_names`
#'   by name if named, else by position), each `NULL` (this seat uses the
#'   shared `matrix$conditional` table unchanged) or a named list of named
#'   numeric vectors in `matrix$conditional`'s own shape (keyed
#'   `"FROM|A+B+C"`), consulted BEFORE the shared table at each exclusion
#'   round for that seat only. Built for a genuinely per-seat flow-rate
#'   model (`R/xgb_flow_override.R`, `docs/plans/prereg-xgb-flows-v1-2026-09-10.md`)
#'   -- the shared `matrix$conditional` table has no seat dimension at all,
#'   so a model whose prediction depends on a SEAT's own primary shares had
#'   no way to reach the simulation without this. Implemented in BOTH engines
#'   (the compiled core takes it as a sparse seat/key/row triple), so unlike
#'   `shrink_k` it does not force `engine = "r"`.
#' @param fallback_smooth Extra blend toward uniform applied ONLY when an
#'   exclusion has no conditional cell and falls back to the pooled rate. The
#'   effective smoothing becomes `max(smooth, fallback_smooth)`.
#'
#'   A pooled rate is not a measurement of the contest in front of it, and
#'   renormalising it across the survivors treats it as one. Measured on South
#'   Australia 2026: the matrix built from federal 2025 has **no cell at all**
#'   for `ALP|LNP+ONP`, `LNP|ALP+ONP` or `GRN|LNP+ONP` -- the exact contests a
#'   One Nation surge produces -- and the pooled Labor rate sends 59.9% to
#'   independents. In a seat with no independent that mass is redistributed
#'   over whoever remains, leaving One Nation on 2.9% of Labor preferences
#'   where the election itself gave 22.1%, and 4.5% of Coalition preferences
#'   where it gave 54.0%.
#'
#'   Zero reproduces the previous behaviour exactly.
#'   See `docs/reviews/flow-matrix-is-the-defect-2026-08-25.md`.
#' @param conditional_override_sd Optional per-seat, per-key standard
#'   deviation to pair with `conditional_override`, same shape (a list by
#'   seat, each a named list keyed `"FROM|A+B+C"`), in percentage points.
#'   Where supplied and positive it REPLACES `flow_sd` for that transfer, so
#'   each flow carries its own measured uncertainty instead of one global
#'   number.
#'
#'   Built by [xgb_flow_conditional_override_for()] under
#'   `AUSPOL_FLOW_CELL_SD=1` from `scripts/fit_flow_drift.R`, which measures
#'   how far a flow actually moves between elections: a mean 7.6 points over
#'   3,711 repeat sightings of the same cell, ranging 2.7 to 17.5 depending
#'   on how many events back the rate, how many survivors are in the contest
#'   and how stale it is. A single global `flow_sd` cannot express that
#'   range, which is why a blanket `flow_sd = 15` made federal log loss
#'   worse (0.2543 -> 0.2607) while the fitted per-cell version did not.
#'
#'   `NULL` (the default) reproduces the previous behaviour exactly.
#' @param flow_sd Per-draw standard deviation, in percentage points, applied to
#'   each transfer proportion before it is used.
#'
#'   Flows are a FORECAST quantity that this model has always treated as known:
#'   one fixed matrix applied identically in every draw, so a wrong rate yields
#'   the same wrong answer `n_sims` times and the simulation has no way to be
#'   uncertain about it. That is a direct contributor to over-confidence -- a
#'   seat can be called at 0.95 on a preference assumption carrying no error
#'   bars. The one-step-ahead error of "mean of the last five" was measured at
#'   **sd 3.65 points** over 19 observations.
#'
#'   Zero reproduces the previous behaviour exactly.
#' @param fallback_flow_sd Extra `flow_sd`, applied ONLY when an exclusion has
#'   no conditional cell and falls back to the pooled/pairwise rate (same
#'   condition `fallback_smooth` uses). The effective noise becomes
#'   `max(flow_sd_by[from], fallback_flow_sd)` for that transfer only.
#'
#'   Built to be the surgical version of a blanket `flow_sd` -- a blanket
#'   `flow_sd=15-20` moves Mirani and South Brisbane (both decided by a flow
#'   cell with 0-1 real observations) the right direction, but perturbs every
#'   well-measured exact-cell transfer too and that costs more than it gains
#'   (federal pooled log loss 0.2543 -> 0.2607 at `flow_sd=15`).
#'
#'   **Tested 2026-09-16 and it DOES NOT WORK as hoped.** Confining the noise
#'   to just the final, sparse exclusion round barely moves either target seat
#'   (Mirani's LNP win probability 0.0956 -> 0.089 at `fallback_flow_sd=80`,
#'   effectively flat) while STILL costing pooled log loss on qld2024 (0.3089
#'   -> 0.3110). The uncertainty that actually helped Mirani when applied
#'   blanket evidently comes from the EARLIER exclusion rounds too -- cells
#'   with a real conditional match, which still drift election to election
#'   (this file's own `flow_sd` docstring: One Nation's rate to the Coalition
#'   measured at 47.4/60.4/47.6/61.6 across four elections, a MEASURED cell,
#'   not a fallback one). "Fallback vs measured" is not the axis this needs.
#'   Kept as tested, working, documented infrastructure -- default 0 changes
#'   nothing -- but it is not the fix. See
#'   `docs/reviews/flow-uncertainty-fallback-only-2026-09-16.md`.
#'
#'   Zero reproduces the previous behaviour exactly.
#' @param exhaust Percent (0-100) of an excluded party's votes that carry no
#'   further preference and are dropped from the count rather than
#'   redistributed, under optional preferential voting. Length 1 (same rate
#'   for every party), or a named vector by party class with an unnamed
#'   element as the default for any class not listed. Both engines apply it
#'   (`src/seat_sim_core.cpp` since 7 Nov 2026, byte-identical to the R loop).
#'   Zero (the default) reproduces the previous behaviour exactly. Real for
#'   NSW (and Queensland before 2016): fitted from the anchor's own
#'   preference-estimates.csv, e.g. nsw2023 GRN 39.7%, ONP 71.1%, OTH 61.2% --
#'   see [distribute_preferences()]'s own docs for the full rates and why
#'   this matters (40-71% of minor-party preferences there carry no major-
#'   party preference at all, which nothing in this package could previously
#'   represent).
#' @param surge_h Per-draw probability, in `[0, 1]`, that an insurgent
#'   non-major candidate surges in a seat. Length 1 (the same hazard
#'   everywhere), one entry per seat, or a NAMED vector matched by seat name --
#'   in which case every seat must have an entry, for the same reason `shrink`
#'   is matched by name: an unnoticed reordering would give the wrong seat's
#'   hazard to the wrong seat and nothing in the output would show it.
#'
#'   Zero reproduces the previous behaviour exactly.
#'
#'   This is a FAT TAIL, not a wider bell. Symmetric widening of `seat_sd` was
#'   measured across 1.0-2.0 and barely matters, because no plausible Gaussian
#'   flips a seat a major leads by 30 points -- yet that is exactly where the
#'   over-confidence lived. Federal seats called at 99.9% won 95.7%, and eight
#'   of the nine misses above `pred_p` 0.9999 were a non-major taking a seat
#'   called safe for a major.
#' @param surge_mu,surge_sd Mean and standard deviation, in percentage points,
#'   of the `N(surge_mu, surge_sd)` gain drawn for the surging candidate. Length
#'   1 (every seat the same) or one per seat, in seat order.
#'   Everyone else in the seat scales down by a common factor -- not a flat
#'   subtraction, which would drive small parties negative and silently
#'   redistribute their vote -- so the seat still sums to 100.
#'
#'   The count then decides the seat as usual, so a surge that falls short
#'   LOSES. That is why the mechanism is generative rather than an override
#'   like `shrink`, and why it imposes no ceiling. `surge_sd` must be finite
#'   and non-negative.
#' @param surge_parties Character vector naming the share columns eligible to
#'   surge. `NULL` (default) makes every column other than `ALP`, `LNP` and
#'   `NAT` eligible. Any name not among the share columns is an error rather
#'   than a silent no-op.
#' @param surge_from_zero Logical, default `FALSE`. When `TRUE`, a class named
#'   by `surge_party` receives the surge even at zero share in that draw. The
#'   `surge_floor` still gates the DEFAULT rule (whoever is largest), which is
#'   what it was written for.
#' @param keep_fp If `TRUE`, also return `fp_draws`: every draw's primary
#'   shares after noise and surge, before any preference is distributed,
#'   normalised to 100 (an `n_sims` x seat x party array; `NA` where every
#'   party fell to zero). For per-seat ranges on the published page. Draws no
#'   random number, so every other output is identical with it on or off.
#' @param keep_stages If `TRUE` (C++ engine only), also return `stages`: per
#'   seat, each set of candidates still in when the count reaches four and
#'   three, how often (`p`) and the mean vote share of each class at that
#'   moment. Reads only, so every other output is identical with it on or off.
#' @param engine `"auto"` (default), `"cpp"` or `"r"`. The compiled core
#'   (`src/seat_sim_core.cpp`, 2026-09-07) reproduces the R loop byte for byte
#'   -- same random numbers in the same order, sums in long double as R's
#'   `sum()` does -- and is 10-50x faster. `"auto"` uses it whenever it can:
#'   no `party_draws`, and a party count small enough for the dense cell
#'   tables. `"r"` is the reference implementation, kept so the identity can
#'   be re-proven (tests do) and for the two cases the core does not cover.
#' @param surge_party Optional per-seat character vector (named by seat, or
#'   in seat order) naming the class that RECEIVES the surge in that seat when
#'   the hazard fires; `NA` for a seat means the default rule. When given, that
#'   class is eligible regardless of `surge_floor`. Default `NULL` keeps the
#'   old rule everywhere: the largest eligible non-major at that draw, which
#'   in Kooyong 2022 is the Greens and not the independent the hazard was
#'   fitted for (docs/plans/prereg-surge-recipient-2026-09-06.md). A named
#'   class absent from the seat's columns, or at zero share, falls back to the
#'   default rule: a class absent from the columns is counted once in
#'   `surge_recipient_fallback`, a class at zero share in a given draw once
#'   per seat-draw in `surge_recipient_fallback_draws`. The list also returns
#'   `engine`, the engine that actually ran.
#' @param surge_floor Minimum share, in percentage points, a candidate must
#'   already hold in the seat before it can surge there. Stops the mechanism
#'   handing a double-digit gain to a party polling near zero in that seat.
#' @param level_mult Optional NAMED numeric vector giving a per-party multiplier
#'   on `level_sd`'s slope `b`, so a party's width becomes
#'   `a + b * m * sqrt(p * (1 - p))`. Any party absent from the vector takes
#'   `m = 1`, so `NULL` (the default) and a vector of ones are both exactly the
#'   published model. Requires `level_sd`; passing it alone is an error rather
#'   than a silent no-op.
#'
#'   Why it exists: `level_sd` shipped ONE curve for every party, and the review
#'   that adopted it measured that the seats it fixed were not the seats it
#'   widened. On NSW the calibration slope went 0.565 to 0.720 across all seats
#'   but 0.959 to 1.272 EXCLUDING seats an independent won -- the majors were
#'   already almost perfectly calibrated and got widened past 1 anyway. The
#'   miscalibration lives in the non-major seats.
#'
#'   Matched by NAME, and a name that is not a share column is an error. An
#'   unnamed vector could reorder onto the wrong party, and a typo aimed at a
#'   party the seat file does not carry would look exactly like an arm that made
#'   no difference -- which is indistinguishable from an experiment that never
#'   ran. See `docs/plans/prereg-class-specific-variance.md`.
#' @param breakout_p Optional numeric matrix, the same shape (and, where
#'   given, dimnames) as `shares`: per-cell probability in `[0, 1]` that the
#'   class BREAKS OUT in a draw. `NULL` (the default) and a matrix of zeros are
#'   both byte-identical to the previous behaviour: a cell at 0 draws no random
#'   number. Built by [breakout_mix_args()] under `AUSPOL_BREAKOUT_MIX=1`.
#'
#'   In each draw, after the seat noise and before any surge, each cell with
#'   `p > 0` draws `u`; if `u < p` its share is replaced by a draw from
#'   `breakout_q` (percent of the seat's total in that draw) and every other
#'   class is scaled by one common factor, so the seat total is unchanged.
#'   A MIXTURE, not a mean shift: docs/reviews/breakout-risk-design-2026-10-05.md.
#' @param breakout_q Quantiles of the breakout share distribution, in percent,
#'   on an evenly spaced probability grid from 0 to 1 (length at least 2,
#'   non-decreasing, each in `[0, 100)`); a breakout draws a uniform and
#'   interpolates linearly. Required when `breakout_p` has any cell above 0.
#' @param zero_absent Logical. `TRUE` sets a cell whose predicted share is 0 (the class is not standing) back
#'   to 0 after its draw, so it takes no votes; the draw is still made, so every other cell is unchanged.
#'   Defaults to the `AUSPOL_ZERO_ABSENT` switch ([zero_absent_on()]); `FALSE` is the previous behaviour.
#' @param surge_level Logical. `TRUE` reads each fired surge's `N(surge_mu, surge_sd)` draw as the
#'   LEVEL the recipient reaches (percent of the draw's total) rather than an amount added: the
#'   recipient becomes `max(v, L)`, the difference coming from the others pro rata, and a recipient
#'   already at or above `L` is unchanged. The random number is the same one, so every other draw
#'   is identical. Defaults to the `AUSPOL_SURGE_LEVEL` switch ([surge_level_on()]); `FALSE` is the
#'   previous (gain) behaviour, byte for byte. Under `TRUE` the result also carries
#'   `surge_level_raised` and `surge_level_unchanged` (per seat, draws) and prints `SLV1`.
#'   docs/plans/prereg-surge-level-2026-10-25.md.
#' @param error_q Optional classes x quantiles matrix (rows in the order of `shares`'
#'   columns, at least two nondecreasing columns), under `AUSPOL_ERROR_DIST=1` (built by
#'   [error_dist_args()]). Each cell's noise becomes `sd_cell * z`, `z` drawn by one uniform per
#'   cell and linear interpolation between that class's quantiles, instead of `rnorm`. `NULL`
#'   (the default) is the previous behaviour exactly.
#' @param coalition_split Optional list with elements `r`, `sd` and `f`, under
#'   `AUSPOL_COALITION_SPLIT=1` (built by [coalition_split_args()]). `NULL` (the
#'   default) is the previous behaviour exactly. In a seat where a Liberal and a
#'   National both stand, the `LNP` share is ONE combined Coalition vote; this
#'   divides it between two candidates in each draw and counts them separately.
#'   `r`: per seat (named by seat, or in seat order), the predicted centre of the
#'   junior candidate's fraction of the Coalition vote, `NA` for a seat without
#'   both. `sd`: the spread of that fraction (a Beta draw around `r`). `f`: the
#'   fraction of an excluded Coalition candidate's votes that go to the other
#'   Coalition candidate while both are in the count; the rest follows the `LNP`
#'   flow row over the other survivors. A transfer from anyone else that the
#'   flow row sends to `LNP` is divided between the two Coalition candidates in
#'   proportion to their current tallies. A win by either is an `LNP` win.
#'
#'   The fractions are drawn BEFORE the count from a separate random stream
#'   (the caller's stream is saved and restored), and the split seat's count
#'   draws the shrink toss exactly as the one-candidate count would. So at zero
#'   flow noise (`flow_sd`, `fallback_flow_sd` and per-cell sds all 0, the
#'   published setting) every seat WITHOUT a split is byte-identical to the run
#'   without this argument. With flow noise on, the split seat's count takes a
#'   different number of draws and later seats' streams move.
#'   docs/plans/prereg-lib-nat-two-candidates-2026-10-16.md.
#' @param seed Optional RNG seed.
#' @param seat_cluster,cluster_rho Optional SEAT CLUSTER FACTOR (AUSPOL_SEAT_CLUSTER_COR,
#'   [seat_cluster_setup()]). `seat_cluster` is an integer cluster id per seat (in `shares`' row
#'   order, `NA` = no cluster term); `cluster_rho` a named vector over classes in `[0, 1)`, the
#'   share of each cell's variance that is common to its cluster. Each cell's noise becomes
#'   `sd_cell * (sqrt(rho) * z_cluster + sqrt(1 - rho) * z_own)`, one `z_cluster` per (draw,
#'   cluster, class) drawn on a separate stream: every cell's variance is unchanged (exactly, as
#'   the error quantiles have RMS 1), seats in a cluster move together, and seat-count ranges
#'   widen. Needs `level_sd` and no `party_draws`. Both `NULL` (or every rho 0) is the old run,
#'   byte for byte.
#' @param standing_floor Optional scalar in `[0, 1)` (default `0`, off). When
#'   `> 0`, replaces the final-two-only `shrink` coin toss with a draw over all
#'   standing candidates weighted by `sqrt(share + 2)` (zero mass on absent
#'   parties), fixing emergence-seat log-loss without capping safe seats at
#'   `1 - shrink/2`. Byte-identical across R and C++ engines.
#' @param override_smooth Optional scalar in `[0, 1]` or `NULL` (default,
#'   off). When non-`NULL`, overrides `smooth` on per-seat `conditional_override`
#'   hits (e.g., `0` removes `SMOOTH = 0.15` distortion on XGB/HTV/Senate flow
#'   predictions while keeping `smooth` on shared cells and `fallback_smooth` on
#'   fallbacks). Byte-identical across R and C++ engines.
#' @param flow_cor_rho Optional scalar in `[0, 1)` (default `0`, off). Share of
#'   each preference-flow shock variance that is election-wide (`z_elec[from, to]`),
#'   combined with seat-level noise via `sqrt(rho) * z_elec + sqrt(1 - rho) * z_seat`
#'   so marginal shock variance is preserved while multi-seat flow misses move
#'   together across seats. Byte-identical across R and C++ engines.
#' @param sim_copula Logical (default `FALSE`, off). When `TRUE`, combines cluster
#'   and own-seat shocks on the unit-variance Gaussian scale (`Z_tot = Z_clu + Z_own`)
#'   before applying `error_q` via `Q_k(pnorm(Z_tot))`, eliminating CLT tail-dilution
#'   of heavy-tailed empirical error quantiles under `seat_cluster`. Byte-identical
#'   across R and C++ engines.
#' @param seat_party_cor Optional `K x K` positive-definite correlation matrix
#'   named by share columns (default `NULL`, independent parties within seat).
#'   Applies the Cholesky factor to both cluster and seat-own Gaussian latent
#'   draws to reflect zero-sum cross-party vote trade-offs within seats.
#'   Byte-identical across R and C++ engines.
#' @return List: `win_prob` (data.frame, one row per seat and party with a
#'   probability), `totals` (matrix of seats won per party per simulation),
#'   `tcp_winner`, `tcp_runnerup` (n_sims x nseat character matrices naming
#'   the final two survivors in each draw, `NA` for a seat uncontested down to
#'   one party), `tcp_share` (n_sims x nseat, `tcp_winner`'s share of their
#'   two-candidate-preferred total), `fallback_rate` (share of transfers with
#'   no conditional cell), `fp_draws` (`NULL` unless `keep_fp`) and
#'   `breakout_draws` (seat-draws in which a breakout replaced a share).
#'
#'   `tcp_winner` is the COUNT winner, taken before the `shrink` coin toss
#'   below can overrule which party is credited in `wins`/`totals` for that
#'   same draw -- so when `shrink > 0` the two can legitimately disagree.
#'   That is intentional (TCP describes the simulated vote split; `shrink` is
#'   a calibration overlay on the recorded winner, not a property of the
#'   count) but matters to anyone joining TCP data against `wins`.
#' @export
simulate_seat_contests <- function(shares, matrix, party_sd, seat_sd = 3.5,
                                   level_sd = NULL, sd_override = NULL,
                                   n_sims = 2000, smooth = 0.15, seed = NULL,
                                   statewide_draws = NULL,
                                   party_draws = NULL, shrink = 0,
                                   party_cor = NULL, fallback_smooth = 0,
                                   shrink_k = 0,
                                   conditional_override = NULL,
                                   conditional_override_sd = NULL,
                                   flow_sd = 0,
                                   fallback_flow_sd = 0,
                                   exhaust = 0,
                                   level_mult = NULL,
                                   surge_h = 0, surge_mu = 15.6, surge_sd = 6.1,
                                   surge_parties = NULL, surge_floor = 2,
                                   surge_party = NULL, surge_from_zero = FALSE,
                                   engine = c("auto", "cpp", "r"),
                                   keep_fp = FALSE, keep_stages = FALSE,
                                   breakout_p = NULL, breakout_q = NULL,
                                   coalition_split = NULL, error_q = NULL,
                                   zero_absent = zero_absent_on(),
                                   surge_level = surge_level_on(),
                                   seat_cluster = NULL, cluster_rho = NULL,
                                   standing_floor = 0,
                                   override_smooth = NULL,
                                   flow_cor_rho = 0,
                                   sim_copula = FALSE,
                                   seat_party_cor = NULL) {
  engine <- match.arg(engine)
  if (!is.logical(sim_copula) || length(sim_copula) != 1L || is.na(sim_copula)) {
    stop("sim_copula must be TRUE or FALSE; got ", paste(format(sim_copula), collapse = ", "))
  }
  if (!is.numeric(standing_floor) || length(standing_floor) != 1L ||
      !is.finite(standing_floor) || standing_floor < 0 || standing_floor >= 1) {
    stop("standing_floor must be a single finite number in [0, 1); got ",
         paste(format(standing_floor), collapse = ", "))
  }
  if (!is.null(override_smooth)) {
    if (!is.numeric(override_smooth) || length(override_smooth) != 1L ||
        !is.finite(override_smooth) || override_smooth < 0 || override_smooth > 1) {
      stop("override_smooth must be NULL or a single finite number in [0, 1]; got ",
           paste(format(override_smooth), collapse = ", "))
    }
  }
  if (!is.numeric(flow_cor_rho) || length(flow_cor_rho) != 1L ||
      !is.finite(flow_cor_rho) || flow_cor_rho < 0 || flow_cor_rho >= 1) {
    stop("flow_cor_rho must be a single finite number in [0, 1); got ",
         paste(format(flow_cor_rho), collapse = ", "))
  }
  if (!is.logical(surge_level) || length(surge_level) != 1L || is.na(surge_level))
    stop("surge_level must be TRUE or FALSE; got ", paste(format(surge_level), collapse = ", "))
  # SHRINK MAY BE PER-SEAT. A scalar applies the same rate everywhere and caps
  # EVERY seat at 1 - shrink/2 -- 0.9598 at shrink = 0.10, with no seat above
  # 0.99. That absorbs one specific risk (a non-major taking a seat called safe
  # for a major, which is 8 of the 9 federal misses above pred_p 0.9999) by
  # charging it to all 886 seats, including the 672 whose measured risk is under
  # 1.5%. A vector lets each seat carry its own ceiling. Length is checked
  # against the seat count AFTER seat_names is resolved, below.
  if (!is.numeric(shrink) || anyNA(shrink) || !all(is.finite(shrink)) ||
      any(shrink < 0) || any(shrink >= 1)) {
    stop("shrink must be finite and in [0, 1); got ",
         paste(utils::head(shrink, 5), collapse = ", "))
  }
  if (length(shrink) == 0L) stop("shrink must have length >= 1")
  if (!is.finite(fallback_smooth) || fallback_smooth < 0 || fallback_smooth > 1) {
    stop("fallback_smooth must be in [0, 1]; got ", fallback_smooth)
  }
  if (!is.finite(shrink_k) || shrink_k < 0) {
    stop("shrink_k must be finite and >= 0; got ", shrink_k)
  }
  if (shrink_k > 0 && identical(engine, "cpp")) {
    stop("shrink_k > 0 needs engine = \"r\" -- the compiled core has no ",
         "per-cell shrinkage logic, so engine = \"cpp\" would silently ",
         "ignore shrink_k rather than apply it.")
  }
  # FLOW_SD MAY BE PER-SOURCE. A scalar says every excluded party's transfer
  # rate is equally uncertain, which the data contradicts: measured one-step-
  # ahead across federal elections, One Nation's share to the Coalition
  # oscillates 47.4 / 60.4 / 47.6 / 61.6 -- sd about 7 points -- while a stable
  # source barely moves. Charging the stable sources ONP's uncertainty is as
  # wrong as charging ONP the stable ones', and the second is what a scalar
  # does whenever it is tuned on the average. A named vector, keyed by the
  # EXCLUDED party's class, lets each source carry its own measured spread;
  # unnamed classes fall back to the scalar (or to 0 when there is none).
  #
  # This does NOT try to predict the direction of the drift, which is a
  # published how-to-vote-card decision this repo does not hold. It says only
  # that the rate is not known, which is true, and lets log loss stop paying
  # full confidence for a number that swings 14 points between elections.
  if (!is.numeric(flow_sd) || anyNA(flow_sd) || !all(is.finite(flow_sd)) ||
      any(flow_sd < 0)) {
    stop("flow_sd must be finite and non-negative; got ",
         paste(utils::head(flow_sd, 5), collapse = ", "))
  }
  if (length(flow_sd) == 0L) stop("flow_sd must have length >= 1")
  if (length(flow_sd) > 1L && is.null(names(flow_sd)))
    stop("a per-source flow_sd must be a NAMED vector keyed by party class")
  # FALLBACK_FLOW_SD, same shape as fallback_smooth above but for the NOISE
  # term rather than the point estimate. A blanket flow_sd charges every
  # transfer the same uncertainty regardless of how well the rate is
  # measured -- tested 2026-09-16: it moves the two seats it was built for
  # (Mirani, South Brisbane; both fall back past the exact cell) the right
  # way, but it ALSO perturbs well-measured exact-cell transfers everywhere
  # else, and that costs more than it gains -- federal pooled log loss
  # 0.2543 -> 0.2607 at flow_sd=15, worse than the targeted gain. This
  # applies noise ONLY when `!got_cell` (the exact same condition
  # fallback_smooth already uses), scalar only -- a fallback row has no
  # reliable per-source read on which class's transfer it actually is,
  # since it is by definition NOT the measured cell.
  # docs/reviews/flow-uncertainty-fallback-only-2026-09-16.md.
  if (!is.finite(fallback_flow_sd) || fallback_flow_sd < 0) {
    stop("fallback_flow_sd must be finite and >= 0; got ", fallback_flow_sd)
  }
  # SURGE_H MAY BE PER-SEAT, exactly as `shrink` may. `shrink` was made a vector
  # and surge_h was not, so wiring a 150-element salience hazard into it passed
  # a vector to a scalar parameter -- the same fix applied in one place and not
  # its sibling, inside one function.
  if (!is.numeric(surge_h) || anyNA(surge_h) || !all(is.finite(surge_h)) ||
      any(surge_h < 0) || any(surge_h > 1)) {
    stop("surge_h must be finite and in [0, 1]; got ",
         paste(utils::head(surge_h, 5), collapse = ", "))
  }
  if (length(surge_h) == 0L) stop("surge_h must have length >= 1")
  # PER-SEAT SIZE, not one number. The salience band a candidate sits in says
  # what they poll (docs/plans/prereg-salience-expected-primary-2026-09-07.md),
  # so the gain's mean and spread vary by seat exactly as the hazard does.
  # Length 1 recycles, which is every caller before 2026-09-07.
  if (!all(is.finite(surge_mu)) || !all(is.finite(surge_sd)) || any(surge_sd < 0)) {
    stop("surge_mu must be finite and surge_sd finite and non-negative")
  }
  if (!length(surge_mu) %in% c(1L, nrow(shares)) || !length(surge_sd) %in% c(1L, nrow(shares))) {
    stop("surge_mu and surge_sd must be length 1 or one per seat (", nrow(shares),
         "); got ", length(surge_mu), " and ", length(surge_sd))
  }
  if (!is.finite(surge_floor) || surge_floor < 0) {
    stop("surge_floor must be finite and non-negative; got ", surge_floor)
  }
  if (!is.null(seed)) set.seed(seed)
  if (is.data.frame(shares) && "seat" %in% names(shares)) {
    seat_names <- as.character(shares$seat)
    shares <- as.matrix(shares[, setdiff(names(shares), "seat"), drop = FALSE])
  } else {
    seat_names <- rownames(shares)
    shares <- as.matrix(shares)
    if (is.null(seat_names)) seat_names <- paste0("seat", seq_len(nrow(shares)))
  }
  parties <- colnames(shares)
  # Resolve the per-source flow uncertainty ONCE, into a plain vector indexed
  # the same way `parties` is, rather than looking a name up inside the innermost
  # draw loop (n_sims x seats x exclusion rounds). An unnamed element, if the
  # caller supplied one, is the default for any class the vector does not name.
  .fsd_default <- if (is.null(names(flow_sd))) flow_sd[1] else {
    .u <- flow_sd[!nzchar(names(flow_sd))]
    if (length(.u)) .u[1] else 0
  }
  FLOW_SD_BY <- if (length(flow_sd) == 1L && is.null(names(flow_sd)))
    rep(as.numeric(flow_sd), length(parties)) else {
      .v <- unname(flow_sd[parties]); .v[is.na(.v)] <- .fsd_default; as.numeric(.v)
    }
  names(FLOW_SD_BY) <- parties
  # Same resolution pattern as FLOW_SD_BY, for the same reason: a plain
  # vector indexed like `parties`, resolved once rather than looked up by
  # name inside the innermost draw loop. `exhaust` percent (0-100) of the
  # EXCLUDED party's votes are dropped rather than redistributed -- see
  # distribute_preferences()'s own docs for the real NSW rates this exists
  # for. An unnamed scalar (the default, 0) applies to every party.
  .exh_default <- if (is.null(names(exhaust))) exhaust[1] else {
    .u <- exhaust[!nzchar(names(exhaust))]
    if (length(.u)) .u[1] else 0
  }
  # A NAME THAT MATCHES NO PARTY IS AN ERROR, NOT A NO-OP. `exhaust[parties]`
  # silently drops any entry whose name is not a column of `shares`, so a typo
  # or a stale class code (SFF vs OTH_RIGHT, say -- CLAUDE.md records that
  # exact mismatch biting elsewhere) produced an all-default EXHAUST_BY while
  # `has_exhaust` below, which reads the RAW argument, still saw a non-zero
  # number and reported the feature active. The engine guard fired, the run
  # looked right, and not one party actually exhausted.
  if (!is.null(names(exhaust))) {
    .named <- names(exhaust)[nzchar(names(exhaust))]
    .unknown <- setdiff(.named, parties)
    if (length(.unknown))
      stop("exhaust names no party in `shares`: ", paste(.unknown, collapse = ", "),
           " (columns are: ", paste(parties, collapse = ", "), ")")
  }
  EXHAUST_BY <- if (length(exhaust) == 1L && is.null(names(exhaust)))
    rep(as.numeric(exhaust), length(parties)) else {
      .v <- unname(exhaust[parties]); .v[is.na(.v)] <- .exh_default; as.numeric(.v)
    }
  names(EXHAUST_BY) <- parties
  # An explicit NA for a party that IS named is "unknown", not "zero". Letting
  # it fall through to the default made "we have no estimate for the Greens"
  # indistinguishable from "the Greens' ballots never exhaust", which is the
  # absence-of-evidence-as-certainty trap this repo has already paid for.
  if (!is.null(names(exhaust))) {
    .explicit_na <- intersect(names(exhaust)[is.na(exhaust)], parties)
    if (length(.explicit_na))
      stop("exhaust is NA for: ", paste(.explicit_na, collapse = ", "),
           " -- pass a rate or omit the name; NA would silently mean 0")
  }
  if (!all(is.finite(EXHAUST_BY)))
    stop("exhaust resolved to a non-finite rate for: ",
         paste(parties[!is.finite(EXHAUST_BY)], collapse = ", "))
  if (any(EXHAUST_BY < 0) || any(EXHAUST_BY >= 100)) {
    stop("exhaust must be in [0, 100); got ", paste(utils::head(EXHAUST_BY, 5), collapse = ", "))
  }
  if (is.null(parties)) stop("shares must have party names as column names")
  K <- length(parties)

  # Resolve surge_h to one value per seat, by NAME where named -- the same rule
  # and the same reason as `shrink` above: an unnoticed reordering would give
  # the wrong seat's hazard to the wrong seat and nothing in the output would
  # show it.
  .fix_surge <- function(sh, seat_names) {
    # NAMES FIRST: a named length-1 vector is a per-seat vector for one seat,
    # and must hit the missing-seat error below, not broadcast to every seat.
    if (!is.null(names(sh))) {
      miss <- setdiff(seat_names, names(sh))
      if (length(miss))
        stop("surge_h is named but has no entry for ", length(miss), " seat(s): ",
             paste(utils::head(miss, 5), collapse = ", "))
      if (anyDuplicated(names(sh)))
        stop("surge_h has duplicate seat names; cannot match unambiguously")
      return(unname(sh[seat_names]))
    }
    if (length(sh) == 1L) return(rep(unname(sh), length(seat_names)))
    if (length(sh) != length(seat_names))
      stop("surge_h must be length 1, length ", length(seat_names),
           " (one per seat), or a named vector; got ", length(sh))
    unname(sh)
  }

  # Which columns may surge. Named parties are matched BY NAME against the share
  # columns; NULL means "every party that is not a major", which is the shape
  # the federal measurement was made on. A name that is not a share column is an
  # error rather than a silent no-op -- a typo'd "IND " would otherwise turn the
  # whole mechanism off and the run would look like the surge simply did not
  # matter, which is the failure mode CLAUDE.md records for experiments that
  # never ran.
  surge_idx <- if (all(surge_h <= 0)) integer(0) else if (is.null(surge_parties)) {
    which(!parties %in% c("ALP", "LNP", "NAT"))
  } else {
    miss <- setdiff(surge_parties, parties)
    if (length(miss))
      stop("surge_parties not among the share columns: ",
           paste(miss, collapse = ", "))
    which(parties %in% surge_parties)
  }
  if (any(surge_h > 0) && !length(surge_idx))
    stop("surge_h > 0 but no eligible surge party among: ",
         paste(parties, collapse = ", "))

  # Resolve shrink to one value per seat. A NAMED vector is matched BY NAME,
  # never by position -- the same rule seat_sd follows two blocks below, and for
  # the same reason: an unnoticed reordering would give the wrong seat's ceiling
  # to the wrong seat and nothing in the output would show it. An unnamed vector
  # must already be in seat order and is length-checked.
  if (!is.null(names(shrink))) {
    # NAMES FIRST, for the same reason as .fix_surge below: a named length-1
    # vector names ONE seat and must not broadcast.
    miss <- setdiff(seat_names, names(shrink))
    if (length(miss))
      stop("shrink is named but has no entry for ", length(miss), " seat(s): ",
           paste(utils::head(miss, 5), collapse = ", "))
    if (anyDuplicated(names(shrink)))
      stop("shrink has duplicate seat names; cannot match unambiguously")
    shrink <- unname(shrink[seat_names])
  } else if (length(shrink) == 1L) {
    shrink <- rep(unname(shrink), length(seat_names))
  } else if (length(shrink) != length(seat_names)) {
    stop("shrink must be length 1, length ", length(seat_names),
         " (one per seat), or a named vector; got ", length(shrink))
  }

  # EXPERIMENTAL, default NULL (inert): per-seat conditional-flow override.
  # docs/plans/prereg-xgb-flows-v1-2026-09-10.md. Same resolution rule as
  # `shrink` immediately above: a named list (keyed by seat name) or a plain
  # list already in seat_names order, one entry per seat, each NULL (use the
  # shared matrix$conditional unchanged for that seat) or a named list of
  # named numeric vectors in matrix$conditional's own shape ("FROM|A+B+C").
  if (!is.null(conditional_override)) {
    if (!is.list(conditional_override)) {
      stop("conditional_override must be a list (one entry per seat) or NULL; got ",
           class(conditional_override)[1])
    }
    if (!is.null(names(conditional_override)) && any(nzchar(names(conditional_override)))) {
      miss <- setdiff(seat_names, names(conditional_override))
      if (length(miss))
        stop("conditional_override is named but has no entry for ", length(miss),
             " seat(s): ", paste(utils::head(miss, 5), collapse = ", "))
      if (anyDuplicated(names(conditional_override)))
        stop("conditional_override has duplicate seat names; cannot match unambiguously")
      conditional_override <- unname(conditional_override[seat_names])
    } else if (length(conditional_override) != length(seat_names)) {
      stop("conditional_override must be length ", length(seat_names),
           " (one per seat, NULL entries allowed), or a named list; got ",
           length(conditional_override))
    }
  }
  # Both engines implement this (the core takes it as a sparse (seat, key, row)
  # triple; see the flattening at the seat_sim_core() call). `engine = "r"` is
  # still how the identity gets re-proven, but it is no longer forced.
  .cond_override_active <- !is.null(conditional_override) &&
    any(!vapply(conditional_override, is.null, logical(1)))

  # Resolve the surge hazard to one value per seat, by the same rule.
  surge_h <- .fix_surge(surge_h, seat_names)
  surge_mu <- if (length(surge_mu) == 1L) rep(unname(surge_mu), length(seat_names)) else unname(surge_mu)
  surge_sd <- if (length(surge_sd) == 1L) rep(unname(surge_sd), length(seat_names)) else unname(surge_sd)
  # THE RECIPIENT OF THE SURGE, per seat. Resolved to a column index once;
  # NA means "the default rule" (largest eligible non-major at the draw).
  surge_party_idx <- rep(NA_integer_, length(seat_names))
  n_recipient_fb <- 0L        # named class absent from the columns (static)
  n_recipient_fb_draw <- 0L   # named class at zero share in a draw (per seat-draw)
  lvl_raise <- integer(length(seat_names))  # AUSPOL_SURGE_LEVEL: fired and raised the recipient
  lvl_noop <- integer(length(seat_names))   # fired, recipient already at or above the level
  if (!is.null(surge_party)) {
    sp <- surge_party
    if (!is.null(names(sp))) {
      miss <- setdiff(seat_names, names(sp))
      if (length(miss)) stop("surge_party is named but has no entry for ", length(miss), " seat(s): ",
                             paste(utils::head(miss, 5), collapse = ", "))
      sp <- unname(sp[seat_names])
    } else if (length(sp) != length(seat_names)) {
      stop("surge_party must be length ", length(seat_names), " (one per seat) or named by seat; got ", length(sp))
    }
    surge_party_idx <- match(as.character(sp), parties)
    n_recipient_fb <- sum(!is.na(sp) & is.na(surge_party_idx))
  }

  # seat_sd may be one number for every party, or one per party. A named
  # vector is matched BY NAME to the share columns, never by position: the
  # two orderings have no reason to agree, and silently pairing One Nation's
  # sd with Labor's column would be undetectable in the output.
  # length == 1 AND unnamed. A named length-1 vector -- `c(ONP = 5.5)`, the
  # natural way to write "give One Nation its own and leave the rest alone" --
  # went through this branch and was broadcast to EVERY party, name discarded,
  # silently. That is the same undetectable mispairing the comment above warns
  # about, arriving through the length check instead of the ordering. There is
  # no per-party default to fall back on, so a named vector that does not cover
  # every party is refused below rather than half-applied.
  if (length(seat_sd) == 1L && is.null(names(seat_sd))) {
    seat_sd_vec <- rep(as.numeric(seat_sd), K)
  } else {
    if (is.null(names(seat_sd))) {
      stop("seat_sd has ", length(seat_sd), " values but no names; it must ",
           "be a single number or a NAMED vector of per-party sds",
           call. = FALSE)
    }
    miss <- setdiff(parties, names(seat_sd))
    if (length(miss)) {
      stop("seat_sd is missing an entry for: ", paste(miss, collapse = ", "),
           call. = FALSE)
    }
    seat_sd_vec <- as.numeric(seat_sd[parties])
  }
  if (!is.null(level_sd)) {
    if (length(level_sd) != 2L || !all(is.finite(level_sd)) || any(level_sd < 0)) {
      stop("level_sd must be c(a, b), both finite and non-negative", call. = FALSE)
    }
    level_sd <- as.numeric(level_sd)
  }
  # PER-CLASS SLOPE MULTIPLIER. Resolved to one number per party HERE, once,
  # rather than inside the draw loop: the loop runs n_sims x nseat times and a
  # name lookup in there would be the whole cost of the feature.
  #
  # Matched BY NAME and defaulting to 1 for any party absent, which is what
  # makes the no-op exact -- an unnamed or partial vector must not silently
  # reorder onto the wrong party. Same rule and same reason as `shrink` and
  # `surge_h`; see docs/plans/prereg-class-specific-variance.md.
  level_mult_vec <- rep(1, K)
  if (!is.null(level_mult)) {
    if (is.null(level_sd)) {
      stop("level_mult has no effect without level_sd; pass both or neither",
           call. = FALSE)
    }
    if (is.null(names(level_mult)) || anyDuplicated(names(level_mult))) {
      stop("level_mult must be a named vector with unique names", call. = FALSE)
    }
    if (!all(is.finite(level_mult)) || any(level_mult < 0)) {
      stop("level_mult must be finite and non-negative", call. = FALSE)
    }
    # Silence here would be the failure: a multiplier aimed at a party the seat
    # file does not carry is a typo, and it would look exactly like an arm that
    # made no difference -- the "experiment that never ran" hazard in CLAUDE.md.
    unused <- setdiff(names(level_mult), parties)
    if (length(unused)) {
      stop("level_mult names no such party: ", paste(unused, collapse = ", "),
           ". Share columns are: ", paste(parties, collapse = ", "),
           call. = FALSE)
    }
    hit <- match(parties, names(level_mult))
    level_mult_vec[!is.na(hit)] <- as.numeric(level_mult)[hit[!is.na(hit)]]
  }
  if (anyNA(seat_sd_vec) || any(seat_sd_vec < 0)) {
    stop("seat_sd must be finite and non-negative", call. = FALSE)
  }
  if (K > 20L) stop("More than 20 parties is not supported by the bitmask key")
  nseat <- nrow(shares)
  sd_vec <- vapply(parties, function(p) {
    v <- party_sd[[p]]; if (is.null(v) || !is.finite(v)) 0 else v
  }, numeric(1))

  # Correlation between parties' statewide deviations. NULL keeps the previous
  # behaviour -- independent draws -- exactly.
  #
  # WHY IT IS NOT DEFENSIBLE TO LEAVE THEM INDEPENDENT. A simulation where One
  # Nation runs five points above forecast is, under independence, equally
  # likely to pair with a strong Coalition as a weak one. Votes come from
  # somewhere: measured across ten election pairs, the correlation between the
  # statewide change in One Nation's vote and the Coalition's is -0.83, against
  # -0.12 for Labor.
  #
  # It biases in a knowable direction. One Nation's winnable seats are the ones
  # it takes from the Coalition, so under independence its good simulations are
  # not systematically the Coalition's bad ones and it crosses the line less
  # often than it should.
  chol_t <- NULL
  if (!is.null(party_cor)) {
    party_cor <- as.matrix(party_cor)
    miss <- setdiff(parties, colnames(party_cor))
    if (length(miss)) {
      stop("party_cor is missing party/parties: ", paste(miss, collapse = ", "),
           call. = FALSE)
    }
    party_cor <- party_cor[parties, parties, drop = FALSE]
    if (any(abs(diag(party_cor) - 1) > 1e-8)) {
      stop("party_cor must be a CORRELATION matrix (unit diagonal); the ",
           "per-party scale comes from party_sd.", call. = FALSE)
    }
    # A correlation matrix estimated from few observations need not be positive
    # definite, and chol() would fail with a message about the leading minor
    # rather than about the statistics. Say which.
    ev <- min(eigen(party_cor, symmetric = TRUE, only.values = TRUE)$values)
    if (ev <= 1e-8) {
      stop("party_cor is not positive definite (smallest eigenvalue ",
           signif(ev, 3), "), so it does not describe any joint distribution. ",
           "With ", ncol(party_cor), " parties it needs more election pairs ",
           "than that, or more shrinkage toward the diagonal.", call. = FALSE)
    }
    chol_t <- t(chol(party_cor))
  }

  # Flow lookup, keyed by from-index and survivor bitmask.
  #
  # DENSE path: for realistic party counts this indexes a preallocated LIST by
  # the INTEGER key itself, avoiding the string-keyed environment profiling
  # found costing ~20% of simulate_seat_contests()'s runtime -- as.character()
  # building the key, then TWO lookups (exists() then get()) for one read.
  # Every class classify_party() emits today puts K at 8; CELLS_DENSE_CAP is
  # generous well past any real dataset.
  #
  # Guarded by SIZE, not by K directly, because K is capped at 20 above and
  # 20 * 2^20 slots would be roughly 1.2GB of list overhead for an address
  # space that stays almost entirely empty -- past the cap this falls back to
  # the original environment, which is correct for any K and was always the
  # only path before this change.
  pidx <- stats::setNames(seq_len(K), parties)
  CELLS_DENSE_CAP <- 2^18  # ~262k slots, a few MB
  n_slots <- (K + 1L) * 2^K
  dense_cells <- n_slots <= CELLS_DENSE_CAP
  if (dense_cells) {
    cell_list <- vector("list", n_slots)
    put <- function(k, v) cell_list[[k + 1L]] <<- v  # 1-based
  } else {
    cells <- new.env(parent = emptyenv())
    put <- function(k, v) assign(as.character(k), v, envir = cells)
  }
  # A MULTIPLICITY MATRIX IS NOT READABLE HERE, and must not be accepted
  # quietly. Its survivor labels carry a candidate count -- "LNP2" rather than
  # "LNP" -- and the membership test below would reject every one of them, so
  # every conditional cell would be skipped and the simulation would fall back
  # to the pooled rate for 100% of exclusions while reporting nothing.
  #
  # That is the CLAUDE.md hazard exactly: an experiment that never ran looks
  # identical to one with no effect. Wiring these keys through is the work
  # docs/plans/prereg-survivor-multiplicity.md describes, and it was refused on
  # coverage before it was done -- so until it is done, this stops.
  if (isTRUE(matrix$multiplicity)) {
    stop("This flow matrix is keyed on survivor MULTIPLICITY, which this ",
         "function cannot read: every cell would be skipped and every ",
         "exclusion would silently use the pooled rate. Rebuild with ",
         "multiplicity = FALSE, or teach this function the keys first.")
  }
  for (nm in names(matrix$conditional)) {
    bits <- strsplit(nm, "|", fixed = TRUE)[[1]]
    # SINGLE bracket. `pidx` is an atomic vector, so `pidx[["missing"]]`
    # THROWS rather than returning NULL -- the is.null() guard that was here
    # could never fire, and any historical exclusion of a party not contesting
    # the current seats killed the whole run with "subscript out of bounds".
    # The survivor side two lines down was always safe because it uses %in%.
    from <- unname(pidx[bits[1]])
    if (is.na(from)) next
    surv <- strsplit(bits[2], "+", fixed = TRUE)[[1]]
    if (!all(surv %in% parties)) next
    mask <- sum(bitwShiftL(1L, pidx[surv] - 1L))
    row <- numeric(K)
    r <- matrix$conditional[[nm]]
    keep <- intersect(names(r), parties)
    row[pidx[keep]] <- pmax(0, r[keep])
    put(from * 2^K + mask, row)
  }
  # Per-cell event count, keyed IDENTICALLY to cell_list/cells above, for
  # shrink_k's data-weighted smoothing. Built unconditionally (cheap) but only
  # read when shrink_k > 0. matrix$coverage$cell uses the same "FROM|A+B+C"
  # string as matrix$conditional's names, so this is a plain lookup, not a
  # re-derivation -- if build_flow_matrix() ever changes that key shape both
  # loops break together instead of silently disagreeing.
  if (dense_cells) {
    cell_n_list <- vector("list", n_slots)
    put_n <- function(k, v) cell_n_list[[k + 1L]] <<- v
  } else {
    cells_n <- new.env(parent = emptyenv())
    put_n <- function(k, v) assign(as.character(k), v, envir = cells_n)
  }
  # Only demanded when there is at least one conditional cell to look an `n`
  # up for. `matrix` is legitimately NULL for a pair with no transfers of its
  # own (e.g. WA's wa2001-as-prior case, which falls back to uniform flows
  # entirely) -- shrink_k has nothing to do there, and refusing on a matrix
  # with zero conditional cells would kill a harness for a case this
  # parameter was never going to touch anyway.
  if (shrink_k > 0 && length(matrix$conditional) > 0) {
    if (is.null(matrix$coverage) || !all(c("cell", "n") %in% names(matrix$coverage))) {
      stop("shrink_k > 0 needs matrix$coverage with a \"cell\" and \"n\" ",
           "column (build_flow_matrix()'s own output) to know each cell's ",
           "event count. Build the matrix without multiplicity = TRUE, ",
           "on a build_flow_matrix() call that returns coverage as usual.")
    }
    cov_n <- stats::setNames(matrix$coverage$n, matrix$coverage$cell)
  }
  for (nm in names(matrix$conditional)) {
    bits <- strsplit(nm, "|", fixed = TRUE)[[1]]
    from <- unname(pidx[bits[1]])
    if (is.na(from)) next
    surv <- strsplit(bits[2], "+", fixed = TRUE)[[1]]
    if (!all(surv %in% parties)) next
    mask <- sum(bitwShiftL(1L, pidx[surv] - 1L))
    # Single-bracket, not [[: `[[` on a missing name in an atomic vector
    # THROWS (CLAUDE.md's own recorded case), which would make the is.na()
    # guard below dead code -- the crash would happen here instead, before
    # the diagnostic stop() message a few lines down ever gets to run.
    n_here <- if (shrink_k > 0) unname(cov_n[nm]) else NA_real_
    # A conditional cell with no matching coverage row would be a
    # build_flow_matrix()/simulate_seat_contests() mismatch, not a data gap --
    # every conditional row is BUILT from a coverage row, so an NA here means
    # the two structures disagree, not that data is thin. Refuse rather than
    # silently treating it as n = 0 (maximal shrinkage), which would look like
    # a legitimate thin-cell result and hide the real bug.
    if (shrink_k > 0 && (is.null(n_here) || is.na(n_here))) {
      stop("shrink_k > 0: conditional cell \"", nm, "\" has no matching ",
           "row in matrix$coverage -- build_flow_matrix()'s conditional ",
           "and coverage outputs disagree, which should never happen.")
    }
    put_n(from * 2^K + mask, n_here)
  }
  get_n <- function(key) if (dense_cells) cell_n_list[[key + 1L]] else
    get0(as.character(key), envir = cells_n, inherits = FALSE, ifnotfound = NA_real_)
  pool <- vector("list", K)
  for (p in parties) {
    r <- matrix$pooled[[p]]
    row <- numeric(K)
    if (!is.null(r)) {
      keep <- intersect(names(r), parties)
      row[pidx[keep]] <- pmax(0, r[keep])
    }
    pool[[pidx[[p]]]] <- row
  }
  # AVAILABILITY-CONDITIONED FALLBACK, preferred over the pooled row when
  # build_flow_matrix() supplies it. The pooled row is diluted by every round
  # where a destination was not on the ballot to receive anything, so
  # renormalising it onto a contest that HAS that destination asserts a rate
  # measured on a different contest. Measured: LNP excluded with ALP and IND
  # surviving sends 69.9% to the independent in the real counts (39 rounds,
  # 18 seat-elections); the pooled row renormalised says 22.2%. Backwards by
  # three times, on the transfer that decides Fowler, Mayo, Clark, Indi,
  # Bean, Calwell, Franklin, Fremantle, Watson and Kennedy.
  # `pairwise` conditions each rate on rounds where that destination actually
  # survived, so renormalising over the alive set is legitimate.
  # SUPERSET BACKOFF, tried before `pairwise`. Cells matched on supersets of
  # the ALIVE set rather than on an exact survivor match: a round with
  # {ALP, GRN, IND} surviving is good evidence about a contest with
  # {ALP, IND} alive, restricted to those destinations. Recovers the true
  # rate the exact key cannot reach -- LNP with {ALP, IND} alive is 71.2% to
  # the independent here against 69.9% in the raw counts, where `pairwise`
  # gives 46.2% and the pooled row 22.2%.
  # INTEGER-KEYED, like the main cell cache since 2026-09-04. This sibling
  # cache still built a string key with paste() on every miss of the main
  # cache: 16% of the function's time on the default path (line profiler,
  # 2026-09-06). The call site already holds `key = from * 2^K + mask`, which
  # names the (source, alive-set) pair uniquely, so it is passed in.
  ss_cache <- new.env(parent = emptyenv())
  ss_list <- if (dense_cells) vector("list", n_slots) else NULL
  ss_get <- function(key) if (dense_cells) ss_list[[key + 1L]] else
    get0(as.character(key), envir = ss_cache, inherits = FALSE, ifnotfound = NULL)
  ss_put <- function(key, val) if (dense_cells) ss_list[[key + 1L]] <<- val else
    assign(as.character(key), val, envir = ss_cache)
  ss_lookup <- function(from_i, alive_i, key) {
    if (is.null(matrix$superset) || !length(matrix$superset)) return(NULL)
    hit <- ss_get(key)
    if (!is.null(hit)) return(if (identical(hit, NA)) NULL else hit)
    nm <- paste0(parties[[from_i]], "|",
                 paste(sort(parties[alive_i]), collapse = "+"))
    r <- matrix$superset[[nm]]
    if (is.null(r)) { ss_put(key, NA); return(NULL) }
    row <- numeric(K)
    keep <- intersect(names(r), parties)
    row[pidx[keep]] <- pmax(0, r[keep])
    if (sum(row) <= 0) { ss_put(key, NA); return(NULL) }
    ss_put(key, row)
    row
  }
  pool_pw <- NULL
  if (!is.null(matrix$pairwise) && length(matrix$pairwise)) {
    pool_pw <- vector("list", K)
    for (p in parties) {
      r <- matrix$pairwise[[p]]
      row <- numeric(K)
      if (!is.null(r)) {
        keep <- intersect(names(r), parties)
        row[pidx[keep]] <- pmax(0, r[keep])
      }
      pool_pw[[pidx[[p]]]] <- if (sum(row) > 0) row else pool[[pidx[[p]]]]
    }
  }

  totals <- base::matrix(0L, nrow = n_sims, ncol = K,
                         dimnames = list(NULL, parties))
  wins <- base::matrix(0L, nrow = nseat, ncol = K,
                       dimnames = list(seat_names, parties))
  # Seat TCP, retained rather than thrown away. `alive` holds exactly the
  # final two survivors right where this is written (or one, for a seat
  # uncontested down to a single party, which leaves all three NA here since
  # there is no split to report). AE Forecasts publishes a seat TCP MAE of
  # 3.69pp over 722 seats -- the one metric this model could not be scored on.
  tcp_winner <- base::matrix(NA_character_, nrow = n_sims, ncol = nseat,
                             dimnames = list(NULL, seat_names))
  tcp_runnerup <- base::matrix(NA_character_, nrow = n_sims, ncol = nseat,
                               dimnames = list(NULL, seat_names))
  tcp_share <- base::matrix(NA_real_, nrow = n_sims, ncol = nseat,
                            dimnames = list(NULL, seat_names))
  # keep_fp: every draw's primaries after noise and surge, before any
  # preference is distributed, normalised to 100 (n_sims x seat x party).
  # Records only -- no random number is drawn for it.
  fp_draws <- if (isTRUE(keep_fp)) array(NA_real_, c(n_sims, nseat, K), dimnames = list(NULL, seat_names, parties)) else NULL
  n_tx <- 0L; n_fb <- 0L

  if (!is.null(party_draws)) {
    if (is.null(names(party_draws))) {
      stop("party_draws must be a NAMED list, one entry per party it overrides",
           call. = FALSE)
    }
    unknown <- setdiff(names(party_draws), parties)
    if (length(unknown)) {
      stop("party_draws names a party not in shares: ",
           paste(unknown, collapse = ", "), call. = FALSE)
    }
    for (nm in names(party_draws)) {
      d <- party_draws[[nm]]
      if (!is.matrix(d) || nrow(d) != n_sims || ncol(d) != nseat) {
        stop("party_draws[['", nm, "']] must be an n_sims x nseat matrix (",
             n_sims, " x ", nseat, "), got ",
             paste(dim(as.matrix(d)), collapse = " x "), call. = FALSE)
      }
      if (anyNA(d)) {
        stop("party_draws[['", nm, "']] contains NA", call. = FALSE)
      }
    }
  }

  if (!is.null(statewide_draws)) {
    statewide_draws <- as.matrix(statewide_draws)
    if (nrow(statewide_draws) != n_sims) {
      stop("statewide_draws must have n_sims rows, got ", nrow(statewide_draws))
    }
    miss <- setdiff(parties, colnames(statewide_draws))
    if (length(miss)) {
      stop("statewide_draws is missing column(s): ", paste(miss, collapse = ", "))
    }
    statewide_draws <- statewide_draws[, parties, drop = FALSE]
    centre <- colMeans(statewide_draws)
  }

  # HOISTED 2026-09-06 (line profiler, true default path: 23% of this
  # function's time). `sd_cell` below depends on `base_v`, `level_mult_vec`
  # and `level_sd` only; without `party_draws`, `base_v` is `shares[i, ]` on
  # every draw, so the per-seat width was recomputed 20,000 times for one
  # answer. Same arithmetic per element, so the values and the RNG stream are
  # unchanged -- proven byte-identical on a full fed2022 run.
  sd_cell_pre <- if (is.null(level_sd) || !is.null(party_draws)) NULL else {
    ppm <- pmin(pmax(unname(as.matrix(shares)), 0), 100) / 100
    level_sd[1L] + level_sd[2L] * matrix(level_mult_vec, nrow(ppm), K, byrow = TRUE) * sqrt(ppm * (1 - ppm))
  }
  # PER-CELL SD OVERRIDE. `level_sd` is binomial-shaped -- a + b*sqrt(p(1-p)) --
  # so it peaks near 50% and hands a major on 30% MORE uncertainty (5.07) than a
  # top-percentile insurgent on 13.9% (4.10). That is backwards for the case the
  # model keeps losing: Suzanna Sheed's salience band says 13.9% with an sd of
  # 12.6, measured off 36 candidates, and her actual 32.7% is a seven-sigma
  # event under 4.10. This lets a caller replace the sd for the cells it has a
  # better number for, and leave every other cell alone.
  #
  # NA means "no opinion, keep level_sd", which is why the override is a matrix
  # of the same shape rather than a list of cells: a cell nobody has an opinion
  # about must be indistinguishable from the unmodified run. With sd_override
  # NULL this block does nothing and the result is byte-identical, which is the
  # contract the compiled core is proven against.
  if (!is.null(sd_override)) {
    if (is.null(sd_cell_pre)) {
      stop("sd_override needs level_sd: without it there is no per-cell sd ",
           "matrix to override, and silently ignoring it would be an arm that ",
           "looks like it ran and did not")
    }
    so <- as.matrix(sd_override)
    if (!identical(dim(so), dim(sd_cell_pre))) {
      stop("sd_override must be ", nrow(sd_cell_pre), " x ", K,
           " to match shares; got ", nrow(so), " x ", ncol(so))
    }
    if (!is.null(dimnames(so)[[1]]) && !identical(dimnames(so)[[1]], rownames(shares))) {
      stop("sd_override's row names must match shares' seats, in the same order")
    }
    if (!is.null(dimnames(so)[[2]]) && !identical(dimnames(so)[[2]], colnames(shares))) {
      stop("sd_override's column names must match shares' classes, in the same order")
    }
    ok <- !is.na(so)
    if (any(so[ok] < 0)) stop("sd_override holds a negative standard deviation")
    sd_cell_pre[ok] <- so[ok]
  }
  # BREAKOUT MIXTURE (AUSPOL_BREAKOUT_MIX). Resolved once to a plain matrix and
  # a per-seat list of the cells that can break out, so the draw loop tests
  # nothing for a seat without one and a NULL or all-zero matrix is the old run.
  has_bo <- FALSE
  bo_p <- base::matrix(0, 0L, K); bo_q <- numeric(0); bo_idx <- NULL
  if (!is.null(breakout_p)) {
    bp <- as.matrix(breakout_p)
    if (!identical(dim(bp), dim(shares)))
      stop("breakout_p must be ", nseat, " x ", K, " to match shares; got ", nrow(bp), " x ", ncol(bp))
    if (!is.null(rownames(bp)) && !identical(rownames(bp), seat_names))
      stop("breakout_p's row names must match shares' seats, in the same order")
    if (!is.null(colnames(bp)) && !identical(colnames(bp), parties))
      stop("breakout_p's column names must match shares' classes, in the same order")
    if (!is.numeric(bp) || anyNA(bp) || any(!is.finite(bp)) || any(bp < 0) || any(bp > 1))
      stop("breakout_p must be finite and in [0, 1] in every cell (NA is not 0: pass 0)")
    if (any(bp > 0)) {
      if (is.null(breakout_q) || !is.numeric(breakout_q) || length(breakout_q) < 2L ||
          anyNA(breakout_q) || any(!is.finite(breakout_q)) || any(diff(breakout_q) < 0) ||
          any(breakout_q < 0) || any(breakout_q >= 100))
        stop("breakout_p > 0 needs breakout_q: >= 2 finite, non-decreasing quantiles in [0, 100)")
      has_bo <- TRUE
      bo_p <- unname(bp); storage.mode(bo_p) <- "double"
      bo_q <- as.numeric(breakout_q)
      bo_idx <- lapply(seq_len(nseat), function(i) which(bo_p[i, ] > 0))
    }
  }
  n_bo <- 0L
  # COALITION SPLIT (AUSPOL_COALITION_SPLIT). Resolved to an n_sims x nseat
  # matrix of junior fractions, 0 where a seat has no split, drawn here from a
  # SEPARATE stream so the count's own stream is the one-candidate run's.
  # EMPIRICAL ERROR DISTRIBUTION (AUSPOL_ERROR_DIST, R/error_dist.R). A classes x quantiles matrix:
  # each cell's noise is sd_cell * z with z interpolated from its class's quantiles at one uniform,
  # in place of rnorm. Same arithmetic, same order, as seat_sim_core.cpp. NULL is the old run.
  has_eq <- !is.null(error_q)
  eq <- base::matrix(0, 0L, 0L)
  if (has_eq) {
    eq <- as.matrix(error_q)
    if (nrow(eq) != K) stop("error_q must have one row per class (", K, "), got ", nrow(eq))
    if (!is.null(rownames(eq)) && !identical(rownames(eq), colnames(shares)))
      stop("error_q's row names must match shares' classes, in the same order")
    if (ncol(eq) < 2L || any(!is.finite(eq))) stop("error_q needs at least two finite quantile columns")
    if (any(eq[, -1L, drop = FALSE] < eq[, -ncol(eq), drop = FALSE])) stop("error_q's quantiles must be nondecreasing")
    eq <- unname(eq); storage.mode(eq) <- "double"
  }
  .eq_z <- function(u) {
    Q <- ncol(eq); pos <- u * (Q - 1); i0 <- floor(pos); fr <- pos - i0
    i0 <- pmin(i0, Q - 1); i1 <- pmin(i0 + 1, Q - 1)
    a <- eq[cbind(seq_len(K), i0 + 1)]; b <- eq[cbind(seq_len(K), i1 + 1)]
    a + fr * (b - a)
  }
  # NOT-STANDING CLASSES AT ZERO (AUSPOL_ZERO_ABSENT, R/zero_absent.R): resolved once from the predicted
  # shares. Same rule, same place in the draw, as seat_sim_core.cpp.
  za <- isTRUE(zero_absent)
  absent_m <- if (za) unname(as.matrix(shares) <= 0) else base::matrix(FALSE, 0L, 0L)
  has_split <- FALSE; split_lnp <- 0L; split_f <- 0
  split_r <- base::matrix(0, 0L, 0L)
  split_info <- NULL; class_info <- NULL
  split_cls <- integer(nseat); split_fv <- numeric(nseat)
  if (!is.null(coalition_split)) {
    cs <- coalition_split
    if (!is.list(cs) || !all(c("r", "sd", "f") %in% names(cs)))
      stop("coalition_split must be a list with r, sd and f (see coalition_split_args())")
    if (!"LNP" %in% parties)
      stop("coalition_split needs an LNP share column; columns are: ", paste(parties, collapse = ", "))
    .by_seat <- function(x, what) {
      if (!is.null(names(x))) {
        miss <- setdiff(seat_names, names(x))
        if (length(miss)) stop("coalition_split$", what, " is named but has no entry for ",
                               length(miss), " seat(s): ", paste(utils::head(miss, 5), collapse = ", "))
        if (anyDuplicated(names(x))) stop("coalition_split$", what, " has duplicate seat names")
        return(as.numeric(unname(x[seat_names])))
      }
      if (length(x) != nseat) stop("coalition_split$", what, " must be named by seat or length ", nseat)
      as.numeric(x)
    }
    .r <- .by_seat(cs$r, "r"); .sd <- .by_seat(cs$sd, "sd")
    split_f <- as.numeric(cs$f)
    if (length(split_f) != 1L || !is.finite(split_f) || split_f < 0 || split_f > 1)
      stop("coalition_split$f must be one number in [0, 1]; got ", paste(cs$f, collapse = ", "))
    on <- !is.na(.r)
    if (any(on & (!is.finite(.r) | .r <= 0 | .r >= 1)))
      stop("coalition_split$r must be in (0, 1) where given")
    if (any(on & (is.na(.sd) | !is.finite(.sd) | .sd < 0)))
      stop("coalition_split$sd must be finite and >= 0 where r is given")
    if (any(on)) {
      has_split <- TRUE
      split_lnp <- unname(pidx[["LNP"]])
      split_r <- base::matrix(0, n_sims, nseat)
      # Separate stream: save the caller's, draw, restore. A seed derived from
      # `seed` keeps runs reproducible; without one, from the current state
      # (read, not advanced).
      .had <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
      .old <- if (.had) get(".Random.seed", envir = globalenv(), inherits = FALSE) else NULL
      .s2 <- if (!is.null(seed)) as.integer((as.numeric(seed) * 7919 + 104729) %% .Machine$integer.max)
             else if (.had) as.integer(abs(.old[length(.old)]) %% .Machine$integer.max) else 104729L
      set.seed(.s2)
      for (i in which(on)) {
        m <- .r[i]; sdv <- .sd[i]
        # Beta with mean m and sd sdv; the sd is held below the maximum a Beta
        # with that mean can have (sqrt(m(1-m))), else the shape is undefined.
        sdv <- min(sdv, 0.95 * sqrt(m * (1 - m)))
        if (sdv <= 0) { split_r[, i] <- m; next }
        kk <- m * (1 - m) / sdv^2 - 1
        x <- stats::rbeta(n_sims, m * kk, (1 - m) * kk)
        split_r[, i] <- pmin(pmax(x, 1e-9), 1 - 1e-9)
      }
      if (.had) assign(".Random.seed", .old, envir = globalenv())
      else rm(".Random.seed", envir = globalenv())
      split_info <- list(n_seats = sum(on), seats = seat_names[on], f = split_f,
                         mean_r = mean(split_r[, on]))
      split_cls[on] <- split_lnp; split_fv[on] <- split_f
    }
    # CLASS SPLIT (AUSPOL_CLASS_SPLIT, built by class_split_args() inside
    # coalition_split_args()): two candidates of one minor class (IND, OTH,
    # OTH_RIGHT) counted separately, by the same count as the Coalition split.
    # One split per seat: a seat already split for the Coalition keeps that.
    # The fractions come from a SECOND separate stream drawn after the
    # Coalition's, so every Coalition seat's draws are unchanged and a seat
    # with no class split is byte-identical at zero flow noise.
    # docs/plans/prereg-class-split-2026-11-06.md.
    if (!is.null(cs$cls)) {
      .cc <- cs$cls
      if (!is.null(names(.cc))) {
        miss <- setdiff(seat_names, names(.cc))
        if (length(miss)) stop("coalition_split$cls is named but has no entry for ", length(miss), " seat(s)")
        .cc <- unname(.cc[seat_names])
      } else if (length(.cc) != nseat) stop("coalition_split$cls must be named by seat or length ", nseat)
      .cc <- as.character(.cc)
      .cr <- .by_seat(cs$cls_r, "cls_r"); .csd <- .by_seat(cs$cls_sd, "cls_sd"); .cf <- .by_seat(cs$cls_f, "cls_f")
      # POINTS MODE (AUSPOL_CLASS_SPLIT_MODE pts_*, class_split_fit_pts()): the junior arrives as expected points,
      # and its fraction is those points over THIS run's forecast of the class in that seat, so the split follows
      # the forecast it is applied to. Same (0.01, 0.5) bounds as the fraction mode.
      if (!is.null(cs$cls_pts)) {
        .cp <- .by_seat(cs$cls_pts, "cls_pts")
        .cb <- if (is.null(cs$cls_pts_b)) rep(0, nseat) else .by_seat(cs$cls_pts_b, "cls_pts_b")
        .cb[!is.finite(.cb)] <- 0
        .pu <- is.na(.cr) & is.finite(.cp) & !is.na(.cc) & .cc %in% parties
        if (any(.pu)) {
          .tot <- shares[cbind(which(.pu), match(.cc[.pu], parties))]
          .cr[.pu] <- ifelse(is.finite(.tot) & .tot > 0, pmin(pmax((.cp[.pu] + .cb[.pu] * .tot) / .tot, 0.01), 0.5), NA_real_)
        }
        # a class with no column still reaches the no-column count below, as in the fraction mode
        .pn <- is.na(.cr) & is.finite(.cp) & !is.na(.cc) & !.cc %in% parties
        .cr[.pn] <- 0.25
      }
      want <- !is.na(.cc) & !is.na(.cr)
      overlap <- want & split_cls > 0L
      nocol <- want & !overlap & !(.cc %in% parties)
      con <- want & !overlap & !nocol
      if (any(con & (!is.finite(.cr) | .cr <= 0 | .cr >= 1)))
        stop("coalition_split$cls_r must be in (0, 1) where a class split is given")
      if (any(con & (is.na(.csd) | !is.finite(.csd) | .csd < 0)))
        stop("coalition_split$cls_sd must be finite and >= 0 where a class split is given")
      if (any(con & (is.na(.cf) | !is.finite(.cf) | .cf < 0 | .cf > 1)))
        stop("coalition_split$cls_f must be in [0, 1] where a class split is given")
      if (any(con)) {
        if (!has_split) split_r <- base::matrix(0, n_sims, nseat)
        has_split <- TRUE
        .had <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
        .old <- if (.had) get(".Random.seed", envir = globalenv(), inherits = FALSE) else NULL
        .s3 <- if (!is.null(seed)) as.integer((as.numeric(seed) * 7919 + 1299709) %% .Machine$integer.max)
               else if (.had) as.integer((abs(.old[length(.old)]) + 1299709) %% .Machine$integer.max) else 1299709L
        set.seed(.s3)
        for (i in which(con)) {
          m <- .cr[i]; sdv <- min(.csd[i], 0.95 * sqrt(m * (1 - m)))
          if (sdv <= 0) { split_r[, i] <- m; next }
          kk <- m * (1 - m) / sdv^2 - 1
          x <- stats::rbeta(n_sims, m * kk, (1 - m) * kk)
          split_r[, i] <- pmin(pmax(x, 1e-9), 1 - 1e-9)
        }
        if (.had) assign(".Random.seed", .old, envir = globalenv())
        else rm(".Random.seed", envir = globalenv())
        split_cls[con] <- unname(pidx[.cc[con]]); split_fv[con] <- .cf[con]
      }
      class_info <- list(n_seats = sum(con), by_class = table(.cc[con]),
                         skipped_coalition = sum(overlap), skipped_no_column = sum(nocol),
                         seats = seat_names[con], cls = .cc[con], mean_r = if (any(con)) mean(.cr[con]) else NA_real_)
    }
  }
  # "auto" reads AUSPOL_SIM_ENGINE (published_flags.R carries the shipped
  # value, "cpp" since the full-scale proof on 2026-09-07); AUSPOL_SIM_ENGINE=r
  # forces the reference loop, which is how the identity is re-proven.
  # `exhaust` (optional-preferential exhaustion, added 2026-09-13 for NSW) was
  # R-engine only until 7 Nov 2026, when src/seat_sim_core.cpp got the same
  # multiply on `pot` at the same four places (EXHAUST_BY, passed below as
  # exhaust_by). The two engines are byte-identical with exhaustion on
  # (tests/testthat/test-seat-sim.R and test-coalition-split.R), so it no longer forces "r".
  has_exhaust <- any(as.numeric(exhaust) != 0)
  # SEAT CLUSTER FACTOR (AUSPOL_SEAT_CLUSTER_COR, R/seat_cluster.R) AND OPTIONAL
  # GAUSSIAN COPULA + WITHIN-SEAT CROSS-PARTY CORRELATION (AUSPOL_SIM_COPULA, AUSPOL_SEAT_PARTY_COR).
  # Resolved here, after every change to sd_cell_pre (sd_override included), so the split acts on the
  # width actually drawn. Precomputed in R and consumed identically by both R and C++ engines.
  has_clu <- FALSE; clu_z <- base::matrix(0, 0L, 0L); clu_col <- integer(0); clu_load <- base::matrix(0, 0L, 0L)
  if (!is.null(seat_cluster) || !is.null(cluster_rho)) {
    if (is.null(seat_cluster) || is.null(cluster_rho))
      stop("seat_cluster and cluster_rho go together; pass both or neither")
  }
  use_copula_path <- isTRUE(sim_copula) || !is.null(seat_party_cor)
  if (use_copula_path) {
    if (!is.null(party_draws))
      stop("sim_copula / seat_party_cor requires no party_draws (the per-cell sd must be fixed per seat)")
    L_seat <- NULL
    if (!is.null(seat_party_cor)) {
      if (!is.matrix(seat_party_cor) || is.null(rownames(seat_party_cor)) || is.null(colnames(seat_party_cor)))
        stop("seat_party_cor must be a matrix with party row and column names")
      miss_spc <- setdiff(parties, intersect(rownames(seat_party_cor), colnames(seat_party_cor)))
      if (length(miss_spc))
        stop("seat_party_cor is missing party column(s): ", paste(miss_spc, collapse = ", "))
      spc_m <- seat_party_cor[parties, parties, drop = FALSE]
      storage.mode(spc_m) <- "double"
      if (anyNA(spc_m) || !all(is.finite(spc_m)))
        stop("seat_party_cor must contain only finite values")
      if (max(abs(spc_m - t(spc_m))) > 1e-6)
        stop("seat_party_cor must be symmetric")
      if (max(abs(diag(spc_m) - 1)) > 1e-6)
        stop("seat_party_cor must have unit diagonal")
      spc_m <- 0.5 * (spc_m + t(spc_m)); diag(spc_m) <- 1
      L_seat <- tryCatch(t(chol(spc_m)), error = function(e) stop("seat_party_cor must be positive definite: ", conditionMessage(e), call. = FALSE))
    }
    # Parse 0, 1, or multi-factor seat_cluster into parallel lists (clu_ids, clu_rhos)
    clu_ids <- list(); clu_rhos <- list()
    if (!is.null(seat_cluster)) {
      if (is.matrix(seat_cluster) || is.list(cluster_rho)) {
        if (!is.matrix(seat_cluster) || !is.list(cluster_rho) || ncol(seat_cluster) != length(cluster_rho))
          stop("a multi-factor seat_cluster is a matrix with one column per factor, and cluster_rho a list of the same length")
        if (nrow(seat_cluster) != nseat)
          stop("seat_cluster must have one entry per seat (", nseat, "); got ", nrow(seat_cluster))
        nf <- ncol(seat_cluster)
        rho_m <- base::matrix(0, nf, K, dimnames = list(NULL, parties))
        for (f in seq_len(nf)) {
          r <- cluster_rho[[f]]
          if (is.null(names(r)) || !all(names(r) %in% parties))
            stop("cluster_rho must be named by share columns; not a column: ", paste(setdiff(names(r), parties), collapse = ", "))
          if (anyNA(r) || any(r < 0) || any(r >= 1)) stop("cluster_rho must be in [0, 1)")
          rho_m[f, names(r)] <- r
        }
        if (any(colSums(rho_m) >= 1)) stop("cluster_rho summed over factors must be in [0, 1)")
        scm <- base::matrix(as.integer(seat_cluster), nseat, nf)
        for (f in seq_len(nf)) {
          if (any(rho_m[f, ] > 0) && any(!is.na(scm[, f]))) {
            clu_ids[[length(clu_ids) + 1L]] <- scm[, f]
            clu_rhos[[length(clu_rhos) + 1L]] <- unname(rho_m[f, ])
          }
        }
      } else {
        if (length(seat_cluster) != nseat)
          stop("seat_cluster must have one entry per seat (", nseat, "); got ", length(seat_cluster))
        if (is.null(names(cluster_rho)) || !all(names(cluster_rho) %in% parties))
          stop("cluster_rho must be named by share columns; not a column: ",
               paste(setdiff(names(cluster_rho), parties), collapse = ", "))
        if (anyNA(cluster_rho) || any(cluster_rho < 0) || any(cluster_rho >= 1))
          stop("cluster_rho must be in [0, 1)")
        rho_vec <- stats::setNames(numeric(K), parties); rho_vec[names(cluster_rho)] <- cluster_rho
        sc <- as.integer(seat_cluster)
        if (any(rho_vec > 0) && any(!is.na(sc))) {
          clu_ids[[1L]] <- sc; clu_rhos[[1L]] <- unname(rho_vec)
        }
      }
    }
    Rsh <- base::matrix(0, nseat, K)
    for (fi in seq_along(clu_ids)) {
      ok_f <- which(!is.na(clu_ids[[fi]]))
      if (length(ok_f)) Rsh[ok_f, ] <- Rsh[ok_f, , drop = FALSE] +
        matrix(clu_rhos[[fi]], length(ok_f), K, byrow = TRUE)
    }
    if (any(Rsh >= 1)) stop("cluster_rho summed over active factors must be < 1 for every seat")
    sd_full <- if (!is.null(sd_cell_pre)) sd_cell_pre + 0 else base::matrix(seat_sd_vec, nseat, K, byrow = TRUE)
    # Deterministic separate RNG stream (same idiom as seat_cluster)
    .had <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
    .old <- if (.had) get(".Random.seed", envir = globalenv(), inherits = FALSE) else NULL
    .s4 <- if (!is.null(seed)) as.integer((as.numeric(seed) * 7919 + 15485863) %% .Machine$integer.max)
           else if (.had) as.integer(abs(.old[length(.old) - 1L]) %% .Machine$integer.max) else 15485863L
    set.seed(.s4)
    Z_tot <- base::matrix(0, n_sims, nseat * K)
    for (fi in seq_along(clu_ids)) {
      cid <- clu_ids[[fi]]; rh <- clu_rhos[[fi]]
      ids <- sort(unique(cid[!is.na(cid)])); ci <- match(cid, ids); G <- length(ids)
      ld <- matrix(sqrt(rh), n_sims, K, byrow = TRUE)
      for (g in seq_len(G)) {
        zg <- base::matrix(stats::rnorm(n_sims * K), n_sims, K)
        if (!is.null(L_seat)) zg <- zg %*% t(L_seat)
        zg_ld <- ld * zg
        for (i in which(ci == g)) {
          cols_i <- (i - 1L) * K + seq_len(K)
          Z_tot[, cols_i] <- Z_tot[, cols_i] + zg_ld
        }
      }
    }
    for (i in seq_len(nseat)) {
      zi <- base::matrix(stats::rnorm(n_sims * K), n_sims, K)
      if (!is.null(L_seat)) zi <- zi %*% t(L_seat)
      cols_i <- (i - 1L) * K + seq_len(K)
      Z_tot[, cols_i] <- Z_tot[, cols_i] + zi * matrix(sqrt(1 - Rsh[i, ]), n_sims, K, byrow = TRUE)
    }
    if (.had) assign(".Random.seed", .old, envir = globalenv())
    else rm(".Random.seed", envir = globalenv())
    # Exact Gaussian copula marginal transform through empirical error_q when supplied
    if (has_eq) {
      Q_eq <- ncol(eq)
      for (k in seq_len(K)) {
        cols_k <- seq(k, nseat * K, by = K)
        u <- stats::pnorm(Z_tot[, cols_k, drop = FALSE])
        pos <- u * (Q_eq - 1) + 1
        i0 <- pmin(pmax(floor(pos), 1L), Q_eq)
        i1 <- pmin(i0 + 1L, Q_eq)
        fr <- pos - i0
        qv <- eq[k, ]
        Z_tot[, cols_k] <- qv[i0] + fr * (qv[i1] - qv[i0])
      }
      has_eq <- FALSE
    }
    clu_z <- Z_tot
    clu_load <- sd_full
    storage.mode(clu_load) <- "double"; dimnames(clu_load) <- NULL
    clu_col <- as.integer((seq_len(nseat) - 1L) * K)
    if (!is.null(sd_cell_pre)) {
      sd_cell_pre <- base::matrix(0, nseat, K)
    } else {
      seat_sd_vec <- numeric(K)
    }
    has_clu <- TRUE
  } else if ((is.matrix(seat_cluster) || is.list(cluster_rho)) && !is.null(seat_cluster)) {
    # SEVERAL FACTORS (AUSPOL_SEAT_CLUSTER_COR=both; plans/prereg-seat-type-cor-2026-11-25.md):
    # seat_cluster is a matrix, one column per factor, cluster_rho a list of named vectors in the
    # same order. noise = sd * (sum_f sqrt(rho_f) z_f[cluster_f(i)] + sqrt(1 - sum_f rho_f) z_own).
    # The factors' common parts are summed per seat here into one column block per seat, so the
    # compiled core reads them through its one-factor interface unchanged.
    if (!is.matrix(seat_cluster) || !is.list(cluster_rho) || ncol(seat_cluster) != length(cluster_rho))
      stop("a multi-factor seat_cluster is a matrix with one column per factor, and cluster_rho a list of the same length")
    if (nrow(seat_cluster) != nseat)
      stop("seat_cluster must have one entry per seat (", nseat, "); got ", nrow(seat_cluster))
    nf <- ncol(seat_cluster)
    rho_m <- base::matrix(0, nf, K, dimnames = list(NULL, parties))
    for (f in seq_len(nf)) {
      r <- cluster_rho[[f]]
      if (is.null(names(r)) || !all(names(r) %in% parties))
        stop("cluster_rho must be named by share columns; not a column: ", paste(setdiff(names(r), parties), collapse = ", "))
      if (anyNA(r) || any(r < 0) || any(r >= 1)) stop("cluster_rho must be in [0, 1)")
      rho_m[f, names(r)] <- r
    }
    if (any(colSums(rho_m) >= 1)) stop("cluster_rho summed over factors must be in [0, 1)")
    scm <- base::matrix(as.integer(seat_cluster), nseat, nf)
    act <- which(vapply(seq_len(nf), function(f) any(rho_m[f, ] > 0) && any(!is.na(scm[, f])), logical(1)))
    if (length(act)) {
      if (is.null(sd_cell_pre))
        stop("seat_cluster needs level_sd and no party_draws (the per-cell sd must be fixed per seat)")
      Rsh <- base::matrix(0, nseat, K)
      for (f in act) Rsh[!is.na(scm[, f]), ] <- Rsh[!is.na(scm[, f]), , drop = FALSE] +
        matrix(rho_m[f, ], sum(!is.na(scm[, f])), K, byrow = TRUE)
      .had <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
      .old <- if (.had) get(".Random.seed", envir = globalenv(), inherits = FALSE) else NULL
      .s4 <- if (!is.null(seed)) as.integer((as.numeric(seed) * 7919 + 15485863) %% .Machine$integer.max)
             else if (.had) as.integer(abs(.old[length(.old) - 1L]) %% .Machine$integer.max) else 15485863L
      set.seed(.s4)
      clu_z <- base::matrix(0, n_sims, nseat * K)
      for (f in act) {
        ids <- sort(unique(scm[!is.na(scm[, f]), f])); ci <- match(scm[, f], ids)
        zf <- base::matrix(stats::rnorm(n_sims * length(ids) * K), n_sims, length(ids) * K)
        ld <- matrix(sqrt(rho_m[f, ]), n_sims, K, byrow = TRUE)
        for (i in which(!is.na(ci)))
          clu_z[, (i - 1L) * K + seq_len(K)] <- clu_z[, (i - 1L) * K + seq_len(K)] + ld * zf[, (ci[i] - 1L) * K + seq_len(K)]
        rm(zf)
      }
      if (.had) assign(".Random.seed", .old, envir = globalenv())
      else rm(".Random.seed", envir = globalenv())
      clu_load <- sd_cell_pre + 0; clu_load[rowSums(Rsh) == 0, ] <- 0
      storage.mode(clu_load) <- "double"; dimnames(clu_load) <- NULL
      clu_col <- as.integer((seq_len(nseat) - 1L) * K)
      sd_cell_pre <- sd_cell_pre * sqrt(1 - Rsh)
      has_clu <- TRUE
    }
  } else if (!is.null(seat_cluster) || !is.null(cluster_rho)) {
    if (length(seat_cluster) != nseat)
      stop("seat_cluster must have one entry per seat (", nseat, "); got ", length(seat_cluster))
    if (is.null(names(cluster_rho)) || !all(names(cluster_rho) %in% parties))
      stop("cluster_rho must be named by share columns; not a column: ",
           paste(setdiff(names(cluster_rho), parties), collapse = ", "))
    if (anyNA(cluster_rho) || any(cluster_rho < 0) || any(cluster_rho >= 1))
      stop("cluster_rho must be in [0, 1)")
    rho_vec <- stats::setNames(numeric(K), parties); rho_vec[names(cluster_rho)] <- cluster_rho
    sc <- as.integer(seat_cluster)
    if (any(rho_vec > 0) && any(!is.na(sc))) {
      if (is.null(sd_cell_pre))
        stop("seat_cluster needs level_sd and no party_draws (the per-cell sd must be fixed per seat)")
      ids <- sort(unique(sc[!is.na(sc)]))
      ci <- match(sc, ids)                       # 1..n_clusters, NA = none
      clu_col <- ifelse(is.na(ci), -1L, (ci - 1L) * K)
      clu_load <- sd_cell_pre * matrix(sqrt(rho_vec), nseat, K, byrow = TRUE)
      clu_load[is.na(ci), ] <- 0
      keep <- matrix(sqrt(1 - rho_vec), nseat, K, byrow = TRUE); keep[is.na(ci), ] <- 1
      sd_cell_pre <- sd_cell_pre * keep
      # Separate stream (the coalition-split idiom above): save, draw, restore, so the count's
      # own random numbers are the no-cluster run's and the arm is paired with it draw by draw.
      .had <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
      .old <- if (.had) get(".Random.seed", envir = globalenv(), inherits = FALSE) else NULL
      .s4 <- if (!is.null(seed)) as.integer((as.numeric(seed) * 7919 + 15485863) %% .Machine$integer.max)
             else if (.had) as.integer(abs(.old[length(.old) - 1L]) %% .Machine$integer.max) else 15485863L
      set.seed(.s4)
      clu_z <- base::matrix(stats::rnorm(n_sims * length(ids) * K), n_sims, length(ids) * K)
      if (.had) assign(".Random.seed", .old, envir = globalenv())
      else rm(".Random.seed", envir = globalenv())
      storage.mode(clu_load) <- "double"; dimnames(clu_load) <- NULL
      has_clu <- TRUE
    }
  }
  # STANDING-CANDIDATE TAIL FLOOR (replaces final-2 shrink when > 0): precomputed
  # per-seat step CDF weighted by sqrt(share + 2) over standing candidates only
  # (zero mass on absent parties). Shared identically between R and C++ engines.
  sf_cdf <- base::matrix(0, 0L, 0L); sf_n <- integer(0)
  if (standing_floor > 0) {
    sf_cdf <- base::matrix(-1.0, nseat, K)
    sf_n <- integer(nseat)
    for (i in seq_len(nseat)) {
      st <- if (za) which(!absent_m[i, ]) else which(shares[i, ] > 0)
      if (!length(st)) st <- seq_len(K)
      sf_n[i] <- length(st)
      wt <- sqrt(pmax(shares[i, st], 0) + 2.0)
      cs <- cumsum(wt / sum(wt))
      cs[length(cs)] <- 1.0
      sf_cdf[i, st] <- cs
    }
    storage.mode(sf_cdf) <- "double"
  }
  # CORRELATED ELECTION-WIDE FLOW SHOCKS (flow_cor_rho in (0, 1)): one shared
  # standard normal per (sim, from, to) drawn on a separate RNG stream so the
  # main stream stays untouched and R vs C++ stay byte-identical.
  flow_ez <- base::matrix(0, 0L, 0L)
  f_sr <- if (flow_cor_rho > 0) sqrt(flow_cor_rho) else 0
  f_s1 <- if (flow_cor_rho > 0) sqrt(1 - flow_cor_rho) else 1
  if (flow_cor_rho > 0) {
    .had <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
    .old <- if (.had) get(".Random.seed", envir = globalenv(), inherits = FALSE) else NULL
    .s5 <- if (!is.null(seed)) as.integer((as.numeric(seed) * 7919 + 1999993) %% .Machine$integer.max)
           else if (.had) as.integer((abs(.old[length(.old)]) + 1999993) %% .Machine$integer.max) else 1999993L
    set.seed(.s5)
    flow_ez <- base::matrix(stats::rnorm(n_sims * K * K), n_sims, K * K)
    if (.had) assign(".Random.seed", .old, envir = globalenv())
    else rm(".Random.seed", envir = globalenv())
    storage.mode(flow_ez) <- "double"
  }
  ov_smooth_cpp <- if (is.null(override_smooth)) -1.0 else as.numeric(override_smooth)

  if (engine == "auto") engine <- if (!identical(Sys.getenv("AUSPOL_SIM_ENGINE", "cpp"), "r") &&
                                      is.null(party_draws) && dense_cells &&
                                      shrink_k == 0) "cpp" else "r"
  use_cpp <- engine == "cpp"
  if (use_cpp && (!is.null(party_draws) || !dense_cells)) {
    stop("engine = \"cpp\" cannot take party_draws, or this many parties; use engine = \"r\"")
  }
  if (use_cpp) {
    # DENSE TABLES for the compiled core: one row per (from, alive-set) key,
    # the same keys the R loop computes, filled from the same lookups so the
    # values are identical. The superset rows are the lazily-cached ones,
    # computed here for every key the loop could ask for (>= 2 alive).
    cell_mat <- base::matrix(0, n_slots, K); cell_has <- logical(n_slots)
    for (kk in seq_len(n_slots)) {
      r <- cell_list[[kk]]
      if (!is.null(r)) { cell_mat[kk, ] <- r; cell_has[kk] <- TRUE }
    }
    ss_mat <- base::matrix(0, n_slots, K); ss_has <- logical(n_slots)
    if (!is.null(matrix$superset) && length(matrix$superset)) {
      bits <- bitwShiftL(1L, seq_len(K) - 1L)
      for (from_i in seq_len(K)) for (mask in seq_len(2^K) - 1L) {
        alive_i <- which(bitwAnd(mask, bits) != 0L)
        if (length(alive_i) < 2L) next
        key <- from_i * 2^K + mask
        r <- ss_lookup(from_i, alive_i, key)
        if (!is.null(r)) { ss_mat[key + 1L, ] <- r; ss_has[key + 1L] <- TRUE }
      }
    }
    pool_mat <- do.call(rbind, pool)
    pw_mat <- if (!is.null(pool_pw)) do.call(rbind, pool_pw) else base::matrix(0, 1L, K)
    shift_mode <- if (!is.null(statewide_draws)) 0L else if (is.null(chol_t)) 1L else 2L
    shift_mat <- if (shift_mode == 0L) sweep(statewide_draws, 2L, centre) else base::matrix(0, 1L, K)
    has_level <- !is.null(level_sd)
    sdp <- if (has_level) sd_cell_pre else base::matrix(0, 1L, K)
    spi <- surge_party_idx; spi[is.na(spi)] <- NA_integer_
    # PER-SEAT conditional override, flattened for the compiled core. The
    # shared cell_mat is dense over the whole key space but has NO seat
    # dimension, and a per-seat dense table would be nseat * n_slots * K
    # doubles -- so this crosses as three parallel SPARSE vectors (seat,
    # packed key, row) that the core hashes once on entry.
    #
    # Every skip below exists to keep the two engines identical on input the R
    # loop would never match, rather than to be lenient: the R loop looks the
    # override up by the string it builds itself, so a key it cannot build is
    # dead there and must be dead here too.
    ov_seat <- integer(0); ov_key <- integer(0); ov_mat <- base::matrix(0, 0L, K); ov_sd <- numeric(0)
    if (.cond_override_active) {
      .os <- vector("list", length(conditional_override))
      .okv <- vector("list", length(conditional_override))
      .orw <- vector("list", length(conditional_override))
      .osd <- vector("list", length(conditional_override))
      for (i in seq_along(conditional_override)) {
        co <- conditional_override[[i]]
        if (is.null(co) || !length(co)) next
        nms <- names(co)
        if (is.null(nms)) {
          stop("conditional_override[[", i, "]] has no names; it must be keyed ",
               "\"FROM|A+B+C\" like matrix$conditional")
        }
        keys_i <- integer(0); rows_i <- list(); sds_i <- numeric(0)
        for (j in seq_along(co)) {
          kj <- nms[j]
          # `[[` on a list takes the FIRST exact match, so a repeated key is
          # unreachable in the R engine and must stay unreachable here.
          if (j > 1L && kj %in% nms[seq_len(j - 1L)]) next
          .or <- co[[j]]
          if (is.null(.or)) next          # R falls through to the shared table
          parts <- strsplit(kj, "|", fixed = TRUE)[[1]]
          if (length(parts) != 2L) next
          from_i <- pidx[parts[1]]        # single-bracket: NA, not an error
          surv <- strsplit(parts[2], "+", fixed = TRUE)[[1]]
          # anyDuplicated() is NOT redundant with the round-trip check below,
          # and leaving it out was a real bug (found by review 2026-09-11
          # before this ever ran live). sort() leaves a repeated token adjacent
          # to itself, so "OTH|ALP+ALP+GRN" reconstructs byte-identically and
          # PASSES the round-trip check -- while being a key the R engine can
          # never build, since its own `alive` set is unique by construction.
          # It then corrupts the mask: the bits are combined with sum(), so a
          # repeated bit CARRIES rather than setting. With ALP=1,LNP=2,GRN=3,
          # "ALP+ALP+GRN" gives 1+1+4 = 6, which is exactly the mask of the
          # genuine, different survivor set {LNP,GRN}. The malformed key would
          # silently override a real elimination round in the compiled engine
          # only -- invisible to R, i.e. precisely the divergence the
          # round-trip check exists to prevent. With duplicates rejected here,
          # each party contributes its bit exactly once, so sum() and bitwOr()
          # coincide and the arithmetic below is safe.
          if (is.na(from_i) || !length(surv) || anyDuplicated(surv) ||
              !all(surv %in% parties)) next
          # The R loop builds its key as sort(parties[alive]), so a key written
          # in any other order can never match there.
          if (!identical(kj, paste0(parts[1], "|", paste(sort(surv), collapse = "+")))) next
          mask <- sum(bitwShiftL(1L, unname(pidx[surv]) - 1L))
          # Same positional, full-length-K expansion the R engine does at the
          # override site -- the core indexes the row positionally.
          row <- numeric(K)
          .keep <- intersect(names(.or), parties)
          row[pidx[.keep]] <- pmax(0, .or[.keep])
          keys_i <- c(keys_i, as.integer(unname(from_i) * 2^K + mask))
          rows_i[[length(rows_i) + 1L]] <- row
          # Same order as rows_i, so ov_sd[t] describes ov_mat[t, ].
          .sd1 <- 0
          if (!is.null(conditional_override_sd) && !is.null(conditional_override_sd[[i]])) {
            .sdv <- conditional_override_sd[[i]][[kj]]
            if (!is.null(.sdv) && is.finite(.sdv)) .sd1 <- .sdv
          }
          sds_i <- c(sds_i, .sd1)
        }
        if (!length(keys_i)) next
        .os[[i]] <- rep.int(i - 1L, length(keys_i))
        .okv[[i]] <- keys_i
        .orw[[i]] <- do.call(rbind, rows_i)
        .osd[[i]] <- sds_i
      }
      ov_seat <- as.integer(unlist(.os))
      ov_key <- as.integer(unlist(.okv))
      ov_mat <- do.call(rbind, .orw)
      ov_sd <- as.numeric(unlist(.osd))
      if (is.null(ov_mat)) { ov_seat <- integer(0); ov_key <- integer(0); ov_mat <- base::matrix(0, 0L, K); ov_sd <- numeric(0) }
      # ov_sd[t] must describe ov_mat[t, ]. If these fall out of step the noise
      # lands on the wrong cell and every number downstream still looks
      # plausible -- exactly the silent class of failure this repo keeps
      # relearning, so it is asserted rather than assumed.
      if (length(ov_sd) && length(ov_sd) != nrow(ov_mat)) {
        stop("conditional_override_sd flattened to ", length(ov_sd),
             " values for ", nrow(ov_mat), " override rows; these must agree")
      }
      if (length(ov_seat) != nrow(ov_mat) || length(ov_key) != nrow(ov_mat)) {
        stop("conditional_override flattening produced ", length(ov_seat), " seats, ",
             length(ov_key), " keys and ", nrow(ov_mat), " rows; these must agree")
      }
    }
    core <- seat_sim_core(unname(as.matrix(shares)), as.integer(n_sims), shift_mode,
                          shift_mat, as.numeric(sd_vec), if (is.null(chol_t)) base::matrix(0, 1L, K) else chol_t,
                          as.numeric(seat_sd_vec), has_level, sdp,
                          as.numeric(surge_h), as.integer(spi), as.integer(surge_idx),
                          as.numeric(surge_floor), as.numeric(surge_mu), as.numeric(surge_sd),
                          as.logical(surge_from_zero),
                          cell_mat, cell_has, ss_mat, ss_has,
                          pool_mat, !is.null(pool_pw), pw_mat,
                          as.numeric(FLOW_SD_BY), as.numeric(smooth), as.numeric(fallback_smooth),
                          as.numeric(shrink), ov_seat, ov_key, ov_mat,
                          as.numeric(fallback_flow_sd), as.numeric(ov_sd), isTRUE(keep_fp),
                          has_bo, bo_p, bo_q,
                          has_split, as.integer(split_cls), split_r, as.numeric(split_fv),
                          has_eq, eq, za, absent_m, isTRUE(surge_level),
                          if (has_exhaust) as.numeric(EXHAUST_BY) else numeric(0),
                          has_clu, clu_z, as.integer(clu_col), clu_load, isTRUE(keep_stages),
                          as.numeric(standing_floor), sf_cdf, as.integer(sf_n),
                          as.numeric(ov_smooth_cpp), as.numeric(flow_cor_rho), flow_ez)
    # keep_stages (C++ engine only): per seat, the survivor sets seen with four and with three candidates left, how
    # often, and the mean vote share of each class at that moment ("who comes second", 30 Nov 2026)
    if (isTRUE(keep_stages) && !is.null(core$stages)) {
      .stage <- function(lst) stats::setNames(lapply(lst, function(m) {
        if (!nrow(m)) return(NULL)
        mem <- lapply(as.integer(m[, 1]), function(mask) parties[bitwAnd(mask, bitwShiftL(1L, seq_len(K) - 1L)) > 0])
        data.frame(set = vapply(mem, paste, "", collapse = "+"), p = m[, 2] / n_sims, m[, -(1:2), drop = FALSE],
                   check.names = FALSE, stringsAsFactors = FALSE) |> stats::setNames(c("set", "p", parties))
      }), seat_names)
      stages_out <- list(three = .stage(core$stages$three), four = .stage(core$stages$four))
    }
    wins[] <- core$wins; totals[] <- core$totals
    tcp_winner[] <- parties[core$tcp_w]; tcp_runnerup[] <- parties[core$tcp_r]
    tcp_share[] <- core$tcp_share
    if (isTRUE(keep_fp)) fp_draws[] <- core$fp
    n_fb <- as.integer(core$n_fb); n_tx <- as.integer(core$n_tx)
    n_recipient_fb_draw <- as.integer(core$n_recipient_fb_draw)
    n_bo <- as.integer(core$n_bo)
    lvl_raise <- as.integer(core$lvl_raise); lvl_noop <- as.integer(core$lvl_noop)
  } else {
  # One transfer's destination shares over `tgt`, by the same lookup, smoothing
  # and noise as the count below. Used only by the coalition-split count; the
  # one-candidate count keeps its own inline copy so it is untouched.
  .split_flow <- function(s_idx, i, from, tgt) {
    if (!length(tgt)) return(numeric(0))
    mask <- sum(bitwShiftL(1L, tgt - 1L))
    key <- from * 2^K + mask
    row <- NULL; .ov_sd_hit <- 0; .is_ov <- FALSE
    if (!is.null(conditional_override) && !is.null(conditional_override[[i]])) {
      .ok <- paste0(parties[from], "|", paste(sort(parties[tgt]), collapse = "+"))
      .or <- conditional_override[[i]][[.ok]]
      if (!is.null(.or)) {
        .is_ov <- TRUE
        if (!is.null(conditional_override_sd) && !is.null(conditional_override_sd[[i]])) {
          .s1 <- conditional_override_sd[[i]][[.ok]]
          if (!is.null(.s1) && is.finite(.s1)) .ov_sd_hit <- .s1
        }
        row <- numeric(K)
        .keep <- intersect(names(.or), parties)
        row[pidx[.keep]] <- pmax(0, .or[.keep])
      }
    }
    if (is.null(row)) {
      row <- if (dense_cells) cell_list[[key + 1L]] else
        get0(as.character(key), envir = cells, inherits = FALSE, ifnotfound = NULL)
    }
    got_cell <- !is.null(row)
    if (!got_cell) {
      n_fb <<- n_fb + 1L
      ssr <- ss_lookup(from, tgt, key)
      row <- if (!is.null(ssr)) ssr else if (!is.null(pool_pw)) pool_pw[[from]] else pool[[from]]
    }
    n_tx <<- n_tx + 1L
    w <- row[tgt]; tot <- sum(w)
    u <- 1 / length(tgt)
    sm <- if (!got_cell) max(smooth, fallback_smooth) else if (.is_ov && !is.null(override_smooth)) {
      override_smooth
    } else if (shrink_k > 0) {
      shrink_k / (get_n(key) + shrink_k)
    } else smooth
    p <- if (tot <= 0) rep(u, length(tgt)) else (1 - sm) * (w / tot) + sm * u
    .fsd <- FLOW_SD_BY[[from]]
    if (!got_cell) .fsd <- max(.fsd, fallback_flow_sd)
    if (.ov_sd_hit > 0) .fsd <- .ov_sd_hit
    if (.fsd > 0 && length(tgt) > 1L) {
      if (flow_cor_rho > 0) {
        .zs <- stats::rnorm(length(p), 0, 1)
        .ez <- flow_ez[s_idx, (from - 1L) * K + tgt]
        p <- pmax(0, p + (f_sr * .ez + f_s1 * .zs) * (.fsd / 100))
      } else {
        p <- pmax(0, p + stats::rnorm(length(p), 0, .fsd / 100))
      }
      ps <- sum(p)
      p <- if (ps > 0) p / ps else rep(u, length(tgt))
    }
    p
  }
  for (s in seq_len(n_sims)) {
    shift <- if (is.null(statewide_draws)) {
      if (is.null(chol_t)) stats::rnorm(K, 0, sd_vec)
      else as.vector(chol_t %*% stats::rnorm(K)) * sd_vec
    } else {
      # Deviation of this simulation's statewide result from the central one.
      # Seat shares are already centred, so only the departure is applied.
      statewide_draws[s, ] - centre
    }
    for (i in seq_len(nseat)) {
      # Named `base_v` for readability, not for safety. An earlier version of
      # this comment claimed a local called `base` would endanger this file's
      # base::matrix() calls -- that is wrong. `pkg::name` resolves the literal
      # symbol without an environment lookup, so a local `base` cannot shadow
      # it. Kept the name, corrected the reason: a wrong rationale in a comment
      # is worse than none, because the next editor believes it.
      base_v <- shares[i, ]
      # A per-draw base share for parties whose allocation is uncertain. `shift`
      # still applies on top: the statewide level comes from the draw, this only
      # changes how that level is spread across seats.
      if (!is.null(party_draws)) {
        for (nm in names(party_draws)) base_v[[nm]] <- party_draws[[nm]][s, i]
      }
      # Names dropped HERE, after the by-name substitution above is done with
      # them and before anything downstream (`pp`, `sd_cell`, `v`, ...) uses
      # base_v purely positionally. Profiling found mostattributes<- costing
      # real time in pmin()/pmax() on a NAMED vector, because R re-copies the
      # names attribute through every arithmetic step that follows. Nothing
      # below indexes by party name -- all of it is positional, matched to
      # `parties`/`pidx` at the top of the function.
      base_v <- unname(base_v)
      # PER-CELL sd when level_sd is given: a party at 2% and one at 50% do not
      # deviate by the same number of points. `base_v` is this draw's projected
      # share, so the width tracks the level actually being simulated rather
      # than a fixed prior. NULL keeps seat_sd_vec exactly.
      sd_cell <- if (is.null(level_sd)) seat_sd_vec else if (!is.null(sd_cell_pre)) sd_cell_pre[i, ] else {
        pp <- pmin(pmax(base_v, 0), 100) / 100
        level_sd[1L] + level_sd[2L] * level_mult_vec * sqrt(pp * (1 - pp))
      }
      v <- base_v + shift + if (has_eq) sd_cell * .eq_z(stats::runif(K)) else stats::rnorm(K, 0, sd_cell)
      if (has_clu && clu_col[i] >= 0L) v <- v + clu_load[i, ] * clu_z[s, clu_col[i] + seq_len(K)]
      v[v < 0] <- 0
      if (za) v[absent_m[i, ]] <- 0
      # BREAKOUT MIXTURE: with probability p this cell's share comes from the
      # breakout distribution, the rest of the seat scaled by one factor so the
      # total is unchanged. Same arithmetic, same order, as seat_sim_core.cpp.
      # RNG order: one uniform per eligible cell, in column order, then one
      # more per breakout that fires (vectorised here, the same order there).
      if (has_bo && length(bo_idx[[i]])) for (k in bo_idx[[i]][stats::runif(length(bo_idx[[i]])) < bo_p[i, bo_idx[[i]]]]) {
        .x <- stats::runif(1) * (length(bo_q) - 1)
        .i0 <- floor(.x); .fr <- .x - .i0
        .lo <- bo_q[.i0 + 1]; .hi <- if (.i0 + 2 <= length(bo_q)) bo_q[.i0 + 2] else .lo
        .B <- .lo + .fr * (.hi - .lo)
        .S <- sum(v); .rest <- .S - v[k]
        if (.S > 0 && .rest > 0) {
          .nv <- .B / 100 * .S
          .f <- (.S - .nv) / .rest
          v[-k] <- v[-k] * .f
          v[k] <- .nv
          n_bo <- n_bo + 1L
        }
      }
      # INSURGENCY SURGE. A fat tail, not a wider bell. Symmetric widening of
      # seat_sd was measured across 1.0-2.0 and "barely matters" -- no plausible
      # Gaussian flips a seat a major leads by 30 points, yet that is exactly
      # where the over-confidence lived (federal seats called at 99.9% won
      # 95.7%). Eight of the nine misses above pred_p 0.9999 were a non-major
      # taking a seat called safe for a major.
      #
      # So with probability surge_h the strongest eligible non-major gains
      # N(surge_mu, surge_sd), and everyone else scales down to keep the seat at
      # 100. The count then decides: a surge that falls short LOSES, which is
      # why this is generative rather than an override like `shrink`, and why it
      # imposes no ceiling.
      if (surge_h[i] > 0 && length(surge_idx)) {
        # A named recipient takes the surge regardless of the floor, as long
        # as the class is actually on the ballot here (share > 0); otherwise
        # the default rule below.
        j0 <- surge_party_idx[i]
        # A NAMED recipient at zero share: demoted to the default rule unless
        # surge_from_zero. The floor exists to stop the DEFAULT rule handing a
        # gain to whoever is largest among the near-zero; a class the hazard
        # named from that candidate's own salience is the emergence case, and
        # 275,205 of 3,000,000 fed2022 seat-draws were being demoted, which is
        # Goldstein. docs/plans/prereg-recipient-at-zero-2026-09-07.md.
        if (!is.na(j0) && v[j0] <= 0 && !surge_from_zero) { j0 <- NA_integer_; n_recipient_fb_draw <- n_recipient_fb_draw + 1L }
        cand <- if (!is.na(j0)) j0 else surge_idx[v[surge_idx] >= surge_floor]
        if (length(cand) && stats::runif(1) < surge_h[i]) {
          j <- if (!is.na(j0)) j0 else cand[which.max(v[cand])]
          add <- stats::rnorm(1, surge_mu[i], surge_sd[i])
          if (surge_level) {
            # LEVEL, not gain (AUSPOL_SURGE_LEVEL, R/surge_level.R): the draw is
            # the share the recipient reaches, so a recipient already there
            # gains nothing. Same random number as the gain rule.
            add <- surge_level_gain(v, j, add)
            if (add <= 0) lvl_noop[i] <- lvl_noop[i] + 1L
          }
          if (add > 0) {
            others <- setdiff(seq_len(K), j)
            pool_v <- sum(v[others])
            # Scale the others down by the same factor rather than subtracting a
            # flat amount: a flat subtraction would drive small parties negative
            # and silently redistribute their vote.
            if (pool_v > add) {
              v[others] <- v[others] * (pool_v - add) / pool_v
              v[j] <- v[j] + add
              if (surge_level) lvl_raise[i] <- lvl_raise[i] + 1L
            }
          }
        }
      }
      if (!is.null(fp_draws)) { .fs <- sum(v); if (.fs > 0) fp_draws[s, i, ] <- 100 * v / .fs }
      # COALITION SPLIT: the junior Coalition candidate holds `.jv`, outside
      # the class vector; slot L always holds a live Coalition candidate.
      if (has_split && split_cls[i] > 0L && split_r[s, i] > 0 && v[split_cls[i]] > 0) {
        L <- split_cls[i]; split_f <- split_fv[i]
        .jv <- split_r[s, i] * v[L]; v[L] <- v[L] - .jv; .jal <- TRUE
        alive <- which(v > 0)
        .n0 <- length(alive)   # the one-candidate count's alive set: governs the shrink toss
        .exL <- EXHAUST_BY[[L]]
        while (length(alive) + .jal > 2L) {
          from <- alive[which.min(v[alive])]
          if (.jal && .jv < v[from]) {
            # The junior goes: f to the senior, the rest by the LNP row.
            pot <- .jv
            if (.exL > 0) pot <- pot * (1 - .exL / 100)
            .jv <- 0; .jal <- FALSE
            others <- alive[alive != L]
            p <- .split_flow(s, i, L, others)
            v[L] <- v[L] + split_f * pot
            v[others] <- v[others] + (1 - split_f) * pot * p
          } else if (.jal && from == L) {
            # The senior goes: f to the junior, who takes the slot.
            pot <- v[L]
            if (.exL > 0) pot <- pot * (1 - .exL / 100)
            others <- alive[alive != L]
            p <- .split_flow(s, i, L, others)
            v[others] <- v[others] + (1 - split_f) * pot * p
            v[L] <- .jv + split_f * pot
            .jv <- 0; .jal <- FALSE
          } else {
            pot <- v[from]
            .exr <- EXHAUST_BY[[from]]
            if (.exr > 0) pot <- pot * (1 - .exr / 100)
            alive <- alive[alive != from]
            p <- .split_flow(s, i, from, alive)
            add <- pot * p
            if (.jal) {
              # What the row sends the Coalition, divided by current tallies.
              li <- which(alive == L)
              fr_j <- .jv / (v[L] + .jv)
              .jv <- .jv + add[li] * fr_j
              add[li] <- add[li] * (1 - fr_j)
            }
            v[alive] <- v[alive] + add
            v[from] <- 0
          }
        }
        if (.jal) {
          w <- L; fin <- c(L, L)
          tcp_winner[s, i] <- parties[L]; tcp_runnerup[s, i] <- parties[L]
          tcp_share[s, i] <- max(v[L], .jv) / (v[L] + .jv)
        } else {
          w <- alive[which.max(v[alive])]; fin <- alive
          if (length(alive) == 2L) {
            tcp_winner[s, i] <- parties[w]
            tcp_runnerup[s, i] <- parties[alive[alive != w]]
            tcp_share[s, i] <- v[w] / sum(v[alive])
          }
        }
        if (standing_floor > 0) {
          if (sf_n[i] > 1L && stats::runif(1) < standing_floor) {
            .u2 <- stats::runif(1)
            for (.k in seq_len(K)) {
              if (sf_cdf[i, .k] >= 0 && .u2 <= sf_cdf[i, .k]) { w <- .k; break }
            }
          }
        } else if (shrink[i] > 0 && .n0 > 1L && stats::runif(1) < shrink[i]) {
          w <- fin[sample.int(2L, 1L)]
        }
        wins[i, w] <- wins[i, w] + 1L
        totals[s, w] <- totals[s, w] + 1L
        next
      }
      alive <- which(v > 0)
      while (length(alive) > 2L) {
        from <- alive[which.min(v[alive])]
        pot <- v[from]
        # EXHAUSTION, before `pot` is touched -- votes that exhaust here never
        # existed for the rest of the count, matching distribute_preferences().
        # Positional index into EXHAUST_BY: `from` already indexes `parties`.
        .exr <- EXHAUST_BY[[from]]
        if (.exr > 0) pot <- pot * (1 - .exr / 100)
        alive <- alive[alive != from]
        mask <- sum(bitwShiftL(1L, alive - 1L))
        key <- from * 2^K + mask
        # PER-SEAT override, checked FIRST: `i` is this seat's index, so
        # conditional_override[[i]] is either NULL (this seat uses the
        # shared cell_list/cells table below, unchanged) or a seat-specific
        # dict in matrix$conditional's own shape, keyed the same
        # "FROM|A+B+C" way -- built by looking up the string key, not the
        # packed integer one (the override is small and rarely populated per
        # seat, so a string key on the R-engine's already-slow path costs
        # nothing that matters relative to what the packed integer key saves
        # for the SHARED, much larger table below).
        row <- NULL
        .ov_sd_hit <- 0
        .is_ov <- FALSE
        if (!is.null(conditional_override) && !is.null(conditional_override[[i]])) {
          .ok <- paste0(parties[from], "|", paste(sort(parties[alive]), collapse = "+"))
          .or <- conditional_override[[i]][[.ok]]
          if (!is.null(.or)) {
            .is_ov <- TRUE
            # PER-CELL FLOW UNCERTAINTY, mirroring the compiled core's ov_sd.
            # How much THIS flow actually drifts between elections, fitted by
            # scripts/fit_flow_drift.R. 0 means not supplied and the
            # per-source flow_sd applies unchanged.
            #
            # This lookup MUST sit inside `!is.null(.or)`. The core reads
            # ov_sd only from `it->second`, the row index of an override that
            # was actually found (seat_sim_core.cpp:157-161), so an sd
            # supplied for a key with no matching override row is invisible
            # to it. Outside this branch, R would apply that sd on top of a
            # shared-table or pooled flow while the core applied the ordinary
            # per-source one -- a silent divergence between the two engines
            # on well-formed input to an exported function. Found by the
            # review gate 2026-09-16; see test-seat-sim.R's "sd key with no
            # matching override row" case, which fails on the old ordering.
            if (!is.null(conditional_override_sd) && !is.null(conditional_override_sd[[i]])) {
              .s1 <- conditional_override_sd[[i]][[.ok]]
              if (!is.null(.s1) && is.finite(.s1)) .ov_sd_hit <- .s1
            }
            # Same positional, full-length-K shape the pre-built cell_list
            # rows already have (see the "put(from * 2^K + mask, row)" block
            # above) -- `row[alive]` a few lines down indexes POSITIONALLY,
            # not by name, so a short named vector from the override must be
            # expanded the identical way, not passed through as-is.
            row <- numeric(K)
            .keep <- intersect(names(.or), parties)
            row[pidx[.keep]] <- pmax(0, .or[.keep])
          }
        }
        if (is.null(row)) {
          row <- if (dense_cells) cell_list[[key + 1L]] else
            get0(as.character(key), envir = cells, inherits = FALSE, ifnotfound = NULL)
        }
        got_cell <- !is.null(row)
        row <- if (got_cell) {
          row
        } else {
          n_fb <- n_fb + 1L
          ssr <- ss_lookup(from, alive, key)
          if (!is.null(ssr)) ssr
          else if (!is.null(pool_pw)) pool_pw[[from]] else pool[[from]]
        }
        n_tx <- n_tx + 1L
        w <- row[alive]; tot <- sum(w)
        u <- 1 / length(alive)
        # FALLBACK SMOOTHING. A pooled rate is not a measurement of THIS
        # contest, and renormalising it over the survivors treats it as one.
        # Measured on the SA 2026 case: the pooled ALP rate sends 59.9% to
        # independents, so in a seat with no independent that mass is
        # redistributed across whoever remains as though it described them --
        # and One Nation ends up on 2.9% of Labor preferences where the actual
        # election gave 22.1%.
        #
        # `smooth` already blends toward uniform, but at one fixed weight
        # whether the cell was measured or invented. This applies a HEAVIER
        # blend when there was no conditional cell at all. Default 0 keeps the
        # previous behaviour exactly.
        # shrink_k > 0: a MATCHED conditional cell's smoothing weight becomes
        # data-dependent (shrink_k / (n + shrink_k)) instead of the flat
        # `smooth`, so a well-measured cell (Ballarat's GRN|ALP+LNP, n=672) is
        # barely smoothed and a thin one is smoothed close to (or harder than)
        # the old fixed weight. The POOLED fallback path is untouched --
        # different, already-flagged-dangerous question, not this parameter's.
        sm <- if (!got_cell) {
          max(smooth, fallback_smooth)
        } else if (.is_ov && !is.null(override_smooth)) {
          override_smooth
        } else if (shrink_k > 0) {
          n_cell <- get_n(key)
          shrink_k / (n_cell + shrink_k)
        } else {
          smooth
        }
        p <- if (tot <= 0) rep(u, length(alive)) else (1 - sm) * (w / tot) + sm * u
        # FLOW UNCERTAINTY, per draw. Flows are a FORECAST quantity and the
        # model has always treated them as known: one fixed matrix applied
        # identically in all n_sims draws, so a wrong rate produces the same
        # wrong answer every time and the simulation cannot be uncertain about
        # it. The one-step-ahead error of "mean of the last five" was measured
        # at sd 3.65 points. Default 0 keeps the previous behaviour exactly.
        # Per-source lookup. `parties[from]` is the class being excluded; a
        # scalar flow_sd has no names and applies to every source. `from` is
        # a POSITIONAL index into a vector already expanded to length(parties),
        # so `[[` cannot miss here; never index this by NAME with `[[`, because
        # `[[` on a missing name in an atomic vector THROWS -- the trap
        # CLAUDE.md records where an is.null() guard beside it is dead code.
        .fsd <- FLOW_SD_BY[[from]]
        if (!got_cell) .fsd <- max(.fsd, fallback_flow_sd)
        if (.ov_sd_hit > 0) .fsd <- .ov_sd_hit
        if (.fsd > 0 && length(alive) > 1L) {
          if (flow_cor_rho > 0) {
            .zs <- stats::rnorm(length(p), 0, 1)
            .ez <- flow_ez[s, (from - 1L) * K + alive]
            p <- pmax(0, p + (f_sr * .ez + f_s1 * .zs) * (.fsd / 100))
          } else {
            p <- pmax(0, p + stats::rnorm(length(p), 0, .fsd / 100))
          }
          ps <- sum(p)
          p <- if (ps > 0) p / ps else rep(u, length(alive))
        }
        v[alive] <- v[alive] + pot * p
        v[from] <- 0
      }
      w <- alive[which.max(v[alive])]
      # Computed from the COUNT, before the shrink coin toss below can
      # overrule which index `w` holds -- shrink is a calibration overlay on
      # the recorded winner, not a property of the simulated vote split.
      if (length(alive) == 2L) {
        tcp_winner[s, i] <- parties[w]
        tcp_runnerup[s, i] <- parties[alive[alive != w]]
        tcp_share[s, i] <- v[w] / sum(v[alive])
      }
      # The per-draw calibration shrink (or standing_floor over ALL standing candidates).
      if (standing_floor > 0) {
        if (sf_n[i] > 1L && stats::runif(1) < standing_floor) {
          .u2 <- stats::runif(1)
          for (.k in seq_len(K)) {
            if (sf_cdf[i, .k] >= 0 && .u2 <= sf_cdf[i, .k]) { w <- .k; break }
          }
        }
      } else if (shrink[i] > 0 && length(alive) > 1L && stats::runif(1) < shrink[i]) {
        w <- alive[sample.int(length(alive), 1L)]
      }
      wins[i, w] <- wins[i, w] + 1L
      totals[s, w] <- totals[s, w] + 1L
    }
  }
  }  # end of the R engine

  wp <- expand.grid(seat = seat_names, party = parties,
                    stringsAsFactors = FALSE)
  wp$prob <- as.vector(wins) / n_sims
  lvl <- NULL
  if (surge_level) {
    names(lvl_raise) <- seat_names; names(lvl_noop) <- seat_names
    # SAY WHAT WAS APPLIED: an arm whose rule never fired reads exactly like
    # one with no effect. Draws, not seats, are the unit the rule acts on.
    cat(sprintf("SLV1 surge as LEVEL (AUSPOL_SURGE_LEVEL=1): %d seat-draw(s) raised the recipient, in %d of %d seat(s) with a hazard; %d fired with the recipient already at or above its drawn level (unchanged)\n",
                sum(lvl_raise), sum(lvl_raise > 0L), sum(surge_h > 0), sum(lvl_noop)))
    lvl <- list(surge_level_raised = lvl_raise, surge_level_unchanged = lvl_noop)
  }
  c(list(win_prob = wp[wp$prob > 0, ],
       totals = totals,
       tcp_winner = tcp_winner,
       tcp_runnerup = tcp_runnerup,
       tcp_share = tcp_share,
       fallback_rate = if (n_tx) n_fb / n_tx else NA_real_,
       surge_recipient_fallback = n_recipient_fb,
       surge_recipient_fallback_draws = n_recipient_fb_draw,
       engine = engine,
       fp_draws = fp_draws, stages = if (exists("stages_out", inherits = FALSE)) stages_out else NULL,
       breakout_draws = n_bo,
       coalition_split = split_info, class_split = class_info,
       error_dist = has_eq,
       zero_absent = za), lvl)
}

#' Per-class slope multipliers for [simulate_seat_contests()]
#'
#' Builds the named vector `level_mult` expects, for exactly the parties a seat
#' file carries, from two numbers: one for independents and one for every other
#' non-major. Majors always take 1.
#'
#' Exists so the class definition lives in ONE place. Six callers need it --
#' `fit_seats_full.R` and the five candidate backtest harnesses -- and
#' `CLAUDE.md` records that a parameter wired into four harnesses and missed in
#' the fifth produced numbers that were read as findings for four days. A
#' hand-written class list in six files is six chances to disagree.
#'
#' @param parties Character vector of the share columns, i.e. `colnames(shares)`.
#' @param m_ind Slope multiplier for `IND`.
#' @param m_oth Slope multiplier for every non-major that is not `IND` -- `GRN`,
#'   `ONP`, `OTH`, `OTH_RIGHT` and anything else `classify_party()` emits.
#' @return A named numeric vector over `parties`, or `NULL` when both
#'   multipliers are 1, so the no-op reaches `simulate_seat_contests()` as
#'   `NULL` rather than as a vector of ones.
#' @export
level_mult_for <- function(parties, m_ind = 1, m_oth = 1) {
  if (!length(parties) || anyNA(parties)) {
    stop("parties must be a non-empty character vector", call. = FALSE)
  }
  if (!all(is.finite(c(m_ind, m_oth))) || any(c(m_ind, m_oth) < 0)) {
    stop("m_ind and m_oth must be finite and non-negative", call. = FALSE)
  }
  if (m_ind == 1 && m_oth == 1) return(NULL)
  # MAJORS ARE THE ONLY HARD-CODED LIST, and it matches the one
  # simulate_seat_contests() already uses for surge eligibility. Everything else
  # is whatever the seat file carries, so a new minor party gets m_oth without
  # anyone remembering to add it.
  out <- ifelse(parties == "IND", m_ind,
                ifelse(parties %in% c("ALP", "LNP", "NAT"), 1, m_oth))
  stats::setNames(as.numeric(out), parties)
}
