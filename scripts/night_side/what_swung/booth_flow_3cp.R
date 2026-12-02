# BOOTH-LEVEL FLOW PROJECTION TEST, three-candidate half (2 Dec 2026, docs/plans/prereg-booth-flow-projection-2026-12-02.md).
# TWO SEATS (Ivanhoe, Williamstown): description, not a decision. Truth: the VEC 3CP workbook units
# (C:/night28/3cp-booths-vic2026.json). Seen order: when each unit's first preferences first appeared (booth-seen.csv);
# the 3CP recount's own order is not archived. At each checkpoint (units seen up to 15%, 30% ... of the seat's votes)
# predict the seat's 3CP shares from the seen units' split of the others' votes:
#   A0 one seat-wide split; B by vote type (the type's own split shrunk toward A0); C neighbour (kernel on the unit's
#   three first-preference shares, residual shrunk). Then 3CP -> 2CP: the third's votes split between the last two as
#   the seen units' 2CP pages show (latest by-booth 2CP), against the latest 2CP. Codes B3C0-B3C6.
#   Rscript scripts/night_side/what_swung/booth_flow_3cp.R <parse_dir>
suppressMessages({ library(data.table); library(jsonlite) })
dir <- commandArgs(trailingOnly = TRUE)[1]
J <- fromJSON("C:/night28/3cp-booths-vic2026.json", simplifyVector = FALSE)
seen <- fread("C:/night28/booth-seen.csv"); seen[, c("district", "type", "booth") := tstrsplit(k, "|", fixed = TRUE)]
nk <- function(x) gsub("[^a-z0-9]+", "", tolower(x))
LAST <- tail(sort(sub("^tcp-(.*)\\.csv$", "\\1", list.files(dir, pattern = "^tcp-.*csv$"))), 1)
TL <- fread(file.path(dir, paste0("tcp-", LAST, ".csv")))
cat(sprintf("B3C0 3CP workbook built %s | latest 2CP snapshot %s\n", J$built_at, LAST))
for (sd in names(J$seats)) {
  S <- J$seats[[sd]]; cands <- vapply(S$candidates, function(z) z$party, ""); cat(sprintf("\nB3C1 %s: workbook print %s, %s votes, third out %s, candidates %s\n", sd, S$print_time, format(S$votes, big.mark = ","), S$third_out, paste(cands, collapse = "/")))
  U <- rbindlist(lapply(S$units, function(u) data.table(unit = u$unit, type = u$type, cand = names(u$fp), fp = unlist(u$fp), flow = unlist(u$flow)[names(u$fp)])))
  W <- dcast(U, unit + type ~ cand, value.var = c("fp", "flow"))
  W[, others := rowSums(.SD), .SDcols = paste0("flow_", cands)]; W[, votes := others + rowSums(.SD), .SDcols = paste0("fp_", cands)]
  # join to first-seen times: ordinary booths by name, other types by type (all units of a non-ordinary type share the type's first time unless named)
  sS <- seen[district == sd]
  # an ordinary booth is seen when it first appears; a PILE (postal, early centre, absent) only when it stopped
  # changing (last_changed), so its final split is never credited to its first batch (review 2 Dec: that leaked)
  sS[, seen_at := ifelse(type == "ordinary", first_seen, last_changed)]
  W[, first_seen := sS$seen_at[match(paste(type, nk(unit)), paste(sS$type, nk(sS$booth)))]]
  miss <- W[is.na(first_seen)]
  if (nrow(miss)) { # second pass: non-ordinary units by type alone (earliest unit of that type)
    ft <- sS[, list(fs = max(seen_at)), by = type]; W[is.na(first_seen), first_seen := ft$fs[match(type, ft$type)]] }
  cat(sprintf("B3C2 %s: %d workbook units, %d joined by name, %d by type only (%s), %d unjoined; others' votes %s of %s\n", sd, nrow(W), nrow(W) - nrow(miss),
              sum(!is.na(W$first_seen)) - (nrow(W) - nrow(miss)), paste(head(miss$unit, 6), collapse = "; "), sum(is.na(W$first_seen)),
              format(sum(W$others), big.mark = ","), format(sum(W$votes), big.mark = ",")))
  W <- W[!is.na(first_seen) & votes > 0]; setorder(W, first_seen, unit)
  tot <- colSums(W[, paste0("fp_", cands), with = FALSE]) + colSums(W[, paste0("flow_", cands), with = FALSE]); truth <- tot / sum(tot)
  P <- as.matrix(W[, paste0("flow_", cands), with = FALSE]) / pmax(W$others, 1)          # each unit's split of the others
  Fs <- as.matrix(W[, paste0("fp_", cands), with = FALSE]) / W$votes                       # first-preference profile
  cum <- cumsum(W$votes) / sum(W$votes)
  # 2CP truth (latest by-booth 2CP) and the last two
  T2 <- TL[district == sd & votes > 0]
  FLs <- fread(file.path(dir, paste0("fp-", LAST, ".csv")))[district == sd]
  cat(sprintf("B3C2 %s: workbook votes %s v latest first-preference formal votes %s (workbook printed earlier; joined units only: %s)\n", sd,
              format(S$votes, big.mark = ","), format(sum(FLs$votes), big.mark = ","), format(sum(W$votes), big.mark = ",")))
  pr2 <- T2[, list(v = sum(votes)), by = party_raw][order(-v)]
  cat(sprintf("B3C3 %s 3CP truth: %s | latest 2CP pair: %s\n", sd, paste(sprintf("%s %.2f", cands, 100 * truth), collapse = ", "),
              paste(sprintf("%s %.2f", pr2$party_raw, 100 * pr2$v / sum(pr2$v)), collapse = " v ")))
  res <- list()
  for (cp in c(0.15, 0.30, 0.45, 0.60, 0.70, 0.80, 0.90)) {
    k <- max(which(cum <= cp)); if (!is.finite(k) || k < 2) next
    sn <- seq_len(k); un <- setdiff(seq_len(nrow(W)), sn); w <- W$others[sn]
    a0 <- colSums(P[sn, , drop = FALSE] * w) / sum(w)
    # B: per type, the type's pooled split shrunk toward A0 (tau^2 between types less sampling, per candidate)
    tyS <- W$type[sn]; tys <- unique(tyS)
    tm <- t(vapply(tys, function(t) { i <- sn[tyS == t]; colSums(P[i, , drop = FALSE] * W$others[i]) / sum(W$others[i]) }, a0))
    tn <- vapply(tys, function(t) sum(W$others[sn][tyS == t]), 0)
    se2 <- outer(1 / tn, a0 * (1 - a0))
    tau2 <- if (length(tys) >= 2) pmax(0, apply(tm, 2, var) - colMeans(se2)) else rep(0, length(a0))
    shr <- function(t) { if (!t %in% tys) return(a0); j <- match(t, tys); wgt <- ifelse(tau2 > 0, tau2 / (tau2 + se2[j, ]), 0); a0 + wgt * (tm[j, ] - a0) }
    # C: neighbour residual on the first-preference profile (h = 10 points)
    rs <- sweep(P[sn, , drop = FALSE], 2, a0); s2 <- outer(1 / pmax(w, 1), a0 * (1 - a0))
    tauC <- pmax(0, colSums(rs^2 * w) / sum(w) - colSums(s2 * w) / sum(w))
    pred <- function(arm) {
      sp <- matrix(a0, length(un), length(a0), byrow = TRUE)
      if (arm %in% c("B")) sp <- t(vapply(W$type[un], shr, a0))
      if (arm == "C" && length(un)) {
        D2 <- matrix(0, length(un), length(sn)); for (c0 in seq_along(cands)) D2 <- D2 + outer(100 * Fs[un, c0], 100 * Fs[sn, c0], "-")^2
        K <- exp(-D2 / 200) * matrix(w, length(un), length(sn), byrow = TRUE); ks <- pmax(rowSums(K), 1e-9)
        rb <- (K %*% rs) / ks; vb <- (K^2 %*% s2) / ks^2
        sp <- sp + rb * sweep(1 / (1 + sweep(vb, 2, pmax(tauC, 1e-12), "/")), 2, as.numeric(tauC > 0), "*")
        sp <- pmax(sp, 0); sp <- sp / rowSums(sp)
      }
      seen_tot <- colSums(W[sn, paste0("fp_", cands), with = FALSE]) + colSums(W[sn, paste0("flow_", cands), with = FALSE])
      un_tot <- colSums(W[un, paste0("fp_", cands), with = FALSE]) + colSums(sp * W$others[un])
      x <- seen_tot + un_tot; x / sum(x)
    }
    for (arm in c("A0", "B", "C")) { p <- pred(arm)
      res[[length(res) + 1]] <- data.table(seat = sd, counted = round(cum[k], 3), units_seen = k, arm = arm, unseen_votes = sum(W$votes[un]),
        mae_3cp = round(100 * mean(abs(p - truth)), 3), third = cands[which.min(p)], third_true = cands[which.min(truth)],
        gap_23 = round(100 * (sort(p)[2] - sort(p)[1]), 2)) }
  }
  print(unique(rbindlist(res)))
  # 3CP -> 2CP needs a by-booth 2CP count between the 3CP's top two; the VEC's page holds its election-night indicative
  # pair (or nothing), so this half has no truth unless the pair printed in B3C3 IS the top two
  cat(sprintf("B3C4 %s 3CP top two: %s | latest by-booth 2CP pair: %s -> 3CP-to-2CP half %s\n", sd, paste(cands[order(-truth)][1:2], collapse = " v "),
              if (nrow(pr2)) paste(pr2$party_raw, collapse = " v ") else "none published",
              "scoreable only if these are the same two (checked by eye: see report)"))
}
