# WHAT SWUNG, file 4: lasso of the like-for-like seat swing on 2021 Census measures (88 seats), refitted on the real count.
# For each target: the lasso at the cross-validated penalty; HELD-OUT fit from nested cross-validation (5 repeats of 10
# folds: the penalty is chosen inside each training part, so the held-out R2 is honest); STABILITY = the share of 200
# half-sample refits in which a variable is selected; and a noise yardstick: nonsense columns about the seat's NAME
# (letters, Scrabble score ...) are offered to the lasso alongside the Census, so a Census variable that is selected
# no more often than the best nonsense column is not a finding.
suppressMessages({ library(data.table); library(glmnet) }); set.seed(20261129)
out <- "C:/night28/swung"; S <- readRDS(file.path(out, "seats.rds"))$S
CUTS <- "external/reference/benchmarks/vic2026-night/cuts"
dic <- fread(file.path(CUTS, "census-wide-dictionary.csv")); fun <- fread(file.path(CUTS, "fun-seat-features.csv"))
nk <- function(x) gsub("[^a-z]", "", tolower(x)); fun[, district := S$district[match(nk(seat), nk(S$district))]]; stopifnot(!anyNA(fun$district))
fcols <- setdiff(names(fun)[vapply(fun, is.numeric, TRUE)], c("seat")); fun <- fun[, c("district", fcols), with = FALSE]; setnames(fun, fcols, paste0("fun_", sub("^fun_", "", fcols)))
ccols <- setdiff(dic$column[dic$unit %in% c("percent", "dollars", "years", "persons per household or bedroom", "0/1")], c("seat"))
ccols <- ccols[ccols %in% names(S)]; D <- merge(S, fun, by = "district"); stopifnot(nrow(D) == 88L)
fc <- grep("^fun_", names(D), value = TRUE); X0 <- as.matrix(D[, c(ccols, fc), with = FALSE]); storage.mode(X0) <- "double"
keep <- apply(X0, 2, function(v) all(is.finite(v)) && sd(v) > 0); X0 <- X0[, keep]; sdx <- apply(X0, 2, sd); X <- scale(X0)
cat(sprintf("WL1 seats %d; predictors %d (Census %d, nonsense name columns %d)\n", nrow(X), ncol(X), sum(!grepl("^fun_", colnames(X))), sum(grepl("^fun_", colnames(X)))))
targets <- c(mswing_alp = "Labor", mswing_lnp = "the Coalition", mswing_onp = "One Nation", mswing_grn = "the Greens")
# "primary" as the first argument fits the same lasso on each party's first-preference VOTE instead of its swing
# (Pete, 29 Nov 2026): the result so far, i.e. the 2022 vote plus the like-for-like swing, so a part-counted seat is not
# read at face value. Written to its own two files; the swing files and their rows are unchanged.
MODE <- if (length(commandArgs(TRUE)) && commandArgs(TRUE)[1] == "primary") "primary" else "swing"
if (MODE == "primary") { for (c0 in c("alp", "lnp", "onp", "grn")) D[[paste0("prim_", c0)]] <- pmax(0, D[[paste0("fp_", c0, "_2022")]] + D[[paste0("mswing_", c0)]])
  targets <- setNames(unname(targets), sub("mswing_", "prim_", names(targets))) }
VERB <- if (MODE == "primary") "polled" else "swung"; UP <- if (MODE == "primary") "higher for" else "more towards"; DOWN <- if (MODE == "primary") "lower for" else "more away from"
SFX <- if (MODE == "primary") "-primary" else ""; cat("WL0 mode:", MODE, "
")
lab <- setNames(dic$meaning, dic$column); unit <- setNames(dic$unit, dic$column)
res <- list(); fit_rows <- list(); tops <- list()
for (tg in names(targets)) {
  y <- D[[tg]]; n <- length(y)
  cv <- cv.glmnet(X, y, alpha = 1, nfolds = 10); b <- as.matrix(coef(cv, s = "lambda.1se"))[-1, 1]; b_min <- as.matrix(coef(cv, s = "lambda.min"))[-1, 1]
  ins <- 1 - sum((y - predict(cv, X, s = "lambda.1se"))^2) / sum((y - mean(y))^2)
  # nested CV
  pr <- matrix(NA_real_, n, 5)
  for (r in 1:5) { f <- sample(rep(1:10, length.out = n)); for (k in 1:10) { te <- f == k
    m <- cv.glmnet(X[!te, ], y[!te], alpha = 1, nfolds = 10); pr[te, r] <- predict(m, X[te, , drop = FALSE], s = "lambda.1se") } }
  r2 <- apply(pr, 2, function(p) 1 - sum((y - p)^2) / sum((y - mean(y))^2)); rmse <- apply(pr, 2, function(p) sqrt(mean((y - p)^2)))
  # stability: 200 half-samples, at the full-data penalty
  sel <- matrix(0L, 200, ncol(X)); for (i in 1:200) { id <- sample(n, n %/% 2); m <- glmnet(X[id, ], y[id], alpha = 1, lambda = cv$lambda.1se); sel[i, ] <- as.integer(as.matrix(coef(m))[-1, 1] != 0) }
  stab <- colMeans(sel); names(stab) <- colnames(X); noise <- max(stab[grepl("^fun_", names(stab))])
  uni <- apply(X, 2, function(v) cor(v, y))
  tab <- data.table(target = tg, party = targets[[tg]], variable = colnames(X), coef_std = round(b, 3), coef_std_at_min_penalty = round(b_min, 3), stability = round(stab, 3),
                    simple_correlation = round(uni, 3), sd_of_variable = round(sdx[colnames(X)], 3), nonsense = grepl("^fun_", colnames(X)))
  # the 20 most often picked measures for this target, with a verdict on every row, so a reader can see what just
  # missed the bar (Pete, 29 Nov 2026). The bar for "solid": in the final model AND picked in at least
  # max(60%, the best nonsense column + 20 points) of the 200 half-sample refits. Own file; the main one is unchanged.
  top <- tab[order(-stability, -abs(simple_correlation))][seq_len(min(20L, nrow(tab)))]
  top[, label := ifelse(nonsense, paste("Nonsense yardstick:", variable), lab[variable])][, bar := round(max(0.6, noise + 0.2), 3)][, noise_ceiling := round(noise, 3)][, rank := seq_len(.N)]
  top[, verdict := fifelse(nonsense, "noise", fifelse(coef_std != 0 & stability >= max(0.6, noise + 0.2), "solid", fifelse(coef_std != 0 & stability > noise, "weak",
                   fifelse(coef_std != 0, "unstable", "not in the final model"))))]
  if (mean(r2) < 0.1) top[nonsense == FALSE, verdict := "not reliable"]
  top[, r2_held_out := round(mean(r2), 3)]; tops[[tg]] <- top
  tab <- tab[coef_std != 0 | stability >= 0.3][order(-abs(coef_std), -stability)]
  tab[, label := ifelse(nonsense, paste("Nonsense yardstick:", variable), lab[variable])][, unit := ifelse(nonsense, "nonsense", unit[variable])]
  tab[, noise_ceiling := round(noise, 3)][, verdict := fifelse(nonsense, "noise", fifelse(coef_std != 0 & stability >= max(0.6, noise + 0.2), "solid", fifelse(coef_std != 0 & stability > noise, "weak", "unstable")))]
  tab[, per_10_units := ifelse(unit == "percent", round(coef_std / sd_of_variable * 10, 2), NA_real_)]
  tab[, sentence := ifelse(nonsense, "A nonsense column, kept to show what chance looks like.",
        ifelse(unit == "percent" & coef_std != 0, sprintf("Seats with 10 points more of this %s %.1f points %s %s, other things equal (%s).", VERB, abs(per_10_units), ifelse(coef_std > 0, UP, DOWN), party, verdict),
        ifelse(coef_std != 0, sprintf("Seats one standard deviation higher on this %s %.1f points %s %s, other things equal (%s).", VERB, abs(coef_std), ifelse(coef_std > 0, UP, DOWN), party, verdict),
               sprintf("Often picked in half-sample refits (%.0f%%) but not in the final fit: do not report.", 100 * stability))))]
  # a model that cannot predict unseen seats has no findings, whatever its coefficients say (29 Nov: this rule lived in
  # a one-off step and a refresh dropped it, so Labor's rows came back marked solid)
  if (mean(r2) < 0.1) { tab[nonsense == FALSE, verdict := "not reliable"]
    tab[nonsense == FALSE, sentence := sprintf("The model for this party explains almost none of the held-out seats (R2 %.2f), so this association is not reliable: do not report it as a finding.", mean(r2))] }
  res[[tg]] <- tab
  fit_rows[[tg]] <- data.table(target = tg, party = targets[[tg]], n_seats = n, mean_swing = round(mean(y), 2), sd_swing = round(sd(y), 2), variables_selected = sum(b != 0),
                               nonsense_selected = sum(b[grepl("^fun_", names(b))] != 0), r2_in_sample = round(ins, 3), r2_held_out = round(mean(r2), 3), r2_held_out_min = round(min(r2), 3), r2_held_out_max = round(max(r2), 3),
                               rmse_held_out = round(mean(rmse), 2), noise_ceiling_stability = round(noise, 3), penalty = signif(cv$lambda.1se, 3),
                               reading = if (MODE == "primary") sprintf("Demographics explain about %.0f%% of where %s polled well, in seats the model had not seen.", 100 * max(0, mean(r2)), targets[[tg]]) else if (mean(r2) >= 0.6) sprintf("Strong: demographics predict where %s gained or lost, in seats the model had not seen.", targets[[tg]]) else
                                 if (mean(r2) >= 0.2) sprintf("Moderate: demographics explain about %.0f%% of where %s gained or lost.", 100 * mean(r2), targets[[tg]]) else
                                 if (tg == "mswing_alp") "None: Labor lost votes almost uniformly. Demographics do not predict where it lost more." else
                                 sprintf("None: the changes for %s do not follow the Census measures.", targets[[tg]]))
  cat(sprintf("WL2 %-11s sd %.1f | selected %d (nonsense %d) | R2 in-sample %.2f, held-out %.2f (%.2f to %.2f), held-out RMSE %.1f | noise ceiling %.2f\n", tg, sd(y), sum(b != 0), sum(b[grepl("^fun_", names(b))] != 0), ins, mean(r2), min(r2), max(r2), mean(rmse), noise))
  print(tab[coef_std != 0][1:min(10, sum(tab$coef_std != 0)), .(variable, coef_std, stability, simple_correlation, verdict, per_10_units)])
}
V <- rbindlist(res); F <- rbindlist(fit_rows)
fwrite(V, file.path(out, paste0("what-swung-lasso", SFX, "-variables-vic2026.csv"))); fwrite(F, file.path(out, paste0("what-swung-lasso", SFX, "-fit-vic2026.csv")))
fwrite(rbindlist(tops), file.path(out, paste0("what-swung-lasso", SFX, "-top-vic2026.csv")))
cat("WL3 rows", nrow(V), "| verdicts:"); print(V[, .N, by = .(target, verdict)])
