# What history says about the Coalition's share of the Coalition + One Nation part of a preference flow, by excluded
# party and by how many candidates were still in (Pete, 30 Nov 2026: "do we have numbers to show 70/30 is fair").
#   Rscript scripts/night_side/what_swung/flow_lnp_onp_evidence.R  ->  C:/night28/swung/flow-lnp-onp-evidence.csv
# Reads the pre-election state's conditional flow table (past full distributions) and its coverage (contests, votes).
st <- readRDS("C:/night28/replay70/orig/night-state-vic-2026.rds"); fm <- st$fm; cv <- as.data.frame(fm$coverage); rows <- list()
for (k in names(fm$conditional)) { v <- fm$conditional[[k]]; if (!is.numeric(v) || !all(c("LNP", "ONP") %in% names(v))) next
  h <- cv[cv$cell == k, ]; if (!nrow(h)) next
  rows[[length(rows) + 1]] <- data.frame(cell = k, from = sub("[|].*", "", k), survivors = length(v), contests = h$n[1], votes = h$votes[1], lnp = v[["LNP"]], onp = v[["ONP"]], pair_part = (v[["LNP"]] + v[["ONP"]]) / sum(v), lnp_share = v[["LNP"]] / (v[["LNP"]] + v[["ONP"]])) }
R <- do.call(rbind, rows); R$pv <- R$votes * R$pair_part   # votes that went to one of the two
write.csv(R, "C:/night28/swung/flow-lnp-onp-evidence.csv", row.names = FALSE)
cat("FE1 cells with both surviving:", nrow(R), "| contests", sum(R$contests), "| votes excluded", format(sum(R$votes), big.mark = ","), "| of which to one of the two", format(round(sum(R$pv)), big.mark = ","), "\n")
agg <- function(d) data.frame(cells = nrow(d), contests = sum(d$contests), votes_to_the_two = round(sum(d$pv)), coalition_share = round(100 * sum(d$lnp_share * d$pv) / sum(d$pv), 1))
cat("FE2 all cells:\n"); print(agg(R), row.names = FALSE)
cat("FE3 by excluded party:\n"); print(do.call(rbind, lapply(split(R, R$from), function(d) cbind(from = d$from[1], agg(d)))), row.names = FALSE)
cat("FE4 by candidates still in (2 = the final two):\n"); print(do.call(rbind, lapply(split(R, pmin(R$survivors, 4)), function(d) cbind(still_in = if (d$survivors[1] >= 4) "4 or more" else as.character(d$survivors[1]), agg(d)))), row.names = FALSE)
cat("FE5 by excluded party, more than two still in only:\n"); M <- R[R$survivors > 2, ]; print(do.call(rbind, lapply(split(M, M$from), function(d) cbind(from = d$from[1], agg(d)))), row.names = FALSE)
cat("FE6 the biggest cells:\n"); o <- R[order(-R$pv), ][1:12, ]; print(data.frame(cell = o$cell, contests = o$contests, votes_to_the_two = round(o$pv), coalition_share = round(100 * o$lnp_share, 1)), row.names = FALSE)
