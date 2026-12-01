# PUBLISHED v SENATE-FIXED CELLS (Pete, 1 Dec 2026): every final-two and four-into-three cell with AUSPOL_ONP_FLOW_SENATE
# off (published) and on, rebuilt from the untouched polling-day state as rerun_senate_flow.R does. Found the anchor
# reached only per-seat cells (fallback tables untouched).
#   Rscript scripts/night_side/what_swung/with_fix_cells.R
options(auspol.root = normalizePath(".")); suppressMessages({ library(data.table); library(jsonlite); devtools::load_all(quiet = TRUE) })
source("scripts/published_flags.R")
st <- readRDS("C:/night28/replay70/orig/night-state-vic-2026.rds"); seats <- rownames(st$shares)
build <- function(sw) { Sys.setenv(AUSPOL_ONP_FLOW_SENATE = sw); apply_published_flags()
  cat("WF0 AUSPOL_ONP_FLOW_SENATE =", Sys.getenv("AUSPOL_ONP_FLOW_SENATE"), "\n")
  ov <- xgb_flow_conditional_override_for(st$shares, "vic2026", "vic2022", "vic"); htv_flow_override(ov, st$fm, "vic2026", seats) }
ov1 <- build("1")
raw <- fread("C:/night28/swung/booth-raw-vic2026.csv"); fp <- raw[, .(v = sum(as.numeric(votes))), by = .(district, kls)]
nk <- function(x) gsub("[^a-z0-9]", "", tolower(x))
getcell <- function(ov, s, k) { v <- ov[[s]][[k]]; src <- "seat"
  if (!is.numeric(v)) { v <- st$fm$conditional[[k]]; src <- "table" }
  if (!is.numeric(v)) { v <- st$fm$superset[[k]]; src <- "superset" }
  if (!is.numeric(v)) { p <- st$fm$pooled[[sub("[|].*", "", k)]]; v <- p; src <- "pooled" }
  list(v = v, src = src) }
share <- function(c, A, S) { v <- c$v[S]; if (any(is.na(v))) return(NA_real_); v[[A]] / sum(v) }
tot <- fromJSON("C:/night28/tcpcheck/tcp-seat-totals.json", simplifyVector = FALSE)$seats
rows <- list()
for (s in names(tot)) { t <- tot[[s]]; if (length(t) != 2) next
  pr <- sort(c(t[[1]]$party_class, t[[2]]$party_class)); if (!all(pr %in% c("ALP", "LNP", "GRN", "ONP")) || pr[1] == pr[2]) next
  A <- pr[1]; B <- pr[2]; f <- fp[nk(district) == nk(s)]; sh <- setNames(f$v / sum(f$v), f$kls)
  sname <- seats[match(nk(s), nk(seats))]; if (is.na(sname)) next
  for (x in setdiff(names(sh), pr)) { k <- paste0(x, "|", A, "+", B)
    c0 <- getcell(st$htv_ov, sname, k); c1 <- getcell(ov1, sname, k)
    rows[[length(rows) + 1]] <- data.table(pair = paste(A, "v", B), from = x, seat = s, w = sh[[x]], m0 = share(c0, A, pr), m1 = share(c1, A, pr), src = c1$src) } }
R <- rbindlist(rows); R[from == "OTH_RIGHT", from := "OTH"]
cat("\nFINAL TWO: share of each party's votes reaching the first-named finalist (vote-weighted over seats counting that pair)\n")
print(R[, .(seats = uniqueN(seat), published = round(100 * weighted.mean(m0, w, na.rm = TRUE), 1), with_fix = round(100 * weighted.mean(m1, w, na.rm = TRUE), 1),
            cells_own = paste0(round(100 * mean(src == "seat")), "%")), by = .(pair, from)][order(pair, from)])
cat("\nFOUR INTO THREE (all 88 seats, weighted by the excluded party's vote)\n")
P <- c("ALP", "GRN", "LNP", "ONP"); o <- list()
for (x in P) { S <- sort(setdiff(P, x)); k <- paste0(x, "|", paste(S, collapse = "+"))
  for (sname in seats) { w <- fp[nk(district) == nk(sname) & kls == x, sum(v)]; if (!length(w) || w <= 0) next
    c0 <- getcell(st$htv_ov, sname, k); c1 <- getcell(ov1, sname, k)
    for (p in S) o[[length(o) + 1]] <- data.table(excluded = x, to = p, w = w, m0 = share(c0, p, S), m1 = share(c1, p, S), src = c1$src) } }
O <- rbindlist(o)
print(O[, .(published = round(100 * weighted.mean(m0, w), 1), with_fix = round(100 * weighted.mean(m1, w), 1), src = names(sort(-table(src)))[1]), by = .(excluded, to)])
