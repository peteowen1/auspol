# Generate docs/MODEL-REGISTRY.md by SCANNING the harness scripts and the
# published forecast for every switch listed in published_flags.R.
#
# WHY THIS IS GENERATED AND NOT HAND-WRITTEN. Session notes have twice
# claimed "AUSPOL_SEED now works in every harness" when it did not (WA's was
# a hardcoded literal, found 2026-09-09 by grepping every switch by hand) and
# "AUSPOL_SEAT_SD_MULT was fixed" meaning the six harnesses, while the
# published forecast itself never read it at all. A hand-maintained parity
# claim goes stale exactly the way CLAUDE.md already documents for reference
# data -- this reads the actual scripts every time it runs.
#
# THE MATRIX IS MECHANICAL (does file X mention switch Y); the CLASSIFICATION
# of each gap -- intentional exclusion, dead/refused experiment, or a real
# open parity gap -- is a hand-maintained judgement call in CLASSIFY below and
# needs updating whenever a gap is closed or a new one is found. Getting the
# matrix right does not require trusting that judgement; the classification is
# there to save the next person from re-deriving it.
#
# Emits MR* codes.
options(auspol.root = normalizePath("."))
today <- as.character(Sys.Date())

FILES <- c(
  "fit_seats (published)" = "scripts/fit_seats_full.R",
  "fed" = "scripts/backtest_candidate_fed.R",
  "nsw" = "scripts/backtest_candidate_nsw.R",
  "qld" = "scripts/backtest_candidate_qld.R",
  "sa"  = "scripts/backtest_candidate_sa.R",
  "vic" = "scripts/backtest_candidate_vic.R",
  "wa"  = "scripts/backtest_candidate_wa.R"
)

pf <- readLines("scripts/published_flags.R", warn = FALSE)
switches <- sort(unique(regmatches(pf, regexpr("AUSPOL_[A-Z_0-9]+", pf))))
switches <- switches[nzchar(switches)]

# A MENTION IN A COMMENT IS NOT A READ, AND AUSPOL_X IS NOT AUSPOL_X_LIVE.
# Until 2026-10-23 present() was grepl(fixed = TRUE) over every line, so a
# comment naming a switch scored "yes" (audit F20: AUSPOL_MINOR_DEFECT_BASE_PRED
# in fit_seats_full.R while it was unwired), and AUSPOL_XGB_PRIMARY scored "yes"
# in fit_seats_full.R from mentions of AUSPOL_XGB_PRIMARY_LIVE/_OOF/_SD. Now the
# file goes through R's own parser: only string constants and symbols count
# (Sys.getenv("AUSPOL_X"), Sys.setenv(AUSPOL_X = ...), a "AUSPOL_X=1" command
# string), comments never do, and the name must end where the token's name
# ends. Fixture check below, before anything is scanned.
code_tokens <- local({
  cache <- list()
  function(file) {
    if (!is.null(cache[[file]])) return(cache[[file]])
    pd <- utils::getParseData(parse(file, keep.source = TRUE), includeText = TRUE)
    tok <- pd$text[pd$token %in% c("STR_CONST", "SYMBOL", "SYMBOL_SUB", "SYMBOL_FUNCTION_CALL")]
    cache[[file]] <<- tok
    tok
  }
})
mentions <- function(sw, file) {
  any(grepl(sprintf("(?<![A-Z0-9_])%s(?![A-Z0-9_])", sw), code_tokens(file), perl = TRUE))
}
present <- function(sw, file) {
  if (!file.exists(file)) return(NA)
  mentions(sw, file)
}

local({
  fx <- tempfile(fileext = ".R")
  writeLines(c("# AUSPOL_FX_COMMENT is only named here",
               "a <- Sys.getenv(\"AUSPOL_FX_READ\", \"0\")  # and AUSPOL_FX_TRAILING here",
               "Sys.setenv(",
               "  AUSPOL_FX_SET = \"1\")",
               "cmd <- \"AUSPOL_FX_CMD=1 Rscript x.R\"",
               "b <- Sys.getenv(\"AUSPOL_FX_LONG_LIVE\")"), fx)
  want <- c(AUSPOL_FX_COMMENT = FALSE, AUSPOL_FX_TRAILING = FALSE, AUSPOL_FX_READ = TRUE,
            AUSPOL_FX_SET = TRUE, AUSPOL_FX_CMD = TRUE, AUSPOL_FX_LONG = FALSE)
  got <- vapply(names(want), present, logical(1), file = fx)
  if (!identical(got, want))
    stop("MR0! present() fixture: ", paste(names(want)[got != want], collapse = ", "), " scored wrong")
  unlink(fx)
})

# Switches read inside a SHARED R/ function show "NO" in every entry point (the
# harnesses only call the function), which is not a gap. Until 2026-10-23 a
# hand list said which these were (and nothing read it); now every row carries
# the R/ files whose CODE reads the switch, found the same way as present().
R_FILES <- list.files("R", pattern = "\\.R$", full.names = TRUE)
r_readers <- function(sw) {
  hit <- R_FILES[vapply(R_FILES, function(f) mentions(sw, f), logical(1))]
  if (length(hit)) paste(basename(hit), collapse = ", ") else ""
}

# READING A SWITCH IS NOT RUNNING AT ITS PUBLISHED VALUE, and until 2026-09-14
# this file only asked the first question.
#
# backtest_candidate_fed.R and _nsw.R both do
#
#   if (!nzchar(Sys.getenv("AUSPOL_SALIENCE_EXPECTED", ""))) Sys.setenv(AUSPOL_SALIENCE_EXPECTED = "1")
#
# while published_flags.R ships that switch at "0". Both harnesses therefore
# score a clean "yes" for honouring it -- they do read it -- and then run at a
# value the published forecast does not. MODEL-REGISTRY.md went further and
# stated the arm was "off everywhere", which had been untrue since 2026-09-09.
#
# The scoping itself is deliberate (01c8e1c, "Ship arm C ... scoped to federal
# and NSW"). The defect was that the registry built to stop what-runs drifting
# from what-ships could not see it, because reachability and value are
# different questions. So ask the second one too.
forced_value <- function(sw, file) {
  if (!file.exists(file)) return(NA_character_)
  ln <- readLines(file, warn = FALSE)
  ln <- ln[!grepl("^\\s*#", ln)]            # a commented-out setenv is not wiring
  # COLLAPSED, not matched line by line. A call split across lines --
  #
  #   Sys.setenv(
  #     AUSPOL_SALIENCE_EXPECTED = "1"
  #   )
  #
  # has no single line carrying both the call and the assignment, so a
  # per-line match reports the switch as NOT forced while it plainly is, and
  # the registry then prints a clean "no harness forces a switch". That is the
  # same shape as the three incomplete check-code greps CLAUDE.md records --
  # a pattern anchored on something that happens to be adjacent today. Found
  # by review 2026-09-14; dry-run against a multi-line fixture below.
  one <- paste(ln, collapse = " ")
  pat <- sprintf("Sys\\.setenv\\(\\s*%s\\s*=\\s*[\"']([^\"']*)[\"']", sw)
  m <- regmatches(one, regexec(pat, one))
  hit <- Filter(function(x) length(x) == 2L, m)
  if (!length(hit)) {
    # A non-literal value (Sys.setenv(X = as.character(v)) or a do.call) is
    # forcing the switch to something this cannot read. Say so rather than
    # report "not forced", which is the answer that hides it.
    dyn <- sprintf("Sys\\.setenv\\(\\s*%s\\s*=\\s*[^\"')]", sw)
    if (grepl(dyn, one)) return("(non-literal)")
    if (grepl("do\\.call\\(\\s*Sys\\.setenv", one) &&
        grepl(sw, one, fixed = TRUE)) return("(via do.call)")
    return(NA_character_)
  }
  hit[[1]][2]
}

# The value published_flags.R ships, for comparison. Parsed from the same file
# the switch list came from, so the two cannot drift apart.
published_value <- function(sw) {
  pat <- sprintf("^\\s*%s\\s*=\\s*[\"']([^\"']*)[\"']", sw)
  m <- regmatches(pf, regexec(pat, pf))
  hit <- Filter(function(x) length(x) == 2L, m)
  if (!length(hit)) return(NA_character_)
  hit[[1]][2]
}

FORCED <- do.call(rbind, lapply(switches, function(sw) {
  pubv <- published_value(sw)
  do.call(rbind, lapply(names(FILES), function(h) {
    fv <- forced_value(sw, FILES[[h]])
    if (is.na(fv) || identical(fv, pubv)) return(NULL)
    data.frame(switch = sw, harness = h, forced = fv,
               published = if (is.na(pubv)) "(not in published_flags)" else pubv,
               stringsAsFactors = FALSE)
  }))
}))

M <- data.table::as.data.table(
  do.call(rbind, lapply(switches, function(sw) {
    c(switch = sw, vapply(FILES, function(f) if (present(sw, f)) "yes" else "NO", character(1)))
  }))
)
data.table::setnames(M, "switch", "switch")

# A GREP MATCH IS NOT FUNCTIONAL WIRING. AUSPOL_SALIENCE_SURGE_V2 matches in
# WA because a disclosure COMMENT names it ("surge-v2 ... has no wiring at
# all") -- the mechanical scan above would call this cell "yes" and hide the
# one gap this table most needs to catch. Cells named here are forced to a
# starred "yes*" (present in the file, NOT functionally wired) regardless of
# what the grep found, and always get an explained-section entry even if
# every other cell in the row is a clean "yes".
COMMENT_ONLY <- list(
  AUSPOL_SALIENCE_SURGE_V2 = "wa"
)
for (sw in names(COMMENT_ONLY)) {
  for (col in COMMENT_ONLY[[sw]]) M[switch == sw, (col) := "yes*"]
}

# HAND-MAINTAINED CLASSIFICATION of every non-universal switch, keyed by
# switch name. `note` explains every "NO" cell for that switch across the
# row; update this when a gap is fixed or a new one is found by rerunning
# this script and diffing its output.
CLASSIFY <- list(
  # ---- Added 2026-10-23: the 12 rows the parser scan (audit F20) turned non-universal. Each used to
  # score "yes" from a comment or from a longer switch's name. Nine are read by an R/ function every
  # entry point calls (traced two call levels from the reading function); three are real gaps.
  AUSPOL_BREAKOUT_MIX = "ARM (0), UNIVERSAL via R/: read by breakout_mix_args() (R/breakout_mix.R), which all seven entry points reach. The old 'yes' cells were comments.",
  AUSPOL_CROSS_SEAT_VOTE = "SHIPPED (1) 2026-10-06, UNIVERSAL via R/: read inside personal_prior_vote() (R/candidate_returns.R), which all seven entry points reach. The old 'yes' cells were comments.",
  AUSPOL_DEV_SLOPE = "UNIVERSAL via R/: read by dev_slopes_for() (R/dev_slope.R), which all seven entry points reach. The old 'yes' cells matched AUSPOL_DEV_SLOPE_MODE and comments.",
  AUSPOL_MINOR_ADDITIVE = "SHIPPED, LIVE ONLY by design: fit_seats_full.R's minor-field block moves IND/OTH_RIGHT/OTH by points. The five state harnesses already do this with no switch (backtest_candidate_vic.R:644-648 and siblings); the federal harness has its own copy, AUSPOL_MINOR_ADDITIVE_FED. plans/prereg-minor-additive-2026-10-25.md.",
  AUSPOL_LIVE_N_CAND = "SHIPPED 2026-11-15, LIVE ONLY by design: xgb_primary_predict_live() (R/xgb_primary_override.R) serves n_cand_now as the candidate count from the final nomination list. The harnesses read the as-at predictions, whose feature rows (fit_xgb_primary_v6.R) already carry the real count, so there is nothing for a harness to honour. docs/reviews/FABLE-FULL-REVIEW-2026-11-15.md item A7.",
  AUSPOL_MINOR_ADDITIVE_FED = "MEASURED NEUTRAL, kept off: backtest_candidate_fed.R's copy of AUSPOL_MINOR_ADDITIVE (the one harness that multiplied). The only entry point it could apply to. plans/prereg-minor-additive-2026-10-25.md.",
  AUSPOL_IND_GAP_RESTAND = "ARM (off) 2026-10-25, UNIVERSAL via R/: read by ind_gap_restand_mode() (R/ind_gap_restand.R) into .GAP_RESTAND in all seven harnesses and fit_seats_full.R, passed to screened_slopes()/conditional_slopes() (the base_pred slope call). plans/prereg-ind-gap-restand-2026-10-25.md.",
  AUSPOL_IND_RETURN = "ARM (off), UNIVERSAL via R/: read by ind_return_mode() (R/ind_return.R), applied from inside ind_person_apply(), which every entry point calls at both stages. plans/prereg-ind-return-2026-10-25.md.",
  AUSPOL_IND_PERSON = "SHIPPED (final), UNIVERSAL via R/: read by ind_person_mode() (R/ind_person.R); every entry point calls ind_person_apply(). The old 'yes' cells were trailing comments on those calls.",
  AUSPOL_LEADER_SEAT = "SHIPPED (1), UNIVERSAL via R/: read inside leader_seat_apply() (R/leader_seat.R); fit_seats_full.R also reads it directly. The harness 'yes' cells were comments.",
  AUSPOL_NEW_IND_LIFT = "SHIPPED (1) 2026-11-09 (deciding-runs/20261109-1858-newind-lift; plans/prereg-new-ind-lift-2026-11-09.md), UNIVERSAL via R/: read by new_ind_lift_mode() (R/new_ind_lift.R), called as the last share step in all seven harnesses (xgb layer only) and fit_seats_full.R.",
  AUSPOL_NEW_IND_SHRINK_SIGNAL = "REFUSED ARM (0) 2026-11-09 (plans/prereg-new-ind-shrink-signal-2026-11-09.md), UNIVERSAL via R/: read by new_ind_signal_mode() inside new_ind_shrink_apply() (R/new_ind_shrink.R), which all seven entry points reach.",
  AUSPOL_NEW_IND_SHRINK_SIGNAL_CAP = "REFUSED ARM (1) 2026-11-09 (same prereg, Amendment 1), UNIVERSAL via R/: read inside new_ind_shrink_apply() (R/new_ind_shrink.R) only when AUSPOL_NEW_IND_SHRINK_SIGNAL=1.",
  AUSPOL_NEW_IND_SHRINK = "SHIPPED (1) 2026-10-06, UNIVERSAL via R/: read by new_ind_mode() (R/new_ind_shrink.R, also ind_mixture.R/ind_typical.R), which all seven entry points reach. The old 'yes' cells were comments.",
  AUSPOL_REENTRY = "SHIPPED (majors) 2026-10-06, UNIVERSAL via R/: read by reentry_mode() (R/reentry_prior.R), which all seven entry points reach. fit_seats_full.R names it only inside a printed message; the harness 'yes' cells matched AUSPOL_REENTRY_* switches.",
  AUSPOL_SEAT_POLL_BLEND = "SHIPPED (1), UNIVERSAL via R/: read inside seat_poll_blend_apply() (R/seat_poll_blend.R); fit_seats_full.R also reads it directly. The harness 'yes' cells were comments.",
  AUSPOL_SEAT_SWING_PORT = "SHIPPED (2), UNIVERSAL via R/: read inside seat_swing_port_apply() (R/seat_swing_port.R), which WA reaches too; WA's own scoping switch is AUSPOL_SEAT_SWING_PORT_WA, whose name made the old WA cell 'yes'.",
  AUSPOL_SURGE_RECIPIENT = paste(
    "OPEN GAP in WA, part of the AUSPOL_SALIENCE_SURGE_V2 gap below: WA has no surge-v2 hazard, so it has no recipient",
    "step to switch. Read directly in fit_seats_full.R and the other five harnesses; no R/ function reads it. The old WA 'yes' was a comment."),
  AUSPOL_SURGE_SCALE = paste(
    "OPEN GAP in WA, part of the AUSPOL_SALIENCE_SURGE_V2 gap below: no surge-v2 hazard in WA, so nothing to scale. Read",
    "directly in fit_seats_full.R and the other five harnesses; no R/ function reads it. The old WA 'yes' was a comment."),
  AUSPOL_SIZE_SD = paste(
    "SHIPPED 2026-10-14 (1), wired EVERYWHERE through R/size_sd.R: all seven harnesses and fit_seats_full.R pass",
    "sd_override = size_sd_apply(...) to simulate_seat_contests(), which reads the switch inside R/. The 'NO' cells",
    "are this generator only grepping the harness files. reviews/seat-size-spread-2026-10-14.md"),
  AUSPOL_CONSERVE_SHRINK_K = paste(
    "SHIPPED (3) 2026-10-16, UNIVERSAL via R/: read inside fit_minor_defector_conserve() (R/candidate_returns.R),",
    "which every harness and fit_seats_full.R reach through candidate_returns(), so the per-harness greps cannot see it."),
  AUSPOL_DEPARTED_ORIGIN_SHRINK_K = paste(
    "ARM (3) 2026-10-24, UNIVERSAL via R/: read inside fit_departed_origin_return() (R/candidate_returns.R); reaches the",
    "model only under AUSPOL_DEPARTED_ORIGIN (off). plans/prereg-departed-origin-tf-2026-10-24.md."),
  AUSPOL_GRN_TREE_SHRINK = paste(
    "ARM (off) 2026-10-24, UNIVERSAL via R/: read inside grn_tree_shrink_apply(), called from xgb_primary_override()",
    "(every harness) and xgb_primary_predict_live() (fit_seats_full.R). Post-xgb. plans/prereg-grn-tree-shrink-2026-10-24.md."),
  AUSPOL_GRN_TREE_SHRINK_K = paste(
    "ARM (3) 2026-10-24, read inside grn_tree_shrink_fit(); same reach as AUSPOL_GRN_TREE_SHRINK."),
  AUSPOL_CONSERVE_TF = paste(
    "SHIPPED (1) 2026-10-14, UNIVERSAL via R/: read inside fit_minor_defector_conserve() (R/candidate_returns.R);",
    "trains on elections before the target. Same reach as AUSPOL_CONSERVE_SHRINK_K."),
  AUSPOL_HC_DEFECTOR = paste(
    "SHIPPED (1) 2026-10-14, Hare-Clark ONLY: read in scripts/backtest_hare_clark.R (Tasmania, ACT). The six",
    "single-member harnesses and Victoria's live forecast are not Hare-Clark, so the gaps are intentional."),
  AUSPOL_MP_SLOPE_TF = paste(
    "SHIPPED (1) 2026-10-14, FIT-TIME: read by scripts/fit_mp_slope.R, which writes output/mp-slope-by-target.csv",
    "(rebuild stage 0); harnesses and live read the table, not the switch."),
  AUSPOL_MP_SLOPE_POOL = paste(
    "SHIPPED (1) 2026-10-30 (plans/prereg-mp-slope-pool-2026-10-25.md): read in fit_seats_full.R and all seven harnesses,",
    "each switching the MP tier to output/mp-slope-pooled.csv (written by scripts/fit_mp_slope.R). NT reads it too."),
  AUSPOL_PB_COALITION_COMBINED = paste(
    "OFF (0), UNIVERSAL via R/: read inside R/poll_source.R's WA Poll Bludger merge; off is today's behaviour exactly.",
    "Only WA polls carry combined-only Coalition rows."),
  AUSPOL_PUBLISH_NSW2027 = paste(
    "PUBLISH-TIME (1): read by scripts/promote_rebuild.R to ship the nsw2027 tables, matching the repository variable",
    "the daily job gates on. Not a model switch, so no harness reads it."),
  AUSPOL_SEAT_SPREAD_SRC = paste(
    "SHIPPED (derived), UNIVERSAL via R/: read inside R/prev_seat_swing.R, which the harnesses call for seat_sd;",
    "harness-only by its own comment (live seat_sd comes from the fitted spread)."),
  AUSPOL_THIN_CYCLE = paste(
    "CONFIRMED (1) 2026-10-14, UNIVERSAL via R/: read inside R/forecast_statewide.R and R/hare_clark.R",
    "(thin_cycle_statewide() for cycles the trend cannot fit)."),
  AUSPOL_TRAIN_COMPLETENESS = paste(
    "ARM (0), FIT-TIME: read by fit_xgb_primary_asat.R and fit_xgb_primary_v6_final.R (rebuild stages 4-5);",
    "harnesses and live load the trained models. plans/prereg-training-weights-2026-10-13.md"),
  AUSPOL_TRAIN_DECAY_H = paste(
    "SHIPPED (8) 2026-10-13, FIT-TIME: read by fit_xgb_primary_asat.R and fit_xgb_primary_v6_final.R (rebuild",
    "stages 4-5); harnesses and live load the trained models. plans/prereg-training-weights-2026-10-13.md"),
  AUSPOL_TRAIN_DEMEAN = paste(
    "SHIPPED (1) 2026-10-13, FIT-TIME: read by fit_xgb_primary_asat.R and fit_xgb_primary_v6_final.R (rebuild",
    "stages 4-5); harnesses and live load the trained models. plans/prereg-training-weights-2026-10-13.md"),
  AUSPOL_SEAT_POLL_SIZEVAR = paste(
    "SHIPPED 2026-10-18 as arm H (deciding-runs/20261018-2009-seatpoll-H). ARM (0), UNIVERSAL via R/: read inside R/seat_poll_blend.R (the seat-poll blend every harness and fit_seats_full.R",
    "reach). plans/prereg-seat-poll-method-weights-2026-10-18.md amendment 2"),
  AUSPOL_SEAT_POLL_ALLPOLLS = paste(
    "SHIPPED 2026-10-18 as arm H (deciding-runs/20261018-2009-seatpoll-H). ARM (0), UNIVERSAL via R/: read inside R/seat_poll_blend.R (the seat-poll blend every harness and fit_seats_full.R",
    "reach). plans/prereg-seat-poll-method-weights-2026-10-18.md amendment 2"),
  AUSPOL_SEAT_POLL_SPLIT_ALL = paste(
    "SHIPPED 2026-10-18 as arm H (deciding-runs/20261018-2009-seatpoll-H). ARM (0), UNIVERSAL via R/: read inside R/seat_poll_blend.R (the seat-poll blend every harness and fit_seats_full.R",
    "reach). plans/prereg-seat-poll-method-weights-2026-10-18.md amendment 2"),
  AUSPOL_SEAT_POLL_ELECTION_ERR = paste(
    "SHIPPED 2026-10-18 as arm H (deciding-runs/20261018-2009-seatpoll-H). ARM (0), UNIVERSAL via R/: read inside R/seat_poll_blend.R (the seat-poll blend every harness and fit_seats_full.R",
    "reach). plans/prereg-seat-poll-method-weights-2026-10-18.md amendment 8"),
  AUSPOL_DEMO_RESID_FULL = paste(
    "ARM (0), UNIVERSAL via R/: read inside R/demographic_residual.R (the demographic correction every harness and",
    "fit_seats_full.R reach). plans/prereg-demo-resid-full-2026-10-19.md"),
  AUSPOL_DEMO_RESID_EARLY = paste(
    "SHIPPED (1) 2026-11-24, UNIVERSAL via R/: read by early_share_mode() in R/demographic_residual.R, inside",
    "demographic_residual_apply(), which every harness, fit_seats_full.R and promote_rebuild.R call. Labor only; needs",
    "output/prev-early-share.csv. plans/prereg-early-share-labor-2026-11-24.md"),
  AUSPOL_ROW_SHIFT_EXACT = paste(
    "ARM (0), UNIVERSAL via R/: read by row_shift_exact_on() in R/row_shift_exact.R, called from blend_salience_shares()",
    "(R/salience_surge.R) and the three seat-poll blend modes (R/seat_poll_blend.R, R/seat_poll_joint.R), which every",
    "harness and fit_seats_full.R reach. plans/prereg-row-shift-exact-2026-10-25.md"),
  AUSPOL_SURGE_H_TF = paste(
    "SHIPPED 2026-10-18 as a leak fix, TRAINING-ONLY by design: read in scripts/fit_xgb_primary_v6.R, which builds the xgb",
    "training features (stage 3). Harnesses and fit_seats_full.R were already time-forward."),
  AUSPOL_HARNESS_SW_DRAWS = paste(
    "SHIPPED 2026-10-19 as net (Pete override). HARNESS-ONLY by design: the six state harnesses read it via harness_sw_draws() in R/forecast_statewide.R.",
    "fit_seats_full.R and the federal harness already pass statewide draws. plans/prereg-harness-sw-draws-2026-10-19.md"),
  AUSPOL_FP_EXTRA_SD = paste(
    "UNIVERSAL via R/: read by fp_extra_sd_env() in R/forecast_statewide.R, which forecast_statewide_for() (the five state",
    "harnesses and nt), backtest_candidate_fed.R and fit_seats_full.R all call. Default 2.419 is the adopted value."),
  AUSPOL_SW_NET_LIVE = paste(
    "SHIPPED 2026-10-19 (Pete override). PUBLISHED-ONLY by design: the live counterpart of AUSPOL_HARNESS_SW_DRAWS=net, read in fit_seats_full.R;",
    "the harnesses are measured with the harness switch. plans/prereg-harness-sw-draws-2026-10-19.md amendment 1"),
  AUSPOL_ERROR_DIST_COMP = paste(
    "ARM (0), UNIVERSAL via R/: read by error_dist_file() in R/error_dist.R, which error_dist_args() (every harness and",
    "fit_seats_full.R) calls; also read by scripts/fit_error_distribution.R. plans/prereg-error-dist-composition-2026-10-19.md"),
  AUSPOL_CLASS_CONSERVE = paste(
    "ARM (0), UNIVERSAL via R/: read by class_conserve_on() inside zero_unnominated() (R/nomination_zero.R), which every",
    "harness and fit_seats_full.R (zero_unnominated_live) reach. plans/prereg-partial-contest-2026-10-19.md"),
  AUSPOL_SALIENCE_BLEND_ONCE = paste(
    "ARM (0), UNIVERSAL via R/: read by salience_blend_once() in R/salience_surge.R, through blend_salience_post_xgb() in the",
    "fed/nsw/qld/sa/vic harnesses and directly in fit_seats_full.R. WA and NT have no salience blend. plans/prereg-salience-blend-once-2026-10-19.md"),
  AUSPOL_SEAT_POLL_HEAVY_TAIL = paste(
    "ARM (0), UNIVERSAL via R/: read inside R/seat_poll_blend.R (the seat-poll blend every harness and fit_seats_full.R",
    "reach). plans/prereg-seat-poll-heavy-tail-2026-10-18.md"),
  AUSPOL_SEAT_POLL_MRP_PATTERN = paste(
    "SHIPPED 2026-11-23 (Pete, on the AEF-7 screen), UNIVERSAL via R/: read inside R/seat_poll_blend.R (re-centring,",
    "MRP half-life, mrp_extra.csv), which every harness and fit_seats_full.R reach; the live election's anchor is applied in",
    "seat_poll_blend_apply() from the frozen table. plans/prereg-mrp-seat-pattern-2026-11-23.md"),
  AUSPOL_SEAT_POLL_CORRECTIONS = paste(
    "SHIPPED 2026-10-18 (data fix), UNIVERSAL via R/: read inside R/seat_poll_blend.R's seat-poll reader, which every harness",
    "and fit_seats_full.R reach."),
  AUSPOL_SEAT_POLL_FIRM_SHARED = paste(
    "SHIPPED 2026-10-18 as arm H (deciding-runs/20261018-2009-seatpoll-H). ARM (0), UNIVERSAL via R/: read inside R/seat_poll_blend.R (the seat-poll blend every harness and fit_seats_full.R",
    "reach). plans/prereg-seat-poll-method-weights-2026-10-18.md amendment 7"),
  AUSPOL_SEAT_POLL_IND_DIRECT = paste(
    "SHIPPED 2026-10-18 as arm H (deciding-runs/20261018-2009-seatpoll-H). ARM (0), UNIVERSAL via R/: read inside R/seat_poll_blend.R (the seat-poll blend every harness and fit_seats_full.R",
    "reach). plans/prereg-seat-poll-method-weights-2026-10-18.md amendment 6"),
  AUSPOL_SEAT_POLL_NAMED_ONLY = paste(
    "SHIPPED 2026-10-18 as arm H (deciding-runs/20261018-2009-seatpoll-H). ARM (0), UNIVERSAL via R/: read inside R/seat_poll_blend.R (the seat-poll blend every harness and fit_seats_full.R",
    "reach). plans/prereg-seat-poll-method-weights-2026-10-18.md"),
  AUSPOL_SEAT_POLL_MODELVAR_ALL = paste(
    "SHIPPED 2026-10-18 as arm H (deciding-runs/20261018-2009-seatpoll-H). ARM (0), UNIVERSAL via R/: read inside R/seat_poll_blend.R (the seat-poll blend every harness and fit_seats_full.R",
    "reach). plans/prereg-seat-poll-method-weights-2026-10-18.md"),
  AUSPOL_SEAT_POLL_SALIENCE_VAR = paste(
    "SHIPPED 2026-10-18 as arm H (deciding-runs/20261018-2009-seatpoll-H). ARM (0), UNIVERSAL via R/: read inside R/seat_poll_blend.R (the seat-poll blend every harness and fit_seats_full.R",
    "reach). plans/prereg-seat-poll-method-weights-2026-10-18.md"),
  AUSPOL_SEAT_POLL_GROUPS = paste(
    "SHIPPED 2026-10-18 as arm H (deciding-runs/20261018-2009-seatpoll-H). ARM (0), UNIVERSAL via R/: read inside seat_poll_shares() and seat_poll_decay_params() (R/seat_poll_blend.R),",
    "which every harness and fit_seats_full.R reach through the seat-poll blend. plans/prereg-seat-poll-method-weights-2026-10-18.md"),
  AUSPOL_XGB_RATIO_FEATS = paste(
    "ARM (0), FIT-TIME + LIVE: read by fit_xgb_primary_v6.R (training features; the as-at and final models",
    "inherit them) and R/xgb_primary_override.R (live). Harnesses read the as-at predictions file. plans/prereg-growth-ratio-features-2026-10-18.md"),
  AUSPOL_XGB_CONTEST = paste(
    "ARM (0), FIT-TIME + LIVE: read by fit_xgb_primary_v6.R (training features stands_i, level_contested; the as-at and",
    "final models inherit them) and R/xgb_primary_override.R (live, from the confirmed nomination list). Harnesses read the",
    "as-at predictions file. plans/prereg-contest-features-2026-10-20.md"),
  AUSPOL_CONTEST_BASE = paste(
    "ARM (0), FIT-TIME + LIVE: read by fit_xgb_primary_v6.R (moves base_pred for new-to-seat One Nation cells; writes",
    "output/contest-base-weight.csv) and R/xgb_primary_override.R (live, from the confirmed nomination list). Harnesses",
    "read the as-at predictions file. plans/prereg-contest-base-2026-10-20.md"),
  AUSPOL_ZERO_ABSENT = paste(
    "ARM (0), UNIVERSAL via R/: the default of simulate_seat_contests(zero_absent = zero_absent_on()), so every",
    "harness, NT and fit_seats_full.R honour it with no call-site argument. plans/prereg-zero-absent-2026-10-17.md"),
  AUSPOL_HTV_RECENCY_HL = paste(
    "ARM (0), UNIVERSAL via R/: read in fit_htv_flow_rows() (R/htv_flow.R), which every harness and fit_seats_full.R reach",
    "through htv_flow_override(). plans/prereg-htv-recency-2026-10-31.md"),
  AUSPOL_HTV_CARD_P = paste(
    "LIVE ONLY by design: fit_seats_full.R mixes the two card runs when the target has no how-to-vote row (htv_card_p(),",
    "htv_mix_sims(), R/htv_flow.R) and the target's REGION has an entry ('vic=0.67': nsw2027 gets none). The night runner",
    "mixes the same way from the saved state's htv_card. Backtest targets all have known cards, so no harness reads it."),
  AUSPOL_STATE_FLOWS_AEC = paste(
    "ARM (0), UNIVERSAL via R/: read inside estimate_flows_for() (R/flow_model.R), so every flows_for() caller honours it.",
    "No seat effect by construction (statewide flows reach only the draws' anchoring); closed 2026-10-31,",
    "plans/prereg-state-flows-aec-2026-10-30.md RESULT."),
  AUSPOL_STATE_FLOWS_AEC_CLASSES = paste(
    "ARM companion of AUSPOL_STATE_FLOWS_AEC (class filter, read in state_flows_aec(), R/flow_model.R); same reach, same result."),
  AUSPOL_SWING_FORM = paste(
    "ARM, refused 2026-10-30 on AEF-7 (plans/prereg-swing-form-hybrid-2026-10-30.md RESULT); stays at its default."),
  AUSPOL_SURGE_LEVEL = paste(
    "ARM (0), UNIVERSAL via R/: the default of simulate_seat_contests(surge_level = surge_level_on()) (R/surge_level.R),",
    "so every harness, NT and fit_seats_full.R honour it with no call-site argument; the C++ core takes it as an",
    "argument. 'NO' in the harness columns is the grep, not a gap. plans/prereg-surge-level-2026-10-25.md"),
  AUSPOL_LEVEL_CONSERVE = paste(
    "ARM (0), built 2026-10-25, not run. Wired at the same two points in all seven harnesses (fed, vic, nsw, sa, wa, qld, nt) and",
    "fit_seats_full.R through ONE function, level_conserve_apply() (R/level_conserve.R): 'base' just before the xgb override",
    "(xgb_primary_predict_live() live), 'final' after the last nomination zero. Post-xgb (post_xgb_switches()). The switch is",
    "read inside R/ (level_conserve_mode()), so 'NO' in the entry-point columns is the grep, not a gap.",
    "plans/prereg-level-conserve-2026-10-25.md"),
  AUSPOL_LEVEL_CONSERVE_LAMBDA = paste(
    "Sub-setting of AUSPOL_LEVEL_CONSERVE (strength, default 1), read only inside R/level_conserve.R, so every entry point",
    "that calls level_conserve_apply() honours it; 'NO' in the harness columns is the grep, not a gap."),
  AUSPOL_NOM_LIVE_FILE = paste(
    "TEST ONLY (\"\"), 2026-10-29: the file live_nominations() (R/nomination_zero.R) reads instead of output/candidacies.csv,",
    "for the F18 walk on a synthetic list. Read inside R/, so 'NO' in the entry-point columns is the grep, not a gap."),
  AUSPOL_LEVEL_CONSERVE_HOLD = paste(
    "Sub-setting of AUSPOL_LEVEL_CONSERVE (classes held out of the rake, default \"\"; arm \"IND\", Amendment 1, 2026-10-29),",
    "read only inside R/level_conserve.R (level_conserve_hold()), so every entry point that calls level_conserve_apply()",
    "honours it; 'NO' in the harness columns is the grep, not a gap."),
  AUSPOL_SEAT_CLUSTER_COR = paste(
    "SHIPPED (\"both\") 26 Nov 2026 on Pete's override of clause 1; built 2026-11-25, UNIVERSAL via R/: seat_cluster_setup()",
    "(R/seat_cluster.R) is called at every simulate_seat_contests() site (six harnesses, NT, fit_seats_full.R) and reads the",
    "switch inside R/, so 'NO' in the entry-point columns is the grep, not a gap. The election-night runner",
    "(R/night_runner.R) takes the factor from the night state fit_seats_full.R saves; the night_replay*.R tools do not.",
    "plans/prereg-seat-cluster-cor-2026-11-25.md; values \"type\" / \"both\": plans/prereg-seat-type-cor-2026-11-25.md"),
  AUSPOL_ERROR_DIST = paste(
    "SHIPPED (1) 2026-10-17 on Pete's override (with AUSPOL_COMPOSITION_SD), UNIVERSAL via R/: error_dist_args() (R/error_dist.R) is called at every simulate_seat_contests() site",
    "(six harnesses, NT, fit_seats_full.R) and reads the switch inside R/. plans/prereg-error-distribution-2026-10-17.md"),
  AUSPOL_COMPOSITION_SD = paste(
    "SHIPPED (1) 2026-10-17 on Pete's override (with AUSPOL_ERROR_DIST), wired EVERYWHERE through R/size_sd.R like AUSPOL_SIZE_SD: size_sd_apply() multiplies in the",
    "composition factor, so all seven harnesses and fit_seats_full.R honour it. plans/prereg-composition-spread-2026-10-17.md"),
  AUSPOL_DEFECT_SIZE = paste(
    "OFF, REFUSED 2026-10-14 (nt2016 +0.19 on screen). Read inside R/candidate_returns.R (fit_defector_discount()",
    "and personal_prior_vote()), so it reaches every harness's base_pred when on; 'NO' in the harness columns is",
    "the grep, not a gap. reviews/defector-overcarry-2026-10-14.md"),
  AUSPOL_NOTIONAL = paste(
    "SHIPPED (2) and FEDERAL-BACKTEST-ONLY by design: the redistribution-adjusted (notional) prior only exists",
    "where build_notional_baselines.R has a table (federal). State harnesses have no notional table to read, so",
    "'no' there is a data fact, not a parity gap. docs/reviews/notional-prior-redistribution-2026-09-13.md"),
  AUSPOL_STATE_NOTIONAL = paste(
    "SHIPPED v57 and STATE-BACKTEST-ONLY by design: the state notional prior replaces the prior only on state",
    "pairs preceded by a redistribution (STATE_REDISTRIBUTIONS, R/state_notional.R). The federal harness has its own",
    "(AUSPOL_NOTIONAL), and the published Victoria forecast needs none: 2026 is fought on the 2022 boundaries.",
    "plans/prereg-state-notional-2026-10-01.md"),
  AUSPOL_XGB_SENATE = paste(
    "OFF, REFUSED 2026-10-01 (three arms: all parties, minor only, geography only) -- each cost Victorian Labor or",
    "lost the gains. Read only in fit_xgb_primary_v6.R and xgb_primary_override.R, so 'no' in the harness columns is",
    "by design. plans/prereg-xgb-senate-2026-10-01.md"),
  AUSPOL_NSW_THIN_WALK = paste(
    "NOT A PUBLISHED-CONFIG SWITCH: read by scripts/fit_nsw.R (the NSW poll-trend validation stage), which does",
    "not source published_flags.R. The comment block in published_flags.R says why it is deliberately unregistered."),
  AUSPOL_ONP_CONC_SD = paste(
    "SHIPPED 2026-09-14 ('auto') for the harnesses that model a One Nation seat concentration from federal",
    "booth-transposed votes: qld and sa (where One Nation contests every seat). fed/nsw/vic/wa have no ONP",
    "concentration mechanism, and fit_seats_full.R has its own live ONP path; a gap only if One Nation's",
    "Victorian seat spread is ever driven from this switch (the VIC2022 IND-coupling regression is the reason it",
    "is not: docs/reviews/sa2026-onp-base-pred-diagnosis-2026-09-14.md)."),
  AUSPOL_SURGE_SOURCE = paste(
    "UNIVERSAL via R/: read inside surging_parties() (R/party_surge.R), which every harness reaches through",
    "salience_permit_for() and fit_xgb_primary_v4/v6.R reach directly, so the per-harness greps cannot see it.",
    "Published \"actual\" LEAKS and is being replaced (plans/prereg-surge-flag-time-forward-2026-10-15.md);",
    "fit_seats_full.R already behaves as \"none\" because vic2026 has no votes."),
  AUSPOL_COALITION_SPLIT = paste(
    "UNIVERSAL via R/: read inside coalition_split_args() (R/coalition_split.R), which every harness (six + NT)",
    "and fit_seats_full.R call at their simulate_seat_contests() site, so the per-harness greps cannot see it.",
    "SHIPPED (1) 2026-10-17 on Pete's call; 20k deciding run passed every clause (reviews/lib-nat-plumbing-2026-10-16.md)."),
  AUSPOL_CLASS_SPLIT = paste(
    "UNIVERSAL via R/: read inside class_split_args() (R/class_split.R) through coalition_split_args(), which",
    "every harness (six + NT) and fit_seats_full.R call. EXPERIMENT, default 0 (plans/prereg-class-split-2026-11-06.md);",
    "no vic2026 per-candidate predictions yet, so the live forecast would get no class split even at 1."),
  AUSPOL_CLASS_SPLIT_SRC = paste(
    "UNIVERSAL via R/: read inside class_split_src() (R/class_split.R) through coalition_split_args(); inert unless",
    "AUSPOL_CLASS_SPLIT=1. EXPERIMENT: which per-candidate predictions file the class split reads (prereg amendment 1)."),
  AUSPOL_CLASS_SPLIT_MODE = paste(
    "UNIVERSAL via R/: read inside class_split_mode() from class_split_args() (R/class_split.R) through",
    "coalition_split_args(); inert unless AUSPOL_CLASS_SPLIT=1. EXPERIMENT 2026-11-18, default pred",
    "(plans/prereg-ind-split-points-2026-11-18.md): pts_cred / pts_carry size the junior independent by expected points."),
  AUSPOL_CLASS_SPLIT_SD = paste(
    "UNIVERSAL via R/: read inside class_split_fit_pts() (R/class_split.R) through coalition_split_args(); inert unless",
    "the points mode is on. EXPERIMENT 2026-11-18 (prereg-ind-split-points Amendment 1), default pooled."),
  AUSPOL_CLASS_SPLIT_GATE = paste(
    "UNIVERSAL via R/: read inside class_split_gate() from class_split_args() (R/class_split.R) through",
    "coalition_split_args(); points modes only. SHIPPED 2026-11-18 as cred2 (prereg-ind-split-points Amendment 2, Pete's",
    "override of guard 1): split only seats with 2+ independents who have a record."),
  AUSPOL_HTV_FINAL3 = paste(
    "UNIVERSAL via R/: read inside htv_final3_on() from fit_htv_flow_rows() (R/htv_flow.R), which every harness and",
    "fit_seats_full.R reach through htv_flow_override(). SHIPPED 2026-11-27 on Pete's override of the Victorian seat guard (plans/prereg-htv-final3-2026-11-27.md)."),
  AUSPOL_HTV_JUR_SHRINK = paste(
    "UNIVERSAL via R/: read inside htv_jur_shrink_on() from htv_card_label_shares() (R/htv_flow.R), which every",
    "harness and fit_seats_full.R reach through the HTV flow. REFUSED 2026-11-17, stays 0 (plans/prereg-htv-jur-shrink-2026-11-17.md)."),
  AUSPOL_HTV_TABLE = paste(
    "UNIVERSAL via R/: read inside htv_order_table() (R/htv_flow.R), which htv_flow_override() and htv_card_p() call",
    "in every harness and fit_seats_full.R. SHIPPED researched 2026-11-06 (plans/prereg-htv-researched-2026-11-06.md)."),
  AUSPOL_HTV_LABELS = paste(
    "UNIVERSAL via R/: read inside htv_labels_mode() from fit_htv_flow_rows() (R/htv_flow.R), which htv_flow_override()",
    "calls in every harness and fit_seats_full.R. SHIPPED hybrid 2026-11-15 (plans/prereg-htv-card-labels-2026-11-15.md)."),
  AUSPOL_LEADER_BEFORE_BLEND = paste(
    "UNIVERSAL via R/: read inside leader_seat_apply() (R/leader_seat.R), which every harness (six + NT) and",
    "fit_seats_full.R call twice (pre and post blend). SHIPPED \"1\" 7 Nov (20k run 7 Nov 2am; plans/prereg-leader-before-blend-2026-11-06.md)."),
  AUSPOL_COALITION_SPLIT_F = paste(
    "UNIVERSAL via R/: read inside coalition_f() (R/coalition_split.R) through coalition_split_args(), which",
    "every harness (six + NT) and fit_seats_full.R call; inert unless AUSPOL_COALITION_SPLIT=1. Prereg amendment 2. SHIPPED (state) 2026-10-17."),
  AUSPOL_SD_DEPARTED = paste(
    "UNDER TEST, default 0, not adopted: widens the per-cell sd for major-party cells whose previous winner is",
    "off the ballot. Read inside R/xgb_primary_sd_override.R, reached by the fed and nsw harnesses that call it;",
    "the other four never call the sd override at all (see AUSPOL_XGB_PRIMARY_SD). plans/prereg-departed-member-width-2026-09-16.md"),
  AUSPOL_XGB_PRIMARY_SD = paste(
    "OFF (0). The xgb spread model's per-cell sd, read in R/xgb_primary_sd_override.R and wired into fed and",
    "nsw only. With the switch off nothing reaches any output, so the four unwired harnesses are not a live",
    "parity gap; if it is ever adopted the wiring must be ported to all six in the same commit (CLAUDE.md rule)."),
  AUSPOL_XGB_PRIMARY_SD_CLASSES = paste(
    "Companion of AUSPOL_XGB_PRIMARY_SD (which classes it widens); read only inside R/xgb_primary_sd_override.R,",
    "so inert wherever that switch is off. Same wiring status as its parent."),
  AUSPOL_XGB_PRIMARY_SD_SRC = paste(
    "Companion of AUSPOL_XGB_PRIMARY_SD (the OOF file it reads); read only inside R/xgb_primary_sd_override.R.",
    "Same wiring status as its parent."),
  AUSPOL_XGB_SURGE_SRC = paste(
    "Companion of AUSPOL_XGB_SURGE (which emergence model file to read: v5 candidate-level); read only inside",
    "R/xgb_surge_override.R, so it reaches exactly the harnesses that honour AUSPOL_XGB_SURGE."),
  AUSPOL_BYELECTION_MP = paste(
    "SHIPPED 2026-09-19 (plans/prereg-byelection-mp-2026-09-19.md). Read inside R/candidate_returns.R at the top",
    "of candidate_returns(): a by-election winner (external/reference/byelections/byelection-winners.csv) is the",
    "sitting member for every identity test. Reaches all six harnesses and fit_seats_full.R through that function."),
  AUSPOL_MINOR_DEFECT_CONSERVE = paste(
    "SHIPPED 2026-09-19 (plans/prereg-minor-defector-conserve-2026-09-19.md). Read inside personal_prior_vote()",
    "in R/candidate_returns.R: a minor-to-minor defector's origin class keeps a fitted share (~0.38) of the vote.",
    "Reaches every harness and fit_seats_full.R through that function, not by a direct harness read."),
  AUSPOL_SALIENCE_LIVE_VIC = paste(
    "SHIPPED OFF 2026-11-19 (Pete): salience_live_filter() in R/salience_screen.R drops the vic2026 rows of",
    "salience-v6.csv at read in governed_population(), the seat-poll independent check and breakout_frame().",
    "Only the live vic2026 forecast has those rows; no backtest election is touched, so the harnesses need no read."),
  AUSPOL_SALIENCE_PCTILE_NZ = paste(
    "SHIPPED 2026-09-12 (b7b5839): R/salience_surge.R ranks the salience percentile among NON-ZERO values only",
    "(docs/reviews/salience-percentile-fix-2026-09-12.md). Read in R/, reaches every caller of the surge model."),
  AUSPOL_XGB_SEATPREV_NAFILL = paste(
    "SHIPPED 2026-09-13/18: seat_outperf and seat_prev_pcv NA cells are filled with 0 at feature-build time",
    "(scripts/fit_xgb_primary_v6.R), so the switch is baked into the trained model artifact; no harness reads it."),
  AUSPOL_DEFECT_CONSERVE = paste(
    "SHIPPED (default 1) and read inside R/candidate_returns.R's personal_prior_vote(), not by any harness",
    "directly, so the registry's grep sees it nowhere: a major-party defector's unclaimed vote stays with the",
    "origin class instead of vanishing. Reaches every harness and fit_seats_full.R through that one function.",
    "scripts/prereg_major_defector_verify.R proves =0 is byte-identical to the pre-switch behaviour."),
  AUSPOL_FLOW_ASAT = paste(
    "SHIPPED 2026-09-18 and read inside R/xgb_flow_override.R (.flow_asat_model()), never by a harness",
    "directly: the per-election flow model is the as-at file output/xgb-flows-v1-asat-<election>.model when",
    "one exists, the all-data model for a future election (vic2026), and skipped only if a LATER election's",
    "as-at model exists. Reaches all six harnesses and fit_seats_full.R through that function."),
  AUSPOL_HISTORIC_ELECTED_BACKFILL = paste(
    "SHIPPED 2026-09-15 on judgement (costs 0.0141 pooled RMSE in the backtest, but vic2026 is never a",
    "training pair so the 62 returning members can only move the live forecast, which the backtest cannot",
    "see). Read ONCE at build time by scripts/build_candidacies.R and baked into output/candidacies.csv, so no harness reads it at runtime; reversible by rebuilding candidacies with the flag off."),
  AUSPOL_RETURNING_MEMBER_RULE = paste(
    "BUILT 2026-10-25, OFF (\"0\" = legacy flag, candidacies.csv byte-identical). Read ONCE at build time by",
    "scripts/build_candidacies.R (BC9) and baked into output/candidacies.csv, so no harness or fit_seats_full.R",
    "reads it at runtime; \"1\" makes historic_elected mean the same person as the sitting member (previous general",
    "election winner or later by-election winner) instead of a surname+initial match at any earlier election.",
    "It is a TRAINING feature (historic_elected_i) as well as a live one, so it must be flipped for training and",
    "live together: build with =1, then retrain. docs/reviews/vic2026-sitting-member-audit-2026-10-25.md."),
  AUSPOL_NB_TARGET = paste(
    "NOT A MODEL SWITCH: an argument to scripts/build_notional_baselines.R (which federal election year to build",
    "notional post-redistribution baselines for). Reads NO everywhere by construction; listed in published_flags.R",
    "only as documentation of how to rebuild the notional table."),
  AUSPOL_DEPARTED_HOLD = paste(
    "REFUSED 2026-10-05, switch kept OFF. Holds a departed leader's decayed class cell fixed through the",
    "final renormalisation (the 0.38 was measured on final shares but applied before renormalising, so the",
    "effective retention was 0.6-0.7). Wired in all seven single-member harnesses and fit_seats_full.R (WA and",
    "NT since 2026-10-15, when their screened_slopes() wiring was added).",
    "docs/plans/prereg-departed-hold-fixed-2026-10-04.md, docs/reviews/departed-hold-sweep-2026-10-05.md."),
  AUSPOL_DEPARTED_SUCCESSOR = paste(
    "UNDER TEST 2026-10-07, OFF. The departed-independent rate per seat, split by a hand-coded pre-election",
    "successor flag (endorsed, local office, community group, former staffer) and fitted time-forward with",
    "shrinkage; those cells held through renormalisation. Read via departed_successor_rates() (R/), so the",
    "grep may show it UNEXPLAINED where it is wired. WA and NT wired 2026-10-15 (screened_slopes() added).",
    "docs/plans/prereg-departed-successor-flag-2026-10-07.md."),
  AUSPOL_DEPARTED_HOLD_MIN_PRIOR = paste(
    "Arm B of AUSPOL_DEPARTED_HOLD (post hoc, Amendment 1): hold only classes whose prior seat share is at",
    "least this many points (15 = the retention review's population). Also refused; default 0 = arm A.",
    "Wired wherever AUSPOL_DEPARTED_HOLD is."),
  AUSPOL_HONOUR_DEPARTED = paste(
    "SHIPPED 2026-09-18 (flipped 0->1). A departed non-major class leader's vote base decays toward a",
    "measured 0.38 retention rate, gated on prior_leader_returns==FALSE (not candidate_returns()'s `same`,",
    "which is any() across every candidate in the class and can read TRUE even when the actual leader",
    "departed -- Morwell/vic2022, an unrelated minor candidate persisting) AND the salience screen not",
    "independently permitting a new emergence. Wired into R/dev_slope.R's screened_slopes(), read by all",
    "seven single-member harnesses (WA and NT since 2026-10-15; before that they had no screened_slopes()",
    "wiring) and by fit_seats_full.R. 2026-09-06's refusal was a",
    "federal two-seat wash (New England vs Wentworth) that conflated departure with 'no new emergence' as",
    "one mechanism; re-measured on the fuller 593-case corpus. Isolated in base_pred: pooled log loss",
    "0.2810->0.2801 (5 harnesses, n=1751), Morwell 3.049->1.877. Reaches the published Victoria forecast",
    "immediately via fit_seats_full.R's xgb_primary_predict_live() (base_margin set fresh each run from",
    "the current shares matrix) with no retrain needed -- but the BACKTEST harnesses' AUSPOL_XGB_PRIMARY",
    "path (xgb_primary_override(), a static cached OOF file) needs the 4-step non-circular retrain to",
    "reflect it in a pooled backtest comparison. See docs/reviews/departed-leader-honour-fix-2026-09-18.md",
    "and docs/reviews/departed-leader-retention-2026-09-15.md."),
  AUSPOL_FLOW_FRAG = paste(
    "SHIPPED 2026-09-15 and reads NO everywhere by construction: it is a FITTING-TIME switch, not a runtime",
    "one. Only scripts/fit_xgb_flows_v1.R reads it, where it decides whether lead_primary (the seat's leading",
    "first-preference share) enters feat_cols and so whether the column is baked into",
    "output/xgb-flows-v1-final-cols.json. Every harness and fit_seats_full.R then reads that JSON, never the",
    "environment, so the feature reaches them through the ARTIFACT. The parity question for this switch is",
    "therefore not 'does each harness honour it' but 'was the artifact refit with it', which the cols JSON",
    "answers: 40 features, lead_primary present. scripts/fit_xgb_flows_loo.R inherits the same list, so the 25",
    "leave-one-election-out models must be refit in the same breath or a harness loads a 39-feature model",
    "against a 40-column matrix. Both were refit 2026-09-15.",
    "docs/plans/prereg-flow-fragmentation-2026-09-15.md"),
  AUSPOL_STATE_DEV = paste(
    "ADOPTED 2026-09-15 and FEDERAL ONLY, which is a design fact rather than the all-harnesses rule",
    "outstanding: a state election has no deviation from a national swing to correct, so the other five",
    "harnesses have nothing to honour. Corrects a federal seat's primaries for how its STATE moves against",
    "the national swing -- WA 2022 swung to Labor far harder than the country (mean ALP per-seat primary",
    "error +6.43 over 15 seats, positive in 14). Federal pooled seat log loss 0.2584 -> 0.2539 over 1,052",
    "seat-elections, 0 of 10 permutation-control draws beating it. fit_seats_full.R reads NO for the same",
    "reason the state harnesses do; the published Victorian forecast is unaffected.",
    "docs/plans/prereg-state-deviation-2026-09-15.md"),
  AUSPOL_STATE_DEV_SHUFFLE = paste(
    "Control for the above, not an arm: permutes which state each seat sits in, within its election, at fit",
    "and apply both. Absent from fit_seats_full.R because a control has no business in the published",
    "forecast. Calibrated -- the null lands on the baseline to within 0.0001 pooled."),
  AUSPOL_DEMO_RESID = paste(
    "UNDER TEST, wired into all six harnesses and deliberately NOT into fit_seats_full.R -- the gap in",
    "this row is the point, not an oversight. Arm A of docs/plans/prereg-demographic-axis-2026-09-15.md:",
    "all seven census columns, each z-scored WITHIN pair, into a leave-one-pair-out elastic net on the",
    "primary residual, with no intercept so corrections sum to zero across a pair and statewide class",
    "totals are untouched. It replaces the single hand-picked yr12_pct of AUSPOL_EDU_RESID, which was",
    "REFUSED. Do not add a live call site until the plan's criterion is met -- and note that",
    "census-features.csv now carries vic2026, so the live path is blocked only by the decision, not the",
    "data, which it was until 2026-09-15."),
  AUSPOL_DEMO_RESID_SHUFFLE = paste(
    "Control, not an arm. Permutes which seat gets which seat's demographics within each election, at",
    "fit and at apply both, so every marginal and the whole procedure survive and only the",
    "seat-to-demographics link dies. Absent from fit_seats_full.R for the same reason its arm is: a",
    "control has no business in the published forecast. Calibrated on sa2026 -- 8 draws give mean",
    "0.3576 against a 0.3577 baseline, sd 0.0013, so the null manufactures nothing and the real effect",
    "sits 8.9 sds out."),
  AUSPOL_EDU_RESID = paste(
    "REFUSED 2026-09-15 and left wired so the result stays reproducible.",
    "docs/plans/prereg-education-residual-correction-2026-09-15.md: the criterion passed (pooled seat",
    "log loss 0.2702 -> 0.2689 over the AEF-7) and the placebo condition fired, so the answer is no.",
    "Superseded by AUSPOL_DEMO_RESID. Default 0 and it should stay 0."),
  AUSPOL_EDU_RESID_FEATURE = paste(
    "Which census column AUSPOL_EDU_RESID uses. born_aus_pct was pre-registered as the PLACEBO and was",
    "not one: r(yr12_pct, born_aus_pct) = -0.706 over 1,989 seats, so both columns read a single",
    "class-and-urbanity axis from opposite ends. It recovered 71% of the pooled gain and 100% of it on",
    "qld2024, which is what refused the mechanism. The lesson is in AUSPOL_DEMO_RESID_SHUFFLE: with",
    "correlated features the control must break the link, not swap the variable."),
  AUSPOL_EDU_RESID_SHUFFLE = paste(
    "The permutation control retrofitted to the refused single-feature arm, and the instrument that",
    "showed its signal was REAL (8.9 sds) even though the arm was refused. Same mechanism as",
    "AUSPOL_DEMO_RESID_SHUFFLE; absent from fit_seats_full.R because a control does not belong in the",
    "published forecast."),
  AUSPOL_LEVEL_MODE = paste(
    "Read by scripts/fit_xgb_primary_v6.R when the model is FITTED, not by any harness or by",
    "fit_seats_full.R at run time -- the choice is baked into the oof file and the saved model, so it",
    "shows as absent everywhere while governing every row of both. 'pred' (default) trains on a",
    "poll-based statewide projection; 'now' trains on the target election's actual result and is",
    "LEAKAGE, kept only so the cost stays measurable. The live path has always used a prediction",
    "(R/xgb_primary_override.R fills level_now from state_mean), so this made training match serving."),
  AUSPOL_FORECAST_MODE = paste(
    "OPEN GAP, and the most consequential one in this table. 1 = the statewide the seats swing toward",
    "is PREDICTED from polls rather than read off the election being scored. Implemented in",
    "backtest_candidate_fed.R and _sa.R ONLY; nsw/qld/vic/wa still use the actual result, so their",
    "numbers answer a different question from federal's and are not comparable to a forecast. Default",
    "0 because flipping it today would mean two different things across the six harnesses, NOT because",
    "the oracle statewide is endorsed -- Pete's ruling 2026-09-11 is that a forecast must be predictive",
    "throughout. Cost where measured: federal +0.0047 pooled seat log loss."),
  AUSPOL_XGB_SURGE = paste(
    "Harness-only and wired into backtest_candidate_sa.R ALONE, which is this file's own 'a fix to one",
    "harness is a fix to all of them' rule outstanding rather than satisfied. Built, measured, NOT",
    "shipped: the hazard is much better than the salience one it would replace (out-of-fold AUC 0.936",
    "against 0.751) but it failed its pre-registered bar and a calibration check says it is now",
    "over-dispersed. Its live path is an unimplemented stub, so fit_seats_full.R cannot honour it even",
    "if asked. docs/plans/prereg-xgb-surge-parameters-2026-09-11.md"),
  AUSPOL_SALIENCE_BLEND = paste(
    "Read inside R/salience_surge.R's blend_salience_shares(), not per-harness -- universal in practice,",
    "and gated there deliberately so all five harnesses and the published forecast get the switch from",
    "one change. Exists to make a suspected DOUBLE COUNT measurable: the same hazard drives both a shift",
    "of the point estimate and an additive jump in the draw. Measured 2026-09-11 -- the double count is",
    "real (surge_h is the per-seat max of p_hat, correlation 0.984) and turning the blend OFF makes",
    "things WORSE, because the under-prediction of emergences is larger than the over-counting.",
    "Stays at 1 until the per-cell variance is fixed."),
  AUSPOL_XGB_PRIMARY = paste(
    "Harness-only BY DESIGN, and the split is the point: a backtest must predict a pair with a",
    "model that never saw it, so the harnesses read the POINT-IN-TIME predictions",
    "(output/xgb-primary-asat-predictions.csv, scripts/fit_xgb_primary_asat.R: one model per",
    "election, trained only on elections whose polling day precedes it, since 2026-09-18;",
    "leave-one-pair-out before that) while the published forecast reads the all-data model via",
    "AUSPOL_XGB_PRIMARY_LIVE. Same recipe, same base_margin mode, different cutoff date -- that",
    "is the whole difference, by design. Absent from fit_seats_full.R deliberately -- a",
    "predictions file has no row for an election that has not happened."),
  AUSPOL_XGB_BASE_MARGIN = paste(
    "Training-time switch for the XGBoost primary models (fit_xgb_primary_v6.R, _v6_final.R,",
    "_asat.R), not a harness or forecast switch -- which is why no harness row reads it. 2 (shipped",
    "2026-09-17) = base_pred set as the training DMatrix's base_margin AND kept as a feature, so",
    "every tree boosts on the residual to the shipped model's own prediction; 1 = offset only;",
    "0 = plain feature. xgb_primary_predict_live() must set the same base_margin at predict",
    "time, and does. Classified 2026-09-18; it had sat UNEXPLAINED in this table since it shipped."),
  AUSPOL_ASAT_MIN_PAIRS = paste(
    "Training-time switch for scripts/fit_xgb_primary_asat.R only: the minimum number of earlier",
    "election pairs a target must have before it gets its own point-in-time model (default 4).",
    "Below it the target gets no model and no row in the predictions file, so the harness keeps",
    "base_pred for it and says so. Not a harness or forecast switch."),
  AUSPOL_XGB_PRIMARY_LIVE = paste(
    "Published-forecast-only (fit_seats_full.R), the live counterpart of AUSPOL_XGB_PRIMARY above.",
    "Loads output/xgb-primary-v6-final.model, trained on all 22 historical pairs -- correct here and",
    "leakage in a backtest, which is exactly why the two switches exist separately."),
  AUSPOL_XGB_PRIMARY_OOF = paste(
    "Harness-only escape hatch naming which out-of-fold file AUSPOL_XGB_PRIMARY reads; empty means",
    "the v6 default. Exists because the unversioned filename is v1's, and until 2026-09-11 the",
    "backtest arm measured v1 while the live forecast shipped v6 -- the two were never describing",
    "the same model. Not a modelling switch; no published-forecast analogue."),
  AUSPOL_SA_FLOWS = "Read inside R/external_flows.R (pool_configured_flows), not per-harness -- universal in practice (added to published_flags.R 2026-10-08 at its code default).",
  AUSPOL_QLD_CUTOFF = "Read inside R/external_flows.R (pool_configured_flows), not per-harness -- universal in practice (added to published_flags.R 2026-10-08 at its code default).",
  AUSPOL_WA_CUTOFF = "Read inside R/external_flows.R (pool_configured_flows), not per-harness -- universal in practice (added to published_flags.R 2026-10-08 at its code default).",
  AUSPOL_SA_CUTOFF = "Read inside R/external_flows.R (pool_configured_flows), not per-harness -- universal in practice (added to published_flags.R 2026-10-08 at its code default).",
  AUSPOL_WA_DROP_3C = "Read inside R/external_flows.R (pool_configured_flows), not per-harness -- universal in practice (added to published_flags.R 2026-10-08 at its code default).",
  AUSPOL_WA_DROP_LNP = "Read inside R/external_flows.R (pool_configured_flows), not per-harness -- universal in practice (added to published_flags.R 2026-10-08 at its code default).",
  AUSPOL_FLOW_CELL_SD = "Read inside R/xgb_flow_override.R, not per-harness -- universal in practice (added to published_flags.R 2026-10-08 at its code default).",
  AUSPOL_FLOW_MODEL_TAG = "SHIPPED \"tf2\" 2026-10-12 with AUSPOL_FLOW_TF. Read inside R/xgb_flow_override.R, not per-harness -- universal in practice.",
  AUSPOL_TREND_SIGMAS = "REFUSED ARM 2026-10-12 (plans/prereg-responsive-trend-2026-10-12.md), off at \"default\". Read inside R/forecast_mode.R (the statewide forecast every harness and fit_seats_full.R call), not per-harness -- universal in practice.",
  AUSPOL_TREND_RW_MULT = "REFUSED ARM 2026-10-12, same prereg, off at \"1\". Read inside R/forecast_mode.R -- universal in practice.",
  AUSPOL_TREND_SZC = "REFUSED ARM 2026-10-12, same prereg (T3), off at \"polls\". Read inside R/trend.R, so it reaches every trend fit -- universal in practice.",
  AUSPOL_LEVEL_FED_R = "SHIPPED 0.15 2026-10-12 (Pete; plans/prereg-federal-breakdowns-in-blend-2026-10-12.md). Read inside R/level_recent.R, which every harness and fit_seats_full.R reach through the level blend -- universal in practice.",
  AUSPOL_LEVEL_FED_GAP_HL = "Same prereg; only read when AUSPOL_LEVEL_FED_R > 0. Read inside R/level_recent.R -- universal in practice.",
  AUSPOL_POLL_SOURCE = "SHIPPED layered 2026-10-13 (Pete; plans/prereg-own-poll-source-step2-2026-10-12.md). Read inside load_polls() (R/load_polls.R), which every harness and fit_seats_full.R call -- universal in practice.",
  AUSPOL_POLL_BT = "2026-10-13 (Pete: go): BludgerTrack poll tables join the layered source. Read inside poll_layer() (R/poll_source.R) via load_polls() -- universal in practice.",
  AUSPOL_POLL_DATE_OURS = "SHIPPED 2026-11-05 (Pete, correctness on a tie): matched polls take our fieldwork-midpoint date. Read inside poll_layer() (R/poll_source.R) via load_polls() -- universal in practice.",
  AUSPOL_POLL_SERIES_CLASS = "ARM 2026-11-06, being screened: statewide poll columns classified by full party name (R/forecast_mode.R statewide_draws_as_at()); the published forecast keeps poll names in state_mean and has no read of it.",
  AUSPOL_STATEWIDE_ENDPOINT = "ARM 2026-11-06, being screened: backtest statewide level read per party at its own last poll date (R/forecast_mode.R statewide_draws_as_at()), as fit_seats_full.R already does (its per-party which.max read of now$series) -- so the published forecast has no read of it by design.",
  AUSPOL_POLL_ARCHIVE = "2026-10-14 (not shipped): pollster-archive polls (Morgan, Newspoll; fed 2004-2007) join the layered source. Read inside poll_layer() (R/poll_source.R) via load_polls() -- universal in practice.",
  AUSPOL_TRAIN_SKIP_PAIRS = "2026-10-13 (Pete): pairs scored but kept out of the vote-share models' training rows; read by fit_xgb_primary_asat.R and fit_xgb_primary_v6_final.R (rebuild stages 4 and 5), not by the harnesses or fit_seats_full.R directly. Published vic2010.",
  AUSPOL_CENSUS_FILE = "DIAGNOSTIC 2026-10-13: alternative census-features table via census_features_path() (R/demographic_residual.R), read by every demographic correction -- universal in practice; published empty.",
  AUSPOL_MP_SLOPE_FILE = "DIAGNOSTIC 2026-10-13: path of the sitting-member slope table; read in all six harnesses (published default output/mp-slope-by-target.csv).",
  AUSPOL_LEADERS_SUPPLEMENT = "DIAGNOSTIC 2026-10-13: 0 drops leaders-supplement.csv in read_leaders() (R/leader_seat.R) -- universal in practice; published 1.",
  AUSPOL_HTV_EXCLUDE = "DIAGNOSTIC 2026-10-13: leaves named transfer files out of the how-to-vote fit (R/htv_flow.R) to attribute a new file's effect; published empty. Read inside R/ via htv_flow_override() -- universal in practice.",
  AUSPOL_POLL_PB = "2026-10-13 (Pete: go): Poll Bludger posts (model-read, stated figures) replace AE's numbers where they agree. Read inside poll_layer() (R/poll_source.R) via load_polls() -- universal in practice.",
  AUSPOL_FLOW_TF = "SHIPPED \"1\" 2026-10-12 (Pete). Read inside R/xgb_flow_override.R (every harness and fit_seats_full.R reach it through the flow override); validated at startup by validate_flow_arm() in published_flags.R.",
  AUSPOL_FLOW_RATE_HL = "SHIPPED \"2\" 2026-10-12 with AUSPOL_FLOW_TF. Read inside R/xgb_flow_override.R; must equal the tagged models' trained half-life.",
  AUSPOL_REENTRY_SPLIT = "Read inside R/reentry_prior.R, not per-harness -- universal in practice (added to published_flags.R 2026-10-08 at its code default).",
  AUSPOL_REENTRY_GAP = "Read inside R/reentry_prior.R, not per-harness -- universal in practice (added to published_flags.R 2026-10-08 at its code default).",
  AUSPOL_REENTRY_LINK = "Read inside R/reentry_prior.R, not per-harness -- universal in practice (added to published_flags.R 2026-10-08 at its code default).",
  AUSPOL_REENTRY_WINSOR = "Read inside R/reentry_prior.R, not per-harness -- universal in practice (added to published_flags.R 2026-10-08 at its code default).",
  AUSPOL_COV_LOO = "Read inside R/statewide_cor.R, not per-harness -- universal in practice, absent from every harness script by design.",
  AUSPOL_COV_TF = "Read inside R/statewide_cor.R, not per-harness -- same as AUSPOL_COV_LOO; default 0 (OFF).",
  AUSPOL_SALIENCE_SMOOTH = "Read inside R/salience_surge.R, not per-harness -- universal in practice.",
  AUSPOL_SIM_ENGINE = "Read inside R/seat_sim.R's simulate_seat_contests(), not per-harness -- universal in practice.",
  AUSPOL_FLOW_SHIFT = "Published-forecast-only (fit_seats_full.R shifts the statewide TPP fundamentals blend for the live Victorian projection); backtests inject real historical first preferences directly and have no fundamentals blend to shift. NOT federal-specific -- fit_seats_full.R is the Victorian forecast; corrected 2026-09-09, this comment previously said \"federal\" for every switch fit_seats_full.R alone reads, which is wrong for all six in this group.",
  AUSPOL_FORCE_FP = "Published-forecast-only (fit_seats_full.R -- forces a first-preference override for the live Victorian forecast); no analogue in a backtest scored against real historical results.",
  AUSPOL_FORCE_FP_RULE = "Published-forecast-only (fit_seats_full.R -- how the other parties give way under AUSPOL_FORCE_FP); a what-if switch with no analogue in a backtest.",
  AUSPOL_FP_SD_MODE = "Published-forecast-only (fit_seats_full.R -- first-preference spread mode for the live Victorian projection); backtests use realised historical first preferences, not a projected spread.",
  AUSPOL_BYELECTION_PERSON = "SHIPPED (\"1\") 2026-11-23, built 2026-11-22; reaches every harness and fit_seats_full.R through personal_prior_vote() in R/candidate_returns.R, which is why the entry-point columns read NO. A by-election restander keeps half that result (docs/plans/prereg-byelection-person-2026-11-22.md); rebuild pair passed 23 Nov (all four checks).",
  AUSPOL_ONP_IN_TRAINING = "SHIPPED \"1\" 2026-11-23 (Pete's override). Was an arm. Read by post_xgb_switches() (R/new_ind_shrink.R) and by scripts/rebuild_forecasts.sh stage 1, not by a harness script, which is why the entry-point columns read NO. '1' trains the as-at trees on a base that already carries One Nation's allocation (docs/plans/prereg-onp-direct-model-2026-11-22.md, Amendment 1); a three-arm rebuild runs 24 Nov.",
  AUSPOL_ONP_ALLOC = "SHIPPED \"model\" 2026-11-23 on Pete's override of its fair-test refusal; was \"rank\". \"model\" (One Nation's no-history seats from a pooled Senate-share + Year 12 model, no forced spread) was REFUSED on its screen 2026-11-22: squared error on 751 changed cells +2% (1.7 SE), seat log loss flat (docs/plans/prereg-onp-direct-model-2026-11-22.md). Reaches every harness through onp_newseat_apply() in R/onp_newseat.R and fit_seats_full.R directly.",
  AUSPOL_ONP_CV = "Published-forecast-only (fit_seats_full.R). ADOPTED 2026-09-09 at 0.365, partially pooled (docs/reviews/onp-concentration-validated-2026-09-09.md) -- moves the live Victorian One Nation median seat count 9 -> 10. The highest-stakes switch this registry tracks; was previously mislabelled \"federal\" here, which is wrong -- fit_seats_full.R is the Victorian forecast, not a federal one.",
  AUSPOL_ONP_FIX = "Published-forecast-only (fit_seats_full.R -- One Nation allocation fix for the live Victorian projection).",
  AUSPOL_ONP_ORDER = "One Nation allocation ordering. fit_seats_full.R (all values) and the SA, Qld and NSW harnesses (\"senate\", \"senate_rank\"); WA reads \"senate_rank\" only (R/onp_order.R, 2026-10-25). Not fed (the federal harness has the House vote it predicts) and not vic (One Nation negligible in vic2014-2022), intentional. Since 2026-10-25 every harness also passes it to onp_newseat_apply() (AUSPOL_ONP_NEWSEAT_RULE=1 only), which picks the House or Senate key for no-history seats.",
  AUSPOL_ONP_NEWSEAT_RULE = paste(
    "TESTING (0), UNIVERSAL via R/: read by onp_newseat_rule() (R/onp_newseat.R), which all seven harnesses call",
    "(onp_newseat_prepare()/onp_newseat_apply() at the point their no-history One Nation seats are formed) and",
    "fit_seats_full.R prints (live: every seat is a no-history seat, so the rule is the live method at both values).",
    "fed and WA have no House key (ONN1! under AUSPOL_ONP_ORDER=federal); NT has no One Nation candidates.",
    "plans/prereg-onp-newseat-rule-2026-10-25.md"),
  AUSPOL_ONP_FILL = "Published-forecast-only (fit_seats_full.R -- how the other classes fill One Nation's seat-level gap). No harness has a One Nation fill step, so \"uniform_major\" cannot be backtested (docs/plans/prereg-onp-fill-uniform-2026-10-25.md).",
  AUSPOL_IND_SALIENCE = "Deprecated experimental arm (the v1 national IND multiplier), superseded by the newer salience mechanisms; fed-only because that is the only harness it was ever tested in. Not adopted.",
  AUSPOL_INSURGENCY_SHRINK = "Per-seat shrink experiment, REFUSED 2026-09-06 (worse than the scalar shrink on 5 of 6 federal pairs) -- see docs/NEXT-STEPS.md. Fed/fit_seats-only because that is as far as the experiment got before being set aside. Not adopted.",
  AUSPOL_PARTY_COR = "WA deliberately excluded from the statewide party-correlation matrix -- cor(ALP, IND) flips sign there (docs/reviews/statewide-cov-loo-2026-09-07.md). Intentional, not a gap.",
  AUSPOL_QLD_FLOWS = "Self-referential no-op in the QLD harness itself (\"use Queensland's own flows\" is trivially true there) -- disclosed via its own `.inert` list. Genuinely absent from WA (uses AUSPOL_WA_FLOWS instead).",
  AUSPOL_WA_FLOWS = "Self-referential no-op in the WA harness itself, same shape as AUSPOL_QLD_FLOWS above but not disclosed via an `.inert` list there. Genuinely absent from QLD (uses AUSPOL_QLD_FLOWS instead).",
  AUSPOL_SALIENCE_EXPECTED = "WA has no candidate-level salience corpus at all (the WA commission files carry surnames only, no salience-v6.csv rows) -- documented, intentional exclusion.",
  AUSPOL_SALIENCE_EXP_SD = paste(
    "WA: same salience-corpus exclusion as AUSPOL_SALIENCE_EXPECTED, intentional.",
    "fit_seats_full.R: OPEN GAP, not fixed -- registered as published but sd_override is never wired into the forecast script at all (docs/reviews/pre-main-review-gate-2026-09-08.md). Currently harmless: this whole salience-variance arm is still pre-registered and undecided (docs/plans/prereg-salience-expected-and-variance-2026-09-07.md), so the switch is off everywhere. Wire it in the same commit that ships the arm, not before."),
  AUSPOL_SURGE_FROM_ZERO = "WA has no candidate-level salience corpus -- same exclusion as AUSPOL_SALIENCE_EXPECTED, intentional.",
  AUSPOL_SALIENCE_SURGE_V2 = paste(
    "WA: OPEN GAP, not fixed. Marked `yes*` above because the switch's name",
    "appears only in a disclosure comment explaining that it is NOT wired --",
    "WA has no surge-v2 hazard at all where every other harness does",
    "(docs/NEXT-STEPS.md's own \"Open\" item 3, still unaddressed). A plain",
    "grep of the file would otherwise call this cell a clean \"yes\" and hide",
    "the gap."),
  AUSPOL_DEFECT_POOLED = paste(
    "ADOPTED 2026-09-09 at \"2\" (docs/plans/prereg-defector-two-rate-",
    "2026-09-09.md), by Pete on mechanism -- the arm missed its own primary",
    "bar (t -2.04 vs 2.08) but every directional indicator was favourable",
    "and R4 confirmed the published Victorian forecast is byte-identical",
    "(Victoria fields no major-party defector standing as a minor this",
    "cycle, so the mechanism does not fire there). Reaches fit_seats_full.R",
    "correctly: personal_prior_vote() self-resolves both rates from",
    "Sys.getenv() when the caller passes NULL, exactly so this did not need",
    "a seventh call site wired by hand -- the mistake that made the first",
    "pooled-arm run VOID earlier the same day."),
  AUSPOL_FIT_SLOPES = paste(
    "REFUSED 2026-09-09 (docs/plans/prereg-fit-conditional-slopes-2026-09-09.md):",
    "pooled log loss FAIL, panel FAIL, though it surfaced that the shipped",
    "OTH_RIGHT constants are wrong in opposite directions. Harness-only",
    "by design -- a refused, default-off experiment has no reason to reach",
    "fit_seats_full.R."),
  AUSPOL_SPLIT_SLOPE = paste(
    "REFUSED 2026-09-09, and harmfully so (docs/plans/",
    "prereg-partial-return-split-slope-2026-09-09.md): it discarded the",
    "existing conditional-slope system instead of refining it. Harness-only",
    "by design, same reasoning as AUSPOL_FIT_SLOPES."),
  # ---- Added 2026-10-08: the 50 switches that printed UNEXPLAINED. Each note was
  # written from the call sites (grep of R/ and scripts/, not comments) and
  # published_flags.R's own comment; where the reason could not be established
  # from code or git history the note says "OPEN GAP" and what was checked.
  # Note-prefix rules matter (see the tag logic in the output loop): "SHIPPED"
  # prints as adopted, "FITTING-TIME" as a fitting switch, "OPEN GAP" as open.
  AUSPOL_ANCHOR_EXHAUST = paste(
    "ARM, not shipped (default 0; plans/prereg-anchor-exhaust-2026-09-27.md). Wired everywhere: ",
    "read in R/forecast_mode.R (statewide_draws_as_at()), which every harness and fit_seats_full.R reach: the five state harnesses and fit_seats_full.R through forecast_statewide_or_oracle() -> forecast_statewide_for() (R/forecast_statewide.R:81), the federal harness directly. \"No\" cells are the harness grep missing the R/ read, not drift (corrected 2026-10-09 after review). ",
    "No effect where flows carry no exhaust (every non-NSW election, live Victoria)."),
  AUSPOL_ANCHOR_IMPLIED = paste(
    "ARM, not shipped (default 0; plans/prereg-anchor-implied-tpp-2026-09-20.md). Wired everywhere: ",
    "read in R/forecast_mode.R (statewide_draws_as_at()), which every harness and fit_seats_full.R reach: the five state harnesses and fit_seats_full.R through forecast_statewide_or_oracle() -> forecast_statewide_for() (R/forecast_statewide.R:81), the federal harness directly. \"No\" cells are the harness grep missing the R/ read, not drift (corrected 2026-10-09 after review). ",
    "scripts/audit_statewide_forecast.R only prints it."),
  AUSPOL_BREAKOUT_MIX_MIN_P = paste(
    "PREREG PENDING, default 0 (= every eligible cell, i.e. no gate). Read inside breakout_mix_args() in R/breakout_mix.R,",
    "which all six harnesses and fit_seats_full.R call, so the harness grep cannot see it; it reaches all of them when set."),
  # ---- Added 2026-11-05: four switches built 1-2 Nov that printed UNEXPLAINED (MR2!).
  AUSPOL_BREAKOUT_MIX_CLASSES = paste(
    "ARM, off with its parent AUSPOL_BREAKOUT_MIX (plans/prereg-new-ind-breakout-2026-11-01.md; Pete kept the breakout OFF",
    "4 Nov, DECISIONS 2026-11-04). Read inside breakout_mix_args() in R/breakout_mix.R, which all seven entry points reach;",
    "no effect while AUSPOL_BREAKOUT_MIX is 0."),
  AUSPOL_BREAKOUT_MIX_NEW_ONLY = paste(
    "ARM, off with its parent AUSPOL_BREAKOUT_MIX (same prereg and decision as AUSPOL_BREAKOUT_MIX_CLASSES). Read inside",
    "breakout_mix_args() in R/breakout_mix.R, which all seven entry points reach; no effect while AUSPOL_BREAKOUT_MIX is 0."),
  AUSPOL_ANCHOR_SD_MULT = paste(
    "ARM ANC, NOT PASSED 2 Nov on 38 elections (plans/prereg-poll-lean-2026-11-02.md), published \"1\" (byte-identical:",
    "trend_anchor() returns early). Read as trend_anchor()'s argument default in R/trend.R, called from R/hyperpars.R, so",
    "every path that fits the poll trend gets it; the entry-point grep cannot see it."),
  AUSPOL_LEVEL_RECENT_CLS = paste(
    "ARM BLD, NOT PASSED 2 Nov (plans/prereg-poll-lean-2026-11-02.md Amendment 1), published \"ALP,LNP,GRN\" (the classes the",
    "shipped AUSPOL_LEVEL_RECENT blend always moved). Read by lr_classes() in R/level_recent.R, so it has AUSPOL_LEVEL_RECENT's",
    "reach (five state harnesses, the federal harness, fit_seats_full.R)."),
  AUSPOL_BUCKET_SPLIT = paste(
    "SHIPPED 2026-09-28 (ledger v44, 'cand_naive'). Read inside candidate_bucket_ratio() in R/forecast_statewide.R, which",
    "every harness and fit_seats_full.R reach through forecast_statewide_for(); only the federal harness names it in a comment.",
    "published_flags.R notes the split is backtests-only until the 9 Nov nominations."),
  AUSPOL_BUCKET_TOTAL = paste(
    "ARM, not shipped (default 'poll'; plans/prereg-bucket-total-candidates-2026-09-28.md). Read in R/forecast_statewide.R",
    "(candidate_bucket_total()) and R/forecast_mode.R, both below the harness grep; scripts/build_bucket_total_history.R",
    "reads the audit log it produces."),
  AUSPOL_BYELEC_DEPARTED = paste(
    "SHIPPED 2026-10-05. Read inside R/candidate_returns.R (the 'member departed' flag after a by-election loss), which every",
    "harness and fit_seats_full.R reach through candidate_returns(); the harness grep cannot see it."),
  AUSPOL_BYELEC_LEVEL = paste(
    "SHIPPED 2026-10-05 (Pete override of the 2-SE clause). Read in R/candidate_returns.R (a non-major by-election winner is",
    "credited the median next-election share); R/cross_seat_vote.R carries a comment that this switch owns those rows.",
    "Reaches every harness and fit_seats_full.R through candidate_returns()."),
  AUSPOL_BYELECTION_DESWING = paste(
    "SHIPPED 2026-11-19, default 1, Pete's override before the prereg rebuild (plans/prereg-byelection-deswing-2026-11-19.md). Read inside R/byelection_prior.R (byelection_deswing_on()),",
    "which fit_seats_full.R and every harness call for the by-election blend; the harness grep cannot see it."),
  AUSPOL_BYELECTION_FILL = paste(
    "REFUSED 2026-09-30 (docs/plans/prereg-byelection-fill-2026-09-30.md): only Lyne improved, xgb error +0.01. Default 0, read only",
    "as an argument default in R/byelection_prior.R, so a refused experiment with no reason to be wired anywhere."),
  AUSPOL_CLOSE_PROPORTIONAL = paste(
    "ARM, not shipped (default 0; plans/prereg-close-proportional-2026-09-28.md). Read in R/forecast_mode.R (federal harness path)",
    "and fit_seats_full.R (the live LL1 step). Off, so the four state harnesses not reaching it changes nothing."),
  AUSPOL_COUNCIL_EXTRA = paste(
    "FITTING-TIME, default 0, TESTING (plans/prereg-council-extra-2026-10-02.md). Read only by scripts/build_council_history.py,",
    "which builds the council-history input that the xgb council features (AUSPOL_XGB_COUNCIL) read; no R/ or harness call site."),
  AUSPOL_DEFECT_BY_LEVEL = paste(
    "SHIPPED 2026-10-05 (mode 2: federal targets get their own shrunk sitting-member defector carry). Read inside",
    "R/candidate_returns.R (line ~1240), so every harness and fit_seats_full.R get it through that function; the grep cannot see it."),
  AUSPOL_POOL_BY_JURISDICTION = paste(
    "BUILT 2026-10-13, OFF, not measured across all pairs (docs/reviews/pooled-fits-inventory-2026-10-13.md). Gate is",
    "pool_by_jurisdiction_on() in R/pool_hierarchical.R, called from fit_defector_discount(), fit_minor_defector_discount() and",
    "fit_sitting_minor_level() in R/candidate_returns.R, so it reaches every harness and fit_seats_full.R; not a gap."),
  AUSPOL_DEFECTOR_STATE = paste(
    "PREREG PENDING, OFF (built 2026-10-06; docs/reviews/state-defectors-2026-10-06.md). Gate is .defstate_on() in R/defector_state.R,",
    "called from R/candidate_returns.R, so it would reach every harness and fit_seats_full.R if turned on; not a gap."),
  AUSPOL_DEPARTED_FED = paste(
    "REFUSED 2026-09-30 (both '1' and 'gap': qld2020 and sa2026 worse; plans/prereg-departed-fed-gap-2026-09-30.md). Wired into the",
    "nsw/qld/sa/vic harnesses and fit_seats_full.R. The fed and wa 'NO' cells are by design: commit 2ff6bf8 says fed and wa",
    "have no booth map (the booth-to-federal-district join only exists for state elections with transposed federal swing)."),
  AUSPOL_FUND_TIME_FORWARD = paste(
    "SHIPPED as a leak fix (ledger v51, 2026-09-29). Read in R/forecast_statewide.R (reached by every harness and fit_seats_full.R),",
    "scripts/backtest_candidate_fed.R and scripts/build_level_pred.R. 'No' in the other harness columns is the grep missing the R/ read."),
  AUSPOL_LEVEL_RECIPE = paste(
    "SHIPPED 2026-09-30 as v56 ('live'). Wired everywhere: ",
    "read in R/forecast_mode.R (statewide_draws_as_at()), which every harness and fit_seats_full.R reach: the five state harnesses and fit_seats_full.R through forecast_statewide_or_oracle() -> forecast_statewide_for() (R/forecast_statewide.R:81), the federal harness directly. \"No\" cells are the harness grep missing the R/ read, not drift (corrected 2026-10-09 after review)."),
  AUSPOL_LIVE_DEFECT_FIT = paste(
    "SHIPPED 2026-10-18 as a train/serve fix, LIVE-ONLY by design: read only in fit_seats_full.R, which now fits the",
    "major-defector discount as every harness does (fit_defector_discount) instead of the frozen 0.282."),
  AUSPOL_LIVE_SEATPREV_RAW = paste(
    "SHIPPED 2026-10-19 as a train/serve fix, LIVE-ONLY by design: read only in fit_seats_full.R, which serves the xgb layer",
    "seat_prev_pcv from the raw prior-election matrix, as fit_xgb_primary_v6.R trains it."),
  AUSPOL_LIVE_LEVEL_SPLIT = paste(
    "SHIPPED 2026-10-18 as a train/serve fix, LIVE-ONLY by design: read only in fit_seats_full.R, which serves the xgb layer a",
    "level_pred split by bucket_split_ratio(). The harnesses read level_pred from output/level-pred.csv, built by the same function."),
  AUSPOL_LIVE_LEVEL_PRED_TREND = paste(
    "DIAGNOSTIC, off (audit F12, plans/prereg-live-level-pred-2026-10-25.md), LIVE-ONLY by design: read in R/level_recent.R",
    "(live_level_pred_trend), called only from fit_seats_full.R (LLP1), which then serves the xgb layer the pre-blend level.",
    "The harnesses' trees read level_pred from output/level-pred.csv, which has no blend, so they have no mismatch to remove."),
  AUSPOL_LEVEL_PRED_RECENT = paste(
    "ARM, off (audit F12, plans/prereg-live-level-pred-2026-10-25.md), TRAINING-SIDE by design: read in R/level_recent.R",
    "(level_pred_recent), called only from scripts/build_level_pred.R (rebuild stage 3), so no harness or fit_seats_full.R",
    "reads it; it reaches every harness and the live forecast through level-pred.csv and the retrained trees."),
  AUSPOL_LIVE_DRAW_BUCKET = paste(
    "SHIPPED 2026-09-28 as a parity fix, LIVE-ONLY by design: read only in fit_seats_full.R, where the live statewide draws split the",
    "unpolled bucket by its 2022 ratio. The harnesses use candidate_bucket_ratio() (AUSPOL_BUCKET_SPLIT) instead."),
  AUSPOL_LIVE_LEVEL_ANCHOR = paste(
    "OFF since 2026-09-30 (v56), LIVE-ONLY by design: read only in fit_seats_full.R. The un-anchored level scored better over all",
    "22 elections, and published_flags.R says backtests and live now both use the un-anchored recipe (AUSPOL_LEVEL_RECIPE='live')."),
  AUSPOL_IND_PERSON_CARRY = paste(
    "SHIPPED 'linear' 2026-10-10 with AUSPOL_IND_PERSON (Pete's override, plans/prereg-ind-person-2026-10-10.md). Read inside",
    "R/ind_person.R, which all six harnesses and fit_seats_full.R call, so the harness grep cannot see it."),
  AUSPOL_IND_PERSON_DIR = paste(
    "SHIPPED 'lower' 2026-10-10 with AUSPOL_IND_PERSON. Read inside R/ind_person.R (all six harnesses and fit_seats_full.R)."),
  AUSPOL_IND_TYPICAL = paste(
    "ARM, REFUSED 2026-10-09 (plans/prereg-ind-typical-2026-10-09.md), off. In all six harnesses; NOT in fit_seats_full.R by",
    "design: a refused arm is not wired into the published forecast."),
  AUSPOL_IND_TYPICAL_STAT = paste(
    "Sub-setting of the refused AUSPOL_IND_TYPICAL, read inside R/ind_typical.R; harness-only like its parent."),
  AUSPOL_IND_MIXTURE = paste(
    "ARM, REFUSED 2026-10-09 (seat log loss +0.0332 over 22 pairs), off. In all six harnesses; NOT in fit_seats_full.R by",
    "design: a refused arm is not wired into the published forecast."),
  AUSPOL_LEVEL_RECENT_HALFLIFE = paste(
    "SHIPPED \"20\" 2026-10-11 with AUSPOL_LEVEL_RECENT=decay (Pete's override). Read inside R/level_recent.R, called from the",
    "five state harnesses, the federal harness (BF0r) and fit_seats_full.R (FSLR)."),
  AUSPOL_LEVEL_RECENT = paste(
    "SHIPPED 2026-10-11 on Pete's override (plans/prereg-level-recent-blend-2026-10-10.md). Read inside R/level_recent.R, called from",
    "forecast_statewide_or_oracle() (five harnesses), the federal harness (BF0r) and fit_seats_full.R (FSLR)."),
  AUSPOL_NEW_IND_SHRINK_CAP = paste(
    "SHIPPED (default 1 = cap the new-independent factor at 1); the '0' arm is pending. Read inside R/new_ind_shrink.R, which all",
    "six harnesses and fit_seats_full.R call, so the harness grep cannot see it."),
  AUSPOL_NOM_LIVE = paste(
    "SHIPPED v61, LIVE-ONLY by design: the published Victorian forecast zeroes non-standing parties only when set to '1' by hand once",
    "the VEC final list is loaded (R/nomination_zero.R, fit_seats_full.R). The six harnesses use AUSPOL_NOM_ZERO instead."),
  AUSPOL_NOM_ZERO = paste(
    "SHIPPED v61 2026-10-03 (mode 2). All six harnesses read it. fit_seats_full.R does not name it, by design: the published run uses",
    "AUSPOL_NOM_LIVE for the same zeroing (R/nomination_zero.R) once the real nomination list exists."),
  AUSPOL_NOM_ZERO_ORDER = paste(
    "SHIPPED 2026-10-04 ('late', Pete overriding the R2 refusal). Read in R/nomination_zero.R and named by all six harnesses;",
    "per published_flags.R, fit_seats_full.R already zeroes after the last step that can write a share back, so the switch does",
    "not apply to it."),
  AUSPOL_NOM_ZERO_PRE_XGB = paste(
    "SHIPPED 2026-11-10 (audit F18, plans/prereg-nom-zero-pre-xgb-2026-10-25.md, walk 2), LIVE-ONLY by design: fit_seats_full.R zeroes non-standing classes",
    "before xgb_primary_predict_live() as well as after it. The harnesses need no switch: their stage-1 base (what the trees train on)",
    "already carries the zero, and their backtest override substitutes cached predictions. A no-op until AUSPOL_NOM_LIVE=1."),
  AUSPOL_OTHERS_SCALE = paste(
    "ARM, REFUSED 2026-09-28 (plans/prereg-others-bucket-size-2026-09-27.md). Backtest path only (R/forecast_mode.R, R/others_bucket.R);",
    "published_flags.R says the live script is deliberately not wired because it did not pass."),
  AUSPOL_SEAT_CONTEXT_FILL = paste(
    "FITTING-TIME. SHIPPED 2026-09-28 as v46: fills incumbent party / retiring member from output/seat-context.csv when the xgb training",
    "table is built (scripts/fit_xgb_primary_v6.R); baked into the trained model, no harness or live read."),
  AUSPOL_SEAT_CONTEXT_SOPH = paste(
    "FITTING-TIME ARM (0): fills the first-term-member flag (soph_cand) from output/seat-context.csv where the seat",
    "file has none, in scripts/fit_xgb_primary_v6.R; baked into the trained model. Live reads the vic2026 seat file,",
    "which has the flag. plans/prereg-first-term-fill-2026-10-20.md"),
  AUSPOL_SEAT_CONTEXT_MARGIN = paste(
    "ARM, not shipped (default 0; phase 2 of plans/prereg-seat-context-complete-2026-09-28.md). Read in scripts/fit_xgb_primary_v6.R",
    "(training) and R/xgb_primary_override.R (the 'all' mode, live). Off, so nothing differs by entry point."),
  AUSPOL_SEAT_POLL_COALITION_DEDUP = paste(
    "SHIPPED 2026-10-07 (data fix). Read in .read_seat_polls_file() in R/seat_poll_blend.R, which all six harnesses and fit_seats_full.R",
    "reach through the seat-poll blend; the weight fit and the blend see the same polls."),
  AUSPOL_SEAT_POLL_DECAY = paste(
    "SHIPPED 2026-10-09 (full 20k run with PRIOR and MRP_NAME: 0.2705 -> 0.2675 on the 6 polled elections). Read in seat_poll_shares()",
    "in R/seat_poll_blend.R (.seat_poll_decay_on()), which every entry point reaches through the blend; the harness grep cannot see it."),
  AUSPOL_SEAT_POLL_FIRM_FLOOR = paste(
    "ARM, off: did not clear 2026-10-09 (moves 1 cell alone). Read in .seat_poll_cell_weights() and seat_poll_decay_params() in",
    "R/seat_poll_blend.R; reaches every entry point through the blend."),
  AUSPOL_SEAT_POLL_MRP_NAME = paste(
    "SHIPPED 2026-10-09 with DECAY and PRIOR (data fix: an MRP release under 20 seats named MRP). Read in seat_poll_shares() in",
    "R/seat_poll_blend.R; reaches every entry point through the blend."),
  AUSPOL_SEAT_POLL_PRECISION_BLEND = paste(
    "SHIPPED 2026-10-18 as arm H (deciding-runs/20261018-2009-seatpoll-H). ARM, off: did not clear 2026-10-09 (+0.0000, SE 0.0037). Read in seat_poll_blend_apply() and seat_poll_blend_table() in",
    "R/seat_poll_blend.R; needs AUSPOL_SEAT_POLL_DECAY=1."),
  AUSPOL_SEAT_POLL_PRIOR = paste(
    "SHIPPED 2026-10-09 at 0.75 (Pete's prior, same full run). Read in seat_poll_weight() via .seat_poll_prior() in R/seat_poll_blend.R,",
    "which every entry point reaches through the blend."),
  AUSPOL_SEAT_POLL_PRIOR_SD = paste(
    "SHIPPED 2026-10-09 at 0.25, the prior's sd; read with AUSPOL_SEAT_POLL_PRIOR in .seat_poll_prior()."),
  AUSPOL_SEAT_POLL_HANDKEYED = paste(
    "SHIPPED 2026-10-06 (Pete override). Read in .read_seat_polls_file() in R/seat_poll_blend.R; reaches every entry point through the blend."),
  AUSPOL_SEAT_POLL_IND_MAP = paste(
    "SHIPPED 2026-10-06 (Pete override). Read in seat_poll_shares() in R/seat_poll_blend.R; reaches every entry point through the blend."),
  AUSPOL_SEAT_POLL_IND_WEIGHT = paste(
    "SHIPPED 2026-10-06 (Pete override). Read in R/seat_poll_blend.R (.ind_weight_on(), seat_poll_blend_apply()); reaches every entry",
    "point through the blend. It errors if combined with AUSPOL_SEAT_POLL_MATCH=perpoll."),
  AUSPOL_SEAT_POLL_MATCH = paste(
    "TESTING, default 'class' (plans/prereg-seat-poll-per-poll-match-2026-09-29.md). Read in R/seat_poll_blend.R; 'perpoll' is built for",
    "blend mode 1 only and backtests only until shipped, so no live wiring is expected."),
  AUSPOL_SEAT_POLL_SOURCES = paste(
    "TESTING, default 'all' (plans/prereg-seat-poll-public-only-2026-09-29.md). Read in seat_poll_shares() in R/seat_poll_blend.R, which",
    "every entry point reaches; the harness grep cannot see it."),
  AUSPOL_SEAT_POLL_TPP_SOURCE = paste(
    "TESTING, default 'all' (plans/prereg-seat-poll-tpp-direct-2026-09-30.md). Read in R/seat_poll_joint.R, which implements blend",
    "mode 3 (joint primary and two-party weights); it only matters under that mode."),
  AUSPOL_SEAT_POLL_W_SINGLE_CLUSTER = paste(
    "SHIPPED 2026-10-07 (bug fix: a weight fitted on one cluster gets SE Inf, not ~0). 'legacy' restores the old factor for screening only.",
    "Read at R/seat_poll_blend.R line ~393 inside all three weight fits, so every entry point gets it."),
  AUSPOL_SEAT_SWING_PORT_NOCLIFF = paste(
    "PREREG PENDING, default 0 (built 2026-10-05). Read inside R/seat_swing_port.R, which the nsw/qld/sa/vic/wa harnesses and",
    "fit_seats_full.R all call; only the wa harness also names it (an output-filename tag), and scripts/dry_run_seat_swing_port_wa.R sets it.",
    "So the matrix's wa-only 'yes' is a naming artefact, not wiring."),
  AUSPOL_SEAT_SWING_PORT_RESID = paste(
    "ARM, default 0 (audit F8, built 2026-10-25; plans/prereg-postxgb-resid-net-2026-10-25.md). UNIVERSAL via R/: read in",
    "R/seat_swing_port.R (seat_swing_port_resid_on), which every state harness and fit_seats_full.R reach through seat_swing_port_apply();",
    "no entry point names it. The federal harness has no port, so it is untouched by construction."),
  AUSPOL_SEAT_SWING_PORT_3C = paste(
    "ARM, default 0 (built 2026-10-25; plans/prereg-seat-swing-port-3c-2026-10-25.md). UNIVERSAL via R/: read in",
    "R/seat_swing_port_3c.R (seat_swing_port_3c_mode), called from seat_swing_port_fs()/seat_swing_port_coef() in R/seat_swing_port.R,",
    "which every state harness and fit_seats_full.R reach through seat_swing_port_apply(); no entry point names it. The federal",
    "harness has no port, so it is untouched by construction."),
  AUSPOL_SEAT_SWING_PORT_3C_W = paste(
    "ARM, default 0 (same prereg): the fixed weight for AUSPOL_SEAT_SWING_PORT_3C=1, read in R/seat_swing_port_3c.R",
    "(seat_swing_port_3c_w); same reach as AUSPOL_SEAT_SWING_PORT_3C, and inert unless that switch is 1."),
  AUSPOL_POSTXGB_RESID_NET = paste(
    "ARM, default 0 (audit F8, built 2026-10-25; plans/prereg-postxgb-resid-net-2026-10-25.md). UNIVERSAL via R/: read in",
    "R/seat_predictions.R (postxgb_resid_net_on), the default of current_seat_predictions(), which every post-xgb table fit reads",
    "in all seven harnesses and fit_seats_full.R; no entry point names it. Federal harness: its federal rows never move, but tables",
    "that pool state rows (demographic, leader seat) do, so fed pairs can change."),
  AUSPOL_SEAT_SWING_PORT_WA = paste(
    "SHIPPED 2026-10-06 (Pete override; mode 2). WA-ONLY by design (Pete: 'why is WA special?'; wa2025 -0.0064 log loss, nothing else",
    "moves): read in R/seat_swing_port.R and the wa harness only. Mode 2 pools WA cycles for WA targets alone, so the other",
    "harnesses and the live Victoria run are intentionally untouched."),
  AUSPOL_SHIP_TIME_FORWARD = paste(
    "SHIPPED as a leak fix (ledger v51, 2026-09-29). Read in R/split_slope.R, which the six harnesses use for the minor-slope tiers;",
    "fit_seats_full.R does not name split_slope (function-name grep), so the published path is not shown to read it. Not traced further."),
  AUSPOL_SITTING_MEMBER_ADJ = paste(
    "ARM, not shipped (default 0; plans/prereg-sitting-member-baseline-2026-09-28.md). Read in R/xgb_primary_override.R and",
    "scripts/fit_xgb_primary_v6.R, i.e. at xgb training and in the override, not in a harness."),
  AUSPOL_DEPARTED_POOL = paste(
    "ARM, not shipped (default 0; plans/prereg-departed-slope-pool-2026-11-05.md). Read through .departed_pool_on() in",
    "R/split_slope.R's fit_major_departed_slope(), which every harness and fit_seats_full.R call, so live and backtests share it."),
  AUSPOL_SLOPE_SHRINK = paste(
    "ARM, not shipped (default 0; plans/prereg-slope-shrinkage-2026-09-28.md). Read through .slope_shrink_on() in R/split_slope.R,",
    "which the six harnesses call; if adopted it needs a published-forecast check since fit_seats_full.R does not name split_slope."),
  AUSPOL_STATE_POLL_EXTRA = paste(
    "FITTING-TIME, TESTING (default 0; plans/prereg-state-polls-extra-2026-10-02.md). Read only in scripts/build_state_deviation_features.R,",
    "which builds the state-deviation features the xgb model trains on."),
  AUSPOL_STATE_POLL_POOL = paste(
    "SHIPPED v60 2026-10-02 (Pete overrode the prereg clause). FEDERAL-HARNESS-ONLY by design: pools a state signal from seat polls before",
    "the seat-poll blend (R/state_poll_pool.R); published_flags.R states 'federal harness only'. Only backtest_candidate_fed.R calls it."),
  AUSPOL_TIME_FORWARD_FITS = paste(
    "SHIPPED as a leak fix (2026-09-28): every constant fitted inside base_pred learns only from earlier elections. Read in",
    "R/time_forward.R and R/fundamentals_tf.R (also part of cache keys), below the harness grep; reaches every entry point."),
  AUSPOL_UPSET_FLOOR = paste(
    "REFUSED 2026-10-02 (Brier guard: 0.0894 -> 0.0904 against a 0.0005 limit; plans/prereg-upset-floor-2026-10-02.md, ",
    "DECISIONS.md 2026-10-02), default 0, code kept. Not a per-harness switch by design: it is stage 6b, applied by ",
    "scripts/rebuild_forecasts.sh (scripts/apply_upset_floor.R) to the pooled harness output, and read live by ",
    "fit_seats_full.R and scripts/promote_rebuild.R; so no harness reads it."),
  AUSPOL_XGB_BASE_DELTA = paste(
    "SHIPPED 2026-10-06 with AUSPOL_REENTRY='majors'. HARNESS-ONLY by design: read inside xgb_primary_override() (R/xgb_primary_override.R,",
    "R/xgb_base_delta.R); the live forecast gets the same effect through base_margin (xgb_primary_predict_live())."),
  AUSPOL_XGB_BASE_DELTA_TOL = paste(
    "SHIPPED companion of AUSPOL_XGB_BASE_DELTA (tolerance in percentage points); read only in R/xgb_base_delta.R, so inert unless that",
    "switch is '1'. Harness-only for the same reason."),
  AUSPOL_XGB_BASE_RECORD = paste(
    "Measurement plumbing, not a model change (default 0): scripts/rebuild_forecasts.sh sets it for stage 1 so the disabled override",
    "writes the reference shares AUSPOL_XGB_BASE_DELTA compares against. Read in R/xgb_primary_override.R only."),
  AUSPOL_XGB_BOOTH = paste(
    "FITTING-TIME, TESTING (default 0; plans/prereg-booth-features-2026-10-02.md). Booth spread / early-vote gap xgb features; read in",
    "scripts/fit_xgb_primary_v6.R and scripts/promote_rebuild.R, baked into the trained model."),
  AUSPOL_XGB_COUNCIL = paste(
    "FITTING-TIME. SHIPPED v58 2026-10-02: council-history xgb features, read in scripts/fit_xgb_primary_v6.R and",
    "scripts/promote_rebuild.R; baked into the trained model artifact, so no harness reads it."),
  AUSPOL_XGB_DEPARTED_SIDE = paste(
    "FITTING-TIME, ARM (default 0; plans/prereg-departed-member-sides-2026-09-28.md). Adds own_departed_i / opp_departed_i xgb features via",
    "add_departed_side() (R/departed_side.R), called from fit_xgb_primary_v6.R and _v6_final.R; baked into the trained model."),
  AUSPOL_XGB_ENDORSE = paste(
    "FITTING-TIME. SHIPPED v59 2026-10-02: Climate 200 / Voices endorsement xgb features, read in scripts/fit_xgb_primary_v6.R and",
    "scripts/promote_rebuild.R; baked into the trained model."),
  AUSPOL_XGB_ENSEMBLE = paste(
    "FITTING-TIME. SHIPPED v58 2026-10-02: K=3 seed-varied xgb fits averaged. Read in fit_xgb_primary_asat.R and fit_xgb_primary_v6_final.R",
    "(training only), so no harness or live read exists."),
  AUSPOL_XGB_SEED = paste(
    "FITTING-TIME: the xgb training seed (fit_xgb_primary_*, fit_xgb_flows_asat.R). Varied only to measure how much an equally valid refit",
    "moves the metrics (plans/noise-floor-2026-10-02.md); no harness or live read."),

  # ---- Added 2026-10-30: the 29 switches registered at their inline defaults (MR4), plus the three night-replay rows.
  # Every value is the default each reader already had, so each gap below is the switch's existing reach, not new.
  AUSPOL_BUCKET_SPLIT_SRC = paste(
    "FILE CHOICE for AUSPOL_BUCKET_SPLIT: read inside candidate_bucket_ratio() (R/forecast_statewide.R), so it has",
    "AUSPOL_BUCKET_SPLIT's reach (its row above); the entry-point columns cannot see a read two calls down."),
  AUSPOL_BUCKET_TOTAL_SRC = paste(
    "FILE CHOICE for AUSPOL_BUCKET_TOTAL: read inside candidate_bucket_total() (R/forecast_statewide.R, called from",
    "R/forecast_mode.R); inert at the published AUSPOL_BUCKET_TOTAL=poll."),
  AUSPOL_ELASTIC_FALL = "HARNESS-ONLY ARM PARAMETER (nsw/qld/sa/vic): inert at AUSPOL_ELASTIC_OVER=0; live has no elastic floor.",
  AUSPOL_ELASTIC_OVER = paste(
    "HARNESS-ONLY ARM, off (nsw/qld/sa/vic; fed reads it for the filename tag only). WA and live have no elastic",
    "floor, never built there because the arm never shipped."),
  AUSPOL_FALLBACK_FLOW_SD = "HARNESS-ONLY ARM, off: Queensland's simulation only; never shipped, so not ported.",
  AUSPOL_FLOW_ON_PRIMARY = "HARNESS-ONLY ARM, off: federal harness only; never shipped, so not ported.",
  AUSPOL_FLOW_POOL_VOLATILE = "HARNESS-ONLY ARM, off: federal harness only; never shipped, so not ported.",
  AUSPOL_FLOW_PRIORS = paste(
    "HARNESS-ONLY, federal: how many prior elections build the federal flow table. The state harnesses and live",
    "build their flows from their own sources and have no such count."),
  AUSPOL_FLOW_SD_BY_SOURCE = paste(
    "HARNESS-ONLY ARM, off: federal harness only. Carries a dormant loop leak like PARTY_COR's",
    "(NEXT-STEPS, harness hygiene); fix it before any arm switches it on."),
  AUSPOL_FLOW_TREND = "HARNESS-ONLY ARM, off: federal harness only; never shipped, so not ported.",
  AUSPOL_FLOW_TREND_CLASSES = "HARNESS-ONLY ARM PARAMETER: federal harness, inert at AUSPOL_FLOW_TREND=0.",
  AUSPOL_FLOW_UNC = "HARNESS-ONLY ARM, off: Victorian harness only (40-replicate flow ensemble); never shipped.",
  AUSPOL_FLOW_VOL_THRESHOLD = "HARNESS-ONLY ARM PARAMETER: federal harness, inert at AUSPOL_FLOW_POOL_VOLATILE=0.",
  AUSPOL_IND_TREND = "HARNESS-ONLY ARM, off: federal harness only; never shipped, so not ported.",
  AUSPOL_MAJOR_SLOPES = "HARNESS-ONLY ARM, off: NSW harness only; never shipped, so not ported.",
  AUSPOL_MINOR_POLL_ADJ = "HARNESS-ONLY ARM, off: federal harness only; never shipped, so not ported.",
  AUSPOL_MP_SLOPE_GRN = paste(
    "HARNESS-ONLY, off (all seven harnesses): '1' keeps a Greens member slope. Live drops the Greens row with no",
    "switch (fit_seats_full.R MP tier), which is the same behaviour as the published 0."),
  AUSPOL_NIGHT_DUMP = "REPLAY TOOLING (issue #160): read by the Victorian harness only, to save state for scripts/night_replay.R; no number changes.",
  AUSPOL_NIGHT_REPLAY_FRAC = paste(
    "REPLAY ONLY (issue #153): read in R/night_update.R from the Victorian harness's replay path; election night itself",
    "runs R/night_runner.R, not the harness, so no other entry point reads it."),
  AUSPOL_NIGHT_TCP = "REPLAY ONLY (issue #161): Victorian harness, with AUSPOL_NIGHT_REPLAY_FRAC set; inert otherwise.",
  AUSPOL_NSW_EST_FLOOR = paste(
    "FITTING-TIME: read by scripts/fit_nsw.R (run_all.R), a min_n floor in the NSW estimation (CONSTANTS);",
    "no harness or live read."),
  AUSPOL_NSW_EXHAUST = "HARNESS-ONLY, SHIPPED \"1\" 7 Nov 2026: NSW harness only (optional-preferential exhaustion in the seat simulation; plans/prereg-nsw-exhaust-tcp-2026-11-07.md). The only optional-preferential election in the backtests; live Victoria is compulsory preferential.",
  AUSPOL_NSW_EXHAUST_TF = "HARNESS-ONLY, SHIPPED \"1\" 8 Nov 2026 (leak fix): NSW harness reads exhaust rates only from elections before the target; \"0\" is the 7 Nov read of the target year's own row.",
  AUSPOL_NSW_EXHAUST_SRC = "HARNESS-ONLY, SHIPPED \"measured\" 8 Nov 2026 (Pete): NSW exhaust rates from NSWEC DOP pages (scripts/build_nsw_exhaust_measured.R, run in rebuild stage 6); plans/prereg-nsw-exhaust-measured-minors-2026-11-08.md.",
  AUSPOL_NSW_EXHAUST_MEAS_MAJORS = "HARNESS-ONLY, SHIPPED \"0\" 8 Nov 2026 with AUSPOL_NSW_EXHAUST_SRC=measured: majors' exhaust stays 0.",
  AUSPOL_SEAT_FLOW_PERSIST = "HARNESS-ONLY, SHIPPED \"1\" 8 Nov 2026 (Pete override): federal harness only (R/seat_flow_persist.R); inputs frozen in git; plans/prereg-seat-flow-persistence-2026-11-08.md.",
  AUSPOL_FLOW_CARRY = "UNIVERSAL VIA R/, off (ARM, plans/prereg-flow-carry-2026-12-01.md): read in R/flow_carry.R, applied in seat_state_sim() (every harness's final simulation) and fit_seats_full.R; the harness columns read NO because the read is in R/, not the scripts.",
  AUSPOL_FLOW_RANKING = "UNIVERSAL VIA R/, off (ARM, plans/prereg-flow-ranking-model-2026-12-01.md): read in R/flow_ranking.R flow_ranking_mode(), applied in seat_state_sim() (every harness's final simulation) and fit_seats_full.R (flow_ranking_matrix()); the harness columns read NO because the read is in R/, not the scripts.",
  AUSPOL_FLOW_RANKING_SET = "UNIVERSAL VIA R/: which ranking setting AUSPOL_FLOW_RANKING fits (R/flow_ranking.R flow_ranking_setting()); inert while that switch is \"0\".",
  AUSPOL_FLOW_CARRY_PRIOR = "UNIVERSAL VIA R/, off: Pete's stated pair level for AUSPOL_FLOW_CARRY (R/flow_carry.R .fc_prior_env()), same wiring.",
  AUSPOL_ONP_FLOW_SENATE = "UNIVERSAL VIA R/, Pete's call (prereg-flow-carry amendment 4): read in R/onp_flow_senate.R and applied inside onp_flow_cal(), which xgb_flow_conditional_override_for() calls for every harness and fit_seats_full.R.",
  AUSPOL_ONP_FLOW_SENATE_GAP = "UNIVERSAL VIA R/, off (ARM, plans/prereg-onp-senate-house-gap-2026-12-01.md): read in onp_flow_cal() (R/onp_flow_cal.R), fitted in R/onp_flow_senate.R, so every harness and fit_seats_full.R.",
  AUSPOL_ONP_FLOW_SENATE_COND = "UNIVERSAL VIA R/, off (ARM, plans/prereg-onp-flow-vic-conditioned-2026-12-01.md): read in onp_flow_cal() (R/onp_flow_cal.R), rates in R/onp_flow_senate.R, so every harness and fit_seats_full.R.",
  AUSPOL_ONP_FLOW_SENATE_SHARED = "UNIVERSAL VIA R/, off (ARM, plans/prereg-onp-flow-vic-conditioned-2026-12-01.md amendment 1): read in onp_anchor_args() via seat_state_sim() (every harness) and directly in fit_seats_full.R.",
  AUSPOL_ONP_FLOW_TCP_HIST ="UNIVERSAL VIA R/, off (ARM, plans/prereg-onp-flow-vic-conditioned-2026-12-01.md): read in onp_flow_cal() (R/onp_flow_cal.R). Acts only for targets after an election with two-candidate composites (vic2026), so every backtest is unchanged by construction.",
  AUSPOL_ONP_FLOW_CAL_NEFF ="UNIVERSAL VIA R/, off (ARM, prereg-flow-carry amendment 6): read in onp_flow_cal(), which every harness and fit_seats_full.R reach through xgb_flow_conditional_override_for().",
  AUSPOL_FLOW_CARRY_PRIOR_SD = "UNIVERSAL VIA R/: prior sd for AUSPOL_FLOW_CARRY_PRIOR (R/flow_carry.R flow_carry_for()); inert without it.",
  AUSPOL_SEAT_FLOW_PERSIST_SHRINK = "HARNESS-ONLY, off: per-seat precision shrinkage n/(n+k) for AUSPOL_SEAT_FLOW_PERSIST (prereg amendment 2).",
  AUSPOL_BYELECTION_RESULTS = "DATA PATH, \"\" = the shipped by-election table; a path points the two readers at another copy (screens of a data completion).",
  AUSPOL_NT_TRANSFER = "HARNESS-ONLY, NT: forces candidate transfer on/off; empty (published) keeps it tied to the slope mode.",
  AUSPOL_PARTY_SD = paste(
    "HARNESSES (all): the flat 1.5-point party sd. Live passes the same 1.5 as a literal (CONSTANTS, 'flat statewide",
    "reference, live'), so the gap is the literal, not a different value."),
  AUSPOL_REENTRY_SD_K = "HARNESS-ONLY ARM, off (every harness): re-entry sd widening; never shipped, so not in live.",
  AUSPOL_SA_FLOW_EST = "HARNESS-ONLY, SA: SA flow estimation, on; the SA harness's own flow source, nothing to port.",
  AUSPOL_SALIENCE_SURGE = "HARNESS-ONLY ARM, off: federal harness's hazard surge, superseded by surge-v2 (AUSPOL_SURGE_V2).",
  AUSPOL_SMOOTH = paste(
    "HARNESSES fed/nt/wa: flow smoothing passed to the simulation. nsw/qld/sa/vic and fit_seats_full.R hardcode the",
    "same SMOOTH <- 0.15 (checked 2026-10-30), so the gap is a literal, not a different value."),
  AUSPOL_WA_TRANSFER = "HARNESS-ONLY, WA: forces candidate transfer on/off; empty (published) keeps it tied to the slope mode.",
  AUSPOL_XGB_NOTIONAL = "FITTING-TIME, on: x_notional_adj feature in scripts/fit_xgb_primary_v6.R; baked into the trained model.",
  AUSPOL_XGB_RAW_LEVEL = "FITTING-TIME ARM, off: raw level features in scripts/fit_xgb_primary_v6.R; never shipped.",
  AUSPOL_XGB_RETIRING_MP = "FITTING-TIME ARM, off: retiring_mp_tenure feature in scripts/fit_xgb_primary_v6.R; never shipped.",
  # ---- Added 2026-11-14: three switches of 12-14 Nov that printed MR2!.
  AUSPOL_EVENTUAL_FIXES = paste(
    "DATA CORRECTION, on since 12 Nov: load_eventual_results() in R/fundamentals.R fixes known errors in the anchor's",
    "eventual-results.csv (EVR1 line); every path that reads past results reaches it, below the entry-point grep."),
  AUSPOL_PAID_POLL_CORRECT = paste(
    "SHIPPED 2026-11-13 (Pete; plans/prereg-paid-poll-correction-2026-11-13.md). Read in R/paid_poll.R via trend_as_at()",
    "in R/projection.R, which every harness and fit_seats_full.R call to fit the statewide trend (PDP1 line)."),
  AUSPOL_SEAT_POLL_PAID_LEAN = paste(
    "SHIPPED 2026-11-14 as Pete's override (plans/prereg-seat-paid-lean-2026-11-14.md amendment 3). Read in",
    "R/seat_paid_lean.R from .seat_poll_shares_impl() in R/seat_poll_blend.R, which every harness and fit_seats_full.R",
    "reach through seat_poll_shares() (SPQ1/SPQ2 lines)."),
  # ---- Added 2026-11-24.
  AUSPOL_ONP_FLOW_KEYS = paste(
    "DEAD EXPERIMENT, off: both arms (cond, cond2) refused on 35 elections 24 Nov (plans/prereg-onp-flow-keys-2026-11-24.md).",
    "Read in R/xgb_flow_override.R inside xgb_flow_conditional_override_for(), which every harness and fit_seats_full.R",
    "call for per-seat flows (ONK1 line)."),
  # ---- Added 2026-11-26.
  AUSPOL_ONP_FLOW_CAL = paste(
    "ARM, off: One Nation pairwise flow calibration (plans/prereg-onp-flow-calibration-2026-11-26.md). Read in",
    "R/onp_flow_cal.R, called at the end of xgb_flow_conditional_override_for(), which every harness and",
    "fit_seats_full.R call for per-seat flows (ONC0/ONC1 lines)."),
  AUSPOL_ONP_FLOW_CAL_K = paste(
    "Shrinkage constant for AUSPOL_ONP_FLOW_CAL, read in R/onp_flow_cal.R; inert while that switch is 0.")
)

fmt_row <- function(sw) {
  vals <- as.character(M[switch == sw, -"switch", with = FALSE])
  note <- CLASSIFY[[sw]]
  universal <- all(vals == "yes")  # "yes*" is deliberately NOT "yes" here
  list(vals = vals, note = note, universal = universal)
}

cols <- names(FILES)
L <- c(
  "# Model registry\n",
  sprintf("**Generated %s by `scripts/build_model_registry.R`. Do not hand-edit** --", today),
  "rerun the script instead. Regenerate whenever a switch is added to",
  "`published_flags.R` or a harness's wiring changes.\n",
  "This exists because \"now works in every harness\" has been claimed and been",
  "wrong twice (AUSPOL_SEED hardcoded in WA; AUSPOL_SEAT_SD_MULT never reaching",
  "`fit_seats_full.R` at all), both found 2026-09-09 by checking every switch by",
  "hand instead of trusting the prior claim. The table below is regenerated from",
  "the actual scripts, not remembered.\n",
  "`yes*` means the switch's NAME is present in the file (often only in a",
  "disclosure comment explaining that it is NOT wired) but is not functional",
  "wiring -- see the explained section below for which ones and why.\n",
  "## What each entry point is\n",
  "| entry point | what it is | jurisdiction |",
  "|---|---|---|",
  "| `fit_seats_full.R` | **the published forecast** -- the only script whose output is real | Victoria (live target) |",
  "| `backtest_candidate_fed.R` | backtest harness | Federal |",
  "| `backtest_candidate_nsw.R` | backtest harness | New South Wales |",
  "| `backtest_candidate_qld.R` | backtest harness | Queensland |",
  "| `backtest_candidate_sa.R` | backtest harness | South Australia |",
  "| `backtest_candidate_vic.R` | backtest harness | Victoria |",
  "| `backtest_candidate_wa.R` | backtest harness | Western Australia |\n",
  "All seven share one `R/` package core (`simulate_seat_contests()`,",
  "`reentry_prior.R`, `salience_surge.R`, etc.) -- differences between them are",
  "in which switches each one WIRES and which data source each reads, not in",
  "separate model code.\n",
  sprintf("## Switch parity (%d switches from `published_flags.R`, %d entry points)\n",
          length(switches), length(cols)),
  paste0("The last column lists the `R/` files whose code (not comments) reads the switch. A row of ",
         "`NO`s with a file there is shared-function wiring: every entry point that calls that ",
         "function honours it. Presence is still not value: a hardcoded constant beside the read ",
         "(audit F3) or a swapped table (F10) scores \"yes\" here.\n"),
  paste0("| switch | ", paste(cols, collapse = " | "), " | read in `R/` |"),
  paste0("|---|", paste(rep("---", length(cols)), collapse = "|"), "|---|")
)
RREAD <- vapply(switches, r_readers, character(1))

for (sw in switches) {
  r <- fmt_row(sw)
  row <- paste0("| `", sw, "` | ", paste(r$vals, collapse = " | "), " | ", RREAD[[sw]], " |")
  L <- c(L, row)
}

L <- c(L, "\n## Every non-universal switch, explained\n")
for (sw in switches) {
  r <- fmt_row(sw)
  if (r$universal) next
  # THREE categories, not two. Until 2026-09-09 anything without "OPEN GAP" in
  # its note fell into "intentional / dead experiment" -- which mislabelled
  # AUSPOL_DEFECT_POOLED (adopted, shipping, correctly wired via a shared
  # R/ function so it shows "NO" everywhere in the mechanical matrix above)
  # as a dead experiment, directly under a note explaining it ships. Found by
  # the review gate reading the generated doc, not the code.
  # FOUR now, and the third one's trigger was too narrow. It matched only a note
  # beginning "ADOPTED", so AUSPOL_FLOW_FRAG -- shipped 2026-09-15, its note
  # beginning "SHIPPED" because that is the word published_flags.R uses --
  # printed as a dead experiment on the day it shipped, which is the identical
  # failure this comment was written about. Match both words.
  open_gap <- !is.null(r$note) && grepl("OPEN GAP", r$note)
  adopted  <- !is.null(r$note) && grepl("^(ADOPTED|SHIPPED)\\b", r$note)
  # A switch only the FITTING scripts read reaches the harnesses through the
  # saved artifact, so an all-NO row is the correct answer rather than a gap.
  fitting  <- !is.null(r$note) && grepl("FITTING-TIME", r$note)
  tag <- if (is.null(r$note)) "**UNEXPLAINED -- audit this**"
         else if (open_gap) "**OPEN GAP**"
         else if (fitting) "**shipped, fitting-time switch (reaches harnesses via the artifact)**"
         else if (adopted) "**adopted, shared-function wiring**"
         else "intentional / dead experiment"
  L <- c(L, sprintf("- **`%s`** (%s): %s", sw,
                    tag, if (is.null(r$note)) "no classification recorded -- add one to CLASSIFY in scripts/build_model_registry.R" else r$note))
}

unexplained <- Filter(function(sw) is.null(CLASSIFY[[sw]]) && !fmt_row(sw)$universal, switches)

# MR4: every AUSPOL_* name the code reads with Sys.getenv("...") must be registered in published_flags.R or listed in
# scripts/non_model_switches.R (Pete, 2026-10-29: 140 had drifted in unlisted). Reads on comment lines don't count.
# The scan lives in scripts/non_model_switches.R (mr4_scan()) so tests/testthat/test-switch-registry.R can fail CI on it.
source("scripts/non_model_switches.R")
.mr4 <- mr4_scan(".")
.registered <- .mr4$registered; .read_names <- .mr4$read
unlisted <- .mr4$unlisted; stale_listed <- .mr4$stale_listed; both <- .mr4$both
L <- c(L,
       "\n## Gaps the switch-presence matrix cannot see\n",
       "A grep for a switch's name proves the name is mentioned, not that the",
       "VALUE it's set to is fully honoured. Hand-maintained because there is no",
       "mechanical test for \"is this harness doing the whole thing the switch",
       "asks for\":\n",
       "- **`AUSPOL_DEV_SLOPE_MODE=screened` was only half-honoured in WA and NT**",
       "  until 2026-10-15: conditional slopes only, no `salience_permit_for()`/",
       "  `screened_slopes()`. Now wired as in Victoria (`BW1s`/`BNT1s` print the",
       "  path taken). One difference kept: WA/NT zero IND before the hold-aware",
       "  renormalisation, so a hold survives IND zeroing there; Victoria's plain",
       "  renormalisation after zeroing undoes it.\n",
       "## Fixed this session (2026-09-08/09), for history\n",
       "- WA's `SEED` was a hardcoded literal (`20260825L`), ignoring",
       "  `AUSPOL_SEED` entirely -- every WA run before 2026-09-09 used one fixed",
       "  seed regardless of the env var. Fixed; WA's *default* seed (20260825)",
       "  still differs from the other five harnesses' (42), unchanged on",
       "  purpose so nothing already published moved silently.",
       "- `AUSPOL_SEAT_SD_MULT`, `AUSPOL_FALLBACK_SMOOTH` and `AUSPOL_FLOW_SD`",
       "  were registered in `published_flags.R` and honoured by all six",
       "  backtest harnesses, but never wired into `fit_seats_full.R` at all.",
       "  Fixed 2026-09-09; harmless while shipped at their no-op defaults.\n",
       "## Switches a harness FORCES away from its published value\n",
       paste0("Honouring a switch and running at its published value are different ",
              "questions, and this table asked only the first until 2026-09-14. A ",
              "harness that reads a switch and then `Sys.setenv()`s it scores a clean ",
              "\"yes\" above while measuring a configuration the forecast does not ship. ",
              "Detected mechanically below, so it cannot go stale.\n"),
       if (is.null(FORCED) || !nrow(FORCED))
         "MR3  no harness forces a switch away from its published value.\n"
       else c(
         sprintf("**MR3! %d harness/switch pair(s) run at a non-published value.** Any figure that pools these harnesses with the others compares two configurations.\n",
                 nrow(FORCED)),
         "| switch | harness | forced to | published |",
         "|---|---|---|---|",
         sprintf("| `%s` | `%s` | **%s** | %s |",
                 FORCED$switch, FORCED$harness, FORCED$forced, FORCED$published),
         paste0("\nA forced value is not automatically a bug, but it must be recorded in ",
                "`published_flags.R` and weighed whenever figures from these harnesses are pooled. ",
                "(History: until 2026-10-03 `fed` and `nsw` forced `AUSPOL_SALIENCE_EXPECTED` and ",
                "`AUSPOL_SALIENCE_EXP_SD` to 1 on purpose, commit `01c8e1c`; that was removed, ",
                "see `docs/reviews/fed-nsw-snapshot-gap-2026-10-03.md`.)\n")),
       "## Coverage check\n",
       if (length(unlisted))
         sprintf("**MR4! %d AUSPOL_* switch(es) read in code are neither in published_flags.R nor in scripts/non_model_switches.R: %s.** Register a model switch at its current default, or list a run/diagnostic/builder one.\n",
                 length(unlisted), paste(unlisted, collapse = ", "))
       else
         sprintf("MR4  every AUSPOL_* switch read in code (%d) is registered (%d) or listed as not a model switch (%d).\n",
                 length(.read_names), length(intersect(.read_names, .registered)), length(intersect(.read_names, names(NON_MODEL_SWITCHES)))),
       if (length(stale_listed)) sprintf("MR4! listed in non_model_switches.R but no longer read: %s.\n", paste(stale_listed, collapse = ", ")) else "",
       if (length(both)) sprintf("MR4! both registered and listed as not a model switch: %s.\n", paste(both, collapse = ", ")) else "",
       if (length(unexplained))
         sprintf("**MR2! %d switch(es) have a non-universal row with NO recorded classification: %s.** Add them to CLASSIFY in scripts/build_model_registry.R before trusting this table.",
                 length(unexplained), paste(unexplained, collapse = ", "))
       else
         sprintf("MR2  every non-universal switch (%d of %d) has a recorded classification.",
                 sum(!vapply(switches, function(sw) fmt_row(sw)$universal, logical(1))), length(switches)))

writeLines(L, "docs/MODEL-REGISTRY.md")
cat(sprintf("MR1  wrote docs/MODEL-REGISTRY.md: %d switches, %d entry points, %d non-universal\n",
            length(switches), length(cols),
            sum(!vapply(switches, function(sw) fmt_row(sw)$universal, logical(1)))))
if (length(unexplained)) cat(sprintf("MR2! %d unclassified: %s\n", length(unexplained), paste(unexplained, collapse = ", ")))
if (length(unlisted)) cat(sprintf("MR4! %d read but neither registered nor listed: %s\n", length(unlisted), paste(unlisted, collapse = ", "))) else
  cat(sprintf("MR4  all %d AUSPOL_* reads registered or listed\n", length(.read_names)))
if (length(stale_listed)) cat(sprintf("MR4! listed but no longer read: %s\n", paste(stale_listed, collapse = ", ")))
if (length(both)) cat(sprintf("MR4! registered AND listed: %s\n", paste(both, collapse = ", ")))
