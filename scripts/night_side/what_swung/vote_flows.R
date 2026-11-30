# WHERE THE 2022 VOTE WENT (Pete, 30 Nov 2026, after Earth Elects' chart): an ecological estimate of party-to-party
# flows from 2022 to 2026, from units that exist in both elections, assuming the same people vote at the same unit
# (with churn absorbed into the fit).
#   Rscript scripts/night_side/what_swung/vote_flows.R   ->  C:/night28/swung/flows/vote-flows-vic2026.{csv,json}
#
# Units: every election-day booth whose name matches within its district in 2022 and 2026, plus each district's early
#   and postal votes as one unit each. Categories: ALP, LNP, GRN, ONP, VSOC (Victorian Socialists, by party name), OTH
#   (every other candidate, independents included).
# Fit: one transition table B (rows = 2022 party, columns = 2026 party, each row non-negative and summing to 1),
#   minimising sum over units of votes26 * ||share26 - share22 %*% B||^2 (quadprog). Three versions, averaged:
#   statewide; by upper-house region (8 fits); by seat type (inner / outer / regional, from the swing file). A
#   subgroup's B is weighted by its share of the 2022 vote in each row.
# Totals: flows = 2022 statewide share x B, then raked (iterative proportional fitting) to the real 2022 and 2026
#   statewide shares, so the two ends of the chart are the actual results.
# Uncertainty: 200 resamples of districts (all of a district's units together), statewide version, 90% range.
# Codes VF1-VF6.
options(auspol.root = normalizePath(".")); suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
# LIB and NAT split (Pete, 30 Nov 5:45pm, after AussiesElect's revised chart): the Coalition class by party name
# FLOW_SPLIT=1 splits it; unset keeps one Coalition (LNP). Pete wants both to compare. The split is less reliable: where
# the Nationals stood in one election and the Liberals in the other, the fit reads a candidacy change as voters switching.
SPLIT <- identical(Sys.getenv("FLOW_SPLIT"), "1")
CAT <- if (SPLIT) c("ALP", "LIB", "NAT", "GRN", "ONP", "VSOC", "OTH") else c("ALP", "LNP", "GRN", "ONP", "VSOC", "OTH")
cat_of <- function(party, kls) ifelse(grepl("socialist", party, ignore.case = TRUE), "VSOC",
                               ifelse(kls == "LNP", if (SPLIT) ifelse(grepl("national", party, ignore.case = TRUE), "NAT", "LIB") else "LNP",
                               ifelse(kls %in% c("ALP", "GRN", "ONP"), kls, "OTH")))
SUF <- if (SPLIT) "-split" else ""
cat("VF0 categories:", paste(CAT, collapse = ", "), "\n")
read_year <- function(dir) {
  w <- night_web_read(dir); conv <- vec_web_booth_table(w$fp, w$tcp, places = fread("external/reference/vec/2026/voting-locations/places-2026.csv"))
  L <- as.data.table(conv$live); L[is.na(votes), votes := 0L]; L[, kls := classify_party(party)]; L[, cat := cat_of(party, kls)]
  L[, unit := ifelse(booth_type == "ordinary", booth, booth_type)]
  L[, key := paste(tolower(gsub("[^A-Za-z0-9]", "", district)), tolower(gsub("[^A-Za-z0-9]", "", unit)), sep = "|")]
  L
}
a <- read_year(night_web_latest("C:/night28/web")); b <- read_year("C:/night28/swung/vec2022-pages")
snap <- basename(night_web_latest("C:/night28/web"))
tot26 <- a[, list(v = sum(votes)), by = cat]; tot22 <- b[, list(v = sum(votes)), by = cat]
sh <- function(t) { x <- setNames(t$v, t$cat)[CAT]; x[is.na(x)] <- 0; x / sum(x) }
S26 <- sh(tot26); S22 <- sh(tot22)
cat(sprintf("VF1 2026 %s: %s formal | 2022: %s formal\n", snap, format(sum(a$votes), big.mark = ","), format(sum(b$votes), big.mark = ",")))
cat("VF1 statewide shares 2022:", paste(CAT, round(100 * S22, 1), collapse = "  "), "\n    2026:", paste(CAT, round(100 * S26, 1), collapse = "  "), "\n")
wide <- function(L) dcast(L[unit_type %in% c("ordinary", "early", "postal"), list(v = sum(votes)), by = list(key, district, unit_type, cat)],
                          key + district + unit_type ~ cat, value.var = "v", fill = 0)
a[, unit_type := booth_type]; b[, unit_type := booth_type]
A <- wide(a); B <- wide(b)
for (k in CAT) { if (!k %in% names(A)) A[, (k) := 0]; if (!k %in% names(B)) B[, (k) := 0] }
U <- merge(A, B, by = c("key", "district", "unit_type"), suffixes = c("_26", "_22"))
U[, n26 := rowSums(.SD), .SDcols = paste0(CAT, "_26")]; U[, n22 := rowSums(.SD), .SDcols = paste0(CAT, "_22")]
U <- U[n26 >= 50 & n22 >= 50]
if (SPLIT && !identical(Sys.getenv("FLOW_SPLIT_KEEP_CHANGED"), "1")) {   # drop seats whose Liberal/Nationals line-up changed
  lu <- function(L) L[cat %in% c("LIB", "NAT"), list(who = paste(sort(unique(cat)), collapse = "+")), by = district]
  m <- merge(lu(b), lu(a), by = "district", suffixes = c("22", "26"), all = TRUE)
  chg <- m[is.na(who22) | is.na(who26) | who22 != who26, district]
  U <- U[!district %in% chg]
  cat(sprintf("VF2 split: dropped %d district(s) whose Liberal/Nationals line-up changed: %s\n", length(chg), paste(chg, collapse = ", ")))
}
cat(sprintf("VF2 units in both years: %d (%s), %s of the 2026 votes counted\n", nrow(U), paste(U[, .N, by = unit_type][, sprintf("%s %d", unit_type, N)], collapse = ", "),
            sprintf("%.0f%%", 100 * sum(U$n26) / sum(a$votes))))
# region and seat type per district
sw <- fread("C:/night28/swung/what-swung-booths-vic2026.csv")[, list(region = region[1], seat_type = seat_type[1]), by = district]
U <- merge(U, sw, by = "district", all.x = TRUE)
cat(sprintf("VF2 districts without a region: %d\n", sum(is.na(U$region))))
X <- function(d) as.matrix(d[, paste0(CAT, "_22"), with = FALSE]) / d$n22
Y <- function(d) as.matrix(d[, paste0(CAT, "_26"), with = FALSE]) / d$n26
fitB <- function(d) {
  x <- X(d); y <- Y(d); w <- d$n26; J <- ncol(x); K <- ncol(y)
  XtWX <- crossprod(x * w, x) + diag(1e-6, J); XtWY <- crossprod(x * w, y)
  D <- kronecker(diag(K), XtWX); dv <- as.vector(XtWY)                       # b = vec(B), column k = B[, k]
  Aeq <- matrix(0, J, J * K); for (j in 1:J) Aeq[j, j + J * (0:(K - 1))] <- 1  # each row of B sums to 1
  Amat <- cbind(t(Aeq), diag(J * K)); bv <- c(rep(1, J), rep(0, J * K))
  s <- quadprog::solve.QP(D, dv, Amat, bv, meq = J)
  Bm <- matrix(pmax(s$solution, 0), J, K, dimnames = list(CAT, CAT)); Bm / rowSums(Bm)
}
grouped <- function(col) {   # a B per group, combined row by row with weights = the group's 2022 votes for that party
  gs <- split(U, by = col); num <- matrix(0, length(CAT), length(CAT)); den <- rep(0, length(CAT))
  for (g in gs) { if (nrow(g) < 30) next; Bg <- fitB(g); wv <- colSums(as.matrix(g[, paste0(CAT, "_22"), with = FALSE])); num <- num + Bg * wv; den <- den + wv }
  r <- num / den; dimnames(r) <- list(CAT, CAT)
  bad <- !is.finite(rowSums(r)); if (any(bad)) r[bad, ] <- fitB(if (exists("d", inherits = FALSE)) d else U)[bad, ]   # a party with no 2022 votes in any group: the statewide row
  r
}
B1 <- fitB(U); B2 <- grouped("region"); B3 <- grouped("seat_type")
# WEIGHTS FROM HELD-OUT FIT (Pete, 30 Nov 5:45pm, after AussiesElect's "weighted by how well each predicted centres it
# hadn't seen"): 5 folds of districts; each version is fitted without a fold and predicts that fold's 2026 shares from
# its 2022 shares; weight = 1 / (vote-weighted squared error), normalised. Same weights in the resamples below.
set.seed(1130); dsf <- unique(U$district); fold <- setNames(sample(rep(1:5, length.out = length(dsf))), dsf)
cv_err <- function(kind) {
  e <- 0
  for (k in 1:5) {
    tr <- U[fold[district] != k]; te <- U[fold[district] == k]
    Bs <- fitB(tr)
    pred <- if (kind == "statewide") X(te) %*% Bs else {
      out <- matrix(0, nrow(te), length(CAT)); g <- te[[kind]]
      for (gv in unique(g)) { trg <- tr[tr[[kind]] == gv]; Bg <- if (nrow(trg) >= 30) fitB(trg) else Bs
        bad <- !is.finite(rowSums(Bg)); if (any(bad)) Bg[bad, ] <- Bs[bad, ]
        out[g == gv, ] <- X(te[g == gv]) %*% Bg }
      out }
    e <- e + sum(te$n26 * rowSums((Y(te) - pred)^2))
  }
  e
}
ce <- c(statewide = cv_err("statewide"), region = cv_err("region"), seat_type = cv_err("seat_type"))
wts <- (1 / ce) / sum(1 / ce)
cat("VF6 held-out error (vote-weighted squared share error, lower is better):", paste(names(ce), signif(ce, 4), collapse = "; "),
    "\n    weights:", paste(names(wts), round(wts, 3), collapse = "; "), "\n")
Bavg <- wts[["statewide"]] * B1 + wts[["region"]] * B2 + wts[["seat_type"]] * B3
rake <- function(Bm) {   # flows as shares of the 2022 vote, raked so row sums = S22 and column sums = S26
  F <- S22 * Bm
  for (it in 1:500) { F <- F * (S26 / pmax(colSums(F), 1e-12))[col(F)]; F <- F * (S22 / pmax(rowSums(F), 1e-12)) }
  F
}
F <- rake(Bavg)
# bootstrap: districts resampled, statewide B, raked
set.seed(20261130); ds <- unique(U$district); bs <- vector("list", 200)
grouped_d <- function(d, col) {
  gs <- split(d, by = col); num <- matrix(0, length(CAT), length(CAT)); den <- rep(0, length(CAT))
  for (g in gs) { if (nrow(g) < 30) next; Bg <- fitB(g); wv <- colSums(as.matrix(g[, paste0(CAT, "_22"), with = FALSE])); num <- num + Bg * wv; den <- den + wv }
  r <- num / den; dimnames(r) <- list(CAT, CAT)
  bad <- !is.finite(rowSums(r)); if (any(bad)) r[bad, ] <- fitB(if (exists("d", inherits = FALSE)) d else U)[bad, ]   # a party with no 2022 votes in any group: the statewide row
  r
}
# the same three-fit average as the central estimate, on each resample (review 30 Nov: a statewide-only bootstrap gave
# ranges that missed the averaged figure)
for (r in 1:200) { pick <- sample(ds, length(ds), replace = TRUE); d <- rbindlist(lapply(pick, function(z) U[district == z]))
  bs[[r]] <- rake(wts[["statewide"]] * fitB(d) + wts[["region"]] * grouped_d(d, "region") + wts[["seat_type"]] * grouped_d(d, "seat_type")) }
arr <- simplify2array(bs)
lo <- apply(arr, 1:2, quantile, 0.05); hi <- apply(arr, 1:2, quantile, 0.95)
out <- CJ(from = CAT, to = CAT, sorted = FALSE)
out[, `:=`(flow = 100 * F[cbind(from, to)], lo = 100 * lo[cbind(from, to)], hi = 100 * hi[cbind(from, to)],
           keep_statewide = B1[cbind(from, to)], keep_region = B2[cbind(from, to)], keep_seattype = B3[cbind(from, to)])]
out[, share_of_from := flow / sum(flow), by = from]
dir.create("C:/night28/swung/flows", showWarnings = FALSE)
fwrite(out, paste0("C:/night28/swung/flows/vote-flows-vic2026", SUF, ".csv"))
mv <- sapply(bs, function(m) 100 - 100 * sum(diag(m)))
jsonlite::write_json(list(snapshot = snap, units = nrow(U), weights = as.list(round(wts, 4)), moved = round(100 - 100 * sum(diag(F)), 2),
                          moved_lo = round(unname(quantile(mv, 0.05)), 2), moved_hi = round(unname(quantile(mv, 0.95)), 2), share22 = as.list(round(100 * S22, 2)), share26 = as.list(round(100 * S26, 2)),
                          flows = out), paste0("C:/night28/swung/flows/vote-flows-vic2026", SUF, ".json"), auto_unbox = TRUE, digits = 4)
changed <- 100 - sum(diag(F)) * 100
cat(sprintf("VF3 changed party: %.1f%% of 2022 votes (90%% range %.1f to %.1f)\n", changed,
            quantile(sapply(bs, function(m) 100 - 100 * sum(diag(m))), 0.05), quantile(sapply(bs, function(m) 100 - 100 * sum(diag(m))), 0.95)))
cat("VF4 rows = 2022 party, flows as % of the whole 2022 vote (90% range), largest first\n")
print(out[flow >= 0.5][order(-flow), list(from, to, flow = round(flow, 1), range = sprintf("%.1f-%.1f", lo, hi), pct_of_party = round(100 * share_of_from))], nrows = 40)
cat("VF5 kept (share of own 2022 vote) by model: statewide / by region / by seat type\n")
print(data.table(party = CAT, statewide = round(100 * diag(B1)), region = round(100 * diag(B2)), seat_type = round(100 * diag(B3)), raked_avg = round(100 * diag(F) / S22)))
