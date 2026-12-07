#' Political compass ideology features for preference flows (`AUSPOL_FLOW_COMPASS`)
#'
#' Maps each `(election, seat, party)` cell to anchor-calibrated 2D Australian
#' political compass coordinates `(econ_lr, soc_pc)` built by
#' `scripts/score_party_compass.py` (`output/party-compass.csv`) joined via
#' `output/candidacies.csv`.
#'
#' Leakage and missingness discipline (`docs/plans/prereg-candidate-compass-2026-12-07.md`):
#' - Uses ONLY pre-election party labels (`party_raw`) from `output/candidacies.csv`,
#'   never post-election vote shares (`pcv`) for weighting.
#' - Candidates whose `party_raw` has `identifiable_p < min_identifiable` (e.g.
#'   generic `"Independent"`, `"-"`, `"No Affiliation"` with `identifiable_p = 0.01`)
#'   are excluded from aggregation so unlabelled independents receive `NA_real_`
#'   rather than a noisy default coordinate. XGBoost routes `NA` natively.
#' - For single-identity major parties (`ALP`, `GRN`, `LNP`, `NAT`, `ONP`), if a
#'   seat row is absent from `candidacies.csv`, falls back to the party class's
#'   canonical median coordinate (`identifiable_p >= 0.8`). Minor buckets (`IND`,
#'   `OTH`, `OTH_RIGHT`) never receive a class-level fallback when unmatched.
#'
#' @export
COMPASS_FLOW_COLS <- c(
  "from_econ", "from_soc", "to_econ", "to_soc",
  "compass_dist", "compass_rel_prox",
  "compass_econ_diff", "compass_soc_diff"
)

#' Build `(election, k, party)` compass lookup table from candidacies and party scores
#'
#' @param tab Optional `data.table` of `party-compass.csv`; read from `output/` when `NULL`.
#' @param cand_dt Optional `data.table` of `candidacies.csv`; read from `output/` when `NULL`.
#' @param min_identifiable Minimum `identifiable_p` required to trust a `party_raw` score.
#' @return A list with `cell` (`election, k, party, econ_lr, soc_pc`) and `major`
#'   (`party, econ_lr, soc_pc` canonical fallback for majors).
#' @keywords internal
.compass_cell_table <- function(tab = NULL, cand_dt = NULL, min_identifiable = 0.25, ind_tab = NULL) {
  if (is.null(tab)) {
    f <- out_path("party-compass.csv")
    if (!file.exists(f)) {
      stop("AUSPOL_FLOW_COMPASS=1 but output/party-compass.csv is missing; run scripts/score_party_compass.py", call. = FALSE)
    }
    tab <- data.table::fread(f, showProgress = FALSE)
  } else {
    tab <- if (data.table::is.data.table(tab)) data.table::copy(tab) else data.table::as.data.table(tab)
  }
  if (is.null(cand_dt)) {
    cf <- out_path("candidacies.csv")
    if (!file.exists(cf)) {
      stop("AUSPOL_FLOW_COMPASS=1 but output/candidacies.csv is missing", call. = FALSE)
    }
    cand_dt <- data.table::fread(cf, select = c("election", "seat", "party", "party_raw"), showProgress = FALSE)
  } else {
    cand_dt <- if (data.table::is.data.table(cand_dt)) data.table::copy(cand_dt) else data.table::as.data.table(cand_dt)
  }

  tab_ok <- tab[is.finite(econ_lr) & is.finite(soc_pc)]
  if ("identifiable_p" %in% names(tab_ok)) {
    tab_ok <- tab_ok[is.finite(identifiable_p) & identifiable_p >= min_identifiable]
  }
  tab_ok <- tab_ok[, list(
    econ_lr = mean(econ_lr, na.rm = TRUE),
    soc_pc  = mean(soc_pc, na.rm = TRUE)
  ), by = list(party, party_raw)]

  cand_dt[, k := normalise_seat(seat)]
  joined <- merge(cand_dt[, list(election, k, party, party_raw)], tab_ok,
                  by = c("party", "party_raw"), all.x = FALSE, sort = FALSE)
  cell <- joined[, list(
    econ_lr = mean(econ_lr, na.rm = TRUE),
    soc_pc  = mean(soc_pc, na.rm = TRUE)
  ), by = list(election, k, party)]

  # Optional Phase 2 blinded IND coordinates (output/ind-compass.csv), weighted by
  # strictly pre-election blinded qual_score when multiple IND candidates share a seat.
  if (is.null(ind_tab)) {
    ind_f <- out_path("ind-compass.csv")
    if (file.exists(ind_f)) {
      ind_tab <- data.table::fread(ind_f, select = c("election", "seat", "party", "econ_lr", "soc_pc", "qual_score"), showProgress = FALSE)
    }
  } else if (isFALSE(ind_tab)) {
    ind_tab <- NULL
  } else {
    ind_tab <- if (data.table::is.data.table(ind_tab)) data.table::copy(ind_tab) else data.table::as.data.table(ind_tab)
  }
  if (!is.null(ind_tab) && nrow(ind_tab)) {
    ind_ok <- ind_tab[is.finite(econ_lr) & is.finite(soc_pc)]
    if (nrow(ind_ok)) {
      ind_ok[, `:=`(k = normalise_seat(seat), w = ifelse(is.finite(qual_score), pmax(0.05, qual_score), 0.25))]
      ind_cell <- ind_ok[, list(
        econ_lr = stats::weighted.mean(econ_lr, w = w),
        soc_pc  = stats::weighted.mean(soc_pc, w = w)
      ), by = list(election, k, party)]
      # Prefer blinded candidate-level IND coordinates over generic party_raw IND rows
      ind_keys <- paste(ind_cell$election, ind_cell$k, ind_cell$party, sep = "\x1f")
      cell <- cell[!paste(election, k, party, sep = "\x1f") %in% ind_keys]
      cell <- data.table::rbindlist(list(cell, ind_cell), use.names = TRUE)
    }
  }

  # Canonical fallback for single-identity major classes when a seat row is missing from candidacies.csv
  maj_tab <- tab[is.finite(econ_lr) & is.finite(soc_pc)]
  if ("identifiable_p" %in% names(maj_tab)) {
    maj_tab <- maj_tab[is.finite(identifiable_p) & identifiable_p >= 0.80]
  }
  maj <- maj_tab[party %in% c("ALP", "GRN", "LNP", "ONP"), list(
    econ_lr = stats::median(econ_lr, na.rm = TRUE),
    soc_pc  = stats::median(soc_pc, na.rm = TRUE)
  ), by = list(party)]
  nat_rows <- maj_tab[party == "LNP" & grepl("national", party_raw, ignore.case = TRUE)]
  if (nrow(nat_rows)) {
    maj <- data.table::rbindlist(list(
      maj,
      data.table::data.table(
        party = "NAT",
        econ_lr = stats::median(nat_rows$econ_lr, na.rm = TRUE),
        soc_pc  = stats::median(nat_rows$soc_pc, na.rm = TRUE)
      )
    ), use.names = TRUE)
  }
  list(cell = cell, major = maj)
}

#' Attach spatial political-compass features to preference-flow event rows
#'
#' @param events_dt `data.table` (or `data.frame`) with `election`, `seat`,
#'   `from`, `to`, and `surv` (plus optional `event_id`).
#' @param tab Optional `party-compass.csv` table (overrides disk read; used for
#'   placebo shuffles and unit tests).
#' @param cand_dt Optional `candidacies.csv` table.
#' @param min_identifiable Minimum `identifiable_p` threshold (default `0.25`).
#' @return Copy of `events_dt` in its exact original row order with
#'   `COMPASS_FLOW_COLS` added.
#' @export
compass_flow_features <- function(events_dt, tab = NULL, cand_dt = NULL, min_identifiable = 0.25, ind_tab = NULL) {
  out <- if (data.table::is.data.table(events_dt)) data.table::copy(events_dt) else data.table::as.data.table(events_dt)
  out[, `.ord` := .I]
  if (!nrow(out)) {
    for (cc in COMPASS_FLOW_COLS) out[, (cc) := numeric(0)]
    out[, `.ord` := NULL]
    return(out[])
  }

  # Drop existing compass cols if re-attaching
  drop_old <- intersect(COMPASS_FLOW_COLS, names(out))
  if (length(drop_old)) out[, (drop_old) := NULL]

  lut <- .compass_cell_table(tab = tab, cand_dt = cand_dt, min_identifiable = min_identifiable, ind_tab = ind_tab)
  cell <- lut$cell
  maj  <- lut$major

  out[, `.k` := normalise_seat(seat)]

  # Match via pre-built key vectors (never relies on merge() row order)
  cell_key <- paste(cell$election, cell$k, cell$party, sep = "\x1f")
  maj_key  <- maj$party

  f_idx <- match(paste(out$election, out[[".k"]], out$from, sep = "\x1f"), cell_key)
  t_idx <- match(paste(out$election, out[[".k"]], out$to,   sep = "\x1f"), cell_key)

  f_econ <- ifelse(is.na(f_idx), NA_real_, cell$econ_lr[f_idx])
  f_soc  <- ifelse(is.na(f_idx), NA_real_, cell$soc_pc[f_idx])
  t_econ <- ifelse(is.na(t_idx), NA_real_, cell$econ_lr[t_idx])
  t_soc  <- ifelse(is.na(t_idx), NA_real_, cell$soc_pc[t_idx])

  # Canonical fallback ONLY for single-identity major parties when missing
  fm_miss <- is.na(f_econ)
  if (any(fm_miss)) {
    mi <- match(out$from[fm_miss], maj_key)
    ok <- !is.na(mi)
    if (any(ok)) {
      pos <- which(fm_miss)[ok]
      f_econ[pos] <- maj$econ_lr[mi[ok]]
      f_soc[pos]  <- maj$soc_pc[mi[ok]]
    }
  }
  tm_miss <- is.na(t_econ)
  if (any(tm_miss)) {
    mi <- match(out$to[tm_miss], maj_key)
    ok <- !is.na(mi)
    if (any(ok)) {
      pos <- which(tm_miss)[ok]
      t_econ[pos] <- maj$econ_lr[mi[ok]]
      t_soc[pos]  <- maj$soc_pc[mi[ok]]
    }
  }

  econ_diff <- t_econ - f_econ
  soc_diff  <- t_soc  - f_soc
  dist_val  <- sqrt(econ_diff^2 + soc_diff^2)

  out[, `:=`(
    from_econ         = f_econ,
    from_soc          = f_soc,
    to_econ           = t_econ,
    to_soc            = t_soc,
    compass_econ_diff = econ_diff,
    compass_soc_diff  = soc_diff,
    compass_dist      = dist_val
  )]

  # Softmax ideological proximity over the actual surviving set `surv` within each event.
  # Only defined when every surviving destination in the event has a finite compass_dist;
  # otherwise NA_real_ so missing rivals never distort the denominator.
  if ("event_id" %in% names(out)) {
    out[, `.ev_k` := as.character(event_id)]
  } else {
    out[, `.ev_k` := paste(election, `.k`, from, surv, sep = "|")]
  }
  out[, compass_rel_prox := {
    d <- compass_dist
    if (all(is.finite(d))) {
      w <- exp(-d)
      s <- sum(w)
      if (is.finite(s) && s > 0) w / s else rep(NA_real_, .N)
    } else {
      rep(NA_real_, .N)
    }
  }, by = `.ev_k`]

  data.table::setorder(out, `.ord`)
  out[, c(".k", ".ev_k", ".ord") := NULL]
  out[]
}
