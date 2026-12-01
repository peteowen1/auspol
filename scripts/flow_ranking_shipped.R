# THE SHIPPED FLOWS AT EVERY REAL EXCLUSION, for the ranking model's comparison (prereg amendment 1, Pete 1 Dec 2026:
# "report ... against the SHIPPED config ... not only the cell-table incumbent").
#   Rscript scripts/flow_ranking_shipped.R [--out=C:/night28/swung/flowshift/ranking] [--targets=vic2022,sa2026|all] [--vic-state=C:/night28/night-state-vic-2026.rds]
# For each election with a shipped per-seat flow model (output/xgb-flows-v1-tf2-asat-<election>.model), under the
# configuration scripts/published_flags.R runs (trees + One Nation calibration + Senate anchor; every AUSPOL_* switch
# left unset takes its published value), predicts the split at every exclusion event of the ranking framework
# (R/flow_ranking.R flow_ranking_events_all()):
#   the seat's own cell from xgb_flow_conditional_override_for(), fed the seat's ACTUAL first preferences
#   (output/pooled-sharedetail.csv; the method of scripts/score_flows_oracle.R), else the time-forward lookup table
#   (build_flow_matrix() over earlier elections' transfers): exact cell, superset, pairwise, pooled, the simulator's order.
# NOT included: the how-to-vote card step and federal seat-flow persistence (they act after this function, per seat).
# Writes <out>/shipped-<election>.csv (election, seat, round, from, to, p, source); raw shares, no smoothing (the
# scorer applies the simulator's 0.15 to every arm alike). Reads output/, writes nothing there.
# With --vic-state: the same shipped cells for Victoria 2026 from that file's pre-election first preferences, mean
# over seats, to <out>/shipped-vic2026.csv (reported only).
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
source("scripts/published_flags.R")
arg <- function(name, default) {
  a <- grep(paste0("^--", name, "="), commandArgs(TRUE), value = TRUE)
  if (length(a)) sub(paste0("^--", name, "="), "", a[1]) else default
}
OUT <- arg("out", "C:/night28/swung/flowshift/ranking")
if (grepl("(^|/)output(/|$)", gsub("\\\\", "/", OUT))) stop("FRH9! refusing to write under output/")
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
set_now <- apply_published_flags()
cat(sprintf("FRH1 published configuration applied to %d unset switches; flows: XGB_FLOWS=%s TF=%s tag=%s ONP_FLOW_CAL=%s ONP_FLOW_SENATE=%s SENATE_COND=%s SENATE_SHARED=%s TCP_HIST=%s FLOW_RANKING=%s\n",
            length(set_now), Sys.getenv("AUSPOL_XGB_FLOWS"), Sys.getenv("AUSPOL_FLOW_TF"), Sys.getenv("AUSPOL_FLOW_MODEL_TAG"),
            Sys.getenv("AUSPOL_ONP_FLOW_CAL"), Sys.getenv("AUSPOL_ONP_FLOW_SENATE"), Sys.getenv("AUSPOL_ONP_FLOW_SENATE_COND"),
            Sys.getenv("AUSPOL_ONP_FLOW_SENATE_SHARED"), Sys.getenv("AUSPOL_ONP_FLOW_TCP_HIST"), Sys.getenv("AUSPOL_FLOW_RANKING")))
stopifnot(Sys.getenv("AUSPOL_XGB_FLOWS") == "1", Sys.getenv("AUSPOL_ONP_FLOW_SENATE") == "1", Sys.getenv("AUSPOL_ONP_FLOW_CAL") == "1",
          Sys.getenv("AUSPOL_FLOW_RANKING") == "0")

ev <- auspol:::flow_ranking_events_all()
CL <- colnames(ev$V)
dates <- election_dates()
SD <- fread("output/pooled-sharedetail.csv", showProgress = FALSE)
TR <- fread("output/xgb-flows-v1-features.csv", showProgress = FALSE, select = c("election", "seat", "round", "from", "to", "votes"))
RAW <- unique(TR)
mods <- list.files("output", pattern = "^xgb-flows-v1-tf2-asat-.*[.]model$")
HAVE <- sub("[.]model$", "", sub("^xgb-flows-v1-tf2-asat-", "", mods))
tg <- arg("targets", "all")
want <- intersect(if (tg == "all") HAVE else strsplit(tg, ",")[[1]], unique(ev$key$election))
want <- intersect(want, unique(SD$pair))
want <- want[order(dates[want])]
prev_of <- function(e) {
  j <- sub("[0-9]+$", "", e)
  cand <- names(dates)[startsWith(names(dates), j) & grepl("^[a-z]+[0-9]{4}$", names(dates))]
  cand <- cand[dates[cand] < dates[[e]]]
  if (!length(cand)) NA_character_ else cand[which.max(dates[cand])]
}
# one cell under the simulator's lookup order; returns shares over `surv` (sum 1) and where they came from
cell_for <- function(seat_ov, fm, from, surv) {
  key <- paste0(from, "|", paste(sort(surv), collapse = "+"))
  src <- "seat cell"; row <- if (is.null(seat_ov)) NULL else seat_ov[[key]]
  if (is.null(row)) { row <- fm$conditional[[key]]; src <- "table cell" }
  if (is.null(row)) { row <- fm$superset[[key]]; src <- "superset" }
  if (is.null(row) && length(fm$pairwise)) { row <- fm$pairwise[[from]]; src <- "pairwise" }
  if (is.null(row)) { row <- fm$pooled[[from]]; src <- "pooled" }
  w <- stats::setNames(numeric(length(surv)), surv)
  if (!is.null(row)) { r <- row[intersect(names(row), surv)]; if (length(r)) w[names(r)] <- pmax(0, r) }
  if (sum(w) <= 0) { w[] <- 1; src <- "uniform" }
  list(p = w / sum(w), src = src)
}
shipped_ov <- function(shares, e, pe, region) {
  o <- NULL
  log <- utils::capture.output(o <- xgb_flow_conditional_override_for(shares, e, pe, region))
  list(ov = o, log = log)
}
for (e in want) {
  t1 <- Sys.time()
  region <- sub("[0-9]+$", "", e); pe <- prev_of(e)
  sd_e <- SD[SD$pair == e]
  M <- dcast(sd_e, seat ~ party, value.var = "actual_share", fill = 0)
  shares <- as.matrix(M[, -1]); rownames(shares) <- M$seat
  so <- shipped_ov(shares, e, pe, region)
  if (is.null(so$ov)) stop("FRH9! no shipped per-seat flows for ", e, ": ", paste(utils::tail(so$log, 3), collapse = " | "))
  anchor <- grep("^OFS1", so$log, value = TRUE); cal <- grep("^ONC1", so$log, value = TRUE)
  past <- RAW[elections_before(RAW$election, e)]
  if (any(dates[unique(past$election)] >= dates[[e]])) stop("FRH9! a later election in the lookup table for ", e)
  fm <- build_flow_matrix(past, min_n = 3L)
  # AUSPOL_ONP_FLOW_SENATE_SHARED (shipped "1" at 8:45pm 1 Dec 2026): the Senate anchor also in the shared tables
  osh <- "shared-table anchor off"
  if (auspol:::onp_flow_senate_shared_on()) {
    lg <- utils::capture.output(fm <- auspol:::onp_anchor_matrix(fm, e, colnames(shares)))
    osh <- if (any(grepl("^OSH2", lg))) "shared-table anchor applied" else "shared-table anchor on, nothing to anchor"
  }
  nm <- normalise_seat(names(so$ov))
  i <- which(ev$key$election == e)
  out <- vector("list", length(i)); n_src <- character(length(i))
  for (j in seq_along(i)) {
    k <- i[j]; surv <- CL[ev$V[k, ] > 0]
    si <- match(normalise_seat(ev$key$seat[k]), nm)
    cf <- cell_for(if (is.na(si)) NULL else so$ov[[si]], fm, ev$key$from[k], surv)
    n_src[j] <- if (is.na(si)) paste(cf$src, "(seat not matched)") else cf$src
    out[[j]] <- data.table(election = e, seat = ev$key$seat[k], round = ev$key$round[k], from = ev$key$from[k], to = surv,
                           p = as.numeric(cf$p[surv]), source = n_src[j])
  }
  fwrite(rbindlist(out), file.path(OUT, sprintf("shipped-%s.csv", e)))
  tb <- table(n_src)
  cat(sprintf("FRH2 %-8s %4d events: %s | Senate anchor %s | calibration %s | conditioned Senate rate %s | composite history %s | %s | %.0f s\n", e, length(i),
              paste(sprintf("%s %d", names(tb), as.integer(tb)), collapse = ", "),
              if (length(anchor)) sub("^OFS1 [a-z0-9]+: ", "", substr(anchor[1], 1, 60)) else "NO OFS1 LINE",
              if (length(cal)) "applied" else "NO ONC1 LINE",
              if (any(grepl("^OSC1", so$log))) "applied" else "no OSC1 line", if (any(grepl("^OTC1", so$log))) "read" else "no OTC1 line",
              osh, as.numeric(difftime(Sys.time(), t1, units = "secs"))))
}
vs <- arg("vic-state", "")
if (nzchar(vs)) {
  st <- readRDS(vs)
  if (!identical(st$pair, "vic2026")) stop("FRH9! ", vs, " is not a vic2026 state")
  so <- shipped_ov(st$shares, "vic2026", "vic2022", "vic")
  if (is.null(so$ov)) stop("FRH9! no shipped per-seat flows for vic2026")
  fm <- build_flow_matrix(RAW, min_n = 3L)   # every transfer on file is dated before 28 Nov 2026
  if (auspol:::onp_flow_senate_shared_on()) fm <- auspol:::onp_anchor_matrix(fm, "vic2026", colnames(st$shares))
  if (any(dates[unique(RAW$election)] >= dates[["vic2026"]])) stop("FRH9! a transfer dated on or after 28 Nov 2026")
  cells <- list(c("ALP", "LNP", "ONP", "LNP"), c("GRN", "LNP", "ONP", "LNP"), c("LNP", "ALP", "ONP", "ALP"), c("ONP", "ALP", "LNP", "ALP"))
  res <- rbindlist(lapply(cells, function(z) {
    per <- lapply(seq_along(so$ov), function(si) cell_for(so$ov[[si]], fm, z[1], z[2:3]))
    v <- vapply(per, function(x) x$p[[z[4]]], 0); s <- vapply(per, function(x) x$src, "")
    data.table(from = z[1], surv = paste(z[2:3], collapse = "+"), to = z[4], p_mean = mean(v), p_min = min(v), p_max = max(v),
               seats = length(v), seat_cells = sum(s == "seat cell"))
  }))
  fwrite(res, file.path(OUT, "shipped-vic2026.csv"))
  cat("FRH3 Victoria 2026, shipped configuration, share to the last-named column `to`, mean over seats (reported only):\n"); print(res)
  cat(grep("^OFS1|^ONC1", so$log, value = TRUE), sep = "\n")
}
cat(sprintf("FRH4 done: %d election(s) written to %s\n", length(want), OUT))
