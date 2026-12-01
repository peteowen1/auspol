# Lane B after-the-fact check (prereg-flow-census-2026-12-01.md): what the booth Census flow model, fitted on every
# election before 28 Nov 2026, says about the flow of other parties' votes to the Coalition in Victoria 2026's
# Coalition-v-One-Nation seats. Never used to fit or choose anything.
#
# Primaries: C:/night28/swung/booth-raw-vic2026.csv (night booth feed). Coalition-v-One-Nation seat = the two leading
# CANDIDATES on first preferences are Coalition and One Nation. Booth coordinates by name from Victorian booths with
# coordinates (vic2022 file, then federal polling places).
# Run: powershell.exe -Command 'Rscript "scripts/flow_census_vic2026.R"'
Sys.setenv(AUSPOL_FC_TARGETS = "none", AUSPOL_FC_TAG = "vic2026-setup", AUSPOL_FC_NO_T = "1")
source("scripts/flow_census_score.R")
suppressPackageStartupMessages(library(sf))
# same two definitions as scripts/flow_census_booths.R
NONLOCAL_RE <- "(early|evc|pre-?poll|ppvc|mobile|hospital|special|divisional|office|absent|postal|declaration|provisional|marked|interstate|telephone|sitting day|evac|\\bvotes\\b|^ev )"
nkey2 <- function(x) gsub("\\s+", " ", trimws(gsub("[^a-z0-9 ]", " ", tolower(gsub("\\(.*?\\)", "", x)))))
RAW <- "C:/night28/swung/booth-raw-vic2026.csv"
r <- fread(RAW, showProgress = FALSE)
cat(sprintf("V26a %s: %d rows, snapshot(s) %s\n", RAW, nrow(r), paste(unique(r$snapshot), collapse = ",")))
r <- r[snapshot == max(snapshot)]
cand <- r[, list(v = sum(votes)), by = list(district, candidate, kls)]
setorder(cand, district, -v)
# The VEC's counted pair and its count so far (night scoring file; count_share_first = share of the first named).
CNT <- fread("C:/night28/swung/what-swung-tcp-scores-vic2026.csv", showProgress = FALSE)
CNT <- CNT[pair == "LNP v ONP"]
lead <- cand[, list(cL = candidate[kls == "LNP"][1], cR = candidate[kls == "ONP"][1]), by = district]
lo <- merge(CNT[, list(district, count_votes, count_lnp = count_share_first / 100)], lead, by = "district")
cat(sprintf("V26b Coalition-v-One-Nation seats (the VEC's counted pair): %d: %s\n", nrow(lo),
            paste(lo$district, collapse = ", ")))
r <- merge(r, lo[, list(district, cL, cR)], by = "district")
r[, role := fifelse(candidate == cL, "L", fifelse(candidate == cR, "R", kls))]

# ---- fit on every election before polling day
train <- all_e[edate[all_e] < as.Date("2026-11-28")]
train <- intersect(train, unique(FB$election))
hold <- train[which.max(edate[train])]
tune <- sapply(LAMBDA_GRID, function(lb) {
  ft <- fit_on(setdiff(train, hold), lb, TRUE); bp <- booth_pred(ft, FB[election == hold])
  sum(bp$w * (bp$yhat - bp$y)^2) / sum(bp$w)
})
lbv <- LAMBDA_GRID[which.min(tune)]
fC <- fit_on(train, lbv, TRUE); fB <- fit_on(train, 0, FALSE)
lo_train <- FB[election %in% train & pairing == "LNP|ONP", list(booths = .N, seats = uniqueN(se)), by = election]
cat(sprintf("V26c trained on %d elections, %d booths, %d features, lambda_beta = %g; LNP|ONP training booths: %d in %d seat-elections (%s)\n",
            length(train), fC$n_booth, length(fC$features), lbv, sum(lo_train$booths), sum(lo_train$seats),
            paste(sprintf("%s %d", lo_train$election, lo_train$seats), collapse = ", ")))
cat("V26d Census slopes (logit per SD; flow to the LEFT candidate, here the Coalition):\n"); print(round(fC$beta, 3))

# ---- vic2026 booths: coordinates by name, Census catchments
bb <- unique(r[, list(district, booth, booth_type)])
bb[, local := booth_type == "ordinary" & !grepl(NONLOCAL_RE, tolower(booth), perl = TRUE)]
vb <- B[state == "VIC" & is.finite(lat)]
vb[, key := nkey2(booth)]
vb[, yr := as.integer(sub("^[a-z]+", "", election))]
vb[, own := election == "vic2022"]
setorder(vb, -own, -yr)
vb <- vb[!duplicated(key)]
bb[, key := nkey2(booth)]
bb <- merge(bb, vb[, list(key, lat, lon)], by = "key", all.x = TRUE)
cat(sprintf("V26e vic2026 local booths in these seats: %d, with coordinates by name: %d\n", sum(bb$local), sum(bb$local & is.finite(bb$lat))))
idx <- which(bb$local & is.finite(bb$lat))
xy <- st_coordinates(st_transform(st_as_sf(data.frame(lon = bb$lon[idx], lat = bb$lat[idx]), coords = c("lon", "lat"), crs = 4326), 3577))
# catchments need every Victorian booth, not only these seats', or these booths would swallow the whole state:
# use all vic2022-located booths as competitors, keep the profiles of ours.
allv <- B[election == "vic2022" & local & is.finite(x)]
CEN <- fread(file.path(OUT, "sa1-census-2021.csv"), colClasses = list(character = "SA1"), showProgress = FALSE)[state == "VIC"]
px <- c(xy[, 1], allv$x); py <- c(xy[, 2], allv$y)
near <- flow_census_nearest(CEN$x, CEN$y, px, py)
M <- flow_census_profile(CEN, near, length(px), FLOW_CENSUS_FEATURES)[seq_len(length(idx)), , drop = FALSE]
for (f in FEAT) set(bb, j = f, value = NA_real_)
for (f in FEAT) set(bb, i = idx, j = f, value = M[, f])
bb[, joined := local & stats::complete.cases(bb[, FEAT, with = FALSE])]

# ---- per seat: booth flows -> seat flow of each class -> flow of all excluded votes to the Coalition
w <- dcast(r, district + booth + booth_type ~ role, value.var = "votes", fun.aggregate = sum, fill = 0)
ks <- setdiff(names(w), c("district", "booth", "booth_type", "L", "R"))
w <- merge(w, bb[, c("district", "booth", "booth_type", "joined", FEAT), with = FALSE], by = c("district", "booth", "booth_type"))
res <- list()
for (s in lo$district) {
  ws <- w[district == s]
  X <- colSums(as.matrix(ws[, ks, with = FALSE]))
  jb <- ws[joined %in% TRUE]
  Z <- sweep(sweep(as.matrix(jb[, FEAT, with = FALSE]), 2, fC$ctr), 2, fC$scl, "/")
  fl <- sapply(ks, function(k) {
    if (X[[k]] <= 0) return(0)
    xv <- jb[[k]]
    if (!nrow(jb) || sum(xv) <= 0) return(as.numeric(flow_census_predict(fC, "LNP|ONP", k, matrix(0, 1, length(FEAT), dimnames = list(NULL, FEAT)))))
    fk <- flow_census_predict(fC, rep("LNP|ONP", nrow(jb)), rep(k, nrow(jb)), Z)
    sum(xv * fk) / sum(xv)
  })
  flB <- sapply(ks, function(k) as.numeric(flow_census_predict(fB, "LNP|ONP", k)))
  tot <- sum(X) + sum(ws$L) + sum(ws$R)
  act <- 100 * (lo$count_lnp[lo$district == s] * tot - sum(ws$L)) / sum(X)
  res[[s]] <- data.table(district = s, booths_joined = nrow(jb), excluded_votes = sum(X), actual_flow_count = act,
                         flow_to_coalition_C = 100 * sum(X * fl) / sum(X), flow_to_coalition_B = 100 * sum(X * flB) / sum(X),
                         ALP_C = 100 * fl[["ALP"]], ALP_B = 100 * flB[["ALP"]])
}
R26 <- rbindlist(res)
cat("\nV26f Flow of all non-pair votes to the Coalition, % (C = Census flows, B = pooled, both fitted pre-election):\n")
print(R26, digits = 3)
cat(sprintf("V26g vote-weighted over %d seats: C %.1f%%, B %.1f%%, count so far %.1f%% (actual = count's Coalition share x primaries total, less the Coalition primary, over the others' primaries)\n", nrow(R26),
            sum(R26$flow_to_coalition_C * R26$excluded_votes) / sum(R26$excluded_votes),
            sum(R26$flow_to_coalition_B * R26$excluded_votes) / sum(R26$excluded_votes),
            sum(R26$actual_flow_count * R26$excluded_votes) / sum(R26$excluded_votes)))
cat(sprintf("V26i seat MAE of the flow vs the count: C %.1f, B %.1f points; correlation of C with the count across seats %.2f\n",
            mean(abs(R26$flow_to_coalition_C - R26$actual_flow_count)), mean(abs(R26$flow_to_coalition_B - R26$actual_flow_count)),
            stats::cor(R26$flow_to_coalition_C, R26$actual_flow_count)))
cat("V26h pairing intercepts used (flow to the left of LNP|ONP, %):\n")
print(round(100 * stats::plogis(fC$a[grepl("^LNP[|]ONP~", names(fC$a))]), 1))
fwrite(R26, file.path(OUT, "fc-vic2026-lnp-onp.csv"))
