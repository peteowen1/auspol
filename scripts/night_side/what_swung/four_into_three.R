# FOUR INTO THREE (Pete, 1 Dec 2026): model cells when one of Labor/Greens/Coalition/One Nation is excluded with the other
# three alive, and the VEC three-candidate counts (Ivanhoe, Williamstown) against the model's split of the others.
#   Rscript scripts/night_side/what_swung/four_into_three.R
suppressMessages({ library(data.table); library(jsonlite) })
st <- readRDS("C:/night28/replay70/orig/night-state-vic-2026.rds"); ov <- st$htv_ov
raw <- fread("C:/night28/swung/booth-raw-vic2026.csv")
fp <- raw[, .(v = sum(as.numeric(votes))), by = .(district, kls)]
nk <- function(x) gsub("[^a-z0-9]", "", tolower(x))
getcell <- function(s, k) { v <- ov[[s]][[k]]; src <- "seat"
  if (!is.numeric(v)) { v <- st$fm$conditional[[k]]; src <- "table" }
  if (!is.numeric(v)) { v <- st$fm$superset[[k]]; src <- "superset" }
  if (!is.numeric(v)) NULL else list(v = v / sum(v), src = src) }
P <- c("ALP", "GRN", "LNP", "ONP"); out <- list()
for (x in P) { S <- sort(setdiff(P, x)); k <- paste0(x, "|", paste(S, collapse = "+")); acc <- list()
  for (s in names(ov)) { c <- getcell(s, k); if (is.null(c)) next
    w <- fp[nk(district) == nk(s) & kls == x, sum(v)]; if (!length(w) || w <= 0) next
    acc[[length(acc) + 1]] <- data.table(seat = s, w = w, t(c$v[S]), src = c$src) }
  A <- rbindlist(acc)
  out[[x]] <- data.table(excluded = x, to = S, seats = nrow(A), seat_cells = sum(A$src == "seat"),
                         model_pct = round(100 * sapply(S, function(p) weighted.mean(A[[p]], A$w)), 1),
                         seat_range = sapply(S, function(p) sprintf("%.0f-%.0f", 100 * min(A[[p]]), 100 * max(A[[p]])))) }
cat("MODEL 4-into-3 cells (polling-day state), vote-weighted over seats:\n"); print(rbindlist(out))
cat("\nTHREE-CANDIDATE COUNTS (VEC indicative): split of everyone else's votes, counted v model\n")
t3 <- fromJSON("C:/night28/tcpcheck/tcp-3cp.json", simplifyVector = FALSE)$seats
cls <- c("Australian Labor Party" = "ALP", "Liberal" = "LNP", "The Greens" = "GRN")
for (s in names(t3)) { r <- t3[[s]]; pc <- cls[sapply(r, `[[`, "party")]; fl <- sapply(r, `[[`, "flow"); names(fl) <- pc
  S <- sort(pc); f <- fp[nk(district) == nk(s)]; sh <- setNames(f$v, f$kls); oth <- setdiff(names(sh), S)
  pred <- setNames(rep(0, 3), S)
  for (x in oth) { c <- getcell(s, paste0(x, "|", paste(S, collapse = "+"))); if (!is.null(c)) pred <- pred + sh[[x]] * c$v[S] / sum(c$v[S]) }
  pred <- pred / sum(pred)
  cat(sprintf("%s: %s other votes counted so far; others' first preferences: %s\n", s, sum(fl), paste(sprintf("%s %.1f%%", oth, 100 * sh[oth] / sum(sh)), collapse = ", ")))
  print(data.table(to = S, counted = round(100 * fl[S] / sum(fl), 1), model = round(100 * pred, 1))) }
