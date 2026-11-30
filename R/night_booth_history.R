# LANE E: the election-night projection reads booth HISTORY, not just the previous election
# (docs/plans/prereg-night-booth-history-2026-12-01.md; analysis scripts/night_booth_history_analysis.R).
#
# A booth's swing relative to its seat REVERTS: over 20 consecutive-election pairs in six jurisdictions (111,870 booth-class
# rows, 1,210 seats) a booth that swung 1 point more than its seat last time swings about 0.28 points LESS than its seat this
# time, and the swing before that adds about another -0.1. The night projection gives every uncounted ordinary booth the
# seat's counted swing, so when the first booths in are ones that ran ahead of their seat last time, the projection
# inherits their reversion. night_booth_history() turns the earlier booth sets into each reference booth's expected
# deviation `h`; project_seat_from_booths(booth_hist =) nets the counted booths' h out of the seat swing and adds each
# uncounted booth's own h back.

# Slopes for the live night (vic2026), fitted on EVERY booth swing pair we hold (scripts/night_booth_history_analysis.R,
# rho-timeforward.csv target "live"): `lag1` = slope of a booth's residual on its previous residual when only one earlier
# swing is known; `l2_e1`, `l2_e2` = the two slopes when two are. Per class, partial-pooled toward the all-class slope.
# Inventoried in docs/CONSTANTS.md; refit with the analysis script, do not hand-tune. A replay passes its own time-forward
# table (fitted only on pairs that ended before that night).
.NIGHT_BOOTH_RHO <- data.frame(
  cls   = c("ALP", "LNP", "GRN", "ONP", "IND", "OTH"),
  lag1  = c(-0.2384, -0.2435, -0.3402, -0.3308, -0.3034, -0.3840),
  l2_e1 = c(-0.2616, -0.3207, -0.4099, -0.3789, -0.3606, -0.4725),
  l2_e2 = c(-0.0828, -0.0949, -0.0290, -0.2352, -0.0722, -0.1895),
  stringsAsFactors = FALSE)

# one night-schema booth table -> ordinary booths' class votes (district, unit, cls, v)
.nbh_ord <- function(X) {
  X <- data.table::as.data.table(X)
  stopifnot(all(c("district", "booth", "booth_type", "party", "votes") %in% names(X)))
  X <- X[X$booth_type == "ordinary"]
  X[, list(v = sum(ifelse(is.na(votes), 0, votes))), by = list(district, unit = booth, cls = classify_party(party))]
}

# Booth residual of every ordinary booth of `newer` that matches a booth of `older` (match_booth_units()): its class share
# change minus its seat's vote-weighted change (seat = the newer district; classes standing in that seat at both).
# Returns district, unit (newer names), cls, e (fraction). The same arithmetic as night_booth_history_analysis.R's Q1.
.nbh_resid <- function(newer, older) {
  B <- .nbh_ord(newer); A <- .nbh_ord(older)
  if (!nrow(A) || !nrow(B)) return(data.table::data.table(district = character(0), unit = character(0), cls = character(0), e = numeric(0)))
  M <- match_booth_units(unique(B[, list(district, unit, booth_type = "ordinary")]), unique(A[, list(district, unit, booth_type = "ordinary")]))
  ta <- A[, list(ta = sum(v)), by = c("district", "unit")]; tb <- B[, list(tb = sum(v)), by = c("district", "unit")]
  SA <- merge(A, ta, by = c("district", "unit"))[ta > 0, list(ref_district = district, ref_unit = unit, cls, s_a = v / ta)]
  SB <- merge(B, tb, by = c("district", "unit"))[tb > 0, list(district, unit, cls, s_b = v / tb, w = tb)]
  WT <- unique(merge(unique(SB[, list(district, unit, w)]), M[, list(district, unit, ref_district, ref_unit)], by = c("district", "unit")))
  LA <- merge(WT[, list(district, unit, ref_district, ref_unit)], SA, by = c("ref_district", "ref_unit"), allow.cartesian = TRUE)
  G <- merge(LA[, list(district, unit, cls, s_a)], merge(SB[, list(district, unit, cls, s_b)], WT[, list(district, unit)], by = c("district", "unit")),
             by = c("district", "unit", "cls"), all = TRUE)
  G <- merge(G, WT[, list(district, unit, w)], by = c("district", "unit"))
  G[is.na(s_a), s_a := 0]; G[is.na(s_b), s_b := 0]
  both <- G[, list(ok = sum(s_a) > 0 && sum(s_b) > 0), by = c("district", "cls")]
  G <- merge(G, both[both$ok, list(district, cls)], by = c("district", "cls"))
  G[, dsw := s_b - s_a]
  G[, e := dsw - sum(w * dsw) / sum(w), by = c("district", "cls")]
  G[, list(district, unit, cls, e)]
}

#' Each reference booth's expected swing deviation from its seat, from earlier booth sets (lane E)
#'
#' A booth's swing relative to its seat reverts from one election to the next (`scripts/night_booth_history_analysis.R`,
#' `docs/plans/prereg-night-booth-history-2026-12-01.md`). For every ordinary booth of the reference election (`ref`,
#' the one the night measures swing against), `e1` is its residual at the swing INTO the reference election (`hist[[1]]`
#' to `ref`) and `e2` the residual of its matched booth at the swing before (`hist[[2]]` to `hist[[1]]`). The expected
#' deviation at tonight's swing is `h = l2_e1 e1 + l2_e2 e2` when both are known, `lag1 e1` when only `e1` is, else 0.
#'
#' @param ref Night-schema booth table of the reference election (`district, booth, booth_type, party, votes`), with the
#'   SAME district and booth names as the table passed to [night_booth_update()] as `ref`.
#' @param hist List of earlier night-schema tables, newest first (one or two used). Empty: no history (`NULL` returned).
#' @param rho Slopes: a data.frame `cls, lag1, l2_e1, l2_e2` (fractions per fraction). `NULL` (default) uses
#'   `.NIGHT_BOOTH_RHO`. A class not listed takes the `OTH` row if it starts with `OTH`, else the mean of the listed rows.
#' @return data.table `district, unit, cls, h` (fraction of the booth's vote; reference names, ordinary booths only), with
#'   attribute `coverage`: the share of the reference's ordinary votes with one / two earlier swings. `NULL` without history.
#' @export
night_booth_history <- function(ref, hist, rho = NULL) {
  if (is.data.frame(hist)) hist <- list(hist)
  if (!length(hist)) return(NULL)
  if (is.null(rho)) rho <- .NIGHT_BOOTH_RHO
  rho <- data.table::as.data.table(rho)
  if (!all(c("cls", "lag1", "l2_e1", "l2_e2") %in% names(rho)) || anyDuplicated(rho$cls) || anyNA(rho[, c("lag1", "l2_e1", "l2_e2")]))
    stop("NBH1! rho must have one row per cls with lag1, l2_e1, l2_e2 and no NA", call. = FALSE)
  E1 <- .nbh_resid(ref, hist[[1]])
  data.table::setnames(E1, "e", "e1")
  if (length(hist) >= 2L) {
    E2h <- .nbh_resid(hist[[1]], hist[[2]])   # keyed to hist[[1]]'s booths: carried to the reference booths by the same match
    R0 <- .nbh_ord(ref); H1 <- .nbh_ord(hist[[1]])
    M <- match_booth_units(unique(R0[, list(district, unit, booth_type = "ordinary")]), unique(H1[, list(district, unit, booth_type = "ordinary")]))
    E2 <- merge(M[, list(district, unit, ref_district, ref_unit)], E2h, by.x = c("ref_district", "ref_unit"), by.y = c("district", "unit"), allow.cartesian = TRUE)
    E1 <- merge(E1, E2[, list(district, unit, cls, e2 = e)], by = c("district", "unit", "cls"), all.x = TRUE)
  } else E1[, e2 := NA_real_]
  # slopes per class: listed, else OTH for any OTH_* class, else the mean of the listed rows
  cl_all <- unique(E1$cls)
  lk <- function(col) {
    v <- stats::setNames(rho[[col]], rho$cls)
    out <- v[cl_all]
    oth <- is.na(out) & grepl("^OTH", cl_all) & "OTH" %in% names(v); if (any(oth)) out[oth] <- v[["OTH"]]
    out[is.na(out)] <- mean(v); stats::setNames(unname(out), cl_all)
  }
  r1 <- lk("lag1"); a1 <- lk("l2_e1"); a2 <- lk("l2_e2")
  E1[, h := ifelse(is.na(e2), r1[cls] * e1, a1[cls] * e1 + a2[cls] * e2)]
  rv <- .nbh_ord(ref); tot <- sum(rv$v)
  bt <- E1[, list(two = any(!is.na(e2))), by = c("district", "unit")]
  ut <- rv[, list(v = sum(v)), by = c("district", "unit")]
  bt <- merge(bt, ut, by = c("district", "unit"))
  out <- E1[, list(district, unit, cls, h)]
  attr(out, "coverage") <- c(one = sum(bt$v) / tot, two = sum(bt$v[bt$two]) / tot)
  out
}

# project_seat_from_booths(booth_hist =): `grid` holds the uncounted unit x class rows with their swing `sw` already set by
# every other rule; `mc` the counted units matched to the reference (unit, cls, booth_type, lt). The counted ordinary
# booths' h (weighted by this year's booth totals, a missing h counting 0) is netted out of the swing of every uncounted
# ordinary booth with a reference, and the booth's own h added. With every h = 0 the grid is returned unchanged.
.night_booth_hist_apply <- function(grid, mc, bh, ref_units) {
  H <- data.table::as.data.table(bh)[, list(h = sum(h)), by = c("unit", "cls")]
  CU <- unique(mc[mc$booth_type == "ordinary", list(unit, lt)])
  HB <- if (nrow(CU)) {
    X <- data.table::CJ(unit = CU$unit, cls = unique(grid$cls))
    X <- merge(merge(X, CU, by = "unit"), H, by = c("unit", "cls"), all.x = TRUE)
    X[is.na(h), h := 0]
    X[, list(hbar = if (sum(lt) > 0) sum(lt * h) / sum(lt) else 0), by = "cls"]
  } else data.table::data.table(cls = character(0), hbar = numeric(0))
  grid[, `:=`(.nbh_h = 0, .nbh_hbar = 0)]
  grid[H, on = c("unit", "cls"), .nbh_h := i.h]
  grid[HB, on = "cls", .nbh_hbar := i.hbar]
  hit <- grid$booth_type == "ordinary" & grid$unit %in% ref_units
  if (any(hit)) data.table::set(grid, which(hit), "sw", grid$sw[hit] + grid$.nbh_h[hit] - grid$.nbh_hbar[hit])
  grid[, c(".nbh_h", ".nbh_hbar") := NULL]
  grid
}
