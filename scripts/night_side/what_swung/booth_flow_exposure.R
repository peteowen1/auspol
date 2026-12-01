# Where each booth-level arm actually changed a flow (the prereg's NOT TESTED clause), per design and counted-% bin.
#   Rscript scripts/night_side/what_swung/booth_flow_exposure.R <dir holding score-pages.csv and score-masked.csv>
suppressMessages(library(data.table))
d <- commandArgs(trailingOnly = TRUE)[1]
for (ds in c("pages", "masked")) {
  R <- fread(file.path(d, sprintf("score-%s.csv", ds)))
  E <- R[, list(seat_snaps = .N, B_acts = sum(chB > 1e-4), B_unseen_votes = sum(unseen_votes[chB > 1e-4]), C_acts = sum(chC > 1e-4),
                C_unseen_votes = sum(unseen_votes[chC > 1e-4]), with_unseen_booths = sum(n_unseen_ord > 0),
                mean_B_flow_change = round(mean(chB), 4), mean_C_flow_change = round(mean(chC), 4)), by = bin][order(bin)]
  cat(sprintf("EXP %s: seat-snapshots where B / C changed an unseen vote's flow by more than 0.0001 (mean change in flow units, unseen-vote weighted)\n", ds))
  print(E)
}
