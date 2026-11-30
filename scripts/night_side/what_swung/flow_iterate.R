# Preference flows between two finalists, three ways, from the forecast's own flow tables (Pete, 29 Nov 2026:
# "can we re do all the flows using the iteration method and compare to our current assumptions").
#   Rscript scripts/night_side/what_swung/flow_iterate.R   ->  C:/night28/swung/flow-iterate-vic2026.csv
# For an excluded party X and a final pair A v B:
#   direct    the table's own cell X|A+B (what the forecast uses when it exists; "superset" is its fallback)
#   rescale   from each three-way cell X|A+B+T: drop T's share and rescale A and B
#   iterated  from each three-way cell X|A+B+T: T's share is passed on the way T's own votes split between A and B
#             (cell T|A+B), so share to A = x[A] + x[T] * t[A]
# Three-way cells are averaged weighted by the votes behind them. Nothing here is fitted; it reads the saved state.
st <- readRDS("C:/night28/replay70/orig/night-state-vic-2026.rds"); fm <- st$fm; cv <- as.data.frame(fm$coverage)
key <- function(x, s) paste0(x, "|", paste(sort(s), collapse = "+"))
cell <- function(x, s) { k <- key(x, s); v <- fm$conditional[[k]]; src <- "conditional"; if (is.null(v) || !is.numeric(v)) { v <- fm$superset[[k]]; src <- "superset" }; if (is.null(v) || !is.numeric(v)) return(NULL); list(v = v / sum(v), src = src, votes = { h <- cv$votes[cv$cell == k]; if (length(h)) h[1] else NA }, n = { h <- cv$n[cv$cell == k]; if (length(h)) h[1] else NA }) }
P <- c("ALP", "LNP", "GRN", "ONP"); X <- c("ALP", "LNP", "GRN", "ONP", "IND", "OTH", "OTH_RIGHT"); rows <- list()
for (i in 1:3) for (j in (i + 1):4) { A <- P[i]; B <- P[j]
  for (x in setdiff(X, c(A, B))) { d <- cell(x, c(A, B)); r <- it <- w <- numeric(); used <- character()
    for (t in setdiff(P, c(A, B, x))) { c3 <- cell(x, c(A, B, t)); tt <- cell(t, c(A, B)); if (is.null(c3) || is.na(c3$votes)) next
      r <- c(r, c3$v[[A]] / (c3$v[[A]] + c3$v[[B]])); it <- c(it, if (is.null(tt)) NA else c3$v[[A]] + c3$v[[t]] * tt$v[[A]]); w <- c(w, c3$votes); used <- c(used, sprintf("%s (%d contests, %s votes; %s share %.0f%%)", t, c3$n, format(c3$votes, big.mark = ","), t, 100 * c3$v[[t]])) }
    ok <- !is.na(it)
    rows[[length(rows) + 1]] <- data.frame(pair = paste(A, "v", B), from = x, to = A, direct = if (is.null(d)) NA else round(100 * d$v[[A]], 1), direct_table = if (is.null(d)) NA else d$src, direct_contests = if (is.null(d)) NA else d$n, direct_votes = if (is.null(d)) NA else d$votes,
      rescale = if (length(r)) round(100 * weighted.mean(r, w), 1) else NA, iterated = if (any(ok)) round(100 * weighted.mean(it[ok], w[ok]), 1) else NA, three_way_votes = if (length(w)) sum(w) else NA, via = paste(used, collapse = "; ")) } }
R <- do.call(rbind, rows); R$iter_minus_direct <- round(R$iterated - R$direct, 1)
write.csv(R, "C:/night28/swung/flow-iterate-vic2026.csv", row.names = FALSE)
cat("FI1 rows", nrow(R), "| with a direct cell", sum(!is.na(R$direct)), "| with an iterated value", sum(!is.na(R$iterated)), "\n")
print(R[, c("pair", "from", "to", "direct", "direct_table", "direct_contests", "direct_votes", "rescale", "iterated", "iter_minus_direct", "three_way_votes")], row.names = FALSE)
cat("FI2 where the three-way cells came from:\n"); for (k in seq_len(nrow(R))) if (nzchar(R$via[k])) cat("  ", R$pair[k], "| from", R$from[k], "| third party:", R$via[k], "\n")
