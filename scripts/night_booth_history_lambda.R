# LANE E H1s WEIGHT (docs/plans/prereg-night-booth-history-2026-12-01.md, amendment 2): how much of the polling-booth
# history each replayed night earns, from the Tier 1 extractions of base and the full H1 arm.
#
#   Rscript scripts/night_booth_history_lambda.R --base=<tier-1 base dir> --arm=<tier-1 H1 dir> [--out=<file.csv>]
#
# Per night: lambda_hat = -sum(e_base * D) / sum(D^2) over the checkpoint cells (first snapshot each seat reaches 10 / 25 /
# 50% counted), D = arm minus base projection, SE clustered on seat (delta method on the two sums). Pooled over a set of
# nights by inverse variance; shrunk lambda = w * lambda_hat, w = z^2 / (z^2 + 1), clipped to [0, 1]. Time-forward:
# fed2022 <- none, vic2022 <- fed2022, fed2025 <- fed2022 + vic2022, live <- all three. Check codes NBHL1-NBHL2.
suppressMessages(library(data.table))
a <- commandArgs(trailingOnly = TRUE)
flag <- function(name, default = NULL) { h <- grep(paste0("^--", name, "="), a, value = TRUE); if (length(h)) sub("^[^=]*=", "", h[1]) else default }
bd <- flag("base"); ad <- flag("arm")
nights <- c("fed2022", "vic2022", "fed2025")   # in date order
rd <- function(d, n) fread(file.path(d, sprintf("night-proj-errors-%s.csv", n)), showProgress = FALSE)[cand_ref == "copy"]
per <- rbindlist(lapply(nights, function(n) {
  B <- rd(bd, n); A <- rd(ad, n)
  X <- merge(B[, list(time, seat, cls, cs = true_cs, final, pb = proj)], A[, list(time, seat, cls, pa = proj)], by = c("time", "seat", "cls"))
  S <- unique(X[, list(time, seat, cs)])[order(seat, time)]
  CP <- rbindlist(lapply(c(0.10, 0.25, 0.50), function(c0) S[S$cs >= c0, list(time = time[1]), by = "seat"]))
  Z <- merge(X, unique(CP), by = c("seat", "time"))
  Z[, `:=`(eb = pb - final, dd = pa - pb)]
  G <- Z[, list(num = sum(eb * dd), den = sum(dd^2)), by = "seat"]
  lam <- -sum(G$num) / sum(G$den)
  # influence of each seat on lambda_hat: (-(num_s) - lam * den_s) / sum(den)
  se <- sqrt(sum((-G$num - lam * G$den)^2)) / sum(G$den)
  data.table(night = n, cells = nrow(Z), seats = nrow(G), lambda_hat = lam, se = se)
}))
cat("NBHL1 per night: the least-squares multiplier of the full polling-booth history (1 = H1 as built, 0 = off)\n"); print(per)
pool <- function(ns) { if (!length(ns)) return(data.table(lambda_hat = NA_real_, se = NA_real_, w = 0, lambda = 0))
  p <- per[per$night %in% ns]; wt <- 1 / p$se^2; lh <- sum(wt * p$lambda_hat) / sum(wt); s <- sqrt(1 / sum(wt)); z2 <- (lh / s)^2
  w <- z2 / (z2 + 1); data.table(lambda_hat = lh, se = s, w = w, lambda = min(1, max(0, w * lh))) }
TF <- rbind(cbind(target = "fed2022", from = "none", pool(character(0))), cbind(target = "vic2022", from = "fed2022", pool("fed2022")),
            cbind(target = "fed2025", from = "fed2022,vic2022", pool(c("fed2022", "vic2022"))),
            cbind(target = "live", from = "fed2022,vic2022,fed2025", pool(nights)))
cat("NBHL2 time-forward shrunk weight per target (lambda = w x lambda_hat, w = z^2/(z^2+1), clipped to [0, 1]):\n"); print(TF)
o <- flag("out"); if (!is.null(o)) fwrite(TF, o)
