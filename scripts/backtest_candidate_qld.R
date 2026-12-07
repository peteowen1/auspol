# Queensland 2020 -> 2024: the sixth candidate-level seat harness.
#
# Built 2026-09-07 from scripts/backtest_candidate_sa.R, which has the same
# single-pair shape. CLAUDE.md has recorded since 2026-08-25 that a Queensland
# harness is "buildable from data already on disk and does not exist yet";
# everything it needs was fetched on 2026-08-22 and has sat unused since.
#
# WHY IT IS WORTH BUILDING. Three reasons, in order:
#   1. Pete's objective is pooled seat log loss and seat-share RMSE across
#      EVERY election we forecast. Queensland 2024 adds 93 seat-elections to
#      1,549, and it is a jurisdiction the other five do not cover -- one
#      merged Coalition party, so a class structure no other harness has.
#   2. AE Forecasts publishes qld2024 (93 seats, log loss 0.3578), so this is
#      one more election where the benchmark can be scored against us rather
#      than quoted at us.
#   3. The emergence sample is 20 winners over nine elections and that is the
#      binding constraint on every salience question now open. Queensland is
#      the cheapest way to grow it.
#
# WHAT DIFFERS FROM THE OTHER FIVE, and why:
#   * FLOWS COME FROM QUEENSLAND'S OWN 2020 DISTRIBUTION (ecq-qld-transfers),
#     not from a federal election. Every other state harness borrows federal
#     flows because its own commission publishes none for the prior election;
#     the ECQ publishes both, so the state's own preferences are used, and
#     qld2020 is strictly before qld2024 so nothing leaks.
#   * NO ONE NATION CONCENTRATION ARM. The SA harness carries one, keyed on
#     `region == "sa"` in the transposed-federal file with a hardcoded
#     Frome -> Ngadjuri rename. It is SA-specific and off by default; it is
#     not ported rather than being ported wrongly.
#   * Queensland's Coalition is a single merged party (LNP), so the
#     three-cornered contests the WA and federal harnesses handle do not
#     arise here.
#
# Emits BQ* codes.
options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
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

# ARM B of docs/plans/prereg-calibration.md. A multiplier on the per-seat
# spread, so the simulation carries more genuine seat-level uncertainty. Default
# 1 reproduces the published behaviour exactly; the run prints what it applied,
# because CLAUDE.md records an experiment whose edit never ran and whose
# byte-identical output read as "this input does not matter".
SEAT_SD_MULT <- as.numeric(Sys.getenv("AUSPOL_SEAT_SD_MULT", "1"))
if (!is.finite(SEAT_SD_MULT) || SEAT_SD_MULT <= 0)
  stop("AUSPOL_SEAT_SD_MULT must be a positive number; got ", SEAT_SD_MULT)
# PORTED FROM THE FEDERAL HARNESS 2026-09-06: simulate_seat_contests() computes
# sd_cell from `level_sd` and IGNORES seat_sd whenever level_sd is given, and
# level_sd is on by default, so `seat_sd * SEAT_SD_MULT` at the call site was
# inert here while this printed "applied". The multiplier now scales whichever
# spread is actually in force, and the message says which.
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

# ARM B/C of docs/plans/prereg-statewide-covariance.md. AUSPOL_PARTY_COR=shrunk
# correlates the parties' statewide deviations instead of drawing them
# independently. Empty (the default) reproduces the previous behaviour exactly.
# THE MATRIX IS CHOSEN PER TARGET, and the target is not known yet -- this
# harness picks its pair further down. So only the MODE is read here and the
# matrix itself is fetched beside the pair, by statewide_cor(). Until
# 2026-09-07 every harness read one all-pairs correlation and scored against
# it, including the pairs that were in the fit, so an election was correlated
# using its own statewide swing. See
# docs/plans/prereg-statewide-cov-loo-2026-09-07.md.
PARTY_COR <- NULL

# Read from the environment like the federal and Victorian harnesses, and
# tagged into the filename below. Hardcoded, this script could not be run
# at the same sim count as the arms it is compared against, and a paired
# comparison across jurisdictions at different sim counts is not paired.
N_SIMS <- as.integer(Sys.getenv("AUSPOL_N_SIMS", "20000"))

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
  if (as.numeric(Sys.getenv("AUSPOL_SURGE_H", "0")) > 0) "-surge" else "",
  if (SEAT_SD_MULT != 1) sprintf("-m%s", format(SEAT_SD_MULT, nsmall = 1)) else "",
  if (as.numeric(Sys.getenv("AUSPOL_SHRINK", "0")) != 0)
    sprintf("-sh%s", sub("0[.]", "", format(as.numeric(Sys.getenv("AUSPOL_SHRINK")), nsmall = 2)))
  else "",
  if (as.numeric(Sys.getenv("AUSPOL_FALLBACK_SMOOTH", "0")) != 0)
    sprintf("-fb%s", sub("0[.]", "", format(as.numeric(Sys.getenv("AUSPOL_FALLBACK_SMOOTH")), nsmall = 2)))
  else "",
  if (as.numeric(Sys.getenv("AUSPOL_FLOW_SD", "0")) != 0)
    sprintf("-fsd%s", sub("[.]", "", format(as.numeric(Sys.getenv("AUSPOL_FLOW_SD")), nsmall = 1)))
  else "",
  # Same omission as the flow-model tag below, found in the same pass: this
  # switch was added 2026-09-16 and changed behaviour without changing the
  # filename.
  if (as.numeric(Sys.getenv("AUSPOL_FALLBACK_FLOW_SD", "0")) != 0)
    sprintf("-ffsd%s", sub("[.]", "", format(as.numeric(Sys.getenv("AUSPOL_FALLBACK_FLOW_SD")), nsmall = 1)))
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
  if (as.numeric(Sys.getenv("AUSPOL_ELASTIC_OVER", "0")) != 0)
    sprintf("-el%s", sub("[.]", "", format(as.numeric(Sys.getenv("AUSPOL_ELASTIC_OVER")), nsmall = 1)))
  else "",
  switch(Sys.getenv("AUSPOL_SEAT_SWING_PORT", "0"), "1" = "-port", "2" = "-port2", ""),
  # "-corraw" and "-cor" are DIFFERENT correlation matrices. Both used to tag
  # "-cor", so running the raw arm and then the shrunk one wrote the second
  # over the first and a before/after comparison compared an arm with itself.
  # KEYED ON THE SWITCH, NOT ON THE MATRIX. PARTY_COR is now fetched per
  # target, which happens AFTER this tag is built, so testing the matrix
  # here silently dropped "-cor" from every filename while the run still
  # used a correlation -- a file whose name says one arm and whose
  # contents are another, which is the fingerprint failure this tag exists
  # to prevent.
  if (!Sys.getenv("AUSPOL_PARTY_COR", "") %in% c("", "off"))
    (if (identical(Sys.getenv("AUSPOL_PARTY_COR"), "raw")) "-corraw" else "-cor")
  else "",
  if (N_SIMS != 20000L) sprintf("-n%d", N_SIMS) else "",
  if (!is.null(.level_sd)) sprintf("-lv%s", gsub("[.]", "", paste(format(.level_sd, nsmall=2), collapse="_"))) else "",
  .arm_fingerprint, .code_tag)

# READ FROM THE ENVIRONMENT, like the federal harness. AUSPOL_SEED is in
# scripts/published_flags.R, and until 2026-09-07 this harness hardcoded 42
# and ignored it -- so a reseed run to measure the noise floor returned
# byte-identical output, and the only tell was that it was TOO identical.
SEED <- as.integer(Sys.getenv("AUSPOL_SEED", "42")); # INSURGENCY SURGE, against docs/plans/prereg-insurgency-surge.md. Wired here on
# 2026-08-26 after a four-arm comparison produced BYTE-IDENTICAL results for the
# surge arm and the do-nothing arm in this harness -- the "this input does not
# matter" signature. It was implemented in seat_sim.R and wired into the federal
# and WA harnesses only, so three of five compared the surge against itself.
# Third breach of the fix-everywhere rule in one day.
SURGE_H <- as.numeric(Sys.getenv("AUSPOL_SURGE_H", "0"))
if (SURGE_H > 0)
  cat(sprintf("BQ0s surge hazard %.4f, size N(15.6, 6.1), floor 2%%
", SURGE_H))
# Arm B default: NULL, so a bare run is byte-identical.
SD_OVR <- NULL
SMOOTH <- 0.15; eps <- 1e-6
P <- election_data_path()
# WHICH PAIR THIS RUN SCORES, selected with AUSPOL_QLD_PAIR (default "2024").
# qld2017 was recovered on 2026-09-07 from the commission's old results site via
# the Internet Archive, which makes qld2017 -> qld2020 scoreable.
#
# THE TWO PAIRS DO NOT SHARE A FLOW SOURCE, and that is the substantive
# difference between them:
#
#   2024  Queensland's OWN qld2020 distribution. It predates the election being
#         scored, so nothing leaks, and it is the right preferences for the
#         jurisdiction.
#   2020  FEDERAL 2019 flows. The 2017 results package carries no preference
#         distribution at all, and using qld2020's own transfers here would put
#         the election being predicted on both sides. Federal is defensible
#         because both are COMPULSORY preferential -- which is exactly the test
#         New South Wales fails, where ~12% of ballots exhaust and CLAUDE.md
#         records pooling Queensland into NSW costing 0.194 of log score.
#
# THE 2015 AND 2017 PAIRS (added 2026-10-13) have no published Queensland
# distribution of preferences before them, so their flows are the nearest
# EARLIER federal election's event rows (`flow_from`: the structure) with each
# class's Labor-versus-Coalition split tilted to the PREVIOUS Queensland
# election's blended estimate (`flow_est_from`, output/flows-state-blend.csv;
# R/flow_estimate.R). `flow_est_from` must equal the pair's own previous
# election: the target's row is built from the results being predicted.
#   2012  prev qld2009. As 2015: optional preferential, 89 districts at both ends (the 2008
#         redistribution preceded 2009), flows from federal 2010 tilted to the qld2009 estimate.
#   2015  prev qld2012. Optional preferential, so the estimate's exhaust is
#         discarded (this harness has no exhaust path) and the conditional
#         Labor share is used. 89 districts at both ends, no redistribution.
#   2017  prev qld2015. 89 -> 93 districts after the 2017 redistribution:
#         the prior is the NOTIONAL result on the 2017 boundaries when
#         external/elections/notional/qld-2017-from-2015-firstprefs.csv exists
#         (scripts/build_state_notionals.py), else the seats whose name is in both
#         years are scored and the rest are LOGGED as unscored (partial_ok).
# `fa`/`fb`/`win_files` are relative to the election data directory;
# "../reference/ecq/..." reaches the files built by
# scripts/build_qld_2012_2015_inputs.R (the 2012 file there files Katter's party
# under OTH_RIGHT like every other Queensland year; the older file files it as OTH).
QLD_PAIRS <- list(
  "2012" = list(to = 2012L, from = 2009L,
                fa = "ecq-2009-qld-firstprefs.csv",
                fb = "../reference/ecq/ecq-2012-qld-firstprefs-kapfix.csv",
                flow_file = "aec-fed-transfers.csv", flow_from = "fed2010",
                flow_est_from = "qld2009",
                win_files = "../reference/ecq/ecq-qld-winners-2012-2015.csv",
                partial_ok = FALSE, asof = "2012-03-24"),
  "2015" = list(to = 2015L, from = 2012L,
                fa = "../reference/ecq/ecq-2012-qld-firstprefs-kapfix.csv",
                fb = "ecq-2015-qld-firstprefs.csv",
                flow_file = "aec-fed-transfers.csv", flow_from = "fed2013",
                flow_est_from = "qld2012",
                win_files = "../reference/ecq/ecq-qld-winners-2012-2015.csv",
                partial_ok = FALSE, asof = "2015-01-31"),
  "2017" = list(to = 2017L, from = 2015L,
                fa = "ecq-2015-qld-firstprefs.csv",
                fb = "ecq-2017-qld-firstprefs.csv",
                flow_file = "aec-fed-transfers.csv", flow_from = "fed2016",
                flow_est_from = "qld2015",
                win_files = "ecq-2017-qld-winners.csv",
                partial_ok = TRUE, asof = "2017-11-25"),
  "2020" = list(to = 2020L, from = 2017L,
                fa = "ecq-2017-qld-firstprefs.csv",
                fb = "ecq-2020-qld-firstprefs.csv",
                flow_file = "aec-fed-transfers.csv", flow_from = "fed2019",
                win_files = "ecq-qld-winners.csv",
                partial_ok = FALSE, asof = "2020-10-31"),
  "2024" = list(to = 2024L, from = 2020L,
                fa = "ecq-2020-qld-firstprefs.csv",
                fb = "ecq-2024-qld-firstprefs.csv",
                flow_file = "ecq-qld-transfers.csv", flow_from = "qld2020",
                win_files = "ecq-qld-winners.csv",
                partial_ok = FALSE, asof = "2024-10-26"))
.k <- Sys.getenv("AUSPOL_QLD_PAIR", "2024")
if (!.k %in% names(QLD_PAIRS))
  stop("AUSPOL_QLD_PAIR must be one of ", paste(names(QLD_PAIRS), collapse = ", "),
       " and was ", sQuote(.k))
PAIR <- QLD_PAIRS[[.k]]
TO   <- PAIR$to
FROM <- PAIR$from
TGT  <- sprintf("qld%d", TO)
PRV  <- sprintf("qld%d", FROM)
FLOW_FROM <- PAIR$flow_from
cat(sprintf("BQ0p pair %s -> %s | flows from %s (%s)
",
            PRV, TGT, FLOW_FROM, PAIR$flow_file))

# The correlation matrix for THIS target. The source is printed because a
# silent fallback is the failure this repo keeps finding: a run using a
# different input from the one its log implies.
if (!Sys.getenv("AUSPOL_PARTY_COR", "") %in% c("", "off")) {
  PARTY_COR <- statewide_cor(TGT,
                             mode = if (identical(Sys.getenv("AUSPOL_PARTY_COR"), "raw")) "raw" else "shrunk")
  cat(sprintf("COV  party correlation ON (%s): cor(ONP,LNP) = %+.2f | %s\n",
              Sys.getenv("AUSPOL_PARTY_COR"), PARTY_COR["ONP", "LNP"],
              attr(PARTY_COR, "cor_source")))
}

need <- c(PAIR$fa, PAIR$fb, PAIR$win_files, PAIR$flow_file)
miss <- need[!file.exists(file.path(P, need))]
if (length(miss)) {
  stop("Missing ", paste(miss, collapse = ", "), ". Run ",
       "scripts/fetch_preferences_qld.R and, for the 2020 pair, ",
       "scripts/fetch_preferences_qld2017.R.")
}

fa <- fread(file.path(P, PAIR$fa), showProgress = FALSE)
fb <- fread(file.path(P, PAIR$fb), showProgress = FALSE)
# STATE NOTIONAL (AUSPOL_STATE_NOTIONAL, R/state_notional.R): on a pair preceded by a
# redistribution the prior is rebuilt on the target's boundaries from booth results.
# Neither Queensland pair had one; called so the log says so.
.snp <- state_notional_prior("qld", PAIR$from, PAIR$to); if (!is.null(.snp)) fa <- .snp
# TGT_ not TGT inside the brackets: `election` is a column of the winners table
# and a bare symbol on either side of == binds to the column, which is this
# repo's most-repeated fault.
TGT_ <- TGT
win <- rbindlist(lapply(file.path(P, PAIR$win_files), fread, showProgress = FALSE))[
  election == TGT_, .(seat, winner)]
if (!nrow(win)) stop("No winners recorded for ", TGT, " in ", paste(PAIR$win_files, collapse = ", "))
stopifnot(!anyDuplicated(win$seat))
FLOW_FROM_ <- FLOW_FROM
tx <- fread(file.path(P, PAIR$flow_file),
            showProgress = FALSE)[election == FLOW_FROM_]
# Guard on the row count as well as the id: all() over an empty table is TRUE,
# which is the guard-that-cannot-fail pattern CLAUDE.md records.
stopifnot(nrow(tx) > 100L, all(tx$election == FLOW_FROM))
# Pairs with no Queensland distribution: tilt the earlier federal rows' Labor-versus-
# Coalition split to the PREVIOUS Queensland election's blended estimate (R/flow_estimate.R).
if (!is.null(PAIR$flow_est_from)) {
  # the estimate row must be this pair's own previous election -- never the target's
  stopifnot(identical(PAIR$flow_est_from, PRV))
  EST_FLOW <- state_blend_flows(PAIR$flow_est_from, target = TGT)
  cat(sprintf("BQ1f flows: %s event rows tilted to the %s blended estimate (%d classes)\n",
              FLOW_FROM, PAIR$flow_est_from, nrow(EST_FLOW)))
  tx <- flows_tilt_to_estimate(tx, EST_FLOW, code = "BQ1f")
}
# NEITHER PAIR POOLS. For the 2024 pair tx already IS Queensland's own
# transfers, and AUSPOL_QLD_FLOWS=1 (published) would pool qld2020 into itself.
# For the 2020 pair tx is federal 2019 and pooling would draw qld2020 in --
# the election being predicted -- which is leakage. The other harnesses pool
# because they start from federal flows and their target is not in the pool.
# SWITCHES THIS HARNESS CANNOT HONOUR. It uses Queensland's own transfers and
# has no external-flow pooling and no One Nation concentration arm, so these
# do nothing here. Until 2026-09-07 five of them still altered CAL_TAG, which
# meant a run with one set wrote a differently-NAMED file that was identical
# to the baseline -- an arm that looks like it ran and did not, the failure
# this repo has recorded more than once. They are out of the tag, and setting
# one now STOPS rather than being quietly ignored.
.inert <- c("AUSPOL_QLD_FLOWS", "AUSPOL_WA_FLOWS", "AUSPOL_WA_CUTOFF", "AUSPOL_QLD_CUTOFF",
            "AUSPOL_WA_DROP_3C", "AUSPOL_WA_DROP_LNP", "AUSPOL_ONP_CONC_SD")
# Compared against the PUBLISHED value, not against "0": the registry itself
# sets AUSPOL_QLD_FLOWS=1 for every harness, so a bare run must not trip this.
# Only a value the caller deliberately changed counts.
.pub <- function(v) if (exists("PUBLISHED_FLAGS") && v %in% names(PUBLISHED_FLAGS)) PUBLISHED_FLAGS[[v]] else "0"
.set <- .inert[vapply(.inert, function(v) !identical(Sys.getenv(v, ""), .pub(v)) &&
                        !Sys.getenv(v, "") %in% c("0", ""), logical(1))]
if (length(.set)) {
  stop("These switches do nothing in the Queensland harness and would have ",
       "produced a differently-named file identical to the baseline: ",
       paste(.set, collapse = ", "),
       ". It takes its flows from one named source per pair with no external ",
       "pooling, and has no ONP concentration arm. Unset them, or run a ",
       "harness that implements them.")
}
fm <- build_flow_matrix(tx, min_n = 3L)
cat(sprintf("\nBQ1  flow matrix from %s: %d exclusions\n",
            FLOW_FROM, uniqueN(tx[, paste(seat, round)])))

wide <- dcast(fa, seat ~ party, value.var = "votes", fill = 0)
mat <- as.matrix(wide[, -1, with = FALSE]); rownames(mat) <- wide$seat
mat <- 100 * mat / rowSums(mat)
st_a <- fa[, .(v = sum(votes)), by = party][, setNames(100 * v / sum(v), party)]
st_b <- fb[, .(v = sum(votes)), by = party][, setNames(100 * v / sum(v), party)]
# AUSPOL_FORECAST_MODE=1: predicted statewide, not the oracle (R/forecast_statewide.R).
st_b <- forecast_statewide_or_oracle("qld", PAIR$to, PAIR$asof, colnames(mat), st_a, st_b,
                                     code = "BQ0", n_sims = N_SIMS, seed = as.integer(Sys.getenv("AUSPOL_SEED", "42")))
# audit F4 (AUSPOL_HARNESS_SW_DRAWS, R/forecast_statewide.R): the statewide draws behind sb, read before anything drops attributes
SWD <- attr(st_b, "draws")
# RE-ENTRY PRIOR, docs/plans/prereg-reentry-prior-2026-09-07.md. A class
# contesting this seat but not the last one has no prior share, so swinging
# zero forward leaves approximately zero -- 1,418 seat-class rows across the
# corpus, costing 5.27 points of mean absolute error against 3.25 for the
# model. Kimberley 2001 is the case: Labor did not stand there in 1996,
# Carol Martin won it with 42.2%, and the model projected 2.1%.
REENTRY_CELLS <- attr(reentry_apply_harness(mat, fa, fb, st_b,
                             target = TGT,
                             pairs = all_election_pairs(), code = "BQ1r"),
                      "reentry")

# ONE NATION IN SEATS WITH NO STATE HISTORY (AUSPOL_ONP_NEWSEAT_RULE, default "0" = nothing happens
# here). One Nation stood in every Queensland pair's previous election, so prepare() only records which
# seats it held a vote in. R/onp_newseat.R, docs/plans/prereg-onp-newseat-rule-2026-10-25.md.
ONN_RULE <- onp_newseat_rule()
.onn_hist <- NULL; .onn_stand <- fb[fb$party == "ONP" & fb$votes > 0, unique(seat)]
if (ONN_RULE) {
  .onn <- onp_newseat_prepare(mat, st_a, .onn_stand, TGT, code = "ONN1")
  mat <- .onn$mat; st_a <- .onn$prev_level; .onn_hist <- .onn$history
}
parties <- colnames(mat); shares <- mat

# STRONGHOLD ELASTICITY, against docs/plans/prereg-stronghold-elasticity.md.
# Default OFF; a plain run is byte-identical.
#
# A uniform swing takes the same POINTS from a seat holding 67% as from one
# holding 30%. Measured across 2,878 observations, that is right on average and
# badly wrong in one specific place: a STRONGHOLD of a party FALLING statewide,
# where proportional nearly halves the error (MAE 6.964 -> 3.848 at >1.5x
# over-index, n=102). For all parties regardless of direction the same band has
# uniform better by 1.155, so the effect is conditional on falling.
#
# Both thresholds are FIXED by the plan and are not tuned here.
ELASTIC   <- as.numeric(Sys.getenv("AUSPOL_ELASTIC_OVER", "0"))   # 0 = off; 1.5 = on
ELASTIC_D <- as.numeric(Sys.getenv("AUSPOL_ELASTIC_FALL", "2"))   # min statewide fall
n_elastic <- 0L; elastic_seats <- character(0)
# Which (seat, party) cells the rule cut. Renormalisation must NOT hand a
# stronghold back a share of the vote just taken off it -- measured on
# MacKillop, plain renormalisation undid 38% of the cut (35.3 -> 40.6).
DEV_SLOPE <- dev_slopes_for(union(parties, names(st_b)))
  .cond <- Sys.getenv("AUSPOL_DEV_SLOPE_MODE", "") %in% c("conditional", "screened")
  .screened <- identical(Sys.getenv("AUSPOL_DEV_SLOPE_MODE", ""), "screened")
  # Off by default -- see the matching comment in backtest_candidate_fed.R.
  .honour_departed <- Sys.getenv("AUSPOL_HONOUR_DEPARTED", "0") %in% c("1", "TRUE", "true")
  .departed_hold <- Sys.getenv("AUSPOL_DEPARTED_HOLD", "0") %in% c("1", "TRUE", "true")   # docs/plans/prereg-departed-hold-fixed-2026-10-04.md
  .succ_on <- departed_successor_mode() != "0"   # docs/plans/prereg-departed-successor-flag-2026-10-07.md
  if (.succ_on && .departed_hold) stop("AUSPOL_DEPARTED_SUCCESSOR holds its own cells; do not combine it with AUSPOL_DEPARTED_HOLD", call. = FALSE)
  .SUCC_RATE <- departed_successor_rates(TGT)   # NULL when off: byte-identical
  .GAP_RESTAND <- identical(ind_gap_restand_mode(), "1")   # AUSPOL_IND_GAP_RESTAND (off): IND gap carried only when an earlier IND candidate re-stands (IGR1 lines); prereg-ind-gap-restand-2026-10-25.md
  if (.succ_on) { cat(sprintf("DSR1 departed successor rates (%s): %d seat(s) for %s, held through renormalisation
", departed_successor_mode(), length(.SUCC_RATE), TGT)); .departed_hold <- TRUE }
  .hold_min <- as.numeric(Sys.getenv("AUSPOL_DEPARTED_HOLD_MIN_PRIOR", "0"))   # arm B (amendment 2026-10-05): hold only classes with at least this prior seat share
.returns <- if (.cond) tryCatch(candidate_returns(PRV, TGT), error = function(e) {
  cat(sprintf("BQ1c! conditional slopes unavailable: %s
", conditionMessage(e))); NULL }) else NULL
if (.cond && !is.null(.returns))
  cat(sprintf("BQ1c conditional slopes ON: %d of %d seat-classes returning
",
              sum(.returns$same), nrow(.returns)))
# PORTED FROM THE FEDERAL HARNESS 2026-09-05, per this repo's rule that a fix
# to one harness is a fix to all of them. Both default OFF, so the default path
# is byte-identical until an arm sets them.
#   AUSPOL_MP_SLOPE        -- returning MEMBER (0.954) vs returning also-ran
#                             (0.800); the shipped slope pooled them at 0.907.
#   AUSPOL_DEFECT_DISCOUNT -- the measured form of the very exclusion the
#                             comment below argues for: a sitting major-party
#                             member re-contesting under a non-major label
#                             brings 0.282 of their major vote, ADDED to that
#                             class's base rather than replacing it. Fitted
#                             federally; MacKillop (62.3 -> 14.8) is the case
#                             that sets the discount low.
  .MP_SLOPE <- NULL
  if (identical(Sys.getenv("AUSPOL_MP_SLOPE", "0"), "1")) {
    # Values are READ FROM DISK, per target election, never hard-coded. The first
    # version of this tier carried c(IND = 0.954, OTH_RIGHT = 0.954, GRN = 0.994,
    # ONP = 0.610) from an uncommitted fit that had seen the elections it was then
    # scored on. Refitted leave-one-election-out (scripts/fit_mp_slope.R) the tier
    # is real -- the member/also-ran gap is positive in 18 of 18 folds -- but three
    # of those four numbers were wrong, and ONP's was the also-ran slope written
    # into the member row over ZERO member observations.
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
    .mpt <- data.table::fread(.mpf, showProgress = FALSE)
    .tgt <- TGT                       # copied to a differently-named local: a bare
    .row <- .mpt[.mpt$target == .tgt & is.finite(.mpt$member), ]  # `target` inside
    if (!nrow(.row))                                              # `[` would bind
      stop("no leave-one-out MP slopes for ", .tgt, " in ", .mpf) # to the column
    if (!identical(Sys.getenv("AUSPOL_MP_SLOPE_GRN", "0"), "1"))
      .row <- .row[.row$party != "GRN", ]   # GRN's member/also-ran gap is ~0
    .MP_SLOPE <- stats::setNames(as.numeric(.row$member), .row$party)
  }
  cat(sprintf("BQ1m  MP tier: %s
  ",
              if (is.null(.MP_SLOPE)) "OFF" else
                paste(sprintf("%s=%.4f", names(.MP_SLOPE), .MP_SLOPE), collapse = " ")))
# PORTED to fit_defector_discount() 2026-09-09 -- was a frozen 0.282 snapshot
# of one federal-only run; now pooled across all six jurisdictions, refit
# leave-this-target-out. See R/candidate_returns.R's docs.
.defect <- NULL
if (identical(Sys.getenv("AUSPOL_DEFECT_DISCOUNT", "0"), "1")) {
  .fd <- tryCatch(fit_defector_discount(TGT), error = function(e) {
  cat(sprintf("BQ0d! defector-discount fit FAILED, no discount applied: %s
",
              conditionMessage(e)))
  list(discount = NULL, discount_mp = NULL, discount_loser = NULL, n = 0L)
})
  if (is.null(.fd$discount)) {
    cat(sprintf("BQ0d! only %d defector case(s) (need >=5); no discount applied\n", .fd$n))
  } else {
    cat(sprintf("BQ0d defector discount %.3f from %d cases (target excluded, pooled all jurisdictions)\n",
                .fd$discount, .fd$n))
    .defect <- .fd$discount
  }
}
# THE BASE VALUE, not just the slope -- see personal_prior_vote()'s docs.
# SPLIT SLOPE (AUSPOL_SPLIT_SLOPE=1, default OFF -- unset reproduces this
# harness byte-for-byte). Gives the returning and departed portions of a
# class's prior vote their own fitted slope instead of one slope chosen by
# a binary flag. docs/plans/prereg-partial-return-split-slope-2026-09-09.md
# FITTED CONDITIONAL SLOPES (AUSPOL_FIT_SLOPES=1, default OFF). Replaces the
# eight hardcoded same/new constants with a leave-this-target-out fit;
# structure untouched. docs/plans/prereg-fit-conditional-slopes-2026-09-09.md
.fitsl <- if (identical(Sys.getenv("AUSPOL_DISPERSION_SLOPE", "0"), "1")) {
  fit_dispersion_slopes(TGT)
} else if (identical(Sys.getenv("AUSPOL_FIT_SLOPES", "0"), "1")) {
  fit_conditional_slopes(TGT)
} else NULL
if (!is.null(.fitsl)) cat(sprintf("FS1  fitted slopes | same %s | new %s
",
  paste(sprintf("%s=%.3f", names(.fitsl$same), .fitsl$same), collapse=" "),
  paste(sprintf("%s=%.3f", names(.fitsl$new),  .fitsl$new),  collapse=" ")))
# MINOR-TO-MINOR DEFECTOR DISCOUNT reaching base_pred, not just the xgb
# feature. docs/reviews/base-pred-blind-to-tonights-fixes-2026-09-16.md:
# AUSPOL_MINOR_DEFECT was wired into fit_xgb_primary_v6.R's own
# personal_prior_vote() call only, so base_pred (built HERE) kept using the
# undiscounted own_prev_pcv -- Stephen Andrew's full 31.66% ONP history,
# unconditionally, at Mirani. Same shape as major_discount/.defect above.
#
# DELIBERATELY A DIFFERENT FLAG from AUSPOL_MINOR_DEFECT (which reaches only
# fit_xgb_primary_v6.R and stays published ON). This one was ALSO named
# AUSPOL_MINOR_DEFECT until 2026-09-16 late, defaulting "0" in this file --
# but published_flags.R already set AUSPOL_MINOR_DEFECT="1" for the OTHER
# purpose, and apply_published_flags() fills every unset caller from it
# before this line's own Sys.getenv runs. So the "0" default here was never
# reached in a bare/published run, and the base_pred wiring -- tested and
# found net-negative, explicitly NOT shipped -- was silently live in every
# harness anyway. Renamed so the two purposes cannot share one flag again;
# this one stays out of published_flags.R entirely.
.minor_disc <- NULL; .minor_disc_loser <- NULL
if (identical(Sys.getenv("AUSPOL_MINOR_DEFECT_BASE_PRED", "0"), "1") &&
      !identical(Sys.getenv("AUSPOL_MINOR_DEFECT", "1"), "0")) {  # same outer switch as fit_seats_full.R:959 (audit F20)
  .mfd <- tryCatch(fit_minor_defector_discount(TGT), error = function(e) {
    cat(sprintf("BQ0n! minor-defector fit FAILED, no discount applied: %s\n", conditionMessage(e)))
    list(discount = NULL, discount_mp = NULL, discount_loser = NULL, n = 0L)
  })
  if (is.null(.mfd$discount)) {
    cat(sprintf("BQ0n! only %d minor-defector case(s) (need >=5); no discount applied\n", .mfd$n))
  } else {
    cat(sprintf("BQ0n minor-defector discount %.3f from %d cases (target excluded)\n",
                .mfd$discount, .mfd$n))
    .minor_disc <- .mfd$discount
    # REVISED 2026-09-18: a confirmed sitting-member switcher now gets NO
    # discount (see personal_prior_vote()'s own doc) -- .minor_disc here is
    # only the fallback rate for unknown sitting status.
    if (!is.null(.mfd$discount_loser) && is.finite(.mfd$discount_loser)) {
      .minor_disc_loser <- .mfd$discount_loser
      cat(sprintf("BQ0n  two-rate: sitting-member NO DISCOUNT, non-sitting %.3f, unknown-status %.3f\n", .minor_disc_loser, .minor_disc))
    }
  }
}
.split <- split_slope_context(PRV, TGT)
.own_prev <- if (.cond) tryCatch(personal_prior_vote(PRV, TGT, major_discount = .defect, minor_discount = .minor_disc, minor_discount_loser = .minor_disc_loser), error = function(e) { cat(sprintf("BQ1p! personal_prior_vote() FAILED; class-level bases kept and NO transfer removed: %s\n", conditionMessage(e))); NULL }) else NULL
# BY-ELECTION AS THE SEAT BASELINE (AUSPOL_BYELECTION_PRIOR=1): a by-election between the two
# general elections where both majors stood replaces the seat's prior row (R/byelection_prior.R,
# external/reference/byelections/byelection-results.csv). docs/plans/prereg-byelection-prior-2026-09-18.md
if (Sys.getenv("AUSPOL_BYELECTION_PRIOR", "0") %in% c("1", "blend")) {
  mat <- tryCatch(byelection_prior(mat, PRV, TGT, weight = if (identical(Sys.getenv("AUSPOL_BYELECTION_PRIOR"), "blend")) 0.5 else 1), error = function(e) { cat(sprintf("BF0b! by-election prior FAILED, prior kept: %s\n", conditionMessage(e))); mat })
  .by <- attr(mat, "byelection")
  if (!is.null(.by)) cat(sprintf("BF0b by-election prior: %d seat(s) replaced%s%s\n", length(.by$applied),
                                if (length(.by$applied)) paste0(" (", paste(.by$applied, collapse = ", "), ")") else "",
                                if (length(.by$skipped)) paste0("; SKIPPED ", paste(.by$skipped, collapse = ", ")) else ""))
}
mat <- remove_transferred_votes(mat, .own_prev)  # the vote moves with the person; see personal_prior_vote()
mat <- (function(m) {
  # A DEPARTED DEFECTOR'S VOTE GOES HOME (AUSPOL_DEPARTED_ORIGIN: "1" = leave-
  # target-out median share, "mean" = mean). docs/plans/prereg-departed-origin-return-2026-09-18.md
  .dor <- Sys.getenv("AUSPOL_DEPARTED_ORIGIN", "0")
  if (!.dor %in% c("1", "mean")) { if (!.dor %in% c("0", "")) cat(sprintf("BF0o! AUSPOL_DEPARTED_ORIGIN=%s is not a mode (\"1\" or \"mean\") -- treated as OFF\n", .dor)); return(m) }
  .fdo <- tryCatch(fit_departed_origin_return(TGT, stat = if (.dor == "mean") "mean" else "median"),
                   error = function(e) { cat(sprintf("BF0o! departed-origin fit FAILED, nothing routed: %s
", conditionMessage(e))); NULL })
  if (is.null(.fdo) || is.null(.fdo$frac)) { cat(sprintf("BF0o! departed-origin: %d case(s), no rate fitted, nothing routed
", if (is.null(.fdo)) 0L else .fdo$n)); return(m) }
  m2 <- route_departed_origin(m, PRV, TGT, .fdo$frac)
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
  .fmd <- tryCatch(fit_major_departed_slope(TGT), error = function(e) { cat(sprintf("BF0m! major slope fit FAILED, majors keep slope 1: %s\n", conditionMessage(e))); NULL })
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
.permit <- if (.screened) salience_permit_for(TGT, PRV, "qld") else NULL
.sa_slope <- function(p, seats) {
  if (.screened && !is.null(.permit)) {
    pv <- .permit[.permit$party == p, ]
    lut <- .permit_lut(pv)
    pm <- unname(lut[seats]); # a missing permit row is NOT a permit (NA = silent; 2026-09-20)
    return(screened_slopes(p, seats, .returns, pm, same_mp = .MP_SLOPE, major_departed = .MAJDEP, major_present = .MAJPRES, honour_departed = .honour_departed, with_flags = .departed_hold, successor_rate = .SUCC_RATE, gap_restand = .GAP_RESTAND, same = if (is.null(.fitsl)) formals(screened_slopes)$same else .fitsl$same, new = if (is.null(.fitsl)) formals(screened_slopes)$new else .fitsl$new))
  }
  if (.cond && !is.null(.returns)) return(conditional_slopes(p, seats, .returns, gap_restand = .GAP_RESTAND, same_mp = .MP_SLOPE, major_departed = .MAJDEP, major_present = .MAJPRES, same = if (is.null(.fitsl)) formals(conditional_slopes)$same else .fitsl$same, new = if (is.null(.fitsl)) formals(conditional_slopes)$new else .fitsl$new))
  DEV_SLOPE[[p]]
}
cat(sprintf("BQ1d  dev slopes: %s%s
",
            if (all(DEV_SLOPE == 1)) "all 1.000 (uniform swing)" else
              paste(sprintf("%s=%.3f", names(DEV_SLOPE), DEV_SLOPE), collapse=" "),
            if (length(attr(DEV_SLOPE, "absent")))
              paste0(" | not contested here: ",
                     paste(attr(DEV_SLOPE, "absent"), collapse=",")) else ""))
pinned <- matrix(FALSE, nrow(mat), ncol(mat), dimnames = dimnames(mat))
  HELD <- matrix(FALSE, nrow(mat), ncol(mat), dimnames = dimnames(mat))

for (p in parties) if (p %in% names(st_b) && p %in% names(st_a)) {
  d_state <- st_b[[p]] - st_a[[p]]
  .sl <- .sa_slope(p, rownames(mat))
  .hd <- attr(.sl, "departed"); if (.departed_hold && !is.null(.hd)) HELD[, p] <- ((.hd %in% TRUE) & (mat[, p] >= .hold_min)) %in% TRUE
  x_p <- .own_x(p, rownames(mat), mat[, p])
  val <- if (is.null(.split)) dev_slope(x_p, st_a[[p]], st_b[[p]], .sl) else
    split_dev_slope(x_p, .split$frac(p, rownames(mat)), st_a[[p]], st_b[[p]], .split$s_ret, .split$s_dep)
  if (ELASTIC > 0 && d_state < -ELASTIC_D && st_a[[p]] > 0) {
    over <- x_p / st_a[[p]]
    hit  <- is.finite(over) & over > ELASTIC
    if (any(hit)) {
      val[hit] <- pmax(0, x_p[hit] * st_b[[p]] / st_a[[p]])
      pinned[hit, p] <- TRUE
      n_elastic <- n_elastic + sum(hit)
      elastic_seats <- c(elastic_seats, sprintf("%s:%s", p, rownames(mat)[hit]))
    }
  }
  shares[, p] <- val
}
# Re-entry prior lands here, on the POST-SWING projection. See BQ1r above.
# The prediction is a target-election share; filling it into the prior-election
# matrix let dev_slope() swing it a second time.
if (!is.null(REENTRY_CELLS) && nrow(REENTRY_CELLS)) {
  # PERSONAL-VOTE PRIORITY, docs/plans/prereg-reentry-personal-vote-priority-
  # 2026-09-08.md. .own_prev's identity-matched defector floor must not be
  # overwritten by the generic re-entry GLM, which has no idea who the
  # candidate is (same shape as Kiama's Gareth Ward, NSW).
  .rc <- protect_personal_vote_cells(REENTRY_CELLS, .own_prev)
  .ri <- cbind(match(.rc$seat,  rownames(shares)),
               match(.rc$party, colnames(shares)))
  .rk <- stats::complete.cases(.ri)
  shares[.ri[.rk, , drop = FALSE]] <- .rc$value[.rk]
  .protected <- nrow(REENTRY_CELLS) - nrow(.rc)
  cat(sprintf("BQ1r  re-entry applied post-swing to %d cell(s)%s\n", sum(.rk),
              if (.protected) sprintf(" | %d protected by own_prev", .protected) else ""))
}
# PRINT WHAT IT APPLIED. CLAUDE.md records an experiment whose edit never ran
# and whose byte-identical output read as "this input does not matter".
if (ELASTIC > 0) {
  cat(sprintf("BQ1e elasticity ON (over-index > %.2f, statewide fall > %.1f): %d (seat, party) cells\n",
              ELASTIC, ELASTIC_D, n_elastic))
  if (n_elastic) {
    cat(sprintf("BQ1e fired on: %s\n",
                paste(utils::head(sort(elastic_seats), 12), collapse = ", ")))
  }
} else {
  cat("BQ1e elasticity OFF (uniform swing)\n")
}
# One Nation stood in most Queensland districts at both elections, so the
# districts have a ZERO baseline for the party that went on to make the final
# two in 32 of them. Adding the statewide shift to a zero baseline is the only
# thing that can be done without inventing a district-level distribution -- but
# it means the model enters those seats assuming One Nation polls its statewide
# average there. That is recorded because it is the single biggest source of
# error here, not because it can be fixed.
absent_prev <- setdiff(names(st_b)[st_b > 1], names(st_a)[st_a > 1])
zero_base <- sum(mat[, "ONP"] == 0)
cat(sprintf("BQ1  districts with no 2020 One Nation vote to swing from: %d of %d\n",
            zero_base, nrow(mat)))
if (length(absent_prev)) {
  cat(sprintf("BQ1  parties polling >1%% in 2024 but not 2020: %s\n",
              paste(absent_prev, collapse = ", ")))
}
# The SA harness's One Nation CONCENTRATION arm is deliberately not ported:
# it is keyed on `region == "sa"` in federal-transposed-to-state.csv and
# carries a hardcoded Frome -> Ngadjuri rename. Porting it would need a
# Queensland transposition and its own pre-registration.

ONS_APPLIED <- FALSE
# SENATE ONE NATION RULE (AUSPOL_ONP_ORDER = "senate", 2026-10-01). Each
# seat's One Nation share from its own federal SENATE One Nation vote through
# the curve of the most One-Nation-heavy EARLIER election (onp_senate_curve(),
# time-forward), keeping the mean over the seats it applies to; the other
# classes in a seat give up or take the difference in proportion. Same rule as
# the live forecast (scripts/fit_seats_full.R), shared code in R/onp_senate.R.
if (identical(Sys.getenv("AUSPOL_ONP_ORDER", "federal"), "senate") && "ONP" %in% colnames(shares)) {
  .ons_seats <- rownames(shares)[shares[, "ONP"] > 0]
  .ons_lk <- .ons_seats
  if (identical(TGT, "sa2026")) .ons_lk[.ons_lk == "Frome"] <- "Ngadjuri"   # 2025 rename; the Senate table uses the new name
  .ons <- onp_senate_alloc(.ons_seats, TGT, shares[.ons_seats, "ONP"], lookup = .ons_lk)
  if (!is.null(.ons)) {
    .oth <- setdiff(colnames(shares), "ONP")
    for (.s in names(.ons)) {
      .tot <- sum(shares[.s, ]); .rest <- sum(shares[.s, .oth])
      if (.rest > 0) shares[.s, .oth] <- shares[.s, .oth] * (.tot - .ons[[.s]]) / .rest
      shares[.s, "ONP"] <- .ons[[.s]]
    }
    ONS_APPLIED <- TRUE
  }
}
# ONE NATION IN SEATS WITH NO STATE HISTORY (AUSPOL_ONP_NEWSEAT_RULE=1). Seats where One Nation held
# a vote last time keep their swing; the no-history seats it contests are re-allocated (mean kept) by
# rank on the earlier federal House (AUSPOL_ONP_ORDER=federal; output/house-onp-by-district.csv for
# Queensland) or Senate (senate_rank) One Nation vote, spread to a CV fitted on earlier elections.
# Rows are renormalised below. R/onp_newseat.R.
if (ONN_RULE) {
  shares <- onp_newseat_apply(shares, TGT, .onn_hist, order = Sys.getenv("AUSPOL_ONP_ORDER", "federal"),
                              refill = "none", standing = .onn_stand, code = "ONN1")
  attr(shares, "onp_newseat") <- NULL
}
# SENATE RANK (AUSPOL_ONP_ORDER = "senate_rank", 2026-10-25,
# docs/plans/prereg-onp-senate-rank-2026-10-25.md). Keeps this harness's own
# One Nation values (the swing off the previous state election) and only
# re-orders them, over the seats One Nation contests, by the most recent
# earlier federal SENATE One Nation vote. Rows are renormalised below, as the
# shipped path's are. Skipped under AUSPOL_ONP_NEWSEAT_RULE=1, whose rule owns the ordering.
if (identical(Sys.getenv("AUSPOL_ONP_ORDER", "federal"), "senate_rank") && ONN_RULE) {
  cat("ONR1  skipped: AUSPOL_ONP_NEWSEAT_RULE=1 orders the no-history seats; seats with history keep their own path\n")
} else if (identical(Sys.getenv("AUSPOL_ONP_ORDER", "federal"), "senate_rank")) {
  .onr <- onp_senate_rank_apply(shares, TGT, code = "ONR1", refill = "none")
  if (!is.null(.onr)) shares <- .onr
}

# ZERO IND WHERE NO INDEPENDENT STOOD. Ported from backtest_candidate_fed.R,
# which got this fix today; this harness never had it.
#
# ZERO IND WHERE NOBODY STOOD. Without this the model swings a departed
# independent's vote forward into a seat where no independent nominated.
#
# RESTORED 2026-09-07: a comment cleanup deleted this block, and the only
# thing that revealed it was Queensland's log loss moving 0.3351 -> 0.3338
# and its RMSE 3.259 -> 3.511 on a change that touched nothing but comments
# and a filename tag. A metric that moves when nothing should have is the
# check; "close enough" would have shipped it.
if ("IND" %in% colnames(shares)) {
  ind_seats <- fb[party == "IND" & votes > 0, unique(seat)]
  no_ind <- setdiff(rownames(shares), ind_seats)
  zeroed <- no_ind[shares[no_ind, "IND"] > 0]
  shares[no_ind, "IND"] <- 0
  cat(sprintf("BQ1i zeroed IND in %d seat(s) with no independent nominated%s
",
              length(zeroed),
              if (length(zeroed)) paste0(": ", paste(sort(zeroed), collapse = ", ")) else ""))
}

# CONSTRAINED RENORMALISATION. Plain renormalisation scales every party in the
# seat, including one the elasticity rule just cut -- so the cut party receives
# back a share of its own removed vote. Measured on MacKillop: elasticity takes
# the Coalition to 35.3 (AEF forecast 35.0, actual 26.9) and renormalising puts
# it straight back to 40.6, undoing 38% of the correction.
#
# Where a cell was cut, it is PINNED at its elastic value and only the other
# parties in that seat are scaled to fill the remainder.
if (.departed_hold && ELASTIC > 0 && any(pinned)) stop("AUSPOL_DEPARTED_HOLD cannot be combined with ELASTIC pinning", call. = FALSE)
if (ELASTIC > 0 && any(pinned)) {
  for (i in which(rowSums(pinned) > 0)) {
    keep <- pinned[i, ]
    fixed_tot <- sum(shares[i, keep])
    rest <- shares[i, !keep]
    rest_tot <- sum(rest)
    room <- 100 - fixed_tot
    if (rest_tot > 0 && room > 0) {
      shares[i, !keep] <- rest * room / rest_tot
    }
  }
  # every other seat renormalises as before
  other <- which(rowSums(pinned) == 0)
  if (length(other)) {
    shares[other, ] <- 100 * shares[other, , drop = FALSE] / rowSums(shares[other, , drop = FALSE])
  }
  cat(sprintf("BQ1e constrained renormalisation applied to %d seat(s)\n",
              sum(rowSums(pinned) > 0)))
} else if (.departed_hold) {
  shares <- renorm_hold(shares, HELD)
  cat(sprintf("BH0  departed hold: %d cell(s) held in %d seat(s)%s
", sum(HELD), sum(rowSums(HELD) > 0),
              if (length(attr(shares, "skipped"))) paste0(" | not held (others zero or hold >= 100): ", paste(attr(shares, "skipped"), collapse = ", ")) else ""))
  attr(shares, "skipped") <- NULL
  if (nzchar(Sys.getenv("AUSPOL_DEPARTED_HOLD_DUMP"))) { .w <- which(HELD, arr.ind = TRUE); utils::write.csv(data.frame(seat = rownames(HELD)[.w[, 1]], party = colnames(HELD)[.w[, 2]]), Sys.getenv("AUSPOL_DEPARTED_HOLD_DUMP"), row.names = FALSE) }   # which cells were held, for the scoring script
} else {
  shares <- 100 * shares / rowSums(shares)
}

# NO RENAME MAP. Queensland's districts are the same 93 in 2020 and 2024 --
# the ECQ's 2017 redistribution predates both, and all 93 match by name
# (asserted below). The SA harness's Frome -> Ngadjuri map is SA's 2025
# redistribution and does not apply; carrying it here would silently rename a
# Queensland seat if one were ever called Frome.
keep <- intersect(rownames(shares), win$seat)
shares <- shares[keep, , drop = FALSE]
truth <- setNames(win$winner, win$seat)[keep]
# Per pair: the districts the TARGET election was fought in (89 until 2015, 93 from 2017).
N_DISTRICTS <- nrow(win)
if (length(keep) != N_DISTRICTS) {
  .unmatched <- setdiff(win$seat, rownames(shares))
  if (!isTRUE(PAIR$partial_ok)) {
    stop("Only ", length(keep), " of ", N_DISTRICTS, " districts matched between the ", FROM, " first ",
         "preferences and the ", TO, " winners. Unmatched: ", paste(.unmatched, collapse = ", "))
  }
  # Redistribution pair with no notional prior: score the districts present at both ends and SAY
  # what was left out (the Victorian harness's rule), so a smaller scored set is never silent.
  cat(sprintf("BQ1x! %s -> %s: %d of %d %s districts scored (prior has no row for: %s)\n",
              PRV, TGT, length(keep), N_DISTRICTS, TO, paste(.unmatched, collapse = ", ")))
} else if (isTRUE(PAIR$partial_ok)) {
  cat(sprintf("BQ1x  %s -> %s: all %d %s districts scored\n", PRV, TGT, N_DISTRICTS, TO))
}

# ---- seat-swing port, third testable election ------------------------------
# Against docs/plans/prereg-seat-swing-port-round2.md, which had TWO elections
# and a clustered standard error on one degree of freedom. Queensland is
# the third: 2024qld.txt carries fed_swing for all 93 seats (verified
# 2026-09-07 when this harness was built). The federal corpus
# cannot help -- its seat files carry fed_swing for zero seats, because "how
# this seat swung at the preceding federal election" has no federal analogue.
#
# Same block as the Victorian and NSW harnesses, unchanged in substance
# (refusal P4).
PORT <- identical(Sys.getenv("AUSPOL_SEAT_SWING_PORT", "0"), "1")
if (PORT) {
  sf_to <- as.data.table(load_seats(TO, "qld"))
  idx_p <- match(rownames(shares), sf_to$seat)
  adj <- rep(0, nrow(shares))
  adj[!is.na(idx_p)] <- seat_swing_adjustment(sf_to[idx_p[!is.na(idx_p)]])
  if (anyNA(idx_p)) {
    cat(sprintf("BQ1c %d seats have no match in the seat file and get no adjustment: %s\n",
                sum(is.na(idx_p)), paste(rownames(shares)[is.na(idx_p)], collapse = ", ")))
  }
  adj <- adj - mean(adj)
  stopifnot(all(is.finite(adj)))
  cat(sprintf("BQ1c seat-swing port ON: adjustment mean %+.3f sd %.3f range %+.2f..%+.2f\n",
              mean(adj), stats::sd(adj), min(adj), max(adj)))
  shares[, "ALP"] <- pmax(0, shares[, "ALP"] + adj)
  shares[, "LNP"] <- pmax(0, shares[, "LNP"] - adj)
  shares <- 100 * shares / rowSums(shares)
}
# AUSPOL_NEW_IND_SHRINK (POST-XGB, shipped "1"; "0" makes this line a no-op): a nameless
# first-time sole independent is over-called at base. R/new_ind_shrink.R.
shares <- new_ind_shrink_apply(shares, TGT, code = "BQ1n")
# AUSPOL_IND_TYPICAL (POST-XGB-TRAINING, off by default): non-sitting independents start from
# the typical vote for their signals, before ("base") or after ("final") the frozen trees. R/ind_typical.R.
shares <- ind_typical_apply(shares, TGT, stage = "base", code = "BQ1T")
shares <- ind_person_apply(shares, TGT, stage = "base", code = "BQ1P")  # AUSPOL_IND_PERSON (off): an independent starts from their own record. R/ind_person.R.
# AUSPOL_LEVEL_CONSERVE (off; plans/prereg-level-conserve-2026-10-25.md): rake the base so each standing
# class's implied statewide share equals the level it was built on. R/level_conserve.R.
shares <- level_conserve_apply(shares, st_b, TGT, stage = "base", target = fb, held = HELD)
shares <- xgb_primary_override(shares, TGT)
shares <- ind_typical_apply(shares, TGT, stage = "final", code = "BQ1T")
shares <- ind_person_apply(shares, TGT, stage = "final", code = "BQ1P")  # AUSPOL_IND_PERSON (off): an independent starts from their own record. R/ind_person.R.
shares <- ind_mixture_apply(shares, TGT, code = "BQ1M")  # AUSPOL_IND_MIXTURE (off by default). R/ind_mixture.R.
# Every class with no candidate standing is zeroed AFTER the override, which
# otherwise writes its prediction back (plans/prereg-nomination-zero-2026-10-03.md).
# AUSPOL_NOM_ZERO_ORDER (default "early" = this position); "late" runs it after
# the salience block below instead (plans/prereg-zero-order-2026-10-03.md).
shares <- zero_unnominated_at("early", shares, fb, TGT, flows = fm)
# Time-forward seat-swing port (AUSPOL_SEAT_SWING_PORT=2), AFTER the override,
# which would otherwise overwrite it. plans/prereg-seat-swing-port-v2-2026-09-29.md
# Only on top of the xgb layer: at AUSPOL_XGB_PRIMARY=0 (rebuild stage 1) these
# shares become base_pred, the xgb training input, and the port would count twice.
if (identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1"))
  shares <- seat_swing_port_apply(shares, TGT)
# Seat-poll blend (AUSPOL_SEAT_POLL_BLEND), after the override and the port;
# xgb layer only, so stage-1 base_pred never includes it.
# plans/prereg-seat-poll-blend-2026-09-29.md
# AUSPOL_LEADER_BEFORE_BLEND=1: the leader-seat bonus here, before the seat polls (R/leader_seat.R).
if (identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1")) shares <- leader_seat_apply(shares, TGT, stage = "pre_blend")
if (identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1"))
  shares <- seat_poll_blend_apply(shares, TGT)

# EDUCATION RESIDUAL CORRECTION (AUSPOL_EDU_RESID, default 0).
# Pre-registered in docs/plans/prereg-education-residual-correction-2026-09-15.md.
# Applied HERE, immediately after the override, so it corrects exactly the
# shares that reach the simulation. Leakage-free: the coefficient for this pair
# is fitted on every OTHER pair's out-of-fold residuals.
if (identical(Sys.getenv("AUSPOL_EDU_RESID", "0"), "1")) {
  shares <- education_residual_apply(
    shares, TGT,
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
    shares, TGT,
    shuffle = Sys.getenv("AUSPOL_DEMO_RESID_SHUFFLE", "0"))
}
# Leader-seat bonus (AUSPOL_LEADER_SEAT, plans/prereg-leader-seat-2026-09-29.md): a major party gains the time-forward bonus in its own leader's seat.
if (identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1")) shares <- leader_seat_apply(shares, TGT)
# Departed member toward the same booths' federal vote (AUSPOL_DEPARTED_FED, plans/prereg-departed-fed-booths-2026-09-30.md); xgb layer only.
if (identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1")) shares <- departed_fed_apply(shares, TGT)

# SEAT SPREAD (seat_sd) from AUSPOL_SEAT_SPREAD_SRC (R/prev_seat_swing.R, 2026-10-16).
# "derived" (published): the seat-level swing AT the previous election (FROM), from our archived results.
# "anchor": the old behaviour, 2024qld.txt when there is no seat file for TO, a LATER election, which LEAKS.
sp <- harness_seat_spread("qld", FROM, TO, unname(st_b[["ALP"]] - st_a[["ALP"]]),
                          anchor_fallback_year = 2024L)
# STATEWIDE UNCERTAINTY. 1.5 was hardcoded in all four harnesses; the realised
# statewide first-preference error over 139 party-cycles is sd 2.33, so the
# harnesses were 1.6x over-confident BEFORE any seat-level modelling. That is
# upstream of `shrink`, which is a post-hoc patch for uncertainty that should
# have been present. fit_seats_full.R already uses a per-party state_sd and
# falls back to 1.5 only when it is NA.
PARTY_SD <- as.numeric(Sys.getenv("AUSPOL_PARTY_SD", "1.5"))
psd <- setNames(rep(PARTY_SD, length(parties)), parties)
cat(sprintf("BQ1p party_sd %.2f (realised statewide sd is 2.33)
", PARTY_SD))

# THIS HARNESS HAS NEVER PASSED `shrink`, which is the same defect
# docs/reviews/calibration-2026-08-21.md found in the federal, Victorian and
# NSW harnesses and which was never fixed here.
#
# fit_seats_full.R -- the model that PUBLISHES -- passes shrink = 0.10, the
# per-draw calibration shrink adopted after measuring over-confidence on 1,187
# seats. simulate_seat_contests() defaults it to 0. So every calibration figure
# this harness has produced, including the slope of 0.299 and the four One
# Nation seats at 0.000, describes a configuration we DO NOT SHIP.
#
# It matters most in exactly the seats that fail here. Shrink is a coin toss
# between the FINAL TWO, so where One Nation makes the final pair and loses, it
# still collects roughly shrink/2 of the draws instead of nothing.
#
# Defaulted to 0 so past runs stay comparable and nothing changes silently.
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
stopifnot(is.finite(SHRINK), SHRINK >= 0, SHRINK < 1)
# The published value comes from the registry, not from a number typed into a
# log line. This said "publishes with 0.10" for a day after the code moved to
# 0.01, which is the two-lists-drifting failure published_flags.R exists to end.
.pub_shrink <- if (exists("PUBLISHED_FLAGS") && "AUSPOL_SHRINK" %in% names(PUBLISHED_FLAGS))
  PUBLISHED_FLAGS[["AUSPOL_SHRINK"]] else "?"
cat(sprintf("BQ1s shrink %.2f (published: %s)
", SHRINK, .pub_shrink))

set.seed(SEED)
# The two flow fixes, both default OFF so a plain run is unchanged.
# docs/reviews/flow-matrix-is-the-defect-2026-08-25.md: this matrix has NO
# conditional cell for ALP|LNP+ONP, LNP|ALP+ONP or GRN|LNP+ONP, so every
# One Nation contest falls back to a pooled rate that gives ONP 2.9% of Labor
# preferences (actual 22.1%) and 4.5% of Coalition preferences (actual 54.0%).
FB_SMOOTH <- as.numeric(Sys.getenv("AUSPOL_FALLBACK_SMOOTH", "0"))
SHRINK_K  <- as.numeric(Sys.getenv("AUSPOL_FLOW_SHRINK_K", "0"))    # EXPERIMENTAL, docs/plans/prereg-flow-cell-shrinkage-2026-09-10.md
FLOW_SD   <- as.numeric(Sys.getenv("AUSPOL_FLOW_SD", "0"))
FB_FLOW_SD <- as.numeric(Sys.getenv("AUSPOL_FALLBACK_FLOW_SD", "0"))  # see R/seat_sim.R's docstring
cat(sprintf("BQ1f fallback_smooth %.2f | flow_sd %.2f | fallback_flow_sd %.2f\n", FB_SMOOTH, FLOW_SD, FB_FLOW_SD))

# ARM SURGE-V2: see R/salience_surge.R and scripts/backtest_candidate_fed.R.
surge_arg <- SURGE_H; surge_mu_arg <- 15.6; surge_sd_arg <- 6.1
surge_party_arg <- NULL
if (identical(Sys.getenv("AUSPOL_SALIENCE_SURGE_V2", "0"), "1")) {
  v2_pairs <- list(
    list(election = "fed2010", prev = "fed2007", region = "fed"),
    list(election = "fed2013", prev = "fed2010", region = "fed"),
    list(election = "fed2016", prev = "fed2013", region = "fed"),
    list(election = "fed2019", prev = "fed2016", region = "fed"),
    list(election = "fed2022", prev = "fed2019", region = "fed"),
    list(election = "vic2022", prev = "vic2018", region = "vic"),
    list(election = "nsw2023", prev = "nsw2019", region = "nsw"),
    # sa2026, NOT qld2024. This list was copied from the South Australian
    # harness on 2026-09-07 and sa2026 was mechanically renamed to qld2024,
    # which is wrong twice over. scripts/fit_salience_surge_v2.R records that
    # qld2020 and qld2024 were CHECKED and add no governed emergence -- every
    # Queensland non-major winner in 2024 was a returning incumbent -- so the
    # renamed row contributes nothing and is then filtered out anyway as this
    # harness's own target. Meanwhile it dropped sa2026, the election with four
    # One Nation winners and the largest emergence signal in the corpus. So
    # Queensland's hazard was fitted on eight pairs missing the most
    # informative one.
    list(election = "sa2026",  prev = "sa2022",  region = "sa"),
    list(election = "wa2008",  prev = "wa2005",  region = "wa"))
  # LEAK FIX 2026-09-29: by DATE, not name. `!= target` kept sa2026 (and every
  # later pair) in the training set of every earlier target -- the leak SA fixed
  # for itself on 2026-09-10 (backtest_candidate_sa.R) and never propagated.
  train_pairs <- v2_pairs[elections_before(vapply(v2_pairs, `[[`, character(1), "election"), TGT)]
  cat(sprintf("SV2t surge-v2 training pairs for %s (earlier only): %s
", TGT, paste(vapply(train_pairs, `[[`, character(1), "election"), collapse = ", ")))
  hz <- tryCatch(surge_hazard_for(TGT, PRV, "qld", train_pairs),
                 error = function(e) { cat(sprintf("BQ0v! surge-v2 failed: %s\n", conditionMessage(e))); NULL })
  if (!is.null(hz)) {
    sn <- rownames(shares)
    if (is.null(sn) && is.data.frame(shares)) sn <- as.character(shares$seat)
    v <- setNames(hz$seat_hazard$surge_h, hz$seat_hazard$seat)[sn]
    miss <- sum(is.na(v)); v[is.na(v)] <- 0
    surge_arg <- unname(v); surge_mu_arg <- hz$surge_mu; surge_sd_arg <- hz$surge_sd
    # THE SALIENCE POINT ESTIMATE, ported from the federal harness 2026-09-07.
    # This harness used the hazard for the DRAW only, so a governed candidate
    # with real salience kept a uniform-swing projection here while the same
    # candidate would have been blended federally.
    .exp_mode <- suppressWarnings(as.integer(Sys.getenv("AUSPOL_SALIENCE_EXPECTED", "0")))
    if (is.na(.exp_mode)) .exp_mode <- 0L
    shares <- blend_salience_post_xgb(shares, hz, surge_mu_arg[1], expected = .exp_mode > 0L, label = TGT, code = "SBQ1")
    # ARM B, docs/plans/prereg-salience-expected-and-variance-2026-09-07.md.
    # level_sd is binomial-shaped and gives a major on 30% MORE uncertainty
    # than a top-percentile insurgent on 13.9%; the salience band has
    # measured the latter at 12.6. exp_sd has existed since
    # surge_hazard_for() was written and was read by nothing. n_set is
    # printed because an override filling no cells is an arm that looks
    # like it ran and did not.
    if (identical(Sys.getenv("AUSPOL_SALIENCE_EXP_SD", "0"), "1")) {
      SD_OVR <- salience_sd_matrix(shares, hz)
      cat(sprintf("BQ0d salience sd override: %d of %d cells set\n",
                  attr(SD_OVR, "n_set"), length(SD_OVR)))
    }
    cat(sprintf("BQ0b salience point estimate applied to %d (seat,party) cells\n", attr(shares, "cells")))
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
    cat(sprintf("BQ0v %s: surge-v2 hazard for %d of %d seats (%d absent -> 0) | mean %.4f | mu %.2f sd %.2f | lambda %.1f | train winners %d\n",
                TGT, length(sn) - miss, length(sn), miss, mean(surge_arg),
                surge_mu_arg, surge_sd_arg, hz$lambda, hz$n_train_winners))
  }
}
# AUSPOL_NOM_ZERO_ORDER="late": zero every class with no candidate AFTER the last
# step that can revive one (port, demographic, leader, salience blend), OUTSIDE the
# SURGE_V2/hz block so a NULL hz or SURGE_V2 off still zeroes, and BEFORE the first
# reader of `shares` below (reentry_sd_matrix, the sd/flow overrides, the simulation).
# `salience_sd_matrix()` inside the block above still read the unzeroed matrix.
.nz_pre <- shares
nom_zero_save_flows(fm, TGT)   # the as-at forecasts table zeroes with this same fm
shares <- zero_unnominated_at("late", shares, fb, TGT, flows = fm)
.nz_cells <- nomination_zeroed_cells(.nz_pre, shares)
shares <- level_conserve_apply(shares, st_b, TGT, stage = "final", target = fb, held = HELD)  # AUSPOL_LEVEL_CONSERVE "final"/"both": after the last nomination zero
if (identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1")) shares <- new_ind_lift_apply(shares, TGT, code = "BQ1L")  # AUSPOL_NEW_IND_LIFT (shipped 9 Nov): signal first-timers get the lift fitted on earlier PUBLISHED shares; last share step, xgb layer only. R/new_ind_lift.R.
NIL_LOG <- attr(shares, "new_ind_lift")  # NULL when the lift is off; sharedetail then has no pred_share_prelift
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
    .re_sd <- reentry_sd_matrix(shares, REENTRY_CELLS, .level_sd, .lm(shares), .reentry_sd_k)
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
  .xsd <- tryCatch(xgb_primary_sd_matrix(shares, TGT),
                   error = function(e) {
                     cat(sprintf("XD9! xgb primary sd FAILED: %s
", conditionMessage(e))); NULL })
  if (!is.null(.xsd)) SD_OVR <- combine_sd_override(SD_OVR, .xsd)
}
.xgb_flow_ov <- NULL
if (identical(Sys.getenv("AUSPOL_XGB_FLOWS", "0"), "1")) {
  .xgb_flow_ov <- tryCatch(xgb_flow_conditional_override_for(shares, TGT, PRV, "qld"),
                            error = function(e) { cat(sprintf("XF9! xgb flows per-seat FAILED: %s\n", conditionMessage(e))); NULL })
}
# XGB SURGE PARAMETERS (AUSPOL_XGB_SURGE). Replaces the salience-derived
# surge_h / surge_party / surge_mu / surge_sd with the emergence model's.
# No simulator change: all four are already per-seat vectors.
if (identical(Sys.getenv("AUSPOL_XGB_SURGE", "0"), "1")) {
  .xs <- tryCatch(xgb_surge_params_for(shares, TGT),
                  error = function(e) { cat(sprintf("XS9! xgb surge FAILED: %s
", conditionMessage(e))); NULL })
  if (!is.null(.xs)) {
    surge_arg <- .xs$surge_h; surge_party_arg <- .xs$surge_party
    surge_mu_arg <- .xs$surge_mu; surge_sd_arg <- .xs$surge_sd
  }
}
# HOW-TO-VOTE CARD (AUSPOL_HTV_FLOW=1): the Liberal-excluded, ALP+GRN-alive flow rows follow the recorded
# card order for this election (R/htv_flow.R, external/reference/htv/liberal-alp-grn-order.csv).
.htv_ov <- if (identical(Sys.getenv("AUSPOL_HTV_FLOW", "0"), "1")) tryCatch(htv_flow_override(.xgb_flow_ov, fm, TGT, rownames(shares)),
  error = function(e) { cat(sprintf("HTV9! how-to-vote override FAILED, flow rows unchanged: %s\n", conditionMessage(e))); .xgb_flow_ov }) else .xgb_flow_ov
# BREAKOUT MIXTURE (AUSPOL_BREAKOUT_MIX, R/breakout_mix.R): NULLs when off.
.bo <- breakout_mix_args(TGT, shares)
.imx <- ind_mixture_surge(TGT, rownames(shares), surge_arg, surge_mu_arg, surge_sd_arg, surge_party_arg, code = "BQ1N")
surge_arg <- .imx$surge_h; surge_mu_arg <- .imx$surge_mu; surge_sd_arg <- .imx$surge_sd; surge_party_arg <- .imx$surge_party
.swd <- harness_sw_draws(SWD, colnames(shares), N_SIMS, TGT, "BQW")
# NIGHT STATE DUMP (AUSPOL_NIGHT_DUMP=<file.rds>): everything the final simulation takes, as in scripts/backtest_candidate_vic.R.
# One file per pair (the pair label is inserted before .rds). Unset: nothing here runs. Used by scripts/night_replay_json.R.
.dmp <- Sys.getenv("AUSPOL_NIGHT_DUMP", "")
if (nzchar(.dmp)) {
  if (!grepl("[.]rds$", .dmp)) stop("NX9! AUSPOL_NIGHT_DUMP must end in .rds (the pair label is inserted before it), not ", .dmp)
  .dpath <- sub("[.]rds$", sprintf("-qld%d.rds", TO), .dmp)
  .sdo <- harness_sw_net_sd(size_sd_apply(SD_OVR, shares, TGT, .level_sd, .lm(shares)), .swd, shares, .level_sd, .lm(shares), psd, TGT, "BQW")
  saveRDS(list(pair = sprintf("qld%d", TO), from = FROM, to = TO, shares = shares, level_sd = .level_sd,
               level_mult = .lm(shares), fm = fm, psd = psd, swd = .swd, sdo = .sdo,
               seat_sd = sp$sd_within * SEAT_SD_MULT, n_sims = N_SIMS, bo = .bo,
               coalition_split = coalition_split_args(TGT, rownames(shares)), error_q = error_dist_args(TGT, colnames(shares)),
               smooth = SMOOTH, seed = SEED, party_cor = PARTY_COR, shrink = SHRINK, htv_ov = .htv_ov,
               fb_smooth = FB_SMOOTH, shrink_k = SHRINK_K, flow_sd = FLOW_SD, surge_h = surge_arg,
               surge_party = surge_party_arg, surge_from_zero = identical(Sys.getenv("AUSPOL_SURGE_FROM_ZERO", "0"), "1"),
               surge_mu = surge_mu_arg, surge_sd = surge_sd_arg, truth = truth, keep = keep), .dpath)
  cat(sprintf("NX8  night state for qld%d saved to %s
", TO, .dpath))
}
.scc <- seat_cluster_setup(TGT, shares, tag = "BQ5k")
# seat_state_sim(): this call, plus the exact inputs saved under AUSPOL_SEAT_STATE_DUMP (R/seat_state.R, scripts/seat_quick.R)
sim <- seat_state_sim(TGT, seat_cluster = .scc$seat_cluster, cluster_rho = .scc$cluster_rho, level_sd = .level_sd, sd_override = harness_sw_net_sd(size_sd_apply(SD_OVR, shares, TGT, .level_sd, .lm(shares)), .swd, shares, .level_sd, .lm(shares), psd, TGT, "BQW"), level_mult = .lm(shares), shares, fm, party_sd = psd, statewide_draws = .swd, seat_sd = sp$sd_within * SEAT_SD_MULT,
                              breakout_p = .bo$p, breakout_q = .bo$q, coalition_split = coalition_split_args(TGT, rownames(shares)), error_q = error_dist_args(TGT, colnames(shares)),
                              n_sims = N_SIMS, smooth = SMOOTH, seed = SEED,
                              shrink = SHRINK, standing_floor = STANDING_FLOOR, override_smooth = OVERRIDE_SMOOTH, flow_cor_rho = FLOW_COR_RHO, party_cor = PARTY_COR, conditional_override = .htv_ov, conditional_override_sd = attr(.htv_ov, "sd"),
                              fallback_smooth = FB_SMOOTH, shrink_k = SHRINK_K, flow_sd = FLOW_SD, fallback_flow_sd = FB_FLOW_SD,
                              surge_h = surge_arg, surge_party = surge_party_arg,
                                surge_from_zero = identical(Sys.getenv("AUSPOL_SURGE_FROM_ZERO", "0"), "1"), surge_mu = surge_mu_arg, surge_sd = surge_sd_arg)
cat(sprintf("BQ2e  engine %s | surge recipient fell back: %d class(es) absent, %d seat-draws at zero share\n", sim$engine, sim$surge_recipient_fallback, sim$surge_recipient_fallback_draws))
wp <- as.data.table(sim$win_prob)

# OUR OWN final-two scenario frequencies -- see tcp_scenarios(). Pete asked
# 2026-09-16 whether we track how often a seat lands on each possible
# head-to-head; simulate_seat_contests() already computes this per draw and
# every harness discarded it. Written per pair so build_aef_tcp.R-style
# tooling can compare against AEF's own seatTcpScenarios.
.scen <- tcp_scenarios(sim)
if (!is.null(.scen) && nrow(.scen)) {
  fwrite(.scen, file.path("output", sprintf("backtest-%s-ourtcp%s.csv", TGT, CAL_TAG)))
  cat(sprintf("BQ2t  wrote %d seat/scenario rows to backtest-%s-ourtcp%s.csv\n",
              nrow(.scen), TGT, CAL_TAG))
} else {
  # NOT silent. No file AND no message is indistinguishable from this
  # script never having run for the pair -- the gap the data-registry
  # discipline exists to make visible.
  cat(sprintf("BQ2t! tcp_scenarios() returned no rows for %s -- ourtcp CSV NOT written
", TGT))
}

pa <- merge(data.table(seat = keep, actual = unname(truth)),
            wp[, .(seat, party, prob)],
            by.x = c("seat", "actual"), by.y = c("seat", "party"), all.x = TRUE)
pa[is.na(prob), prob := 0]
pr <- wp[, .SD[which.max(prob)], by = seat][, .(seat, pred = party, pred_p = prob)]
res <- merge(pa, pr, by = "seat")
stopifnot(nrow(res) == length(keep))
res[, pair := TGT]

z <- data.frame(y = as.integer(res$pred == res$actual),
                lo = stats::qlogis(pmin(pmax(res$pred_p, eps), 1 - eps)))
sl <- if (length(unique(z$y)) > 1)
  stats::coef(stats::glm(y ~ lo, data = z, family = stats::binomial()))[["lo"]] else NA_real_
nom_zero_assert_late(shares, .nz_cells)  # "late" order only: a zeroed cell must still be 0 at the write
.rr <- seat_share_rmse(shares, fb, prelift = NIL_LOG)  # the second metric: point-estimate seat-share RMSE vs actual
cat(sprintf("BQ2r  seat-share RMSE %.3f | MAE %.3f | by class %s | %d seats%s\n", .rr$rmse, .rr$mae,
            paste(sprintf("%s=%.2f", names(.rr$by_class), .rr$by_class), collapse = " "),
            .rr$n_seats, if (.rr$n_dropped) sprintf(" (%d unmatched dropped)", .rr$n_dropped) else ""))
cat(sprintf("\nBQ2  accuracy %d/%d (%.1f%%) | Brier %.4f | log %.4f | slope %.3f\n",
            sum(res$pred == res$actual), nrow(res),
            100 * mean(res$pred == res$actual), mean((1 - res$prob)^2),
            -mean(log(pmax(res$prob, eps))), sl))

# The question this election exists to answer.
cat("\nBQ3  ONE NATION and the minor right (Katter's party sits in OTH_RIGHT here)\n")
onp_true <- res[actual == "ONP"]
cat(sprintf("BQ3  seats One Nation actually won: %d | our mean probability there: %.3f\n",
            nrow(onp_true), if (nrow(onp_true)) mean(onp_true$prob) else NA_real_))
if (nrow(onp_true)) {
  print(onp_true[, .(seat, we_said = pred, our_p = round(pred_p, 3),
                     gave_ONP = round(prob, 3))][order(-gave_ONP)])
}
onp_pred <- res[pred == "ONP"]
cat(sprintf("BQ3  seats we called for One Nation: %d\n", nrow(onp_pred)))
exp_onp <- wp[party == "ONP", sum(prob)]
cat(sprintf("BQ3  expected One Nation seats across the simulation: %.1f (actual %d)\n",
            exp_onp, sum(truth == "ONP")))

cat("\nBQ4  misses, worst first\n")
print(head(res[pred != actual][order(prob),
                               .(seat, we_said = pred, our_p = round(pred_p, 3),
                                 actual, gave_winner = round(prob, 3))], 10))
fwrite(res, file.path("output", sprintf("backtest-%s%s.csv", TGT, CAL_TAG)))

# RETAIN THE FULL PER-SEAT PER-PARTY PROBABILITY TABLE.
#
# `res` above keeps only two rows' worth of information per seat -- the
# predicted winner and the actual winner -- so the probabilities for every
# other party are computed and thrown away. That is why a printed comparison
# does not sum to 1, and why "did we give anyone else a chance?" could not be
# answered without a fresh 25-minute run.
#
# Same shape as the seat-TCP finding earlier today: the quantity exists in
# memory and is discarded at the last step. docs/NEXT-STEPS.md records the
# federal version of this ("The full per-seat per-party probability table is
# never saved").
full <- merge(wp[, .(seat, party, prob)],
              data.table(seat = names(truth), actual = unname(truth)),
              by = "seat", all.x = TRUE)
full[, is_actual := party == actual]
setorder(full, seat, -prob)
fwrite(full, file.path("output", sprintf("backtest-%s-allprobs%s.csv", TGT, CAL_TAG)))
cat(sprintf("BQ5  wrote the full probability table: %d rows, %d seats, %d parties\n",
            nrow(full), uniqueN(full$seat), uniqueN(full$party)))
# A seat's probabilities must sum to 1. If they do not, the simulation dropped
# a draw somewhere and every number above is suspect.
chk <- full[, .(s = sum(prob)), by = seat]
if (any(abs(chk$s - 1) > 0.01)) {
  stop("Per-seat probabilities do not sum to 1 in ",
       sum(abs(chk$s - 1) > 0.01), " seat(s); worst ",
       round(max(abs(chk$s - 1)), 4))
}
cat("BQ5  every seat's probabilities sum to 1 (max deviation checked)\n")
fwrite(data.table(pair = TGT, as.data.table(sim$totals)), file.path("output", sprintf("backtest-%s-totals%s.csv", TGT, CAL_TAG)))
# xgb_primary_on RECORDS WHETHER pred_share BELOW IS CIRCULAR -- see
# backtest_candidate_sa.R's equivalent line for the full explanation.
# pool_sharedetail.R refuses to pool a file with this column at 1.
fwrite(as.data.table(.rr$detail)[, `:=`(pair = TGT,
       xgb_primary_on = as.integer(identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1")))],
       file.path("output", sprintf("backtest-%s-sharedetail%s.csv", TGT, CAL_TAG)))

# NAME THE FILE ACTUALLY WRITTEN. This line was a hardcoded string and printed
# "backtest-qld.csv" for every arm, including arms that correctly wrote a tagged
# name. The tag mechanism exists because an untagged arm once overwrote the
# baseline it was being compared against; a log line that reports the untagged
# name recreates that confusion at the point where someone reads the result.
cat(sprintf("\nBQ5  wrote output/backtest-%s%s.csv and its totals\n", TGT, CAL_TAG))
