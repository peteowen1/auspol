#!/usr/bin/env Rscript
# Flow-level scores for lane C (docs/plans/prereg-flow-polls-uh-2026-12-01.md): pollsters' respondent-allocated
# two-party figures (source 5) and upper-house ballots (source 6: Senate ballot orders; amendment 1: state upper-house
# first preferences by district, Victorian Legislative Council distributions).
#
# Inputs (read only):
#   output/aec-tpp-flows.csv, output/flows-estimated.csv           actual flows (targets)
#   external/reference/polls/derived/poll-ra-readings.csv          scripts/flow_polls_extract.R
#   external/reference/upper-house/derived/senate-major-order-*.csv scripts/senate_major_order_all.sh
#   output/other-upper-house-fp.csv, output/council-dist-*.csv, output/council-fp-cand-*.csv
# Output: external/reference/upper-house/derived/flow-polls-uh-scores-*.csv (never output/); the tables print here.
# Check codes: PUH0 targets, PUH1 poll shifts, PUH2 poll score, PUH3 Senate validity, PUH4 Senate state test,
# PUH5 Senate federal test, PUH6 district ecological, PUH7 LC distributions, PUH8 Victoria 2026. ("PUH" unused elsewhere: checked by grep 1 Dec.)
# Run: powershell.exe -Command 'Rscript "scripts/score_flow_polls_uh.R"'

suppressPackageStartupMessages(library(data.table))
options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
options(width = 200)
OUT <- "external/reference/upper-house/derived"
CLS <- c("GRN", "ONP", "OTH", "OTH_RIGHT", "IND")
cycles <- load_election_cycles()
cyc <- cycles[, .(region, year, end)]

# ---- targets -----------------------------------------------------------------------------------------------------
aec <- fread("output/aec-tpp-flows.csv")
fedn <- aec[row_type == "national_class" & party_class %in% CLS,
            .(election = paste0("fed", year), region = "fed", year, class = party_class,
              flow = 100 * alp_votes / (alp_votes + lnp_votes), w = alp_votes + lnp_votes, keyed = TRUE)]
fest <- fread("output/flows-estimated.csv")
fest[, flow2 := 100 * flow_alp / pmax(100 - exhaust, 1)]
st <- fest[region != "fed" & party %in% CLS,
           .(election, region, year, class = party, flow = flow2, w = 1 / pmax(se_flow, 1)^2, keyed = answer_key_available)]
fed_early <- fest[region == "fed" & year < 2007 & party %in% CLS,
                  .(election, region, year, class = party, flow = flow2, w = n_seats, keyed = answer_key_available)]
tab <- rbind(fedn, fed_early, st)
tab <- merge(tab, cyc, by = c("region", "year"), all.x = TRUE)
stopifnot(!anyNA(tab$end))
cat(sprintf("PUH0 targets: %d elections, %d class cells (federal AEC official %d; states results-based %d)\n",
            uniqueN(tab$election), nrow(tab), nrow(fedn), nrow(st)))
# House flows by state at each federal election (AEC official)
fst <- aec[row_type == "state_party" & party_class %in% CLS,
           .(alp = sum(alp_votes), lnp = sum(lnp_votes)), by = .(year, state, class = party_class)]
fst[, `:=`(flow = 100 * alp / (alp + lnp), w = alp + lnp)]

# ---- baselines -----------------------------------------------------------------------------------------------------
b_mean5 <- function(cls, before) {
  cls_v <- cls; bf <- before
  d <- tab[which(tab$class == cls_v & tab$end < bf)]
  if (nrow(d) < 1L) return(NA_real_)
  d <- d[order(-as.numeric(end))]
  mean(head(d$flow, 5L))
}
b_last <- function(rg, cls, before) {
  rg_v <- rg; cls_v <- cls; bf <- before
  d <- tab[which(tab$region == rg_v & tab$class == cls_v & tab$end < bf)]
  if (!nrow(d)) return(NA_real_)
  d$flow[which.max(as.numeric(d$end))]
}
prev_election <- function(rg, before) {
  rg_v <- rg; bf <- before
  d <- unique(tab[which(tab$region == rg_v & tab$end < bf), .(election, end)])
  if (!nrow(d)) NA_character_ else d$election[which.max(as.numeric(d$end))]
}

# ---- generic paired scorer -------------------------------------------------------------------------------------------
# cells: election, class, actual, w, arm, base. Per election: weighted mean cross-entropy and MAE for arm and base.
score_pair <- function(cells, label) {
  cells <- cells[!is.na(actual) & !is.na(arm) & !is.na(base) & w > 0]
  cells[, `:=`(ce_arm = fpu_cross_entropy(actual, arm), ce_base = fpu_cross_entropy(actual, base),
               ae_arm = abs(arm - actual), ae_base = abs(base - actual))]
  pe <- cells[, .(n_cells = .N, ce_arm = weighted.mean(ce_arm, w), ce_base = weighted.mean(ce_base, w),
                  mae_arm = weighted.mean(ae_arm, w), mae_base = weighted.mean(ae_base, w),
                  se_cell = if (.N > 1) sd(ce_arm - ce_base) / sqrt(.N) else NA_real_), by = election]
  pe[, d_ce := ce_arm - ce_base]
  n <- nrow(pe)
  m <- mean(pe$d_ce); se <- if (n > 1) sd(pe$d_ce) / sqrt(n) else NA_real_
  loo <- if (n > 2) vapply(seq_len(n), function(i) mean(pe$d_ce[-i]) / (sd(pe$d_ce[-i]) / sqrt(n - 1)), numeric(1)) else NA
  cat(sprintf("\n%s\n  Cross-entropy per minor-party vote (lower is better) and MAE in flow points (lower is better), arm vs baseline, by election:\n", label))
  print(pe[, .(election, n_cells, ce_arm = round(ce_arm, 4), ce_base = round(ce_base, 4), d_ce = round(d_ce, 4),
               worse_by_2se = !is.na(se_cell) & d_ce > 2 * se_cell, mae_arm = round(mae_arm, 2), mae_base = round(mae_base, 2))])
  cat(sprintf("  POOLED over %d elections: d_ce %+.4f (SE %.4f) %s; better in %d of %d; MAE %.2f vs %.2f%s\n",
              n, m, ifelse(is.na(se), NA, se),
              if (is.na(se)) "(one election: no SE)" else if (m < -se) "BETTER by > 1 SE" else if (m > se) "WORSE by > 1 SE" else "within 1 SE",
              sum(pe$d_ce < 0), n, mean(pe$mae_arm), mean(pe$mae_base),
              if (n < 10) " -- fewer than ten elections: cannot decide (prereg clause 5)" else ""))
  if (n > 2) cat(sprintf("  leave-one-election-out t (negative = arm better): %s\n",
                         paste(sprintf("%s %.2f", pe$election, loo), collapse = ", ")))
  pe[, label := label]
  invisible(list(pe = pe, cells = cells))
}

# =====================================================================================================================
# SOURCE 5: pollsters' respondent-allocated figures
# =====================================================================================================================
rd <- fread("external/reference/polls/derived/poll-ra-readings.csv")
rd[, mid := as.Date(mid)]
rd <- rd[!is.na(election) & election %in% unique(tab$election)]
# previous-election flows for each reading's election, as a named vector per election
prevflows <- function(el) {
  e <- unique(tab[election == el, .(region, end)])
  pe_ <- prev_election(e$region, e$end)
  if (is.na(pe_)) return(NULL)
  d <- tab[election == pe_]
  oth <- d[class %in% c("OTH", "OTH_RIGHT", "IND")]
  v <- setNames(d$flow, d$class)
  v["OTHPOOL"] <- if (nrow(oth)) weighted.mean(oth$flow, oth$w) else NA_real_
  attr(v, "prev") <- pe_
  v
}
pf <- lapply(setNames(unique(rd$election), unique(rd$election)), prevflows)
rd[, `:=`(f_ra = NA_real_, f_prev = NA_real_, d = NA_real_, d_pub = NA_real_)]
for (i in seq_len(nrow(rd))) {
  v <- pf[[rd$election[i]]]
  if (is.null(v)) next
  if (!is.na(rd$alp[i])) {
    f_ra <- fpu_implied_minor_flow(rd$ra_alp[i], rd$alp[i], rd$lnp[i], rd$und[i])
    fp <- c(GRN = rd$grn[i], ONP = rd$onp[i], OTHPOOL = rd$oth[i])
    fl <- v[c("GRN", "ONP", "OTHPOOL")]; names(fl) <- names(fp)
    if (is.na(fl["ONP"])) fl["ONP"] <- fl["OTHPOOL"]
    f_pv <- fpu_prev_at_mix(fp, fl)
    set(rd, i, c("f_ra", "f_prev", "d"), list(f_ra, f_pv, f_ra - f_pv))
    if (!is.na(rd$prev_alp_pub[i])) {
      m <- 100 - (rd$alp[i] + rd$lnp[i]) * 100 / (100 - rd$und[i])
      set(rd, i, "d_pub", 100 * (rd$ra_alp[i] - rd$prev_alp_pub[i]) / m)
    }
  } else if (!is.na(rd$prev_alp_pub[i]) && !is.na(rd$ae_minor[i])) {
    set(rd, i, c("d", "d_pub"), list(100 * (rd$ra_alp[i] - rd$prev_alp_pub[i]) / rd$ae_minor[i],
                                     100 * (rd$ra_alp[i] - rd$prev_alp_pub[i]) / rd$ae_minor[i]))
  }
}
win <- function(x, lo, hi) x >= lo & x <= hi
D <- rd[!is.na(d), .(n_cycle = .N, D_cycle = mean(d),
                     n180 = sum(win(days_before, 0, 180)), D180 = mean(d[win(days_before, 0, 180)]),
                     n60 = sum(win(days_before, 0, 60)), D60 = mean(d[win(days_before, 0, 60)]),
                     D180_pub = mean(d_pub[win(days_before, 0, 180)], na.rm = TRUE),
                     sources = paste(unique(source), collapse = "+")), by = election][order(election)]
# actual pooled shift: votes at E, flows at E vs E-1
D[, D_act := vapply(election, function(el) {
  v <- pf[[el]]; d <- tab[election == el]
  if (is.null(v)) return(NA_real_)
  pv <- v[d$class]; ok <- !is.na(pv)
  sum(d$w[ok] * (d$flow[ok] - pv[ok])) / sum(d$w[ok])
}, numeric(1))]
D[, prev := vapply(election, function(el) if (is.null(pf[[el]])) NA_character_ else attr(pf[[el]], "prev"), character(1))]
cat("\nPUH1 Poll-implied shift in minor parties' pooled flow to Labor (flow points; + = more to Labor than at the previous\n")
cat("     election), by election: readings in the whole cycle, last 180 days (primary) and last 60 days; D180_pub uses the\n")
cat("     pollster's own last-election figure instead of ours; D_act is what actually happened (closer to D_act is better):\n")
print(D[, .(election, prev, sources, n_cycle, D_cycle = round(D_cycle, 1), n180, D180 = round(D180, 1),
            n60, D60 = round(D60, 1), D180_pub = round(D180_pub, 1), D_act = round(D_act, 1),
            err180 = round(D180 - D_act, 1), err_zero = round(-D_act, 1))])
fwrite(rd, file.path(OUT, "flow-polls-uh-scores-poll-readings.csv"))

poll_cells <- function(Dcol, basefun) {
  rbindlist(lapply(D[!is.na(get(Dcol)) & election %in% tab$election]$election, function(el) {
    d <- tab[election == el]; Dv <- D[election == el][[Dcol]]
    base <- vapply(seq_len(nrow(d)), function(i) basefun(d$region[i], d$class[i], d$end[i]), numeric(1))
    names(base) <- d$class
    data.table(election = el, class = d$class, actual = d$flow, w = d$w, base = base,
               arm = fpu_apply_shift(base, Dv))
  }))
}
bm5 <- function(rg, cls, end) b_mean5(cls, end)
bls <- function(rg, cls, end) b_last(rg, cls, end)
s5a <- score_pair(poll_cells("D180", bm5), "PUH2 source 5, PRIMARY: B-mean5 + poll shift (last 180 days) vs B-mean5")
s5b <- score_pair(poll_cells("D180", bls), "PUH2 source 5, secondary: B-last + poll shift (180 days) vs B-last")
s5c <- score_pair(poll_cells("D_cycle", bm5), "PUH2 source 5, secondary: B-mean5 + whole-cycle shift vs B-mean5")
s5d <- score_pair(poll_cells("D180_pub", bm5), "PUH2 source 5, clause 4 check: shift from the pollster's own last-election figure")
# Amendment 2 sensitivity: optional-preferential elections out (fpu_implied_minor_flow assumes every minor vote reaches a
# major; under OPV a poll's figure is over the non-exhausting part only, so the reading is mis-scaled)
opv <- c("nsw2015", "nsw2019", "nsw2023", "nsw2011", "qld2015", "qld2012")
s5e <- score_pair(poll_cells("D180", bm5)[!(election %in% opv)], "PUH2 amendment 2: PRIMARY without optional-preferential elections")

# =====================================================================================================================
# SOURCE 6: Senate ballots
# =====================================================================================================================
sfiles <- list.files(OUT, "^senate-major-order-[0-9]{4}-[A-Z]+\\.csv$", full.names = TRUE)
sen <- rbindlist(lapply(sfiles, function(f) {
  yr <- as.integer(sub(".*order-([0-9]{4})-.*", "\\1", f))
  x <- fpu_senate_class_flows(fread(f, encoding = "UTF-8"))
  x[, `:=`(year = yr, state = sub(".*-([A-Z]+)\\.csv$", "\\1", f))]
}))
sen <- sen[class %in% CLS]
cat(sprintf("\nPUH3 Senate files read: %d (years %s)\n", length(sfiles), paste(sort(unique(sen$year)), collapse = ", ")))
# national Senate by class, and the House-minus-Senate level gap per class and year
senN <- sen[, .(alp = sum(alp), lnp = sum(lnp), n = sum(n)), by = .(year, class)][, to_alp := 100 * alp / (alp + lnp)]
gapN <- merge(senN[, .(year, class, s = to_alp)], fedn[, .(year, class, h = flow)], by = c("year", "class"))[, b := h - s]
val <- merge(sen[, .(year, state, class, s = to_alp, ballots = n, exhaust)], fst[, .(year, state, class, h = flow, w)],
             by = c("year", "state", "class"))
cat("PUH3 VALIDITY (same election, not a forecast): Senate share ranking Labor over the Coalition vs the House flow to\n")
cat("     Labor, same state and class (points; bias = House minus Senate):\n")
print(val[, .(cells = .N, bias = round(weighted.mean(h - s, w), 1), mae = round(weighted.mean(abs(h - s), w), 1),
              cor = round(cor(h, s), 2)), by = class])
print(val[, .(cells = .N, bias = round(weighted.mean(h - s, w), 1), mae = round(weighted.mean(abs(h - s), w), 1)), by = year])
fwrite(val, file.path(OUT, "flow-polls-uh-scores-senate-validity.csv"))

# T-state: state elections after the first Senate file
fed_end <- cyc[region == "fed"][order(end)]
state_targets <- unique(tab[region != "fed" & end > as.Date("2016-07-02"), .(election, region, year, end)])
st_abbr <- c(nsw = "NSW", vic = "VIC", qld = "QLD", sa = "SA", wa = "WA", tas = "TAS", act = "ACT", nt = "NT")
cells6 <- rbindlist(lapply(seq_len(nrow(state_targets)), function(i) {
  e <- state_targets[i]
  Fy <- max(fed_end$year[fed_end$end < e$end])
  stc <- st_abbr[[e$region]]
  d <- tab[election == e$election]
  rbindlist(lapply(seq_len(nrow(d)), function(j) {
    cl <- d$class[j]
    s <- sen[year == Fy & state == stc & class == cl]$to_alp
    b <- gapN[year == Fy & class == cl]$b
    h <- fst[year == Fy & state == stc & class == cl]$flow
    data.table(election = e$election, fed = Fy, class = cl, actual = d$flow[j], w = d$w[j], keyed = d$keyed[j],
               senate = if (length(s) && length(b)) s + b else NA_real_, senate_raw = if (length(s)) s else NA_real_,
               fedstate = if (length(h)) h else NA_real_,
               mean5 = b_mean5(cl, e$end), last = b_last(e$region, cl, e$end))
  }))
}))
cells6[, arm := senate]
s6a <- score_pair(copy(cells6)[, base := mean5], "PUH4 source 6, PRIMARY: Senate (level-corrected) vs B-mean5, state elections")
s6b <- score_pair(copy(cells6)[, base := fedstate], "PUH4 source 6, secondary: Senate vs B-fedstate (House flows by state, same federal election)")
s6c <- score_pair(copy(cells6)[, base := last], "PUH4 source 6, secondary: Senate vs B-last")
s6k <- score_pair(copy(cells6)[keyed == TRUE][, base := mean5], "PUH4 source 6, clause 4 check: key-backed cells only, vs B-mean5")
cells6[, blend := (senate + fedstate) / 2]
s6d <- score_pair(copy(cells6)[, `:=`(arm = blend, base = fedstate)], "PUH4 source 6, secondary: half Senate, half House-by-state vs B-fedstate")
# Not a registered arm: the two baselines against each other on the same cells (B-fedstate is what the existing,
# off-by-default AUSPOL_STATE_FLOWS_AEC switch does), reported because the Senate arm's comparison depends on it.
s6h <- score_pair(copy(cells6)[, `:=`(arm = fedstate, base = mean5)], "PUH4 (unregistered, reported): B-fedstate vs B-mean5, same cells")
# Amendment 2 sensitivities. (a) Target = the answer key (output/flows-key-table.csv, reconstructed from distributions of
# preferences: a / (1 - e)), weighted by the class's first-preference votes, where the key exists. (b) Baseline = the
# shipped estimate_flow() on the anchor's flow file as at the day before polling day (B-ship); compulsory-preferential
# elections only, because the anchor's optional-preferential rows mix exhaust into flow_alp.
keyt <- fread("output/flows-key-table.csv")[, .(election, class = party, key_flow = 100 * a / pmax(1 - e, 0.01), key_w = F_votes)]
ck <- merge(copy(cells6), keyt, by = c("election", "class"))
ck[, `:=`(actual = key_flow, w = key_w)]
s6ka <- score_pair(copy(ck)[, base := mean5], "PUH4 amendment 2: Senate vs B-mean5, target = answer key")
s6kb <- score_pair(copy(ck)[, base := fedstate], "PUH4 amendment 2: Senate vs B-fedstate, target = answer key")
s6kc <- score_pair(copy(ck)[, `:=`(arm = fedstate, base = mean5)], "PUH4 amendment 2: B-fedstate vs B-mean5, target = answer key")
anchor_fl <- load_preference_flows()
ship_of <- function(cl, el) {
  e <- unique(tab[election == el, .(year, end)])
  est <- tryCatch(estimate_flow(anchor_fl, cl, e$year, cycles, as_of = e$end - 1L), error = function(err) NULL)
  if (is.null(est)) NA_real_ else est$flow
}
cells6[, ship := vapply(seq_len(.N), function(i) ship_of(class[i], election[i]), numeric(1))]
cp <- copy(cells6)[!(election %in% opv)]
s6sa <- score_pair(copy(cp)[, base := ship], "PUH4 amendment 2: Senate vs B-ship (shipped estimate_flow as at), compulsory-preferential")
s6sb <- score_pair(copy(cp)[, `:=`(arm = fedstate, base = ship)], "PUH4 amendment 2: B-fedstate vs B-ship, compulsory-preferential")
fwrite(cells6, file.path(OUT, "flow-polls-uh-scores-senate-state.csv"))

# T-fed: House by state at E from Senate at E-1
fedE <- c(2019L, 2022L, 2025L); prevE <- c(2016L, 2019L, 2022L)
cellsF <- rbindlist(lapply(seq_along(fedE), function(k) {
  tgt <- fst[year == fedE[k]]
  rbindlist(lapply(seq_len(nrow(tgt)), function(j) {
    s <- sen[year == prevE[k] & state == tgt$state[j] & class == tgt$class[j]]$to_alp
    b <- gapN[year == prevE[k] & class == tgt$class[j]]$b
    h <- fst[year == prevE[k] & state == tgt$state[j] & class == tgt$class[j]]$flow
    data.table(election = paste0("fed", fedE[k]), class = paste(tgt$state[j], tgt$class[j]), actual = tgt$flow[j],
               w = tgt$w[j], arm = if (length(s) && length(b)) s + b else NA_real_, base = if (length(h)) h else NA_real_)
  }))
}))
s6f <- score_pair(cellsF, "PUH5 source 6, secondary: House by state at E from Senate at E-1 (level-corrected) vs House by state at E-1")

# =====================================================================================================================
# AMENDMENT 1, 6b: state upper-house first preferences against lower-house, by district
# =====================================================================================================================
ouh <- fread("output/other-upper-house-fp.csv")[geo_level == "district" & !is.na(party_class)]
eco <- rbindlist(lapply(unique(ouh$election), function(el) {
  d <- ouh[election == el]
  if (!all(c("upper", "lower") %in% d$house)) return(NULL)
  sh <- d[, .(share = 100 * sum(votes) / total_votes[1]), by = .(house, geo, party_class)]
  sh[, col := paste0(fifelse(house == "upper", "up_", "lo_"), party_class)]
  wide <- dcast(sh, geo ~ col, value.var = "share", fill = 0)
  tv <- d[house == "lower", .(votes = total_votes[1]), by = geo]
  wide <- merge(wide, tv, by = "geo")
  rbindlist(lapply(CLS, function(cl) {
    r <- fpu_eco_ratio(wide, cl)
    data.table(election = el, class = cl, eco = r$to_alp, b_alp = r$b_alp, b_lnp = r$b_lnp, districts = r$n)
  }))
}))
cat("\nPUH6 Amendment 1 (6b): where a class's upper-house voters go in the lower house where the class has no lower-house\n")
cat("     candidate (ecological; first available choice, not a preference order). eco = percent to Labor of the Labor+Coalition\n")
cat("     part; actual = that election's flow; NA = slopes not both positive or under 5 districts:\n")
ev <- merge(eco, tab[, .(election, class, actual = flow)], by = c("election", "class"), all.x = TRUE)
print(ev[, .(election, class, districts, b_alp = round(b_alp, 2), b_lnp = round(b_lnp, 2), eco = round(eco, 1), actual = round(actual, 1))])
nxt <- c(nsw2019 = "nsw2023", wa2021 = "wa2025")
cellsE <- rbindlist(lapply(names(nxt), function(from) {
  e <- unique(tab[election == nxt[[from]], .(election, region, end)])
  d <- tab[election == e$election]
  rbindlist(lapply(seq_len(nrow(d)), function(j) {
    r <- eco[election == from & class == d$class[j]]$eco
    m5 <- b_mean5(d$class[j], e$end)
    data.table(election = e$election, class = d$class[j], actual = d$flow[j], w = d$w[j],
               arm = if (length(r) && !is.na(r)) r else m5, base = m5, used = length(r) && !is.na(r))
  }))
}))
cat(sprintf("  cells where the reading exists and replaces B-mean5: %d of %d\n", sum(cellsE$used), nrow(cellsE)))
s6e <- score_pair(cellsE, "PUH6 6b time-forward: previous state election's ecological reading vs B-mean5")

# =====================================================================================================================
# AMENDMENT 1, 6c: Victorian Legislative Council distributions (group voting tickets)
# =====================================================================================================================
dop <- rbindlist(lapply(c(2018L, 2022L), function(yr) {
  dist <- fread(sprintf("output/council-dist-%d.csv", yr), encoding = "UTF-8")
  cand <- unique(fread(sprintf("output/council-fp-cand-%d.csv", yr), encoding = "UTF-8")[column_kind == "candidate" & !is.na(candidate) & candidate != "",
                                                                                         .(region, candidate, group_name)])
  cand <- unique(cand, by = c("region", "candidate"))
  cand[, class := classify_party(group_name)]
  x <- fpu_dop_class_flows(dist, cand[, .(region, candidate, class)])
  x[, year := yr]
}))
cat("\nPUH7 Amendment 1 (6c): Victorian Legislative Council exclusions, ballot papers passed to Labor vs Coalition candidates\n")
cat("     (group voting tickets: mostly the party's lodged ticket, not its voters), against the lower-house flow that year:\n")
dv <- merge(dop, tab[region == "vic", .(year, class, actual = flow)], by = c("year", "class"), all.x = TRUE)
print(dv[, .(year, class, n_counts, papers = alp + lnp, to_alp = round(to_alp, 1), actual = round(actual, 1))])
e22 <- unique(tab[election == "vic2022", .(end)])$end
d22 <- tab[election == "vic2022"]
cellsD <- rbindlist(lapply(seq_len(nrow(d22)), function(j) {
  r <- dop[year == 2018 & class == d22$class[j]]$to_alp
  m5 <- b_mean5(d22$class[j], e22)
  data.table(election = "vic2022", class = d22$class[j], actual = d22$flow[j], w = d22$w[j],
             arm = if (length(r)) r else m5, base = m5)
}))
s6g <- score_pair(cellsD, "PUH7 6c time-forward: vic2018 Legislative Council transfers vs B-mean5, vic2022")

all_pe <- rbindlist(lapply(list(s5a, s5b, s5c, s5d, s5e, s6a, s6b, s6c, s6k, s6d, s6h, s6ka, s6kb, s6kc, s6sa, s6sb, s6f, s6e, s6g), `[[`, "pe"), fill = TRUE)
fwrite(all_pe, file.path(OUT, "flow-polls-uh-scores-by-election.csv"))

# =====================================================================================================================
# Victoria 2026, after the fact, pre-election data only
# =====================================================================================================================
cat("\nPUH8 Victoria 2026 (report only; nothing fitted on it). Flow to Labor, percent of the Labor+Coalition part:\n")
v26_end <- cycles[region == "vic" & year == 2026]$end
cat(sprintf("  B-mean5 as at polling day: ONP %.1f, OTH %.1f, OTH_RIGHT %.1f, IND %.1f, GRN %.1f\n",
            b_mean5("ONP", v26_end), b_mean5("OTH", v26_end), b_mean5("OTH_RIGHT", v26_end), b_mean5("IND", v26_end), b_mean5("GRN", v26_end)))
v25 <- sen[year == 2025 & state == "VIC"]
for (cl in CLS) {
  s <- v25[class == cl]; b <- gapN[year == 2025 & class == cl]$b
  if (nrow(s)) cat(sprintf("  Senate 2025 Victoria %-9s ballots %8d: %.1f%% rank Labor over the Coalition (exhaust %.1f%%); level-corrected %.1f\n",
                           cl, s$n, s$to_alp, s$exhaust, s$to_alp + if (length(b)) b else NA))
}
# The other pair: which of the Coalition and One Nation each class's voters rank first (full group orders, already
# collapsed by scripts/parse_senate_formal_prefs.py into external/reference/aec/senate-prefs/derived/)
for (yr in c(2022L, 2025L)) {
  sq <- fread(sprintf("external/reference/aec/senate-prefs/derived/vic%d-sequences.csv.gz", yr))
  gr <- fread(sprintf("external/reference/aec/senate-prefs/derived/vic%d-groups.csv", yr), encoding = "UTF-8")
  a_l <- gr$letter[grepl("^Liberal|Nationals", gr$name) & !grepl("Democ", gr$name)]; b_l <- gr$letter[grepl("One Nation", gr$name)]
  if (!length(a_l) || !length(b_l)) next
  po <- fpu_pair_order(sq, gr, a_l, b_l)
  cat(sprintf("  Senate %d Victoria, Coalition (%s) ranked above One Nation (%s), percent of each class's ballots ranking either:\n    %s\n",
              yr, paste(a_l, collapse = ","), paste(b_l, collapse = ","),
              paste(sprintf("%s %.1f (n %d)", po$class, po$a_share, po$a_n + po$b_n)[!po$class %in% c("LNP", "ONP")], collapse = "; ")))
}
h25 <- fst[year == 2025 & state == "VIC"]
cat(sprintf("  House 2025 Victoria by class: %s\n", paste(sprintf("%s %.1f", h25$class, h25$flow), collapse = ", ")))
for (cl in CLS) { r <- dop[year == 2022 & class == cl]; if (nrow(r)) cat(sprintf("  vic2022 LC transfers %-9s %.1f%% to Labor (%d counts; ticket-driven)\n", cl, r$to_alp, r$n_counts)) }
# Victorian state polls before 28 Nov 2026 with a respondent-allocated Labor-v-Coalition figure, as Poll Bludger reported
# them (external/reference/polls/pollbludger/posts.csv; posts end 13 Oct 2026). Primaries and figures copied from
# the posts quoted; the DemosAU February poll is left out because its two-party figure is a stated formula (75% of One
# Nation to the Coalition), not respondents' answers.
vpolls <- data.table(
  post = c("2025-12-10 Resolve Strategic", "2026-03-04 RedBridge (fieldwork 18-27 Feb)", "2026-03-24 Freshwater Strategy",
           "2026-09-16 RedBridge (fieldwork 1-14 Sep)"),
  alp = c(28, 25, 27, 24), lnp = c(39, 28, 30, 29), grn = c(12, 13, 14, 15), onp = c(NA, 24, 20, 25), ra_alp = c(49, 48, 48, 44))
vpolls[, oth := 100 - alp - lnp - grn - fifelse(is.na(onp), 0, onp)]
g <- b_last("vic", "GRN", v26_end); o <- weighted.mean(tab[election == "vic2022" & class %in% c("OTH", "OTH_RIGHT", "IND")]$flow,
                                                         tab[election == "vic2022" & class %in% c("OTH", "OTH_RIGHT", "IND")]$w)
vpolls[, f_ra := fpu_implied_minor_flow(ra_alp, alp, lnp)]
# One Nation's flow implied by each poll, holding Greens at vic2022's measured flow and other minors at vic2022's pooled
vpolls[, onp_implied := fifelse(is.na(onp), NA_real_, 100 * ((ra_alp - alp) - grn * g / 100 - oth * o / 100) / onp)]
cat(sprintf("  Victorian state polls with a respondent-allocated figure (Greens held at %.1f, other minors at %.1f, both vic2022):\n", g, o))
print(vpolls[, .(post, alp, lnp, grn, onp, oth, ra_alp, minors_to_alp = round(f_ra, 1), onp_to_alp_implied = round(onp_implied, 1))])
cat(sprintf("  Mean One Nation flow to Labor implied by the three polls that name One Nation: %.1f (Coalition %.1f)\n",
            mean(vpolls$onp_implied, na.rm = TRUE), 100 - mean(vpolls$onp_implied, na.rm = TRUE)))
