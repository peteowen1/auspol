# AFTER-THE-FACT CHECK of AUSPOL_FLOW_CARRY on vic2026 (docs/plans/prereg-flow-carry-2026-12-01.md).
#   powershell.exe -Command 'Rscript "scripts/flow_carry_vic2026.R" [night-state.rds]'   (reads only; writes nothing)
# Takes the published polling-day night state (the flows the final forecast used), applies each arm's carry for vic2026
# (from elections before it only), and prints the starting flows against what the count showed:
#   Coalition v One Nation final two: about 80% of everyone else's preferences to the Coalition;
#   Ivanhoe and Williamstown: others' preferences about 14% Labor, 45% Greens, 40% Liberal.
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
a <- commandArgs(trailingOnly = TRUE)
f <- if (length(a)) a[1] else "C:/night28/night-state-vic-2026.rds"
st <- readRDS(f); shares <- st$shares; fm <- st$fm; ov <- st$htv_ov
cat(sprintf("FCV0 night state %s saved %s | %d seats, classes %s | per-seat overrides %s\n", f, st$saved_at, nrow(shares),
            paste(colnames(shares), collapse = " "), if (is.null(ov)) "none" else length(ov)))
arms <- list("history only (published)" = NULL,
             "carry, pooled (1)" = list(hl = 0, prior = NULL),
             "carry, 2-year (2)" = list(hl = 2, prior = NULL),
             "carry (1) + Pete LNP|ONP 0.65" = list(hl = 0, prior = c("LNP|ONP" = 0.65)))
three <- function(ov_, fm_, seat, cls) {
  # others' (every class but ALP, GRN, LNP) preferences with ALP, GRN and LNP the last three, weighted by first preferences
  i <- match(seat, rownames(shares)); if (is.na(i)) return(rep(NA_real_, 3))
  oth <- setdiff(colnames(shares), cls); w <- shares[i, oth]; out <- c(0, 0, 0); tw <- 0
  for (o in oth) {
    k <- paste0(o, "|", paste(sort(cls), collapse = "+"))
    v <- NULL; for (src in list(if (is.null(ov_)) NULL else ov_[[seat]], fm_$conditional, fm_$superset)) { v <- src[[k]]; if (is.numeric(v) && all(cls %in% names(v))) break; v <- NULL }
    if (is.null(v) || !is.finite(w[[o]]) || w[[o]] <= 0) next
    out <- out + w[[o]] * v[cls] / sum(v[cls]); tw <- tw + w[[o]]
  }
  out / tw
}
for (nm in names(arms)) {
  arm <- arms[[nm]]; fm2 <- fm; ov2 <- ov
  if (!is.null(arm)) {
    est <- flow_carry_shifts("vic2026", hl = arm$hl, prior_level = arm$prior)
    est <- flow_carry_levels(est, shares, ov, fm, "vic2026")
    c1 <- flow_carry_apply(fm$conditional, est); attr(c1, "moved") <- NULL; fm2$conditional <- c1
    s1 <- flow_carry_apply(fm$superset, est); attr(s1, "moved") <- NULL; fm2$superset <- s1
    ov2 <- flow_carry_apply_ov(ov, est); attr(ov2, "moved") <- NULL
  }
  lo <- flow_carry_level_shift("LNP|ONP", shares, ov2, fm2, NULL)
  ag <- flow_carry_level_shift("ALP|GRN", shares, ov2, fm2, NULL)
  cat(sprintf("FCV1 %-32s Coalition v One Nation final two, to the Coalition: %.1f%% (count ~80%%) | Labor v Greens final two, to Labor: %.1f%%\n",
              nm, 100 * lo$now, 100 * ag$now))
  for (s in c("Ivanhoe", "Williamstown")) {
    t3 <- three(ov2, fm2, s, c("ALP", "GRN", "LNP"))
    cat(sprintf("FCV2 %-32s %-12s others with Labor, Greens, Liberal left: Labor %.0f%%, Greens %.0f%%, Liberal %.0f%% (count ~14/45/40)\n",
                nm, s, 100 * t3[1], 100 * t3[2], 100 * t3[3]))
  }
}
