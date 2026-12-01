# THE RANKING MODEL FOR PREFERENCE FLOWS, FITTED TIME-FORWARD FOR EVERY TARGET (docs/plans/prereg-flow-ranking-model-2026-12-01.md).
#   Rscript scripts/fit_flow_ranking.R [--out=C:/night28/swung/flowshift/ranking] [--targets=wa2005,vic2006|all] [--configs=c01,c07|all]
# For each target election E (the 30 Nov framework's targets: elections with 3 or more earlier elections in the
# transfer files) and each of the prereg's 11 settings, fits R/flow_ranking.R on exclusions and Senate ballots dated
# BEFORE E's polling day, and writes the predicted split of every exclusion event of E:
#   <out>/pred-<E>.csv    config, election, seat, round, from, to, p     (scored by scripts/flow_ranking_score.py)
#   <out>/fits-<E>.csv    config, from, group, share (pi), class, worth (mu + delta), gamma
#   <out>/vic2026.csv     the four cells Pete measured on 28 Nov 2026, from a fit on everything before that day
#                         (written with --targets=all or when vic2026 is named; reported only, never fitted or scored)
# Nothing is written under output/. One file per target, so several processes can share the work by --targets.
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
t0 <- Sys.time()
arg <- function(name, default) {
  a <- grep(paste0("^--", name, "="), commandArgs(TRUE), value = TRUE)
  if (length(a)) sub(paste0("^--", name, "="), "", a[1]) else default
}
OUT <- arg("out", "C:/night28/swung/flowshift/ranking")
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
if (grepl("(^|/)output(/|$)", gsub("\\\\", "/", OUT))) stop("FRS9! refusing to write under output/")
CONFIGS <- data.table(config = sprintf("c%02d", 1:11),
                      G = c(1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 3),
                      lambda = c(0, 0, 1, 1, 0, 0, 1, 1, 4, 4, 1),
                      stage_w = c(1, 0.5, 1, 0.5, 1, 0.5, 1, 0.5, 1, 0.5, 1),
                      sen_level = 0, hl_onp = 4)
# AMENDMENT 1 (1 Dec 2026): c11 plus the Senate setting each class's One Nation level (weight sen_level) and / or a
# 2-year half-life on One Nation evidence.
CONFIGS <- rbind(CONFIGS, data.table(config = sprintf("d%d", 1:5), G = 3, lambda = 1, stage_w = 1,
                                     sen_level = c(1, 4, 16, 0, 4), hl_onp = c(4, 4, 4, 2, 2)))
CONFIGS[, sen_own := 0]
# AMENDMENT 2 (1 Dec 2026): d2 plus One Nation voters' own Labor / Greens v Coalition level from their Senate papers.
CONFIGS <- rbind(CONFIGS, data.table(config = sprintf("e%d", 1:3), G = 3, lambda = 1, stage_w = 1, sen_level = 4, hl_onp = 4,
                                     sen_own = c(4, 16, 64)))
cf <- arg("configs", "all")
# A partial run (--configs=e1,e2 --tag=e) writes pred-<E>-<tag>.csv and so on, beside the full files, never over them.
TAG <- if (cf == "all") "" else paste0("-", arg("tag", stop("FRS9! --configs needs --tag=<name>: a partial run must not overwrite the full files")))
if (cf != "all") CONFIGS <- CONFIGS[CONFIGS$config %in% strsplit(cf, ",")[[1]]]
stopifnot(nrow(CONFIGS) > 0)

ev <- auspol:::flow_ranking_events_all()
sen <- auspol:::flow_ranking_senate()
el <- unique(data.frame(election = ev$key$election, day = ev$day))
el <- el[order(el$day, el$election), ]
n_before <- vapply(seq_len(nrow(el)), function(i) sum(el$day < el$day[i]), 0L)
TARGETS <- el$election[n_before >= 3L]
cat(sprintf("FRS1 events %d over %d elections; %d targets %s to %s; Senate rows %d over %s | %.0f s\n", nrow(ev$V), nrow(el),
            length(TARGETS), TARGETS[1], TARGETS[length(TARGETS)], nrow(sen), paste(sort(unique(sen$election)), collapse = ", "),
            as.numeric(difftime(Sys.time(), t0, units = "secs"))))
stopifnot(nrow(ev$V) > 9000, length(TARGETS) == 29L)
tg <- arg("targets", "all")
want <- if (tg == "all") c(TARGETS, "vic2026") else strsplit(tg, ",")[[1]]
bad <- setdiff(want, c(TARGETS, "vic2026"))
if (length(bad)) stop("FRS9! not a target: ", paste(bad, collapse = ", "))

fit_rows <- function(fit, config) rbindlist(lapply(names(fit$by_from), function(X) {
  b <- fit$by_from[[X]]
  rbindlist(lapply(seq_along(b$pi), function(g) data.table(config = config, from = X, group = g, share = b$pi[g], class = fit$classes,
                                                           worth = b$mu + b$delta[g, ], gamma = b$gamma,
                                                           n_events = b$n_events, sen_ballots = b$sen_ballots, convergence = b$convergence)))
}))

for (E in want) {
  t1 <- Sys.time()
  day <- auspol:::.fc_dates(E)
  cut <- auspol:::flow_ranking_before(ev, sen, day)
  i <- which(ev$key$election == E)
  if (E != "vic2026" && !length(i)) stop("FRS9! no events for target ", E)
  preds <- list(); fits <- list(); vic <- list()
  for (r in seq_len(nrow(CONFIGS))) {
    cfg <- CONFIGS[r]
    fit <- auspol:::flow_ranking_fit(cut$ev, cut$senate, E, G = cfg$G, lambda = cfg$lambda, stage_w = cfg$stage_w,
                                     sen_level = cfg$sen_level, hl_onp = cfg$hl_onp, sen_own = cfg$sen_own)
    conv <- vapply(fit$by_from, function(b) b$convergence, 0L)
    if (any(conv != 0L, na.rm = TRUE)) cat(sprintf("FRS2! %s %s: optimiser code %s for %s\n", E, cfg$config,
                                                   paste(conv[which(conv != 0L)], collapse = ","), paste(names(conv)[which(conv != 0L)], collapse = ",")))
    fits[[r]] <- fit_rows(fit, cfg$config)
    if (length(i)) {
      M <- ev$V[i, , drop = FALSE] > 0
      P <- auspol:::flow_ranking_predict_mask(fit, ev$key$from[i], M)
      idx <- which(M, arr.ind = TRUE)
      preds[[r]] <- data.table(config = cfg$config, election = E, seat = ev$key$seat[i][idx[, 1]], round = ev$key$round[i][idx[, 1]],
                               from = ev$key$from[i][idx[, 1]], to = colnames(P)[idx[, 2]], p = P[idx])
    }
    if (E == "vic2026") {
      cells <- list(c("ALP", "LNP", "ONP", "LNP"), c("GRN", "LNP", "ONP", "LNP"), c("LNP", "ALP", "ONP", "ALP"), c("ONP", "ALP", "LNP", "ALP"))
      vic[[r]] <- rbindlist(lapply(cells, function(z) data.table(
        config = cfg$config, from = z[1], surv = paste(z[2:3], collapse = "+"), to = z[4],
        p = auspol:::flow_ranking_predict(fit, z[1], z[2:3])[[z[4]]], senate_used = paste(fit$senate_used, collapse = "+"),
        senate_level = { sl <- fit$by_from[[z[1]]]$sen_level; if (is.null(sl) || !z[4] %in% names(sl)) NA_real_ else sl[[z[4]]] })))
    }
  }
  if (length(preds)) fwrite(rbindlist(preds), file.path(OUT, sprintf("pred-%s%s.csv", E, TAG)))
  fwrite(rbindlist(fits), file.path(OUT, sprintf("fits-%s%s.csv", E, TAG)))
  if (length(vic)) fwrite(rbindlist(vic), file.path(OUT, sprintf("vic2026%s.csv", TAG)))
  cat(sprintf("FRS3 %-8s %5d events to predict, %5d earlier events, %d Senate elections before it, %d settings | %.0f s (total %.0f s)\n",
              E, length(i), nrow(cut$ev$V), length(unique(cut$senate$election)), nrow(CONFIGS),
              as.numeric(difftime(Sys.time(), t1, units = "secs")), as.numeric(difftime(Sys.time(), t0, units = "secs"))))
}
cat(sprintf("FRS4 done: %d target(s) written to %s\n", length(want), OUT))
