# The saved pre-election night state with the Coalition-versus-One-Nation preference flow set to 70% (Pete's pre-election
# call, chosen by him on 29 Nov for the "fixed flow" timeline video) instead of the roughly 50 to 57% it carried.
#   Rscript scripts/night_side/what_swung/replay70/fix_state.R  ->  C:/night28/replay70/night-state-flow70.rds
# What changes: every conditional flow (the per-seat table st$htv_ov and the pooled st$fm$conditional), for every
# excluded party, whose surviving candidates include BOTH the Coalition and One Nation: the share those two receive
# between them is unchanged, but it is split 70 to the Coalition and 30 to One Nation. Flows to any other survivor are
# untouched, and so is everything else in the state. The original file is not modified.
SHARE <- 0.70
st <- readRDS("C:/night28/replay70/orig/night-state-vic-2026.rds"); dir.create("C:/night28/replay70", showWarnings = FALSE)
fix <- function(v) { if (!is.numeric(v) || !all(c("LNP", "ONP") %in% names(v))) return(v); t <- v[["LNP"]] + v[["ONP"]]; v[["LNP"]] <- SHARE * t; v[["ONP"]] <- (1 - SHARE) * t; v }
before <- numeric(); n <- 0L
for (s in names(st$htv_ov)) for (k in names(st$htv_ov[[s]])) { v <- st$htv_ov[[s]][[k]]
  if (is.numeric(v) && all(c("LNP", "ONP") %in% names(v))) { before <- c(before, v[["LNP"]] / (v[["LNP"]] + v[["ONP"]])); st$htv_ov[[s]][[k]] <- fix(v); n <- n + 1L } }
m <- 0L
for (k in names(st$fm$conditional)) { v <- st$fm$conditional[[k]]
  if (is.numeric(v) && all(c("LNP", "ONP") %in% names(v))) { st$fm$conditional[[k]] <- fix(v); m <- m + 1L } else if (is.list(v)) cat("FS0 pooled table entry", k, "is a list: left alone\n") }
cat(sprintf("FS1 per-seat flows changed: %d (in %d seats); Coalition's share of the Coalition + One Nation part before: mean %.1f%%, range %.1f to %.1f; now %.0f%%\n",
            n, length(st$htv_ov), 100 * mean(before), 100 * min(before), 100 * max(before), 100 * SHARE))
cat("FS2 pooled conditional flows changed:", m, "| attr sd kept:", !is.null(attr(st$htv_ov, "sd")), "\n")
ex <- st$htv_ov[["Murray Plains"]]; for (k in grep("LNP", names(ex), value = TRUE)[1:4]) if (all(c("LNP", "ONP") %in% names(ex[[k]]))) cat("FS3 Murray Plains", k, ":", paste(names(ex[[k]]), round(ex[[k]], 1), collapse = ", "), "\n")
st$saved_at <- paste(st$saved_at, "| flow70 edit", format(Sys.time()))
saveRDS(st, "C:/night28/replay70/night-state-flow70.rds"); cat("FS4 written C:/night28/replay70/night-state-flow70.rds\n")
