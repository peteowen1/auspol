# First preferences counted ONLY at the voting centres that also have a two-candidate count, per seat and saved fetch,
# for the shift replay (shift_replay.py). Before seat totals existed (to 10:29pm 28 Nov) the two-candidate share came
# from those centres only, while the replay's first preferences came from every counted centre: two different sets of
# voters, which made the early shift look surer than it was (plan, step 3 fault).
#   Rscript scripts/night_side/what_swung/booth_matched.R [last stamp=20261128_223000]
#     -> C:/night28/swung/flowshift/matched/<stamp>.csv: district, kls (first-preference class), fp_votes, tcp_a, tcp_b,
#        tcp_a_votes, tcp_b_votes, centres  (resumable: a fetch already written is skipped)
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
a <- commandArgs(trailingOnly = TRUE); LAST <- if (length(a)) a[1] else "20261128_223000"
out <- "C:/night28/swung/flowshift/matched"; dir.create(out, showWarnings = FALSE, recursive = TRUE)
places <- fread("external/reference/vec/2026/voting-locations/places-2026.csv")
snaps <- sort(dirname(Sys.glob("C:/night28/web/*/DONE"))); snaps <- snaps[basename(snaps) <= LAST]
cat("BM0 fetches to parse:", length(snaps), "\n"); t0 <- proc.time()[["elapsed"]]; k <- 0L
for (sn in snaps) {
  st <- basename(sn); f <- file.path(out, paste0(st, ".csv")); if (file.exists(f)) next
  r <- tryCatch({
    w <- suppressMessages(night_web_read(sn)); conv <- suppressMessages(vec_web_booth_table(w$fp, w$tcp, places = places))
    L <- as.data.table(conv$live); L[is.na(votes), votes := 0L]; L[, kls := classify_party(party)]
    Tc <- as.data.table(conv$tcp); Tc[is.na(votes), votes := 0L]
    if (!nrow(Tc) || sum(Tc$votes) == 0) { fwrite(data.table(district = character(), kls = character()), f); 0 } else {
      cls <- unique(L[, .(district, candidate, kls)])                    # a candidate's class from the first-preference page
      Tc <- cls[Tc, on = c("district", "candidate")]
      if (anyNA(Tc$kls)) Tc[is.na(kls), kls := classify_party(party_raw)]
      bt <- Tc[, .(tv = sum(votes)), by = .(district, booth, vote_type)][tv > 0]
      setnames(bt, "vote_type", "booth_type")
      Lm <- L[bt, on = c("district", "booth", "booth_type"), nomatch = 0L]
      fpm <- Lm[, .(fp_votes = sum(votes)), by = .(district, kls)]
      Tm <- Tc[bt[, .(district, booth, vote_type = booth_type)], on = c("district", "booth", "vote_type"), nomatch = 0L]
      pr <- Tm[, .(v = sum(votes)), by = .(district, kls)][order(district, -v)]
      pr <- pr[, .(tcp_a = kls[1], tcp_b = kls[2], tcp_a_votes = v[1], tcp_b_votes = v[2]), by = district]
      ce <- bt[, .(centres = .N), by = district]
      res <- pr[ce, on = "district"][fpm, on = "district", nomatch = 0L]; res[, stamp := st]
      fwrite(res, paste0(f, ".tmp")); file.rename(paste0(f, ".tmp"), f); uniqueN(res$district) }
  }, error = function(e) { cat("BM1!", st, conditionMessage(e), "\n"); NA })
  k <- k + 1L; if (k %% 5L == 1L) cat(sprintf("BM2 %s: %s seats with a matched count | %.0f s each\n", st, r, (proc.time()[["elapsed"]] - t0) / k))
}
cat("BM3 done:", length(list.files(out, pattern = "csv$")), "files\n")
