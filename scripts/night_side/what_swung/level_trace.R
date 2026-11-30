suppressMessages(library(data.table)); a <- commandArgs(TRUE)
S <- readRDS("C:/night28/swung/seats.rds")$S; CL <- c("alp", "lnp", "grn", "onp", "ind", "oth_right", "oth")
five <- function(v) c(LNP = v[["lnp"]], ALP = v[["alp"]], GRN = v[["grn"]], ONP = v[["onp"]], OTH = v[["ind"]] + v[["oth_right"]] + v[["oth"]])
r22 <- sapply(CL, function(c0) weighted.mean(S[[paste0("fp_", c0, "_2022")]], S$formal_votes_2022))
raw26 <- sapply(CL, function(c0) weighted.mean(S[[paste0("fp_", c0, "_2026")]], S$formal_votes_2026))
msw <- sapply(CL, function(c0) weighted.mean(S[[paste0("mswing_", c0)]], S$matched_votes_2026))
# seat by seat: 2022 final + this seat's like-for-like swing, weighted by 2022 votes (so every seat counts at full size)
proj <- sapply(CL, function(c0) weighted.mean(S[[paste0("fp_", c0, "_2022")]] + S[[paste0("mswing_", c0)]], S$formal_votes_2022))
nf <- jsonlite::fromJSON("C:/night28/forecast-night.json", simplifyVector = FALSE); fz <- jsonlite::fromJSON(a[1], simplifyVector = FALSE)
agg <- function(D, w) { m <- rbindlist(lapply(D$seats, function(s) data.table(seat = s$seat, party = vapply(s$parties, function(p) p$party, ""), v = vapply(s$parties, function(p) as.numeric(p$primary), 0))))
  m <- merge(m, w, by = "seat"); x <- m[, .(v = weighted.mean(v, wt)), by = party]; v <- setNames(x$v, tolower(x$party)); for (c0 in setdiff(CL, names(v))) v[[c0]] <- 0; v }
nk <- function(x) gsub("[^a-z]", "", tolower(x)); w <- data.table(seat = S$district, wt = S$formal_votes_2022)
fixs <- function(D) { for (i in seq_along(D$seats)) D$seats[[i]]$seat <- S$district[match(nk(D$seats[[i]]$seat), nk(S$district))]; D }
night <- agg(fixs(nf), w); fc <- agg(fixs(fz), w)
P <- fread(a[2]); setnames(P, c("LNP FP", "ALP FP", "GRN FP", "ONP FP", "OTH FP"), c("LNP", "ALP", "GRN", "ONP", "OTH")); P[, d := as.Date(MidDate)]
for (c0 in c("LNP", "ALP", "GRN", "ONP", "OTH")) P[, (c0) := suppressWarnings(as.numeric(get(c0)))]
last <- P[d >= as.Date("2026-11-14")]; cat("final polls (fieldwork midpoint 14 Nov on):", nrow(last), "|", paste(last$Firm, collapse = ", "), "\n")
pl <- colMeans(last[, .(LNP, ALP, GRN, ONP, OTH)]); wk <- colMeans(P[d >= as.Date("2026-11-21"), .(LNP, ALP, GRN, ONP, OTH)]); cat("polls in the final week:", nrow(P[d >= as.Date("2026-11-21")]), "\n")
fl <- sapply(fz$statewide, function(x) x$forecast_level); names(fl) <- sapply(fz$statewide, function(x) x$party)
T <- rbind(`2022 result (our classes)` = five(r22), `Final polls, mean of last 8` = pl[c("LNP", "ALP", "GRN", "ONP", "OTH")], `Polls in the final week` = wk[c("LNP", "ALP", "GRN", "ONP", "OTH")],
           `Our statewide level (forecast_level)` = fl[c("LNP", "ALP", "GRN", "ONP", "OTH")], `Our seat forecasts added up` = five(fc),
           `RESULT A: 2022 + like-for-like swing` = five(proj), `RESULT B: night model projection` = five(night), `Raw votes counted so far` = five(raw26))
fwrite(data.table(stage = rownames(T), round(T, 2)), "C:/night28/swung/what-swung-level-trace-vic2026.csv")
print(round(T, 1)); cat("row sums:", round(rowSums(T), 1), "\n")
res <- five(proj); E <- rbind(`polls (last 8) minus result A` = pl[c("LNP", "ALP", "GRN", "ONP", "OTH")] - res, `our level minus polls` = fl[c("LNP", "ALP", "GRN", "ONP", "OTH")] - pl[c("LNP", "ALP", "GRN", "ONP", "OTH")],
           `seats added up minus our level` = five(fc) - fl[c("LNP", "ALP", "GRN", "ONP", "OTH")], `TOTAL: seats added up minus result A` = five(fc) - res, `same against result B` = five(fc) - five(night))
cat("\nWHERE THE ERROR ENTERED (points; positive = we were too high):\n"); print(round(E, 1))
cat("\nper-poll error against result A (LNP, ALP, GRN, ONP, OTH):\n"); print(cbind(last[, .(d, Firm)], round(sweep(as.matrix(last[, .(LNP, ALP, GRN, ONP, OTH)]), 2, res), 1)))
