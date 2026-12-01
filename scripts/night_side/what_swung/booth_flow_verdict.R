# Decision-rule verdicts for the booth flow test (docs/reviews/booth-flow-projection-2026-12-02.md): pooled better than
# the baseline by more than 1 SE (clustered on seat) and no counted-% bin worse by more than 1 SE.
#   Rscript scripts/night_side/what_swung/booth_flow_verdict.R <dir holding score-pages.csv and score-masked.csv>
suppressMessages(library(data.table))
d <- commandArgs(trailingOnly = TRUE)[1]
cse <- function(x, cl) { n <- length(x); m <- mean(x); s <- tapply(x - m, cl, sum); sqrt(sum(s^2)) / n }
frozen <- c("20261128_212830", "20261128_225924", "20261129_075732", "20261129_195856", "20261130_080313")
verdict <- function(R, base, lab) {
  for (k in setdiff(c("M", "A0", "A1", "B", "C", "D"), base)) {
    dd <- abs(R[[paste0("e_", k)]]) - abs(R[[paste0("e_", base)]])
    pm <- mean(dd); ps <- cse(dd, R$district)
    bins <- R[, list(m = mean(abs(get(paste0("e_", k))) - abs(get(paste0("e_", base))))), by = bin]
    bs <- vapply(bins$bin, function(b) { x <- R[bin == b]; cse(abs(x[[paste0("e_", k)]]) - abs(x[[paste0("e_", base)]]), x$district) }, 0)
    worse <- bins$bin[bins$m > bs]
    cat(sprintf("%-28s %-2s vs %-2s pooled %+.3f (SE %.3f) | bins worse by >1 SE: %-12s | %s\n", lab, k, base, pm, ps,
                if (length(worse)) paste(worse, collapse = ",") else "none", if (pm < -ps && !length(worse)) "PASSES" else "fails"))
  }
}
Rm <- fread(file.path(d, "score-masked.csv")); Rp <- fread(file.path(d, "score-pages.csv")); Rpd <- Rp[!stamp %in% frozen]
for (base in c("A1", "M")) { verdict(Rp, base, "pages (prereg schedule)"); verdict(Rpd, base, "pages, frozen dups removed"); verdict(Rm, base, "masked replay") }
