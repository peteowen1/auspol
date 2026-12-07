# Backtest the candidate-level seat model on the federal corpus.
#
# WHY. Every feature decision made on this model has rested on
# backtest_candidate_vic.R and backtest_candidate_nsw.R -- 166 seats across TWO
# elections. The repo holds seven federal elections with first preferences,
# transfers and declared winners, which is SIX consecutive pairs at ~150
# divisions each. That data has never been pointed at the seat model.
#
# The consequence showed up on 2026-08-20: the seat-swing port came back
# "positive but short of the bar" on an election-clustered standard error with
# ONE degree of freedom. That is not a finding about the port, it is a finding
# about the sample. Six clusters is still small; it is three times what every
# decision so far has had.
#
# NOTHING LEAKS. Each pair swings from the EARLIER election's district first
# preferences, uses the EARLIER election's flow matrix, and is scored against
# the AEC's declared winners for the later one.
#
# ONE DELIBERATE EXCEPTION, gated to !FORECAST_MODE. The default ("oracle")
# path already reads the LATER election's statewide result (`st_b`) as the
# true swing to apply -- that is this harness's whole design, not a leak of
# its own. It also reads the later election's first preferences (`fb`) for
# one further fact: whether ANY independent stood, to zero IND's win
# probability in seats where none did. Nomination is knowable before polling
# day in a real forecast, unlike vote share, so this is a narrower fact than
# the oracle swing already uses -- but there is no actual pre-election
# nomination list in this pipeline, only "IND received a nonzero recorded
# vote in `fb`" as a proxy for it, so it is still target-year data and is
# switched OFF under FORECAST_MODE, whose entire point is not seeing eb yet.
#
# WHAT THIS CANNOT TEST, CORRECTED 2026-08-26. `seat_swing_adjustment()` needs
# `fed_swing` -- how a seat swung at the preceding FEDERAL election -- and the
# federal seat files carry it for ZERO seats. That much is still true.
#
# But "no federal analogue" was wrong twice over. The AEC ships a per-candidate
# `Swing` column in the same first-preferences file this pipeline already
# downloads, for all seven elections; it was being aggregated away, and is now
# carried through by scripts/build_candidacies.R. So the analogue -- a seat's
# own swing at the PREVIOUS federal election, knowable on the night and
# therefore leak-free -- is available.
#
# MEASURED, AND DELIBERATELY NOT WIRED IN. Over 882 seat-elections the prior
# departure predicts the next one with slope **-0.264** (SE 0.033, t = -8.0),
# negative in all six elections: seats REVERT rather than persist.
# SEAT_SWING_COEF is +0.7452, so importing the state-fitted coefficient here
# would apply it with the wrong sign and make the federal forecast worse.
#
# It is also too small to matter: R2 0.068, cutting seat-level error 4.560 ->
# 4.402 points, a 3.5% reduction. And it is concentrated in two elections
# (2013 R2 0.33, 2019 R2 0.24) against near-zero in three others, so the pooled
# slope describes no individual election well. Part of it is regression to the
# mean rather than behaviour, which needs a t-2 baseline to separate.
#
# So this harness still does not test the seat-swing port -- not for want of
# data, but because the predictor has the opposite sign and 3.5% of the error.
#
# Emits BF* codes.

options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
.harness_forecast_mode <- TRUE
# SALIENCE ARM C (expected vote + variance) -- NO LONGER DEFAULTED ON HERE.
# backtest_candidate_fed.R and backtest_candidate_nsw.R used to set
# AUSPOL_SALIENCE_EXPECTED=1 and AUSPOL_SALIENCE_EXP_SD=1 when unset (arm C,
# docs/plans/prereg-salience-expected-and-variance-2026-09-07.md; scoped to
# fed/nsw 2026-09-09, docs/reviews/salience-arm-federal-nsw-scoped-2026-09-09.md).
# Removed 2026-10-03: it made hand runs differ from what the rebuild and the
# ledger score (a rebuild exports the published flags first, so the default never
# fired there). See docs/reviews/fed-nsw-snapshot-gap-2026-10-03.md and
# docs/plans/prereg-salience-fed-nsw-onoff-2026-10-03.md. Both now run at the
# published 0; an explicit AUSPOL_SALIENCE_EXPECTED=1 AUSPOL_SALIENCE_EXP_SD=1
# still selects arm C.
source("scripts/harness_defaults.R")  # published defaults for every unset AUSPOL_* switch; see that file
suppressMessages(library(data.table))

# LEVEL-DEPENDENT SEAT VARIANCE, off by default. AUSPOL_LEVEL_SD="1.10,8.67"
# makes the per-seat deviation sd = a + b*sqrt(p(1-p)) instead of a flat
# seat_sd. Pre-registered in docs/plans/prereg-level-dependent-variance.md;
# unset reproduces the published model exactly.
.level_sd <- local({
  # ADOPTED 2026-08-27. Default ON at the fitted values; AUSPOL_LEVEL_SD="off"
  # reproduces the flat seat_sd exactly. See
  # docs/reviews/level-variance-2026-08-27.md -- federal seats called 99%+ and
  # LOST fall from 23 to 12 over 886 seat-elections, and Brier and log loss
  # improve in every subset on both federal and NSW.
  raw <- Sys.getenv("AUSPOL_LEVEL_SD", "1.10,8.67")
  if (identical(tolower(raw), "off") || !nzchar(raw)) NULL else {
    v <- suppressWarnings(as.numeric(strsplit(raw, ",")[[1]]))
    if (length(v) != 2L || !all(is.finite(v)))
      stop("AUSPOL_LEVEL_SD must be two finite numbers, e.g. 1.10,8.67")
    v
  }
})
cat(sprintf("LV1  level_sd: %s
", if (is.null(.level_sd)) "OFF (flat seat_sd)" else
            sprintf("a=%.2f b=%.2f", .level_sd[1], .level_sd[2])))

# PER-CLASS SLOPE MULTIPLIER, both 1 by default so this is a no-op until an arm
# sets it. AUSPOL_LEVEL_MULT_IND and AUSPOL_LEVEL_MULT_OTH scale level_sd's
# slope for independents and for every other non-major; majors are never
# touched. Pre-registered in docs/plans/prereg-class-specific-variance.md.
#
# WHY IT EXISTS. level_sd above ships ONE curve for every party, and the review
# that adopted it measured that the seats it fixed were not the seats it
# widened: on NSW the calibration slope went 0.565 -> 0.720 across all seats but
# 0.959 -> 1.272 EXCLUDING seats an independent won. The majors were already
# almost right and got widened past 1 anyway.
.level_mult <- local({
  g <- function(v) {
    x <- suppressWarnings(as.numeric(Sys.getenv(v, "1")))
    if (!is.finite(x) || x < 0) stop(v, " must be a finite, non-negative number")
    x
  }
  c(ind = g("AUSPOL_LEVEL_MULT_IND"), oth = g("AUSPOL_LEVEL_MULT_OTH"))
})
# Printed unconditionally, including when it is off. An arm that silently did
# not apply is indistinguishable from an arm that made no difference -- the
# failure CLAUDE.md records under "an experiment that never ran".
cat(sprintf("LV2  level_mult: %s
",
            if (all(.level_mult == 1)) "OFF (one curve for every class)" else
              sprintf("IND x%.2f, other non-major x%.2f",
                      .level_mult[["ind"]], .level_mult[["oth"]])))
# Built per call site from that seat file's own columns, because
# simulate_seat_contests() rejects a name that is not a share column.
.lm <- function(sh) level_mult_for(colnames(sh), .level_mult[["ind"]],
                                   .level_mult[["oth"]])


# ---- other jurisdictions' flows, date-filtered ------------------------------
# Against docs/plans/prereg-qld-flows.md and docs/plans/prereg-wa-flows.md.
# Queensland 2020 and 2024 add 750 exclusion events; Western Australia's seven
# admissible elections add 1,634 and take One Nation's from 198 to 359.
#
# Either may only be used to predict an election held AFTER it. That rule lives
# in pool_configured_flows() rather than in a copy per harness -- there were
# four byte-identical copies, one of which had rotted into a gate that was
# defined and never called, and it is the one rule here that must never be
# wrong. Both sources default OFF.

# Polling day for each federal election, which is what decides what a backtest
# may see. Hand-entered, and the only ones here not covered by the year check
# in EXTERNAL_FLOWS, so they are asserted against their own keys below.
FED_DATE <- c("2007"="2007-11-24",
              "2010"="2010-08-21","2013"="2013-09-07","2016"="2016-07-02",
              "2019"="2019-05-18","2022"="2022-05-21","2025"="2025-05-03")
stopifnot(names(FED_DATE) == format(as.Date(FED_DATE), "%Y"))

# ARM B of docs/plans/prereg-calibration.md. A multiplier on the per-seat
# spread, so the simulation carries more genuine seat-level uncertainty. Default
# 1 reproduces the published behaviour exactly; the run prints what it applied,
# because CLAUDE.md records an experiment whose edit never ran and whose
# byte-identical output read as "this input does not matter".
# ARM B of docs/plans/prereg-calibration.md, and a LIE until 2026-09-06: this
# printed "seat_sd multiplier applied" while applying nothing. simulate_seat_
# contests() computes sd_cell from `level_sd` and IGNORES seat_sd entirely
# whenever level_sd is given (R/seat_sim.R, "PER-CELL sd when level_sd is
# given") -- and level_sd has been ON BY DEFAULT at c(1.10, 8.67) since
# 2026-08-27. So every sweep of AUSPOL_SEAT_SD_MULT run since then measured a
# parameter with no path to the output: mult 1.15 returned log 0.3042 and
# calibration slope 1.781, identical to the baseline in every digit.
#
# The multiplier now scales whichever spread is actually in force, and the
# message says which. Applied to level_sd it scales BOTH terms, keeping the
# shape of the curve and changing only its width.
SEAT_SD_MULT <- as.numeric(Sys.getenv("AUSPOL_SEAT_SD_MULT", "1"))
if (!is.finite(SEAT_SD_MULT) || SEAT_SD_MULT <= 0)
  stop("AUSPOL_SEAT_SD_MULT must be a positive number; got ", SEAT_SD_MULT)
if (SEAT_SD_MULT != 1) {
  if (is.null(.level_sd)) {
    cat(sprintf("CAL  seat_sd multiplier %.2f applied (flat seat_sd path)
", SEAT_SD_MULT))
  } else {
    .level_sd <- .level_sd * SEAT_SD_MULT
    cat(sprintf("CAL  spread multiplier %.2f applied to LEVEL_SD -> a=%.3f b=%.3f (seat_sd is inert here)
",
                SEAT_SD_MULT, .level_sd[1], .level_sd[2]))
  }
}

# OUTPUT FILENAME CARRIES THE CONFIG, and it must. These harnesses used to write
# to one fixed name, so running an experimental arm SILENTLY OVERWROTE the
# baseline it was meant to be compared against. That happened on 2026-08-21: a
# seat_sd sweep overwrote backtest-fed.csv and backtest-vic.csv, and the
# resulting comparison showed a difference of EXACTLY +0.0000 for all six
# federal elections because both arms were the same file. It read as "this
# input does not matter", which is the failure mode CLAUDE.md already records
# for an experiment that never ran.
#
# A default run still writes the plain name, so nothing downstream changes.
# N_SIMS is settable so the federal harness -- six pairs at ~150 divisions --
# can be swept across arms in minutes rather than an hour. Monte Carlo error at
# 5,000 draws is far below the log-score differences under test.
#
# THE ARMS OF ONE ELECTION MUST SHARE IT. A paired comparison between arms is
# valid at any n_sims, but only if both arms of the SAME election used the same
# one; the tag below records it in the filename so a mismatched pair cannot be
# compared by accident.
N_SIMS <- as.integer(Sys.getenv("AUSPOL_N_SIMS", "20000"))
# Forecast mode: statewide vote from the poll trend rather than from the result.
FORECAST_MODE <- identical(Sys.getenv("AUSPOL_FORECAST_MODE", "0"), "1")
# The projection the statewide draws are anchored to, built once. The
# fundamentals prediction is LEAVE-ONE-OUT: fitting on every election and then
# predicting one of them would leak that election's own result into its
# forecast through the prior, which is the same leak as using its polls.
# `actual - loo_errors` is the held-out prediction, and is the pattern
# scripts/compare_backtest_model.R already uses.
if (FORECAST_MODE) {
  .mix <- fread("output/projection-mix.csv", showProgress = FALSE)
  .m   <- fit_fundamentals(build_fundamentals_data(), "@TPP")
  FUND_LOO <- data.table(year = .m$data$year, region = .m$data$region,
                         fund = .m$data$actual - .m$loo_errors)
}


# ARM B/C of docs/plans/prereg-statewide-covariance.md. AUSPOL_PARTY_COR=shrunk
# correlates the parties' statewide deviations instead of drawing them
# independently. Empty (the default) reproduces the previous behaviour exactly.
# THE MATRIX IS CHOSEN PER TARGET, and this harness scores several targets in
# one run, so the matrix cannot be a single value fixed here. Only the MODE is
# read at this point; statewide_cor() is called inside the pair loop. Until
# 2026-09-07 every harness read one all-pairs correlation and scored against
# it, including the pairs that were in the fit, so an election was correlated
# using its own statewide swing. See
# docs/plans/prereg-statewide-cov-loo-2026-09-07.md.
PARTY_COR <- NULL
COR_MODE <- if (Sys.getenv("AUSPOL_PARTY_COR", "") %in% c("", "off")) NULL else
  if (identical(Sys.getenv("AUSPOL_PARTY_COR"), "raw")) "raw" else "shrunk"

# THE HARNESS HAS NEVER PASSED `shrink`. fit_seats_full.R passes SHRINK = 0.10 --
# the per-draw calibration shrink adopted after measuring over-confidence on
# 1,187 seats -- and simulate_seat_contests() defaults it to 0, so every backtest
# figure this repo has quoted was computed WITHOUT it. That is the same
# divergence as statewide_draws, in a second place.
#
# Defaulted to 0 here so nothing changes silently and past runs stay comparable.
# The published value is in the grid of docs/plans/prereg-seat-calibration.md and
# gets measured rather than assumed.
SHRINK <- as.numeric(Sys.getenv("AUSPOL_SHRINK", "0"))
# THE PUBLISHED SIMULATOR'S THREE ARGUMENTS, defined exactly as scripts/fit_seats_full.R does so a backtest scores the
# simulator the forecast ships (standing_floor, override_smooth, flow_cor_rho; inline defaults 0.002 / 0 / 0).
STANDING_FLOOR <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_STANDING_FLOOR", "0.002")))
if (!is.finite(STANDING_FLOOR) || STANDING_FLOOR < 0) STANDING_FLOOR <- 0
.ov_sm_env <- trimws(Sys.getenv("AUSPOL_OVERRIDE_SMOOTH", "0"))
OVERRIDE_SMOOTH <- if (nzchar(.ov_sm_env)) as.numeric(.ov_sm_env) else NULL
FLOW_COR_RHO <- suppressWarnings(as.numeric(Sys.getenv("AUSPOL_FLOW_COR_RHO", "0")))
if (!is.finite(FLOW_COR_RHO) || FLOW_COR_RHO < 0) FLOW_COR_RHO <- 0
if (STANDING_FLOOR > 0) {
  cat(sprintf("CAL  standing-candidate floor %.4f applied (replaces final-2 shrink)\n", STANDING_FLOOR))
} else if (SHRINK > 0) {
  cat(sprintf("CAL  calibration shrink %.2f applied\n", SHRINK))
}
if (!is.null(OVERRIDE_SMOOTH)) cat(sprintf("CAL  override_smooth = %.3f on per-seat flow overrides\n", OVERRIDE_SMOOTH))
if (FLOW_COR_RHO > 0) cat(sprintf("CAL  correlated election-wide flow shocks rho = %.2f\n", FLOW_COR_RHO))

# Per-seat insurgency risk, loaded once. Default OFF, so nothing moves unless
# AUSPOL_INSURGENCY_SHRINK=1 is set.
RISK_FILE <- "output/fed-insurgency-risk.csv"
RISK <- if (identical(Sys.getenv("AUSPOL_INSURGENCY_SHRINK", "0"), "1") &&
            file.exists(RISK_FILE))
  data.table::fread(RISK_FILE, showProgress = FALSE) else NULL
# INSURGENCY SURGE, against docs/plans/prereg-insurgency-surge.md. A fat tail
# rather than a wider bell: with probability SURGE_H the strongest eligible
# non-major gains N(15.6, 6.1) and the count then decides, so a surge that falls
# short loses and no ceiling is imposed. Default 0 leaves every past run
# reproducible.
SURGE_H <- as.numeric(Sys.getenv("AUSPOL_SURGE_H", "0"))

# PER-SEAT SURGE HAZARD FROM SALIENCE, against
# docs/plans/prereg-salience-surge-hazard.md.
#
# A FLAT hazard is the wrong shape, and that is measured rather than assumed:
# docs/reviews/shrink-vs-surge-2026-08-26.md shows the surge helping where
# non-majors emerged (SA's four One Nation seats, NSW's nine independents) and
# costing Brier in WA and Victoria, where they did not. Applying a 5.08% chance
# to every seat adds probability where nothing is happening.
#
# Salience conditions it: high in Curtin and North Sydney, zero in the ~130
# seats where nobody is being searched for. Seats with no salience row fall back
# to SURGE_H, so setting AUSPOL_SURGE_H=0 alongside this means "surge ONLY where
# there is a signal" -- which is the arm worth testing.
SALIENCE_HAZ <- NULL
if (identical(Sys.getenv("AUSPOL_SALIENCE_SURGE", "0"), "1")) {
  hf <- "output/salience-hazard.csv"
  if (!file.exists(hf))
    stop("AUSPOL_SALIENCE_SURGE=1 but ", hf, " is missing; ",
         "run scripts/fit_salience_hazard.R")
  SALIENCE_HAZ <- data.table::fread(hf, showProgress = FALSE)
  cat(sprintf("BF0h salience hazard loaded: %d seats | median %.4f | max %.4f
",
              nrow(SALIENCE_HAZ), stats::median(SALIENCE_HAZ$surge_h),
              max(SALIENCE_HAZ$surge_h)))
}

# ARM SURGE-V2: multi-feature, governed-population-gated hazard replacing
# fit_salience_hazard.R's single-feature (`ratio`), ungated, stale-instrument
# fit. See R/salience_surge.R and docs/plans/prereg-salience-surge-v2.md.
# Computed FRESH per target election below (not loaded from a file), fit on
# every OTHER available election so the target never leaks into its own fit.
SURGE_V2 <- identical(Sys.getenv("AUSPOL_SALIENCE_SURGE_V2", "0"), "1")
SURGE_V2_PAIRS <- list(
  list(election = "fed2010", prev = "fed2007", region = "fed"),
  list(election = "fed2013", prev = "fed2010", region = "fed"),
  list(election = "fed2016", prev = "fed2013", region = "fed"),
  list(election = "fed2019", prev = "fed2016", region = "fed"),
  list(election = "fed2022", prev = "fed2019", region = "fed"),
  list(election = "vic2022", prev = "vic2018", region = "vic"),
  list(election = "nsw2023", prev = "nsw2019", region = "nsw"),
  list(election = "sa2026",  prev = "sa2022",  region = "sa"),
  list(election = "wa2008",  prev = "wa2005",  region = "wa"))
if (SURGE_H > 0)
  cat(sprintf("BF0s surge hazard %.4f, size N(15.6, 6.1), floor 2%%
", SURGE_H))
SMOOTH <- as.numeric(Sys.getenv("AUSPOL_SMOOTH", "0.15"))
stopifnot(is.finite(SHRINK), SHRINK >= 0, SHRINK < 1,
          is.finite(SMOOTH), SMOOTH >= 0, SMOOTH <= 1)
cat(sprintf("CAL  shrink %.2f (published model uses 0.10), smooth %.2f\n",
            SHRINK, SMOOTH))

# THE FLOW FIXES, PORTED. `fallback_smooth` and `flow_sd` were added to the
# South Australian harness on 2026-08-25 and existed NOWHERE ELSE, so setting
# them in the environment for a cross-harness comparison silently did nothing
# here -- an experiment that never ran, reading as an input that does not
# matter. That is the failure CLAUDE.md records under "A fix to one harness is
# a fix to ALL of them", and it recurred in the same session the rule was
# written. Both default to 0, which reproduces the previous behaviour exactly.
FB_SMOOTH <- as.numeric(Sys.getenv("AUSPOL_FALLBACK_SMOOTH", "0"))
SHRINK_K  <- as.numeric(Sys.getenv("AUSPOL_FLOW_SHRINK_K", "0"))    # EXPERIMENTAL, docs/plans/prereg-flow-cell-shrinkage-2026-09-10.md
FLOW_SD   <- as.numeric(Sys.getenv("AUSPOL_FLOW_SD", "0"))  # may be REPLACED per pair by AUSPOL_FLOW_SD_BY_SOURCE
cat(sprintf("BS1f fallback_smooth %.2f | flow_sd %.2f
", FB_SMOOTH, FLOW_SD))

# ARM FINGERPRINT. CAL_TAG names the parameters someone remembered to add, and
# twice now a new one was not: AUSPOL_LEVEL_SD and AUSPOL_DEV_SLOPE both wrote
# over another arm's per-seat output, silently, so a comparison read two copies
# of the same run. This appends a short hash of every AUSPOL_* variable that is
# set, so a NEW parameter cannot repeat that without anyone touching this line.
.arm_fingerprint <- local({
  e <- Sys.getenv()
  e <- e[grepl("^AUSPOL_", names(e)) & nzchar(e)]
  e <- e[!names(e) %in% c("AUSPOL_OUT_SUFFIX", "AUSPOL_STAGE6_START", "AUSPOL_STAGE1_SIMS", "AUSPOL_PUBLISH") & !grepl("^AUSPOL_REBUILD_", names(e))]   # run control, read only by rebuild_forecasts.sh: hashing it (STAGE6_START is a timestamp, REBUILD_ONLY is set on every reuse run) made a reuse run unable to match the files it reuses
  if (!length(e)) "" else {
    s <- paste(sort(paste0(names(e), "=", e)), collapse = ";")
    # md5 of the whole string. The weighted character sum this replaced put nearby settings within a few hundred of
    # each other: on 2026-10-20 sa2022 and sa2010 got the same tag, and since SA's file names carry no election,
    # sa2010 overwrote sa2022's results mid-rebuild (it also ignored everything past 4,000 characters).
    tf <- tempfile(); writeBin(charToRaw(enc2utf8(s)), tf); h <- unname(tools::md5sum(tf)); unlink(tf)
    sprintf("-a%s", substr(h, 1, 6))
  }
})
CAL_TAG <- paste0(
  if (nzchar(Sys.getenv("AUSPOL_FED_PAIRS", ""))) sprintf("-p%s", gsub("[^0-9]", "", Sys.getenv("AUSPOL_FED_PAIRS"))) else "",
  if (!is.null(.level_sd)) sprintf("-lv%s", gsub("[.]", "", paste(format(.level_sd, nsmall=2), collapse="_"))) else "",
  if (identical(Sys.getenv("AUSPOL_SALIENCE_SURGE", "0"), "1")) "-salsurge" else "",
  if (as.numeric(Sys.getenv("AUSPOL_SURGE_H", "0")) > 0)
    sprintf("-surge%s", sub("0[.]", "", format(as.numeric(Sys.getenv("AUSPOL_SURGE_H")), nsmall = 4)))
  else "",
  if (identical(Sys.getenv("AUSPOL_INSURGENCY_SHRINK", "0"), "1")) "-insurg" else "",
  # NO shrink clause here: this file already has one further down, keyed on the
  # SHRINK variable. Adding a second produced "-sh10-...-sh10" in the filename.
  # Victoria and NSW genuinely had none, which is why they needed one added.
  if (as.numeric(Sys.getenv("AUSPOL_ELASTIC_OVER", "0")) != 0)
    sprintf("-el%s", sub("[.]", "", format(as.numeric(Sys.getenv("AUSPOL_ELASTIC_OVER")), nsmall = 1)))
  else "",
  if (as.numeric(Sys.getenv("AUSPOL_FALLBACK_SMOOTH", "0")) != 0)
    sprintf("-fb%s", sub("0[.]", "", format(as.numeric(Sys.getenv("AUSPOL_FALLBACK_SMOOTH")), nsmall = 2)))
  else "",
  if (as.numeric(Sys.getenv("AUSPOL_FLOW_SD", "0")) != 0)
    sprintf("-fsd%s", sub("[.]", "", format(as.numeric(Sys.getenv("AUSPOL_FLOW_SD")), nsmall = 1)))
  else "",
  # FLOW MODEL VARIANT in the fingerprint. Added 2026-09-16 after a federal
  # A/B silently overwrote its own baseline: AUSPOL_FLOW_MODEL_TAG changes
  # which model the run loads but did not change the output filename, so both
  # arms wrote the same file and the second clobbered the first. That is the
  # exact failure CAL_TAG exists to prevent -- this file's own header
  # (backtest_candidate_fed.R, the "seat_sd sweep" note) records a sweep
  # doing it to backtest-fed.csv and backtest-vic.csv on 2026-08-21, where it
  # read as "+0.0000 difference" across all six federal elections. CLAUDE.md
  # carries the general pattern, not that incident.
  # Behaviour-changing switch, so it MUST alter the filename. Added
  # 2026-09-16 -- the third switch in one session to change what a run does
  # without changing what the run is called. CAL_TAG exists for exactly this.
  if (identical(Sys.getenv("AUSPOL_FLOW_CELL_SD", "0"), "1")) "-cellsd" else "",
  # AUSPOL_SD_DEPARTED widens the per-cell sd override to ALP/LNP cells in
  # seats whose previous winner has left the ballot, inside
  # xgb_primary_sd_matrix() (R/xgb_primary_sd_override.R:103) -- so it never
  # appears in this file and a grep of the harness could not see it.
  #
  # THIS IS READABILITY, NOT A BUG FIX, and the commit that added it
  # (d91dc9c) says otherwise. It claimed two arms differing only in this
  # switch would overwrite each other's output file. They would not:
  # .arm_fingerprint above hashes EVERY set AUSPOL_* variable, and
  # apply_published_flags() sets every published switch before it runs, so
  # the baseline hashes to -a614a9d and the SD_DEPARTED arm to -a614adc.
  # Measured 2026-09-16, after the same wrong diagnosis had already been
  # made once that night and corrected by git note on 4456aea. What this
  # line actually buys is a filename that SAYS which arm it is instead of
  # hiding it in an opaque six-character hash -- worth having, and not what
  # was claimed. docs/MODEL-REGISTRY.md marks the switch "UNEXPLAINED --
  # audit this" because its grep only scans the harnesses and
  # fit_seats_full.R, never R/; that gap is real and separate.
  if (identical(Sys.getenv("AUSPOL_SD_DEPARTED", "0"), "1")) "-sddep" else "",
  if (nzchar(Sys.getenv("AUSPOL_FLOW_MODEL_TAG", "")))
    sprintf("-fm%s", Sys.getenv("AUSPOL_FLOW_MODEL_TAG"))
  else "",
  if (as.numeric(Sys.getenv("AUSPOL_PARTY_SD", "1.5")) != 1.5)
    sprintf("-psd%s", sub("[.]", "", format(as.numeric(Sys.getenv("AUSPOL_PARTY_SD")), nsmall = 2)))
  else "",
  if (SEAT_SD_MULT != 1) sprintf("-m%s", format(SEAT_SD_MULT, nsmall = 1)) else "",
  if (identical(Sys.getenv("AUSPOL_SEAT_SWING_PORT", "0"), "1")) "-port" else "",
  if (N_SIMS != 20000L) sprintf("-n%d", N_SIMS) else "",
  # "-corraw" and "-cor" are DIFFERENT correlation matrices. Both used to tag
  # "-cor", so running the raw arm and then the shrunk one wrote the second over
  # the first and a before/after comparison compared an arm with itself. Fixed
  # in nsw/sa/vic and missed here, which is the sister-script trap: patch one
  # copy, grep for the rest.
  # KEYED ON THE SWITCH, NOT ON THE MATRIX. PARTY_COR is now fetched per
  # target, which happens AFTER this tag is built, so testing the matrix
  # here silently dropped "-cor" from every filename while the run still
  # used a correlation -- a file whose name says one arm and whose
  # contents are another, which is the fingerprint failure this tag exists
  # to prevent.
  if (!Sys.getenv("AUSPOL_PARTY_COR", "") %in% c("", "off"))
    (if (identical(Sys.getenv("AUSPOL_PARTY_COR"), "raw")) "-corraw" else "-cor")
  else "",
  if (identical(Sys.getenv("AUSPOL_QLD_FLOWS", "0"), "1")) "-qld" else "",
  if (identical(Sys.getenv("AUSPOL_WA_FLOWS", "0"), "1")) "-wa" else "",
  # The control arm of refusal W1 runs with the flows switched ON and a cutoff
  # that admits nothing. Without this it would write to the same "-wa" name as
  # the real arm and overwrite it -- the baseline-clobbering that has already
  # produced four byte-identical comparisons here.
  if (nzchar(Sys.getenv("AUSPOL_WA_CUTOFF", "")) ||
      nzchar(Sys.getenv("AUSPOL_QLD_CUTOFF", ""))) "-cut" else "",
  if (identical(Sys.getenv("AUSPOL_WA_DROP_3C", "0"), "1")) "-no3c" else "",
  if (identical(Sys.getenv("AUSPOL_WA_DROP_LNP", "0"), "1")) "-nolnp" else "",
  if (FORECAST_MODE) "-fc" else "",
  if (SHRINK != 0) sprintf("-sh%s", sub("0[.]", "", format(SHRINK, nsmall = 2))) else "",
  if (SMOOTH != 0.15) sprintf("-sm%s", sub("0[.]", "", format(SMOOTH, nsmall = 2))) else "", .arm_fingerprint, .code_tag)

# SEED settable so the Monte Carlo error on a reported figure can be measured
# rather than assumed. At 20,000 sims over ~150 divisions the standard error
# on mean log loss is a few thousandths -- enough to matter when comparing
# against an external benchmark at that precision. Default unchanged.
SEED <- as.integer(Sys.getenv("AUSPOL_SEED", "42")); eps <- 1e-6
P <- election_data_path()

PAIRS <- list(
  # fed2007 became forecastable on 2026-09-07, when the AEC's 2004 files were
  # found under a different URL path (see scripts/fetch_preferences_fed.R).
  list(from = 2004, to = 2007),
  list(from = 2007, to = 2010), list(from = 2010, to = 2013),
  list(from = 2013, to = 2016), list(from = 2016, to = 2019),
  list(from = 2019, to = 2022), list(from = 2022, to = 2025))

FP  <- fread(file.path(P, "aec-fed-firstprefs.csv"), showProgress = FALSE)
TX  <- fread(file.path(P, "aec-fed-transfers.csv"), showProgress = FALSE)
WIN <- fread(file.path(P, "aec-fed-winners.csv"), showProgress = FALSE)

# The federal files are already in this repo's party classes, so no
# classify_party() call is needed -- confirmed against the value sets. The
# Coalition fold is kept anyway because a future refetch could reintroduce
# LIB/NAT/CLP and the failure would be silent: those seats would simply never
# match a predicted party.
coal <- function(x) fifelse(x %in% c("NAT", "LIB", "LNP", "CLP"), "LNP", x)

# Per-seat idiosyncratic spread (seat_sd), from AUSPOL_SEAT_SPREAD_SRC (R/prev_seat_swing.R, 2026-10-16).
# "derived" (published): the seat-level swing AT the pair's previous election, from our archived results,
# for EVERY pair (no fallback: a pair that cannot be measured stops the run).
# "anchor": the old behaviour. The seat file of the election being predicted where one exists (2019, 2022,
# 2025); the earlier pairs have no federal seat file and used the MEDIAN of those that do, a LATER
# election's spread, which LEAKS. Reported per pair (BF2) so a pair running on the fallback is visible.
# `quiet` silences the SSP1 line when the call is only building the fallback.
spread_for <- function(yr, swing, quiet = FALSE) {
  if (identical(seat_spread_src(), "derived")) {
    k <- Filter(function(k) k$to == yr, PAIRS_ALL)
    if (length(k) != 1L) stop("SSP2! no unique pair ending ", yr, " for the derived seat spread")
    f <- function() harness_seat_spread("fed", k[[1]]$from, yr, swing)$sd_within
    return(if (quiet) { v <- NULL; utils::capture.output(v <- f()); v } else f())
  }
  s <- tryCatch(as.data.table(load_seats(yr, "fed")), error = function(e) NULL)
  if (is.null(s)) return(NA_real_)
  tryCatch(seat_swing_spread(s, swing)$sd_within, error = function(e) NA_real_)
}

out_all <- list(); seat_sds <- c()
# RESTRICT TO CHOSEN PAIRS. Salience currently exists for fed2022 only, so a
# full six-election run spends ten minutes recomputing five unchanged controls.
# AUSPOL_FED_PAIRS=2022 runs just that pair. Default is every pair, so nothing
# changes unless asked.
.want <- Sys.getenv("AUSPOL_FED_PAIRS", "")
PAIRS_ALL <- PAIRS
if (nzchar(.want)) {
  .keep <- as.integer(trimws(strsplit(.want, ",")[[1]]))
  PAIRS <- Filter(function(k) k$to %in% .keep, PAIRS)
  cat(sprintf("BF0p restricted to %d pair(s): %s
", length(PAIRS),
              paste(vapply(PAIRS, function(k) k$to, numeric(1)), collapse = ", ")))
  if (!length(PAIRS)) stop("AUSPOL_FED_PAIRS matched no pair")
}
for (K in PAIRS) {
  # Arm B default: NULL per pair, so it cannot leak from one pair to the next.
  SD_OVR <- NULL

  # The correlation matrix for THIS pair. Printed with its source, because a
  # silent fallback is the failure this repo keeps finding: a run using a
  # different input from the one its log implies.
  PARTY_COR <- if (is.null(COR_MODE)) NULL else
    statewide_cor(sprintf("fed%d", K$to), mode = COR_MODE)
  if (!Sys.getenv("AUSPOL_PARTY_COR", "") %in% c("", "off"))
    cat(sprintf("COV  fed%d party correlation (%s): cor(ONP,LNP) = %+.2f | %s\n",
                K$to, COR_MODE, PARTY_COR["ONP", "LNP"],
                attr(PARTY_COR, "cor_source")))

  ea <- sprintf("fed%d", K$from); eb <- sprintf("fed%d", K$to)
  fa <- FP[election == ea, .(votes = sum(votes)), by = .(seat, party)]
  fb <- FP[election == eb, .(votes = sum(votes)), by = .(seat, party)]
  # POOL THE TWO MOST RECENT PRIOR ELECTIONS, off by default
  # (AUSPOL_FLOW_PRIORS=2). Flows are built from one prior election, which
  # leaves most exact cells below min_n and sends the rest to a fallback.
  # Audited against every fed2025 exclusion, vote-weighted absolute flow
  # error: one prior 7.66 points, two priors 7.35, three 7.52 -- two is the
  # optimum, and three is worse because older flows have genuinely drifted.
  # LEAKAGE: only elections strictly BEFORE the target are admitted, checked
  # here rather than assumed.
  tx <- TX[election == ea]
  .np <- suppressWarnings(as.integer(Sys.getenv("AUSPOL_FLOW_PRIORS", "1")))
  if (is.finite(.np) && .np > 1L) {
    .yr <- function(e) suppressWarnings(as.integer(sub("^[a-z]+", "", e)))
    cand <- unique(TX$election)
    cand <- cand[grepl("^fed", cand) & .yr(cand) < K$to]
    cand <- cand[order(-.yr(cand))][seq_len(min(.np, length(cand)))]
    stopifnot(all(.yr(cand) < K$to))
    tx <- TX[election %in% cand]
    cat(sprintf("BF0f flows pooled from %d prior election(s): %s
",
                length(cand), paste(sort(cand), collapse = ", ")))
  }
  # LEAKAGE GUARD, asserted on the filtered result AND on its size: an empty
  # table trivially satisfies an all() check, which is the guard-that-cannot-
  # fail pattern CLAUDE.md records.
  # LEAKAGE GUARD, generalised from "== ea" to "strictly before the target"
  # when flows are pooled across priors. Still asserted on the filtered result
  # AND its size: an empty table trivially satisfies an all() check, which is
  # the guard-that-cannot-fail pattern CLAUDE.md records.
  .yrq <- function(e) suppressWarnings(as.integer(sub("^[a-z]+", "", e)))
  stopifnot(nrow(tx) > 100L, all(.yrq(tx$election) < K$to))
  tx <- pool_configured_flows(tx, FED_DATE[[as.character(K$to)]])
  fm <- build_flow_matrix(tx, min_n = 3L)
  # PER-CLASS FLOW POOLING, off by default (AUSPOL_FLOW_POOL_VOLATILE=1).
  # Pooling every class across two prior elections cuts raw flow error
  # (7.66 -> 7.35 points) but WORSENS the seat forecast, because it smooths
  # classes whose flows are stable and where recency is what matters.
  # Volatility differs enormously between classes, and it is measurable from
  # PRIOR elections only -- fed2013-2022, nothing from the target:
  #
  #   ONP 13.59 | ALP 12.82 | LNP 7.92 | OTH_RIGHT 4.88 | OTH 3.55 | IND 3.47 | GRN 0.61
  #   (vote-weighted sd of destination shares across those elections)
  #
  # So average more where the estimate is unstable and stay recent where it
  # is not -- ordinary shrinkage, and the ranking that decides which classes
  # get it uses no information from the election being forecast.
  # TREND-EXTRAPOLATED FLOW CELLS (AUSPOL_FLOW_TREND=w, default 0 = off).
  # build_flow_matrix() averages the elections it is given, so a rate that is
  # MOVING is estimated at the middle of its history and applied at the end of
  # it. Within the exact cell ONP|ALP+GRN+LNP the Coalition share ran 35.5,
  # 45.4, 52.3, 49.7 and then 61.1; OTH_RIGHT to the Coalition ran the other
  # way. Both are trends, which is why this is a general mechanism.
  #
  # Preferred over widening the draw, which was tried first and is monotonically
  # worse (k=0.25 -> 0.3043, k=0.50 -> 0.3051, baseline 0.3042): the residual is
  # a BIAS and symmetric noise around a biased centre only blurs it.
  .ftw <- as.numeric(Sys.getenv("AUSPOL_FLOW_TREND", "0"))
  if (is.finite(.ftw) && .ftw > 0) {
    # NOT `tx`: that is the single most recent prior election, so a trend cannot
    # be fitted from it at all -- the first attempt printed "over 1 prior
    # elections" and returned the matrix unchanged, which is precisely the
    # silent no-op this diagnostic exists to expose. The SLOPE needs the long
    # history even though the LEVEL comes from one election, so the full
    # federal transfer record before K$to is used, and the blend then carries
    # both the slope and the level correction it implies.
    .tprior <- TX[grepl("^fed", TX$election) & .yrq(TX$election) < K$to]
    stopifnot(nrow(.tprior) > 100L, all(.yrq(.tprior$election) < K$to),
              data.table::uniqueN(.tprior$election) >= 3L)
    .before <- fm$conditional[["ONP|ALP+LNP"]]
    .ftc <- Sys.getenv("AUSPOL_FLOW_TREND_CLASSES", "")
    .ftc <- if (nzchar(.ftc)) trimws(strsplit(.ftc, ",")[[1]]) else NULL
    fm <- trend_flow_matrix(fm, .tprior, K$to, weight = .ftw, classes = .ftc)
    .after <- fm$conditional[["ONP|ALP+LNP"]]
    # Print a cell BEFORE and AFTER, unconditionally. An arm that silently did
    # not apply reads exactly like an arm that made no difference.
    cat(sprintf("BF0w flow trend w=%.2f classes=%s over %d prior elections | ONP|ALP+LNP LNP %.1f -> %.1f
",
                .ftw, if (is.null(.ftc)) "ALL" else paste(.ftc, collapse = "+"),
                data.table::uniqueN(.tprior$election),
                if (is.null(.before)) NA_real_ else .before[["LNP"]],
                if (is.null(.after))  NA_real_ else .after[["LNP"]]))
  }

  # PER-SOURCE FLOW UNCERTAINTY (AUSPOL_FLOW_SD_BY_SOURCE=k, default 0 = off).
  # Deliberately NOT nested inside AUSPOL_FLOW_POOL_VOLATILE: that arm moves the
  # point ESTIMATE for a volatile class, was measured at 0.3045 and refused, and
  # this must be testable without it. Same measurement, opposite treatment --
  # leave the estimate alone and widen the DRAW.
  #
  # The claim being made is only that the rate is not known. One Nation's share
  # to the Coalition went 47.4 / 60.4 / 47.6 / 61.6 across federal elections and
  # the direction turns on how-to-vote cards this repo does not hold, so the
  # matrix cannot predict it -- but a fixed matrix asserts full confidence in a
  # number that swings 14 points, and log loss charges for exactly that.
  # flow_sd = k * (vote-weighted sd of that class's destination shares).
  # Measured on fed2013-2022, nothing from the target:
  #   ONP 13.59 | ALP 12.82 | LNP 7.92 | OTH_RIGHT 4.88 | OTH 3.55 | IND 3.47 | GRN 0.61
  .fsd_k <- as.numeric(Sys.getenv("AUSPOL_FLOW_SD_BY_SOURCE", "0"))
  if (is.finite(.fsd_k) && .fsd_k > 0) {
    .yvs <- function(e) suppressWarnings(as.integer(sub("^[a-z]+", "", e)))
    .pri <- unique(TX$election)[grepl("^fed", unique(TX$election))]
    .pri <- .pri[.yvs(.pri) < K$to]          # nothing from the election predicted
    stopifnot(length(.pri) >= 3L, all(.yvs(.pri) < K$to))
    .h <- TX[election %in% .pri, .(v = sum(votes)), by = .(election, from, to)]
    .h[, pct := 100 * v / sum(v), by = .(election, from)]
    .vv <- .h[, .(n_el = .N, sd = stats::sd(pct), mean = mean(pct)), by = .(from, to)]
    .vv <- .vv[n_el >= 3L]
    .cv <- .vv[, .(vol = sum(sd * mean) / sum(mean)), by = from][is.finite(vol)]
    stopifnot(nrow(.cv) > 0L)
    FLOW_SD <- stats::setNames(pmax(0, .fsd_k * .cv$vol), .cv$from)
    # Printed unconditionally and read before the score, per CLAUDE.md: an arm
    # that silently did not apply is indistinguishable from one that did not
    # matter, and that has already cost this repo a full experiment.
    cat(sprintf("BF0u per-source flow_sd (k=%.2f, from %s): %s
", .fsd_k,
                paste(sort(.pri), collapse = "+"),
                paste(sprintf("%s=%.1f", names(FLOW_SD), FLOW_SD), collapse = " ")))
  }
  if (identical(Sys.getenv("AUSPOL_FLOW_POOL_VOLATILE", "0"), "1")) {
    .yv <- function(e) suppressWarnings(as.integer(sub("^[a-z]+", "", e)))
    pri <- unique(TX$election)[grepl("^fed", unique(TX$election))]
    pri <- pri[.yv(pri) < K$to]
    if (length(pri) >= 3L) {
      hist <- TX[election %in% pri, .(v = sum(votes)), by = .(election, from, to)]
      hist[, pct := 100 * v / sum(v), by = .(election, from)]
      vv <- hist[, .(n_el = .N, sd = stats::sd(pct), mean = mean(pct)), by = .(from, to)]
      vv <- vv[n_el >= 3L]
      cls_v <- vv[, .(vol = sum(sd * mean) / sum(mean)), by = from]
      thr <- as.numeric(Sys.getenv("AUSPOL_FLOW_VOL_THRESHOLD", "10"))
      hot <- cls_v[is.finite(vol) & vol > thr, from]
      recent2 <- pri[order(-.yv(pri))][seq_len(min(2L, length(pri)))]
      stopifnot(all(.yv(recent2) < K$to))
      if (length(hot)) {
        fm2 <- build_flow_matrix(TX[election %in% recent2], min_n = 3L)
        swap <- function(a, b) {
          if (is.null(b)) return(a)
          for (nm in names(b)) {
            f <- sub("[|].*$", "", nm)
            if (f %in% hot) a[[nm]] <- b[[nm]]
          }
          a
        }
        fm$conditional <- swap(fm$conditional, fm2$conditional)
        fm$superset    <- swap(fm$superset,    fm2$superset)
        for (f in hot) {
          if (!is.null(fm2$pooled[[f]]))   fm$pooled[[f]]   <- fm2$pooled[[f]]
          if (!is.null(fm2$pairwise[[f]])) fm$pairwise[[f]] <- fm2$pairwise[[f]]
        }
        cat(sprintf("BF0v flows pooled over %s for volatile class(es): %s (threshold %.1f)
",
                    paste(sort(recent2), collapse = "+"),
                    paste(sort(hot), collapse = ", "), thr))
      }
    }
  }

  win <- WIN[election == eb, .(seat, winner = coal(winner))]
  stopifnot(nrow(win) > 100L)

  # NOTIONAL BASELINE FOR A REDISTRIBUTED/NEW SEAT, off by default
  # (AUSPOL_NOTIONAL=1). A seat created by a redistribution has no prior
  # result under its new name, so it is dropped below and never forecast --
  # Bullwinkel at fed2025, and any new Victorian seat in 2026. AE Forecasts
  # called Bullwinkel at 0.748 and was right; on a 150-seat basis that one
  # seat was 85% of our entire remaining log-loss deficit to them.
  # scripts/build_notional_baselines.R reconstructs the prior result on the
  # TARGET election's boundaries from booth-level AEC data (97.3% of fed2022
  # votes map forward). Adding it makes the comparison honest -- it scores a
  # seat we currently get a free pass on -- so it may WORSEN the headline
  # number while removing a real blind spot.
  # ON BY DEFAULT since 2026-09-05 (Pete's call): without it a seat created by
  # a redistribution is silently DROPPED from the forecast, which is a wrong
  # answer rather than a missing one. Set AUSPOL_NOTIONAL=0 to restore the
  # previous drop-the-seat behaviour.
  # MODE "2", new 2026-09-13: apply the notional (redistribution-adjusted)
  # prior to EVERY seat build_notional_baselines.R has one for, not just
  # seats missing entirely. A seat that keeps its name after a boundary
  # change (Tangney, Pearce -- fed2022, same names, different booths) was
  # previously invisible to this mechanism altogether: `missing_seats` is
  # only ever the brand-new-name case, so every continuing redistricted seat
  # used its raw, un-adjusted prior result. Found chasing Tangney/Pearce's
  # AEF misses: the notional prior alone (booth-level respread, leakage-free
  # -- redistributions are known well before polling day) closes 20-29% of
  # the gap on those two seats. See docs/reviews/notional-prior-2026-09-13.md.
  .notional_mode <- Sys.getenv("AUSPOL_NOTIONAL", "1")
  if (.notional_mode %in% c("1", "2") && file.exists("output/notional-baselines.csv")) {
    NB <- fread("output/notional-baselines.csv", showProgress = FALSE)
    NB <- NB[election == eb & prior == ea]
    if (nrow(NB)) {
      if (identical(.notional_mode, "2")) {
        notional_seats <- unique(NB$seat)
        fa <- fa[!seat %in% notional_seats]
        fa <- rbind(fa, NB[, .(seat, party, votes)], fill = TRUE)
        cat(sprintf("BF0n2 notional (redistribution-adjusted) prior REPLACED for %d seat(s)
",
                    length(notional_seats)))
      } else {
        missing_seats <- setdiff(unique(fb$seat), unique(fa$seat))
        add <- NB[seat %in% missing_seats, .(seat, party, votes)]
        if (nrow(add)) {
          cat(sprintf("BF0n notional baseline supplied for %d seat(s): %s
",
                      uniqueN(add$seat), paste(sort(unique(add$seat)), collapse = ", ")))
          fa <- rbind(fa, add, fill = TRUE)
        }
      }
    }
  }
  wide <- dcast(fa, seat ~ party, value.var = "votes", fill = 0)
  mat <- as.matrix(wide[, -1, with = FALSE]); rownames(mat) <- wide$seat
  mat <- 100 * mat / rowSums(mat)
  st_a <- fa[, .(v = sum(votes)), by = party][, setNames(100 * v / sum(v), party)]
  st_b <- fb[, .(v = sum(votes)), by = party][, setNames(100 * v / sum(v), party)]
  # RE-ENTRY PRIOR, docs/plans/prereg-reentry-prior-2026-09-07.md. A class
  # contesting this seat but not the last one has no prior share, so swinging
  # zero forward leaves approximately zero -- 1,418 seat-class rows across the
  # corpus, costing 5.27 points of mean absolute error against 3.25 for the
  # model. Kimberley 2001 is the case: Labor did not stand there in 1996,
  # Carol Martin won it with 42.2%, and the model projected 2.1%.
  REENTRY_CELLS <- attr(reentry_apply_harness(mat, fa, fb, st_b,
                               target = eb,
                               pairs = all_election_pairs(), code = "BF1r"),
                        "reentry")
  # ONE NATION IN DIVISIONS WITH NO HISTORY (AUSPOL_ONP_NEWSEAT_RULE, default "0" = nothing happens
  # here). Recorded now, before any transfer moves a candidate's vote, so "history" means One Nation
  # had a vote in the division at the previous federal election. R/onp_newseat.R.
  ONN_RULE <- onp_newseat_rule()
  .onn_hist <- NULL; .onn_stand <- fb[fb$party == "ONP" & fb$votes > 0, unique(seat)]
  if (ONN_RULE) {
    .onn <- onp_newseat_prepare(mat, st_a, .onn_stand, eb, code = "ONN1")
    mat <- .onn$mat; st_a <- .onn$prev_level; .onn_hist <- .onn$history
  }

  # ---- FORECAST MODE, against docs/plans/prereg-forecast-mode.md -----------
  # Default OFF, in which case the block below is the original: shift each
  # seat by the actual statewide swing, which is the answer.
  #
  # ON, the statewide vector comes from the poll trend as at the day before the
  # election and its uncertainty is carried into the simulation through
  # statewide_draws -- which is what fit_seats_full.R does and what no harness
  # has ever done. That is the point: every calibration figure this repo has
  # quoted describes a tighter variant than the model it ships.
  DEV_SLOPE <- dev_slopes_for(union(colnames(mat), names(st_b)))
  # ARM C: slopes conditional on whether the SAME candidate stands again. A
  # single per-class slope averages two populations that behave nothing alike --
  # IND 0.907 returning against 0.326 new -- so it is wrong for every seat.
  .cond <- Sys.getenv("AUSPOL_DEV_SLOPE_MODE", "") %in% c("conditional", "screened")
  .screened <- identical(Sys.getenv("AUSPOL_DEV_SLOPE_MODE", ""), "screened")
  # Off by default -- measured and refused 2026-09-06 on a federal-only wash
  # (New England gained, Wentworth lost the same amount back). Exposed here so
  # the bigger, corpus-wide measurement (89 departure cases across 19 pairs,
  # 2026-09-13) can be re-run and re-decided, not silently re-shipped.
  .honour_departed <- Sys.getenv("AUSPOL_HONOUR_DEPARTED", "0") %in% c("1", "TRUE", "true")
  .departed_hold <- Sys.getenv("AUSPOL_DEPARTED_HOLD", "0") %in% c("1", "TRUE", "true")   # docs/plans/prereg-departed-hold-fixed-2026-10-04.md
  .succ_on <- departed_successor_mode() != "0"   # docs/plans/prereg-departed-successor-flag-2026-10-07.md
  if (.succ_on && .departed_hold) stop("AUSPOL_DEPARTED_SUCCESSOR holds its own cells; do not combine it with AUSPOL_DEPARTED_HOLD", call. = FALSE)
  .SUCC_RATE <- departed_successor_rates(eb)   # NULL when off: byte-identical
  .GAP_RESTAND <- identical(ind_gap_restand_mode(), "1")   # AUSPOL_IND_GAP_RESTAND (off): IND gap carried only when an earlier IND candidate re-stands (IGR1 lines); prereg-ind-gap-restand-2026-10-25.md
  if (.succ_on) { cat(sprintf("DSR1 departed successor rates (%s): %d seat(s) for %s, held through renormalisation
", departed_successor_mode(), length(.SUCC_RATE), eb)); .departed_hold <- TRUE }
  .hold_min <- as.numeric(Sys.getenv("AUSPOL_DEPARTED_HOLD_MIN_PRIOR", "0"))   # arm B (amendment 2026-10-05): hold only classes with at least this prior seat share
  .returns <- if (.cond) tryCatch(candidate_returns(ea, eb), error = function(e) {
    cat(sprintf("BF1c! conditional slopes unavailable for %s->%s: %s
", ea, eb,
                conditionMessage(e))); NULL }) else NULL
  if (.cond && !is.null(.returns))
    cat(sprintf("BF1c conditional slopes ON %s->%s: %d of %d seat-classes returning
",
                ea, eb, sum(.returns$same), nrow(.returns)))
  # THE BASE VALUE, not just the slope. A returning candidate correctly gets
  # the gentler "same" slope, but that slope was still multiplying the seat's
  # CLASS-level prior vote -- 0% for Orange/IND in 2019, since Philip Donato
  # was registered OTH_RIGHT (Shooters) then, not IND. A five-year sitting
  # member with 49.1% projected near zero because the slope had nothing
  # correct to act on. See personal_prior_vote()'s docs -- this gap was
  # already named in candidate_returns()'s own docstring ("which label they
  # stand under ... belongs to the party swing") and never actually built.
  # MAJOR-PARTY DEFECTOR DISCOUNT, off by default (AUSPOL_DEFECT_DISCOUNT=1).
  # personal_prior_vote() excludes a prior ALP/LNP/NAT registration entirely,
  # so a sitting member who goes independent keeps NO history and is projected
  # off the class-level base -- near zero in a seat with no prior independent.
  # Calare 2025 is the case: Andrew Gee held it for the Nationals, took 39.5%
  # as an independent, and the model gave the seat 0.122 against AE Forecasts'
  # 0.411. Measured over 12 sitting members who did this, retention is 0.284
  # of their major-party vote (sd 0.191); the 5 non-members are unusable
  # (mean 2.32, sd 4.38), so this is restricted to members inside
  # personal_prior_vote(). Estimated leave-one-election-out so the target
  # election never sets its own discount.
  # PORTED to fit_defector_discount() (R/candidate_returns.R) 2026-09-09 --
  # this used to be federal-only (same-region chain, inline, no seat-rename
  # handling), and the other five harnesses hardcoded a frozen 0.282 snapshot
  # of one such run. One function, pooled across all six jurisdictions via
  # all_election_pairs(), leave-target-out, every harness calls it now. See
  # the function's own docs for the before/after numbers.
  .defect <- NULL
  if (identical(Sys.getenv("AUSPOL_DEFECT_DISCOUNT", "0"), "1")) {
    .defect <- tryCatch({
      fd <- fit_defector_discount(eb)
      if (is.null(fd$discount)) {
        cat(sprintf("BF0d! only %d defector case(s) (need >=5); no discount applied\n", fd$n))
        NULL
      } else {
        cat(sprintf("BF0d defector discount %.3f from %d cases (target excluded, pooled all jurisdictions)\n",
                    fd$discount, fd$n))
        fd$discount
      }
    }, error = function(e) {
      cat(sprintf("BF0d! defector-discount fit FAILED, no discount applied: %s\n",
                  conditionMessage(e)))
      NULL
    })
  }
  # SPLIT SLOPE (AUSPOL_SPLIT_SLOPE=1, default OFF -- unset reproduces this
  # harness byte-for-byte). Gives the returning and departed portions of a
  # class's prior vote their own fitted slope instead of one slope chosen by
  # a binary flag. docs/plans/prereg-partial-return-split-slope-2026-09-09.md
  # FITTED CONDITIONAL SLOPES (AUSPOL_FIT_SLOPES=1, default OFF). Replaces the
  # eight hardcoded same/new constants with a leave-this-target-out fit;
  # structure untouched. docs/plans/prereg-fit-conditional-slopes-2026-09-09.md
  .fitsl <- if (identical(Sys.getenv("AUSPOL_DISPERSION_SLOPE", "0"), "1"))
    fit_dispersion_slopes(eb)
  else if (identical(Sys.getenv("AUSPOL_FIT_SLOPES", "0"), "1"))
    fit_conditional_slopes(eb) else NULL
  if (!is.null(.fitsl)) cat(sprintf("FS1  fitted slopes | same %s | new %s
",
    paste(sprintf("%s=%.3f", names(.fitsl$same), .fitsl$same), collapse=" "),
    paste(sprintf("%s=%.3f", names(.fitsl$new),  .fitsl$new),  collapse=" ")))
  # MINOR-TO-MINOR DEFECTOR DISCOUNT reaching base_pred, not just the xgb
  # feature -- docs/reviews/base-pred-blind-to-tonights-fixes-2026-09-16.md.
  # Same shape as major_discount/.defect above.
  .minor_disc <- NULL; .minor_disc_loser <- NULL
  if (identical(Sys.getenv("AUSPOL_MINOR_DEFECT_BASE_PRED", "0"), "1") &&
      !identical(Sys.getenv("AUSPOL_MINOR_DEFECT", "1"), "0")) {  # same outer switch as fit_seats_full.R:959 (audit F20)
    .mfd <- tryCatch(fit_minor_defector_discount(eb), error = function(e) {
      cat(sprintf("BF0n! minor-defector fit FAILED, no discount applied: %s\n", conditionMessage(e)))
      list(discount = NULL, discount_mp = NULL, discount_loser = NULL, n = 0L)
    })
    if (is.null(.mfd$discount)) {
      cat(sprintf("BF0n! only %d minor-defector case(s) (need >=5); no discount applied\n", .mfd$n))
    } else {
      cat(sprintf("BF0n minor-defector discount %.3f from %d cases (target excluded)\n", .mfd$discount, .mfd$n))
      .minor_disc <- .mfd$discount
      # REVISED 2026-09-18: a confirmed sitting-member switcher now gets NO
      # discount (see personal_prior_vote()'s own doc) -- .minor_disc here
      # is only the fallback rate for unknown sitting status.
      if (!is.null(.mfd$discount_loser) && is.finite(.mfd$discount_loser)) {
        .minor_disc_loser <- .mfd$discount_loser
        cat(sprintf("BF0n  two-rate: sitting-member NO DISCOUNT, non-sitting %.3f, unknown-status %.3f\n", .minor_disc_loser, .minor_disc))
      }
    }
  }
  .split <- split_slope_context(ea, eb)
  .own_prev <- if (.cond) tryCatch(personal_prior_vote(ea, eb, major_discount = .defect, minor_discount = .minor_disc, minor_discount_loser = .minor_disc_loser),
                                   error = function(e) {
                                     cat(sprintf("BF1p! personal_prior_vote() FAILED for %s -> %s; class-level bases kept and NO transfer removed: %s\n", ea, eb, conditionMessage(e)))
                                     NULL }) else NULL
  # THE VOTE MOVES WITH THE PERSON: what .own_x() substitutes into the new
  # class below is taken out of the class it came from here (Hunter 2022,
  # Kennedy 2013). remove_transferred_votes() is a no-op when .own_prev is NULL.
  # BY-ELECTION AS THE SEAT BASELINE (AUSPOL_BYELECTION_PRIOR=1): a by-election between the two
  # general elections where both majors stood replaces the seat's prior row (R/byelection_prior.R,
  # external/reference/byelections/byelection-results.csv). docs/plans/prereg-byelection-prior-2026-09-18.md
  if (Sys.getenv("AUSPOL_BYELECTION_PRIOR", "0") %in% c("1", "blend")) {
    mat <- tryCatch(byelection_prior(mat, ea, eb, weight = if (identical(Sys.getenv("AUSPOL_BYELECTION_PRIOR"), "blend")) 0.5 else 1), error = function(e) { cat(sprintf("BF0b! by-election prior FAILED, prior kept: %s\n", conditionMessage(e))); mat })
    .by <- attr(mat, "byelection")
    if (!is.null(.by)) cat(sprintf("BF0b by-election prior: %d seat(s) replaced%s%s\n", length(.by$applied),
                                  if (length(.by$applied)) paste0(" (", paste(.by$applied, collapse = ", "), ")") else "",
                                  if (length(.by$skipped)) paste0("; SKIPPED ", paste(.by$skipped, collapse = ", ")) else ""))
  }
  mat <- remove_transferred_votes(mat, .own_prev)
  mat <- (function(m) {
    # A DEPARTED DEFECTOR'S VOTE GOES HOME (AUSPOL_DEPARTED_ORIGIN: "1" = leave-
    # target-out median share, "mean" = mean). docs/plans/prereg-departed-origin-return-2026-09-18.md
    .dor <- Sys.getenv("AUSPOL_DEPARTED_ORIGIN", "0")
    if (!.dor %in% c("1", "mean")) { if (!.dor %in% c("0", "")) cat(sprintf("BF0o! AUSPOL_DEPARTED_ORIGIN=%s is not a mode (\"1\" or \"mean\") -- treated as OFF\n", .dor)); return(m) }
    .fdo <- tryCatch(fit_departed_origin_return(eb, stat = if (.dor == "mean") "mean" else "median"),
                     error = function(e) { cat(sprintf("BF0o! departed-origin fit FAILED, nothing routed: %s
  ", conditionMessage(e))); NULL })
    if (is.null(.fdo) || is.null(.fdo$frac)) { cat(sprintf("BF0o! departed-origin: %d case(s), no rate fitted, nothing routed
  ", if (is.null(.fdo)) 0L else .fdo$n)); return(m) }
    m2 <- route_departed_origin(m, ea, eb, .fdo$frac)
    .a <- attr(m2, "departed_origin")
    cat(sprintf("BF0o departed-origin share %.3f (shrunk) from %d earlier-election cases: %d routed%s
  ", .fdo$frac, .fdo$n, .a$applied,
                if (length(.a$skipped)) paste0("; SKIPPED ", paste(.a$skipped, collapse = ", ")) else ""))
    m2
  })(mat)
  # MAJOR-PARTY SLOPE TIERS: departed member (AUSPOL_MAJOR_DEPARTED, shipped) and every other
  # ALP/LNP cell (AUSPOL_MAJOR_SLOPE). docs/plans/prereg-major-departed-slope-2026-09-18.md,
  # docs/plans/prereg-major-present-slope-2026-09-18.md
  .MAJDEP <- NULL; .MAJPRES <- NULL
  if (identical(Sys.getenv("AUSPOL_MAJOR_DEPARTED", "0"), "1") || identical(Sys.getenv("AUSPOL_MAJOR_SLOPE", "0"), "1")) {
    .fmd <- tryCatch(fit_major_departed_slope(eb), error = function(e) { cat(sprintf("BF0m! major slope fit FAILED, majors keep slope 1: %s\n", conditionMessage(e))); NULL })
    if (!is.null(.fmd)) {
      if (identical(Sys.getenv("AUSPOL_MAJOR_DEPARTED", "0"), "1")) .MAJDEP <- .fmd$slope
      if (identical(Sys.getenv("AUSPOL_MAJOR_SLOPE", "0"), "1")) .MAJPRES <- .fmd$slope_present
      cat(sprintf("BF0m major slopes, target excluded: departed ALP %.3f (n=%d) LNP %.3f (n=%d) [%s] | present ALP %.3f (n=%d) LNP %.3f (n=%d) [%s]\n",
                  .fmd$slope[["ALP"]], .fmd$n[["ALP"]], .fmd$slope[["LNP"]], .fmd$n[["LNP"]], if (is.null(.MAJDEP)) "off" else "ON",
                  .fmd$slope_present[["ALP"]], .fmd$n_present[["ALP"]], .fmd$slope_present[["LNP"]], .fmd$n_present[["LNP"]], if (is.null(.MAJPRES)) "off" else "ON"))
    }
  }
  .tr <- attr(mat, "transfers"); if (!is.null(.tr)) cat(sprintf("TR1  transfers moved with the person: %d applied%s\n", .tr$applied, if (length(.tr$skipped)) paste0("; SKIPPED ", length(.tr$skipped), ": ", paste(utils::head(.tr$skipped, 5), collapse = ", ")) else ""))
  # Shared with every harness and fit_seats_full.R: own_prev_substitute() (R/candidate_returns.R).
  # A cross-seat credit (AUSPOL_CROSS_SEAT_VOTE) can only RAISE the class base, never lower it.
  .own_x <- function(p, seats, x) own_prev_substitute(.own_prev, p, seats, x)
  # ARM CS: arm C plus the salience screen, protecting the rare emergent that
  # arm C's harsh new-candidate slope crushed. See screened_slopes().
  .permit <- if (.screened) salience_permit_for(eb, ea, "fed") else NULL
  # `permit_tbl`, not `permit`: a parameter whose NAME is literally identical to
  # one of its own data.table columns ("permit") triggers a data.table $-typo
  # check that throws "$ operator is invalid for atomic vectors" -- not an NSE
  # miscompute this time, an outright crash. Confirmed by isolated repro: same
  # body, only the parameter name changed, and the collision is what breaks it.
  # SITTING-MEMBER SLOPE TIER, off by default (AUSPOL_MP_SLOPE=1). A returning
  # MEMBER and a returning also-ran behave differently -- refitted
  # leave-one-election-out over 18 pairs and 6 jurisdictions the gap is 0.122
  # and positive in 18 of 18 folds, so the tier itself is not in doubt.
  #
  # THE VALUES ARE READ FROM DISK, PER TARGET ELECTION, AND THAT IS THE POINT.
  # The first version hard-coded c(IND = 0.954, OTH_RIGHT = 0.954, GRN = 0.994,
  # ONP = 0.610) from an uncommitted fit that had used fed2025's own pair, then
  # scored the result on fed2025 -- a hyperparameter fitted on the election it
  # predicts, which is the leakage hazard CLAUDE.md lists. Re-derived properly
  # (scripts/fit_mp_slope.R), three of those four numbers were wrong:
  #   IND        0.954 shipped vs 0.896 fitted without fed2025 (~2.7 LOO sd high)
  #   GRN        0.994 shipped, but GRN's member slope (1.000) and also-ran
  #              slope (1.023) are indistinguishable -- there is no tier here
  #   ONP        0.610 shipped from ZERO member observations; it is the ONP
  #              also-ran slope (0.617) transcribed into the member row. No One
  #              Nation member has ever personally re-contested in this corpus.
  # output/mp-slope-by-target.csv carries the slopes fitted with each target's
  # own pair removed, and writes NA where there are too few members to fit, so
  # a class with no evidence falls back to the pooled slope instead of being
  # filled with a number that was never measured.
  .MP_SLOPE <- NULL
  if (identical(Sys.getenv("AUSPOL_MP_SLOPE", "0"), "1")) {
    .mpf <- Sys.getenv("AUSPOL_MP_SLOPE_FILE", "output/mp-slope-by-target.csv")
    # AUSPOL_MP_SLOPE_POOL=1: the partially pooled table, the same rule fit_seats_full.R uses
    # (plans/prereg-mp-slope-pool-2026-10-25.md); it replaces AUSPOL_MP_SLOPE_FILE. "0" reads as before.
    .mp_pool <- Sys.getenv("AUSPOL_MP_SLOPE_POOL", "1")
    if (!.mp_pool %in% c("0", "1")) stop('AUSPOL_MP_SLOPE_POOL must be "0" or "1", not "', .mp_pool, '"')
    if (identical(.mp_pool, "1")) {
      .mpf <- "output/mp-slope-pooled.csv"
      cat("MPP1  MP tier read from", .mpf, "(AUSPOL_MP_SLOPE_POOL=1, partially pooled)\n")
    }
    if (!file.exists(.mpf))
      stop("AUSPOL_MP_SLOPE=1 needs ", .mpf, " -- run scripts/fit_mp_slope.R")
    .mpt <- fread(.mpf, showProgress = FALSE)
    # Bare column symbols inside `[` would bind to .mpt's own columns; eb is
    # copied to a differently-named local first. Same trap as everywhere else.
    .tgt <- eb
    .row <- .mpt[.mpt$target == .tgt & is.finite(.mpt$member), ]
    if (!nrow(.row))
      stop("no leave-one-out MP slopes for ", .tgt, " in ", .mpf)
    # GRN is excluded by default: its measured member/also-ran gap is ~0, so a
    # separate member value asserts a distinction the data does not contain.
    # AUSPOL_MP_SLOPE_GRN=1 puts it back for anyone who wants to measure that.
    if (!identical(Sys.getenv("AUSPOL_MP_SLOPE_GRN", "0"), "1"))
      .row <- .row[.row$party != "GRN", ]
    .MP_SLOPE <- stats::setNames(as.numeric(.row$member), .row$party)
  }
  cat(sprintf("BF1m  MP tier: %s
",
              if (is.null(.MP_SLOPE)) "OFF" else
                sprintf("%s | applied to %d seat-classes",
                        paste(sprintf("%s=%.4f", names(.MP_SLOPE), .MP_SLOPE), collapse=" "),
                        if (!is.null(.returns) && "same_mp" %in% names(.returns))
                          sum(.returns$same_mp & .returns$party %in% names(.MP_SLOPE)) else 0L)))
  .fed_slope <- function(p, seats, cond, screened, returns, permit_tbl) {
    if (screened && !is.null(permit_tbl)) {
      pv <- permit_tbl[permit_tbl$party == p, ]
      lut <- .permit_lut(pv)
      pm <- unname(lut[seats])
      # a missing permit row is NOT a permit (NA = silent; 2026-09-20)
      return(screened_slopes(p, seats, returns, pm, same_mp = .MP_SLOPE, major_departed = .MAJDEP, major_present = .MAJPRES, honour_departed = .honour_departed, with_flags = .departed_hold, successor_rate = .SUCC_RATE, gap_restand = .GAP_RESTAND, same = if (is.null(.fitsl)) formals(screened_slopes)$same else .fitsl$same, new = if (is.null(.fitsl)) formals(screened_slopes)$new else .fitsl$new))
    }
    if (cond && !is.null(returns))
      return(conditional_slopes(p, seats, returns, gap_restand = .GAP_RESTAND, same_mp = .MP_SLOPE, major_departed = .MAJDEP, major_present = .MAJPRES, same = if (is.null(.fitsl)) formals(conditional_slopes)$same else .fitsl$same, new = if (is.null(.fitsl)) formals(conditional_slopes)$new else .fitsl$new))
    DEV_SLOPE[[p]]
  }
  cat(sprintf("BF1d  dev slopes: %s%s
",
              if (all(DEV_SLOPE == 1)) "all 1.000 (uniform swing)" else
                paste(sprintf("%s=%.3f", names(DEV_SLOPE), DEV_SLOPE), collapse=" "),
              if (length(attr(DEV_SLOPE, "absent")))
                paste0(" | not contested here: ",
                       paste(attr(DEV_SLOPE, "absent"), collapse=",")) else ""))
  parties <- colnames(mat); shares <- mat
  HELD <- matrix(FALSE, nrow(mat), ncol(mat), dimnames = dimnames(mat))
  # Per-class national LEVEL rescale, so a class whose level was re-forecast
  # (AUSPOL_IND_SALIENCE) also reaches the seats where .own_x() substitutes a
  # returning candidate's OWN prior vote. Without this the uplift is applied
  # to mat[, p] and then discarded in exactly the sitting-independent seats it
  # exists to help -- which is why the harness gain (0.3588 -> 0.3567) was far
  # smaller than the same national level scored in isolation (-> 0.3259).
  lvl_scale <- stats::setNames(rep(1, length(parties)), parties)
  sw_draws <- NULL
  if (FORECAST_MODE) {
    ed <- as.Date(FED_DATE[[as.character(K$to)]])
    fr <- FUND_LOO[year == K$to & region == "fed", fund]
    # AUSPOL_FUND_TIME_FORWARD (default 1): earlier elections only.
    .mix_k <- .mix
    if (identical(Sys.getenv("AUSPOL_FUND_TIME_FORWARD", "1"), "1")) {
      fr <- fundamentals_tf("fed", K$to)
      .mix_k <- projection_mix_tf("fed", K$to)
      cat(sprintf("BF0f time-forward statewide: fundamentals %.2f, day-before trend weight %.2f
",
                  fr, .mix_k$w[.mix_k$horizon == 1]))
    }
    if (length(fr) != 1L || !is.finite(fr)) {
      stop("No leave-one-out fundamentals prediction for fed", K$to,
           ". Anchoring to a projection built on this election's own result ",
           "would be the same leak as using its polls.")
    }
    # One day out. project_result() blends trend and fundamentals by horizon,
    # so the horizon must be the real one rather than a convenient default.
    tpp_fn <- function(trend_tpp) {
      pj <- project_result(trend_tpp, fr, .mix_k, horizon = 1L)
      list(mean = pj$mean, sd = pj$sd)
    }
    FC <- statewide_draws_as_at("fed", K$to, as_at = ed - 1, election_date = ed,
                                parties = parties, n_sims = N_SIMS, seed = SEED,
                                tpp_target = tpp_fn, fp_extra_sd = fp_extra_sd_env())
    if (is.null(FC)) {
      stop("No trend could be fitted for fed", K$to, " at ", as.character(ed - 1),
           ". A thin cycle must be reported, not silently scored as if the ",
           "forecast had succeeded.")
    }
    # A party under the poll-inclusion floor (no national series -- true for
    # IND always, since no pollster publishes an independent voting-intention
    # figure) has no forecast level OF ITS OWN, only inside the fitted OTH.
    # DELETING that party's column, as this used to do, does not just fold its
    # VOTE into OTH -- it removes the class from the simulation entirely, so
    # the model can never output "IND wins" for any seat, no matter how safe.
    # Measured: fed2025 forecast-mode log loss 1.2914, with 71.8% of it coming
    # from 10 sitting independent MPs (Ryan, Chaney, Daniel, Scamps, Tink,
    # Steggall, Spender, Wilkie, Haines, Katter) simply being re-elected and
    # scoring EXACTLY zero probability -- not unlikely, structurally
    # impossible, since IND was not a column to win.
    #
    # fit_seats_full.R (the PUBLISHED model) never had this bug: it RESCALES
    # an unmodelled class to the forecast's aggregate OTH total instead of
    # deleting it, keeping IND as its own simulateable column
    # (scripts/fit_seats_full.R:522-557). Ported here, so the backtest this
    # repo measures itself against AE Forecasts with is the same mechanism as
    # what actually ships.
    sw_draws <- FC$draws
    st_fc <- colMeans(sw_draws)
    unmodelled <- character(0)
    if (length(FC$folded) && "OTH" %in% parties) {
      unmodelled <- FC$folded
      bucket <- c(unmodelled, "OTH")
      # A FOLDED CLASS MAY NOT HAVE CONTESTED THE PRIOR ELECTION. `st_a[name]`
      # returns NA for a missing name, and NA then propagates through the split
      # ratio into the draws, making that party's entire statewide-draw column
      # NA for every simulation. R/forecast_statewide.R was fixed for this on
      # 2026-09-11 after vic2022 (One Nation folded, did not stand in vic2018)
      # produced an NA statewide -- and the fix was NOT ported here, which is
      # the "a fix to one harness is a fix to ALL of them" rule failing in the
      # same session that wrote it down. Found by the review gate, 2026-09-11.
      #
      # `st_a[["OTH"]]` is the same trap a second time: `[[` on a missing name
      # in an atomic vector THROWS rather than returning NA, so a prior
      # election with no OTH share would kill the run outright.
      prior_sh <- vapply(bucket, function(p) {
        v <- st_a[p]
        if (length(v) != 1L || !is.finite(v)) 0 else unname(v)
      }, numeric(1))
      base_share <- sum(prior_sh)
      scale_to <- if (isTRUE(base_share > 0)) st_fc[["OTH"]] / base_share else 1
      ratio <- stats::setNames(
        if (isTRUE(base_share > 0)) prior_sh / base_share
        else rep(1 / length(bucket), length(bucket)),
        bucket)
      # AUSPOL_BUCKET_SPLIT: the per-candidate model's split, shared with
      # R/forecast_statewide.R. Reaches the draws here AND the level below,
      # where the pinning otherwise scales every class by one factor.
      cand_ratio <- candidate_bucket_ratio(paste0("fed", K$to), bucket)
      if (!is.null(cand_ratio)) ratio <- cand_ratio
      # EVERY DRAW, not just the point estimate. simulate_seat_contests()
      # requires statewide_draws to cover every column in `parties` or it
      # errors, so an unmodelled class needs its own draw column, not just a
      # target level. There is no genuine trend-model draw for it -- no
      # pollster publishes an independent series -- so each simulated OTH
      # draw is SPLIT by the PRIOR election's ratio within this bucket,
      # preserving that draw's total (the ratios sum to 1) and giving
      # IND/OTH_RIGHT variation correlated with, not independent of, OTH's
      # own uncertainty -- the most this data supports. oth_draw is already
      # on the CURRENT (forecast) scale, so it is split by ratio only, not
      # multiplied by scale_to again -- scale_to converts a PRIOR-election
      # level to a forecast one, and oth_draw already is one.
      # FOLD INTO THE BUCKET, THEN REPLACE IN PLACE. Until 2026-09-11 this
      # cbind()ed new columns for the folded classes -- but
      # statewide_draws_as_at() already returns a column for EVERY party in
      # `parties`, folded ones included, so the result had 9 columns for 7
      # parties with IND and OTH_RIGHT appearing twice. `sw_draws[, "IND"]`
      # takes the FIRST match, which was the raw near-zero column, so the
      # rescale this block exists to perform never reached the simulation and
      # the very bug the comment above describes as fixed was still live.
      # Verified by assertion before the fix, not inferred.
      #
      # The fold must also come first: a folded class is not exactly zero in
      # the raw draws (fallback_sd noise, then row renormalisation), so
      # overwriting its column without adding it in first deletes that share
      # and the statewide stops summing to 100.
      oth_draw <- sw_draws[, "OTH"]
      for (p in unmodelled) oth_draw <- oth_draw + sw_draws[, p]
      for (p in unmodelled) sw_draws[, p] <- oth_draw * ratio[[p]]
      sw_draws[, "OTH"] <- oth_draw * ratio[["OTH"]]
      # PROBE, added 2026-09-11 while extracting this block into
      # R/forecast_statewide.R. statewide_draws_as_at() returns a column for
      # EVERY party in `parties`, folded ones included, so this cbind may be
      # producing a matrix with two columns of the same name -- after which
      # sw_draws[, "IND"] silently takes whichever comes first. Asserted rather
      # than assumed either way, because it decides whether this harness's
      # forecast-mode numbers mean what they say.
      if (anyDuplicated(colnames(sw_draws))) {
        cat(sprintf("BF0!! DUPLICATE statewide draw columns after the fold: %d columns for %d parties -- %s\n",
                    ncol(sw_draws), length(parties),
                    paste(colnames(sw_draws)[duplicated(colnames(sw_draws))], collapse = ", ")))
      } else {
        cat(sprintf("BF0  statewide draw columns after the fold: %d, no duplicates\n", ncol(sw_draws)))
      }
      # THE LEVEL, separately from the draws' spread. simulate_seat_contests()
      # centres statewide_draws on ITS OWN column means internally (each
      # draw's contribution is `draw - colMeans(draws)`), so the draws above
      # only need to supply a reasonable SHAPE of uncertainty -- the actual
      # level for dev_slope()'s `prev`/`level_now` is set explicitly here,
      # matching fit_seats_full.R's own choice for an unmodelled class: no
      # separately-implied statewide movement beyond the rescale itself,
      # i.e. level_prev == level_now (mirrors `tgt <- a22[[p]] * scale_to`
      # used for both arguments at fit_seats_full.R:550-551).
      # TREND DRIFT FOR AN UNMODELLED CLASS, off by default
      # (AUSPOL_IND_TREND=1). `scale_to` pins a folded class to the PRIOR
      # election's share of the minor bucket, so it can never GROW -- it only
      # moves with the bucket. Independents are not stationary: nationally
      # 2.22, 2.52, 1.40, 4.66, 3.70, 5.54, 7.52 across fed2007-2025, up in
      # five of the last six. In fed2025 they rose 5.54 -> 7.52 (+36%) while
      # this pinning forecast 5.23, i.e. 30% low, applied to every independent
      # in every seat -- and those are exactly the seats where this model
      # loses log loss to AE Forecasts.
      #
      # A linear trend fitted on the PRIOR elections only (never the target)
      # predicts 5.68 for 2025. That is short of the true 7.52 but well above
      # the pinned 5.23, and it uses nothing a forecaster lacks. Measured on
      # fed2025: 5.23 -> log 0.3587, trend 5.68 -> 0.3473, true 7.52 -> 0.3225.
      #
      # Fitted per class across every earlier election of this region, and
      # only applied when there are 4+ prior points and the fit is upward --
      # a downward extrapolation of a floor-bounded minor vote is not a
      # forecast, it is an artefact.
            # Classes whose level has already been set by the salience model below,
      # so the pinning loops afterwards must NOT scale them a second time.
      done_lvl <- character(0)
      # SALIENCE-PREDICTED NATIONAL LEVEL for a folded class, off by default
      # (AUSPOL_IND_SALIENCE=1). Scored against
      # docs/plans/prereg-nonmajor-bloc-level.md.
      #
      # `scale_to` pins a folded class to the PRIOR election's share of the
      # minor bucket, so it cannot grow. Independents went 5.54 -> 7.52
      # nationally in 2025 while this pinning said 5.23, and that error lands
      # on every independent in every seat.
      #
      # Predicts the class's national level from PRE-ELECTION observables:
      # seats contested (known at nomination close) and aggregate campaign
      # salience (output/salience-v6.csv). Fitted leave-one-election-out --
      # the target election never enters its own fit.
      #
      # IND ONLY, by refusal R3 of the pre-registration: the same model is
      # WORSE than predicting the mean for OTH_RIGHT (LOO RMSE 2.358 vs
      # 2.108), which is the class a naive trend already broke. Measured LOO
      # RMSE: IND 0.426 against a 1.977 mean-baseline and 1.136 for a
      # year-only model, so it is not merely a time trend (refusal R1).
      #
      # fed2025 seat log loss: pinned 0.3516 -> predicted 0.3259, accuracy
      # 84.7% -> 86.7%.
      if (identical(Sys.getenv("AUSPOL_IND_SALIENCE", "0"), "1")) {
        SAL_F <- file.path("output", "salience-v6.csv")
        if (file.exists(SAL_F)) {
          SV <- fread(SAL_F, showProgress = FALSE)
          SV[, yr := suppressWarnings(as.integer(sub("^[a-z]+", "", election)))]
          # FIT ON THE BASIS THE SALIENCE CORPUS USES, then apply as a RATIO.
          # output/candidacies.csv and aec-fed-firstprefs.csv DISAGREE about
          # which candidates are independents: the Nick Xenophon Team is IND
          # in the first and not the second, which alone is the whole 2016
          # gap (2.81 vs 4.66, and NXT was 1.85% of the national vote).
          # salience-v6.csv inherits candidacies.csv's classification, so
          # fitting its salience against FP's levels mixes two definitions.
          # Fitting on candidacies and applying the predicted-to-pinned RATIO
          # keeps the units consistent and is invariant to which basis the
          # harness itself uses. The classification split is a real defect in
          # its own right and is NOT fixed here.
          CB <- tryCatch(fread("output/candidacies.csv", showProgress = FALSE),
                         error = function(e) NULL)
          if (is.null(CB)) CB <- FP[, .(year = NA_integer_)][0]
          natl <- CB[region == "fed", .(v = sum(votes)), by = .(yr = year, party)]
          natl[, lvl := 100 * v / sum(v), by = yr]
          nsts <- CB[region == "fed", .(n_seats = uniqueN(seat)), by = .(yr = year, party)]
          sj <- SV[grepl("^fed", election), .(sum_jump = sum(jump, na.rm = TRUE)),
                   by = .(yr, party)]
          for (p in intersect(unmodelled, "IND")) {
            Dd <- merge(merge(natl[party == p, .(yr, lvl)],
                              nsts[party == p, .(yr, n_seats)], by = "yr"),
                        sj[party == p, .(yr, sum_jump)], by = "yr")
            tr <- Dd[yr != K$to]
            te <- Dd[yr == K$to]
            prev_lvl <- Dd[yr == K$from, lvl]
            if (nrow(tr) >= 5L && nrow(te) == 1L && length(prev_lvl) == 1L) {
              fit <- stats::lm(lvl ~ n_seats + sum_jump, data = tr)
              pred_cb <- unname(stats::predict(fit, te))
              # RATIO against what pinning would say ON THE SAME BASIS.
              pinned_cb <- prev_lvl * scale_to
              ratio <- if (is.finite(pinned_cb) && pinned_cb > 0) pred_cb / pinned_cb else NA_real_
              cur <- st_a[[p]] * scale_to
              pred <- cur * ratio
              # R5: refuse a downward correction to a floor-bounded minor vote.
              if (is.finite(pred) && pred > cur) {
                cat(sprintf("BF0s fed%d %s: pinned %.2f -> salience-predicted %.2f (ratio %.3f, LOO on %d elections)
",
                            K$to, p, cur, pred, ratio, nrow(tr)))
                sp <- pred / st_a[[p]]
                mat[, p] <- mat[, p] * sp; st_a[[p]] <- st_a[[p]] * sp
                # AND THE DRAWS. sw_draws[, p] was built as oth_draw * the
                # PRIOR election's ratio, so without this the point estimate
                # moves to the re-forecast level while its uncertainty stays
                # scaled to the pinned one -- the same class described two
                # different ways in the same object.
                # OWN UNCERTAINTY, not OTH's. sw_draws[, p] is built as
                # oth_draw * ratio, i.e. a deterministic multiple of OTH --
                # so a class re-forecast by a DIFFERENT model still carried
                # OTH's poll spread, perfectly correlated, and none of its
                # own. The salience model's error is measured (leave-one-
                # election-out RMSE, computed here from the same fit), so use
                # that, centred on the prediction. Falls back to the old
                # rescale if the LOO residuals cannot be formed.
                if (p %in% colnames(sw_draws)) {
                  loo_res <- tryCatch(sapply(tr$yr, function(yy) {
                    f2 <- stats::lm(lvl ~ n_seats + sum_jump, data = tr[yr != yy])
                    unname(stats::predict(f2, tr[yr == yy])) - tr[yr == yy, lvl]
                  }), error = function(e) NULL)
                  sd_lvl <- if (!is.null(loo_res) && length(loo_res) >= 3L &&
                                is.finite(stats::sd(loo_res)))
                    sqrt(mean(loo_res^2)) else NA_real_
                  if (is.finite(sd_lvl) && sd_lvl > 0) {
                    cat(sprintf("BF0s fed%d %s: statewide draws from the level model's own LOO RMSE %.3f (was OTH-locked)
",
                                K$to, p, sd_lvl))
                    sw_draws[, p] <- pmax(0, stats::rnorm(nrow(sw_draws), pred, sd_lvl))
                  } else {
                    sw_draws[, p] <- sw_draws[, p] * sp
                  }
                }
                if (p %in% names(lvl_scale)) lvl_scale[[p]] <- sp
                done_lvl <- c(done_lvl, p)
              }
            }
          }
        }
      }
      # Scale one minor class to its forecast level. Default: MULTIPLY the prior matrix column and its level (every
      # seat loses the same fraction). AUSPOL_MINOR_ADDITIVE_FED="1" (off, measured neutral 2026-10-25; plans/prereg-minor-additive-2026-10-25.md):
      # keep both and record the scaled level as the class's target, so dev_slope() moves each seat by POINTS, as
      # the five state harnesses and AUSPOL_MINOR_ADDITIVE in fit_seats_full.R do.
      .minor_add <- identical(Sys.getenv("AUSPOL_MINOR_ADDITIVE_FED", "0"), "1")
      .add_tgt <- list()
      .scale_class <- function(p, k) {
        if (.minor_add) .add_tgt[[p]] <<- st_a[[p]] * k
        else { mat[, p] <<- mat[, p] * k; st_a[[p]] <<- st_a[[p]] * k }
      }
      if (identical(Sys.getenv("AUSPOL_IND_TREND", "0"), "1")) {
        for (p in setdiff(unmodelled, done_lvl)) {
          hist <- FP[election != eb & party == p,
                     .(v = sum(votes)), by = election]
          tot <- FP[election != eb, .(tv = sum(votes)), by = election]
          h <- merge(hist, tot, by = "election")[, pct := 100 * v / tv]
          h[, yr := as.integer(sub("^[a-z]+", "", election))]
          h <- h[yr < K$to][order(yr)]
          if (nrow(h) >= 4L) {
            fit <- stats::lm(pct ~ yr, data = h)
            pred <- unname(stats::predict(fit, data.frame(yr = K$to)))
            cur <- st_a[[p]] * scale_to
            if (is.finite(pred) && pred > cur) {
              cat(sprintf("BF0t fed%d %s: pinned %.2f -> trend %.2f (%d prior elections)
",
                          K$to, p, cur, pred, nrow(h)))
              scale_p <- pred / st_a[[p]]
              mat[, p] <- mat[, p] * scale_p; st_a[[p]] <- st_a[[p]] * scale_p
              next
            }
          }
          .scale_class(p, scale_to)
        }
      } else if (!is.null(cand_ratio)) {
        # Per-class level from the candidate split: the bucket's forecast total
        # (base_share * scale_to) times the class's predicted ratio. A class
        # with no prior vote cannot be scaled up from zero seat shares, so it
        # keeps the common factor, and that is printed.
        bucket_total <- base_share * scale_to
        for (p in setdiff(c(unmodelled, "OTH"), done_lvl)) {
          prior_p <- st_a[p]
          if (length(prior_p) == 1L && is.finite(prior_p) && prior_p > 0) {
            scale_p <- bucket_total * cand_ratio[[p]] / prior_p
          } else {
            scale_p <- scale_to
            cat(sprintf("BCF2! fed%d %s: no prior vote to scale; common factor kept\n", K$to, p))
          }
          .scale_class(p, scale_p)
        }
        cat(sprintf("BCF2  fed%d level by candidate split: %s\n", K$to,
                    paste(sprintf("%s %.2f", bucket, vapply(bucket, function(b)
                      if (b %in% names(.add_tgt)) .add_tgt[[b]] else st_a[[b]], numeric(1))), collapse = ", ")))
      } else {
      for (p in setdiff(unmodelled, done_lvl)) .scale_class(p, scale_to)
      }
      if (is.null(cand_ratio) || identical(Sys.getenv("AUSPOL_IND_TREND", "0"), "1"))
        st_a[["OTH"]] <- st_a[["OTH"]] * scale_to
      for (p in bucket) st_fc[[p]] <- st_a[[p]]
      # AUSPOL_MINOR_ADDITIVE_FED: the class keeps its prior level as dev_slope()'s `prev` and the scaled one as its target
      for (p in names(.add_tgt)) st_fc[[p]] <- .add_tgt[[p]]
      cat(sprintf("BF0  fed%d minor field scaled x%.2f (%s): %s at prior %.1f%% -> forecast %.1f%%\n",
                  K$to, scale_to, if (.minor_add) sprintf("ADDITIVE, AUSPOL_MINOR_ADDITIVE_FED=1, %d class(es)", length(.add_tgt)) else "multiplicative",
                  paste(bucket, collapse = "+"),
                  base_share, sum(unlist(st_fc[bucket]))))
    }
    # F4: folded parties are REPORTED, never silently absorbed.
    cat(sprintf("BF0  fed%d forecast mode: %d polls to %s; folded into OTH: %s\n",
                K$to, FC$n_polls, as.character(ed - 1),
                if (length(FC$folded)) paste(FC$folded, collapse = ", ") else "none"))
    cat(sprintf("BF0  trend TPP %.2f, fundamentals %.2f, projection %.2f, draws realise %.2f\n",
                FC$tpp, fr, FC$anchor$mean, FC$implied_tpp))
    # MINOR-PARTY POLL OVERSTATEMENT, off by default (AUSPOL_MINOR_POLL_ADJ=1).
    # Polls overstate minor parties, and the model inherits it: fed2025 ONP was
    # forecast at 7.55 against an actual 6.41, which then lands on every seat
    # and (via AUSPOL_FLOW_ON_PRIMARY) on their preference flows too.
    #
    # Measured as poll average over the final 30 days minus the result, for
    # every class with a poll series, CLUSTERED ON ELECTION because two
    # parties in one cycle are not independent observations:
    #
    #   election means  0.77  1.46  0.30  0.52  -0.27  1.24
    #   n = 6 clusters, mean +0.67, SE 0.258, t 2.59, p 0.049
    #   MDE at 2 SE = 0.52, so the effect clears its own detection threshold
    #
    # Fitted LEAVE-ONE-ELECTION-OUT: the target never sets its own correction.
    # Additive, not multiplicative -- bias does not scale with the level
    # (slope on level t = -0.70), so a flat adjustment fits as well and has
    # one fewer thing to go wrong.
    if (identical(Sys.getenv("AUSPOL_MINOR_POLL_ADJ", "0"), "1")) {
      .adj <- tryCatch({
        PP <- as.data.table(load_polls("fed"))
        CBm <- fread("output/candidacies.csv", showProgress = FALSE)
        am <- CBm[region == "fed", .(v = sum(votes)), by = .(yr = year, party)]
        am[, pct := 100 * v / sum(v), by = yr]
        EDm <- c("2010"="2010-08-21","2013"="2013-09-07","2016"="2016-07-02",
                 "2019"="2019-05-18","2022"="2022-05-21","2025"="2025-05-03")
        bb <- rbindlist(lapply(names(EDm), function(y) {
          if (as.integer(y) >= K$to) return(NULL)          # leave the target out
          ed <- as.Date(EDm[[y]]); w <- PP[date <= ed & date >= ed - 30]
          if (!nrow(w)) return(NULL)
          rbindlist(lapply(intersect(c("ONP", "GRN"), names(w)), function(cl) {
            pv <- mean(w[[cl]], na.rm = TRUE)
            av <- am[yr == as.integer(y) & party == cl, pct]
            if (!is.finite(pv) || !length(av)) return(NULL)
            data.table(yr = as.integer(y), bias = pv - av)
          }), fill = TRUE)
        }), fill = TRUE)
        if (is.null(bb) || nrow(bb) < 4L) NULL else
          mean(bb[, .(b = mean(bias)), by = yr]$b)
      }, error = function(e) NULL)
      if (!is.null(.adj) && is.finite(.adj) && .adj > 0) {
        for (p in intersect(c("ONP", "GRN"), names(st_fc))) {
          before <- st_fc[[p]]
          st_fc[[p]] <- max(0.1, st_fc[[p]] - .adj)
          cat(sprintf("BF0m %s poll-overstatement adjustment: %.2f -> %.2f (-%.2f, LOO)
",
                      p, before, st_fc[[p]], .adj))
        }
      }
    }
  # AUSPOL_LEVEL_RECENT (off unless "1"): the day-before ALP/LNP/GRN level toward the last 28 days of
  # polls (R/level_recent.R). The federal harness builds st_fc itself rather than through
  # forecast_statewide_or_oracle(), so the shared hook does not reach it; applied here, before any use.
  if (FORECAST_MODE) st_fc <- level_recent_apply(st_fc, sprintf("fed%d", K$to), "fed", as.Date(FED_DATE[[as.character(K$to)]]), code = "BF0r")   # not `ed`: the minor-poll loop above reassigns it
  # FLOW AS A FUNCTION OF THE PARTY'S OWN PRIMARY, off by default
  # (AUSPOL_FLOW_ON_PRIMARY=1). Pete's idea, and the measurements back it.
  #
  # Flows are taken as constants from the prior election, but One Nation's
  # share to the Coalition has moved with its own vote:
  #
  #   ONP primary  0.26  0.22  0.17  1.29  3.08  4.96  6.41
  #   ONP -> LNP   28.3  33.9  22.5  47.4  60.4  47.6  61.6
  #
  # Fitted on pre-2025 elections ONLY: slope +5.31 per point of primary
  # (t = 2.17, R2 0.54), predicting 65.2% for 2025 against an actual 61.6%
  # and the 47.6% a fed2022-constant gives. Leave-one-out over all seven
  # elections, RMSE 10.6 points against 14.8 for "carry the last election
  # forward" -- so this is better out of sample, not just on the target.
  #
  # Uses the FORECAST primary (st_fc), never the realised one, so nothing
  # from the election being predicted enters. The fit excludes the target
  # election explicitly.
  if (identical(Sys.getenv("AUSPOL_FLOW_ON_PRIMARY", "0"), "1")) {
    .yp <- function(e) suppressWarnings(as.integer(sub("^[a-z]+", "", e)))
    flh <- TX[, .(v = sum(votes)), by = .(election, from, to)]
    flh[, pct := 100 * v / sum(v), by = .(election, from)]
    flh[, yr := .yp(election)]
    CBp <- fread("output/candidacies.csv", showProgress = FALSE)
    prm <- CBp[region == "fed", .(v = sum(votes)), by = .(yr = year, party)]
    prm[, pr := 100 * v / sum(v), by = yr]
    adj_pairs <- list(c("ONP", "LNP"))
    for (ap in adj_pairs) {
      fc <- ap[1]; tc <- ap[2]
      Dp <- merge(flh[from == fc & to == tc, .(yr, flow = pct)],
                  prm[party == fc, .(yr, pr)], by = "yr")
      Dp <- Dp[yr < K$to]
      fcast <- if (fc %in% names(st_fc)) st_fc[[fc]] else NA_real_
      if (nrow(Dp) >= 5L && is.finite(fcast)) {
        ff <- stats::lm(flow ~ pr, data = Dp)
        tgt <- unname(stats::predict(ff, data.frame(pr = fcast)))
        tgt <- max(5, min(90, tgt))
        cur <- Dp[which.max(yr), flow]
        cat(sprintf("BF0p %s->%s: flow %.1f -> %.1f (forecast %s primary %.2f, fit on %d prior elections)
",
                    fc, tc, cur, tgt, fc, fcast, nrow(Dp)))
        rescale_row <- function(r) {
          if (is.null(r) || !(tc %in% names(r)) || sum(r) <= 0) return(r)
          rr <- 100 * r / sum(r)
          othr <- setdiff(names(rr), tc)
          rem <- 100 - tgt
          if (sum(rr[othr]) > 0) rr[othr] <- rr[othr] * rem / sum(rr[othr])
          rr[tc] <- tgt
          rr
        }
        for (nm in names(fm$conditional))
          if (sub("[|].*$", "", nm) == fc) fm$conditional[[nm]] <- rescale_row(fm$conditional[[nm]])
        if (!is.null(fm$superset)) for (nm in names(fm$superset))
          if (sub("[|].*$", "", nm) == fc) fm$superset[[nm]] <- rescale_row(fm$superset[[nm]])
        if (!is.null(fm$pooled[[fc]]))   fm$pooled[[fc]]   <- rescale_row(fm$pooled[[fc]])
        if (!is.null(fm$pairwise[[fc]])) fm$pairwise[[fc]] <- rescale_row(fm$pairwise[[fc]])
      }
    }
  }


    for (p in parties) {
      prev <- if (p %in% names(st_a)) st_a[[p]] else 0
      .sl <- .fed_slope(p, rownames(mat), .cond, .screened, .returns, .permit)
      .hd <- attr(.sl, "departed"); if (.departed_hold && !is.null(.hd)) HELD[, p] <- ((.hd %in% TRUE) & (mat[, p] >= .hold_min)) %in% TRUE
      .s_p <- if (p %in% names(lvl_scale)) lvl_scale[[p]] else 1
      shares[, p] <- if (is.null(.split)) dev_slope(.own_x(p, rownames(mat), mat[, p] / .s_p) * .s_p,
                               prev, st_fc[[p]], .sl) else
        split_dev_slope(.own_x(p, rownames(mat), mat[, p] / .s_p) * .s_p,
                        .split$frac(p, rownames(mat)), prev, st_fc[[p]], .split$s_ret, .split$s_dep)
    }
  } else {
    for (p in parties) if (p %in% names(st_b) && p %in% names(st_a)) {
      .sl <- .fed_slope(p, rownames(mat), .cond, .screened, .returns, .permit)
      .hd <- attr(.sl, "departed"); if (.departed_hold && !is.null(.hd)) HELD[, p] <- ((.hd %in% TRUE) & (mat[, p] >= .hold_min)) %in% TRUE
      .s_p <- if (p %in% names(lvl_scale)) lvl_scale[[p]] else 1
      shares[, p] <- if (is.null(.split)) dev_slope(.own_x(p, rownames(mat), mat[, p] / .s_p) * .s_p,
                               st_a[[p]], st_b[[p]], .sl) else
        split_dev_slope(.own_x(p, rownames(mat), mat[, p] / .s_p) * .s_p,
                        .split$frac(p, rownames(mat)), st_a[[p]], st_b[[p]], .split$s_ret, .split$s_dep)
    }
  }
  # Re-entry prior lands here, on the POST-SWING projection. See BF1r above.
  # The prediction is a target-election share; filling it into the prior-election
  # matrix let dev_slope() swing it a second time.
  if (!is.null(REENTRY_CELLS) && nrow(REENTRY_CELLS)) {
    # PERSONAL-VOTE PRIORITY, docs/plans/prereg-reentry-personal-vote-priority-
    # 2026-09-08.md. A cell .own_prev already informed with an identity-matched
    # defector floor (Kiama's Gareth Ward) must not be overwritten by the
    # generic re-entry GLM, which has no idea who the candidate is.
    .rc <- protect_personal_vote_cells(REENTRY_CELLS, .own_prev)
    .ri <- cbind(match(.rc$seat,  rownames(shares)),
                 match(.rc$party, colnames(shares)))
    .rk <- stats::complete.cases(.ri)
    shares[.ri[.rk, , drop = FALSE]] <- .rc$value[.rk]
    .protected <- nrow(REENTRY_CELLS) - nrow(.rc)
    cat(sprintf("BF1r  re-entry applied post-swing to %d cell(s)%s\n", sum(.rk),
                if (.protected) sprintf(" | %d protected by own_prev", .protected) else ""))
  }
  # ONE NATION IN DIVISIONS WITH NO HISTORY (AUSPOL_ONP_NEWSEAT_RULE=1). Only the Senate ordering
  # (AUSPOL_ONP_ORDER=senate_rank) has a key here: the previous federal election's Senate One Nation
  # share by division. Under the House ordering the key would be the division's own previous House
  # vote, which a no-history division does not have, so the rule prints ONN1! and changes nothing.
  # Rows are renormalised below. R/onp_newseat.R.
  if (ONN_RULE) {
    shares <- onp_newseat_apply(shares, eb, .onn_hist, order = Sys.getenv("AUSPOL_ONP_ORDER", "federal"),
                                refill = "none", standing = .onn_stand, code = "ONN1")
    attr(shares, "onp_newseat") <- NULL
  }
  # Zero IND wherever nobody actually stood at the TARGET election. This is
  # nomination data, not the result being predicted: which classes contest a
  # seat is knowable from the ballot before polling day (nominations close
  # weeks in advance), unlike the vote SHARE those classes go on to get, which
  # stays the forecast's job. Without this, the model swings the PRIOR
  # election's independent vote forward with no check that anyone
  # recontested: Nicholls fed2025 carried 19.5% IND win probability for a
  # class that was not on the ballot, Hughes 8.2%.
  #
  # !FORECAST_MODE ONLY -- see the file banner. There is no real pre-election
  # nomination list here, only "IND has a nonzero vote in `fb`" as a proxy for
  # it, and `fb` is the target election's own result. That is an accepted
  # oracle input in the default path (which already reads `st_b` the same
  # way) but is exactly what FORECAST_MODE exists to avoid.
  if (!FORECAST_MODE && "IND" %in% colnames(shares)) {
    ind_seats <- fb[party == "IND" & votes > 0, unique(seat)]
    no_ind <- setdiff(rownames(shares), ind_seats)
    zeroed <- no_ind[shares[no_ind, "IND"] > 0]
    shares[no_ind, "IND"] <- 0
    if (length(zeroed)) {
      cat(sprintf("BF0  fed%d: zeroed IND in %d seat(s) with no independent nominated: %s\n",
                  K$to, length(zeroed), paste(sort(zeroed), collapse = ", ")))
    }
  }
  if (.departed_hold) {
    shares <- renorm_hold(shares, HELD)
    cat(sprintf("BF0h  departed hold: %d cell(s) held in %d seat(s)%s\n", sum(HELD), sum(rowSums(HELD) > 0),
                if (length(attr(shares, "skipped"))) paste0(" | not held (others zero or hold >= 100): ", paste(attr(shares, "skipped"), collapse = ", ")) else ""))
    attr(shares, "skipped") <- NULL
    if (nzchar(Sys.getenv("AUSPOL_DEPARTED_HOLD_DUMP"))) { .w <- which(HELD, arr.ind = TRUE); utils::write.csv(data.frame(seat = rownames(HELD)[.w[, 1]], party = colnames(HELD)[.w[, 2]]), Sys.getenv("AUSPOL_DEPARTED_HOLD_DUMP"), row.names = FALSE) }   # which cells were held, for the scoring script
  } else shares <- 100 * shares / rowSums(shares)
  # AUSPOL_NEW_IND_SHRINK (POST-XGB, shipped "1"; "0" makes this line a no-op): a nameless
  # first-time sole independent is over-called at base. R/new_ind_shrink.R.
  shares <- new_ind_shrink_apply(shares, sprintf("fed%d", K$to), code = "BF1n")
  # AUSPOL_IND_TYPICAL (POST-XGB-TRAINING, off by default): non-sitting independents start from
  # the typical vote for their signals, before ("base") or after ("final") the frozen trees. R/ind_typical.R.
  shares <- ind_typical_apply(shares, sprintf("fed%d", K$to), stage = "base", code = "BF1T")
  shares <- ind_person_apply(shares, sprintf("fed%d", K$to), stage = "base", code = "BF1P")  # AUSPOL_IND_PERSON (off): an independent starts from their own record. R/ind_person.R.
  # AUSPOL_LEVEL_CONSERVE (off; plans/prereg-level-conserve-2026-10-25.md): rake the base so each standing
  # class's implied NATIONAL share equals the level the seats were built on (st_fc in forecast mode, else st_b).
  .lc_level <- if (FORECAST_MODE) unlist(st_fc) else st_b
  shares <- level_conserve_apply(shares, .lc_level, sprintf("fed%d", K$to), stage = "base", target = fb, held = HELD)
  shares <- xgb_primary_override(shares, sprintf("fed%d", K$to))
  shares <- ind_typical_apply(shares, sprintf("fed%d", K$to), stage = "final", code = "BF1T")
  shares <- ind_person_apply(shares, sprintf("fed%d", K$to), stage = "final", code = "BF1P")  # AUSPOL_IND_PERSON (off): an independent starts from their own record. R/ind_person.R.
  shares <- ind_mixture_apply(shares, sprintf("fed%d", K$to), code = "BF1M")  # AUSPOL_IND_MIXTURE (off by default). R/ind_mixture.R.
  # Seat-poll blend (AUSPOL_SEAT_POLL_BLEND), after the override and the port;
  # xgb layer only, so stage-1 base_pred never includes it.
  # plans/prereg-seat-poll-blend-2026-09-29.md
  # State signal pooled from seat polls (AUSPOL_STATE_POLL_POOL), BEFORE the
  # blend so a polled seat is pulled only the remaining way to its own polls.
  # plans/prereg-state-poll-pool-2026-10-02.md
  # AUSPOL_LEADER_BEFORE_BLEND=1: the leader-seat bonus here, before the seat polls (R/leader_seat.R).
  if (identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1")) shares <- leader_seat_apply(shares, sprintf("fed%d", K$to), stage = "pre_blend")
  if (identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1"))
    shares <- state_poll_pool_apply(shares, sprintf("fed%d", K$to))
  if (identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1"))
    shares <- seat_poll_blend_apply(shares, sprintf("fed%d", K$to))

  # EDUCATION RESIDUAL CORRECTION (AUSPOL_EDU_RESID, default 0).
  # Pre-registered in docs/plans/prereg-education-residual-correction-2026-09-15.md.
  # Applied HERE, immediately after the override, so it corrects exactly the
  # shares that reach the simulation. Leakage-free: the coefficient for this pair
  # is fitted on every OTHER pair's out-of-fold residuals.
  if (identical(Sys.getenv("AUSPOL_EDU_RESID", "0"), "1")) {
    shares <- education_residual_apply(
      shares, sprintf("fed%d", K$to),
      feature = Sys.getenv("AUSPOL_EDU_RESID_FEATURE", "yr12_pct"),
      shuffle = Sys.getenv("AUSPOL_EDU_RESID_SHUFFLE", "0"))
  }

  # DEMOGRAPHIC RESIDUAL CORRECTION, Arm A of
  # docs/plans/prereg-demographic-axis-2026-09-15.md (AUSPOL_DEMO_RESID,
  # default 0). All seven census columns under an elastic net, replacing the
  # single hand-picked yr12_pct of the refused version above. Same position in
  # the pipeline, immediately after the override, so it corrects exactly the
  # shares that reach the simulation.
  if (Sys.getenv("AUSPOL_DEMO_RESID", "0") %in% c("1", "2") && identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1")) {  # xgb layer only: at stage 1 it would enter base_pred and count twice
    shares <- demographic_residual_apply(
      shares, sprintf("fed%d", K$to),
      shuffle = Sys.getenv("AUSPOL_DEMO_RESID_SHUFFLE", "0"))
  }
  # Leader-seat bonus (AUSPOL_LEADER_SEAT, plans/prereg-leader-seat-2026-09-29.md): a major party gains the time-forward bonus in its own leader's seat.
  if (identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1")) shares <- leader_seat_apply(shares, sprintf("fed%d", K$to))

  # STATE-LEVEL SWING, Arm of docs/plans/prereg-state-deviation-2026-09-15.md
  # (AUSPOL_STATE_DEV, default 0). FEDERAL ONLY, and deliberately absent from
  # the other five harnesses rather than a parity gap: a state election has no
  # "state deviation from the national swing" to correct for. The same columns
  # were tried as MODEL features and cost 3.8740 -> 3.9297 pooled RMSE because
  # non-federal cells got filler values a tree read as a jurisdiction label;
  # applying it after the fact touches no non-federal cell at all.
  # xgb layer only (2026-09-30): at stage 1 it entered base_pred and was applied
  # again at stage 6, and it learned from the previous rebuild's stage-3 file.
  if (Sys.getenv("AUSPOL_STATE_DEV", "0") %in% c("1", "2") && identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1")) {
    shares <- state_deviation_apply(
      shares, sprintf("fed%d", K$to),
      shuffle = Sys.getenv("AUSPOL_STATE_DEV_SHUFFLE", "0"),
      mode = Sys.getenv("AUSPOL_STATE_DEV"))   # 2 = prereg-state-deviation-v2-2026-09-19.md
  }
  # Every class with no candidate standing is zeroed AFTER the override and the
  # state correction, both of which can write a share back into an empty cell
  # (plans/prereg-nomination-zero-2026-10-03.md).
  # THIS CALL RUNS IN BOTH AUSPOL_NOM_ZERO_ORDER MODES (plans/prereg-zero-order-2026-10-03.md):
  # the blend that can still revive a zero works on X$shares in the simulation loop below,
  # where "late" adds a second call. The cells zeroed here are carried in out_all so the
  # final-write check covers them too.
  .nz_pre <- shares
  shares <- zero_unnominated(shares, fb, sprintf("fed%d", K$to), flows = fm)
  keep <- intersect(rownames(shares), win$seat)
  shares <- shares[keep, , drop = FALSE]
  .nz_cells <- nomination_zeroed_cells(.nz_pre[keep, , drop = FALSE], shares)
  truth <- setNames(win$winner, win$seat)[keep]

  # DIAGNOSTIC DUMP: the POINT ESTIMATE (before any Monte Carlo/surge draw)
  # that actually feeds simulate_seat_contests(), so it can be compared
  # directly against salience jump and the actual result. AUSPOL_DUMP_SHARES=1.
  if (identical(Sys.getenv("AUSPOL_DUMP_SHARES", "0"), "1")) {
    sdt <- data.table::as.data.table(shares, keep.rownames = "seat")
    sdt <- data.table::melt(sdt, id.vars = "seat", variable.name = "party", value.name = "projected_share")
    sdt[, election := paste0("fed", K$to)]
    dump_f <- sprintf("output/dump-shares-fed%d.csv", K$to)
    data.table::fwrite(sdt, dump_f)
    cat(sprintf("DUMP wrote %s: %d rows\n", dump_f, nrow(sdt)))
  }

  cat(sprintf("\nBF1  federal %d -> %d: %d divisions scored\n",
              K$from, K$to, length(keep)))
  dropped <- setdiff(win$seat, rownames(mat))
  if (length(dropped)) {
    cat(sprintf("BF1  %d divisions have no %d baseline and are not scored: %s\n",
                length(dropped), K$from, paste(sort(dropped), collapse = ", ")))
  }
  # Redistributions rename and create divisions every cycle -- eight appeared
  # between 2016 and 2019 alone. A floor well below the chamber size allows for
  # that; falling under it means the NAMES stopped matching, not that the
  # chamber changed.
  if (length(keep) < 110L) {
    stop("Only ", length(keep), " divisions could be scored for ", eb,
         ". Redistribution churn has never exceeded a handful, so this means ",
         "the division names stopped matching.")
  }

  sd_w <- spread_for(K$to, unname(st_b[["ALP"]] - st_a[["ALP"]]))
  seat_sds <- c(seat_sds, sd_w)
  out_all[[length(out_all) + 1L]] <- list(K = K, shares = shares, fm = fm,
                                          truth = truth, keep = keep,
                                          parties = parties, sd_w = sd_w,
                                          sw_draws = sw_draws, fb = fb,
                                          lc_level = .lc_level, held = HELD,   # AUSPOL_LEVEL_CONSERVE "final"
                                          nz_cells = .nz_cells,
                                          # Carried per pair -- see the FED-2
                                          # finding in docs/plans/
                                          # harness-unification-2026-09-08.md.
                                          # The bare REENTRY_CELLS variable is
                                          # the LAST projection-loop iteration's
                                          # value by the time the simulation
                                          # loop below reads it; every pair but
                                          # the last would widen the wrong
                                          # pair's re-entry cells, silently,
                                          # with a plausible non-zero count.
                                          REENTRY_CELLS = REENTRY_CELLS,
                                          # Carried per pair: the simulation loop used to read the global PARTY_COR,
                                          # i.e. the LAST projection-iteration (fed2025) matrix for every pair
                                          # (docs/reviews/party-cor-loop-leak-2026-10-03.md). Dormant at published
                                          # flags (sw_draws is fed), live under AUSPOL_PARTY_COR.
                                          PARTY_COR = PARTY_COR)
}

# THE FALLBACK IS TAKEN OVER EVERY PAIR, NOT JUST THE ONES IN THIS RUN.
# `sd_within` subtracts the statewide swing as a constant before taking
# within-region deviations, so the swing cancels and spread_for(yr, 0) is the
# same number the pair's own loop iteration produces. Before 2026-09-06 the
# median ran over the restricted PAIRS only, so AUSPOL_FED_PAIRS=2010, 2013 or
# 2016 -- the pairs with no seat file -- aborted here when run alone, and the
# per-pair launches the 10-minute cap forces could not cover half the harness.
# (The fallback for those pairs is a median over LATER elections' spreads. That
# is the same value the full run has always used; it is a seat-sd
# hyperparameter with no pre-2010 seat file to draw on, and is noted, not fixed.)
seat_sds_all <- vapply(PAIRS_ALL, function(k) spread_for(k$to, 0, quiet = TRUE), numeric(1))
fallback <- stats::median(seat_sds_all, na.rm = TRUE)
if (!is.finite(fallback)) {
  stop("No federal seat file yielded a within-region seat-swing spread, so ",
       "there is no measured value to fall back on and one would have to be ",
       "invented here.")
}
cat(sprintf("\nBF2  seat_sd per pair: %s | fallback (median over all %d pairs) %.3f\n",
            paste(sprintf("%.2f", seat_sds), collapse = ", "), length(PAIRS_ALL), fallback))

res_all <- list(); tot_all <- list(); all_probs <- list(); share_detail <- list()
for (X in out_all) {
  K <- X$K
  # FED-1, docs/plans/harness-unification-2026-09-08.md. SD_OVR's ONLY other
  # reset (line ~430) is in the PROJECTION loop above, which finishes before
  # this loop starts -- so without this line, whatever the arm-H combine below
  # left in SD_OVR at the end of the PREVIOUS pair's iteration is still there
  # when this pair's iteration begins, and combine_sd_override() either stops
  # on a dimension mismatch (pairs have different seat counts) or silently
  # combines a shape that happens to match. Salience's own block further down
  # reassigns SD_OVR fresh when it runs; this reset is what makes that safe to
  # rely on even when salience does NOT run for a given configuration.
  SD_OVR <- NULL
  sd_w <- if (is.finite(X$sd_w)) X$sd_w else fallback
  # STATEWIDE UNCERTAINTY, MEASURED. All four harnesses hardcoded 1.5 with no
  # derivation. The realised statewide first-preference error over 139
  # party-cycles (33 independent cycles) is sd 2.33, so the harnesses were 1.6x
  # over-confident BEFORE any seat-level modelling. That is upstream of `shrink`,
  # which is a post-hoc patch for uncertainty that should have been present.
  # fit_seats_full.R already uses a per-party state_sd and falls back to 1.5 only
  # when it is NA. See docs/plans/prereg-party-sd-from-data.md.
  PARTY_SD <- as.numeric(Sys.getenv("AUSPOL_PARTY_SD", "1.5"))
  psd <- setNames(rep(PARTY_SD, length(X$parties)), X$parties)
  cat(sprintf("BS1p party_sd %.2f (realised statewide sd is 2.33)
", PARTY_SD))
  # PER-SEAT SHRINK, against docs/plans/prereg-insurgency-conditional-shrink.md.
  # A flat SHRINK caps every seat at 1 - SHRINK/2, charging 672 seats whose
  # measured non-major win rate is under 1.5% for a risk carried by a few dozen.
  # The risk comes from scripts/fit_insurgency_risk.R, fitted LEAVE-ONE-
  # ELECTION-OUT, so the fold being scored here never contributed to it.
  shrink_arg <- SHRINK
  if (identical(Sys.getenv("AUSPOL_INSURGENCY_SHRINK", "0"), "1")) {
    if (!file.exists(RISK_FILE))
      stop("AUSPOL_INSURGENCY_SHRINK=1 but ", RISK_FILE,
           " is missing; run scripts/fit_insurgency_risk.R")
    # X$K$to is the bare year (2010); the risk file keys on "fed2010".
    want <- paste0("fed", X$K$to)
    rk <- RISK[pair == want]
    if (!nrow(rk))
      stop("no insurgency risk rows for ", want, "; risk file has: ",
           paste(sort(unique(RISK$pair)), collapse = ", "))
    sn <- rownames(X$shares)
    if (is.null(sn) && is.data.frame(X$shares)) sn <- as.character(X$shares$seat)
    miss <- setdiff(sn, rk$seat)
    # A silent recycle would give the wrong seat's ceiling to the wrong seat and
    # nothing downstream would show it, so an unexplained gap still aborts.
    #
    # A BRAND-NEW SEAT is the one explainable gap, and it is not staleness: the
    # upset features are computed from the `from` election, so a division created
    # at the redistribution has no predecessor to compute them from and CANNOT be
    # in the risk file however recently it was rebuilt. fed2025's Bullwinkel is
    # the first instance, and it aborted the whole arm. Such a seat takes the
    # election's MEDIAN fitted risk -- the least informative honest choice, since
    # nothing about it is known -- and every substituted seat is NAMED in the
    # output, because a fabricated value that is not announced is exactly the
    # failure this guard exists to prevent.
    fill <- if (length(miss)) stats::median(rk$shrink_i) else NA_real_
    if (length(miss)) {
      .yv_i <- function(e) suppressWarnings(as.integer(sub("^[a-z]+", "", e)))
      prior_seats <- unique(FP$seat[.yv_i(FP$election) < X$K$to])
      stopifnot(length(prior_seats) > 100L)   # an empty set would call every seat "new"
      new_seats <- setdiff(miss, prior_seats)
      unexplained <- setdiff(miss, new_seats)
      if (length(unexplained))
        stop(want, ": insurgency risk missing for ", length(unexplained),
             " seat(s) that are NOT new: ",
             paste(utils::head(unexplained, 5), collapse = ", "))
      cat(sprintf("BF2i %s %d seat(s) new at this redistribution, no prior to fit from; given the election median risk %.3f: %s
",
                  want, length(new_seats), fill, paste(sort(new_seats), collapse = ", ")))
    }
    shrink_arg <- setNames(rk$shrink_i, rk$seat)[sn]
    # Indexing a named vector by a name it does not carry returns an element
    # whose NAME is NA, not the name asked for -- so filling the value alone
    # leaves the seat still absent and simulate_seat_contests() rejects the
    # vector ("shrink is named but has no entry for Bullwinkel"). The names are
    # reasserted from `sn`, which is the authoritative seat order.
    names(shrink_arg) <- sn
    shrink_arg[is.na(shrink_arg)] <- fill
    # THE SCALAR BECOMES A FLOOR, not a thing that is replaced. Measured over
    # all six pairs the per-seat vector alone ties the 0.01 scalar (0.4091 vs
    # 0.4096) but is worse in 5 of 6 -- its whole advantage is fed2013 -- which
    # says it under-insures the seats a flat rate happens to cover. Flooring it
    # keeps the fitted shape where the risk is real and still gives every seat
    # the small baseline, so AUSPOL_SHRINK=0 reproduces the pure per-seat arm
    # exactly and AUSPOL_SHRINK=0.01 is the combination.
    # MEASURED 2026-09-06, six pairs seed 42: per-seat + 0.01 floor 0.4062
    # against the 0.02 scalar's 0.4047 (the bar) and the shipped 0.01's 0.4096;
    # worse than shipped in 4 of 6 pairs. Refused; kept as the way to run the
    # combination. See docs/NEXT-STEPS.md.
    if (SHRINK > 0) shrink_arg <- pmax(shrink_arg, SHRINK)
    stopifnot(!anyNA(shrink_arg), !anyNA(names(shrink_arg)),
              setequal(names(shrink_arg), sn), all(shrink_arg >= 0),
              all(shrink_arg < 1))
    cat(sprintf("BF2i %s per-seat shrink: median %.3f | mean %.3f | max %.3f | seats above the flat %.2f: %d\n",
                want, median(shrink_arg), mean(shrink_arg), max(shrink_arg),
                SHRINK, sum(shrink_arg > SHRINK)))
    cat(sprintf("BF2i %s seats whose ceiling now exceeds 0.99: %d of %d\n",
                want, sum(shrink_arg < 0.02), length(shrink_arg)))
  }
  # Resolve the per-seat hazard. Seats absent from the salience table keep the
  # flat SURGE_H, and a missing seat is REPORTED -- a silent fallback to the flat
  # rate would make a partial salience corpus look like a complete one.
  surge_arg <- SURGE_H
  surge_party_arg <- NULL
  surge_mu_arg <- 15.6; surge_sd_arg <- 6.1
  if (SURGE_V2) {
    target_el <- paste0("fed", X$K$to)
    # LEAK FIX 2026-09-29: by DATE, not name. `!= target` kept sa2026 (and every
    # later pair) in the training set of every earlier target -- the leak SA fixed
    # for itself on 2026-09-10 (backtest_candidate_sa.R) and never propagated.
    train_pairs <- SURGE_V2_PAIRS[elections_before(vapply(SURGE_V2_PAIRS, `[[`, character(1), "election"), target_el)]
    cat(sprintf("SV2t surge-v2 training pairs for %s (earlier only): %s
", target_el, paste(vapply(train_pairs, `[[`, character(1), "election"), collapse = ", ")))
    hz <- tryCatch(
      surge_hazard_for(target_el, paste0("fed", X$K$from), "fed", train_pairs),
      error = function(e) { cat(sprintf("BF0v! surge-v2 failed for %s: %s\n", target_el, conditionMessage(e))); NULL })
    if (!is.null(hz)) {
      sn <- rownames(X$shares)
      if (is.null(sn) && is.data.frame(X$shares)) sn <- as.character(X$shares$seat)
      v <- setNames(hz$seat_hazard$surge_h, hz$seat_hazard$seat)[sn]
      miss <- sum(is.na(v))
      v[is.na(v)] <- 0
      surge_arg <- unname(v)
      surge_mu_arg <- hz$surge_mu; surge_sd_arg <- hz$surge_sd
      if (identical(Sys.getenv("AUSPOL_SURGE_RECIPIENT", "1"), "1") && !is.null(hz$seat_recipient)) {
        # THE SURGE GOES TO THE CLASS THE HAZARD WAS FITTED FOR (prereg-surge-recipient-2026-09-06.md).
        surge_party_arg <- unname(setNames(hz$seat_recipient$party, hz$seat_recipient$seat)[sn])
        cat(sprintf("SR1  surge recipient ON: %d of %d seats name a class (%s)\n", sum(!is.na(surge_party_arg)), length(sn),
                    paste(sprintf("%s=%d", names(table(surge_party_arg)), as.integer(table(surge_party_arg))), collapse = " ")))
      }
      # THE SCALE OF THE HAZARD (docs/plans/prereg-surge-hazard-scale-2026-09-06.md).
      # The ridge fit shrinks every seat toward the base rate, so the top-ranked
      # emergence seats carry 0.03-0.05; this multiplies before the blend and
      # the draw, capped at 1. Published value 1 until the sweep decides.
      .surge_scale <- as.numeric(Sys.getenv("AUSPOL_SURGE_SCALE", "1"))
      if (!is.finite(.surge_scale) || .surge_scale <= 0) stop("AUSPOL_SURGE_SCALE must be a positive number")
      if (.surge_scale != 1) {
        surge_arg <- pmin(1, surge_arg * .surge_scale)
        cat(sprintf("SHZ1  surge hazard x%.1f: mean %.4f, max %.4f, seats at the cap %d\n",
                    .surge_scale, mean(surge_arg), max(surge_arg), sum(surge_arg >= 1)))
      }
      cat(sprintf("BF0v %s: surge-v2 hazard for %d of %d seats (%d absent -> 0) | mean %.4f | mu %.2f sd %.2f | lambda %.1f | train winners %d\n",
                  target_el, length(sn) - miss, length(sn), miss, mean(surge_arg),
                  surge_mu_arg, surge_sd_arg, hz$lambda, hz$n_train_winners))
      # THE POINT ESTIMATE ITSELF, not just the simulated tail. surge_h above
      # only widens the Monte Carlo draw -- the deterministic estimate that
      # feeds it (dev_slope()'s output) was otherwise blind to salience
      # entirely (correlation(jump, projected share) measured at 0.050 on
      # fed2022 -- essentially zero). Governed winners with real salience were
      # projected at 7-37% of their actual result: Zoe Daniel 3.2% projected
      # vs 34.5% actual. Blend toward surge_mu using the SAME p_hat already
      # fitted for the hazard, landed on the right (seat, party) column via
      # seat_party_hazard rather than the party-collapsed seat_hazard.
      # 1 = the POINT estimate takes the band expectation, the draw keeps the
      #     winners-only size (amendment 1 of the pre-registration);
      # 2 = point AND draw, as originally pre-registered.
      .exp_mode <- suppressWarnings(as.integer(Sys.getenv("AUSPOL_SALIENCE_EXPECTED", "0")))
      if (is.na(.exp_mode)) .exp_mode <- 0L
      X$shares <- blend_salience_post_xgb(X$shares, hz, surge_mu_arg[1], expected = .exp_mode > 0L, label = sprintf("fed%d", K$to), code = "SBF1")
      # ARM B, docs/plans/prereg-salience-expected-and-variance-2026-09-07.md.
      # level_sd is binomial-shaped and gives a major on 30% MORE uncertainty
      # than a top-percentile insurgent on 13.9%; the salience band measures
      # the latter at 12.6. exp_sd was computed and read by nothing.
      if (identical(Sys.getenv("AUSPOL_SALIENCE_EXP_SD", "0"), "1")) {
        SD_OVR <- salience_sd_matrix(X$shares, hz)
        cat(sprintf("BF0d fed%d salience sd override: %d of %d cells set\n",
                    X$K$to, attr(SD_OVR, "n_set"), length(SD_OVR)))
      }
      cat(sprintf("BF0v %s: point estimate blended toward surge_mu for %d (seat,party) cells\n",
                  target_el, sum(hz$seat_party_hazard$p_hat > 0.001)))
      if (identical(Sys.getenv("AUSPOL_DUMP_SHARES", "0"), "1")) {
        sdt <- data.table::as.data.table(X$shares, keep.rownames = "seat")
        sdt <- data.table::melt(sdt, id.vars = "seat", variable.name = "party", value.name = "projected_share")
        sdt[, election := target_el]
        dump_f <- sprintf("output/dump-shares-blended-%s.csv", target_el)
        data.table::fwrite(sdt, dump_f)
        cat(sprintf("DUMP wrote %s: %d rows\n", dump_f, nrow(sdt)))
      }
    }
  } else if (!is.null(SALIENCE_HAZ)) {
    sn <- rownames(X$shares)
    if (is.null(sn) && is.data.frame(X$shares)) sn <- as.character(X$shares$seat)
    h <- SALIENCE_HAZ[election == paste0("fed", X$K$to)]
    v <- setNames(h$surge_h, h$seat)[sn]
    miss <- sum(is.na(v))
    v[is.na(v)] <- SURGE_H
    surge_arg <- unname(v)
    cat(sprintf("BF0h fed%d: salience hazard for %d of %d seats (%d fell back to %.4f) | mean %.4f
",
                X$K$to, length(sn) - miss, length(sn), miss, SURGE_H, mean(surge_arg)))
  }
  # AUSPOL_NOM_ZERO_ORDER="late": a SECOND zeroing, on X$shares straight after the salience
  # block (outside it, so a NULL hz or SURGE_V2 off still runs it). The call at the
  # projection stage already ran; this one only undoes what blend_salience_shares() put back
  # into a zeroed cell, and is a no-op on rows with nothing to undo. Code NZ1b so the
  # per-pair NZ1 counts are not doubled. `salience_sd_matrix()` above read the unzeroed matrix.
  .nz_pre <- X$shares
  nom_zero_save_flows(X$fm, sprintf("fed%d", X$K$to))   # the as-at forecasts table zeroes with this same fm
  X$shares <- zero_unnominated_at("late", X$shares, X$fb, sprintf("fed%d", X$K$to), code = "NZ1b", flows = X$fm)
  X$nz_cells <- rbind(X$nz_cells, nomination_zeroed_cells(.nz_pre, X$shares))
  X$shares <- level_conserve_apply(X$shares, X$lc_level, sprintf("fed%d", X$K$to), stage = "final", target = X$fb, held = X$held)  # AUSPOL_LEVEL_CONSERVE "final"/"both": after the last nomination zero
  if (identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1")) X$shares <- new_ind_lift_apply(X$shares, sprintf("fed%d", X$K$to), code = "BF1L")  # AUSPOL_NEW_IND_LIFT (shipped 9 Nov): signal first-timers get the lift fitted on earlier PUBLISHED shares; last share step, xgb layer only. R/new_ind_lift.R.
  X$nil_log <- attr(X$shares, "new_ind_lift")  # NULL when the lift is off; sharedetail then has no pred_share_prelift
  set.seed(SEED)
  # ARM H, docs/plans/prereg-reentry-flatratio-variance-2026-09-08.md. Widens
  # the SIMULATED uncertainty, not the point estimate, for cells that fell
  # back to the flat re-entry ratio -- point-shrinkage was tried and refused
  # for these classes (docs/NEXT-STEPS.md 2026-09-08). Off by default
  # (AUSPOL_REENTRY_SD_K=0); combined with any salience sd_override by taking
  # the larger of the two, never adding them.
  .reentry_sd_k <- as.numeric(Sys.getenv("AUSPOL_REENTRY_SD_K", "0"))
  if (.reentry_sd_k > 0) {
    # n_set is read BEFORE combine_sd_override(), which builds a fresh matrix
    # and does not carry attributes from either input forward.
    .re_sd <- reentry_sd_matrix(X$shares, X$REENTRY_CELLS, .level_sd, .lm(X$shares), .reentry_sd_k)
    cat(sprintf("RH1  re-entry sd widening ON (k=%.1f): %d cell(s)
",
                .reentry_sd_k, attr(.re_sd, "n_set")))
    SD_OVR <- combine_sd_override(SD_OVR, .re_sd)
  }
  # XGB PER-CELL PRIMARY SD (AUSPOL_XGB_PRIMARY_SD). The replacement for the
  # surge: instead of firing a jump at one candidate, be honestly WIDE on cells
  # that could plausibly emerge and let the simulator's own tail carry it.
  # Combined by taking the larger of the two, never added -- same convention as
  # the salience and re-entry overrides above.
  if (identical(Sys.getenv("AUSPOL_XGB_PRIMARY_SD", "0"), "1")) {
    .xsd <- tryCatch(xgb_primary_sd_matrix(X$shares, sprintf("fed%d", K$to)),
                     error = function(e) {
                       cat(sprintf("XD9! xgb primary sd FAILED: %s\n", conditionMessage(e))); NULL })
    if (!is.null(.xsd)) SD_OVR <- combine_sd_override(SD_OVR, .xsd)
  }
  .xgb_flow_ov <- NULL
  if (identical(Sys.getenv("AUSPOL_XGB_FLOWS", "0"), "1")) {
    .xgb_flow_ov <- tryCatch(xgb_flow_conditional_override_for(X$shares, sprintf("fed%d", K$to), sprintf("fed%d", K$from), "fed"),
                              error = function(e) { cat(sprintf("XF9! xgb flows per-seat FAILED: %s\n", conditionMessage(e))); NULL })
  }
  # XGB SURGE PARAMETERS (AUSPOL_XGB_SURGE). Replaces the salience-derived
  # surge_h / surge_party / surge_mu / surge_sd with the emergence model's.
  # No simulator change: all four are already per-seat vectors.
  if (identical(Sys.getenv("AUSPOL_XGB_SURGE", "0"), "1")) {
    .xs <- tryCatch(xgb_surge_params_for(X$shares, sprintf("fed%d", K$to)),
                    error = function(e) { cat(sprintf("XS9! xgb surge FAILED: %s
  ", conditionMessage(e))); NULL })
    if (!is.null(.xs)) {
      surge_arg <- .xs$surge_h; surge_party_arg <- .xs$surge_party
      surge_mu_arg <- .xs$surge_mu; surge_sd_arg <- .xs$surge_sd
    }
  }
  # HOW-TO-VOTE CARD (AUSPOL_HTV_FLOW=1): the Liberal-excluded, ALP+GRN-alive flow rows follow the recorded
  # card order for this election (R/htv_flow.R, external/reference/htv/liberal-alp-grn-order.csv).
  .htv_ov <- if (identical(Sys.getenv("AUSPOL_HTV_FLOW", "0"), "1")) tryCatch(htv_flow_override(.xgb_flow_ov, X$fm, sprintf("fed%d", K$to), rownames(X$shares)),
    error = function(e) { cat(sprintf("HTV9! how-to-vote override FAILED, flow rows unchanged: %s\n", conditionMessage(e))); .xgb_flow_ov }) else .xgb_flow_ov
  # SEAT FLOW PERSISTENCE (AUSPOL_SEAT_FLOW_PERSIST, SHIPPED "1" 8 Nov 2026 on Pete's override; R/seat_flow_persist.R,
  # plans/prereg-seat-flow-persistence-2026-11-08.md): each seat's last-election flow miss, times a
  # time-forward weight. No tryCatch: an arm that failed must not run as if it were off.
  if (identical(Sys.getenv("AUSPOL_SEAT_FLOW_PERSIST", "1"), "1"))
    .htv_ov <- seat_flow_persist_override(.htv_ov, X$fm, sprintf("fed%d", K$to), sprintf("fed%d", K$from), rownames(X$shares))
  # BREAKOUT MIXTURE (AUSPOL_BREAKOUT_MIX, R/breakout_mix.R): NULLs when off.
  .bo <- breakout_mix_args(sprintf("fed%d", K$to), X$shares)
  .imx <- ind_mixture_surge(sprintf("fed%d", K$to), rownames(X$shares), surge_arg, surge_mu_arg, surge_sd_arg, surge_party_arg, code = "BF1N")
  surge_arg <- .imx$surge_h; surge_mu_arg <- .imx$surge_mu; surge_sd_arg <- .imx$surge_sd; surge_party_arg <- .imx$surge_party
  # NIGHT STATE DUMP (AUSPOL_NIGHT_DUMP=<file.rds>, issue #160; ported from backtest_candidate_vic.R 2026-10-30):
  # everything the final simulation below takes, so scripts/night_replay_json.R can replay election night from booth
  # tables without refitting this harness. One file per pair (the pair label is in the name). The sd override is the
  # same expression as the simulate_seat_contests() call's own (no RNG in it). Unset: nothing here runs.
  .dmp <- Sys.getenv("AUSPOL_NIGHT_DUMP", "")
  if (nzchar(.dmp)) {
    if (!grepl("[.]rds$", .dmp)) stop("NX9! AUSPOL_NIGHT_DUMP must end in .rds (the pair label is inserted before it), not ", .dmp)
    .dpath <- sub("[.]rds$", sprintf("-fed%d.rds", K$to), .dmp)
    .sdo_d <- harness_sw_net_sd(size_sd_apply(SD_OVR, X$shares, sprintf("fed%d", K$to), .level_sd, .lm(X$shares)), X$sw_draws, X$shares, .level_sd, .lm(X$shares), psd, sprintf("fed%d", K$to), "BFW", quiet = TRUE)
    saveRDS(list(pair = sprintf("fed%d", K$to), from = K$from, to = K$to, shares = X$shares, level_sd = .level_sd,
                 level_mult = .lm(X$shares), fm = X$fm, psd = psd, swd = X$sw_draws, sdo = .sdo_d,
                 seat_sd = sd_w * SEAT_SD_MULT, n_sims = N_SIMS, bo = .bo,
                 coalition_split = coalition_split_args(sprintf("fed%d", K$to), rownames(X$shares)), error_q = error_dist_args(sprintf("fed%d", K$to), colnames(X$shares)),
                 smooth = SMOOTH, seed = SEED, party_cor = X$PARTY_COR, shrink = shrink_arg, htv_ov = .htv_ov,
                 fb_smooth = FB_SMOOTH, shrink_k = SHRINK_K, flow_sd = FLOW_SD, surge_h = surge_arg,
                 surge_party = surge_party_arg, surge_from_zero = identical(Sys.getenv("AUSPOL_SURGE_FROM_ZERO", "0"), "1"),
                 surge_mu = surge_mu_arg, surge_sd = surge_sd_arg, truth = X$truth, keep = X$keep), .dpath)
    cat(sprintf("NX8  night state for fed%d saved to %s\n", K$to, .dpath))
  }
  .scc <- seat_cluster_setup(sprintf("fed%d", K$to), X$shares, tag = "BF5k")
  # seat_state_sim(): this call, plus the exact inputs saved under AUSPOL_SEAT_STATE_DUMP (R/seat_state.R, scripts/seat_quick.R)
  sim <- seat_state_sim(sprintf("fed%d", K$to), seat_cluster = .scc$seat_cluster, cluster_rho = .scc$cluster_rho, level_sd = .level_sd, sd_override = harness_sw_net_sd(size_sd_apply(SD_OVR, X$shares, sprintf("fed%d", K$to), .level_sd, .lm(X$shares)), X$sw_draws, X$shares, .level_sd, .lm(X$shares), psd, sprintf("fed%d", K$to), "BFW"), level_mult = .lm(X$shares), X$shares, X$fm, party_sd = psd, seat_sd = sd_w * SEAT_SD_MULT,
                                n_sims = N_SIMS, smooth = SMOOTH, seed = SEED,
                                shrink = shrink_arg, standing_floor = STANDING_FLOOR, override_smooth = OVERRIDE_SMOOTH, flow_cor_rho = FLOW_COR_RHO,
                                surge_h = surge_arg, surge_party = surge_party_arg,
                                surge_from_zero = identical(Sys.getenv("AUSPOL_SURGE_FROM_ZERO", "0"), "1"),
                                surge_mu = surge_mu_arg, surge_sd = surge_sd_arg,
                                party_cor = X$PARTY_COR, statewide_draws = X$sw_draws, conditional_override = .htv_ov, conditional_override_sd = attr(.htv_ov, "sd"),
                                fallback_smooth = FB_SMOOTH, shrink_k = SHRINK_K, flow_sd = FLOW_SD,
                                breakout_p = .bo$p, breakout_q = .bo$q, coalition_split = coalition_split_args(sprintf("fed%d", K$to), rownames(X$shares)), error_q = error_dist_args(sprintf("fed%d", K$to), colnames(X$shares)))
  # OUR OWN final-two scenario frequencies -- see tcp_scenarios(). Uses
  # sprintf("fed%d", K$to) rather than `eb` to match how this harness names
  # the pair at its own write sites further down.
  .scen <- tcp_scenarios(sim)
  if (!is.null(.scen) && nrow(.scen)) {
    fwrite(.scen, file.path("output", sprintf("backtest-%s-ourtcp%s.csv", sprintf("fed%d", K$to), CAL_TAG)))
    cat(sprintf("BF3t  wrote %d seat/scenario rows to backtest-%s-ourtcp%s.csv
",
                nrow(.scen), sprintf("fed%d", K$to), CAL_TAG))
  } else {
    # NOT silent. No file AND no message is indistinguishable from this
    # script never having run for the pair -- the gap the data-registry
    # discipline exists to make visible.
    cat(sprintf("BF3t! tcp_scenarios() returned no rows for %s -- ourtcp CSV NOT written
", sprintf("fed%d", K$to)))
  }
  cat(sprintf("BF3e  engine %s | surge recipient fell back: %d class(es) absent, %d seat-draws at zero share\n", sim$engine, sim$surge_recipient_fallback, sim$surge_recipient_fallback_draws))
  wp <- as.data.table(sim$win_prob)

  pa <- merge(data.table(seat = X$keep, actual = unname(X$truth)),
              wp[, .(seat, party, prob)],
              by.x = c("seat", "actual"), by.y = c("seat", "party"), all.x = TRUE)
  pa[is.na(prob), prob := 0]
  pr <- wp[, .SD[which.max(prob)], by = seat][, .(seat, pred = party, pred_p = prob)]
  res <- merge(pa, pr, by = "seat")
  stopifnot(nrow(res) == length(X$keep))
  res[, pair := sprintf("fed%d", K$to)]
  # THE FULL PER-SEAT PER-PARTY TABLE, kept. This harness used to collapse it
  # to winner-plus-argmax, so "why did IND get 0.53 in Hunter" needed a fresh
  # 10-minute run and a trace to answer. SA already wrote it; ported
  # 2026-09-06 while chasing exactly that question.
  full <- merge(wp[, .(seat, party, prob)],
                data.table(seat = X$keep, actual = unname(X$truth)), by = "seat")
  full[, is_actual := party == actual][, pair := sprintf("fed%d", K$to)]
  all_probs[[length(all_probs) + 1L]] <- full

  z <- data.frame(y = as.integer(res$pred == res$actual),
                  lo = stats::qlogis(pmin(pmax(res$pred_p, eps), 1 - eps)))
  sl <- if (length(unique(z$y)) > 1)
    stats::coef(stats::glm(y ~ lo, data = z, family = stats::binomial()))[["lo"]] else NA_real_
  # THE SECOND METRIC: seat-share RMSE of the point estimate the simulator was
  # handed, against the shares actually polled. Pete's objective (2026-09-06)
  # is overall seat log loss AND this, across every election forecast.
  nom_zero_assert_late(X$shares[X$keep, , drop = FALSE], X$nz_cells)  # "late" order only: a zeroed cell must still be 0 at the write
  .rr <- seat_share_rmse(X$shares[X$keep, , drop = FALSE], X$fb, prelift = X$nil_log)
  # PERSIST THE POINT ESTIMATE, not just the aggregate RMSE. Until 2026-09-09
  # "our predicted primary for seat X" required re-running the harness with a
  # diagnostic dump; .rr$detail (seat, party, pred_share, actual_share) was
  # already computed here every run and thrown away.
  share_detail[[length(share_detail) + 1L]] <-
    data.table::as.data.table(.rr$detail)[, pair := sprintf("fed%d", K$to)]
  cat(sprintf("BF3r fed%d: seat-share RMSE %.3f | MAE %.3f | by class %s | %d seats%s\n",
              K$to, .rr$rmse, .rr$mae,
              paste(sprintf("%s=%.2f", names(.rr$by_class), .rr$by_class), collapse = " "),
              .rr$n_seats, if (.rr$n_dropped) sprintf(" (%d unmatched dropped)", .rr$n_dropped) else ""))
  cat(sprintf("BF3  fed%d: accuracy %d/%d (%.1f%%) | Brier %.4f | log %.4f | slope %.3f%s\n",
              K$to, sum(res$pred == res$actual), nrow(res),
              100 * mean(res$pred == res$actual), mean((1 - res$prob)^2),
              -mean(log(pmax(res$prob, eps))), sl,
              if (is.finite(X$sd_w)) "" else "  [seat_sd fallback]"))
  # Seat TOTALS, not just per-seat probabilities. A covariance between
  # parties' statewide votes moves the joint distribution far more than any
  # single seat's marginal, so the criterion in
  # docs/plans/prereg-statewide-covariance.md is the total and it needs the
  # simulation's own totals matrix.
  tot_all[[length(tot_all) + 1L]] <- data.table::data.table(
    pair = sprintf("fed%d", K$to), as.data.table(sim$totals))
  res_all[[length(res_all) + 1L]] <- res
}

R <- rbindlist(res_all)
cat(sprintf("\nBF4  pooled over %d division-elections across %d elections: accuracy %.1f%%, Brier %.4f\n",
            nrow(R), uniqueN(R$pair), 100 * mean(R$pred == R$actual),
            mean((1 - R$prob)^2)))
cat("BF4  for comparison the two state backtests together hold 166 seats and 2 elections.\n")
per <- R[, .(n = .N, accuracy = round(100 * mean(pred == actual), 1),
             brier = round(mean((1 - prob)^2), 4)), by = pair]
print(per)
fwrite(R, file.path("output", sprintf("backtest-fed%s.csv", CAL_TAG)))
fwrite(rbindlist(tot_all, fill = TRUE), file.path("output", sprintf("backtest-fed-totals%s.csv", CAL_TAG)))
fwrite(rbindlist(all_probs), file.path("output", sprintf("backtest-fed-allprobs%s.csv", CAL_TAG)))
# xgb_primary_on RECORDS WHETHER pred_share BELOW IS CIRCULAR -- see
# backtest_candidate_sa.R's equivalent line for the full explanation.
# pool_sharedetail.R refuses to pool a file with this column at 1.
fwrite(rbindlist(share_detail, fill = TRUE)[, xgb_primary_on :=
       as.integer(identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1"))],
       file.path("output", sprintf("backtest-fed-sharedetail%s.csv", CAL_TAG)))
cat(sprintf("BF5  wrote output/backtest-fed%s.csv and its totals\n", CAL_TAG))
