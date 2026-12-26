# How each statewide poll was taken (arm MOD of docs/plans/prereg-poll-lean-2026-11-02.md; Pete, 1 Nov: "we 100%
# should be treating different polls differently based on the poll type and company and how old it is").
#
# Three sources, in this order of precedence, each counted per poll by poll_method_class():
#   1. AE's own firm label, where AE split a firm by method: "F2F Morgan" in person, "Morgan Phone" phone,
#      "SMS Morgan" SMS, "Morgan multi-mode" mixed, "Newspoll" (to 2015) phone. Data, not inference.
#   2. Our Wikipedia scrape's method labels (`mode_raw`, `x_Method_`). They exist only in the FEDERAL tables, in
#      2016 and from 2019 (0% of state rows: prereg step 0), so the method is a property of the FIRM AND ERA,
#      applied to every poll of that firm in every region, AE-only rows included. Each poll takes the method of
#      the NEAREST labelled poll of its firm in time, so a switch falls at the midpoint between two labels, and a
#      one-off label (Resolve's single 2022 phone-and-online poll) moves only the polls nearest it. The earliest
#      label therefore extends back to the firm's first poll and the latest forward: an assumption, counted as
#      "extended" (nearest label more than 90 days away), never silently.
#   3. POLL_METHOD_KNOWN: three large firms with no label anywhere, set by hand from general knowledge and NOT
#      checked against a document (Nielsen phone, Morning Consult online, Westpoll phone). Counted separately.
#   Else "unknown".
# Classes (prereg list; robopoll and MRP have no label of their own in the data, so IVR counts as phone):
# phone, online, sms, inperson, mixed (two or more modes), unknown. The method is known at publication, so it is
# not leakage; the lean is learned time-forward (poll_lean_table()).

POLL_METHOD_AE <- c("F2F Morgan" = "inperson", "Morgan Phone" = "phone", "SMS Morgan" = "sms",
                    "Morgan multi-mode" = "mixed", "Newspoll" = "phone")                       # arm MOD, source 1
POLL_METHOD_KNOWN <- c(nielsen = "phone", morningconsult = "online", westpoll = "phone")     # arm MOD, source 3, unchecked

#' Every labelled poll's method, from the Wikipedia method labels
#'
#' @param path Path to `statewide_polls_wiki.csv`; by default the copy the trend reads ([poll_wiki_path()]).
#' @return data.table `fam` (firm family, firm_alias.csv), `method`, `d` (fieldwork end), sorted by firm and date.
#' @export
poll_method_eras <- function(path = poll_wiki_path()) {
  w <- data.table::fread(path, showProgress = FALSE, encoding = "UTF-8",
                         select = c("row_type", "table_type", "fieldwork_end", "firm", "firm_raw", "mode_raw", "x_Method_"))
  w <- w[w$row_type == "poll" & w$table_type == "primary"]
  alias <- poll_wiki_alias(path)
  fam <- .ps_family(.ps_canon(ifelse(is.na(w$firm) | w$firm == "", w$firm_raw, w$firm), alias))
  txt <- function(x) { x <- trimws(as.character(x)); x[is.na(x)] <- ""; x }
  cls <- .poll_method_label(tolower(trimws(paste(txt(w$mode_raw), txt(w$x_Method_)))))
  d <- as.Date(substr(as.character(w$fieldwork_end), 1, 10))
  ok <- !is.na(cls) & is.finite(d) & !is.na(fam) & nzchar(fam)
  x <- data.table::data.table(fam = fam[ok], method = cls[ok], d = d[ok])
  data.table::setorderv(x, c("fam", "d"))
  x
}

# Free-text method label -> class; NA for no label ("", an em dash, "?", a stray sample size).
#' @noRd
.poll_method_label <- function(m) {
  online <- grepl("online", m); phone <- grepl("telephone|landline|cati|ivr|mobile|phone", m)
  sms <- grepl("sms", m); person <- grepl("in person|face", m)
  k <- online + phone + sms + person
  out <- rep(NA_character_, length(m))
  out[k >= 2L] <- "mixed"
  out[k == 1L & online] <- "online"; out[k == 1L & phone] <- "phone"
  out[k == 1L & sms] <- "sms"; out[k == 1L & person] <- "inperson"
  out
}

#' Method class of every poll the trend fits
#'
#' @param region Poll region (unused for the lookup, which is by firm and date; kept for the arm's `group_by` shape).
#' @param polls From [load_polls()].
#' @param eras From [poll_method_eras()].
#' @param alias firm_alias.csv as a table.
#' @return Character vector, one class per row of `polls`; attribute `source`, a named count of polls by where
#'   their method came from (`ae_label`, `wiki_near` (a label of the firm within 90 days), `wiki_extended`,
#'   `known_unchecked`, `unknown`).
#' @export
poll_method_class <- function(region, polls, eras = poll_method_eras(), alias = poll_wiki_alias(poll_wiki_path())) {
  fam <- .ps_family(.ps_canon(polls$firm, alias))
  pd <- as.integer(polls$date)
  out <- rep("unknown", nrow(polls)); src <- rep("unknown", nrow(polls))
  ae <- unname(POLL_METHOD_AE[polls$firm])
  hit <- !is.na(ae)
  out[hit] <- ae[hit]; src[hit] <- "ae_label"
  e_fam <- eras$fam; e_d <- as.integer(eras$d); e_m <- eras$method
  for (f in unique(fam[!is.na(fam) & !hit])) {
    is_f <- which(e_fam == f)
    if (!length(is_f)) next
    for (i in which(fam == f & !hit & is.finite(pd))) {
      gap <- abs(e_d[is_f] - pd[i])
      j <- which.min(gap)
      out[i] <- e_m[is_f][j]
      src[i] <- if (gap[j] <= 90L) "wiki_near" else "wiki_extended"
    }
  }
  kn <- unname(POLL_METHOD_KNOWN[fam])
  hk <- src == "unknown" & !is.na(kn)
  out[hk] <- kn[hk]; src[hk] <- "known_unchecked"
  lv <- c("ae_label", "wiki_near", "wiki_extended", "known_unchecked", "unknown")
  structure(out, source = setNames(as.integer(table(factor(src, levels = lv))), lv))
}

.poll_method_prec_cache <- new.env(parent = emptyenv())

#' Fine poll method class separating IVR robopolls and modern online panels
#'
#' Wraps [poll_method_class()] (degrading gracefully if `statewide_polls_wiki.csv`
#' is unavailable) and separates IVR robopolls (`uComms`, `ReachTEL`) from live
#' phone and modern online panels from unlabelled `"unknown"` rows.
#' @param region Poll region.
#' @param polls Data frame/data.table with `firm` and `date`.
#' @param eras Optional output of [poll_method_eras()].
#' @param alias Optional output of `poll_wiki_alias()` (internal helper).
#' @return Character vector of method classes (`mixed`, `online`, `phone`, `ivr`,
#'   `sms`, `inperson`, `unknown`).
#' @export
poll_method_class_fine <- function(region, polls, eras = NULL, alias = NULL) {
  if (!nrow(polls)) return(character(0))
  if (is.null(eras)) {
    if (!exists("eras", envir = .poll_method_prec_cache, inherits = FALSE)) {
      assign("eras", tryCatch(poll_method_eras(), error = function(e) NULL), envir = .poll_method_prec_cache)
    }
    eras <- get("eras", envir = .poll_method_prec_cache, inherits = FALSE)
  }
  if (is.null(alias)) {
    if (!exists("alias", envir = .poll_method_prec_cache, inherits = FALSE)) {
      assign("alias", tryCatch(poll_wiki_alias(poll_wiki_path()), error = function(e) NULL), envir = .poll_method_prec_cache)
    }
    alias <- get("alias", envir = .poll_method_prec_cache, inherits = FALSE)
  }
  m <- if (!is.null(eras) && !is.null(alias)) {
    tryCatch(as.character(poll_method_class(region, polls, eras = eras, alias = alias)),
             error = function(e) rep("unknown", nrow(polls)))
  } else {
    ae <- unname(POLL_METHOD_AE[polls$firm])
    ifelse(is.na(ae), "unknown", ae)
  }
  fl <- tolower(as.character(polls$firm))
  m[grepl("ucomms|reachtel", fl)] <- "ivr"
  m[grepl("sms", fl)] <- "sms"
  m[grepl("multi-mode|multimode", fl)] <- "mixed"
  m[grepl("f2f", fl)] <- "inperson"
  m[grepl("newspoll[23]|yougov|essential|resolve|redbridge|freshwater|demos|accent|compass|morning", fl) &
      m %in% c("unknown", "phone")] <- "online"
  m
}

#' Completed-election excess poll errors tagged by fine poll method
#'
#' Per completed election and party (`ALP`, `LNP`, `GRN`): computes each poll's
#' deviation from the actual result minus that election-party's `HL=7` shared miss,
#' along with `w20 = 2^(-days_out / 20)`. Cached per process.
#' @param regions Poll regions to scan.
#' @return data.table with `region`, `year`, `election_date`, `is_fed`, `method`,
#'   `party`, `rel_err`, `w20`.
#' @export
poll_method_precision_table <- function(regions = c("fed", "vic", "nsw", "qld", "wa", "sa")) {
  key <- paste("tbl", paste(sort(regions), collapse = ","))
  if (exists(key, envir = .poll_method_prec_cache, inherits = FALSE)) {
    return(get(key, envir = .poll_method_prec_cache, inherits = FALSE))
  }
  cycles <- load_election_cycles()
  ev <- load_eventual_results()
  out <- list()
  for (rg in regions) {
    if (!file.exists(anchor_data_path(sprintf("poll-data-%s.csv", rg), must_exist = FALSE))) next
    pl <- tryCatch(suppressMessages(load_polls(rg)), error = function(e) NULL)
    if (is.null(pl) || !nrow(pl)) next
    if ("NAT" %in% names(pl)) {
      both_na <- is.na(pl$LNP) & is.na(pl$NAT)
      pl$LNP <- rowSums(cbind(pl$LNP, pl$NAT), na.rm = TRUE)
      pl$LNP[both_na] <- NA_real_
    }
    pm <- poll_method_class_fine(rg, pl)
    cy <- cycles[cycles$region == rg]
    for (k in seq_len(nrow(cy))) {
      el_end <- cy$end[k]; el_yr <- cy$year[k]; el_start <- cy$start[k]
      inn <- which(pl$date > el_start & pl$date < el_end)
      if (!length(inn)) next
      days_out <- as.numeric(el_end - pl$date[inn])
      w7 <- 2^(-days_out / 7)
      w20 <- 2^(-days_out / 20)
      for (p in intersect(c("ALP", "LNP", "GRN"), names(pl))) {
        hit <- which(ev$region == rg & ev$year == el_yr & ev$party == p)
        if (!length(hit)) next
        act <- ev$actual[hit[1]]
        y <- pl[[p]][inn]
        ok <- is.finite(y)
        if (sum(ok) < 2L) next
        e <- y[ok] - act
        sh <- sum(w7[ok] * e) / sum(w7[ok])
        out[[length(out) + 1L]] <- data.table::data.table(
          region = rg, year = el_yr, election_date = as.Date(el_end),
          is_fed = as.integer(rg == "fed"), method = pm[inn][ok],
          party = p, rel_err = e - sh, w20 = w20[ok]
        )
      }
    }
  }
  tab <- if (length(out)) data.table::rbindlist(out) else data.table::data.table(
    region = character(), year = integer(), election_date = as.Date(character()),
    is_fed = integer(), method = character(), party = character(),
    rel_err = numeric(), w20 = numeric()
  )
  assign(key, tab, envir = .poll_method_prec_cache)
  tab
}

#' Time-forward poll-method precision weights with era decay and election similarity
#'
#' Estimates relative inverse-variance weights per fine poll method strictly from
#' elections completed BEFORE `as_of`, weighting past observations by recency
#' (`w20`), era decay (`0.5^(age_years / era_hl)`), and target similarity (`3x`
#' same region, `2x` same federal/state level, `1x` cross-level), shrunk toward
#' the pooled variance by `shrink_k` effective polls.
#' @param region Target poll region (e.g. `"nsw"`, `"vic"`, `"fed"`).
#' @param as_of Date; only elections strictly before `as_of` are used.
#' @param era_hl Half-life in years for decaying older elections (default 5).
#' @param shrink_k Pseudo-poll shrinkage toward pooled variance (default 8).
#' @param tab Optional pre-built error table (for unit testing).
#' @return Named numeric vector of precision multipliers by method (clamped to `[0.35, 2.0]`).
#' @export
poll_method_precision_weights <- function(region, as_of, era_hl = 5, shrink_k = 8, tab = NULL) {
  as_of_d <- as.Date(as_of)
  if (!is.finite(as_of_d)) return(numeric(0))
  custom_tab <- !is.null(tab)
  ckey <- if (!custom_tab) paste("w", region, as.character(as_of_d), era_hl, shrink_k) else NULL
  if (!custom_tab && exists(ckey, envir = .poll_method_prec_cache, inherits = FALSE)) {
    return(get(ckey, envir = .poll_method_prec_cache, inherits = FALSE))
  }
  if (is.null(tab)) tab <- poll_method_precision_table()
  if (!nrow(tab)) return(numeric(0))
  used <- tab[tab$election_date < as_of_d]
  if (nrow(used) < 20L) {
    res <- numeric(0)
    if (!custom_tab) assign(ckey, res, envir = .poll_method_prec_cache)
    return(res)
  }
  stopifnot(all(used$election_date < as_of_d))
  age_yr <- as.numeric(as_of_d - used$election_date) / 365.25
  era_w <- 0.5^(age_yr / era_hl)
  tgt_fed <- as.integer(identical(region, "fed"))
  sim_w <- ifelse(used$region == region, 3.0, ifelse(used$is_fed == tgt_fed, 2.0, 1.0))
  wt <- used$w20 * era_w * sim_w
  v0 <- sum(wt * used$rel_err^2) / sum(wt)
  if (!is.finite(v0) || v0 <= 0) return(numeric(0))
  tmp <- data.table::data.table(method = used$method, wt = wt, sq = used$rel_err^2)
  agg <- tmp[, list(n = sum(wt), v = sum(wt * sq) / sum(wt)), by = "method"]
  v_sh <- (agg$n * agg$v + shrink_k * v0) / (agg$n + shrink_k)
  w_out <- pmin(2.0, pmax(0.35, v0 / v_sh))
  res <- stats::setNames(w_out, agg$method)
  if (!custom_tab) assign(ckey, res, envir = .poll_method_prec_cache)
  res
}

#' Fine poll-method and canonical firm-mode key for hierarchical weighting
#'
#' Normalises `ResolvePM` (online panel, inherited a one-off 2022 mixed label)
#' and `Insightfully` (online panel) for the hierarchical firm-precision arm,
#' and pairs each poll's canonical firm name (`.ps_canon()`) with its fine
#' method class so multi-mode firms (e.g. Morgan SMS vs multi-mode vs F2F) stay
#' separate while firm rebrandings (`Newspoll2`/`Newspoll3`, `YouGov`/`YouGov2`,
#' `Resolve`/`ResolvePM`/`ResolvePM2`) pool cleanly.
#' @param region Poll region.
#' @param polls Data frame/data.table with `firm` and `date`.
#' @param eras Optional output of [poll_method_eras()].
#' @param alias Optional output of `poll_wiki_alias()`.
#' @return List with `method` and `fm_key` character vectors.
#' @export
poll_firm_mode_keys <- function(region, polls, eras = NULL, alias = NULL) {
  if (!nrow(polls)) return(list(method = character(0), fm_key = character(0)))
  if (is.null(alias)) {
    if (!exists("alias", envir = .poll_method_prec_cache, inherits = FALSE)) {
      assign("alias", tryCatch(poll_wiki_alias(poll_wiki_path()), error = function(e) NULL), envir = .poll_method_prec_cache)
    }
    alias <- get("alias", envir = .poll_method_prec_cache, inherits = FALSE)
  }
  pm <- poll_method_class_fine(region, polls, eras = eras, alias = alias)
  fl <- tolower(as.character(polls$firm))
  pm[grepl("resolve", fl) & pm == "mixed"] <- "online"
  pm[grepl("insightfully", fl) & pm == "unknown"] <- "online"
  fc <- if (!is.null(alias) && nrow(alias)) .ps_canon(polls$firm, alias) else gsub("[^a-z0-9]", "", fl)
  list(method = pm, fm_key = paste0(fc, "::", pm))
}

#' Completed-election excess poll errors tagged by method and canonical firm-mode
#'
#' Same structure as [poll_method_precision_table()], adding `fm_key` (canonical
#' firm x fine method) and including `ONP` alongside `ALP`, `LNP`, `GRN`.
#' @param regions Poll regions to scan.
#' @param parties Party columns to score (default `c("ALP", "LNP", "GRN", "ONP")`).
#' @return data.table with `region`, `year`, `election_date`, `is_fed`, `method`,
#'   `fm_key`, `party`, `rel_err`, `w20`.
#' @export
poll_method_firm_precision_table <- function(regions = c("fed", "vic", "nsw", "qld", "wa", "sa"),
                                             parties = c("ALP", "LNP", "GRN", "ONP")) {
  ckey <- paste("ftbl", paste(sort(regions), collapse = ","), paste(parties, collapse = ","))
  if (exists(ckey, envir = .poll_method_prec_cache, inherits = FALSE)) {
    return(get(ckey, envir = .poll_method_prec_cache, inherits = FALSE))
  }
  cycles <- load_election_cycles()
  ev <- load_eventual_results()
  out <- list()
  for (rg in regions) {
    if (!file.exists(anchor_data_path(sprintf("poll-data-%s.csv", rg), must_exist = FALSE))) next
    pl <- tryCatch(suppressMessages(load_polls(rg)), error = function(e) NULL)
    if (is.null(pl) || !nrow(pl)) next
    if ("NAT" %in% names(pl)) {
      both_na <- is.na(pl$LNP) & is.na(pl$NAT)
      pl$LNP <- rowSums(cbind(pl$LNP, pl$NAT), na.rm = TRUE)
      pl$LNP[both_na] <- NA_real_
    }
    fk <- poll_firm_mode_keys(rg, pl)
    cy <- cycles[cycles$region == rg]
    for (k in seq_len(nrow(cy))) {
      el_end <- cy$end[k]; el_yr <- cy$year[k]; el_start <- cy$start[k]
      inn <- which(pl$date > el_start & pl$date < el_end)
      if (!length(inn)) next
      days_out <- as.numeric(el_end - pl$date[inn])
      w7 <- 2^(-days_out / 7)
      w20 <- 2^(-days_out / 20)
      for (p in intersect(parties, names(pl))) {
        hit <- which(ev$region == rg & ev$year == el_yr & ev$party == p)
        if (!length(hit)) next
        act <- ev$actual[hit[1]]
        y <- pl[[p]][inn]
        ok <- is.finite(y)
        if (sum(ok) < 2L) next
        e <- y[ok] - act
        sh <- sum(w7[ok] * e) / sum(w7[ok])
        out[[length(out) + 1L]] <- data.table::data.table(
          region = rg, year = el_yr, election_date = as.Date(el_end),
          is_fed = as.integer(rg == "fed"),
          method = fk$method[inn][ok], fm_key = fk$fm_key[inn][ok],
          party = p, rel_err = e - sh, w20 = w20[ok]
        )
      }
    }
  }
  tab <- if (length(out)) data.table::rbindlist(out) else data.table::data.table(
    region = character(), year = integer(), election_date = as.Date(character()),
    is_fed = integer(), method = character(), fm_key = character(),
    party = character(), rel_err = numeric(), w20 = numeric()
  )
  assign(ckey, tab, envir = .poll_method_prec_cache)
  tab
}

#' Time-forward hierarchical Method -> Firm precision weights
#'
#' Strictly time-forward (`election_date < as_of`): first shrinks each fine
#' method's excess error variance toward the pooled variance `v0` (`k_m`
#' pseudo-polls), then shrinks each canonical firm-mode's variance toward its
#' own method's shrunk variance (`k_f` pseudo-polls). Unseen firms fall back to
#' their method multiplier `w_m`. Clamped to `[0.35, 2.0]`.
#' @param region Target poll region.
#' @param as_of Date; only elections strictly before `as_of` are used.
#' @param era_hl Half-life in years for decaying older elections (default 5).
#' @param k_m Pseudo-poll shrinkage of method variance toward pooled `v0` (default 8).
#' @param k_f Pseudo-poll shrinkage of firm-mode variance toward its method prior (default 12).
#' @param tab Optional pre-built error table (for unit testing).
#' @return List `w_f` (named by `fm_key`) and `w_m` (named by `method`), or `NULL`
#'   when fewer than 20 historical rows exist before `as_of`.
#' @export
poll_method_firm_precision_weights <- function(region, as_of, era_hl = 5, k_m = 8, k_f = 12, tab = NULL) {
  as_of_d <- as.Date(as_of)
  if (!is.finite(as_of_d)) return(NULL)
  custom_tab <- !is.null(tab)
  ckey <- if (!custom_tab) paste("hw", region, as.character(as_of_d), era_hl, k_m, k_f) else NULL
  if (!custom_tab && exists(ckey, envir = .poll_method_prec_cache, inherits = FALSE)) {
    return(get(ckey, envir = .poll_method_prec_cache, inherits = FALSE))
  }
  if (is.null(tab)) tab <- poll_method_firm_precision_table()
  if (!nrow(tab)) return(NULL)
  used <- tab[tab$election_date < as_of_d]
  if (nrow(used) < 20L) {
    if (!custom_tab) assign(ckey, NULL, envir = .poll_method_prec_cache)
    return(NULL)
  }
  stopifnot(all(used$election_date < as_of_d))
  age_yr <- as.numeric(as_of_d - used$election_date) / 365.25
  era_w <- 0.5^(age_yr / era_hl)
  tgt_fed <- as.integer(identical(region, "fed"))
  sim_w <- ifelse(used$region == region, 3.0, ifelse(used$is_fed == tgt_fed, 2.0, 1.0))
  wt <- used$w20 * era_w * sim_w
  v0 <- sum(wt * used$rel_err^2) / sum(wt)
  if (!is.finite(v0) || v0 <= 0) return(NULL)
  tmp_m <- data.table::data.table(method = used$method, wt = wt, sq = used$rel_err^2)
  agg_m <- tmp_m[, list(n = sum(wt), v = sum(wt * sq) / sum(wt)), by = "method"]
  vm_sh <- (agg_m$n * agg_m$v + k_m * v0) / (agg_m$n + k_m)
  vm_map <- stats::setNames(vm_sh, agg_m$method)
  w_m <- stats::setNames(pmin(2.0, pmax(0.35, v0 / vm_sh)), agg_m$method)

  tmp_f <- data.table::data.table(fkey = used$fm_key, method = used$method, wt = wt, sq = used$rel_err^2)
  agg_f <- tmp_f[, list(n = sum(wt), v = sum(wt * sq) / sum(wt)), by = c("fkey", "method")]
  v_prior <- ifelse(agg_f$method %in% names(vm_map), unname(vm_map[agg_f$method]), v0)
  vf_sh <- (agg_f$n * agg_f$v + k_f * v_prior) / (agg_f$n + k_f)
  w_f <- stats::setNames(pmin(2.0, pmax(0.35, v0 / vf_sh)), agg_f$fkey)
  res <- list(w_f = w_f, w_m = w_m)
  if (!custom_tab) assign(ckey, res, envir = .poll_method_prec_cache)
  res
}
