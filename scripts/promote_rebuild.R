# PROMOTE THE LAST rebuild_forecasts.sh RUN: the production models it trained
# and the backtests it scored become the shipped set, with a manifest that
# names the git SHA and the pooled number. scripts/publish_shipped_release.R
# then uploads them to the `shipped-models` GitHub release, which the daily
# forecast workflow (.github/workflows/forecast.yaml) downloads.
#
# WHY (2026-09-19): the daily live forecast was found running on models
# promoted 2026-09-11 while the code on main was eight days and ~40 commits
# ahead -- every fix shipped through the AEF-7 ledger that week (as-at models,
# major-party slope tiers, how-to-vote cards, by-elections) was in the code
# and not in the models the job downloaded. scripts/promote_arm.R promotes
# the OLD `_pfrun/p1f1_s*` arm layout; the rebuild driver is the production
# recipe now, so this is its promotion step. Same MANIFEST.json shape.
#
# Refuses when: pooled-backtest.csv is older than the newest model file
# (the numbers would not describe these models), a known pair is missing, or
# a model file is absent. Emits PA* codes like promote_arm.R.
options(auspol.root = normalizePath("."))
suppressMessages(library(data.table))
suppressMessages(devtools::load_all(quiet = TRUE))
OUT <- "output"; SHIP <- file.path(OUT, "shipped")
source("scripts/published_flags.R")

# candidacies.csv ships with the models: build_candidacies.R needs raw
# commission files CI never fetches, so without this asset the live forecast
# on CI ran with EVERY candidate-identity mechanism off (found 2026-09-19 in
# the failed daily run's log: "candidate_returns() needs output/candidacies.csv").
# It is NOT a trained model, so it is kept out of the staleness comparison
# below (review gate): build_candidacies.R runs on its own schedule, and a
# fresh candidacies.csv must not make the scoreboard look older than the models.
# Seed-ensemble members ship with the main model when the manifest lists any.
.ens <- if (file.exists(file.path("output", "xgb-primary-v6-final-ensemble.json")))
  jsonlite::fromJSON(readLines(file.path("output", "xgb-primary-v6-final-ensemble.json"), warn = FALSE)) else character(0)
.simp_f <- file.path("output", "xgb-primary-v6-final-simplex.json")
.simp <- if (file.exists(.simp_f)) {
  .sm <- tryCatch(jsonlite::fromJSON(.simp_f)$members, error = function(e) character(0))
  c("xgb-primary-v6-final-simplex.json", as.character(.sm))
} else character(0)
.lnpr <- if (file.exists(file.path("output", "xgb-primary-v6-final-lnp-ridge.json")))
  "xgb-primary-v6-final-lnp-ridge.json" else character(0)
trained <- unique(c("xgb-primary-v6-final.model", "xgb-primary-v6-final-cols.json",
                    "xgb-primary-v6-final-ensemble.json"[length(.ens) > 0], setdiff(.ens, "xgb-primary-v6-final.model"),
                    .simp, .lnpr,
                    "xgb-flows-v1-final.model", "xgb-flows-v1-final-cols.json", "xgb-flows-v1-features.csv"))
# Time-forward flow trees (AUSPOL_FLOW_TF, shipped 2026-10-12): the live forecast
# reads the tagged vic2026 model, and validate_flow_arm() refuses to start without
# the manifest, so both ship with the models (rebuild stage 4c writes them).
.ftf <- function(n) { v <- Sys.getenv(n, ""); if (nzchar(v)) v else as.character(PUBLISHED_FLAGS[[n]]) }
if (identical(.ftf("AUSPOL_FLOW_TF"), "1")) {
  .tag <- .ftf("AUSPOL_FLOW_MODEL_TAG")
  if (!nzchar(.tag)) stop("AUSPOL_FLOW_TF=1 with no AUSPOL_FLOW_MODEL_TAG")
  # nsw2027 too: the daily job runs fit_seats_full.R for it when AUSPOL_PUBLISH_NSW2027 is on.
  trained <- c(trained, sprintf("xgb-flows-v1-%s-asat-%s.model", .tag, c("vic2026", "nsw2027")),
               sprintf("xgb-flows-%s-asat-manifest.csv", .tag))
}
# The live seat-swing port's inputs (AUSPOL_SEAT_SWING_PORT=2): its sources are
# a local booth transpose and seat TPP estimates CI never builds, so the
# coefficient and per-seat federal swing ship as a table.
invisible(seat_swing_port_table("vic2026", write = TRUE))
# Same for the seat-poll blend (v50): its poll file and forecasts table are local.
invisible(seat_poll_blend_table("vic2026", write = TRUE))
# Mode 3 (AUSPOL_SEAT_POLL_BLEND=3): primary and two-party gaps, jointly fitted weights.
# Off-by-default arms: their tables ship only when their switch is on, so a
# missing input for an arm that is off cannot abort a publish (review 2026-09-30).
.arm_tables <- character(0)
# The environment wins; otherwise the published value (this script sources the
# flags but does not apply them).
.flag <- function(n) { v <- Sys.getenv(n, ""); if (nzchar(v)) v else as.character(PUBLISHED_FLAGS[[n]]) }
if (identical(.flag("AUSPOL_SEAT_POLL_BLEND"), "3")) { invisible(seat_poll_joint_table("vic2026", write = TRUE)); .arm_tables <- c(.arm_tables, "seat-poll-joint-vic2026.csv") }
# And the leader-seat bonus (AUSPOL_LEADER_SEAT): its bonus is fitted on the local forecasts table.
invisible(leader_seat_table("vic2026", write = TRUE))
# And the departed-member blend (AUSPOL_DEPARTED_FED): federal-booth primaries and weights.
if (.flag("AUSPOL_DEPARTED_FED") %in% c("1", "gap")) { invisible(departed_fed_table("vic2026", write = TRUE, mode = .flag("AUSPOL_DEPARTED_FED"))); .arm_tables <- c(.arm_tables, "departed-fed-vic2026.csv") }
# And the Senate One Nation table (AUSPOL_ONP_ORDER=senate): the daily run has
# no AEC Senate booths, so it reads Victoria's district Senate shares and the
# curve from this file (written by scripts/build_onp_senate.R).
if (.flag("AUSPOL_ONP_ORDER") %in% c("senate", "senate_rank")) {   # senate_rank reads its senate_pct column
  if (!file.exists(file.path(OUT, "onp-senate-vic2026.csv"))) stop("AUSPOL_ONP_ORDER=", .flag("AUSPOL_ONP_ORDER"), " but output/onp-senate-vic2026.csv is missing -- run scripts/build_onp_senate.R")
  .arm_tables <- c(.arm_tables, "onp-senate-vic2026.csv")
}
# And One Nation's seat model (AUSPOL_ONP_ALLOC=model, 23 Nov 2026): fitted at run time on earlier elections' Senate
# shares by division and Year 12 completion, which the daily run cannot build; its first run stopped without them.
if (identical(.flag("AUSPOL_ONP_ALLOC"), "model")) {
  .onp_model_tables <- c("census-features.csv", "senate-by-division-class.csv", "senate-onp-by-district.csv", "senate-by-district-class.csv")
  for (.f in .onp_model_tables)
    if (!file.exists(file.path(OUT, .f))) stop("AUSPOL_ONP_ALLOC=model but output/", .f, " is missing")
  .arm_tables <- c(.arm_tables, .onp_model_tables)
}
# And the Senate geography features (AUSPOL_XGB_SENATE=1): Victoria's slice of
# the district Senate table, which the daily run reads in place of the AEC files.
if (.flag("AUSPOL_XGB_SENATE") %in% c("1", "minor", "dev")) {
  .sd <- data.table::fread(file.path(OUT, "senate-by-district-class.csv"), showProgress = FALSE)
  .sdv <- .sd[.sd$region == "vic" & .sd$cycle == 2026]
  if (data.table::uniqueN(.sdv$district) != 88L) stop("senate-by-district-class.csv has ", data.table::uniqueN(.sdv$district), " vic2026 districts, not 88")
  data.table::fwrite(.sdv, file.path(OUT, "senate-vic2026.csv"))
  .arm_tables <- c(.arm_tables, "senate-vic2026.csv")
}
# And the endorsement table (AUSPOL_XGB_ENDORSE=1): small, shipped whole.
if (identical(.flag("AUSPOL_XGB_ENDORSE"), "1")) {
  if (!file.exists(file.path(OUT, "endorsement-features.csv"))) stop("AUSPOL_XGB_ENDORSE=1 but output/endorsement-features.csv is missing")
  .arm_tables <- c(.arm_tables, "endorsement-features.csv")
}
# And the departed-independent rate table (AUSPOL_DEPARTED_SUCCESSOR, R/departed_successor.R):
# fit_seats_full.R stops without it, so it must travel with the models.
if (!.flag("AUSPOL_DEPARTED_SUCCESSOR") %in% c("", "0")) {
  .ds_f <- if (identical(.flag("AUSPOL_DEPARTED_SUCCESSOR"), "sitting")) "departed-sitting-rates.csv" else "departed-successor-rates.csv"
  if (!file.exists(file.path(OUT, .ds_f))) stop("AUSPOL_DEPARTED_SUCCESSOR is on but output/", .ds_f, " is missing -- run scripts/fit_departed_successor_rates.R")
  .arm_tables <- c(.arm_tables, .ds_f)
}
# And the upset-insurance eps table (AUSPOL_UPSET_FLOOR=1).
if (identical(.flag("AUSPOL_UPSET_FLOOR"), "1")) {
  if (!file.exists(file.path(OUT, "upset-floor-eps.csv"))) stop("AUSPOL_UPSET_FLOOR=1 but output/upset-floor-eps.csv is missing")
  .arm_tables <- c(.arm_tables, "upset-floor-eps.csv")
}
# And the seat-size spread table (AUSPOL_SIZE_SD=1, R/size_sd.R): fit_seats_full.R stops without it.
if (identical(.flag("AUSPOL_SIZE_SD"), "1")) {
  if (!file.exists(file.path(OUT, "spread-by-size.csv"))) stop("AUSPOL_SIZE_SD=1 but output/spread-by-size.csv is missing -- run scripts/fit_spread_by_size.R")
  .arm_tables <- c(.arm_tables, "spread-by-size.csv")
}
# And the empirical error quantiles (AUSPOL_ERROR_DIST=1): error_dist_args() stops without them.
if (identical(.flag("AUSPOL_ERROR_DIST"), "1")) {
  if (!file.exists(file.path(OUT, "error-quantiles.csv"))) stop("AUSPOL_ERROR_DIST=1 but output/error-quantiles.csv is missing -- run scripts/fit_error_distribution.R")
  .arm_tables <- c(.arm_tables, "error-quantiles.csv")
}
# And the strictly time-forward level_sd table (AUSPOL_LEVEL_SD_TF=1): level_sd_for() stops without it.
if (identical(.flag("AUSPOL_LEVEL_SD_TF"), "1")) {
  if (!file.exists(file.path(OUT, "level-sd-tf.csv"))) stop("AUSPOL_LEVEL_SD_TF=1 but output/level-sd-tf.csv is missing -- run scripts/fit_level_sd_tf.R")
  .arm_tables <- c(.arm_tables, "level-sd-tf.csv")
}
# And the seat-composition spread table (AUSPOL_COMPOSITION_SD=1): size_sd_apply() stops without it.
if (identical(.flag("AUSPOL_COMPOSITION_SD"), "1")) {
  if (!file.exists(file.path(OUT, "spread-by-composition.csv"))) stop("AUSPOL_COMPOSITION_SD=1 but output/spread-by-composition.csv is missing -- run scripts/fit_spread_by_composition.R")
  .arm_tables <- c(.arm_tables, "spread-by-composition.csv")
}
# And the booth features (AUSPOL_XGB_BOOTH=1): Victoria 2026's slice.
if (identical(.flag("AUSPOL_XGB_BOOTH"), "1")) {
  .bt <- data.table::fread(file.path(OUT, "booth-features.csv"), showProgress = FALSE)
  .btv <- .bt[.bt$pair == "vic2026"]
  if (data.table::uniqueN(.btv$seat) < 80L) stop("booth-features.csv has ", data.table::uniqueN(.btv$seat), " vic2026 seats -- rerun scripts/build_booth_features.py")
  data.table::fwrite(.btv, file.path(OUT, "booth-features-vic2026.csv"))
  .arm_tables <- c(.arm_tables, "booth-features-vic2026.csv")
}
# And the council history (AUSPOL_XGB_COUNCIL=1): Victoria 2026's candidates
# only, which the daily run reads in place of every state's council results.
if (identical(.flag("AUSPOL_XGB_COUNCIL"), "1")) {
  .ch <- data.table::fread(file.path(OUT, "council-history.csv"), showProgress = FALSE)
  .chv <- .ch[.ch$election == "vic2026"]
  if (!nrow(.chv) || !any(toupper(as.character(.chv$council_elected)) == "TRUE"))
    stop("council-history.csv has no vic2026 councillors -- rerun scripts/build_council_history.py")
  data.table::fwrite(.chv, file.path(OUT, "council-history-vic2026.csv"))
  .arm_tables <- c(.arm_tables, "council-history-vic2026.csv")
}
# And the salience corpus with its vic2026 rows (scripts/link_vic2026_salience.R, 12 Nov 2026):
# governed_population() and the live xgb salience features read it (DS3b needs surge-v2, off). The daily run
# had no copy, so every Victorian candidate ran at the no-salience defaults (XG5!). Shipped whole
# (~0.8 MB); the live forecast reads only its vic2026 rows.
# Stops rather than warns (review 12 Nov): a publish without these rows ships a forecast with no salience while
# every step reports success, and leaves whatever older salience asset is on the release in use.
.sv_f <- file.path(OUT, "salience-v6.csv"); .vj_f <- file.path(OUT, "vic2026-salience-jump.csv")
if (!file.exists(.sv_f)) stop("PRS1! ", .sv_f, " is missing -- the published forecast would run WITHOUT candidate salience")
.sv <- data.table::fread(.sv_f, showProgress = FALSE)
.sv_n <- sum(.sv$election == "vic2026")
if (.sv_n == 0L)
  stop("PRS1! output/salience-v6.csv has no vic2026 rows -- the published forecast would run WITHOUT candidate salience ",
       "(run scripts/build_vic2026_salience_jump.R, then scripts/link_vic2026_salience.R)")
# Which snapshot the rows came from: the jump file the link step read. Printed so a stale snapshot is visible at the
# publish, and refused when the jump file is newer than the corpus (a refreshed snapshot that was never linked).
if (!file.exists(.vj_f)) stop("PRS1! ", .vj_f, " is missing, so the vic2026 salience rows cannot be dated")
.vj_to <- unique(data.table::fread(.vj_f, showProgress = FALSE)$snapshot_to)
if (file.mtime(.vj_f) > file.mtime(.sv_f))
  stop("PRS1! ", .vj_f, " (snapshot to ", paste(.vj_to, collapse = ","), ") is newer than salience-v6.csv -- rerun scripts/link_vic2026_salience.R")
cat(sprintf("PRS1  salience-v6.csv ships with %d vic2026 rows, snapshot to %s\n", .sv_n, paste(.vj_to, collapse = ",")))
.arm_tables <- c(.arm_tables, "salience-v6.csv")
# And the demographic correction (AUSPOL_DEMO_RESID=2): its per-seat Labor and
# Greens adjustments, since the daily run has neither census features nor the
# forecasts table. Placeholder shares: only the adjustments are kept.
.csf <- data.table::fread(file.path(OUT, "census-features.csv"), showProgress = FALSE)
.v26 <- unique(.csf$seat[.csf$pair == "vic2026"])
if (!length(.v26)) stop("census-features.csv has no vic2026 seats: the demographic table cannot be written")
# Labor's early-share shift (AUSPOL_DEMO_RESID_EARLY) rides in the same table. A missing or stale input used to mean
# only a DRE0! line and a table WITHOUT the shift, so the published forecast would silently lack what stage 6 used
# (review, 2026-11-24): the switch is passed explicitly, the input is required, and the shift must announce itself.
.es_flag <- .flag("AUSPOL_DEMO_RESID_EARLY")
if (!identical(.es_flag, "0")) {
  .esf <- file.path(OUT, "prev-early-share.csv")
  if (!file.exists(.esf)) stop("AUSPOL_DEMO_RESID_EARLY=", .es_flag, " but ", .esf, " is missing -- run scripts/early_vote_panel.R then scripts/build_prev_early_share.R")
  .est <- data.table::fread(.esf, showProgress = FALSE)
  if (sum(.est$pair == "vic2026") < 80L) stop("prev-early-share.csv has ", sum(.est$pair == "vic2026"), " vic2026 seats -- rerun scripts/build_prev_early_share.R")
  if (file.mtime(.esf) < file.mtime(file.path(OUT, "candidacies.csv")))
    stop("prev-early-share.csv is older than candidacies.csv -- rerun scripts/early_vote_panel.R then scripts/build_prev_early_share.R")
}
# The independents' vote-type shift (AUSPOL_VOTE_TYPE_FEAT, R/vote_type_adjust.R) rides in the same table, under the
# same rules: the switch passed explicitly, the input required, the shift announcing itself. It only shifts seats where
# an independent stands, so the placeholder matrix carries an IND column that is non-zero exactly there (vic2026
# candidates in candidacies.csv).
.vt_flag <- .flag("AUSPOL_VOTE_TYPE_FEAT")
.dr_m <- matrix(50, length(.v26), 2, dimnames = list(.v26, c("ALP", "GRN")))
if (!identical(.vt_flag, "0")) {
  .vtf <- withr::with_envvar(c(AUSPOL_VOTE_TYPE_FILE = .flag("AUSPOL_VOTE_TYPE_FILE")), vote_type_path())
  if (!file.exists(.vtf)) stop("AUSPOL_VOTE_TYPE_FEAT=", .vt_flag, " but ", .vtf, " is missing -- run scripts/build_prev_vote_type_share.R")
  .vtt <- data.table::fread(.vtf, showProgress = FALSE)
  if (sum(.vtt$pair == "vic2026") < 80L) stop(basename(.vtf), " has ", sum(.vtt$pair == "vic2026"), " vic2026 seats -- rerun scripts/build_prev_vote_type_share.R")
  .cand26 <- data.table::fread(file.path(OUT, "candidacies.csv"), select = c("election", "seat", "party"), showProgress = FALSE)
  .ind26 <- unique(.cand26$seat[.cand26$election == "vic2026" & .cand26$party == "IND"])
  if (!length(.ind26)) stop("candidacies.csv lists no vic2026 independent: the vote-type shift would have nowhere to act")
  .dr_m <- cbind(.dr_m, IND = ifelse(.v26 %in% .ind26, 10, 0))
}
.dr_log <- utils::capture.output(withr::with_envvar(c(AUSPOL_DEMO_RESID = "2", AUSPOL_DEMO_RESID_EARLY = .es_flag,
                                                      AUSPOL_VOTE_TYPE_FEAT = .vt_flag,
                                                      AUSPOL_VOTE_TYPE_FILE = .flag("AUSPOL_VOTE_TYPE_FILE")),
  demographic_residual_apply(.dr_m, "vic2026", write_table = TRUE)))
cat(.dr_log, sep = "\n")
if (identical(.es_flag, "1") && !any(grepl("^DRE1 vic2026: Labor early-share shift ON", .dr_log)))
  stop("AUSPOL_DEMO_RESID_EARLY=1 but the vic2026 demographic table was written WITHOUT Labor's early-share shift (no DRE1 ... ON line)")
if (identical(.vt_flag, "1") && !any(grepl("^VTF1 vic2026 IND vote-type shift ON", .dr_log)))
  stop("AUSPOL_VOTE_TYPE_FEAT=1 but the vic2026 demographic table was written WITHOUT the independents' vote-type shift (no VTF1 ... ON line)")
# NEW SOUTH WALES 2027 (AUSPOL_PUBLISH_NSW2027=1, off by default so Victoria's
# promotion is unchanged until Pete turns NSW on; plans/nsw2027-itg-scope-2026-10-08.md).
# The same per-target tables as Victoria above, written for nsw2027, plus the two
# NSW election files fit_seats_full.R reads: the forecast workflow cannot fetch
# them (pastvtr.elections.nsw.gov.au serves the GitHub runner a non-workbook,
# forecast.yaml "Fetch election results"), so they travel on the release.
.nsw_tables <- character(0)
# Read through .flag(), so a plain publish follows published_flags.R: the daily
# job's NSW step is gated on the repository variable of the same name, and a
# publish that skipped these tables left that step on 2026-10-10's (found 2026-10-14).
if (identical(.flag("AUSPOL_PUBLISH_NSW2027"), "1")) {
  invisible(seat_swing_port_table("nsw2027", write = TRUE))
  invisible(seat_poll_blend_table("nsw2027", write = TRUE))
  invisible(leader_seat_table("nsw2027", write = TRUE))
  .csf_n <- data.table::fread(file.path(OUT, "census-features.csv"), showProgress = FALSE)
  .n27 <- unique(.csf_n$seat[.csf_n$pair == "nsw2027"])
  if (length(.n27) != 93L) stop("census-features.csv has ", length(.n27), " nsw2027 seats, not 93 -- rerun scripts/build_census_features_vintage.R")
  invisible(withr::with_envvar(c(AUSPOL_DEMO_RESID = "2"), demographic_residual_apply(
    matrix(50, length(.n27), 2, dimnames = list(.n27, c("ALP", "GRN"))), "nsw2027", write_table = TRUE)))
  .nsw_tables <- c("seat-swing-port-nsw2027.csv", "seat-poll-blend-nsw2027.csv", "leader-seat-nsw2027.csv", "demo-resid-nsw2027.csv")
  if (identical(.flag("AUSPOL_XGB_COUNCIL"), "1")) {
    .chn <- data.table::fread(file.path(OUT, "council-history.csv"), showProgress = FALSE)
    .chn <- .chn[.chn$election == "nsw2027"]
    if (!nrow(.chn) || !any(toupper(as.character(.chn$council_elected)) == "TRUE"))
      stop("council-history.csv has no nsw2027 councillors -- rerun scripts/build_lga_district_overlap.R then scripts/build_council_history.py")
    data.table::fwrite(.chn, file.path(OUT, "council-history-nsw2027.csv"))
    .nsw_tables <- c(.nsw_tables, "council-history-nsw2027.csv")
  }
  # AUSPOL_ONP_ORDER=senate_rank: the daily job has no Senate table for nsw2027 (its
  # shares live in senate-by-district-class.csv), so fit_seats_full.R reads this slice.
  if (.flag("AUSPOL_ONP_ORDER") %in% c("senate", "senate_rank")) {
    .osn <- onp_senate_key(.n27, "nsw2027")
    if (is.null(.osn) || anyNA(.osn)) stop("no nsw2027 Senate One Nation share for: ", paste(utils::head(.n27[is.na(.osn)], 8), collapse = ", "), " -- rerun scripts/build_senate_by_district.R")
    data.table::fwrite(data.table::data.table(seat = .n27, senate_pct = unname(.osn)), file.path(OUT, "onp-senate-nsw2027.csv"))
    .nsw_tables <- c(.nsw_tables, "onp-senate-nsw2027.csv")
  }
  for (.f in c("nswec-2023-nsw-firstprefs.csv", "nswec-nsw-transfers.csv")) {
    .src <- file.path(election_data_path(), .f)
    if (!file.exists(.src)) stop("AUSPOL_PUBLISH_NSW2027=1 but ", .src, " is missing -- run scripts/fetch_preferences_nsw.R")
    file.copy(.src, file.path(OUT, .f), overwrite = TRUE)
    .nsw_tables <- c(.nsw_tables, .f)
  }
  cat(sprintf("PA7  nsw2027 tables: %s\n", paste(.nsw_tables, collapse = ", ")))
}
# The Lib/Nat split's Coalition-to-Coalition rate is fitted from every earlier
# exclusion, and the runner fetches only some transfers files (its f came from
# 5 Victorian exclusions, not 204, on 2026-10-17). Ship the rows; the workflow
# puts them in external/elections/, where they are the only source.
if (identical(.flag("AUSPOL_COALITION_SPLIT"), "1")) {
  .cse <- coalition_split_transfers()
  if (!grepl("transfers files$", attr(.cse, "src")) || nrow(.cse) == 0L)
    stop("coalition-split-events.csv must be built from the local transfers files, got: ", attr(.cse, "src"))
  data.table::fwrite(.cse, file.path(OUT, "coalition-split-events.csv"))
  cat(sprintf("PA8  coalition-split-events.csv: %d rows from %s, %d elections\n", nrow(.cse), attr(.cse, "src"),
              data.table::uniqueN(.cse$election)))
  .arm_tables <- c(.arm_tables, "coalition-split-events.csv")
}
models <- c(trained, "candidacies.csv", "seat-swing-port-vic2026.csv", "seat-poll-blend-vic2026.csv",
            "leader-seat-vic2026.csv", "demo-resid-vic2026.csv", .arm_tables, .nsw_tables)
mf <- file.path(OUT, models)
miss <- models[!file.exists(mf)]
if (length(miss)) stop("model file(s) missing -- run scripts/rebuild_forecasts.sh first: ", paste(miss, collapse = ", "))
pb_f <- file.path(OUT, "pooled-backtest.csv")
if (!file.exists(pb_f)) stop("output/pooled-backtest.csv missing -- run scripts/rebuild_forecasts.sh first")
newest_model <- max(file.mtime(file.path(OUT, trained)))
if (file.mtime(pb_f) < newest_model)
  stop(sprintf("pooled-backtest.csv (%s) is OLDER than the newest model (%s): the scoreboard does not describe these models. Rerun the rebuild.",
               format(file.mtime(pb_f), "%Y-%m-%d %H:%M"), format(newest_model, "%Y-%m-%d %H:%M")))
per <- fread(pb_f, showProgress = FALSE)
known <- vapply(all_election_pairs(), `[[`, character(1), "election")
missing <- setdiff(known, per$pair)
# Pairs the rebuild skips ON PURPOSE (AUSPOL_SKIP_PAIRS, default none since
# 2026-10-13; wa2021 was the one with no fittable poll trend) are not missing;
# the driver exports the same list.
skip <- trimws(strsplit(Sys.getenv("AUSPOL_SKIP_PAIRS", ""), ",")[[1]])
skip <- skip[nzchar(skip)]
if (length(intersect(missing, skip)))
  cat(sprintf("PA0  skipped by design (AUSPOL_SKIP_PAIRS), not required: %s\n",
              paste(intersect(missing, skip), collapse = ", ")))
missing <- setdiff(missing, skip)
if (length(missing) && !identical(Sys.getenv("AUSPOL_ALLOW_PARTIAL_PROMOTE", "0"), "1"))
  stop("refusing to promote: pair(s) absent from the scoreboard: ", paste(missing, collapse = ", "))
cat(sprintf("PA1  rebuild promotion: %d pairs scored, models newest %s\n", nrow(per), format(newest_model, "%Y-%m-%d %H:%M")))

# The scored win files and their sharedetail siblings, by the same rule the
# ledger uses (scripts/ledger_inputs.R): one harness run per pair.
source("scripts/ledger_inputs.R")
dir.create(SHIP, showWarnings = FALSE, recursive = TRUE)
unlink(list.files(SHIP, pattern = "^backtest-", full.names = TRUE))
copied <- 0L
for (pr in per$pair) for (kind in c("", "sharedetail")) {
  f <- tryCatch(run_file(pr, kind), error = function(e) NULL)
  if (!is.null(f) && file.exists(f)) { file.copy(f, file.path(SHIP, basename(f)), overwrite = TRUE); copied <- copied + 1L }
}
cat(sprintf("PA3  copied %d backtest file(s) to %s/\n", copied, SHIP))
file.copy(pb_f, file.path(SHIP, "pooled-backtest.csv"), overwrite = TRUE)
psd <- file.path(OUT, "pooled-sharedetail.csv")
if (file.exists(psd)) file.copy(psd, file.path(SHIP, "pooled-sharedetail.csv"), overwrite = TRUE)

ledger <- file.path(OUT, "aef7-ledger-summary.json")
ledger_summary <- if (file.exists(ledger)) jsonlite::fromJSON(ledger) else NULL
pooled_ll <- with(per, sum(logloss * n) / sum(n))
cat(sprintf("PA5  pooled seat log loss over %d seat-elections: %.4f (lower is better)%s\n", sum(per$n), pooled_ll,
            if (!is.null(ledger_summary)) sprintf(" | AEF-7 ledger: ours %.4f vs AEF %.4f", ledger_summary$seat_logloss$our, ledger_summary$seat_logloss$aef) else ""))
gitsha <- tryCatch(trimws(system2("git", c("rev-parse", "HEAD"), stdout = TRUE)), error = function(e) NA_character_)
.used_flags <- lapply(setNames(nm = names(PUBLISHED_FLAGS)), function(n) { v <- Sys.getenv(n, ""); if (nzchar(v)) v else as.character(PUBLISHED_FLAGS[[n]]) })
man <- list(
  promoted_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
  arm = "rebuild", rundir = "scripts/rebuild_forecasts.sh", seeds = 1L,
  git_sha = gitsha,
  pooled_seat_logloss_seed_averaged = round(pooled_ll, 6),
  pooled_seat_logloss_mean_of_seeds = round(mean(per$logloss), 6),
  pairs = nrow(per), seat_elections = sum(per$n), missing_pairs = missing,
  aef7 = ledger_summary,
  # The values the run USED: a switch set in the environment (a rebuild arm, e.g. AUSPOL_BYELECTION_PERSON=1 on
  # 23 Nov) overrides the file. Before 23 Nov this wrote the file's values, so the 23 Nov manifest said "0" for the
  # switch its trees were trained with at "1". rebuild_forecasts.sh exports every switch, so "set in the
  # environment" says nothing; `differs_from_file` names the switches whose used value is not the file's.
  flags = .used_flags,
  differs_from_file = as.list(names(.used_flags)[vapply(names(.used_flags), function(n) !identical(.used_flags[[n]], as.character(PUBLISHED_FLAGS[[n]])), logical(1))]),
  per_pair = lapply(seq_len(nrow(per)), function(i) list(pair = per$pair[i], n = per$n[i], logloss = round(per$logloss[i], 6), file = per$file[i])),
  models = data.frame(file = models, md5 = vapply(mf, function(p) as.character(tools::md5sum(p)), character(1)),
                      mtime = format(file.mtime(mf), "%Y-%m-%dT%H:%M:%S"), stringsAsFactors = FALSE))
writeLines(jsonlite::toJSON(man, auto_unbox = TRUE, pretty = TRUE, null = "null"), file.path(SHIP, "MANIFEST.json"))
cat(sprintf("PA6  wrote %s (git %s)\n", file.path(SHIP, "MANIFEST.json"), substr(gitsha, 1, 8)))
