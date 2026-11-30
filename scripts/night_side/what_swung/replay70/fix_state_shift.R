# The pre-election night state with the Coalition-versus-One-Nation split MOVED BY A FIXED NUMBER OF POINTS in every
# flow where both survive, instead of set flat to 70/30 (fix_state.R). Pete, 30 Nov 2026 ~7am: "go" on replacing the
# flat 70/30 with history party by party plus the shift measured in this count.
#   Rscript scripts/night_side/what_swung/replay70/fix_state_shift.R [shift_points=27.1] [cap=0.97]
#     ->  C:/night28/replay70/night-state-shift<points>.rds
# For each flow (per-seat st$htv_ov and pooled st$fm$conditional) whose survivors include both: the Coalition's share
# of the Coalition + One Nation part becomes min(cap, history + shift/100), the part itself unchanged. So the seat and
# party differences in history are kept (Labor voters 64% -> 91%, small right parties 38% -> 65%), where 70/30 erased
# them. The shift is the one fitted to this count's Coalition v One Nation seat totals (pair-flows.json, 15 seats,
# 29 Nov 9:43pm): post-election data, which is fine for the live model and is hindsight for any replay of earlier moments.
# Assumes the final-two shift also holds at earlier exclusions; untestable until the VEC publishes the distributions.
a <- commandArgs(trailingOnly = TRUE); SHIFT <- if (length(a) >= 1) as.numeric(a[1]) else 27.1; CAP <- if (length(a) >= 2) as.numeric(a[2]) else 0.97
st <- readRDS("C:/night28/replay70/orig/night-state-vic-2026.rds")
fix <- function(v) { t <- v[["LNP"]] + v[["ONP"]]; s <- min(CAP, v[["LNP"]] / t + SHIFT / 100); v[["LNP"]] <- s * t; v[["ONP"]] <- (1 - s) * t; v }
both <- function(v) is.numeric(v) && all(c("LNP", "ONP") %in% names(v)) && (v[["LNP"]] + v[["ONP"]]) > 0
b <- f <- numeric(); n <- 0L; capped <- 0L
for (s in names(st$htv_ov)) for (k in names(st$htv_ov[[s]])) { v <- st$htv_ov[[s]][[k]]
  if (both(v)) { b <- c(b, v[["LNP"]] / (v[["LNP"]] + v[["ONP"]])); w <- fix(v); f <- c(f, w[["LNP"]] / (w[["LNP"]] + w[["ONP"]])); capped <- capped + (f[length(f)] >= CAP - 1e-9); st$htv_ov[[s]][[k]] <- w; n <- n + 1L } }
m <- 0L; for (k in names(st$fm$conditional)) { v <- st$fm$conditional[[k]]; if (both(v)) { st$fm$conditional[[k]] <- fix(v); m <- m + 1L } }
cat(sprintf("FT1 shift %+.1f points, cap %.0f%% | per-seat flows changed %d, pooled %d | Coalition share before: mean %.1f%% (%.1f to %.1f); after: mean %.1f%% (%.1f to %.1f); at the cap %d\n",
            SHIFT, 100 * CAP, n, m, 100 * mean(b), 100 * min(b), 100 * max(b), 100 * mean(f), 100 * min(f), 100 * max(f), capped))
by <- sub("[|].*", "", unlist(lapply(st$htv_ov, function(x) names(x)[vapply(x, both, TRUE)])))
cat("FT2 mean Coalition share after, by excluded party:", paste(sprintf("%s %.0f%%", names(tapply(f, by, mean)), 100 * tapply(f, by, mean)), collapse = ", "), "\n")
st$saved_at <- paste(st$saved_at, sprintf("| shift %+.1f edit", SHIFT), format(Sys.time()))
out <- sprintf("C:/night28/replay70/night-state-shift%.0f.rds", SHIFT * 10); saveRDS(st, out); cat("FT3 written", out, "\n")
