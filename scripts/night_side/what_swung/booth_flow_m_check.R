# Is the scorer's M (booth_flow_score.R) the model's own booth path? Calls night_tcp_obs() on one parsed snapshot with
# ORACLE post (each seat's latest first-preference shares by class) and compares share_a with the scorer's M.
#   Rscript scripts/night_side/what_swung/booth_flow_m_check.R <parse_dir> [stamp=20261130_200255]
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); pkgload::load_all(".", compile = FALSE, quiet = TRUE) })
a <- commandArgs(trailingOnly = TRUE); dir <- a[1]
Sys.unsetenv("NIGHT_TCP_SEAT_TOTALS")
stamps <- sort(sub("^fp-(.*)\\.csv$", "\\1", list.files(dir, pattern = "^fp-.*csv$"))); LAST <- tail(stamps, 1)
FL <- fread(file.path(dir, paste0("fp-", LAST, ".csv")))
# post over the TRUTH units only (units with a latest two-candidate count), the same votes the scorer's truth covers:
# where the latest 2CP covers part of a seat (Melbourne: about 4,900 votes), a whole-seat post predicts something else
TLu <- fread(file.path(dir, paste0("tcp-", LAST, ".csv")))[votes > 0, unique(paste(district, vote_type, booth))]
FL <- FL[paste(district, booth_type, booth) %in% TLu]
post_dt <- FL[, list(v = sum(votes)), by = list(district, cls)][, p := 100 * v / sum(v), by = district]
post <- as.matrix(dcast(post_dt, district ~ cls, value.var = "p", fill = 0), rownames = "district")
late <- c("absent", "provisional", "marked_as_voted", "marked as voted")
model_obs <- function(st) {
  F <- fread(file.path(dir, paste0("fp-", st, ".csv"))); Tt <- fread(file.path(dir, paste0("tcp-", st, ".csv")))
  F <- F[!booth_type %in% late]; Tt <- Tt[!vote_type %in% late]     # the live loop reads include_late = FALSE
  F[, unit := ifelse(booth_type == "ordinary", booth, gsub("[^a-z]+", "_", tolower(booth_type)))]
  uu <- unique(F[votes > 0, list(district, unit)]); units <- split(uu$unit, uu$district)
  o <- suppressMessages(night_tcp_obs(Tt[, list(district, booth, vote_type, party_raw, votes)], F[, list(district, booth, booth_type, party, votes, candidate)], units, post))
  o[, stamp := st]; o }
ALL <- rbindlist(lapply(head(stamps, -1), model_obs))
SA <- fread(file.path(dir, "score-pages.csv"))
XA <- merge(ALL[, list(stamp, district = seat, a, Mm = share_a)], SA, by = c("stamp", "district")); XA <- XA[a == sub("\\|.*$", "", pair)]
XA[, e_Mm := 100 * (Mm - truth)]
cse <- function(x, cl) { n <- length(x); m <- mean(x); s <- tapply(x - m, cl, sum); sqrt(sum(s^2)) / n }
frozen <- c("20261128_212830", "20261128_225924", "20261129_075732", "20261129_195856", "20261130_080313")
for (lab in c("prereg schedule", "frozen dups removed")) { Z <- if (lab == "prereg schedule") XA else XA[!stamp %in% frozen]
  cat(sprintf("BMC2 pages, %s: night_tcp_obs() itself (Mm) as the baseline, %d seat-snapshots, %d seats\n", lab, nrow(Z), uniqueN(Z$district)))
  for (bb in c("<30", "30-60", "60-85", "85+", "pooled")) { x <- if (bb == "pooled") Z else Z[bin == bb]; if (!nrow(x)) next
    cat(sprintf("  %-6s seat-snaps %3d MAE Mm %.3f M %.3f | arm minus Mm: %s\n", bb, nrow(x), mean(abs(x$e_Mm)), mean(abs(x$e_M)),
      paste(vapply(c("A0", "A1", "B", "C", "D"), function(k) { dd <- abs(x[[paste0("e_", k)]]) - abs(x$e_Mm); sprintf("%s %+.3f (%.3f)", k, mean(dd), cse(dd, x$district)) }, ""), collapse = "; "))) } }
st <- "20261130_200255"; obs <- ALL[stamp == st]
S <- SA[stamp == st]
X <- merge(obs[, list(district = seat, a, share_a_model = share_a)], S[, list(district, pair, M, A0)], by = "district")
X[, a_scorer := sub("\\|.*$", "", pair)]
X <- X[a == a_scorer]
X[, diff := 100 * (M - share_a_model)]
cat(sprintf("BMC1 %s: %d seats matched | scorer M minus night_tcp_obs share_a, points: mean %+.3f, mean |diff| %.3f, max |diff| %.3f\n",
            st, nrow(X), mean(X$diff), mean(abs(X$diff)), max(abs(X$diff))))
print(X[order(-abs(diff))][1:8, list(district, pair, share_a_model = round(100 * share_a_model, 2), M = round(100 * M, 2), A0 = round(100 * A0, 2), diff = round(diff, 3))])
