# FLOW-LEVEL SCREEN OF AUSPOL_FLOW_CARRY (docs/plans/prereg-flow-carry-2026-12-01.md, "flow-level secondary").
#   powershell.exe -Command 'Rscript "scripts/flow_carry_screen.R"'      (~1 minute; reads transfer files, writes nothing)
# For every election with pair events and an earlier baseline: each pair event's A/B split scored in bits per vote
# under the baseline alone and under baseline + carried shift (time-forward: shift and weights from earlier elections).
# Arms: carry with the pooled baseline (mode 1), with the 2-year recency baseline (mode 2), and each plus Pete's stated
# Coalition v One Nation starting level (LNP|ONP = 0.65, sd 0.33). Lower bits is better.
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
PETE <- c("LNP|ONP" = 0.65)
bits <- function(a, n, lgt) { p <- plogis(lgt); -(a * log2(p) + (n - a) * log2(1 - p)) }
arms <- list(list(name = "carry, pooled baseline (1)", hl = 0, prior = NULL),
             list(name = "carry + Pete LNP|ONP 0.65, pooled (1)", hl = 0, prior = PETE),
             list(name = "carry, 2-year baseline (2)", hl = 2, prior = NULL),
             list(name = "carry + Pete LNP|ONP 0.65, 2-year (2)", hl = 2, prior = PETE))
per <- list(); shifts <- list()
for (arm in arms) {
  h <- auspol:::.fc_history_cached(arm$hl)
  E <- h$E; els <- unique(E$election)
  for (e in els) {
    est <- flow_carry_shifts(e, hl = arm$hl, history = h, prior_level = arm$prior)
    shifts[[length(shifts) + 1L]] <- cbind(arm = arm$name, election = e, est)
    ev <- E[E$election == e]
    ev$d <- est$shift[match(ev$pair, est$pair)]; ev$d[!is.finite(ev$d)] <- 0
    ev$b0 <- bits(ev$a, ev$n, ev$base); ev$b1 <- bits(ev$a, ev$n, ev$base + ev$d)
    per[[length(per) + 1L]] <- ev[, list(arm = arm$name, votes = sum(n), base_bits = sum(b0) / sum(n), arm_bits = sum(b1) / sum(n),
                                         n_train = est$n_train[1]), by = c("election", "pair")]
  }
}
P <- rbindlist(per); SH <- rbindlist(shifts)
P[, d := arm_bits - base_bits]
cat("FCR1 change in bits per vote of the pair split (arm minus baseline; negative = better), per election mean, SE across elections\n")
el <- P[, list(d = sum(d * votes) / sum(votes), n_train = n_train[1]), by = c("arm", "election")]
summ <- function(x) x[, list(elections = .N, mean_change = round(mean(d), 5), se = round(sd(d) / sqrt(.N), 5), better = sum(d < 0)), by = "arm"]
print(summ(el), row.names = FALSE)
cat("FCR1b the same, only elections whose weights rest on 30+ earlier rows\n"); print(summ(el[el$n_train >= 30]), row.names = FALSE)
cat("FCR2 by pair (vote-weighted over every election; negative = better)\n")
print(dcast(P[, list(d = round(sum(d * votes) / sum(votes), 5)), by = c("arm", "pair")], pair ~ arm, value.var = "d"), row.names = FALSE)
cat("FCR3 by election, LNP|ONP pair: change in bits, carried shift, history share -> starting share\n")
lo <- merge(P[P$pair == "LNP|ONP", list(arm, election, d = round(d, 4), votes)],
            SH[SH$pair == "LNP|ONP", list(arm, election, shift = round(shift, 3), hist = round(100 * hist_share, 1),
                                          start = round(100 * plogis(qlogis(hist_share) + shift), 1))], by = c("arm", "election"))
lo[, day := auspol:::.fc_dates(election)]; setorder(lo, arm, day)
print(lo[, list(arm, election, votes, d, shift, hist, start)], row.names = FALSE)
cat("FCR4 time-forward error of the predicted shift against the measured one (precision-weighted RMS, logit; lower is better)\n")
for (hl in c(0, 2)) {
  S <- auspol:::.fc_history_cached(hl)$S
  for (nm in grep(if (hl == 0) "pooled" else "2-year", unique(SH$arm), value = TRUE)) {
    m <- merge(S[, list(election, pair, shift_actual = shift, se)], SH[SH$arm == nm, list(election, pair, shift)], by = c("election", "pair"))
    w <- 1 / (m$se^2 + 0.05^2)
    cat(sprintf("    %-40s rows %3d | carry %.4f | no carry %.4f\n", nm, nrow(m), sqrt(sum(w * (m$shift - m$shift_actual)^2) / sum(w)),
                sqrt(sum(w * m$shift_actual^2) / sum(w))))
  }
}
cat("FCR5 Coalition v One Nation (LNP|ONP) history: measured shift per election (pooled baseline), seats and votes\n")
S0 <- auspol:::.fc_history_cached(0)$S; S2 <- auspol:::.fc_history_cached(2)$S
lh <- merge(S0[S0$pair == "LNP|ONP", list(election, day, shift_pooled = round(shift, 3), se = round(se, 3), seats, votes)],
            S2[S2$pair == "LNP|ONP", list(election, shift_2y = round(shift, 3))], by = "election", all = TRUE)
setorder(lh, day); print(lh, row.names = FALSE)
cat("FCR6 vic2026 and nsw2027 starting flows from each arm (share to the first-named; history = the baseline's own share)\n")
for (tg in c("vic2026", "nsw2027")) for (arm in arms) {
  est <- flow_carry_shifts(tg, hl = arm$hl, history = auspol:::.fc_history_cached(arm$hl), prior_level = arm$prior)
  cat(sprintf("  %s | %-40s | %s\n", tg, arm$name, paste(sprintf("%s %.1f%%->%.1f%% (carry %+.2f%s)", est$pair, 100 * est$hist_share,
      100 * plogis(qlogis(est$hist_share) + est$shift), est$carry_shift, ifelse(is.finite(est$prior_shift), sprintf(", Pete %+.2f", est$prior_shift), "")), collapse = "; ")))
}
