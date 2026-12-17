# v6: v5's full feature set (seat-file + personal-vote + candidacy features)
# PLUS the salience/emergence features from v4 (jump, governed, permit,
# surge_h, is_recipient). Built to test a specific hypothesis: v5's live
# smoke-test showed a severe, previously-underappreciated side effect --
# statewide IND/OTH_RIGHT share collapses ~10x/~180x across Victoria's 87
# seats, 55 of 87 predicting IND=0 AND OTH_RIGHT=0 exactly. v5's features
# describe individual candidates/seats but give the model no way to say
# "this specific independent/minor candidate is showing real signs of a
# genuine emergence" -- exactly what jump/governed/permit/surge_h/is_recipient
# exist to signal. Without that, xgb has nothing to justify a non-trivial
# IND/OTH_RIGHT prediction anywhere and shrinks the whole class toward its
# typical near-zero outcome.
#
# Reuses v5's base-feature loop (scripts/fit_xgb_primary_v5.R) and v4's
# salience-population logic (scripts/fit_xgb_primary_v4.R) EXACTLY, including
# both bugs already found and fixed this session in v4: the SAL merge is
# deduplicated to one row per (pair,seat,party) before merging (an
# uncontrolled merge against governed_population()'s one-row-per-candidate
# output silently duplicated 6% of rows before this fix), and permit's
# NA-default is 1 (protect/flag), not 0 ("no claim" must not mean "verified
# safe" -- inverts salience_screen()'s own convention).
options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
# The published configuration for every switch the caller left unset: this
# script reads switches only from the environment, so without this a plain run
# used its own inline defaults, not what ships (v57's x_notional_adj, 2026-10-02).
source("scripts/published_flags.R"); apply_published_flags()
suppressMessages(library(data.table))
suppressMessages(library(xgboost))

OUT <- "output"
C <- fread(file.path(OUT, "candidacies.csv"), showProgress = FALSE)
# `pred_share` -- the sharedetail column this script reads and immediately
# renames to `base_pred` (see the setnames seam below; the "BASELINE (shipped
# model)" print further down and the seat_prev_pcv/dev_prev-style columns both
# come off it) -- is ONLY a
# genuine, independent baseline if it was pooled from sharedetail generated
# with AUSPOL_XGB_PRIMARY=0. The published default is "1", which makes every
# ordinary harness run overwrite `shares` with THIS model's own prior output
# before simulating -- so the ordinary "run harness, pool, refit" cycle trains
# v6 on its own recycled predictions and compounds with every iteration.
# Traced 2026-09-13 after it drifted a pair's log loss 0.5384 -> 0.8126 across
# repeated same-session refits with no code change. See the full explanation
# and the correct four-step procedure in scripts/pool_sharedetail.R's header.
SD <- fread(file.path(OUT, "pooled-sharedetail.csv"), showProgress = FALSE)

PAIRS <- list(
  list(election = "fed2007", prev = "fed2004", region = "fed"),
  list(election = "fed2010", prev = "fed2007", region = "fed"),
  list(election = "fed2013", prev = "fed2010", region = "fed"),
  list(election = "fed2016", prev = "fed2013", region = "fed"),
  list(election = "fed2019", prev = "fed2016", region = "fed"),
  list(election = "fed2022", prev = "fed2019", region = "fed"),
  list(election = "fed2025", prev = "fed2022", region = "fed"),
  list(election = "nsw2011", prev = "nsw2007", region = "nsw"),   # added 2026-10-13 (coverage program)
  list(election = "nsw2015", prev = "nsw2011", region = "nsw"),   # added 2026-10-13 (coverage program)
  list(election = "nsw2019", prev = "nsw2015", region = "nsw"),
  list(election = "nsw2023", prev = "nsw2019", region = "nsw"),
  list(election = "qld2012", prev = "qld2009", region = "qld"),   # added 2026-10-13 (coverage program)
  list(election = "qld2015", prev = "qld2012", region = "qld"),
  list(election = "qld2017", prev = "qld2015", region = "qld"),
  list(election = "qld2020", prev = "qld2017", region = "qld"),
  list(election = "qld2024", prev = "qld2020", region = "qld"),
  # sa2022 added 2026-09-12. It was scored by the backtest but absent from this
  # list, so 47 seat-elections ran on fallback paths while their log loss (0.9409,
  # the worst pair in the corpus, and 2 of its 4 seats where the actual winner got
  # <= 1e-4) was pooled in as though it measured the model. Its predecessor sa2018
  # could not be matched to it until the name-order bug in build_candidacies.R was
  # fixed the same day -- 0 of 219 candidates were recognised as returning.
  list(election = "sa2022",  prev = "sa2018",  region = "sa"),
  list(election = "sa2026",  prev = "sa2022",  region = "sa"),
  list(election = "sa2010",  prev = "sa2006",  region = "sa"),   # added 2026-10-13 (coverage program)
  list(election = "sa2014",  prev = "sa2010",  region = "sa"),
  list(election = "sa2018",  prev = "sa2014",  region = "sa"),
  list(election = "vic2010", prev = "vic2006", region = "vic"),   # added 2026-10-13 (coverage program)
  list(election = "vic2014", prev = "vic2010", region = "vic"),
  list(election = "vic2018", prev = "vic2014", region = "vic"),
  list(election = "vic2022", prev = "vic2018", region = "vic"),
  list(election = "vic2026", prev = "vic2022", region = "vic"),
  list(election = "wa2001",  prev = "wa1996",  region = "wa"),
  list(election = "wa2005",  prev = "wa2001",  region = "wa"),
  list(election = "wa2008",  prev = "wa2005",  region = "wa"),
  list(election = "wa2013",  prev = "wa2008",  region = "wa"),
  list(election = "wa2017",  prev = "wa2013",  region = "wa"),
  list(election = "wa2021",  prev = "wa2017",  region = "wa"),
  list(election = "wa2025",  prev = "wa2021",  region = "wa"),
  # Northern Territory, added 2026-10-13 (scripts/backtest_candidate_nt.R). The
  # rebuild does not run the NT harness yet (held out of the scoreboard), so there
  # is no NT sharedetail and these three print "XG6! no sharedetail rows ... ->
  # skip" below: listed so they join the moment the rebuild scores them.
  list(election = "nt2016",  prev = "nt2012",  region = "nt"),
  list(election = "nt2020",  prev = "nt2016",  region = "nt"),
  list(election = "nt2024",  prev = "nt2020",  region = "nt")
)
# WA salience data DOES exist now, for six of the seven WA pairs -- this
# comment was accurate for v1-v4 and became stale on 2026-08-27, when
# fetch_salience_v6.R's ELS list was extended to every WA election
# candidacies.csv has results for. output/salience-v6.csv has carried
# wa2005/2008/2013/2017/2021/2025 since then (40-100 candidates each with a
# non-zero search jump), and it sat unused because this filter still excluded
# the whole region. Found 2026-09-13 diagnosing why wa2001/wa2008 were the
# worst pairs in the corrected 23-pair corpus -- Kalgoorlie's independent
# winner (wa2008) was given probability 0.0000, and CLAUDE.md's own rule is to
# ask what the system already has before concluding data doesn't exist.
#
# Only wa2001 is excluded, not the whole region: 2001-02-10 predates Google
# Trends' own public data (which starts ~2004), so no fetch can ever produce
# a signal for that specific pair -- a genuine data-era limit, not a gap to
# close. Verified: fread("output/salience-v6.csv")[grepl("^wa", election)]
# has zero rows for wa2001 and never will.
#
# NOTE: this does not guarantee Kalgoorlie itself improves. Its own winner's
# jump is exactly 0 in the fetched data -- he was a sitting member who had
# already publicly quit his party months before the campaign window this
# jump statistic measures against, so his search interest was an elevated,
# sustained story rather than a last-8-weeks spike. Measured before claiming
# either way; see docs/reviews/ for the result.
# The NT has no salience rows either (fetch_salience_v6.R never covered it).
SAL_PAIRS <- Filter(function(p) !identical(p$election, "wa2001") && !identical(p$region, "nt"), PAIRS)
SURGE_CANON <- list(
  list(election = "fed2010", prev = "fed2007", region = "fed"),
  list(election = "fed2013", prev = "fed2010", region = "fed"),
  list(election = "fed2016", prev = "fed2013", region = "fed"),
  list(election = "fed2019", prev = "fed2016", region = "fed"),
  list(election = "fed2022", prev = "fed2019", region = "fed"),
  list(election = "vic2022", prev = "vic2018", region = "vic"),
  list(election = "vic2026", prev = "vic2022", region = "vic"),
  list(election = "nsw2023", prev = "nsw2019", region = "nsw"),
  list(election = "sa2026",  prev = "sa2022",  region = "sa"),
  list(election = "wa2008",  prev = "wa2005",  region = "wa")
)

# Anchor's incumbent strings are raw commission codes and never went through
# classify_party() -- so is_incumbent_party silently compared our party class
# (e.g. "OTH_RIGHT") against a bare code (e.g. "SFF") and was FALSE on every
# minor-party-held seat, no matter who actually held it. Found 2026-09-16
# chasing why the primary model missed the eventual OTH_RIGHT/IND winner by
# 30-40 points in four safe-and-wrong nsw2019 seats -- Orange's incumbent was
# "SFF" (Shooters, won a 2016 by-election) the whole time, and the model never
# got told that party was the incumbent.
#
# LIB/NAT/LNP -> LNP is classify_party()'s own Coalition rule. SFF -> OTH_RIGHT
# is classify_party()'s own CODE rule (R/parties.R:44) -- unambiguous, so
# reused directly. KAP (Katter's Australian Party) has no code rule in
# classify_party() because it is classified by NAME there, but the code alone
# is unambiguous everywhere it appears, so it is safe to hardcode here. CA is
# genuinely ambiguous in general (Centre Alliance federally since 2018 vs.
# Carers Alliance, fed2010, coded "CA" in candidacies.csv's party_ab) -- but
# an INCUMBENT is, by definition, a party that already won a seat, and Carers
# Alliance never did, so "CA" as an incumbent code can only mean Centre
# Alliance (Mayo, Rebekha Sharkie, continuously since 2016). That reasoning is
# specific to this field and does not license adding CA to classify_party()
# itself, which also has to classify losing candidates.
INCUMBENT_CODE_CLASS <- c(LIB = "LNP", NAT = "LNP", LNP = "LNP",
                          SFF = "OTH_RIGHT", KAP = "OTH_RIGHT", CA = "IND")
to_class <- function(p) ifelse(p %in% names(INCUMBENT_CODE_CLASS),
                               unname(INCUMBENT_CODE_CLASS[p]), p)

state_level <- function(el) {
  d <- C[C$election == el]
  if (!nrow(d) || !all(c("votes", "tot") %in% names(d))) return(NULL)
  d <- d[is.finite(d$votes)]
  st <- unique(d[, list(seat, tot)]); den <- sum(st$tot, na.rm = TRUE)
  if (!is.finite(den) || den <= 0) return(NULL)
  d[, list(level = 100 * sum(votes, na.rm = TRUE) / den), by = party]
}

cat("=== building v6 feature matrix (v5 base + salience/surge from v4) ===\n")
rows <- list()
seat_file_hits <- 0L; seat_file_pairs <- character(0)
for (pr in PAIRS) {
  lp <- state_level(pr$prev); ln <- state_level(pr$election)
  if (is.null(lp) || is.null(ln)) { cat(sprintf("XG6! no state level for %s -> skip\n", pr$election)); next }
  prevc <- C[C$election == pr$prev][, list(seat_prev_pcv = sum(pcv, na.rm = TRUE), n_cand_prev = .N), by = list(seat, party)]
  # SEAT_OUTPERF: how much this party beat its own statewide average in this
  # seat last time -- the size of whatever local factor (a personal vote, a
  # demographic lean, anything) makes this seat different from the state.
  # Built to size Pattern A from
  # docs/reviews/worst-seats-five-patterns-2026-09-13.md -- "a senior retiring
  # MP loses more personal vote than the flat retirement discount assumes" --
  # sized on all 349 retirement cases in the corpus (r=0.176, p=0.001), not
  # just the 5 that motivated it. Full trace, including why this stays
  # gated: docs/reviews/pattern-a-seat-outperf-2026-09-16.md.
  prevc <- merge(prevc, lp[, .(party, .state_prev_level = level)], by = "party", all.x = TRUE)
  prevc[, seat_outperf := seat_prev_pcv - .state_prev_level]
  prevc[, .state_prev_level := NULL]
  # NOTIONAL (REDISTRIBUTION-ADJUSTED) PRIOR, ON BY DEFAULT since 2026-09-13
  # (Pete's call). Exposed as its own signed feature rather than substituted
  # into `seat_prev_pcv`: a first version silently replaced it and barely
  # moved the model's prediction (xgboost only responds when a feature
  # crosses a learned split threshold, and a few points of additive
  # correction didn't cross one here; pooled RMSE actually got slightly
  # worse). This version gave the tree an explicit, learnable column instead
  # -- same fix shape as ret_exp's flat-rate predecessor -- and moved
  # Pearce's ALP prediction +4.55 toward the actual result. Pooled effect is
  # net-neutral either way (federal RMSE -0.007, overall +0.004): shipped
  # anyway because it is the methodologically correct baseline (booth-level
  # respread onto current boundaries -- the same technique Antony Green's
  # own notional margins use, leakage-free since a redistribution is public
  # well before polling day), not because it moves the pooled number. Full
  # trace: docs/reviews/notional-prior-redistribution-2026-09-13.md.
  # `x_notional_adj`: notional minus raw seat_prev_pcv, signed, 0 when no
  # redistribution data applies (`output/notional-baselines.csv`).
  # `seat_prev_pcv` itself untouched.
  prevc[, x_notional_adj := 0]
  if (identical(Sys.getenv("AUSPOL_XGB_NOTIONAL", "1"), "1")) {
    .nbf <- file.path(OUT, "notional-baselines.csv")
    if (file.exists(.nbf)) {
      NB <- fread(.nbf, showProgress = FALSE)
      # State redistributions too (AUSPOL_STATE_NOTIONAL, R/state_notional.R); empty when off.
      if (!exists(".SNB")) .SNB <- state_notional_baselines()
      if (nrow(.SNB)) NB <- rbind(NB, .SNB, fill = TRUE)
      nb_pair <- NB[election == pr$election & prior == pr$prev]
      if (nrow(nb_pair)) {
        nb_x <- nb_pair[, list(x_notional = sum(pcv, na.rm = TRUE)), by = list(seat, party)]
        prevc <- merge(prevc, nb_x, by = c("seat", "party"), all.x = TRUE)
        n_set <- sum(!is.na(prevc$x_notional))
        prevc[!is.na(x_notional), x_notional_adj := x_notional - seat_prev_pcv]
        prevc[, x_notional := NULL]
        cat(sprintf("XG6n  %s: x_notional_adj set for %d of %d (seat,party) cells\n",
                    pr$election, n_set, nrow(prevc)))
      } else {
        # SAY SO. The file existing is not the same as it covering THIS pair,
        # and a pair it does not cover runs with x_notional_adj = 0 for every
        # row -- identical to the feature being off, with nothing printed to
        # distinguish the two. fed2004->fed2007 is live in exactly this state:
        # build_notional_baselines.R's IDS table starts at 2007, so that pair
        # can never have a baseline. Anyone measuring the feature on it would
        # get a null result that reads as "no effect" rather than "never ran".
        cat(sprintf("XG6n! %s: no notional rows for this pair (prior %s) -- x_notional_adj stays 0 everywhere\n",
                    pr$election, pr$prev))
      }
    } else {
      cat(sprintf("XG6n! %s missing -- AUSPOL_XGB_NOTIONAL=1 had nothing to apply for %s\n",
                  .nbf, pr$election))
    }
  }
  # RETIRING-MP TENURE, off by default (AUSPOL_XGB_RETIRING_MP=1), tested in
  # isolation before any decision to ship. Working the AEF worst-seats table
  # 2026-09-13 (Parramatta/Monaro/Heathcote/Riverstone/Braddon/Richmond/
  # Morwell), the common shape was a SENIOR retiring member whose successor's
  # primary collapsed far more than the flat retirement discount assumes.
  # Ministerial/leadership status isn't in this corpus and would need real
  # hand-curated research; TENURE (consecutive terms served, known before
  # the target election, leakage-free) is a purely data-derived proxy that
  # DOES predict retention once a real bug in the sizing corpus was found and
  # fixed (a vanished/redistricted seat was misread as "party got 0 votes",
  # contaminating the naive correlation to nothing -- r=0.068, p=0.16). The
  # corrected corpus (scripts/build_retiring_mp_cases.R, 343 cases, 22
  # pairs): r=-0.111, p=0.039 -- 2-term retirees keep ~96.5% of their vote,
  # 3+ term retirees keep ~89-90%. Modest but real; Pete's call is to expose
  # it as a feature and let xgboost decide rather than refuse it on
  # correlation strength alone. 0 where no retiring member applies.
  prevc[, retiring_mp_tenure := 0]
  if (identical(Sys.getenv("AUSPOL_XGB_RETIRING_MP", "0"), "1")) {
    .rmf <- file.path(OUT, "retiring-mp-cases.csv")
    if (file.exists(.rmf)) {
      RM <- fread(.rmf, showProgress = FALSE)
      rm_pair <- RM[pair == pr$election]
      if (nrow(rm_pair)) {
        prevc <- merge(prevc, rm_pair[, .(seat, party, tenure)], by = c("seat", "party"), all.x = TRUE)
        n_set <- sum(!is.na(prevc$tenure))
        prevc[!is.na(tenure), retiring_mp_tenure := tenure]
        prevc[, tenure := NULL]
        cat(sprintf("XG6m  %s: retiring_mp_tenure set for %d of %d (seat,party) cells\n",
                    pr$election, n_set, nrow(prevc)))
      }
    } else {
      cat(sprintf("XG6m! %s missing -- AUSPOL_XGB_RETIRING_MP=1 had nothing to apply for %s\n",
                  .rmf, pr$election))
    }
  }
  nowc  <- C[C$election == pr$election][, list(n_cand_now = .N), by = list(seat, party)]
  ret <- tryCatch(candidate_returns(pr$prev, pr$election), error = function(e) NULL)
  # AUSPOL_MINOR_DEFECT: the minor-to-minor party-defector discount sized in
  # docs/reviews/minor-to-minor-defector-2026-09-16.md (Mirani qld2024,
  # Stephen Andrew ONP -> KAP). Leave-target-out per pair, same convention
  # as fit_defector_discount(). SHIPPED ON by default (published_flags.R):
  # 33 corpus cases, geometric mean retention 0.49 (p=0.0003), measured
  # targeted RMSE 9.2363 -> 8.8813 against a pooled cost (+0.0017) well
  # inside the ~0.014-per-column noise floor found the same session.
  .minor_disc <- NULL; .minor_disc_loser <- NULL
  if (identical(Sys.getenv("AUSPOL_MINOR_DEFECT", "1"), "1")) {
    .mfd <- tryCatch(fit_minor_defector_discount(pr$election), error = function(e) {
      cat(sprintf("FXC9! minor-defector fit FAILED for %s: %s\n", pr$election, conditionMessage(e)))
      NULL
    })
    if (!is.null(.mfd) && !is.null(.mfd$discount) && is.finite(.mfd$discount)) {
      .minor_disc <- .mfd$discount
      # TWO-RATE, REVISED 2026-09-18: docs/reviews/minor-defector-two-rate-
      # 2026-09-17.md. A confirmed sitting-member switcher gets NO discount
      # at all -- leave-one-out cross-validated against all 5 sitting corpus
      # cases, flat 1.0 halves the squared error a fitted rate gets (0.405 vs
      # 0.782); n=5 is too thin to fit a rate below 1 usefully. `.minor_disc`
      # is only the fallback rate for unknown sitting status; `.minor_disc_loser`
      # (median 0.276, n=13, well-powered) applies to confirmed non-sitting
      # switchers.
      if (!is.null(.mfd$discount_loser) && is.finite(.mfd$discount_loser)) .minor_disc_loser <- .mfd$discount_loser
      cat(sprintf("FXC9  %s: minor-defector discount %.3f%s (n=%d leave-target-out cases)\n",
                  pr$election, .minor_disc,
                  if (!is.null(.minor_disc_loser)) sprintf(" (unknown-status; sitting=NO DISCOUNT, non-sitting %.3f)", .minor_disc_loser) else "",
                  .mfd$n))
    } else {
      cat(sprintf("FXC9! %s: minor-defector discount NOT fit (n=%s), no discount applied\n",
                  pr$election, if (is.null(.mfd)) "NULL" else .mfd$n))
    }
  }
  pv  <- tryCatch(personal_prior_vote(pr$prev, pr$election, minor_discount = .minor_disc, minor_discount_loser = .minor_disc_loser),
                  error = function(e) NULL)
  sd_pair <- SD[pair == pr$election]
  if (!nrow(sd_pair)) { cat(sprintf("XG6! no sharedetail rows for %s -> skip\n", pr$election)); next }
  # sharedetail's own column is `pred_share` (see the file-level comment at
  # the top of this script); renamed to `base_pred` here so it reads clearly
  # alongside `level_pred` below instead of the two being conflated.
  setnames(sd_pair, "pred_share", "base_pred")

  m <- merge(sd_pair, prevc, by = c("seat", "party"), all.x = TRUE)
  m <- merge(m, nowc, by = c("seat", "party"), all.x = TRUE)
  m <- merge(m, lp[, list(party, level_prev = level)], by = "party", all.x = TRUE)
  # THE STATEWIDE THE MODEL IS ALLOWED TO SEE. AUSPOL_LEVEL_MODE:
  #   "pred" (default) -- output/level-pred.csv, the poll trend plus
  #        leave-one-out fundamentals as at the day BEFORE polling day. Nothing
  #        here sees the result. Mean absolute error 2.06 points per class.
  #   "now"  -- state_level(pr$election), the ACTUAL statewide result. This is
  #        the original behaviour and it is leakage; kept only so the cost can
  #        be re-measured, never as a default.
  #   "none" -- neither. Measured and REJECTED as the fix: deleting the feature
  #        removes the model's only route to knowing what is happening
  #        nationally, and sa2026 went 0.4200 -> 0.6309. Pete's instruction was
  #        to substitute a prediction, not to remove the information.
  .lvl_mode <- Sys.getenv("AUSPOL_LEVEL_MODE", "pred")
  if (!.lvl_mode %in% c("pred", "now", "none"))
    stop("AUSPOL_LEVEL_MODE must be pred, now or none; got ", .lvl_mode)
  if (identical(.lvl_mode, "now")) {
    m <- merge(m, ln[, list(party, level_pred = level)], by = "party", all.x = TRUE)
  } else if (identical(.lvl_mode, "pred")) {
    lpf <- file.path(OUT, "level-pred.csv")
    if (!file.exists(lpf)) stop("AUSPOL_LEVEL_MODE=pred needs ", lpf,
                                " -- run scripts/build_level_pred.R first")
    LPRED <- data.table::fread(lpf, showProgress = FALSE)
    lp1 <- LPRED[LPRED$pair == pr$election, list(party, level_pred,
                                                  level_from_polls = from_polls)]
    if (!nrow(lp1)) stop("no predicted statewide for ", pr$election,
                         " -- a pair silently missing here becomes a column of NAs ",
                         "that xgboost splits on as though it were a value")
    m <- merge(m, lp1, by = "party", all.x = TRUE)
  }
  # RAW TREND + FUNDAMENTALS, kept separate, off by default
  # (AUSPOL_XGB_RAW_LEVEL=1). `level_pred` above is a single PRE-BLENDED
  # figure: `w * trend + (1-w) * fundamentals`, with `w` fitted on a horizon
  # grid starting at 30 days and clamped (not extrapolated) for anything
  # closer -- so a "day before polling day" forecast (horizon=1, every
  # backtest's convention) gets the SAME weight as one built a month out.
  # Found 2026-09-13 chasing nsw2023's 5.7-point statewide miss: raw trend
  # alone (35.4) was close to the actual result (37.0); the blend (31.3)
  # dragged it toward a badly wrong fundamentals figure. Sized across all 22
  # pairs, pure trend beats the frozen blend on average (MAE 2.14 vs 2.47)
  # but NOT universally -- fed2007/2010/2013/2019 are genuinely helped by
  # some fundamentals weight -- so neither "always trend" nor the current
  # frozen blend is right. Pete's call: don't hand-fit a better w(horizon)
  # curve, expose both raw components and let xgboost learn how much to
  # trust each conditioned on everything else it knows about a seat, the
  # same way ret_exp and sal_exp already work -- this is a strict
  # generalisation of a fixed global blend weight. scripts/
  # build_level_components.R computes both per party, LOO, leakage-free.
  m[, trend_level_raw := NA_real_]
  m[, fund_level_raw := NA_real_]
  if (identical(Sys.getenv("AUSPOL_XGB_RAW_LEVEL", "0"), "1")) {
    .lcf <- file.path(OUT, "level-components.csv")
    if (file.exists(.lcf)) {
      LC <- fread(.lcf, showProgress = FALSE)
      lc1 <- LC[LC$pair == pr$election]
      if (nrow(lc1)) {
        m <- merge(m, lc1[, list(party, .trend = trend_level, .fund = fund_level)],
                  by = "party", all.x = TRUE)
        n_set <- sum(!is.na(m$.trend))
        m[!is.na(.trend), `:=`(trend_level_raw = .trend, fund_level_raw = .fund)]
        m[, c(".trend", ".fund") := NULL]
        cat(sprintf("XG6r  %s: trend_level_raw/fund_level_raw set for %d of %d rows\n",
                    pr$election, n_set, nrow(m)))
      }
    } else {
      cat(sprintf("XG6r! %s missing -- AUSPOL_XGB_RAW_LEVEL=1 had nothing to apply for %s\n",
                  .lcf, pr$election))
    }
  }
  # The column keeps the name `level_pred` in every mode so the feature list,
  # the saved models and every downstream reader stay on one name. What CHANGES
  # is where it comes from, which is recorded in the run banner below rather
  # than left to be inferred from a filename.
  if (!is.null(ret)) m <- merge(m, ret, by = c("seat", "party"), all.x = TRUE)
  if (!is.null(pv))  m <- merge(m, pv[, list(seat, party, own_prev_pcv)], by = c("seat", "party"), all.x = TRUE)

  yr <- as.integer(sub("^[a-z]+", "", pr$election))
  sf <- tryCatch(as.data.table(load_seats(yr, pr$region)), error = function(e) NULL)
  if (!is.null(sf) && nrow(sf)) {
    seat_file_hits <- seat_file_hits + 1L; seat_file_pairs <- c(seat_file_pairs, pr$election)
    sf[, incumbent_class := to_class(incumbent)]
    m <- merge(m, sf[, list(seat, margin, fed_swing, retirement, soph_cand,
                             soph_party, prev_swing, incumbent_class)],
               by = "seat", all.x = TRUE)
    m[, is_incumbent_party := party == incumbent_class]
    m[, incumbent_class := NULL]
  } else {
    m[, `:=`(margin = NA_real_, fed_swing = NA_real_, retirement = NA,
              soph_cand = NA, soph_party = NA, prev_swing = NA_real_,
              is_incumbent_party = NA)]
  }
  # AUSPOL_SEAT_CONTEXT_FILL=1: where the seat file has no value (13 of 22
  # pairs), incumbent party and retiring come from our own corpus
  # (scripts/build_seat_context.R, validated 98.9% / 97.0% against the seat
  # file where both exist). Blanks only; seat-file values are never replaced.
  # plans/prereg-seat-context-complete-2026-09-28.md.
  if (identical(Sys.getenv("AUSPOL_SEAT_CONTEXT_FILL", "1"), "1")) {
    SCX <- fread(out_path("seat-context.csv"), showProgress = FALSE)
    scx <- SCX[SCX$pair == pr$election, list(.s = s, cx_class = incumbent_class, cx_ret = retiring, cx_soph = soph_cand,
                                              cx_margin = if ("margin_est" %in% names(SCX)) margin_est else NA_real_)]
    m[, .s := normalise_seat(seat)]
    m <- merge(m, scx, by = ".s", all.x = TRUE)
    n_fill <- sum(is.na(m$is_incumbent_party) & !is.na(m$cx_class))
    m[is.na(is_incumbent_party) & !is.na(cx_class), is_incumbent_party := party == cx_class]
    m[is.na(retirement) & !is.na(cx_ret), retirement := cx_ret]
    # AUSPOL_SEAT_CONTEXT_SOPH=1: the first-term-member flag from our corpus where the seat file has none (25 of
    # 35 elections), validated 96.8% against the seat file over 913 seats (2026-10-20). Blanks only.
    # plans/prereg-first-term-fill-2026-10-20.md.
    if (identical(Sys.getenv("AUSPOL_SEAT_CONTEXT_SOPH", "0"), "1")) {
      n_soph <- sum(is.na(m$soph_cand) & !is.na(m$cx_soph))
      m[is.na(soph_cand) & !is.na(cx_soph), soph_cand := cx_soph]
      if (n_soph) cat(sprintf("SCS  %s: first-term member filled from seat-context for %d rows\n", pr$election, n_soph))
    }
    # AUSPOL_SEAT_CONTEXT_MARGIN=1: Labor's estimated two-party margin at the
    # previous election (validated r 0.984, mean |diff| 1.64 against the seat
    # file). Previous swing is NOT filled (r 0.875, below the 0.9 bar).
    .mmode <- Sys.getenv("AUSPOL_SEAT_CONTEXT_MARGIN", "0")
    if (identical(.mmode, "1"))
      m[is.na(margin) & is.finite(cx_margin), margin := cx_margin]
    # "all": our estimate EVERYWHERE it exists (one source of truth), the seat
    # file only where no estimate does; the live forecast does the same.
    if (identical(.mmode, "all"))
      m[is.finite(cx_margin), margin := cx_margin]
    m[, c(".s", "cx_class", "cx_ret", "cx_soph", "cx_margin") := NULL]
    if (n_fill) cat(sprintf("SCF  %s: incumbent/retiring filled from seat-context for %d rows\n", pr$election, n_fill))
  }

  cand_now <- C[C$election == pr$election]
  cand_now[, historic_elected_l := toupper(as.character(historic_elected)) %in% c("Y", "TRUE", "1")]
  agg_now <- cand_now[, list(
    historic_elected_any = any(historic_elected_l, na.rm = TRUE),
    ballot_pos_min = suppressWarnings(min(as.numeric(ballot_position), na.rm = TRUE))
  ), by = list(seat, party)]
  agg_now[!is.finite(ballot_pos_min), ballot_pos_min := NA_real_]
  m <- merge(m, agg_now, by = c("seat", "party"), all.x = TRUE)

  m[, `:=`(pair = pr$election, prev_pair = pr$prev, region = pr$region)]
  rows[[pr$election]] <- m
}
ALL <- rbindlist(rows, fill = TRUE)

cat(sprintf("\nseat-file (load_seats) coverage: %d of %d pairs -- %s\n",
            seat_file_hits, length(PAIRS), paste(seat_file_pairs, collapse = ", ")))

# AUSPOL_XGB_SEATPREV_NAFILL: 16.7% of (seat,party) rows have no seat_prev_pcv
# because the party did not contest that seat last time (24.2% of minor-party
# rows, 4.5% of major-party rows) -- concentrated in exactly the classes
# (ONP, IND, OTH_RIGHT) where the AEF gap analysis already found our biggest
# error. 0-filling makes "no prior data" indistinguishable from "contested
# and got exactly 0%", the same shape that made seat_outperf's own NA-fill
# beat its 0-fill (halved pooled RMSE cost of adding it, 2026-09-16).
#
# SHIPPED 2026-09-17, on Pete's call. Measured through the REAL pipeline
# (v6 -> v7's v7f arm -> the shipped snapshot -> full six-harness backtest),
# not v6 in isolation -- a first pass measured v6 alone and overstated the
# gain by 5-6x (claimed sa2026 -0.0242, real move -0.0044). Real result, all
# 23 pairs: pooled seat log loss 0.2817 -> 0.2811 (-0.0006), Brier -0.0005.
# By jurisdiction: FED/NSW/QLD/SA/VIC all slightly better, WA +0.0039 worse.
# Small, broad, real; one small real regression. docs/NEXT-STEPS.md carries
# the full trace.
if (identical(Sys.getenv("AUSPOL_XGB_SEATPREV_NAFILL", "1"), "1")) {
  ALL[, seat_prev_pcv := ifelse(is.na(seat_prev_pcv), NA_real_, seat_prev_pcv)]
} else {
  ALL[, seat_prev_pcv := ifelse(is.na(seat_prev_pcv), 0, seat_prev_pcv)]
}
ALL[, x_notional_adj := ifelse(is.na(x_notional_adj), 0, x_notional_adj)]
ALL[, retiring_mp_tenure := ifelse(is.na(retiring_mp_tenure), 0, retiring_mp_tenure)]
# Fall back to the existing blended level_pred, never to a bare NA -- xgboost
# treats NA as a value it can split on, the same trap AUSPOL_XGB_RAW_LEVEL's
# own header comment names for a pair silently missing from level-pred.csv.
# Guarded: level_pred is absent entirely under AUSPOL_LEVEL_MODE=none.
# REFUSE THE SCALAR-0 FALLBACK. Under AUSPOL_LEVEL_MODE=none there is no
# level_pred to fall back to, and filling these two features with a constant 0
# is precisely the filler-value-becomes-a-jurisdiction-label failure this
# repo has already paid for once (CLAUDE.md, 2026-09-12: 6,100 cells of
# filler moved 96% of non-federal predictions).
if (identical(Sys.getenv("AUSPOL_XGB_RAW_LEVEL", "0"), "1") && !"level_pred" %in% names(ALL))
  stop("AUSPOL_XGB_RAW_LEVEL=1 with AUSPOL_LEVEL_MODE=none has no statewide level ",
       "to fall back to -- refusing to fill trend/fund_level_raw with a constant 0")
.lvl_fallback <- if ("level_pred" %in% names(ALL)) ALL$level_pred else 0
ALL[, trend_level_raw := ifelse(is.na(trend_level_raw), .lvl_fallback, trend_level_raw)]
ALL[, fund_level_raw := ifelse(is.na(fund_level_raw), .lvl_fallback, fund_level_raw)]
ALL[, n_cand_prev := ifelse(is.na(n_cand_prev), 0L, n_cand_prev)]
ALL[, n_cand_now  := ifelse(is.na(n_cand_now), 1L, n_cand_now)]
ALL[, dev_prev := seat_prev_pcv - level_prev]
# AUSPOL_XGB_RATIO_FEATS (prereg-growth-ratio-features-2026-10-18.md): a minor class's seat deviations persist
# or grow when it surges and shrink when it collapses, which a tree cannot build out of splits on level_prev,
# level_pred and dev_prev. Columns exist ONLY when the switch is on: fit_xgb_primary_asat.R trains on every
# non-id column of this file, so an always-present column would change the switch-off models.
if (identical(Sys.getenv("AUSPOL_XGB_RATIO_FEATS", "0"), "1")) {
  ALL[, growth_ratio := (level_pred + 0.5) / (level_prev + 0.5)]
  ALL[, ratio_dev := (growth_ratio - 1) * dev_prev]
  cat(sprintf("XRF1 growth-ratio features ON: growth_ratio median %.2f (range %.2f-%.2f), ratio_dev sd %.2f\n",
              stats::median(ALL$growth_ratio, na.rm = TRUE), min(ALL$growth_ratio, na.rm = TRUE),
              max(ALL$growth_ratio, na.rm = TRUE), stats::sd(ALL$ratio_dev, na.rm = TRUE)))
}
# AUSPOL_XGB_CONTEST (prereg-contest-features-2026-10-20.md): tell the trees who is standing. n_cand_now is 1
# where nobody stands, so 4,202 uncontested rows labelled ~0 look like contested ones and drag new-to-seat
# minor cells down (nsw2023 One Nation: trees 3.29, actual 9.67). Same columns, same rule as
# contest_features() in R/xgb_primary_override.R; only when on, as above.
if (identical(Sys.getenv("AUSPOL_XGB_CONTEST", "0"), "1")) {
  .cf <- contest_features(ALL$pair, ALL$seat, ALL$party, ALL$level_pred,
                          paste(C$election, C$seat, C$party), C$election, C$seat)
  ALL[, stands_i := .cf$stands_i]
  ALL[, level_contested := .cf$level_contested]
  cat(sprintf("XCT1 contest features ON: %d of %d rows stand (%d seats with no candidacy treated as standing); level_contested median %.2f (level_pred %.2f)\n",
              sum(ALL$stands_i), nrow(ALL), attr(.cf, "unknown_seats"), stats::median(ALL$level_contested, na.rm = TRUE),
              stats::median(ALL$level_pred, na.rm = TRUE)))
}
ALL[, same := ifelse(is.na(same), FALSE, same)]
ALL[, same_mp := ifelse(is.na(same_mp), FALSE, same_mp)]
ALL[, is_major := party %in% c("ALP", "LNP", "NAT")]

# ============================ salience/surge, from v4 =======================
sal_rows <- list()
for (pr in SAL_PAIRS) {
  s <- tryCatch(governed_population(pr$election, pr$prev, pr$region), error = function(e) NULL)
  if (is.null(s) || !nrow(s)) next
  s[, permit := salience_screen(jump, governed)]
  sal_rows[[pr$election]] <- s[, .(pair = pr$election, seat, party, jump, governed = as.integer(governed), permit = as.integer(permit))]
}
SAL <- rbindlist(sal_rows, fill = TRUE)
# governed_population() emits one row per NAMED CANDIDATE; ALL is one row per
# (pair, seat, party). Collapsed to "any candidate in the cell fires" BEFORE
# merging, with a row-count assertion -- see fit_xgb_primary_v4.R's identical
# fix and its comment for why an uncontrolled merge here is dangerous.
SAL <- SAL[, .(permit = as.integer(any(permit == 1)),
               governed = as.integer(any(governed == 1)),
               jump = max(jump, na.rm = TRUE)),
           by = .(pair, seat, party)]
n_before <- nrow(ALL)
ALL <- merge(ALL, SAL, by = c("pair","seat","party"), all.x = TRUE)
stopifnot(nrow(ALL) == n_before)
ALL[, jump := ifelse(is.na(jump), 0, jump)]
ALL[, governed := ifelse(is.na(governed), 0L, governed)]
# "No claim" must default to "protect this row", not "verified safe" -- see
# fit_xgb_primary_v4.R's identical fix and docs/reviews/
# xgb-primary-flag-bugfixes-2026-09-10.md for why the other direction is a bug.
ALL[, permit := ifelse(is.na(permit), 1L, permit)]

surging_rows <- list()
for (pr in SAL_PAIRS) {
  py <- as.integer(sub("^[a-z]+", "", pr$prev)); yr <- as.integer(sub("^[a-z]+", "", pr$election))
  # Under AUSPOL_SURGE_SOURCE=forecast a failure stops: a silent character(0) would
  # train arm T on arm N's features (prereg-surge-flag-time-forward-2026-10-15.md).
  sp <- tryCatch(surging_parties(pr$region, py, yr), error = function(e) {
    if (identical(Sys.getenv("AUSPOL_SURGE_SOURCE", "none"), "forecast")) stop(e)
    character(0)
  })
  if (!length(sp)) next
  surging_rows[[pr$election]] <- data.table(pair = pr$election, party = sp, surging = 1L)
}
SURGING <- rbindlist(surging_rows, fill = TRUE)
# No pair with a surging class (AUSPOL_SURGE_SOURCE=none) leaves a table with no
# columns, which merge() refuses; keep the shape so every row reads surging = 0.
if (!nrow(SURGING)) SURGING <- data.table(pair = character(), party = character(), surging = integer())
ALL <- merge(ALL, SURGING, by = c("pair","party"), all.x = TRUE)
ALL[, surging := ifelse(is.na(surging), 0L, surging)]

surge_rows <- list()
# AUSPOL_SURGE_H_TF=1 (plans/prereg-surge-h-time-forward-2026-10-18.md): every election with salience gets surge_h
# from the canon elections strictly BEFORE it. "0" is the old recipe: leave-one-out over SURGE_CANON (fed2016 learned
# from fed2022 and sa2026), and every non-canon election (fed2025) left at 0. The harnesses and the live forecast were
# already time-forward, so "0" also trained on a feature built differently from the one served.
SURGE_H_TF <- identical(Sys.getenv("AUSPOL_SURGE_H_TF", "1"), "1")
canon_el <- vapply(SURGE_CANON, `[[`, character(1), "election")
for (pr in SAL_PAIRS) {
  in_canon <- any(vapply(SURGE_CANON, function(p) identical(p$election, pr$election), TRUE))
  if (!SURGE_H_TF && !in_canon) next
  train_pairs <- if (SURGE_H_TF) SURGE_CANON[elections_before(canon_el, pr$election)] else
    Filter(function(p) !identical(p$election, pr$election), SURGE_CANON)
  if (!length(train_pairs)) { cat(sprintf("SGH0 %s: no earlier canon election, surge_h stays 0\n", pr$election)); next }
  hz <- tryCatch(surge_hazard_for(pr$election, pr$prev, pr$region, train_pairs), error = function(e) {
    cat(sprintf("SGH1! %s: surge hazard fit failed (%s); surge_h stays 0\n", pr$election, conditionMessage(e)))
    NULL
  })
  if (is.null(hz)) next
  sh <- hz$seat_hazard[, .(pair = pr$election, seat, surge_h)]
  rc <- hz$seat_recipient[, .(pair = pr$election, seat, recipient_party = party)]
  surge_rows[[pr$election]] <- merge(sh, rc, by = c("pair","seat"), all = TRUE)
}
SURGE <- rbindlist(surge_rows, fill = TRUE)
ALL <- merge(ALL, SURGE, by = c("pair","seat"), all.x = TRUE)
ALL[, surge_h := ifelse(is.na(surge_h), 0, surge_h)]
ALL[, is_recipient := as.integer(!is.na(recipient_party) & recipient_party == party)]
# COUNCIL HISTORY (AUSPOL_XGB_COUNCIL=1, plans/prereg-council-2026-10-02.md): was
# a candidate of this class elected mayor, a councillor, or did they stand and
# lose, at a council election before this one, in a council overlapping the seat
# (R/council_features.R). Every state and federal row; 0 = no record found.
if (identical(Sys.getenv("AUSPOL_XGB_COUNCIL", "0"), "1")) {
  .cf <- council_features(ALL[, .(pair, seat, party)])
  for (.cc in c("council_mayor", "council_elected", "council_lost", "council_pct")) ALL[, (.cc) := .cf[[.cc]]]
  cat(sprintf("XC1  council features ON: %d rows; mayor %d, councillor %d, stood-and-lost %d
",
              nrow(ALL), sum(ALL$council_mayor), sum(ALL$council_elected), sum(ALL$council_lost)))
}
# ENDORSEMENT (AUSPOL_XGB_ENDORSE=1, plans/prereg-endorsement-2026-10-02.md):
# Climate 200 support and Voices-group endorsement announced before polling day
# (R/endorsement_features.R).
if (identical(Sys.getenv("AUSPOL_XGB_ENDORSE", "0"), "1")) {
  .en <- endorsement_features(ALL[, .(pair, seat, party)])
  ALL[, c200 := .en$c200]
  ALL[, voices := .en$voices]
  cat(sprintf("FXA1  endorsement features ON: Climate 200 on %d rows, Voices on %d rows of %d
",
              sum(ALL$c200), sum(ALL$voices), nrow(ALL)))
}
# BOOTH PATTERN (AUSPOL_XGB_BOOTH=1, plans/prereg-booth-features-2026-10-02.md):
# the class's spread across polling places and its early-vote gap at the
# PREVIOUS election (R/booth_features.R); NA where no prior booth data.
if (identical(Sys.getenv("AUSPOL_XGB_BOOTH", "0"), "1")) {
  .bf <- booth_features(ALL[, .(pair, seat, party)])
  ALL[, booth_spread := .bf$booth_spread]
  ALL[, early_gap := .bf$early_gap]
  cat(sprintf("XB1  booth features ON: spread on %.1f%%, early gap on %.1f%% of %d rows
",
              100 * mean(!is.na(ALL$booth_spread)), 100 * mean(!is.na(ALL$early_gap)), nrow(ALL)))
}
# SENATE GEOGRAPHY (AUSPOL_XGB_SENATE=1, plans/prereg-xgb-senate-2026-10-01.md):
# each party class's federal Senate share in the seat and its deviation from
# the class's mean over the pair, time-forward (R/senate_features.R). NA where
# no Senate booth data exists (fed2007, wa2001, wa2005, wa2013).
if (Sys.getenv("AUSPOL_XGB_SENATE", "0") %in% c("1", "minor", "dev")) {
  .sf <- senate_features(ALL[, .(pair, seat, party)], majors = !identical(Sys.getenv("AUSPOL_XGB_SENATE", "0"), "minor"))
  ALL[, senate_pct := .sf$senate_pct]
  ALL[, senate_dev := .sf$senate_dev]
  cat(sprintf("XS1  Senate features ON: %.1f%% of %d rows carry a Senate share
", 100 * mean(!is.na(ALL$senate_pct)), nrow(ALL)))
}
.xgb_cmp_mode <- Sys.getenv("AUSPOL_XGB_COMPASS", "0")
if (.xgb_cmp_mode %in% c("1", "qual")) {
  .cp <- compass_primary_features(ALL[, .(pair, seat, party)])
  .cp_cols <- if (identical(.xgb_cmp_mode, "qual")) c("compass_qual_max", "compass_qual_2nd") else COMPASS_PRIMARY_COLS
  for (.cc in .cp_cols) ALL[, (.cc) := .cp[[.cc]]]
  cat(sprintf("XCP1 compass primary features ON (%s): qual_max on %.1f%% of %d rows\n",
              .xgb_cmp_mode, 100 * mean(is.finite(ALL$compass_qual_max)), nrow(ALL)))
}
if (identical(Sys.getenv("AUSPOL_XGB_SEAT_CTX", "0"), "1")) {
  ALL <- add_seat_context_features(ALL, group_col = "pair")
  cat(sprintf("XSC1 cross-party seat-context features ON (%d cols): seat_onp_base > 0 on %.1f%% of %d rows\n",
              length(SEAT_CTX_COLS), 100 * mean(ALL$seat_onp_base > 0, na.rm = TRUE), nrow(ALL)))
}
.xgb_cz_mode <- Sys.getenv("AUSPOL_XGB_CENSUS_Z", "0")
if (.xgb_cz_mode %in% c("top3", "all")) {
  ALL <- add_census_z_features(ALL, group_col = "pair", mode = .xgb_cz_mode)
  .cz_cols <- if (identical(.xgb_cz_mode, "all")) CENSUS_Z_ALL_COLS else CENSUS_Z_TOP3_COLS
  cat(sprintf("XCZ1 within-pair z-scored vintage Census ON (%s, %d cols): z_yr12 finite on %.1f%% of %d rows\n",
              .xgb_cz_mode, length(.cz_cols), 100 * mean(is.finite(ALL$z_yr12)), nrow(ALL)))
}

cat(sprintf("\nbuilt %d rows across %d pairs, %d cols\n", nrow(ALL), length(unique(ALL$pair)), ncol(ALL)))

fwrite(ALL, file.path(OUT, "xgb-primary-features-v6.csv"))
cat(sprintf("wrote %s\n\n", file.path(OUT, "xgb-primary-features-v6.csv")))

# ============================== fit + CV =====================================
before <- nrow(ALL)
ALL <- ALL[is.finite(level_prev) & is.finite(level_pred)]
cat(sprintf("dropped %d of %d rows with no state level; %d remain\n", before - nrow(ALL), before, nrow(ALL)))

base_rmse <- sqrt(mean((ALL$base_pred - ALL$actual_share)^2))
cat(sprintf("\nBASELINE (shipped model) pooled primary RMSE: %.4f  (n=%d)\n", base_rmse, nrow(ALL)))

ALL[, same_i := as.integer(same)]
ALL[, same_mp_i := as.integer(same_mp)]
ALL[, is_major_i := as.integer(is_major)]
ALL[, retirement_i := as.integer(retirement)]
ALL[, soph_cand_i := as.integer(soph_cand)]
ALL[, soph_party_i := as.integer(soph_party)]
ALL[, is_incumbent_party_i := as.integer(is_incumbent_party)]
ALL[, historic_elected_i := as.integer(historic_elected_any)]
add_departed_side(ALL, c("pair", "seat"))   # AUSPOL_XGB_DEPARTED_SIDE (plans/prereg-departed-member-sides-2026-09-28.md)

# AUSPOL_SITTING_MEMBER_ADJ=1: a time-forward sitting-member shift on
# base_pred for the two majors (R/sitting_member.R). base_pred is what every
# as-at and production model starts from, so this reaches base_pred itself,
# not only the xgb layer. base_pred_raw keeps the unadjusted value, and every
# pair's shifts are fitted on EARLIER elections' raw residuals only; the
# vic2026 row (all earlier elections) is what the live forecast applies.
# plans/prereg-sitting-member-baseline-2026-09-28.md.
ALL[, base_pred_raw := base_pred]
if (identical(Sys.getenv("AUSPOL_SITTING_MEMBER_ADJ", "0"), "1")) {
  ALL[, sm_group := sitting_member_group(ALL, c("pair", "seat"))]
  SMT <- ALL[, list(pair, group = sm_group, resid = actual_share - base_pred_raw)]
  SH <- rbindlist(lapply(c(unique(ALL$pair), "vic2026"), function(p) fit_sitting_member_shift(SMT, p)[, pair := p]))
  fwrite(SH, file.path(OUT, "sitting-member-shift.csv"))
  ALL <- merge(ALL, SH[, list(pair, sm_group = group, sm_shift = shift)], by = c("pair", "sm_group"), all.x = TRUE)
  ALL[is.na(sm_shift), sm_shift := 0]
  ALL[, base_pred := base_pred_raw + sm_shift]
  for (p in unique(SH$pair)) {
    s <- SH[SH$pair == p]
    cat(sprintf("FX1  %s: inc_stays %+.2f (k %d), inc_gone %+.2f (k %d), ch_gone %+.2f (k %d)\n", p,
                s[group == "inc_stays", shift], s[group == "inc_stays", k], s[group == "inc_gone", shift],
                s[group == "inc_gone", k], s[group == "ch_gone", shift], s[group == "ch_gone", k]))
  }
  ALL[, c("sm_group", "sm_shift") := NULL]
}

# AUSPOL_CONTEST_BASE=1: a new-to-seat One Nation candidate's base_pred moves toward the party's vote where it
# stands (contest_base_gap(), R/xgb_primary_override.R), by a weight fitted on EARLIER elections only. The trees
# could not make this correction themselves (prereg-contest-features-2026-10-20.md, REFUSED); this puts it in
# base_pred, as the sitting-member shift does. The vic2026 row is what the live forecast applies.
# plans/prereg-contest-base-2026-10-20.md.
if (identical(Sys.getenv("AUSPOL_CONTEST_BASE", "0"), "1")) {
  .gap <- contest_base_gap(ALL$pair, ALL$seat, ALL$party, ALL$base_pred, ALL$seat_prev_pcv, ALL$level_pred,
                           paste(ALL$pair, ALL$seat, ALL$party) %in% paste(C$election, C$seat, C$party))
  .res <- ALL$actual_share - ALL$base_pred
  CBW <- rbindlist(lapply(c(unique(ALL$pair), "vic2026"), function(p)
    data.table(pair = p, fit_contest_base_weight(.gap, .res, ALL$pair, p))))
  fwrite(CBW, file.path(OUT, "contest-base-weight.csv"))
  .w <- CBW$w[match(ALL$pair, CBW$pair)]
  .before <- ALL$base_pred
  ALL[, base_pred := base_pred + .w * .gap]
  .mv <- ALL$base_pred != .before
  cat(sprintf("CB1  contest base ON: %d cells moved in %d elections (mean %+.2f points); %d new-to-seat cells with a gap; vic2026 weight %.3f (raw %.3f, SE %.3f, %d elections)\n",
              sum(.mv), uniqueN(ALL$pair[.mv]), if (any(.mv)) mean((ALL$base_pred - .before)[.mv]) else 0,
              sum(.gap != 0), CBW[pair == "vic2026", w], CBW[pair == "vic2026", raw], CBW[pair == "vic2026", se],
              CBW[pair == "vic2026", k]))
}

# GATE seat_outperf to the one row it means anything for: the party that held
# the seat, in a pair where its member is gone. Left ungated, it changed
# predictions on 66.5% of ALL 13,739 rows (not just the 349 retirement
# cases) and made non-retirement rows WORSE on net.
#
# NA, NOT 0, for every other row -- this is not cosmetic. 0-filling cost
# roughly TWICE what NA-filling does (+0.0155 vs +0.0083 pooled RMSE against
# the no-column baseline) because seat_outperf's real values range -24 to
# +63, so a filled 0 sits inside the plausible range and every split placed
# near it mixes "off-target row" with "a seat that genuinely scored zero".
# NA is routed through xgboost's learned missing-direction path instead.
# Placebo-tested (an all-NA column with zero real information still costs
# +0.0144 pooled RMSE -- the floor of adding ANY column to this pipeline,
# not specific to this feature): the real values are worth +0.0061 once that
# floor is subtracted out. Full derivation:
# docs/reviews/pattern-a-seat-outperf-2026-09-16.md.
.retdf <- fread(file.path("output", "retirement-derived.csv"))
setnames(.retdf, "pair", "election_tag")
ALL <- merge(ALL, .retdf, by.x = c("pair", "seat"), by.y = c("election_tag", "seat"), all.x = TRUE)
# retire_derived is LEFT AS NA for a seat with no match, not 0-filled. Before
# 2026-09-17 this 0-filled it, which made the `!is.na()` clause below dead
# code -- it could never be FALSE, since a 0-filled row already fails the
# `== 1L` test right after it. Behaviourally identical (confirmed: an
# unmatched row is excluded either way), but it read as distinguishing
# "confirmed not departed" from "unknown", which it could not do -- the
# absence-of-evidence conflation CLAUDE.md's fake-precision entry names, and
# the exact thing the sibling fit_xgb_primary_sd.R's departed_i deliberately
# avoids by keeping NA. Found by the review gate 2026-09-16, fixed 09-17.
# `NA == 1L` is NA, and `NA & anything` is not TRUE, so `!is.na()` now does
# real work and the row is still excluded -- same output, honest guard.
.outperf_gate <- !is.na(ALL$retire_derived) & !is.na(ALL$is_incumbent_party_i) &
                 ALL$retire_derived == 1L & ALL$is_incumbent_party_i == 1L
ALL[, seat_outperf := ifelse(.outperf_gate, seat_outperf, NA_real_)]
cat(sprintf("XG8  seat_outperf gated (NA-filled elsewhere): %d of %d rows carry a real value\n",
            sum(.outperf_gate), nrow(ALL)))
party_levels <- sort(unique(ALL$party))
region_levels <- sort(unique(ALL$region))
for (p in party_levels) ALL[[paste0("party_", p)]] <- as.integer(ALL$party == p)
for (r in region_levels) ALL[[paste0("region_", r)]] <- as.integer(ALL$region == r)

# `level_pred` was state_level(pr$election) -- the party's ACTUAL statewide share
# at the election being predicted. AUSPOL_LEVEL_MODE (defined below, default
# "pred") now controls where it comes from; `"none"` drops it entirely.
#
# This comment previously named AUSPOL_NO_LEVEL_NOW, a flag that was replaced by
# AUSPOL_LEVEL_MODE later the same day and no longer exists anywhere in the
# repo. Anyone setting it would have changed nothing, silently. Caught by the
# review gate 2026-09-11.
#
# Pete, 2026-09-11: "its not deliberate - you decided this without telling me
# ---- everything for an election forecast shold be predictive!!!"  He is
# right. The harness banner calls the oracle statewide "this harness's whole
# design", but that was a choice made in code and never put to him, and
# describing it afterwards as deliberate let the decision stand unexamined.
#
# Measured cost of the oracle statewide overall, federal, 7 pairs: seat log
# loss 0.2936 told-the-answer vs 0.2982 predicting it from polls, +0.0047, and
# actually BETTER in 3 of 7. So the model does not lean on it -- but "small"
# is not "allowed", and a forecast feature has to be knowable before the vote.
.lvl_mode <- Sys.getenv("AUSPOL_LEVEL_MODE", "pred")
cat(sprintf("\n=== STATEWIDE SOURCE: %s === %s\n", .lvl_mode,
            switch(.lvl_mode,
                   pred = "predicted from polls the day before -- leakage-free",
                   now  = "the ACTUAL result -- LEAKED, for measurement only",
                   none = "no statewide feature at all")))
if (identical(.lvl_mode, "pred") && "level_from_polls" %in% names(ALL))
  cat(sprintf("    %d of %d rows have a poll-based prediction; the rest fall back to no-swing\n",
              sum(ALL$level_from_polls == 1L, na.rm = TRUE), nrow(ALL)))
.raw_level <- identical(Sys.getenv("AUSPOL_XGB_RAW_LEVEL", "0"), "1")
feat_cols <- c("base_pred", "seat_prev_pcv", "seat_outperf", "level_prev",
               # RAW MODE: trend_level_raw + fund_level_raw REPLACE level_pred
               # (and level_from_polls, which existed only to tell the model
               # how much to trust a single blended figure -- moot once the
               # tree sees both raw ingredients and can weigh them itself).
               # See the AUSPOL_XGB_RAW_LEVEL block above, where these are
               # built, for the full reasoning.
               if (.raw_level) c("trend_level_raw", "fund_level_raw")
               else if (!identical(.lvl_mode, "none")) "level_pred",
               # `level_from_polls` marks the rows whose statewide is the
               # no-swing fallback rather than a poll-based projection -- it
               # tells the model how much to trust level_pred on that row.
               # Dropping it costs 0.014 of primary RMSE (3.9201 -> 3.9341),
               # so it stays, and xgb_primary_predict_live() sets it to 1L to
               # match: a live forecast always has polls, or it would not be
               # running. Both models therefore carry the SAME feature set,
               # which is the train/serve consistency this change exists for.
               if (!.raw_level && identical(.lvl_mode, "pred")) "level_from_polls",
               "dev_prev",
               if (identical(Sys.getenv("AUSPOL_XGB_RATIO_FEATS", "0"), "1")) c("growth_ratio", "ratio_dev"),
               if (identical(Sys.getenv("AUSPOL_XGB_CONTEST", "0"), "1")) c("stands_i", "level_contested"),
               # x_notional_adj (see its own comment above, where it's built):
               # only included when AUSPOL_XGB_NOTIONAL=1. The column exists
               # unconditionally (0 when off) so feat_cols can name it without
               # the model ever seeing a non-zero value unless the switch is on.
               if (identical(Sys.getenv("AUSPOL_XGB_NOTIONAL", "1"), "1")) "x_notional_adj",
               if (identical(Sys.getenv("AUSPOL_XGB_RETIRING_MP", "0"), "1")) "retiring_mp_tenure",
               "n_cand_prev", "n_cand_now", "same_i", "same_mp_i", "is_major_i",
               "margin", "fed_swing", "retirement_i", "soph_cand_i", "soph_party_i",
               "prev_swing", "is_incumbent_party_i", "own_prev_pcv",
               if (identical(Sys.getenv("AUSPOL_XGB_DEPARTED_SIDE", "0"), "1")) c("own_departed_i", "opp_departed_i"),
               "historic_elected_i", "ballot_pos_min",
               "jump", "governed", "permit", "surge_h", "is_recipient",
               if (Sys.getenv("AUSPOL_XGB_SENATE", "0") %in% c("1", "minor")) c("senate_pct", "senate_dev"),
               if (identical(Sys.getenv("AUSPOL_XGB_COUNCIL", "0"), "1")) c("council_mayor", "council_elected", "council_lost", "council_pct"),
               if (identical(Sys.getenv("AUSPOL_XGB_BOOTH", "0"), "1")) c("booth_spread", "early_gap"),
               if (identical(Sys.getenv("AUSPOL_XGB_ENDORSE", "0"), "1")) c("c200", "voices"),
               if (identical(Sys.getenv("AUSPOL_XGB_COMPASS", "0"), "qual")) c("compass_qual_max", "compass_qual_2nd")
               else if (identical(Sys.getenv("AUSPOL_XGB_COMPASS", "0"), "1")) COMPASS_PRIMARY_COLS,
               if (identical(Sys.getenv("AUSPOL_XGB_SEAT_CTX", "0"), "1")) SEAT_CTX_COLS,
               if (identical(Sys.getenv("AUSPOL_XGB_CENSUS_Z", "0"), "top3")) CENSUS_Z_TOP3_COLS
               else if (identical(Sys.getenv("AUSPOL_XGB_CENSUS_Z", "0"), "all")) CENSUS_Z_ALL_COLS,
               # "dev": the geography only, no raw Senate level (Victorian Labor runs far
               # ahead of its Senate vote at state elections; the level misled arm "1")
               if (identical(Sys.getenv("AUSPOL_XGB_SENATE", "0"), "dev")) "senate_dev",
               paste0("party_", party_levels), paste0("region_", region_levels))
# AUSPOL_XGB_BASE_MARGIN: Pete's idea, 2026-09-17 -- base_pred already carries
# the vast majority of the prediction (SHAP +16 to +22 of a typical row,
# CLAUDE.md's "test base_pred and xgb layer" note), but as an ordinary
# feature xgboost has no GUARANTEE it fully trusts it -- eta=0.05 shrinkage
# and L2 regularisation mean the tree ensemble could easily under- or
# over-weight it relative to a coefficient of exactly 1, spending capacity
# re-deriving what a correlated feature already tells it instead of
# purely correcting base_pred's error. Setting base_pred as the DMatrix's
# base_margin forces every tree to boost on the RESIDUAL (actual_share -
# base_pred) from the first round, structurally different from including it
# as a feature: xgboost's own predict()/cv_predict always returns the full
# prediction (base_margin + boosted correction), so nothing downstream needs
# to change to read it. base_pred is REMOVED from feat_cols in this mode --
# the model already starts there, a duplicate raw feature would be
# redundant with the boosted starting point.
# AUSPOL_XGB_BASE_MARGIN=2: keep base_pred as a feature TOO. Pure offset-only
# (=1) removes the tree's ability to use base_pred's own VALUE to size the
# correction (e.g. "an extreme base_pred needs a bigger correction") -- an
# offset is a fixed additive shift, not something a tree can split on.
# Measured =1 first: worse than the plain-feature baseline (3.8563 vs
# 3.8012), so testing whether that's residual-modeling itself losing, or
# specifically the lost base_pred-as-splittable-feature capacity.
# SHIPPED 2026-09-17 at "2" (base_margin + base_pred kept as a feature), on
# Pete's call, decided against the AEF7-comparable pairs as the working
# criterion (faster iteration than the full 23-pair pooled bar): pooled AEF7
# primary RMSE 3.6082 vs the plain-feature baseline's 3.6662 and the actual
# previously-shipped v7f mechanism's 3.6715 -- base_margin beats BOTH,
# fresh, same day. Also beats v7f pooled across all 23 pairs (3.7603 vs
# 3.7914). v7 (fit_xgb_primary_v7.R) is BYPASSED for primary-vote shipping
# as of this change -- AUSPOL_XGB_PRIMARY_OOF now points at this script's
# own output directly (published_flags.R), not v7's. docs/NEXT-STEPS.md
# carries the full trace.
.base_margin_mode <- Sys.getenv("AUSPOL_XGB_BASE_MARGIN", "2")
.base_margin <- .base_margin_mode %in% c("1", "2")
if (identical(.base_margin_mode, "1")) feat_cols <- setdiff(feat_cols, "base_pred")
# NOT YET WIRED if this mode is combined with AUSPOL_XGB_SAVE_OOF_MODELS=1:
# scripts/shap_from_cached_model.R loads a cached model and predicts on new
# data without setting base_margin, which would silently score against a
# base_margin of 0/the model's base_score instead of that row's base_pred.
# Exploratory today; needs fixing before that combination is ever used for
# real.
X <- as.matrix(ALL[, ..feat_cols])
y <- ALL$actual_share

# FEATURE-ONLY EXIT, for scripts/shap_from_cached_model.R: the feature
# build above is fast (a few seconds); xgb.cv/model training below is the
# slow part this whole mechanism exists to skip. Saves everything a caller
# needs to reconstruct X for one pair/seat/party and score it against a
# cached model, without re-running any of the below.
if (identical(Sys.getenv("AUSPOL_XGB_SKIP_TRAIN", "0"), "1")) {
  saveRDS(list(ALL = ALL, feat_cols = feat_cols),
          file.path(OUT, "xgb-primary-v6-featurecache.rds"))
  cat(sprintf("\nXG11 feature-only exit: wrote %s, skipping training\n",
              file.path(OUT, "xgb-primary-v6-featurecache.rds")))
  quit(save = "no", status = 0)
}

# PERSIST THE FEATURE MATRIX. scripts/fit_xgb_flows_v1.R writes its own
# (xgb-flows-v1-features.csv) and this script did not, so anything wanting to
# model something ELSE about these rows had to either re-run this whole script
# or make do with the eleven columns the oof file carries.
#
# That is not hypothetical: on 2026-09-11 the emergence model was built on
# those eleven columns -- 7 real predictors out of the 25 here -- and the
# missing ones were exactly the plausible ones (retirement_i, margin,
# same_mp_i, own_prev_pcv, n_cand_now, historic_elected_i). It then concluded
# "we cannot predict who surges", which is a claim about the crippled feature
# set, not about the problem. Same shape as benchmarking a deliberately limited
# implementation and calling the result evidence about the design.
fwrite(ALL[, c("pair", "seat", "party", "actual_share", ..feat_cols)],
       file.path(OUT, "xgb-primary-v6-features.csv"))
cat(sprintf("wrote %s/xgb-primary-v6-features.csv (%d rows, %d features)\n",
            OUT, nrow(ALL), length(feat_cols)))

pairs <- sort(unique(ALL$pair))
fold_id <- match(ALL$pair, pairs)
dtrain <- xgb.DMatrix(data = X, label = y, missing = NA)
if (.base_margin) {
  xgboost::setinfo(dtrain, "base_margin", ALL$base_pred)
  cat("XG12 AUSPOL_XGB_BASE_MARGIN=1: training on the residual to base_pred, not raw actual_share\n")
}

params <- list(objective = "reg:squarederror", eta = 0.05, max_depth = 4,
                subsample = 0.8, colsample_bytree = 0.8, min_child_weight = 5)

cat("\nrunning xgb.cv, grouped folds by election pair (leave-one-pair-out), same params as v5...\n")
set.seed(as.integer(Sys.getenv("AUSPOL_XGB_SEED", "42")))
cv <- xgb.cv(params = params, data = dtrain, nrounds = 2000, folds = split(seq_len(nrow(X)), fold_id),
             early_stopping_rounds = 30, prediction = TRUE, verbose = 0)

best_n <- cv$early_stop$best_iteration
cat(sprintf("best nrounds: %d\n", best_n))
oof_pred <- cv$cv_predict$pred[, 1]
xgb_rmse <- sqrt(mean((oof_pred - y)^2))
cat(sprintf("\nXGBOOST v6 (leave-one-pair-out) pooled primary RMSE: %.4f  (n=%d)\n", xgb_rmse, length(y)))
cat(sprintf("improvement vs shipped model: %.2f%%\n", 100 * (base_rmse - xgb_rmse) / base_rmse))

# CACHE ONE MODEL PER PAIR, so a SHAP/diagnostic question about a single
# seat doesn't need a full retrain (Pete, 2026-09-16, mid the Parramatta/
# Mirani walkthrough -- ~21 pairs, no memory concern). Each model is trained
# on every OTHER pair, so it reproduces that pair's OOF prediction exactly
# (not a leaked one from a model that has already seen the answer) -- see
# scripts/shap_from_cached_model.R, which loads these instead of retraining.
# Off by default: this triples-plus the run's cost and nothing else needs it.
if (identical(Sys.getenv("AUSPOL_XGB_SAVE_OOF_MODELS", "0"), "1")) {
  .mdir <- file.path(OUT, "xgb-primary-v6-models")
  dir.create(.mdir, showWarnings = FALSE, recursive = TRUE)
  cat(sprintf("\nXG10 caching %d leave-one-pair-out models to %s ...\n", length(pairs), .mdir))
  for (.p in pairs) {
    .idx <- which(ALL$pair != .p)
    .dm <- xgb.DMatrix(data = X[.idx, , drop = FALSE], label = y[.idx], missing = NA)
    if (.base_margin) xgboost::setinfo(.dm, "base_margin", ALL$base_pred[.idx])
    .m <- xgb.train(params = params, data = .dm, nrounds = best_n, verbose = 0)
    xgb.save(.m, file.path(.mdir, paste0(.p, ".ubj")))
  }
  # feat_cols is fixed at this point in the script (used to build X just
  # above); saved once, not per-pair, so a loader doesn't need to re-derive
  # column order or risk it drifting from a future edit to this script.
  writeLines(feat_cols, file.path(.mdir, "feat_cols.txt"))
  saveRDS(params, file.path(.mdir, "params.rds"))
  cat(sprintf("XG10 done: %d models, feat_cols.txt, params.rds\n", length(pairs)))
}

final <- xgb.train(params = params, data = dtrain, nrounds = best_n, verbose = 0)
imp <- xgb.importance(feature_names = feat_cols, model = final)
cat("\ntop 20 features by gain:\n")
print(head(imp, 20))

ALL[, xgb_pred := oof_pred]
fwrite(ALL[, .(pair, seat, party, base_pred, actual_share, xgb_pred, jump, governed, permit, surge_h, is_recipient)],
       file.path(OUT, "xgb-primary-v6-oof-predictions.csv"))
cat(sprintf("\nwrote %s\n", file.path(OUT, "xgb-primary-v6-oof-predictions.csv")))

cat("\nRMSE by jurisdiction (shipped vs xgb v6):\n")
print(ALL[, .(n = .N,
              shipped_rmse = sqrt(mean((base_pred - actual_share)^2)),
              xgb_rmse = sqrt(mean((xgb_pred - actual_share)^2))), by = region])

cat("\nsa2026 ONP check:\n")
sa_onp <- ALL[pair == "sa2026" & party == "ONP"]
sa_onp[, err_shipped := abs(base_pred - actual_share)]
sa_onp[, err_v6 := abs(xgb_pred - actual_share)]
print(sa_onp[order(-err_shipped), .(seat, actual_share = round(actual_share,1), base_pred = round(base_pred,1),
                                     xgb_v6 = round(xgb_pred,1), permit, is_recipient)])
cat(sprintf("\nSA ONP mean abs error: shipped %.3f -> xgb v6 %.3f\n",
            mean(sa_onp$err_shipped), mean(sa_onp$err_v6)))

cat("\nvic2022 IND/OTH_RIGHT degeneracy check:\n")
vic <- ALL[pair == "vic2022" & party %in% c("IND", "OTH_RIGHT")]
print(vic[, .(sum_base_pred = sum(base_pred), sum_xgb_pred = sum(xgb_pred),
              n_zero_pred = sum(xgb_pred < 0.05)), by = party])
