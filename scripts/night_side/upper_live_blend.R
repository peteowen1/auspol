# Live upper-house forecast blender (tracked replacement for the election-night
# scratchpad mk_live2.R that lived under AppData/Local/Temp).
#
# Two-pass interface called by scripts/night_side/launchers/live_upperfc2.sh:
#   Pass 1 (base):
#     Rscript scripts/night_side/upper_live_blend.R base \
#       <forecast-night.json> <pre_dir> <live_dir>
#     Updates <live_dir>/seat-shares-*.csv with live lower-house primary shares
#     from <forecast-night.json> and narrows <live_dir>/night-state-*.rds swd
#     spread in proportion to the remaining lower-house uncertainty.
#
#   Pass 2 (blend):
#     Rscript scripts/night_side/upper_live_blend.R blend \
#       <forecast-night.json> <pre_dir> <live_dir> <pass1.json> \
#       <raw-lower.json> <raw-upper.json>
#     Blends the de-biased counted upper-house regional shares for the four
#     major classes (ALP, LNP, ONP, GRN) into <live_dir>/seat-shares-*.csv so
#     pass 2 of scripts/build_upper_house_forecast.R centers its regional major
#     quotas on the live upper-house count while keeping preference transfers
#     and minor-party draws intact.

suppressPackageStartupMessages({
  library(data.table)
  library(jsonlite)
})

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 4L) {
  stop("Usage: Rscript upper_live_blend.R <base|blend> <forecast-night.json> <pre_dir> <live_dir> [pass1.json raw-lower.json raw-upper.json]")
}
mode <- args[1]
fc_path <- args[2]
pre_dir <- args[3]
live_dir <- args[4]

cls <- c("ALP", "LNP", "ONP", "GRN")
dir.create(live_dir, recursive = TRUE, showWarnings = FALSE)

find_one <- function(dir, preferred, pattern) {
  pref_path <- file.path(dir, preferred)
  if (file.exists(pref_path)) return(pref_path)
  hits <- list.files(dir, pattern = pattern, full.names = TRUE)
  if (length(hits) == 0L) stop("No file matching ", pattern, " in ", dir)
  # Prefer shortest canonical basename (avoids experiment suffixes like -board1101).
  hits[which.min(nchar(basename(hits)))]
}

extract_seat_primaries <- function(fc) {
  rows <- lapply(fc$seats, function(s) {
    out <- setNames(rep(0, length(cls)), cls)
    sds <- setNames(rep(0, length(cls)), cls)
    ps <- s$parties
    if (is.data.frame(ps)) {
      for (i in seq_len(nrow(ps))) {
        p <- as.character(ps$party[i])
        if (p %in% cls) {
          out[[p]] <- out[[p]] + as.numeric(ps$primary[i])
          sd_val <- if ("primary_sd" %in% names(ps) && is.finite(ps$primary_sd[i])) as.numeric(ps$primary_sd[i]) else 0
          sds[[p]] <- sqrt(sds[[p]]^2 + sd_val^2)
        }
      }
    } else if (is.list(ps)) {
      for (pobj in ps) {
        p <- as.character(pobj$party)
        if (p %in% cls) {
          out[[p]] <- out[[p]] + as.numeric(pobj$primary)
          sd_val <- if (!is.null(pobj$primary_sd) && is.finite(pobj$primary_sd)) as.numeric(pobj$primary_sd) else 0
          sds[[p]] <- sqrt(sds[[p]]^2 + sd_val^2)
        }
      }
    }
    data.table(
      seat = as.character(s$seat),
      ALP = out[["ALP"]], LNP = out[["LNP"]], ONP = out[["ONP"]], GRN = out[["GRN"]],
      ALP_sd = sds[["ALP"]], LNP_sd = sds[["LNP"]], ONP_sd = sds[["ONP"]], GRN_sd = sds[["GRN"]]
    )
  })
  rbindlist(rows)
}

if (mode == "base") {
  ns_in <- find_one(pre_dir, "night-state-vic-2026.rds", "^night-state-.*\\.rds$")
  sh_in <- find_one(pre_dir, "seat-shares-vic-2026.csv", "^seat-shares-.*\\.csv$")
  ns <- readRDS(ns_in)
  sh <- fread(sh_in)
  fc <- fromJSON(fc_path, simplifyVector = FALSE)
  sp <- extract_seat_primaries(fc)

  idx <- match(sh$seat, sp$seat)
  if (anyNA(idx)) stop("Missing seats in forecast-night.json: ", paste(sh$seat[is.na(idx)], collapse = ", "))
  for (k in cls) sh[[k]] <- sp[[k]][idx]

  swd <- as.matrix(ns$swd)
  stopifnot(all(cls %in% colnames(swd)))
  pre_sd <- mean(apply(swd[, cls, drop = FALSE], 2, sd))
  is_final <- isTRUE(fc$final) || isTRUE(fc$night$final)
  live_sd <- if (is_final) 0 else mean(c(
    mean(sp$ALP_sd, na.rm = TRUE),
    mean(sp$LNP_sd, na.rm = TRUE),
    mean(sp$ONP_sd, na.rm = TRUE),
    mean(sp$GRN_sd, na.rm = TRUE)
  ))
  # Keep a 0.05 floor on swd narrowing so multipliers remain positive and finite.
  k_narrow <- min(1.0, max(0.05, if (pre_sd > 0) live_sd / pre_sd else 0.05))
  for (col in cls) {
    mu <- mean(swd[, col])
    swd[, col] <- pmax(1e-4, mu + k_narrow * (swd[, col] - mu))
  }
  ns$swd <- swd
  if (!is.null(fc$built_at)) ns$saved_at <- as.character(fc$built_at)

  saveRDS(ns, file.path(live_dir, basename(ns_in)))
  fwrite(sh, file.path(live_dir, basename(sh_in)))

  stamp <- if (!is.null(fc$night$snapshot_stamp)) fc$night$snapshot_stamp else as.character(fc$built_at)
  cat(sprintf(
    "night file %s; narrowing k = %.3f (live sd %.2f / pre-el sd %.2f; final=%s)\n",
    stamp, k_narrow, live_sd, pre_sd, tolower(as.character(is_final))
  ))
} else if (mode == "blend") {
  if (length(args) < 7L) {
    stop("blend mode requires pass1.json, raw-lower.json, and raw-upper.json")
  }
  pass1_path <- args[5]
  raw_lh_path <- args[6]
  raw_uh_path <- args[7]

  sh_live_path <- find_one(live_dir, "seat-shares-vic-2026.csv", "^seat-shares-.*\\.csv$")
  sh <- fread(sh_live_path)
  rg <- fread("external/reference/vec/vic-district-regions.csv")
  en <- fread("external/reference/vec/2026/enrolment/enrolment-2026.csv")
  pass1 <- fromJSON(pass1_path, simplifyVector = FALSE)
  raw_uh <- fromJSON(raw_uh_path, simplifyVector = FALSE)
  fc <- fromJSON(fc_path, simplifyVector = FALSE)
  sp <- extract_seat_primaries(fc)
  is_final_lh <- isTRUE(fc$final) || isTRUE(fc$night$final)

  # Optional lower-house booth-skew de-biasing (when lower house is still mid-count).
  lh_bias <- list()
  if (!is_final_lh && file.exists(raw_lh_path)) {
    raw_lh <- fromJSON(raw_lh_path, simplifyVector = FALSE)
    if (!is.null(raw_lh$seats) && length(raw_lh$seats) > 0L) {
      raw_rows <- rbindlist(lapply(raw_lh$seats, function(s) {
        fv <- if (!is.null(s$formal) && is.finite(s$formal)) as.numeric(s$formal) else 0
        out <- setNames(rep(0, length(cls)), cls)
        if (!is.null(s$fp) && length(s$fp) > 0L) {
          for (row in s$fp) {
            p <- as.character(row$party)
            if (p %in% cls) out[[p]] <- out[[p]] + as.numeric(row$votes)
          }
        }
        data.table(seat = as.character(s$seat), formal = fv,
                   ALP = out[["ALP"]], LNP = out[["LNP"]], ONP = out[["ONP"]], GRN = out[["GRN"]])
      }))
      raw_m <- merge(raw_rows, rg, by.x = "seat", by.y = "district")
      proj_m <- merge(merge(sp, rg, by.x = "seat", by.y = "district"), en, by.x = "seat", by.y = "district")
      for (r in unique(rg$region)) {
        rm_r <- raw_m[region == r]
        pm_r <- proj_m[region == r]
        tot_f <- sum(rm_r$formal)
        if (tot_f > 0) {
          b <- setNames(rep(0, length(cls)), cls)
          for (k in cls) {
            raw_pct <- 100 * sum(rm_r[[k]]) / tot_f
            proj_pct <- sum(pm_r[[k]] * pm_r$enrolment) / sum(pm_r$enrolment)
            b[[k]] <- raw_pct - proj_pct
          }
          lh_bias[[r]] <- b
        }
      }
    }
  }

  # Extract pass1 regional predictions for ALP/LNP/ONP/GRN.
  pred_by_reg <- list()
  for (reg_obj in pass1$regions) {
    r <- as.character(reg_obj$region)
    vals <- setNames(rep(0, length(cls)), cls)
    for (gobj in reg_obj$groups) {
      k <- as.character(gobj$class)
      if (k %in% cls) vals[[k]] <- vals[[k]] + as.numeric(gobj$vote_pct)
    }
    pred_by_reg[[r]] <- vals
  }

  # Blend observed upper-house shares and rescale lower-house regional inputs.
  sh_reg <- rg$region[match(sh$seat, rg$district)]
  for (reg_obj in raw_uh$regions) {
    r <- as.character(reg_obj$region)
    pred <- pred_by_reg[[r]]
    if (is.null(pred)) next

    obs <- setNames(rep(0, length(cls)), cls)
    for (gobj in reg_obj$groups) {
      k <- as.character(gobj$party_class)
      if (k %in% cls) obs[[k]] <- obs[[k]] + as.numeric(gobj$pct)
    }
    counted_pct <- if (!is.null(reg_obj$counted_pct_of_enrolment) && is.finite(reg_obj$counted_pct_of_enrolment)) {
      as.numeric(reg_obj$counted_pct_of_enrolment)
    } else 0
    # Turnout is ~88-90% of enrolment; reach full weight by 85% of enrolment counted.
    w <- min(1.0, max(0.0, (counted_pct / 100) / 0.85))
    b <- if (!is.null(lh_bias[[r]])) lh_bias[[r]] else setNames(rep(0, length(cls)), cls)

    r_idx <- which(sh_reg == r)
    ratios_str <- character(length(cls))
    for (i in seq_along(cls)) {
      k <- cls[i]
      obs_adj <- max(0.5, obs[[k]] - b[[k]])
      target <- (1 - w) * pred[[k]] + w * obs_adj
      fac <- if (pred[[k]] > 0.1) min(4.0, max(0.25, target / pred[[k]])) else 1.0
      sh[[k]][r_idx] <- sh[[k]][r_idx] * fac
      ratios_str[i] <- sprintf("%s:%.1f->%.1f(x%.3f)", k, pred[[k]], target, fac)
    }
    cat(sprintf("BLEND %-28s counted=%.1f%% w=%.2f | %s\n", r, counted_pct, w, paste(ratios_str, collapse = " ")))
  }

  fwrite(sh, sh_live_path)
} else {
  stop("Unknown mode: ", mode, " (expected base or blend)")
}
