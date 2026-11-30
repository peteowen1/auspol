# VOTE-TYPE PREFERENCE FLOWS (Pete, 30 Nov 2026 7:30pm: "does it adjust by vote type? ... shrinkage ... let the data
# decide"). Do postal / early / absent / provisional voters send preferences differently from the same seat's
# election-day voters, by a pattern that holds across seats? Tested on a COMPLETE count (2022 final by-booth pages by
# default; NIGHT_DIR= a 2026 snapshot to read tonight's partial counts).
#   Rscript scripts/night_side/what_swung/type_flow_test.R   ->  C:/night28/swung/typeflow/
# For each seat with a final pair: flow f = (pair-candidate a's 2CP share - a's first-preference share) / others' share,
# per vote type (election-day booths pooled as "ordinary"). d = f_type - f_ordinary. The offset for a type (and, shrunk
# toward it, for a type within a pair such as ALP|LNP) is the precision-weighted mean of d over the OTHER seats
# (leave one seat out). Score: each seat's type 2CP share predicted from its ordinary flow, with and without the offset;
# RMSE in 2CP points, weighted by the type's votes. Codes TF1-TF4.
options(auspol.root = normalizePath(".")); suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
dir <- Sys.getenv("NIGHT_DIR", "C:/night28/swung/vec2022-pages")
w <- night_web_read(dir); conv <- vec_web_booth_table(w$fp, w$tcp, places = fread("external/reference/vec/2026/voting-locations/places-2026.csv"))
FF <- as.data.table(conv$live); FF[is.na(votes), votes := 0]; FF[, cls := classify_party(party)]
TT <- as.data.table(conv$tcp); TT[is.na(votes), votes := 0]; TT[, cls := classify_party(party_raw)]
vt <- function(x) gsub("[^a-z]+", "_", tolower(x))
FF[, type := vt(booth_type)]; TT[, type := vt(vote_type)]
FF[, unit := ifelse(type == "ordinary", booth, type)]; TT[, unit := ifelse(type == "ordinary", booth, type)]
cat(sprintf("TF1 %s | first preferences %s | two-candidate %s | types in 2CP: %s\n", basename(dir), format(sum(FF$votes), big.mark = ","),
            format(sum(TT$votes), big.mark = ","), paste(TT[, list(v = sum(votes)), by = type][order(-v), sprintf("%s %s", type, format(v, big.mark = ","))], collapse = "; ")))
rows <- list()
for (s in unique(TT$district)) {
  t <- TT[district == s & votes > 0]; if (!nrow(t)) next
  pr <- t[, list(v = sum(votes)), by = cls][order(-v)]
  if (nrow(pr) != 2L || pr$cls[1] == pr$cls[2]) next
  ab <- sort(pr$cls); a <- ab[1]; b <- ab[2]
  # only units the 2CP actually covers, matched to the same units' first preferences (part-counted units scaled)
  tu <- t[, list(ta = sum(votes[cls == a]), tv = sum(votes)), by = list(unit, type)]
  fu <- FF[district == s & unit %in% tu$unit, list(fa = sum(votes[cls == a]), fb = sum(votes[cls == b]), fv = sum(votes)), by = "unit"]
  u <- merge(tu, fu, by = "unit"); u <- u[tv > 0 & fv > 0]; u[, rst := fv - fa - fb]; u <- u[rst > 0]
  g <- u[, list(tv = sum(tv), share = sum(ta) / sum(tv), fa = sum(fa) / sum(fv), rst = sum(rst) / sum(fv), n_rst = sum(rst)), by = type]
  g[, f := (share - fa) / rst]
  if (!"ordinary" %in% g$type) next
  o <- g[type == "ordinary"]
  for (k in which(g$type != "ordinary")) rows[[length(rows) + 1]] <- data.table(seat = s, pair = paste(a, b, sep = "|"), type = g$type[k],
    votes = g$tv[k], f_ord = o$f, f_type = g$f[k], d = g$f[k] - o$f, fa = g$fa[k], rst = g$rst[k], share = g$share[k], n_ord = o$n_rst, n_typ = g$n_rst[k])
}
D <- rbindlist(rows); D <- D[is.finite(d) & votes >= 100]
cat(sprintf("TF2 seat-type pairs: %d (%d seats) | by type: %s\n", nrow(D), uniqueN(D$seat), paste(D[, .N, by = type][, sprintf("%s %d", type, N)], collapse = ", ")))
# sampling variance of d: binomial on each side's others' votes
D[, se2 := 0.25 / n_typ + 0.25 / n_ord]
loo <- function(i, by_pair) {
  m <- D$type == D$type[i] & D$seat != D$seat[i]
  tau2 <- max(0, var(D$d[m]) - mean(D$se2[m]))            # real seat-to-seat spread of the offset
  wv <- 1 / (tau2 + D$se2[m]); mu_t <- sum(wv * D$d[m]) / sum(wv); v_t <- 1 / sum(wv)
  if (!by_pair) return(mu_t)
  mp <- m & D$pair == D$pair[i]
  if (!any(mp)) return(mu_t)
  wp <- 1 / (tau2 + D$se2[mp]); mu_p <- sum(wp * D$d[mp]) / sum(wp); v_p <- 1 / sum(wp)
  # the pair's own mean shrunk toward the type's mean by how much pairs differ (estimated: spread of pair means)
  pm <- D[m, list(mu = sum(d / (tau2 + se2)) / sum(1 / (tau2 + se2)), v = 1 / sum(1 / (tau2 + se2))), by = pair]
  t2p <- max(0, var(pm$mu) - mean(pm$v)); if (!is.finite(t2p)) t2p <- 0
  wgt <- t2p / (t2p + v_p); mu_t + wgt * (mu_p - mu_t)
}
D[, off_type := vapply(seq_len(.N), function(i) loo(i, FALSE), 0)]
D[, off_pair := vapply(seq_len(.N), function(i) loo(i, TRUE), 0)]
pred <- function(f) pmin(1, pmax(0, D$fa + f * D$rst))
D[, `:=`(e0 = 100 * (pred(f_ord) - share), e1 = 100 * (pred(f_ord + off_type) - share), e2 = 100 * (pred(f_ord + off_pair) - share))]
rm_ <- function(e, w) sqrt(sum(w * e^2) / sum(w))
res <- D[, list(seats = .N, votes = sum(votes), mean_offset = round(sum(votes * d) / sum(votes), 3),
                rmse_none = round(rm_(e0, votes), 2), rmse_type = round(rm_(e1, votes), 2), rmse_type_pair = round(rm_(e2, votes), 2)), by = type]
cat("TF3 RMSE of each type's two-candidate share, predicted from the seat's election-day flow (points, vote-weighted, lower is better)\n")
print(res[order(-votes)])
cat("TF4 mean offset by pair (flow to the first-named party, type minus election day):\n")
print(dcast(D[, list(off = round(sum(votes * d) / sum(votes), 3)), by = list(pair, type)], pair ~ type, value.var = "off")[])
dir.create("C:/night28/swung/typeflow", showWarnings = FALSE)
fwrite(D, file.path("C:/night28/swung/typeflow", paste0("type-flow-", basename(dir), ".csv")))

# SIMILAR SEATS (Pete, 30 Nov 7:40pm): is a seat's election-day flow better predicted from other seats with the same pair
# AND the same region or seat type (shrunk toward the pair's mean by how much those groups differ) than from the pair alone?
sw <- fread("C:/night28/swung/what-swung-booths-vic2026.csv")[, list(region = region[1], seat_type = seat_type[1]), by = district]
S <- unique(D[, list(seat, pair, f_ord, n_ord)]); S <- merge(S, sw, by.x = "seat", by.y = "district", all.x = TRUE)
S[, se2 := 0.25 / n_ord]
pred_grp <- function(i, col) {
  m <- S$pair == S$pair[i] & S$seat != S$seat[i]; if (!any(m)) return(NA_real_)
  tau2 <- max(0, var(S$f_ord[m]) - mean(S$se2[m])); if (!is.finite(tau2)) tau2 <- 0
  w <- 1 / (tau2 + S$se2[m]); mu <- sum(w * S$f_ord[m]) / sum(w)
  if (is.null(col)) return(mu)
  mg <- m & S[[col]] == S[[col]][i]; if (!any(mg)) return(mu)
  wg <- 1 / (tau2 + S$se2[mg]); mu_g <- sum(wg * S$f_ord[mg]) / sum(wg); v_g <- 1 / sum(wg)
  gm <- S[m, list(mu = sum(f_ord / (tau2 + se2)) / sum(1 / (tau2 + se2)), v = 1 / sum(1 / (tau2 + se2))), by = c(col)]
  t2g <- max(0, var(gm$mu) - mean(gm$v)); if (!is.finite(t2g)) t2g <- 0
  mu + t2g / (t2g + v_g) * (mu_g - mu)
}
for (col in list(NULL, "region", "seat_type")) S[, paste0("p_", if (is.null(col)) "pair" else col) := vapply(seq_len(.N), function(i) pred_grp(i, col), 0)]
cat("TF5 each seat's election-day flow predicted from OTHER seats (flow points x100, RMSE, lower is better):",
    paste(sprintf("%s %.2f", c("pair only", "pair + region", "pair + seat type"),
                  sapply(c("p_pair", "p_region", "p_seat_type"), function(k) 100 * sqrt(mean((S[[k]] - S$f_ord)^2, na.rm = TRUE)))), collapse = "; "), "| seats", nrow(S), "\n")
