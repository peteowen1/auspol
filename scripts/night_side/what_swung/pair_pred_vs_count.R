# MODEL v COUNTED FLOWS BY FINAL PAIR (Pete, 1 Dec 2026: "what flows between parties does our model currently predict and what has happened").
# Polling-day per-seat cells (htv_ov, falling back to the shared tables) against each counted seat's two-candidate total.
#   Rscript scripts/night_side/what_swung/pair_pred_vs_count.R  ->  C:/night28/swung/pair-pred-vs-count.csv
suppressMessages({ library(data.table); library(jsonlite) })
st <- readRDS("C:/night28/replay70/orig/night-state-vic-2026.rds")
ov <- st$htv_ov
cat("seats in ov:", length(ov), " example names:", head(names(ov[[1]]), 5), "\n")
raw <- fread("C:/night28/swung/booth-raw-vic2026.csv")
raw[kls == "OTH_RIGHT", kls := "OTH_RIGHT"]
fp <- raw[, .(v = sum(as.numeric(votes))), by = .(district, kls)]
tot <- fromJSON("C:/night28/tcpcheck/tcp-seat-totals.json", simplifyVector = FALSE)$seats
nk <- function(x) gsub("[^a-z0-9]", "", tolower(x))
rows <- list(); cls <- list()
for (s in names(tot)) {
  t <- tot[[s]]; if (length(t) != 2) next
  A <- t[[1]]$party_class; B <- t[[2]]$party_class
  if (!all(c(A, B) %in% c("ALP", "LNP", "GRN", "ONP")) || A == B) next
  pr <- sort(c(A, B)); A <- pr[1]; B <- pr[2]
  tA <- if (t[[1]]$party_class == A) t[[1]]$votes else t[[2]]$votes
  tv <- t[[1]]$votes + t[[2]]$votes
  f <- fp[nk(district) == nk(s)]; if (!nrow(f)) next
  sh <- setNames(f$v / sum(f$v), f$kls)
  oth <- setdiff(names(sh), c(A, B)); othsh <- sum(sh[oth])
  if (othsh <= 0) next
  obs <- (tA / tv - sh[[A]]) / othsh
  cells <- ov[[s]]; if (is.null(cells)) { m <- match(nk(s), nk(names(ov))); cells <- if (!is.na(m)) ov[[m]] }
  if (is.null(cells)) next
  pr_x <- sapply(oth, function(x) { k <- paste0(x, "|", A, "+", B); v <- cells[[k]]
    if (!(is.numeric(v) && all(c(A, B) %in% names(v)))) { v <- st$fm$conditional[[k]]; if (!is.numeric(v)) v <- st$fm$superset[[k]] }
    if (is.numeric(v) && all(c(A, B) %in% names(v))) v[[A]] / (v[[A]] + v[[B]]) else NA })
  ok <- !is.na(pr_x)
  pred <- sum(sh[oth][ok] * pr_x[ok]) / sum(sh[oth][ok])
  rows[[length(rows) + 1]] <- data.table(seat = s, pair = paste(A, "v", B), others = othsh, obs = obs, pred = pred, cover = sum(sh[oth][ok]) / othsh, tv = tv)
  cls[[length(cls) + 1]] <- data.table(pair = paste(A, "v", B), seat = s, from = oth[ok], rate = pr_x[ok], w = sh[oth][ok] * tv)
}
R <- rbindlist(rows); C <- rbindlist(cls)
cat("\nPOOLED: share of everyone else's votes reaching the FIRST-named party\n")
print(R[, .(seats = .N, predicted = round(100 * weighted.mean(pred, others * tv), 1), counted = round(100 * weighted.mean(obs, others * tv), 1), cell_cover = round(min(cover), 2)), by = pair][order(-seats)])
cat("\nMODEL CELLS by excluded party (vote-weighted over the counted seats)\n")
print(C[, .(seats = .N, model = round(100 * weighted.mean(rate, w), 1)), by = .(pair, from)][order(pair, -seats)])
fwrite(R, "C:/night28/swung/pair-pred-vs-count.csv")
