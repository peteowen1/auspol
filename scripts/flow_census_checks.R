# Lane B checks behind the reported result (prereg-flow-census-2026-12-01.md):
#  1. positive control: does the booth Census join carry signal at all (Green / One Nation primary vs profile)?
#  2. ceiling: does the SEAT-level Census profile explain the pooled flow model's seat misses (in-sample upper bound,
#     then time-forward)? Post-hoc, labelled as such.
#  3. the fitted Census slopes across the 13 targets.
# Run: powershell.exe -Command 'Rscript "scripts/flow_census_checks.R" final'
suppressPackageStartupMessages(library(data.table))
OUT <- Sys.getenv("AUSPOL_FLOW_CENSUS_DIR", "")
a <- commandArgs(TRUE); TAG <- if (length(a)) a[1] else "final"
FEAT <- c("age18_34", "age65p", "no_religion", "degree", "trades", "overseas", "renting", "income1500")
V <- fread(file.path(OUT, "fc-votes.csv")); B <- fread(file.path(OUT, "fc-booths.csv"))
jb <- B[joined %in% TRUE]
fp <- V[!grepl("^tcp_", role) & paste(election, district, booth, vote_type) %in% paste(jb$election, jb$district, jb$booth, jb$vote_type)]
P <- fread(file.path(OUT, "fc-pairs.csv"))
# role L/R back to class
fp <- merge(fp, P[, list(election, district, left, right)], by = c("election", "district"))
fp[, cls := fifelse(role == "L", left, fifelse(role == "R", right, role))]
sh <- dcast(fp, election + district + booth + vote_type ~ cls, value.var = "votes", fun.aggregate = sum, fill = 0)
cl <- setdiff(names(sh), c("election", "district", "booth", "vote_type"))
sh[, tot := rowSums(.SD), .SDcols = cl]
sh <- sh[tot > 0]
sh <- merge(sh, jb[, c("election", "district", "booth", "vote_type", FEAT), with = FALSE], by = c("election", "district", "booth", "vote_type"))
cat(sprintf("CHK1 positive control over %d Census-joined booths: weighted correlation of primary share with each feature\n", nrow(sh)))
wc <- function(x, y, w) { mx <- sum(w * x) / sum(w); my <- sum(w * y) / sum(w); sum(w * (x - mx) * (y - my)) / sqrt(sum(w * (x - mx)^2) * sum(w * (y - my)^2)) }
for (k in intersect(c("GRN", "ONP", "ALP", "LNP"), cl)) {
  y <- sh[[k]] / sh$tot
  cat(sprintf("  %-4s %s\n", k, paste(sprintf("%s %+.2f", FEAT, sapply(FEAT, function(f) wc(sh[[f]], y, sh$tot))), collapse = "  ")))
}
ex <- sh[election == "vic2022" & booth %in% c("Bridport", "Fitzroy", "Mildura", "Ouyen", "Melton South")]
cat("CHK1b example vic2022 booths (shares):\n"); print(ex[, c("district", "booth", FEAT), with = FALSE], digits = 2)

# ---- 2. ceiling: seat-mean profile vs the pooled model's seat miss
SR <- fread(file.path(OUT, sprintf("fc-seat-scores-%s.csv", TAG)))
jb[, w := adults]
sp <- jb[, lapply(.SD, function(x) sum(x * w, na.rm = TRUE) / sum(w[is.finite(x)])), by = list(election, district), .SDcols = FEAT]
d <- merge(SR, sp, by = c("election", "district"))
d[, resB := 100 * (actual - pred_B)]
f <- stats::as.formula(paste("resB ~", paste(FEAT, collapse = " + ")))
m <- stats::lm(f, data = d)
cat(sprintf("\nCHK2 IN-SAMPLE (upper bound, post-hoc): seat-mean Census profile explains R2 = %.3f of the pooled model's seat two-candidate miss (%d seats); MAE %.3f -> %.3f\n",
            summary(m)$r.squared, nrow(d), mean(abs(d$resB)), mean(abs(stats::residuals(m)))))
m2 <- stats::lm(stats::update(f, . ~ . + pairing), data = d)
cat(sprintf("CHK2b same, plus pairing dummies: R2 = %.3f\n", summary(m2)$r.squared))
dates <- sort(unique(d$election)); ord <- d[, list(dt = min(.I)), by = election]
EL <- unique(SR$election)   # already in date order (score loop order)
tf <- list()
for (i in seq_along(EL)[-1]) {
  tr <- d[election %in% EL[seq_len(i - 1)]]; te <- d[election == EL[i]]
  if (nrow(tr) < 30) next
  mm <- stats::lm(f, data = tr)
  tf[[EL[i]]] <- data.table(election = EL[i], seats = nrow(te), base = mean(abs(te$resB)),
                            corrected = mean(abs(te$resB - stats::predict(mm, te))))
}
TF <- rbindlist(tf)
cat("CHK2c TIME-FORWARD seat-level correction (OLS on earlier elections' seat misses), seat two-candidate MAE, points, lower is better:\n")
print(TF, digits = 3)
cat(sprintf("  pooled: %.3f -> %.3f over %d seats\n", sum(TF$base * TF$seats) / sum(TF$seats), sum(TF$corrected * TF$seats) / sum(TF$seats), sum(TF$seats)))

# ---- 3. slopes
fits <- readRDS(file.path(OUT, sprintf("fc-fits-%s.rds", TAG)))
cat("\nCHK3 fitted Census slopes (logit per SD of the feature; flow to the LEFT candidate), by target:\n")
for (k in c("GRN", "OTH_RIGHT", "ONP", "IND", "OTH")) {
  rows <- rbindlist(lapply(names(fits), function(e) {
    b <- fits[[e]]$C$beta; if (is.null(b) || !k %in% rownames(b)) return(NULL)
    as.data.table(as.list(round(b[k, ], 3)))[, target := e][, lambda := fits[[e]]$lambda_beta]
  }))
  cat(" class", k, "\n"); print(rows)
}
