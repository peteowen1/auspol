# Backtest the candidate-level seat model on New South Wales.
#
# Against docs/plans/prereg-candidate-model-backtest.md (redesigned section),
# committed before this ran. The decision rule and refusals C1-C6 are there.
#
# TWO PAIRS since 2026-09-07, selected with AUSPOL_NSW_PAIR (default "2023"):
#
#   pair    scores    from      seat file    flows
#   2023    nsw2023   nsw2019   2023nsw.txt  nsw2019
#   2019    nsw2019   nsw2015   2019nsw.txt  nsw2015
#
# The 2019 pair became scoreable when the nsw2015 preference distributions were
# fetched. Before that the target was a literal in seventeen places.
#
# Nothing here is fitted on the election being scored. For either pair:
#   predictors and margins   the pre-election seat file for the target year
#   seat primaries to swing  the PREVIOUS election's first preferences
#   transfer matrix          the PREVIOUS election's transfers only, asserted
#   truth                    the NSWEC's own ELECTED rows, cross-checked
#
# What this does NOT test: the Victoria-specific One Nation allocation (order by
# Greens share, magnitudes quantile-mapped onto SA). NSW One Nation has a real
# base to swing from -- 1.10% statewide in 2019 -- so it is swung like every
# other party. That allocation needs its own test and does not get one here.
#
# Emits BT* codes.

options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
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


# ---- no other jurisdiction's flows reach New South Wales --------------------
# There WAS a Queensland gate here. It was defined and never called, while the
# harness still wrote its output under a "-qld" filename -- so an arm run with
# Queensland on came out byte-identical to the baseline and would have read as
# "Queensland makes no difference to New South Wales" rather than "Queensland
# was never added". That is the same shape as the four identical-output
# incidents CLAUDE.md records, so both the dead function and the misleading
# suffix are gone.
#
# Not calling it was CORRECT, and the reason is restated at the flow matrix
# below: NSW is optional preferential and roughly 12% of its ballots exhaust,
# while Queensland's and Western Australia's are full preferential and exhaust
# almost nothing. Pooling either into NSW estimates a rate describing neither,
# measured at 0.194 of log score worse. Refusal Q2 of prereg-qld-flows.md
# covered only the reverse direction; prereg-wa-flows.md is amended to say so.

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

# THE FLOW FIXES, PORTED. `fallback_smooth` and `flow_sd` were added to the
# South Australian harness on 2026-08-25 and existed NOWHERE ELSE, so setting
# them in the environment for a cross-harness comparison silently did nothing
# here -- an experiment that never ran, reading as an input that does not
# matter. That is the failure CLAUDE.md records under "A fix to one harness is
# a fix to ALL of them", and it recurred in the same session the rule was
# written. Both default to 0, which reproduces the previous behaviour exactly.
# INSURGENCY SURGE, against docs/plans/prereg-insurgency-surge.md. Wired here on
# 2026-08-26 after a four-arm comparison produced BYTE-IDENTICAL results for the
# surge arm and the do-nothing arm in this harness -- the "this input does not
# matter" signature. It was implemented in seat_sim.R and wired into the federal
# and WA harnesses only, so three of five harnesses compared the surge against
# itself. Third breach of the fix-everywhere rule in one day.
SURGE_H <- as.numeric(Sys.getenv("AUSPOL_SURGE_H", "0"))
if (SURGE_H > 0)
  cat(sprintf("BS0s surge hazard %.4f, size N(15.6, 6.1), floor 2%%
", SURGE_H))
FB_SMOOTH <- as.numeric(Sys.getenv("AUSPOL_FALLBACK_SMOOTH", "0"))
SHRINK_K  <- as.numeric(Sys.getenv("AUSPOL_FLOW_SHRINK_K", "0"))    # EXPERIMENTAL, docs/plans/prereg-flow-cell-shrinkage-2026-09-10.md
FLOW_SD   <- as.numeric(Sys.getenv("AUSPOL_FLOW_SD", "0"))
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
  if (!is.null(.level_sd)) sprintf("-lv%s", gsub("[.]", "", paste(format(.level_sd, nsmall=2), collapse="_"))) else "",
  if (as.numeric(Sys.getenv("AUSPOL_SURGE_H", "0")) > 0) "-surge" else "",
  # THE SIM COUNT MUST BE IN THE NAME. It reads Sys.getenv rather than N_SIMS
  # because CAL_TAG is built before N_SIMS is defined in this file. Without
  # this clause a 100-sim diagnostic run overwrote the 20000-sim baseline it
  # was meant to be checked against, which is the baseline-clobbering this tag
  # exists to prevent.
  if (as.integer(Sys.getenv("AUSPOL_N_SIMS", "20000")) != 20000L)
    sprintf("-n%d", as.integer(Sys.getenv("AUSPOL_N_SIMS")))
  else "",
  if (as.numeric(Sys.getenv("AUSPOL_SHRINK", "0")) != 0)
    sprintf("-sh%s", sub("0[.]", "", format(as.numeric(Sys.getenv("AUSPOL_SHRINK")), nsmall = 2)))
  else "",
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
  # No -qld or -wa suffix: neither is admissible here, so an arm carrying
  # one would be a filename promising a difference the run cannot make.
  "", .arm_fingerprint, .code_tag)

# READ FROM THE ENVIRONMENT like the other three harnesses. This was hardcoded
# to 20000 while backtest_candidate_sa.R, _vic.R and _fed.R all read
# AUSPOL_N_SIMS, so setting that variable for a cross-harness comparison ran
# NSW at 20000 and everything else at whatever was asked for. Two consequences,
# both seen on 2026-08-25:
#
#   - A "paired comparison at 5000 sims" across the four harnesses was not
#     paired. NSW alone ran at 4x the sims.
#   - Asking for 100 sims to make a quick diagnostic run returned metrics
#     IDENTICAL to four decimal places -- accuracy 71/88, Brier 0.1455, slope
#     0.568 -- because the request did nothing. That is the byte-identical
#     output that reads as "this input does not matter", which CLAUDE.md
#     already records once. It is also why every NSW arm was being killed: at
#     20000 sims over 88 independent-heavy seats with per-draw flow noise, a
#     single arm does not finish.
#
# The default is unchanged at 20000, so nothing downstream moves.
N_SIMS <- as.integer(Sys.getenv("AUSPOL_N_SIMS", "20000"))
cat(sprintf("NB0  n_sims %d\n", N_SIMS))
# READ FROM THE ENVIRONMENT, like the federal harness. AUSPOL_SEED is in
# scripts/published_flags.R, and until 2026-09-07 this harness hardcoded 42
# and ignored it -- so a reseed run to measure the noise floor returned
# byte-identical output, and the only tell was that it was TOO identical.
SEED   <- as.integer(Sys.getenv("AUSPOL_SEED", "42"))
# Arm B default: NULL, so a bare run is byte-identical.
SD_OVR <- NULL
SMOOTH <- 0.15
PREF   <- election_data_path()

# WHICH PAIR THIS RUN SCORES. Until 2026-09-07 the target election was written
# out as a literal in seventeen places and only nsw2023 could be run. The
# nsw2015 preference distributions were fetched that day, which makes
# nsw2015 -> nsw2019 scoreable on flows that predate it, and NSW goes from one
# pair to two.
#
# `next_seats` is the seat file used ONLY for the winner cross-check below. It
# is the election AFTER the one being scored, because that file's `incumbent`
# is who holds the seat now. CLAUDE.md records that this field is contaminated
# by by-elections and carries the anchor's party classes rather than ours, so
# it is a printed disagreement count and never the truth.
NSW_PAIRS <- list(
  # 2011 added 2026-10-13: previous election nsw2007 (Antony Green/ABC final pages; no NSWEC source), same 93 districts so
  # no notional; no published 2007 distribution, so flows come from fed2010; seat spread falls back to 2023nsw.txt.
  "2011" = list(to = 2011L, from = 2007L, next_seats = 2019L, flow_from = "fed2010"),
  # 2015 added 2026-10-13 (coverage program). Previous election nsw2011 on the pre-2013-redistribution
  # boundaries; the prior is the booth-respread notional on the 2015 boundaries (STATE_REDISTRIBUTIONS,
  # scripts/parse_booths_nsw2011.py then scripts/build_state_notionals.py). No 2015nsw.txt seat file exists.
  "2015" = list(to = 2015L, from = 2011L, next_seats = 2019L),
  "2019" = list(to = 2019L, from = 2015L, next_seats = 2023L),
  "2023" = list(to = 2023L, from = 2019L, next_seats = 2027L))
.k <- Sys.getenv("AUSPOL_NSW_PAIR", "2023")
if (!.k %in% names(NSW_PAIRS)) {
  stop("AUSPOL_NSW_PAIR must be one of ", paste(names(NSW_PAIRS), collapse = ", "),
       " and was ", sQuote(.k))
}
PAIR <- NSW_PAIRS[[.k]]
TO   <- PAIR$to
FROM <- PAIR$from
TGT  <- sprintf("nsw%d", TO)
PRV  <- sprintf("nsw%d", FROM)
cat(sprintf("BT0p pair %s -> %s | flows from %s | seat file %dnsw.txt
",
            PRV, TGT, PRV, TO))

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




fp_prev <- fread(file.path(PREF, sprintf("nswec-%d-nsw-firstprefs.csv", FROM)))
fp_tgt  <- fread(file.path(PREF, sprintf("nswec-%d-nsw-firstprefs.csv", TO)))
# STATE NOTIONAL (AUSPOL_STATE_NOTIONAL, R/state_notional.R): on a pair preceded by a
# redistribution the prior is rebuilt on the target's boundaries from booth results.
.snp <- state_notional_prior("nsw", FROM, TO); if (!is.null(.snp)) fp_prev <- .snp
tx      <- fread(file.path(PREF, "nswec-nsw-transfers.csv"))
# The nsw2011 published distribution lives in its own file (nswec-2011-nsw-transfers.csv, the
# NSWEC's SGE2011 pages) rather than the shared file, so it is appended HERE and only for a pair
# that needs it: appending it to the shared file would also change the as-at flow models of
# the later pairs (fit_xgb_flows_v1.R reads that file). Only PRV's rows are ever used below.
.tx_extra <- file.path(PREF, sprintf("nswec-%d-nsw-transfers.csv", FROM))
if (!PRV %in% tx$election && file.exists(.tx_extra)) {
  .tx2 <- fread(.tx_extra)
  stopifnot("extra transfer file has other columns" = identical(names(.tx2), names(tx)),
            "extra transfer file is not the previous election" = all(.tx2$election == PRV))
  tx <- rbind(tx, .tx2)
  cat(sprintf("BT0e %d %s transfer rows appended from %s (not in the shared transfers file)\n",
              nrow(.tx2), PRV, basename(.tx_extra)))
}

# LEAKAGE GUARD. The whole point of using NSW is that the flow matrix predates
# the election being scored. Asserted, not assumed -- three leaks have entered
# this repo before, one while fixing another.
# Asserted on the SOURCE, not on the filtered result. Checking that a table
# filtered to nsw2019 contains no nsw2023 rows is true by construction and
# proves only that `==` works -- the "guard that cannot fail" shape CLAUDE.md
# warns about, in the one place this script claims leakage safety.
if (is.null(PAIR$flow_from)) {
  stopifnot("the transfer file must contain both elections to be filterable" =
              all(c(PRV, TGT) %in% tx$election))
  # PRV_ not PRV inside the brackets: `election` is a column of tx, and a bare
  # symbol on either side of `==` there binds to the column. That is this repo's
  # most-repeated fault, eight times recorded.
  PRV_ <- PRV
  tx_prev <- tx[election == PRV_]
  stopifnot(nrow(tx_prev) > 0, nrow(tx_prev) < nrow(tx))
} else {
  # nsw2011 (added 2026-10-13): the NSWEC published no 2007 distribution of preferences, and nsw2011's own would be a
  # leak, so the flows come from the latest FEDERAL election before polling day (the qld2020 precedent). Federal
  # flows are compulsory-preferential, so they ignore NSW's optional-preferential exhaust: announced, not absorbed.
  fx <- fread(file.path(PREF, "aec-fed-transfers.csv"))
  FLOW_FROM_ <- PAIR$flow_from
  stopifnot("flow election must precede the target" =
              as.Date(unname(election_dates(FLOW_FROM_))) < as.Date(unname(election_dates(TGT))),
            "flow election absent from the federal transfers file" = FLOW_FROM_ %in% fx$election)
  tx_prev <- fx[election == FLOW_FROM_]
  stopifnot(nrow(tx_prev) > 0)
  cat(sprintf("BT0f! no published %s distribution: flows borrowed from %s (federal, compulsory preferential; NSW exhaust not modelled)\n",
              PRV, FLOW_FROM_))
}
cat(sprintf("\nBT0  flow matrix from %d transfers, elections: %s\n",
            nrow(tx_prev), paste(unique(tx_prev$election), collapse = ", ")))
# NEW SOUTH WALES IS OPTIONAL PREFERENTIAL AND MUST NOT TAKE QUEENSLAND'S
# TRANSFERS. About 12% of NSW ballots exhaust; Queensland's are compulsory
# preferential and effectively none do, so pooling them estimates a rate that
# describes neither. CLAUDE.md states the rule and refusal Q2 of
# docs/plans/prereg-qld-flows.md covered only the reverse case -- Queensland's
# own pre-2016 optional-preferential elections.
#
# Measured before it was noticed: adding Queensland here made NSW 2023 WORSE by
# 0.194 of log score, the largest single degradation in the run. That is not a
# finding about Queensland, it is this mistake showing up as data.
fm <- build_flow_matrix(tx_prev, min_n = 3L)

# SEAT SPREAD (seat_sd) comes from AUSPOL_SEAT_SPREAD_SRC, resolved where it is used (harness_seat_spread()).
# "derived" (published) = the seat-level swing AT the previous election, from our own archived results.
# "anchor" = the old behaviour: the anchor seat file for TO, else 2023nsw.txt, a LATER election, which LEAKS
# (nsw2011/nsw2015). R/prev_seat_swing.R, 2026-10-16.

# Per-seat 2019 shares as a matrix.
w_prev <- dcast(fp_prev, seat ~ party, value.var = "votes", fill = 0)
mat <- as.matrix(w_prev[, -1, with = FALSE]); rownames(mat) <- w_prev$seat
mat <- 100 * mat / rowSums(mat)

state_prev <- fp_prev[, .(v = sum(votes)), by = party][, setNames(100 * v / sum(v), party)]
state_tgt <- fp_tgt[, .(v = sum(votes)), by = party][, setNames(100 * v / sum(v), party)]
# AUSPOL_FORECAST_MODE=1: predicted statewide, not the oracle (R/forecast_statewide.R).
state_tgt <- forecast_statewide_or_oracle("nsw", TO, c("2011" = "2011-03-26", "2015" = "2015-03-28", "2019" = "2019-03-23", "2023" = "2023-03-25")[[as.character(TO)]],
                                          names(state_tgt), state_prev, state_tgt,
                                          code = "BN0", n_sims = N_SIMS, seed = as.integer(Sys.getenv("AUSPOL_SEED", "42")))
# audit F4 (AUSPOL_HARNESS_SW_DRAWS, R/forecast_statewide.R): the statewide draws behind sb, read before anything drops attributes
SWD <- attr(state_tgt, "draws")
# RE-ENTRY PRIOR, docs/plans/prereg-reentry-prior-2026-09-07.md. A class
# contesting this seat but not the last one has no prior share, so swinging
# zero forward leaves approximately zero -- 1,418 seat-class rows across the
# corpus, costing 5.27 points of mean absolute error against 3.25 for the
# model. Kimberley 2001 is the case: Labor did not stand there in 1996,
# Carol Martin won it with 42.2%, and the model projected 2.1%.
REENTRY_CELLS <- attr(reentry_apply_harness(mat, fp_prev, fp_tgt, state_tgt,
                             target = TGT, pairs = all_election_pairs(),
                             code = "BT1r"),
                      "reentry")
cat("\nBT1  statewide first preferences\n")
# Column names carry the ACTUAL years. They were the literals y2019 and y2023,
# which on the 2019 pair labelled nsw2015 figures as 2019 and nsw2019 figures
# as 2023 -- a printed table that is wrong in a way nothing downstream can
# catch.
.bt1 <- data.table(party = names(state_prev), prev = round(state_prev, 2),
                   now = round(state_tgt[names(state_prev)], 2),
                   swing = round(state_tgt[names(state_prev)] - state_prev, 2))
setnames(.bt1, c("prev", "now"), sprintf("y%d", c(FROM, TO)))
print(.bt1[order(-get(sprintf("y%d", TO)))])

# TRUTH is the NSWEC's own declaration -- the candidate its distribution table
# marks ELECTED -- and NOT this package's exclusion of the actual votes.
#
# That distinction matters more than it looks. Deciding the winner by running
# real 2023 votes through distribute_preferences() would put the SAME flow
# matrix on both sides of the comparison, so any systematic flaw in it would
# cancel and the model would score better than it deserves. It is the leakage
# shape this repo keeps finding: a check that shares its error with the thing
# being checked.
TGT_ <- TGT
win <- fread(file.path(PREF, "nswec-nsw-winners.csv"))[election == TGT_]
# nsw2011 winners live in their own file (scripts/parse_booths_nsw2011.py), as the Victorian per-election files do.
.win_own <- file.path(PREF, sprintf("nswec-%d-nsw-winners.csv", TO))
if (!nrow(win) && file.exists(.win_own)) {
  win <- fread(.win_own)[election == TGT_]
  cat(sprintf("BT2w winners for %s read from %s\n", TGT, basename(.win_own)))
}
stopifnot(nrow(win) == 93L)
truth <- setNames(win$winner, win$seat)
cat(sprintf("
BT2  truth from the NSWEC's ELECTED rows: %s
",
            paste(sprintf("%s %d", names(table(truth)), as.integer(table(truth))),
                  collapse = ", ")))

# Cross-check against the NEXT election's seat file, whose `incumbent` is who
# holds the seat now. NAT/LIB are recorded separately there and
# classify_party() maps both to LNP, so normalise before comparing --
# raw, eleven rural Coalition seats look like conflicts when both sources agree.
coal <- function(x) fifelse(x %in% c("NAT", "LIB", "LNP", "CLP"), "LNP", x)
inc_next <- as.data.table(load_seats(PAIR$next_seats, "nsw"))[, .(seat, incumbent)]
chk <- merge(data.table(seat = names(truth), declared = unname(truth)), inc_next, by = "seat")
chk[, `:=`(declared = coal(declared), incumbent = coal(incumbent))]
disagree <- chk[declared != incumbent]
cat(sprintf("BT2  cross-check against the %d incumbent file: %d of %d differ
",
            PAIR$next_seats, nrow(disagree), nrow(chk)))
if (nrow(disagree)) {
  print(disagree)
  cat("BT2  differences are expected where a by-election has since changed hands;
")
  cat("BT2  the DECLARED result is truth and all 93 seats are scored.
")
}
keep <- names(truth)


# ---- project each seat's 2023 primaries: uniform swing off its 2019 share ----
# ONE NATION IN SEATS WITH NO STATE HISTORY (AUSPOL_ONP_NEWSEAT_RULE, default "0" = nothing happens
# here). One Nation did not stand in 2015, so nsw2019 has no ONP column and is predicted 0 in all 12
# seats it contested; under the rule the column is added at zero (previous level 0, so the swing
# gives the statewide level) and allocated after the renormalisation below. R/onp_newseat.R.
ONN_RULE <- onp_newseat_rule()
.onn_hist <- NULL; .onn_stand <- fp_tgt[fp_tgt$party == "ONP" & fp_tgt$votes > 0, unique(seat)]
if (ONN_RULE) {
  .onn <- onp_newseat_prepare(mat, state_prev, .onn_stand, TGT, code = "ONN1")
  mat <- .onn$mat; state_prev <- .onn$prev_level; .onn_hist <- .onn$history
}
parties <- colnames(mat)
shares <- mat
# STRONGHOLD ELASTICITY, against docs/plans/prereg-stronghold-elasticity.md.
# Default OFF. Criteria 1 and 3 require this arm on NSW and Victoria as well as
# SA before adoption.
ELASTIC   <- as.numeric(Sys.getenv("AUSPOL_ELASTIC_OVER", "0"))
ELASTIC_D <- as.numeric(Sys.getenv("AUSPOL_ELASTIC_FALL", "2"))
DEV_SLOPE <- dev_slopes_for(union(parties, names(state_tgt)))
# ARM C: slopes conditional on whether the SAME candidate is standing again.
# A single per-class slope averages two populations that behave nothing alike --
# IND 0.907 when the person returns against 0.326 when they do not -- so it is
# wrong for every individual seat. Off unless AUSPOL_DEV_SLOPE_MODE=conditional.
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
.returns <- if (.cond) candidate_returns(PRV, TGT) else NULL
if (.cond) cat(sprintf("BN1c conditional slopes ON: %d of %d seat-classes have the same candidate returning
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
cat(sprintf("BT1m  MP tier: %s
",
            if (is.null(.MP_SLOPE)) "OFF" else
              paste(sprintf("%s=%.4f", names(.MP_SLOPE), .MP_SLOPE), collapse = " ")))
# PORTED to fit_defector_discount() 2026-09-09 -- was a frozen 0.282 snapshot
# of one federal-only run; now pooled across all six jurisdictions, refit
# leave-this-target-out. See R/candidate_returns.R's docs.
.defect <- NULL
if (identical(Sys.getenv("AUSPOL_DEFECT_DISCOUNT", "0"), "1")) {
  .fd <- tryCatch(fit_defector_discount(TGT), error = function(e) {
  cat(sprintf("BN0d! defector-discount fit FAILED, no discount applied: %s
",
              conditionMessage(e)))
  list(discount = NULL, discount_mp = NULL, discount_loser = NULL, n = 0L)
})
  if (is.null(.fd$discount)) {
    cat(sprintf("BN0d! only %d defector case(s) (need >=5); no discount applied\n", .fd$n))
  } else {
    cat(sprintf("BN0d defector discount %.3f from %d cases (target excluded, pooled all jurisdictions)\n",
                .fd$discount, .fd$n))
    .defect <- .fd$discount
  }
}
# THE BASE VALUE, not just the slope -- see personal_prior_vote()'s docs.
# Philip Donato (Orange), Helen Dalton (Murray) and Roy Butler (Barwon) are
# sitting members who switched from Shooters-Fishers-Farmers to Independent
# between nsw2019 and nsw2023. candidate_returns() correctly flags them as
# the same returning person, but the slope that fact selects still
# multiplied the IND class's seat-level prior vote -- 0% in every one of
# these seats, since none of them were registered IND in 2019.
# Gareth Ward (Kiama, Liberal -> Independent) is NOT covered here --
# personal_prior_vote() deliberately excludes a prior MAJOR-party
# registration, since the one other example of that transition in this
# corpus (McBride, MacKillop, LNP 62.3% -> IND 14.8%) shows it can badly
# overestimate a defector who loses the party's machine, not just his own
# vote. This is what makes the base itself carry their real prior vote.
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
# feature -- docs/reviews/base-pred-blind-to-tonights-fixes-2026-09-16.md.
# Same shape as major_discount/.defect above.
.minor_disc <- NULL; .minor_disc_loser <- NULL
if (identical(Sys.getenv("AUSPOL_MINOR_DEFECT_BASE_PRED", "0"), "1") &&
      !identical(Sys.getenv("AUSPOL_MINOR_DEFECT", "1"), "0")) {  # same outer switch as fit_seats_full.R:959 (audit F20)
  .mfd <- tryCatch(fit_minor_defector_discount(TGT), error = function(e) {
    cat(sprintf("BT0n! minor-defector fit FAILED, no discount applied: %s\n", conditionMessage(e)))
    list(discount = NULL, discount_mp = NULL, discount_loser = NULL, n = 0L)
  })
  if (is.null(.mfd$discount)) {
    cat(sprintf("BT0n! only %d minor-defector case(s) (need >=5); no discount applied\n", .mfd$n))
  } else {
    cat(sprintf("BT0n minor-defector discount %.3f from %d cases (target excluded)\n", .mfd$discount, .mfd$n))
    .minor_disc <- .mfd$discount
    # REVISED 2026-09-18: a confirmed sitting-member switcher now gets NO
    # discount (see personal_prior_vote()'s own doc) -- .minor_disc here is
    # only the fallback rate for a switcher whose sitting status is
    # unknown, not a "sitting-member rate" anymore.
    if (!is.null(.mfd$discount_loser) && is.finite(.mfd$discount_loser)) {
      .minor_disc_loser <- .mfd$discount_loser
      cat(sprintf("BT0n  two-rate: sitting-member NO DISCOUNT, non-sitting %.3f, unknown-status %.3f\n", .minor_disc_loser, .minor_disc))
    }
  }
}
.split <- split_slope_context(PRV, TGT)
.own_prev <- if (.cond) tryCatch(personal_prior_vote(PRV, TGT, major_discount = .defect, minor_discount = .minor_disc, minor_discount_loser = .minor_disc_loser), error = function(e) { cat(sprintf("BT1p! personal_prior_vote() FAILED; class-level bases kept and NO transfer removed: %s\n", conditionMessage(e))); NULL }) else NULL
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
# ARM CS: arm C plus the salience screen. Arm C alone was refused -- its harsh
# new-candidate slope (~0.33) is fitted on ~300 candidates who are overwhelmingly
# no-hopers, so it crushed the rare emergent toward the mean. The screen
# identifies that rare group (709 governed-silent candidates across five
# elections, zero winners) and protects anyone it permits by leaving them on
# uniform swing instead. See screened_slopes() and prereg-salience-screen.md.
.permit <- if (.screened) salience_permit_for(TGT, PRV, "nsw") else NULL
cat(sprintf("BN1d  dev slopes: %s%s
",
            if (all(DEV_SLOPE == 1)) "all 1.000 (uniform swing)" else
              paste(sprintf("%s=%.3f", names(DEV_SLOPE), DEV_SLOPE), collapse=" "),
            if (length(attr(DEV_SLOPE, "absent")))
              paste0(" | not contested here: ",
                     paste(attr(DEV_SLOPE, "absent"), collapse=",")) else ""))
# MAJOR-PARTY SAME/NEW SLOPES, off by default -- screened_slopes()/
# conditional_slopes() have never had a same/new distinction for ALP/LNP/NAT,
# so a departing MP's premium carries forward at slope=1 (full, unconditional)
# every time, for every major-party seat. Sized 2026-09-16, leave-target-out:
# ALP same~0.92 new~0.90 (barely differs -- brand vote dominates), LNP
# same~0.92 new~0.83 (a real but modest gap -- nowhere near minors' 3x).
# docs/reviews/base-pred-blind-to-tonights-fixes-2026-09-16.md.
.major_sl <- NULL
if (identical(Sys.getenv("AUSPOL_MAJOR_SLOPES", "0"), "1")) {
  .major_sl <- tryCatch(fit_major_conditional_slopes(TGT), error = function(e) {
    cat(sprintf("BN0m! major-slope fit FAILED, majors stay unconditioned: %s\n", conditionMessage(e)))
    NULL
  })
  if (!is.null(.major_sl)) cat(sprintf("BN0m major slopes | same %s | new %s\n",
      paste(sprintf("%s=%.3f", names(.major_sl$same), .major_sl$same), collapse=" "),
      paste(sprintf("%s=%.3f", names(.major_sl$new),  .major_sl$new),  collapse=" ")))
}
pinned <- matrix(FALSE, nrow(mat), ncol(mat), dimnames = dimnames(mat))
HELD <- matrix(FALSE, nrow(mat), ncol(mat), dimnames = dimnames(mat))
for (p in parties) {
  if (!p %in% names(state_tgt)) next
  d_state <- state_tgt[[p]] - state_prev[[p]]
  sl <- if (.screened) {
    pv <- .permit[.permit$party == p, ]
    lut <- .permit_lut(pv)
    pm <- unname(lut[rownames(mat)]); # a missing permit row is NOT a permit (NA = silent; 2026-09-20)
    screened_slopes(p, rownames(mat), .returns, pm, same_mp = .MP_SLOPE, major_departed = .MAJDEP, major_present = .MAJPRES, honour_departed = .honour_departed, with_flags = .departed_hold, successor_rate = .SUCC_RATE, gap_restand = .GAP_RESTAND, same = if (is.null(.fitsl)) formals(screened_slopes)$same else .fitsl$same, new = if (is.null(.fitsl)) formals(screened_slopes)$new else .fitsl$new)
  } else if (.cond) conditional_slopes(p, rownames(mat), .returns, gap_restand = .GAP_RESTAND, same_mp = .MP_SLOPE, major_departed = .MAJDEP, major_present = .MAJPRES, same = if (is.null(.fitsl)) formals(conditional_slopes)$same else .fitsl$same, new = if (is.null(.fitsl)) formals(conditional_slopes)$new else .fitsl$new) else DEV_SLOPE[[p]]
  .hd <- attr(sl, "departed"); if (.departed_hold && !is.null(.hd)) HELD[, p] <- ((.hd %in% TRUE) & (mat[, p] >= .hold_min)) %in% TRUE
  if (!is.null(.major_sl) && p %in% names(.major_sl$same) && !is.null(.returns)) {
    .r <- .returns[.returns$party == p]
    .is_same <- unname(stats::setNames(.r$same, .r$seat)[rownames(mat)])
    .is_same[is.na(.is_same)] <- FALSE
    sl <- ifelse(.is_same, .major_sl$same[[p]], .major_sl$new[[p]])
  }
  x_p <- .own_x(p, rownames(mat), mat[, p])
  val <- if (is.null(.split)) dev_slope(x_p, state_prev[[p]], state_tgt[[p]], sl) else
    split_dev_slope(x_p, .split$frac(p, rownames(mat)), state_prev[[p]], state_tgt[[p]], .split$s_ret, .split$s_dep)
  if (ELASTIC > 0 && d_state < -ELASTIC_D && state_prev[[p]] > 0) {
    over <- x_p / state_prev[[p]]
    hit <- is.finite(over) & over > ELASTIC
    if (any(hit)) {
      val[hit] <- pmax(0, x_p[hit] * state_tgt[[p]] / state_prev[[p]])
      pinned[hit, p] <- TRUE
    }
  }
  shares[, p] <- val
}
# Re-entry prior lands here, on the POST-SWING projection. See BT1r above.
# The prediction is a target-election share; filling it into the prior-election
# matrix let dev_slope() swing it a second time.
if (!is.null(REENTRY_CELLS) && nrow(REENTRY_CELLS)) {
  # PERSONAL-VOTE PRIORITY, docs/plans/prereg-reentry-personal-vote-priority-
  # 2026-09-08.md. Kiama (Gareth Ward, LNP -> IND) is the case this exists
  # for: .own_prev's identity-matched defector floor must not be overwritten
  # by the generic re-entry GLM, which has no idea who the candidate is.
  .rc <- protect_personal_vote_cells(REENTRY_CELLS, .own_prev)
  .ri <- cbind(match(.rc$seat,  rownames(shares)),
               match(.rc$party, colnames(shares)))
  .rk <- stats::complete.cases(.ri)
  shares[.ri[.rk, , drop = FALSE]] <- .rc$value[.rk]
  .protected <- nrow(REENTRY_CELLS) - nrow(.rc)
  cat(sprintf("BT1r  re-entry applied post-swing to %d cell(s)%s\n", sum(.rk),
              if (.protected) sprintf(" | %d protected by own_prev", .protected) else ""))
}
if (ELASTIC > 0) {
  cat(sprintf("NB1e elasticity ON (over %.2f, fall %.1f): %d cells\n",
              ELASTIC, ELASTIC_D, sum(pinned)))
}
# Constrained renormalisation -- a cut cell must not get back a share of the
# vote just removed from it.
if (.departed_hold && ELASTIC > 0 && any(pinned)) stop("AUSPOL_DEPARTED_HOLD cannot be combined with ELASTIC pinning", call. = FALSE)
if (ELASTIC > 0 && any(pinned)) {
  for (i in which(rowSums(pinned) > 0)) {
    keepc <- pinned[i, ]
    room <- 100 - sum(shares[i, keepc]); rest <- sum(shares[i, !keepc])
    if (rest > 0 && room > 0) shares[i, !keepc] <- shares[i, !keepc] * room / rest
  }
  oth <- which(rowSums(pinned) == 0)
  if (length(oth)) shares[oth, ] <- 100 * shares[oth, , drop = FALSE] / rowSums(shares[oth, , drop = FALSE])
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
# SENATE RANK (AUSPOL_ONP_ORDER = "senate_rank", 2026-10-25,
# docs/plans/prereg-onp-senate-rank-2026-10-25.md). Keeps this harness's own
# One Nation values (the swing off the previous state election) and only
# re-orders them, over the seats One Nation contests, by the most recent
# earlier federal SENATE One Nation vote. Rows already sum to 100 here, so the
# other classes in a moved seat give up or take the difference in proportion.
# Under AUSPOL_ONP_NEWSEAT_RULE=1 the rule below owns the ordering and this is skipped.
#
# ONE NATION IN SEATS WITH NO STATE HISTORY (AUSPOL_ONP_NEWSEAT_RULE=1). Seats where One Nation held
# a vote last time keep their swing; the no-history seats it contests are re-allocated (mean kept) by
# rank on the earlier federal House (AUSPOL_ONP_ORDER=federal) or Senate (senate_rank) One Nation vote,
# spread to a CV fitted on earlier elections; rows already sum to 100, so refill "prop". R/onp_newseat.R.
if (ONN_RULE) {
  shares <- onp_newseat_apply(shares, TGT, .onn_hist, order = Sys.getenv("AUSPOL_ONP_ORDER", "federal"),
                              refill = "prop", standing = .onn_stand, code = "ONN1")
  attr(shares, "onp_newseat") <- NULL
}
if (identical(Sys.getenv("AUSPOL_ONP_ORDER", "federal"), "senate_rank") && ONN_RULE) {
  cat("ONR1  skipped: AUSPOL_ONP_NEWSEAT_RULE=1 orders the no-history seats; seats with history keep their own path\n")
} else if (identical(Sys.getenv("AUSPOL_ONP_ORDER", "federal"), "senate_rank")) {
  .onr <- onp_senate_rank_apply(shares, TGT, code = "ONR1", refill = "prop")
  if (!is.null(.onr)) shares <- .onr
}

# ZERO IND WHEREVER NOBODY ACTUALLY STOOD AT THE TARGET ELECTION. Ported from
# backtest_candidate_fed.R (present there and in SA; missing here and in vic and
# WA). Which classes contest a seat is nomination data, knowable before polling
# day, unlike the vote share those classes go on to get.
#
# Without this, the model swings the PRIOR election's independent vote forward
# with no check that anyone recontested. Caught investigating why arm CS's
# 90-99% band got worse on NSW 2023: Dubbo carried Mathew Dickerson's 2019 IND
# vote (28.4%) forward into 2023, though he did not stand again and Saunders
# (LNP) won 54.3% unopposed by any independent. Both arms already called Dubbo
# wrong -- base at 87.1% confidence, a pre-existing bug this masked rather than
# caused. Arm C's harsh shrinkage of "new" candidates happened to dampen it
# by accident; the screen correctly stops shrinking an UNGOVERNED candidate
# (Dubbo's IND prior, 28.4%, is above the 15% governed threshold), which
# removed that accidental damping and pushed the wrong call to 93.6%.
#
# fp_tgt is this harness's analogue of fed's `fb`: the TARGET election's own
# first preferences, read only to answer "did anyone stand", not for vote share.
if ("IND" %in% colnames(shares)) {
  ind_seats <- fp_tgt[party == "IND" & votes > 0, unique(seat)]
  no_ind <- setdiff(rownames(shares), ind_seats)
  zeroed <- no_ind[shares[no_ind, "IND"] > 0]
  shares[no_ind, "IND"] <- 0
  if (length(zeroed)) {
    cat(sprintf("BT0  %s: zeroed IND in %d seat(s) with no independent nominated: %s\n",
                TGT, length(zeroed), paste(sort(zeroed), collapse = ", ")))
  }
  shares <- 100 * shares / rowSums(shares)
}

# ---- the seat-swing adjustment, ported from the two-party model -------------
# Against docs/plans/prereg-seat-swing-port-to-candidate.md. Applied as a
# transfer between the two majors in this seat, which is the mechanism the
# statewide anchoring already uses.
#
# The conversion is ONE-FOR-ONE and not a free parameter. A vote moved from the
# LNP primary to the ALP primary was an LNP first preference contributing 1 to
# the Coalition two-party total and is now an ALP first preference contributing
# 1 to Labor's, so shifting x points of primary shifts Labor's two-party share
# by exactly x. fit_seats_full.R already relies on this: its anchoring moves
# `d` points from LNP to ALP and then asserts the two-party mean equals the
# projection to within 0.3.
PORT <- identical(Sys.getenv("AUSPOL_SEAT_SWING_PORT", "0"), "1")
if (PORT) {
  # `shares` is indexed by 2019 district names; the 2023 seat file uses the
  # post-redistribution ones, so five do not match. Those get an adjustment of
  # ZERO rather than being dropped -- dropping them would change which seats the
  # two arms are scored on and make the comparison meaningless.
  sa <- as.data.table(load_seats(TO, "nsw"))
  idx <- match(rownames(shares), sa$seat)
  adj <- rep(0, nrow(shares))
  adj[!is.na(idx)] <- seat_swing_adjustment(sa[idx[!is.na(idx)]])
  if (anyNA(idx)) {
    cat(sprintf("BT3c %d seats have no post-redistribution match and get no adjustment: %s
",
                sum(is.na(idx)), paste(rownames(shares)[is.na(idx)], collapse = ", ")))
  }
  # Re-centre: seat_swing_adjustment() centres over the seats it was given, and
  # zeroing five of them reintroduces a mean. An uncentred adjustment would
  # shift the whole forecast, which is what the centring exists to prevent.
  adj <- adj - mean(adj)
  stopifnot(all(is.finite(adj)))
  cat(sprintf("BT3c seat-swing port ON: adjustment mean %+.3f sd %.3f range %+.2f..%+.2f
",
              mean(adj), stats::sd(adj), min(adj), max(adj)))
  shares[, "ALP"] <- pmax(0, shares[, "ALP"] + adj)
  shares[, "LNP"] <- pmax(0, shares[, "LNP"] - adj)
  shares <- 100 * shares / rowSums(shares)
} else {
  cat("BT3c seat-swing port OFF (arm A)
")
}
# AUSPOL_NEW_IND_SHRINK (POST-XGB, shipped "1"; "0" makes this line a no-op): a nameless
# first-time sole independent is over-called at base. R/new_ind_shrink.R.
shares <- new_ind_shrink_apply(shares, TGT, code = "BT1n")
# AUSPOL_IND_TYPICAL (POST-XGB-TRAINING, off by default): non-sitting independents start from
# the typical vote for their signals, before ("base") or after ("final") the frozen trees. R/ind_typical.R.
shares <- ind_typical_apply(shares, TGT, stage = "base", code = "BT1T")
shares <- ind_person_apply(shares, TGT, stage = "base", code = "BT1P")  # AUSPOL_IND_PERSON (off): an independent starts from their own record. R/ind_person.R.
# AUSPOL_LEVEL_CONSERVE (off; plans/prereg-level-conserve-2026-10-25.md): rake the base so each standing
# class's implied statewide share equals the level it was built on. R/level_conserve.R.
shares <- level_conserve_apply(shares, state_tgt, TGT, stage = "base", target = fp_tgt, held = HELD)
shares <- xgb_primary_override(shares, TGT)
shares <- ind_typical_apply(shares, TGT, stage = "final", code = "BT1T")
shares <- ind_person_apply(shares, TGT, stage = "final", code = "BT1P")  # AUSPOL_IND_PERSON (off): an independent starts from their own record. R/ind_person.R.
shares <- ind_mixture_apply(shares, TGT, code = "BT1M")  # AUSPOL_IND_MIXTURE (off by default). R/ind_mixture.R.
# Every class with no candidate standing is zeroed AFTER the override, which
# otherwise writes its prediction back (plans/prereg-nomination-zero-2026-10-03.md).
# AUSPOL_NOM_ZERO_ORDER (default "early" = this position); "late" runs it after
# the salience block below instead (plans/prereg-zero-order-2026-10-03.md).
shares <- zero_unnominated_at("early", shares, fp_tgt, TGT, flows = fm)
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

sp <- harness_seat_spread("nsw", FROM, TO, unname(state_tgt[["ALP"]] - state_prev[["ALP"]]),
                          anchor_fallback_year = 2023L)
cat(sprintf("\nBT3  seat spread: within %.2f, between %.2f\n", sp$sd_within, sp$sd_between))

set.seed(SEED)
# STATEWIDE UNCERTAINTY, MEASURED. All four harnesses hardcoded 1.5 with no
# derivation. The realised statewide first-preference error over 139
# party-cycles (33 independent cycles) is sd 2.33, so the harnesses were 1.6x
# over-confident BEFORE any seat-level modelling. That is upstream of `shrink`,
# which is a post-hoc patch for uncertainty that should have been present.
# fit_seats_full.R already uses a per-party state_sd and falls back to 1.5 only
# when it is NA. See docs/plans/prereg-party-sd-from-data.md.
PARTY_SD <- as.numeric(Sys.getenv("AUSPOL_PARTY_SD", "1.5"))
psd <- setNames(rep(PARTY_SD, length(parties)), parties)
cat(sprintf("BS1p party_sd %.2f (realised statewide sd is 2.33)
", PARTY_SD))
# THIS HARNESS HAS NEVER PASSED `shrink` -- the same defect fixed in the SA
# harness today. fit_seats_full.R publishes with 0.10; the default here is 0 so
# past runs stay comparable.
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
    list(election = TGT, prev = PRV, region = "nsw"),
    list(election = "sa2026",  prev = "sa2022",  region = "sa"),
    list(election = "wa2008",  prev = "wa2005",  region = "wa"))
  # LEAK FIX 2026-09-29: by DATE, not name. `!= target` kept sa2026 (and every
  # later pair) in the training set of every earlier target -- the leak SA fixed
  # for itself on 2026-09-10 (backtest_candidate_sa.R) and never propagated.
  train_pairs <- v2_pairs[elections_before(vapply(v2_pairs, `[[`, character(1), "election"), TGT)]
  cat(sprintf("SV2t surge-v2 training pairs for %s (earlier only): %s
", TGT, paste(vapply(train_pairs, `[[`, character(1), "election"), collapse = ", ")))
  hz <- tryCatch(surge_hazard_for(TGT, PRV, "nsw", train_pairs),
                 error = function(e) { cat(sprintf("BN0v! surge-v2 failed: %s\n", conditionMessage(e))); NULL })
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
    shares <- blend_salience_post_xgb(shares, hz, surge_mu_arg[1], expected = .exp_mode > 0L, label = TGT, code = "SBN1")
    # ARM B, docs/plans/prereg-salience-expected-and-variance-2026-09-07.md.
    # level_sd is binomial-shaped and gives a major on 30% MORE uncertainty
    # than a top-percentile insurgent on 13.9%; the salience band has
    # measured the latter at 12.6. exp_sd has existed since
    # surge_hazard_for() was written and was read by nothing. n_set is
    # printed because an override filling no cells is an arm that looks
    # like it ran and did not.
    if (identical(Sys.getenv("AUSPOL_SALIENCE_EXP_SD", "0"), "1")) {
      SD_OVR <- salience_sd_matrix(shares, hz)
      cat(sprintf("BT0d salience sd override: %d of %d cells set\n",
                  attr(SD_OVR, "n_set"), length(SD_OVR)))
    }
    cat(sprintf("BT0b salience point estimate applied to %d (seat,party) cells\n", attr(shares, "cells")))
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
    cat(sprintf("BN0v %s: surge-v2 hazard for %d of %d seats (%d absent -> 0) | mean %.4f | mu %.2f sd %.2f | lambda %.1f | train winners %d\n",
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
shares <- zero_unnominated_at("late", shares, fp_tgt, TGT, flows = fm)
.nz_cells <- nomination_zeroed_cells(.nz_pre, shares)
shares <- level_conserve_apply(shares, state_tgt, TGT, stage = "final", target = fp_tgt, held = HELD)  # AUSPOL_LEVEL_CONSERVE "final"/"both": after the last nomination zero
if (identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1")) shares <- new_ind_lift_apply(shares, TGT, code = "BT1L")  # AUSPOL_NEW_IND_LIFT (shipped 9 Nov): signal first-timers get the lift fitted on earlier PUBLISHED shares; last share step, xgb layer only. R/new_ind_lift.R.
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
  .xgb_flow_ov <- tryCatch(xgb_flow_conditional_override_for(shares, TGT, PRV, "nsw"),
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
# OPTIONAL-PREFERENTIAL EXHAUSTION, on by default since 7 Nov 2026 (AUSPOL_NSW_EXHAUST="1"; "0" turns it off).
# NSW is optional preferential; neither seat simulator engine could
# previously represent a ballot carrying no further preference at all --
# distribute_preferences() and simulate_seat_contests()'s R loop both always
# redistributed 100% of an excluded candidate's votes. The anchor's own
# preference-estimates.csv gives real per-party exhaust rates
# (flows_for(..., region="nsw")): 40-71% of minor-party preferences here
# carry no major-party preference. Classes with no direct estimate fall back
# to OTH's rate, the same convention derive_tpp() already uses for an
# unlisted minor party; majors get 0 (no rate is ever given for them, and
# they are essentially never excluded early enough for it to matter).
# BOTH ENGINES since 7 Nov 2026: src/seat_sim_core.cpp applies exhaustion
# byte-identically to the R loop, so this no longer forces engine="r" (which
# cost 134 -> 859 s on nsw2019 at 20k). AUSPOL_SIM_ENGINE=r still forces it.
.exhaust_on <- identical(Sys.getenv("AUSPOL_NSW_EXHAUST", "1"), "1")   # shipped "1" 7 Nov 2026
EXHAUST_ARG <- 0
SIM_ENGINE <- "auto"
# TIME-FORWARD RATES (AUSPOL_NSW_EXHAUST_TF, shipped "1" 8 Nov 2026). The anchor file's row for
# the target year is that election's own row, which every other reader in this repo excludes
# (R/forecast_mode.R:147 "a later flow estimate would be a leak"; R/seat_poll_joint.R:60 keeps
# only elections dated before the target). Until 8 Nov this read year = TO, so nsw2023 used the
# nsw2023 row (ONP 71.1) and nsw2019 the nsw2019 row. "1": only rows from NSW elections before
# the target (nsw2023 -> the 2019 rates; nsw2019 -> 2015, which has no exhaust column, so none).
# "0": the old read, kept to measure what the leak was worth.
.exhaust_tf <- !identical(Sys.getenv("AUSPOL_NSW_EXHAUST_TF", "1"), "0")
if (.exhaust_on) {
  .pf_all <- load_preference_flows()
  if (.exhaust_tf) .pf_all <- .pf_all[which(elections_before(paste0(.pf_all$region, .pf_all$year), TGT))]
  .flows_nsw <- tryCatch(
    flows_for(.pf_all, year = TO, region = "nsw", estimate = FALSE, quiet = TRUE),
    error = function(e) { cat(sprintf("BN0x! preference flows unavailable for nsw%d: %s\n", TO, conditionMessage(e))); NULL })
  if (!is.null(.flows_nsw))
    cat(sprintf("BN0t  nsw%d exhaust rates from %s row(s) (time-forward %s)\n", TO,
                paste(sort(unique(.flows_nsw$flow_year)), collapse = "/"), if (.exhaust_tf) "on" else "OFF"))
  # REFUSE RATHER THAN QUIETLY DO NOTHING. Falling through here would leave
  # EXHAUST_ARG at 0: a run that asked for exhaustion would produce output
  # identical to the flag being off, behind a single log line. That is this
  # repo's own "an experiment that never ran looks exactly like an experiment
  # with no effect" trap. (No flows at all is a load failure; no RATES in the
  # flows is old data, handled below.)
  if (is.null(.flows_nsw))
    stop("AUSPOL_NSW_EXHAUST=1 but no preference flows for nsw", TO,
         " -- refusing to run with exhaustion silently disabled")
  .oth_ex <- .flows_nsw[party == "OTH", exhaust]
  .oth_ex <- if (length(.oth_ex)) .oth_ex[1] else 0
  # OTH_RIGHT maps to SFF: the Shooters, Fishers and Farmers are the class's
  # only NSW member with an estimate of its own, and classify_party() files
  # them here (the anchor files them as IND -- see CLAUDE.md's note on that
  # mismatch, which is why this reads from our own class, not the anchor's).
  .rate_of <- function(p) { r <- .flows_nsw[party == p, exhaust]; if (length(r)) r[1] else .oth_ex }
  # No NAT entry: the Nationals are inside LNP in `shares`, and since 83964fdd
  # simulate_seat_contests() refuses a name that is not a column (found 7 Nov,
  # when this arm was first run after that guard landed).
  EXHAUST_ARG <- c(ALP = 0, LNP = 0,
                   GRN = .rate_of("GRN"), ONP = .rate_of("ONP"),
                   OTH_RIGHT = .rate_of("SFF"), OTH = .oth_ex, IND = .oth_ex)
  # MEASURED RATES (AUSPOL_NSW_EXHAUST_SRC="measured", SHIPPED 8 Nov 2026 with _MEAS_MAJORS="0";
  # plans/prereg-nsw-exhaust-measured-minors-2026-11-08.md): replace the anchor's rates with the share
  # exhausted at each exclusion, by excluded class, from NSWEC's own DOP pages
  # (scripts/build_nsw_exhaust_measured.R), from the latest NSW election BEFORE the target.
  # Majors' measured rates exist but are NOT used by default (_MEAS_MAJORS="0" below; using them
  # was refused, plans/prereg-nsw-exhaust-measured-2026-11-08.md). A class the source year lacks takes OTH_RIGHT
  # (One Nation did not stand in 2015), then OTH. No earlier measured year: no exhaustion.
  if (identical(Sys.getenv("AUSPOL_NSW_EXHAUST_SRC", "measured"), "measured")) {
    .mf <- file.path("output", "nsw-exhaust-measured.csv")
    if (!file.exists(.mf)) stop("AUSPOL_NSW_EXHAUST_SRC=measured but ", .mf, " is missing -- run scripts/build_nsw_exhaust_measured.R")
    .m <- data.table::fread(.mf)
    .m_el <- unique(.m$election)
    .m_prior <- .m_el[elections_before(.m_el, TGT)]
    if (!length(.m_prior)) {
      EXHAUST_ARG <- c(ALP = 0)
      cat(sprintf("BN0m! nsw%d: no measured exhaust year before it -- exhaustion NOT modelled\n", TO))
    } else {
      .src <- .m_prior[which.max(vapply(.m_prior, function(e) as.numeric(election_dates()[[e]]), 0))]
      .ms <- .m[.m$election == .src]
      .mr <- setNames(.ms$rate, .ms$cls)
      .pick <- function(k) if (!is.na(.mr[k])) unname(.mr[k]) else if (!is.na(.mr["OTH_RIGHT"])) unname(.mr["OTH_RIGHT"]) else unname(.mr["OTH"])
      EXHAUST_ARG <- vapply(c("ALP", "LNP", "GRN", "ONP", "OTH_RIGHT", "OTH", "IND"), .pick, 0)
      # Majors at 0, as the anchor has them (shipped "0" 8 Nov; "1" uses their measured rates,
      # which cost nsw2023 in the refused all-classes screen).
      if (identical(Sys.getenv("AUSPOL_NSW_EXHAUST_MEAS_MAJORS", "0"), "0")) EXHAUST_ARG[c("ALP", "LNP")] <- 0
      cat(sprintf("BN0m  nsw%d exhaust rates MEASURED from %s (%s)\n", TO, .src,
                  paste(sprintf("%s=%.1f%%", names(EXHAUST_ARG), EXHAUST_ARG), collapse = " ")))
    }
  }
  # AN ALL-ZERO RATE SET MEANS "NO DATA", NOT "NO EXHAUSTION". load_preference_flows()
  # collapses a missing exhaust field to 0 at parse time (R/load_polls.R), and NSW rows
  # from 2015 and earlier carry only 4 fields -- no exhaust column existed yet. Until
  # 7 Nov 2026 this refused to run; once the switch shipped ON that refusal failed every
  # full rebuild at nsw2015/nsw2011. So run WITHOUT exhaustion (EXHAUST_ARG 0, engine
  # left "auto": identical to the switch off, i.e. those pairs exactly as before the
  # ship) and SAY SO. Borrowing 2019's rates would leak a later election into an
  # earlier backtest; real 2011/2015 rates need those years' NSWEC DOP pages.
  # A CLASS WITH NO COLUMN HAS NO VOTES TO EXHAUST, so its rate is dropped, and said.
  # simulate_seat_contests() refuses a name that is not a column (a typo must not pass
  # silently), and the measured rates always name ONP. nsw2019 has no ONP column until
  # the xgb layer adds one, so the stage-1 base_pred pass of the 9 Nov 2026 rebuild died
  # here ("exhaust names no party in `shares`: ONP"); stage-6 screens never saw it.
  # ONP ONLY: any other missing name (a renamed class in the lists above) still reaches the engine's stop().
  if (!is.null(names(EXHAUST_ARG))) {
    .no_col <- intersect(setdiff(names(EXHAUST_ARG), colnames(shares)), "ONP")
    if (length(.no_col)) {
      cat(sprintf("BN0c  nsw%d: exhaust rate dropped for class(es) with no column in shares: %s\n",
                  TO, paste(.no_col, collapse = ", ")))
      EXHAUST_ARG <- EXHAUST_ARG[intersect(names(EXHAUST_ARG), colnames(shares))]
      if (!length(EXHAUST_ARG)) EXHAUST_ARG <- 0
    }
  }
  if (all(EXHAUST_ARG == 0)) {
    EXHAUST_ARG <- 0
    cat(sprintf("BN0x! nsw%d has no exhaust rates (source rows predate the column): exhaustion NOT modelled for this pair\n", TO))
  } else {
    cat(sprintf("BN0x  exhaust ON for nsw%d: %s\n", TO,
                paste(sprintf("%s=%.1f%%", names(EXHAUST_ARG), EXHAUST_ARG), collapse = " ")))
  }
}
# HOW-TO-VOTE CARD (AUSPOL_HTV_FLOW=1): the Liberal-excluded, ALP+GRN-alive flow rows follow the recorded
# card order for this election (R/htv_flow.R, external/reference/htv/liberal-alp-grn-order.csv).
.htv_ov <- if (identical(Sys.getenv("AUSPOL_HTV_FLOW", "0"), "1")) tryCatch(htv_flow_override(.xgb_flow_ov, fm, TGT, rownames(shares)),
  error = function(e) { cat(sprintf("HTV9! how-to-vote override FAILED, flow rows unchanged: %s\n", conditionMessage(e))); .xgb_flow_ov }) else .xgb_flow_ov
# BREAKOUT MIXTURE (AUSPOL_BREAKOUT_MIX, R/breakout_mix.R): NULLs when off.
.bo <- breakout_mix_args(TGT, shares)
.imx <- ind_mixture_surge(TGT, rownames(shares), surge_arg, surge_mu_arg, surge_sd_arg, surge_party_arg, code = "BT1N")
surge_arg <- .imx$surge_h; surge_mu_arg <- .imx$surge_mu; surge_sd_arg <- .imx$surge_sd; surge_party_arg <- .imx$surge_party
.swd <- harness_sw_draws(SWD, colnames(shares), N_SIMS, TGT, "BNW")
# NIGHT STATE DUMP (AUSPOL_NIGHT_DUMP=<file.rds>): everything the final simulation takes, as in scripts/backtest_candidate_vic.R.
# One file per pair (the pair label is inserted before .rds). Unset: nothing here runs. Used by scripts/night_replay_json.R.
.dmp <- Sys.getenv("AUSPOL_NIGHT_DUMP", "")
if (nzchar(.dmp)) {
  if (!grepl("[.]rds$", .dmp)) stop("NX9! AUSPOL_NIGHT_DUMP must end in .rds (the pair label is inserted before it), not ", .dmp)
  .dpath <- sub("[.]rds$", sprintf("-nsw%d.rds", TO), .dmp)
  .sdo <- harness_sw_net_sd(size_sd_apply(SD_OVR, shares, TGT, .level_sd, .lm(shares)), .swd, shares, .level_sd, .lm(shares), psd, TGT, "BNW")
  saveRDS(list(pair = sprintf("nsw%d", TO), from = FROM, to = TO, shares = shares, level_sd = .level_sd,
               level_mult = .lm(shares), fm = fm, psd = psd, swd = .swd, sdo = .sdo,
               seat_sd = sp$sd_within * SEAT_SD_MULT, n_sims = N_SIMS, bo = .bo,
               coalition_split = coalition_split_args(TGT, rownames(shares)), error_q = error_dist_args(TGT, colnames(shares)),
               smooth = SMOOTH, seed = SEED, party_cor = PARTY_COR, shrink = SHRINK, htv_ov = .htv_ov,
               fb_smooth = FB_SMOOTH, shrink_k = SHRINK_K, flow_sd = FLOW_SD, surge_h = surge_arg,
               surge_party = surge_party_arg, surge_from_zero = identical(Sys.getenv("AUSPOL_SURGE_FROM_ZERO", "0"), "1"),
               surge_mu = surge_mu_arg, surge_sd = surge_sd_arg, truth = truth, keep = keep), .dpath)
  cat(sprintf("NX8  night state for nsw%d saved to %s
", TO, .dpath))
}
.scc <- seat_cluster_setup(TGT, shares, tag = "BN5k")
# seat_state_sim(): this call, plus the exact inputs saved under AUSPOL_SEAT_STATE_DUMP (R/seat_state.R, scripts/seat_quick.R)
sim <- seat_state_sim(TGT, seat_cluster = .scc$seat_cluster, cluster_rho = .scc$cluster_rho, level_sd = .level_sd, sd_override = harness_sw_net_sd(size_sd_apply(SD_OVR, shares, TGT, .level_sd, .lm(shares)), .swd, shares, .level_sd, .lm(shares), psd, TGT, "BNW"), level_mult = .lm(shares), shares, fm, party_sd = psd, statewide_draws = .swd, seat_sd = sp$sd_within * SEAT_SD_MULT,
                              breakout_p = .bo$p, breakout_q = .bo$q, coalition_split = coalition_split_args(TGT, rownames(shares)), error_q = error_dist_args(TGT, colnames(shares)),
                              n_sims = N_SIMS, smooth = SMOOTH, seed = SEED, party_cor = PARTY_COR,
                              shrink = SHRINK, standing_floor = STANDING_FLOOR, override_smooth = OVERRIDE_SMOOTH, flow_cor_rho = FLOW_COR_RHO, conditional_override = .htv_ov, conditional_override_sd = attr(.htv_ov, "sd"),
                              fallback_smooth = FB_SMOOTH, shrink_k = SHRINK_K, flow_sd = FLOW_SD,
                              surge_h = surge_arg, surge_party = surge_party_arg,
                                surge_from_zero = identical(Sys.getenv("AUSPOL_SURGE_FROM_ZERO", "0"), "1"), surge_mu = surge_mu_arg, surge_sd = surge_sd_arg,
                              exhaust = EXHAUST_ARG, engine = SIM_ENGINE)

# OUR OWN final-two scenario frequencies -- see tcp_scenarios(). Pete asked
# 2026-09-16 whether we track how often a seat lands on each possible
# head-to-head; simulate_seat_contests() already computes this per draw and
# every harness discarded it. Written per pair so build_aef_tcp.R-style
# tooling can compare against AEF's own seatTcpScenarios.
.scen <- tcp_scenarios(sim)
if (!is.null(.scen) && nrow(.scen)) {
  fwrite(.scen, file.path("output", sprintf("backtest-%s-ourtcp%s.csv", TGT, CAL_TAG)))
  cat(sprintf("BT2t  wrote %d seat/scenario rows to backtest-%s-ourtcp%s.csv
",
              nrow(.scen), TGT, CAL_TAG))
} else {
  # NOT silent. No file AND no message is indistinguishable from this
  # script never having run for the pair -- the gap the data-registry
  # discipline exists to make visible.
  cat(sprintf("BT2t! tcp_scenarios() returned no rows for %s -- ourtcp CSV NOT written
", TGT))
}
cat(sprintf("BT5e  engine %s | surge recipient fell back: %d class(es) absent, %d seat-draws at zero share\n", sim$engine, sim$surge_recipient_fallback, sim$surge_recipient_fallback_draws))
wp <- as.data.table(sim$win_prob)

sc <- merge(data.table(seat = names(truth), actual = unname(truth))[seat %in% keep],
            wp, by = "seat", all.x = TRUE, allow.cartesian = TRUE)
# A party absent from win_prob won zero draws; that is a real zero, not missing.
p_actual <- sc[party == actual, .(seat, p = prob)]
allseats <- data.table(seat = keep)
p_actual <- merge(allseats, p_actual, by = "seat", all.x = TRUE)
p_actual[is.na(p), p := 0]
pred <- wp[, .SD[which.max(prob)], by = seat][, .(seat, pred = party, pred_p = prob)]
# COVERAGE, ASSERTED. This merge is an inner join, and the 2019 baseline matrix
# has no row for a seat that did not exist in 2019 -- the 2021 redistribution
# created five. Without this check the script prints "scored 88 seats" with
# nothing to compare it to, and every metric below is computed on 94.6% of the
# chamber with no note of which seats went or why.
res <- merge(p_actual, pred, by = "seat")
missing_seats <- setdiff(names(truth), res$seat)
if (length(missing_seats)) {
  cat(sprintf("BT3b %d of %d seats have no 2019 baseline and are NOT scored: %s
",
              length(missing_seats), length(truth),
              paste(sort(missing_seats), collapse = ", ")))
}
if (length(missing_seats) > 6L) {
  stop("Only ", nrow(res), " of ", length(truth), " seats could be scored. The ",
       "2021 redistribution accounts for five; more than that means the seat ",
       "names stopped matching, not that the chamber changed.")
}
res <- merge(res, data.table(seat = names(truth), actual = unname(truth)), by = "seat")

cat(sprintf("\nBT4  scored %d seats\n", nrow(res)))
cat(sprintf("BT4  winner accuracy: %d of %d (%.1f%%)\n",
            sum(res$pred == res$actual), nrow(res),
            100 * mean(res$pred == res$actual)))
cat(sprintf("BT5  Brier (on the party that won): %.4f\n", mean((1 - res$p)^2)))
eps <- 1e-6
nom_zero_assert_late(shares, .nz_cells)  # "late" order only: a zeroed cell must still be 0 at the write
.rr <- seat_share_rmse(shares, fp_tgt, prelift = NIL_LOG)  # the second metric: point-estimate seat-share RMSE vs actual
cat(sprintf("BT5r  seat-share RMSE %.3f | MAE %.3f | by class %s | %d seats%s\n", .rr$rmse, .rr$mae,
            paste(sprintf("%s=%.2f", names(.rr$by_class), .rr$by_class), collapse = " "),
            .rr$n_seats, if (.rr$n_dropped) sprintf(" (%d unmatched dropped)", .rr$n_dropped) else ""))
cat(sprintf("BT5  mean log score: %.4f  (worse = more confident misses)\n",
            -mean(log(pmax(res$p, eps)))))
cat(sprintf("BT5  seats where the winner got < 5%% from us: %d\n", sum(res$p < 0.05)))
# ONE SUMMARY LINE IN THE SAME SHAPE AS EVERY OTHER HARNESS (BF2/BV2/BQ2/BS2/BW2).
# Coded BT4s, not BT2: BT2 already labels the by-election truth notes above, and
# CLAUDE.md records a case where one code meaning two things broke a grep.
# All three numbers were already printed, but spread over three lines and with
# log loss called "mean log score" -- so a grep for "log" across the six harness
# logs returns nothing for New South Wales, and scripts/pool_backtests.R was the
# only way to read its primary metric. Cost: this comparison was nearly reported
# with New South Wales missing.
cat(sprintf("BT4s %s: accuracy %d/%d (%.1f%%) | Brier %.4f | log %.4f\n",
            TGT, sum(res$pred == res$actual), nrow(res),
            100 * mean(res$pred == res$actual), mean((1 - res$p)^2),
            -mean(log(pmax(res$p, eps)))))
z <- data.frame(y = as.integer(res$pred == res$actual),
                lo = stats::qlogis(pmin(pmax(res$pred_p, eps), 1 - eps)))
if (length(unique(z$y)) > 1) {
  cat(sprintf("BT6  calibration slope on the argmax call: %.3f\n",
              stats::coef(stats::glm(y ~ lo, data = z, family = stats::binomial()))[["lo"]]))
}
res[, bin := cut(pred_p, c(0, .6, .7, .8, .9, .95, 1), include.lowest = TRUE)]
cat("BT6  reliability of the argmax call\n")
print(res[, .(n = .N, predicted = round(mean(pred_p), 3),
              observed = round(mean(pred == actual), 3)), by = bin][order(bin)])
cat("\nBT7  misses, worst first\n")
print(res[pred != actual][order(p)][, .(seat, we_said = pred,
                                        our_p = round(pred_p, 3),
                                        actual, p_we_gave_it = round(p, 3))])
# How much of the damage is independents? NSW 2023 elected NINE, and this
# model can barely elect any -- a defect already recorded but never costed.
cat("
BT8  with and without the seats an independent won
")
for (lab in c("all seats", "excluding IND wins")) {
  d <- if (lab == "all seats") res else res[actual != "IND"]
  z2 <- data.frame(y = as.integer(d$pred == d$actual),
                   lo = stats::qlogis(pmin(pmax(d$pred_p, eps), 1 - eps)))
  sl <- if (length(unique(z2$y)) > 1)
    stats::coef(stats::glm(y ~ lo, data = z2, family = stats::binomial()))[["lo"]] else NA_real_
  cat(sprintf("     %-20s n %2d | accuracy %.1f%% | Brier %.4f | slope %s
",
              lab, nrow(d), 100 * mean(d$pred == d$actual),
              mean((1 - d$p)^2),
              if (is.finite(sl)) sprintf("%.3f", sl) else "n/a"))
}
cat(sprintf("BT8  independents won %d of %d scored seats; we gave them a mean %.3f
",
            sum(res$actual == "IND"), nrow(res),
            mean(res[actual == "IND", p])))

fwrite(res[order(seat)], file.path("output", sprintf("backtest-%s%s.csv", TGT, CAL_TAG)))
fwrite(data.table(pair = TGT, as.data.table(sim$totals)), file.path("output", sprintf("backtest-%s-totals%s.csv", TGT, CAL_TAG)))
# THE FULL PER-SEAT PER-PARTY PROBABILITY TABLE. `wp` has existed in memory
# since line 901 and was thrown away at the last step, so "did we give anyone
# else a chance?" could not be answered without a fresh run -- the same loss
# the Queensland harness records at its own equivalent line. Emitted here for
# parity with fed/sa/qld, which already write it; without it NSW is invisible
# to any emergence analysis, and nsw2019 is the corpus's worst emergence
# (the Shooters won 3 seats against a simulated 0.0 +/- 0.21).
.full <- merge(wp[, .(seat, party, prob)],
               data.table(seat = names(truth), actual = unname(truth)),
               by = "seat", all.x = TRUE)
.full[, is_actual := party == actual]
setorder(.full, seat, -prob)
fwrite(.full, file.path("output", sprintf("backtest-%s-allprobs%s.csv", TGT, CAL_TAG)))
cat(sprintf("BT9  wrote the full probability table: %d rows, %d seats, %d parties
",
            nrow(.full), uniqueN(.full$seat), uniqueN(.full$party)))
# PERSIST THE POINT ESTIMATE, not just the aggregate RMSE -- see fed's
# equivalent line, 2026-09-09.
#
# xgb_primary_on RECORDS WHETHER pred_share BELOW IS CIRCULAR -- see
# backtest_candidate_sa.R's equivalent line for the full explanation.
# pool_sharedetail.R refuses to pool a file with this column at 1.
fwrite(as.data.table(.rr$detail)[, `:=`(pair = TGT,
       xgb_primary_on = as.integer(identical(Sys.getenv("AUSPOL_XGB_PRIMARY", "0"), "1")))],
       file.path("output", sprintf("backtest-%s-sharedetail%s.csv", TGT, CAL_TAG)))
# NAME THE FILE ACTUALLY WRITTEN, not the untagged name. Same fix as in
# backtest_candidate_sa.R: a hardcoded filename in the log defeats the tag that
# exists to stop an arm overwriting the baseline it is compared against.
cat(sprintf("\nWrote output/backtest-%s%s.csv and its totals\n", TGT, CAL_TAG))
