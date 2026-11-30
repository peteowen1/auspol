# Score plans/prereg-vote-type-followup-2026-12-01.md from three quick_arm cache folders (baseline, real arm, placebo).
# Run:  Rscript scripts/score_vote_type_followup.R <cache-root> <base-key> <arm-key> <placebo-key> [sims=1000]
# Reads <cache-root>/<key>/<pair>/{sharedetail,allprobs}.csv; writes nothing. Log codes VTS11-VTS14.
suppressPackageStartupMessages(library(data.table))
a <- commandArgs(trailingOnly = TRUE)
root <- a[1]; keys <- c(base = a[2], arm = a[3], placebo = a[4])
sims <- if (length(a) >= 5) as.numeric(a[5]) else 1000
eps <- 0.5 / sims
pairs <- Reduce(intersect, lapply(keys, function(k) basename(list.dirs(file.path(root, k), recursive = FALSE))))
pairs <- pairs[vapply(pairs, function(p) all(file.exists(file.path(root, keys, p, "sharedetail.csv"))), logical(1))]
cat("VTS11 elections scored:", paste(pairs, collapse = " "), "\n")
stopifnot(length(pairs) >= 2)
rd <- function(k, f) rbindlist(lapply(pairs, function(p) fread(file.path(root, k, p, f), showProgress = FALSE)[, pair := p]))
SD <- lapply(keys, rd, f = "sharedetail.csv")
AP <- lapply(keys, rd, f = "allprobs.csv")

# seat-winner log loss per seat
ll <- function(ap) {
  ap <- copy(ap); ap[, hit := !is.na(actual) & party == actual]
  w <- ap[, .(p = sum(prob[hit])), by = .(pair, seat)]
  w[, ll := -log(pmax(p, eps))]
  w
}
L <- lapply(AP, ll)
LL <- merge(merge(L$base[, .(pair, seat, b = ll)], L$arm[, .(pair, seat, r = ll)], by = c("pair", "seat")),
            L$placebo[, .(pair, seat, s = ll)], by = c("pair", "seat"))
clus <- function(d, g) { m <- tapply(d, g, sum); n <- length(d); G <- length(m)
  c(mean = sum(d) / n, se = sqrt(G / (G - 1) * sum((m - mean(d) * tapply(d, g, length))^2)) / n) }
pe <- LL[, .(seats = .N, base = mean(b), real = mean(r), placebo = mean(s), real_minus_base = mean(r - b),
             placebo_minus_base = mean(s - b)), by = pair]
cat("\nVTS12 seat-winner log loss (lower is better), per election and pooled; SE clustered on election:\n")
print(pe[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 4) else x)])
cr <- clus(LL$r - LL$b, LL$pair); cp <- clus(LL$s - LL$b, LL$pair); crp <- clus(LL$r - LL$s, LL$pair)
cat(sprintf("VTS12 pooled over %d seats: base %.4f, real %.4f (%+.4f, SE %.4f), placebo %.4f (%+.4f, SE %.4f); real - placebo %+.4f (SE %.4f)\n",
            nrow(LL), mean(LL$b), mean(LL$r), cr[1], cr[2], mean(LL$s), cp[1], cp[2], crp[1], crp[2]))

# primary error for IND and OTH_RIGHT on rows where the class stands (baseline prediction > 0)
S <- merge(merge(SD$base[, .(pair, seat, party, actual = actual_share, b = pred_share)],
                 SD$arm[, .(pair, seat, party, r = pred_share)], by = c("pair", "seat", "party")),
           SD$placebo[, .(pair, seat, party, s = pred_share)], by = c("pair", "seat", "party"))
moved <- S[, .(cells_real = sum(abs(r - b) > 0.005), cells_placebo = sum(abs(s - b) > 0.005)), by = pair]
cat("\nVTS13 identity: cells moved by more than 0.005 points per election (an election without the feature must be 0):\n")
print(moved)
for (cl in c("IND", "OTH_RIGHT", "ALP", "LNP", "GRN", "ONP")) {
  x <- S[party == cl & b > 0]
  x[, `:=`(eb = (b - actual)^2, er = (r - actual)^2, es = (s - actual)^2)]
  per <- x[, .(rows = .N, rmse_base = sqrt(mean(eb)), rmse_real = sqrt(mean(er)), rmse_placebo = sqrt(mean(es)),
               d_real = mean(er - eb), d_placebo = mean(es - eb), moved = any(abs(r - b) > 0.005)), by = pair]
  G <- nrow(per)
  sem <- function(v) sd(v) / sqrt(length(v))
  cat(sprintf("\nVTS14 %s primary, %d seat rows where it stands in %d elections. RMSE points (lower is better): base %.3f, real %.3f, placebo %.3f.\n",
              cl, nrow(x), G, sqrt(mean(x$eb)), sqrt(mean(x$er)), sqrt(mean(x$es))),
      sprintf("  squared error change per election, averaged: real %+.4f (SE %.4f), placebo %+.4f (SE %.4f), real - placebo %+.4f (SE %.4f); real better than base in %d of %d elections that moved\n",
              mean(per$d_real), sem(per$d_real), mean(per$d_placebo), sem(per$d_placebo),
              mean(per$d_real - per$d_placebo), sem(per$d_real - per$d_placebo),
              sum(per$moved & per$d_real < 0), sum(per$moved)), sep = "")
  if (cl %in% c("IND", "OTH_RIGHT")) print(per[, lapply(.SD, function(v) if (is.numeric(v)) round(v, 4) else v)])
}
