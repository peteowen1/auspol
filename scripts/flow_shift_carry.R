# CARRY-OVER OF A PREFERENCE PAIR'S SHIFT, WITH EVERY PREVIOUS SOURCE IN ONE REGRESSION (Pete, 30 Nov 2026: "Don't only
# keep the best info use both and weight accordingly ... put both features in and let the model decide the weight").
#   Rscript scripts/flow_shift_carry.R      (after scripts/flow_shift_history.R tf)
# Each row: one election E x one pair. Target: E's shift (time-forward baseline). Features, all from elections BEFORE E:
#   same    the same pair's shift at the previous election in the same jurisdiction
#   other   the same pair's shift at the most recent election ELSEWHERE
#   recent  vote-weighted mean of the pair's shifts at every election elsewhere in the 3 years before E
# A missing feature is 0 (no information = no carry) with a 0/1 flag beside it, so rows are never dropped for want of one.
# Scored TIME-FORWARD: each election predicted from a fit on elections before it only. Error = precision-weighted root
# mean square of (predicted - actual shift), logit scale; lower is better. Compared with: no carry (predict 0), and each
# feature alone.
suppressMessages(library(data.table))
S <- fread("C:/night28/swung/flowshift/flow-shift-history-tf.csv"); S[, day := as.Date(day)]
stopifnot(nrow(S) > 100, !anyNA(S$day))
setorder(S, day)
feat <- function(i) {
  r <- S[i]; past <- S[S$day < r$day & S$pair == r$pair]
  ps <- past[past$region == r$region]; po <- past[past$region != r$region]
  rec <- po[po$day >= r$day - 3 * 365]
  data.table(election = r$election, pair = r$pair, region = r$region, day = r$day, shift = r$shift, se = r$se,
             same = if (nrow(ps)) ps$shift[nrow(ps)] else 0, has_same = as.integer(nrow(ps) > 0),
             other = if (nrow(po)) po$shift[nrow(po)] else 0, has_other = as.integer(nrow(po) > 0),
             recent = if (nrow(rec)) sum(rec$shift * rec$votes) / sum(rec$votes) else 0, has_recent = as.integer(nrow(rec) > 0))
}
X <- rbindlist(lapply(seq_len(nrow(S)), feat)); X[, w := 1 / (se^2 + 0.05^2)]
cat(sprintf("FCY1 rows %d | with a same-place previous %d, an elsewhere previous %d, an elsewhere election in the last 3 years %d\n",
            nrow(X), sum(X$has_same), sum(X$has_other), sum(X$has_recent)))
FORMS <- list("no carry (predict 0)" = NULL, "same place only" = shift ~ 0 + same, "elsewhere, latest only" = shift ~ 0 + other,
              "elsewhere, last 3 years" = shift ~ 0 + recent, "same + elsewhere latest" = shift ~ 0 + same + other,
              "same + elsewhere 3 years" = shift ~ 0 + same + recent, "all three" = shift ~ 0 + same + other + recent)
els <- unique(X$election[order(X$day)]); res <- list()
for (nm in names(FORMS)) {
  f <- FORMS[[nm]]; pr <- rep(NA_real_, nrow(X))
  for (e in els) {
    tr <- X[X$day < X$day[X$election == e][1]]; te <- which(X$election == e)
    if (nrow(tr) < 15) next
    pr[te] <- if (is.null(f)) 0 else predict(lm(f, data = tr, weights = tr$w), newdata = X[te])
  }
  ok <- !is.na(pr)
  res[[nm]] <- data.table(model = nm, scored = sum(ok), rmse = sqrt(sum(X$w[ok] * (pr[ok] - X$shift[ok])^2) / sum(X$w[ok])))
  X[[paste0("p_", length(res))]] <- pr
}
R <- rbindlist(res); base <- R$rmse[1]; R[, vs_no_carry := round(rmse - base, 4)]
cat("FCY2 time-forward error of the predicted shift (logit; 0.1 is about 2.5 points at a 50% flow); lower is better\n")
print(R[, .(model, scored, rmse = round(rmse, 4), vs_no_carry)], row.names = FALSE)
# paired by election, each election counted once, against no carry and against same-place only
pe <- function(j, k) { ok <- !is.na(X[[paste0("p_", j)]]) & !is.na(X[[paste0("p_", k)]])
  d <- X[ok, .(d = sum(w * ((get(paste0("p_", j)) - shift)^2 - (get(paste0("p_", k)) - shift)^2)) / sum(w)), by = election]$d
  sprintf("%+.4f (SE %.4f), better in %d of %d elections", mean(d), sd(d) / sqrt(length(d)), sum(d < 0), length(d)) }
cat("FCY3 squared error change per election (negative = better):\n")
for (j in 2:7) cat(sprintf("    %-26s v no carry: %s | v same place only: %s\n", names(FORMS)[j], pe(j, 1), if (j == 2) "-" else pe(j, 2)))
full <- lm(FORMS[["all three"]], data = X, weights = X$w); two <- lm(FORMS[["same + elsewhere 3 years"]], data = X, weights = X$w)
cat("FCY4 weights fitted on every row (for reading, not scoring):\n"); print(round(summary(full)$coefficients, 3)); print(round(summary(two)$coefficients, 3))
v <- X[election == "sa2026"]; cat("FCY5 sa2026 (last row), features and actual:\n"); print(v[, .(pair, shift = round(shift, 2), same = round(same, 2), other = round(other, 2), recent = round(recent, 2))], row.names = FALSE)
