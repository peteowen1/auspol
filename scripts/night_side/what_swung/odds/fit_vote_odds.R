# Vote odds by personal characteristics, Victoria 2026, from AREA data.
#
# Ecological inference with a LINEAR additive probability model, which aggregates exactly:
#   P(person votes k | x) = b_k + sum_j g_kj x_j      (x_j are 0/1 indicators)
#   booth share_k        = b_k + sum_j g_kj * (share of catchment adults with j)
# Fit: vote-weighted least squares of booth first-preference shares on catchment Census
# profile shares, five classes jointly, sum_k b_k = 1 and sum_k g_kj = 0 (quadprog),
# ridge penalty on standardised g chosen by 5-fold leave-districts-out CV.
#
# Run: powershell.exe -Command 'Rscript "C:/dev/auspol/scripts/night_side/what_swung/odds/fit_vote_odds.R"'
# Writes only under C:/night28/swung/odds/.

suppressPackageStartupMessages({
  library(data.table); library(sf); library(quadprog); library(jsonlite)
})
sf_use_s2(FALSE)
SCRIPT_DIR <- "C:/dev/auspol/scripts/night_side/what_swung/odds"
OUT <- "C:/night28/swung/odds"
CEN <- file.path(OUT, "census", "2021 Census GCP Statistical Area 1 for VIC")
source(file.path(SCRIPT_DIR, "anchors.R"))   # anchors + profiles, fixed before fitting

PARTIES <- c("ALP", "LNP", "GRN", "ONP", "OTHER")
MIN_VOTES <- 300; MIN_ADULTS <- 500
set.seed(20261130)

# ---------------------------------------------------------------- Census profile per SA1
rd <- function(tab, cols) {
  f <- file.path(CEN, sprintf("2021Census_%s_VIC_SA1.csv", tab))
  hdr <- names(fread(f, nrows = 0))
  miss <- setdiff(cols, hdr)
  if (length(miss)) stop(tab, " missing columns: ", paste(miss, collapse = ", "))
  fread(f, select = c("SA1_CODE_2021", cols), colClasses = list(character = "SA1_CODE_2021"))
}
kid_P <- c(paste0("Age_yr_", c("0_4", "5_9", "10_14", "15", "16", "17"), "_P"))
kid_F <- sub("_P$", "_F", kid_P)
c18_34 <- paste0("Age_yr_", c("18", "19", "20_24", "25_29", "30_34"), "_P")
c35_54 <- paste0("Age_yr_", c("35_39", "40_44", "45_49", "50_54"), "_P")
c55_74 <- paste0("Age_yr_", c("55_59", "60_64", "65_69", "70_74"), "_P")
c75p   <- paste0("Age_yr_", c("75_79", "80_84", "85_89", "90_94", "95_99", "100_yr_over"), "_P")
g4a <- rd("G04A", c(kid_P, kid_F, c18_34, c35_54))
g4b <- rd("G04B", c(c55_74, c75p, "Tot_P", "Tot_F"))
g4 <- merge(g4a, g4b, by = "SA1_CODE_2021")
cen <- g4[, .(SA1 = SA1_CODE_2021,
              adults = Tot_P - rowSums(.SD[, kid_P, with = FALSE]),
              p15 = Tot_P - Age_yr_0_4_P - Age_yr_5_9_P - Age_yr_10_14_P,
              n18_34 = rowSums(.SD[, c18_34, with = FALSE]),
              n35_54 = rowSums(.SD[, c35_54, with = FALSE]),
              n55_74 = rowSums(.SD[, c55_74, with = FALSE]),
              n75p = rowSums(.SD[, c75p, with = FALSE]),
              nfemale = Tot_F - rowSums(.SD[, kid_F, with = FALSE]))]
rm(g4, g4a, g4b)

# Born overseas, persons 15+ (G09 age bands start at 15-24); not-stated birthplace removed
# pro rata from the 15+ total.
ab <- c("15_24", "25_44", "45_54", "55_64", "65_74", "75_84", "85ov")
g9f <- rd("G09F", paste0("P_Australia_", ab))
g9h <- rd("G09H", c(paste0("P_Tot_", ab), "P_COB_NS_Tot", "P_Tot_Tot"))
g9 <- merge(g9f, g9h, by = "SA1_CODE_2021")
g9[, tot15 := rowSums(.SD), .SDcols = paste0("P_Tot_", ab)]
g9[, aus15 := rowSums(.SD), .SDcols = paste0("P_Australia_", ab)]
g9[, ns15 := fifelse(P_Tot_Tot > 0, P_COB_NS_Tot * tot15 / P_Tot_Tot, 0)]
g9 <- g9[, .(SA1 = SA1_CODE_2021, cob_base = tot15 - ns15, n_overseas = pmax(tot15 - aus15 - ns15, 0))]

# Degree: postgrad + grad dip/cert + bachelor, over ALL persons 15+ (G49's own total counts
# only people with a non-school qualification, so it is not the right base).
g49 <- rd("G49B", c("P_PGrad_Deg_Total", "P_GradDip_and_GradCert_Total", "P_BachDeg_Total", "P_Tot_Total"))
g49 <- g49[, .(SA1 = SA1_CODE_2021, n_degree = P_PGrad_Deg_Total + P_GradDip_and_GradCert_Total + P_BachDeg_Total,
               g49_tot = P_Tot_Total)]
# Income $1,500+/week, persons 15+ who stated an income.
g17 <- rd("G17C", c("P_1500_1749_Tot", "P_1750_1999_Tot", "P_2000_2999_Tot", "P_3000_3499_Tot",
                    "P_3500_more_Tot", "P_PI_NS_ns_Tot", "P_Tot_Tot"))
g17 <- g17[, .(SA1 = SA1_CODE_2021,
               n_inc = P_1500_1749_Tot + P_1750_1999_Tot + P_2000_2999_Tot + P_3000_3499_Tot + P_3500_more_Tot,
               inc_base = P_Tot_Tot - P_PI_NS_ns_Tot)]
# Renting: HOUSEHOLDS (occupied private dwellings) renting, over households with tenure stated.
g37 <- rd("G37", c("R_Tot_Total", "Ten_type_NS_Total", "Total_Total"))
g37 <- g37[, .(SA1 = SA1_CODE_2021, n_rent = R_Tot_Total, rent_base = Total_Total - Ten_type_NS_Total)]
# Trades/labourers: employed persons 15+ in those occupations, over ADULTS (not over the
# employed: the linear model needs the share of the whole voting population with x = 1).
g60 <- rd("G60B", c("P_Tot_TechnicTrades_W", "P_Tot_Labourers", "P_Tot_Occu_ID_NS", "P_Tot_Tot"))
g60 <- g60[, .(SA1 = SA1_CODE_2021, n_trades = P_Tot_TechnicTrades_W + P_Tot_Labourers,
               n_employed = P_Tot_Tot)]
# Language other than English at home (all ages; G01 has no adult split).
g01 <- rd("G01", c("Lang_used_home_Eng_only_P", "Lang_used_home_Oth_Lang_P"))
g01 <- g01[, .(SA1 = SA1_CODE_2021, n_lang = Lang_used_home_Oth_Lang_P,
               lang_base = Lang_used_home_Eng_only_P + Lang_used_home_Oth_Lang_P)]
for (t in list(g9, g49, g17, g37, g60, g01)) cen <- merge(cen, t, by = "SA1", all.x = TRUE)
num <- setdiff(names(cen), "SA1")
for (cc in num) set(cen, which(is.na(cen[[cc]])), cc, 0)
cat(sprintf("Census SA1s: %d | adults 18+: %s | persons 15+: %s\n", nrow(cen),
            format(sum(cen$adults), big.mark = ","), format(sum(cen$p15), big.mark = ",")))
cat(sprintf("G49 own total / persons 15+ = %.3f (confirms G49 total is not all 15+)\n",
            sum(cen$g49_tot) / sum(cen$p15)))
stopifnot(sum(cen$adults) > 4e6, sum(cen$adults) < 6e6)

# Characteristic definitions: numerator, base. The SHARE used is sum(num)/sum(base) over a catchment.
CHARS <- data.table(
  key_ = c("a18_34", "a55_74", "a75p", "female", "overseas", "degree", "renter", "trades", "inc1500", "lang_other"),
  label = c("Aged 18-34", "Aged 55-74", "Aged 75+", "Female", "Born overseas", "Bachelor degree or higher",
            "Renting", "Works in trades or as a labourer", "Personal income $1,500+/week",
            "Speaks a language other than English at home"),
  num = c("n18_34", "n55_74", "n75p", "nfemale", "n_overseas", "n_degree", "n_rent", "n_trades", "n_inc", "n_lang"),
  base = c("adults", "adults", "adults", "adults", "cob_base", "p15", "rent_base", "adults", "inc_base", "lang_base"),
  base_note = c("Share of adults 18+ (G04 single years). Reference band is 35-54.",
                "Share of adults 18+ (G04). Reference band is 35-54.",
                "Share of adults 18+ (G04). Reference band is 35-54.",
                "Share of adults 18+ who are female (G04).",
                "Share of persons 15+ born overseas, birthplace not stated removed pro rata (G09; G09 has no 18+ split).",
                "Postgraduate, graduate diploma/certificate or bachelor, over all persons 15+ (G49 numerator, G04 base).",
                "HOUSEHOLDS renting (any landlord) over occupied private dwellings with tenure stated (G37). A household measure applied to persons.",
                "Employed persons 15+ who are technicians & trades workers or labourers, over ADULTS 18+ (G60). Deviates from 'of employed' on purpose: the linear model needs the share of all voters with x=1. So the effect is 'is a trades worker/labourer' vs everyone else, including retirees.",
                "Persons 15+ with personal income $1,500+/week (top five bands), over persons 15+ who stated income (G17).",
                "Persons (all ages) who speak a language other than English at home, over those stating (G01; no adult split). Extra characteristic, about the person."))
J <- nrow(CHARS); KEYS <- CHARS$key_

# ---------------------------------------------------------------- Geography
sa1 <- st_read(file.path(OUT, "shp", "SA1_2021_AUST_GDA2020.shp"), quiet = TRUE,
               query = "SELECT SA1_CODE21, STE_CODE21 FROM SA1_2021_AUST_GDA2020 WHERE STE_CODE21 = '2'")
sa1 <- sa1[!st_is_empty(sa1), ]
sa1 <- st_transform(sa1, 7855)
cent <- st_point_on_surface(st_geometry(sa1))
sed <- st_read(file.path(OUT, "shp", "sed", "SED_2022_AUST_GDA2020.shp"), quiet = TRUE,
               query = "SELECT SED_NAME22, STE_CODE21 FROM SED_2022_AUST_GDA2020 WHERE STE_CODE21 = '2'")
sed <- sed[!st_is_empty(sed), ]
sed <- st_transform(sed, 7855)
sed$dname <- sub(" \\([^)]*\\)$", "", sed$SED_NAME22)
cat(sprintf("SA1 polygons (VIC, non-empty): %d | SEDs with geometry: %d\n", nrow(sa1), nrow(sed)))
w_in <- st_within(cent, sed)
sed_idx <- vapply(w_in, function(v) if (length(v)) v[1] else NA_integer_, integer(1))
n_outside <- sum(is.na(sed_idx))
if (n_outside) sed_idx[is.na(sed_idx)] <- st_nearest_feature(cent[is.na(sed_idx)], sed)
cat(sprintf("SA1 centroids in no SED polygon (assigned to nearest SED): %d\n", n_outside))
sa1_dt <- data.table(SA1 = sa1$SA1_CODE21, dname = sed$dname[sed_idx])
rm(w_in)

# ---------------------------------------------------------------- Votes per ordinary booth
raw <- fread("C:/night28/swung/booth-raw-vic2026.csv")
raw[, cls := fifelse(kls %in% c("ALP", "LNP", "GRN", "ONP"), kls, "OTHER")]
cat("Statewide classes all vote types:\n"); print(raw[, .(votes = sum(votes)), by = cls][, share := round(100 * votes / sum(votes), 2)][])
state_all <- raw[, .(v = sum(votes)), by = cls]
state_all <- setNames(state_all$v / sum(state_all$v), state_all$cls)[PARTIES]
ordv <- dcast(raw[booth_type == "ordinary", .(v = sum(votes)), by = .(district, booth, cls)],
              district + booth ~ cls, value.var = "v", fill = 0)
for (p in setdiff(PARTIES, names(ordv))) ordv[, (p) := 0]
ordv[, total := rowSums(.SD), .SDcols = PARTIES]
# Did each major class stand everywhere?
stood <- raw[, .(n = uniqueN(district)), by = cls]
cat("Districts each class stood in:\n"); print(stood)
bth <- fread("C:/night28/swung/what-swung-booths-vic2026.csv")[booth_type == "ordinary"]
chk <- merge(ordv[, .(district, booth, total)], bth[, .(district, booth, votes_2026)], by = c("district", "booth"))
cat(sprintf("Ordinary booths: raw %d, coords file %d, joined %d, vote totals mismatched: %d\n",
            nrow(ordv), nrow(bth), nrow(chk), chk[total != votes_2026, .N]))
stopifnot(setequal(unique(bth$district), sed$dname))
ordv <- merge(ordv, bth[, .(district, booth, lat, lon)], by = c("district", "booth"))
stopifnot(!anyNA(ordv$lat))
n_small <- ordv[total < MIN_VOTES, .N]
ordv <- ordv[total >= MIN_VOTES]
cat(sprintf("Booths dropped before assignment (< %d votes): %d; kept %d\n", MIN_VOTES, n_small, nrow(ordv)))
ordv[, bid := .I]

# ---------------------------------------------------------------- Catchments
bpts <- st_transform(st_as_sf(ordv[, .(bid, district, lon, lat)], coords = c("lon", "lat"), crs = 4326), 7855)
sa1_dt[, bid := NA_integer_]
for (dn in unique(sa1_dt$dname)) {
  rows_sa1 <- which(sa1_dt$dname == dn)
  rows_b <- which(bpts$district == dn)
  if (!length(rows_b)) { cat("No ordinary booth kept in district: ", dn, "\n"); next }
  nn <- st_nearest_feature(cent[rows_sa1], bpts[rows_b, ])
  set(sa1_dt, rows_sa1, "bid", bpts$bid[rows_b][nn])
}
sa1_dt <- merge(sa1_dt, cen, by = "SA1", all.x = TRUE)
cat(sprintf("SA1 polygons without Census row: %d; Census SA1s without polygon: %d\n",
            sa1_dt[is.na(adults), .N], length(setdiff(cen$SA1, sa1_dt$SA1))))
for (cc in num) set(sa1_dt, which(is.na(sa1_dt[[cc]])), cc, 0)
statewide_counts <- sa1_dt[, lapply(.SD, sum), .SDcols = num]

prof <- sa1_dt[!is.na(bid), c(list(n_sa1 = .N), lapply(.SD, sum)), by = bid, .SDcols = num]
prof <- merge(prof, ordv, by = "bid")
n_small_catch <- prof[adults < MIN_ADULTS, .N]
prof <- prof[adults >= MIN_ADULTS]
make_X <- function(d) {
  X <- sapply(seq_len(J), function(j) d[[CHARS$num[j]]] / d[[CHARS$base[j]]])
  if (is.null(dim(X))) X <- matrix(X, nrow = 1)
  colnames(X) <- KEYS; X
}
X <- make_X(prof)
ok <- is.finite(rowSums(X))
prof <- prof[ok]; X <- X[ok, , drop = FALSE]
Y <- as.matrix(prof[, PARTIES, with = FALSE]) / prof$total
stopifnot(max(abs(rowSums(Y) - 1)) < 1e-9)
W <- prof$total
cat(sprintf("Catchments dropped (< %d adults): %d; non-finite profile: %d\n", MIN_ADULTS, n_small_catch, sum(!ok)))
cov_txt <- sprintf("Covered: %d booths in %d districts, %s adults (%.1f%% of %s), %d SA1s assigned to kept booths (of %d), %s ordinary votes",
                   nrow(prof), uniqueN(prof$district), format(sum(prof$adults), big.mark = ","),
                   100 * sum(prof$adults) / sum(cen$adults), format(sum(cen$adults), big.mark = ","),
                   sum(prof$n_sa1), nrow(sa1_dt), format(sum(W), big.mark = ","))
cat(cov_txt, "\n")
cat("Catchment profile shares (vote-weighted mean, min, max):\n")
print(round(rbind(mean = colSums(X * W) / sum(W), min = apply(X, 2, min), max = apply(X, 2, max)), 3))

# ---------------------------------------------------------------- Fitting
# Closed form: centred, standardised Z, unpenalised intercept, ridge lambda on standardised g.
fit_closed <- function(X, Y, w, lambda) {
  w <- w / sum(w)
  m <- colSums(X * w); s <- sqrt(colSums(sweep(X, 2, m)^2 * w)); s[s == 0] <- 1
  Z <- sweep(sweep(X, 2, m), 2, s, "/")
  A <- crossprod(Z, Z * w) + diag(lambda, ncol(Z))
  yb <- colSums(Y * w)
  Bz <- solve(A, crossprod(Z, sweep(Y, 2, yb) * w))
  G <- Bz / s
  b <- yb - colSums(G * m)
  list(b = b, G = G)   # G: J x K
}
# quadprog: same objective, sum constraints imposed explicitly.
fit_qp <- function(X, Y, w, lambda) {
  w <- w / sum(w); K <- ncol(Y); Jn <- ncol(X)
  m <- colSums(X * w); s <- sqrt(colSums(sweep(X, 2, m)^2 * w)); s[s == 0] <- 1
  Z <- sweep(sweep(X, 2, m), 2, s, "/")
  blk <- matrix(0, Jn + 1, Jn + 1); blk[1, 1] <- 1
  blk[-1, -1] <- crossprod(Z, Z * w) + diag(lambda, Jn)
  D <- kronecker(diag(K), blk)
  dv <- unlist(lapply(seq_len(K), function(k) c(sum(w * Y[, k]), crossprod(Z, w * Y[, k]))))
  # constraints: sum_k a_k = 1; sum_k beta_kj = 0
  Am <- matrix(0, K * (Jn + 1), Jn + 1)
  for (k in seq_len(K)) for (r in 0:Jn) Am[(k - 1) * (Jn + 1) + r + 1, r + 1] <- 1
  sol <- solve.QP(D, dv, Am, c(1, rep(0, Jn)), meq = Jn + 1)$solution
  th <- matrix(sol, Jn + 1, K)
  G <- th[-1, , drop = FALSE] / s
  b <- th[1, ] - colSums(G * m)
  dimnames(G) <- list(colnames(X), colnames(Y)); names(b) <- colnames(Y)
  list(b = b, G = G)
}
predict_fit <- function(f, X) sweep(X %*% f$G, 2, f$b, "+")

# Equivalence check at two lambdas.
for (lam in c(0, 0.1)) {
  f1 <- fit_closed(X, Y, W, lam); f2 <- fit_qp(X, Y, W, lam)
  d <- max(abs(f1$G - f2$G), abs(f1$b - f2$b))
  cat(sprintf("quadprog vs closed form, lambda %.2f: max |diff| = %.2e; sum b = %.6f; max |sum_k g| = %.2e\n",
              lam, d, sum(f2$b), max(abs(rowSums(f2$G)))))
  stopifnot(d < 1e-6)
}

# ---------------------------------------------------------------- CV: 5 folds of districts
dists <- sort(unique(prof$district))
fold_of <- setNames(sample(rep(1:5, length.out = length(dists))), dists)
fold <- fold_of[prof$district]
LAMBDAS <- c(0, 10^seq(-4, 1, by = 0.25))
wrmse <- function(P, Y, w) sqrt(colSums((P - Y)^2 * w) / sum(w)) * 100
# seat-level aggregates of each booth set
agg_district <- function(idx) {
  d <- prof[idx, c(list(total = sum(total)), lapply(.SD, sum)), by = district, .SDcols = c(num, PARTIES)]
  list(X = make_X(d), Y = as.matrix(d[, PARTIES, with = FALSE]) / d$total, w = d$total)
}
cv_pred <- array(NA_real_, c(nrow(prof), length(PARTIES), length(LAMBDAS)))
cv_seat <- array(NA_real_, c(nrow(prof), length(PARTIES), length(LAMBDAS)))
P_state <- matrix(NA_real_, nrow(prof), length(PARTIES))
for (fo in 1:5) {
  tr <- which(fold != fo); te <- which(fold == fo)
  sd_ <- agg_district(tr)
  for (li in seq_along(LAMBDAS)) {
    cv_pred[te, , li] <- predict_fit(fit_closed(X[tr, ], Y[tr, ], W[tr], LAMBDAS[li]), X[te, , drop = FALSE])
    cv_seat[te, , li] <- predict_fit(fit_closed(sd_$X, sd_$Y, sd_$w, LAMBDAS[li]), X[te, , drop = FALSE])
  }
  P_state[te, ] <- matrix(colSums(Y[tr, ] * W[tr]) / sum(W[tr]), length(te), length(PARTIES), byrow = TRUE)
}
cv_tab <- rbindlist(lapply(seq_along(LAMBDAS), function(li) {
  r <- wrmse(cv_pred[, , li], Y, W); rs <- wrmse(cv_seat[, , li], Y, W)
  data.table(lambda = LAMBDAS[li], mean_rmse = mean(r), seat_mean_rmse = mean(rs),
             t(setNames(r, paste0("rmse_", PARTIES))))
}))
cat("CV by lambda (held-out booth RMSE, points, vote-weighted; lower is better):\n")
print(cv_tab[, lapply(.SD, round, 3)])
best <- which.min(cv_tab$mean_rmse); LAMBDA <- LAMBDAS[best]
best_seat <- which.min(cv_tab$seat_mean_rmse)
# own-district mean baseline (uses the held-out district's own result)
dm <- prof[, lapply(.SD, sum), by = district, .SDcols = c(PARTIES, "total")]
P_dist <- as.matrix(dm[match(prof$district, dm$district), PARTIES, with = FALSE]) / dm$total[match(prof$district, dm$district)]
rm_model <- wrmse(cv_pred[, , best], Y, W)
rm_seat <- wrmse(cv_seat[, , best_seat], Y, W)
rm_state <- wrmse(P_state, Y, W)
rm_dist <- wrmse(P_dist, Y, W)
cv_res <- data.table(method = c("Census booth model (this)", "Seat-level fit (same model fitted on district totals, best lambda)",
                                "No Census: statewide mean of training booths",
                                "No Census: booth's own district mean (uses the held-out district's result)"),
                     rbind(rm_model, rm_seat, rm_state, rm_dist))
setnames(cv_res, 2:6, PARTIES)
cv_res[, mean := rowMeans(.SD), .SDcols = PARTIES]
cat(sprintf("Chosen lambda = %g (seat-level best lambda = %g)\n", LAMBDA, LAMBDAS[best_seat]))
cat("Held-out RMSE of booth share, points (lower is better):\n"); print(cv_res[, lapply(.SD, function(z) if (is.numeric(z)) round(z, 2) else z)])

# ---------------------------------------------------------------- Final fit + bootstrap
fit <- fit_qp(X, Y, W, LAMBDA)
B <- 100
boot_b <- matrix(NA_real_, B, length(PARTIES)); boot_G <- array(NA_real_, c(B, J, length(PARTIES)))
for (bi in seq_len(B)) {
  dd <- sample(dists, length(dists), replace = TRUE)
  mult <- tabulate(match(dd, dists), length(dists))[match(prof$district, dists)]
  keep <- mult > 0
  fb <- fit_closed(X[keep, ], Y[keep, ], W[keep] * mult[keep], LAMBDA)
  boot_b[bi, ] <- fb$b; boot_G[bi, , ] <- fb$G
}
q <- function(v, p) as.numeric(quantile(v, p))
b_lo <- apply(boot_b, 2, q, 0.05); b_hi <- apply(boot_b, 2, q, 0.95)
G_lo <- apply(boot_G, c(2, 3), q, 0.05); G_hi <- apply(boot_G, c(2, 3), q, 0.95)
dimnames(G_lo) <- dimnames(G_hi) <- dimnames(fit$G); names(b_lo) <- names(b_hi) <- PARTIES

coef_dt <- rbind(
  data.table(term = "intercept", label = "Reference person (all characteristics 0)", party = PARTIES,
             estimate = fit$b, lo90 = b_lo, hi90 = b_hi),
  rbindlist(lapply(KEYS, function(kk) data.table(term = kk, label = CHARS[key_ == kk, label], party = PARTIES,
                                                  estimate = fit$G[kk, ], lo90 = G_lo[kk, ], hi90 = G_hi[kk, ]))))
coef_dt[, excludes_zero := term != "intercept" & (lo90 > 0 | hi90 < 0)]
cat("Coefficients (probability points x100; 90% district-bootstrap range):\n")
wide <- dcast(coef_dt[, .(term, party, txt = sprintf("%+.1f [%+.1f,%+.1f]", 100 * estimate, 100 * lo90, 100 * hi90))],
              term ~ party, value.var = "txt")
print(wide[match(c("intercept", KEYS), term), c("term", PARTIES), with = FALSE])
fwrite(coef_dt, file.path(OUT, "vote-odds-coefficients-vic2026.csv"))

# ---------------------------------------------------------------- Statewide check
sw_X <- make_X(statewide_counts)
sw_pred <- as.numeric(predict_fit(fit, sw_X)); names(sw_pred) <- PARTIES
ord_cov <- colSums(Y * W) / sum(W)
statewide_check <- data.table(party = PARTIES, predicted_all_vic_adults = sw_pred,
                              actual_all_vote_types = as.numeric(state_all), actual_covered_ordinary = ord_cov)
cat("Statewide check (model applied to the profile of ALL Victorian adults vs actual shares):\n")
print(statewide_check[, lapply(.SD, function(z) if (is.numeric(z)) round(100 * z, 2) else z)])

# ---------------------------------------------------------------- Anchors
anchor_res <- rbindlist(lapply(names(ANCHORS), function(an) {
  A <- ANCHORS[[an]]
  pass <- isTRUE(A$test(fit$G))
  terms_txt <- paste(vapply(A$terms, function(tt) sprintf("%s/%s %+.1f [%+.1f,%+.1f]", tt[1], tt[2],
    100 * fit$G[tt[1], tt[2]], 100 * G_lo[tt[1], tt[2]], 100 * G_hi[tt[1], tt[2]]), ""), collapse = "; ")
  data.table(anchor = an, text = A$text, pass = pass, detail = terms_txt)
}))
prof_rows <- rbindlist(lapply(PROFILES, function(pp) {
  x <- setNames(rep(0, J), KEYS); if (length(pp$x)) x[names(pp$x)] <- pp$x
  stopifnot(all(names(pp$x) %in% KEYS))
  pr <- as.numeric(predict_fit(fit, matrix(x, 1, dimnames = list(NULL, KEYS))))
  data.table(id = pp$id, label = pp$label, t(setNames(pr, PARTIES)))
}))
pm <- as.matrix(prof_rows[, PARTIES, with = FALSE])
oob <- which(pm < 0 | pm > 1, arr.ind = TRUE)
oob_txt <- if (nrow(oob)) paste(sprintf("%s %s = %.1f%%", prof_rows$id[oob[, 1]], PARTIES[oob[, 2]], 100 * pm[oob]), collapse = "; ") else "none"
anchor_res <- rbind(anchor_res, data.table(anchor = "e", text = "every profile probability in [0,1] (before clipping)",
                                           pass = nrow(oob) == 0, detail = paste("out of range:", oob_txt)))
cat("ANCHORS:\n"); for (i in seq_len(nrow(anchor_res)))
  cat(sprintf("  (%s) %s: %s -- %s\n", anchor_res$anchor[i], anchor_res$text[i],
              if (anchor_res$pass[i]) "PASS" else "FAIL", anchor_res$detail[i]))
cat("Profiles (percent, unclipped; rows sum to 100):\n")
print(prof_rows[, c(list(id = id), lapply(.SD, function(z) round(100 * z, 1)), list(label = label)), .SDcols = PARTIES])
fwrite(prof_rows, file.path(OUT, "vote-odds-profiles-vic2026.csv"))

# ---------------------------------------------------------------- JSON
effects <- setNames(lapply(KEYS, function(kk) setNames(lapply(PARTIES, function(p)
  list(g = fit$G[kk, p], lo = G_lo[kk, p], hi = G_hi[kk, p])), PARTIES)), KEYS)
out <- list(
  characteristics = lapply(seq_len(J), function(j) list(key = CHARS$key_[j], label = CHARS$label[j], base_note = CHARS$base_note[j])),
  parties = PARTIES,
  party_note = "First preferences, ordinary (election-day) booths, 2026 count snapshot 20261130_210703. OTHER = independents, other minor parties and minor right parties (IND, OTH, OTH_RIGHT). LNP = Liberal + National.",
  intercept = setNames(lapply(PARTIES, function(p) list(b = fit$b[[p]], lo = b_lo[[p]], hi = b_hi[[p]])), PARTIES),
  reference_person = "Aged 35-54, male, born in Australia, no bachelor degree, household not renting, not a trades worker or labourer, personal income under $1,500/week, speaks only English at home.",
  effects = effects,
  statewide_check = statewide_check,
  n_booths = nrow(prof), n_districts = uniqueN(prof$district), n_adults = sum(prof$adults), n_sa1 = sum(prof$n_sa1),
  cv = list(lambda = LAMBDA, lambda_grid = LAMBDAS, folds = "5 folds of whole districts",
            heldout_rmse_points = cv_res, by_lambda = cv_tab, seat_level_best_lambda = LAMBDAS[best_seat]),
  anchors = anchor_res, profiles = prof_rows,
  note = paste("Linear probability model fitted to areas (ecological inference): booth first-preference shares regressed on the Census make-up of each booth's catchment (2021 SA1s assigned to the nearest ordinary booth in the same district).",
               "Each effect is the change in the probability of voting that party for a person with the characteristic, holding the others fixed, relative to the reference person.",
               "Area data cannot separate a person's own traits from the traits of the people around them, so effects mix the two. Probabilities outside 0-1 for unusual combinations show the limits of a linear model.",
               "Ranges are 5th-95th percentiles over 100 resamples of whole districts with the ridge strength held fixed.")
)
write_json(out, file.path(OUT, "vote-odds-vic2026.json"), auto_unbox = TRUE, digits = 6, pretty = TRUE, dataframe = "rows")
saveRDS(list(cov_txt = cov_txt, n_small = n_small, n_small_catch = n_small_catch, n_outside = n_outside,
             cv_res = cv_res, cv_tab = cv_tab, LAMBDA = LAMBDA, anchor_res = anchor_res, prof_rows = prof_rows,
             coef_dt = coef_dt, statewide_check = statewide_check, wide = wide),
        file.path(OUT, "run-summary.rds"))
cat("Wrote JSON, coefficients CSV, profiles CSV to", OUT, "\n")

# ---------------------------------------------------------------- Sensitivity (diagnostic only;
# does not change the outputs above). How many of the 100 profile probabilities fall outside
# [0,1], and does anchor (c) pass, under: a stronger ridge, and dropping 'female' (whose
# catchment share only spans 0.40-0.59, so x = 1 is a long extrapolation).
sens <- function(keys, lam, tag) {
  jj <- match(keys, KEYS)
  Xs <- X[, jj, drop = FALSE]
  fs <- fit_closed(Xs, Y, W, lam); dimnames(fs$G) <- list(keys, PARTIES)
  pr <- t(sapply(PROFILES, function(pp) {
    x <- setNames(rep(0, length(keys)), keys); xx <- pp$x[names(pp$x) %in% keys]; x[names(xx)] <- xx
    as.numeric(x %*% fs$G + fs$b) }))
  cvr <- {
    P <- matrix(NA_real_, nrow(Xs), length(PARTIES))
    for (fo in 1:5) { tr <- which(fold != fo); te <- which(fold == fo)
      P[te, ] <- predict_fit(fit_closed(Xs[tr, , drop = FALSE], Y[tr, ], W[tr], lam), Xs[te, , drop = FALSE]) }
    mean(wrmse(P, Y, W)) }
  data.table(variant = tag, lambda = lam, cv_mean_rmse = round(cvr, 3), n_out_of_range = sum(pr < 0 | pr > 1),
             worst = round(100 * min(pr), 1), trades_ONP = round(100 * fs$G["trades", "ONP"], 1),
             female_ONP = if ("female" %in% keys) round(100 * fs$G["female", "ONP"], 1) else NA_real_)
}
sens_tab <- rbind(sens(KEYS, LAMBDA, "chosen"), sens(KEYS, 0.316, "ridge 0.316"), sens(KEYS, 1, "ridge 1"),
                  sens(setdiff(KEYS, "female"), LAMBDA, "no female"),
                  sens(setdiff(KEYS, c("female", "lang_other")), LAMBDA, "no female, no language"))
cat("Sensitivity (diagnostic; cv_mean_rmse in points, lower is better; n_out_of_range of 100 profile odds):\n")
print(sens_tab)
fwrite(sens_tab, file.path(OUT, "vote-odds-sensitivity.csv"))
