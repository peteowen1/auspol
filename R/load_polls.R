#' Load voting-intention polls for a region
#'
#' Reads the anchor project's hand-maintained poll file
#' (`poll-data-<region>.csv`) into a tidy data.table. Party first-preference
#' columns like "ALP FP" become `ALP`; `#N/A` becomes `NA`. The published TPP
#' (`@TPP`, ALP share) is kept for display/validation only — forecasts derive
#' TPP from first preferences, matching the anchor methodology.
#'
#' @param region One of "fed", "nsw", "vic", "qld", "wa", "sa" (the anchor's
#'   files), or "nt", read from
#'   `external/reference/anchor-supplement/poll-data-nt.csv` because the anchor
#'   has no NT file (`scripts/build_nt_polls.R`), or "tas" / "act", read from
#'   `poll-data-tas.csv` / `poll-data-act.csv` in the same folder
#'   (`scripts/build_tas_act_polls.R`; the ACT file is three hand-keyed polls).
#' @return data.table with columns `date`, `firm`, `tpp_published`, one
#'   numeric column per party, and — only when the source file carries them —
#'   `gl_approve` and `gl_disapprove`. Sets attributes `parties` AND `region`;
#'   the latter is relied on by [cycle_polls()] and [unfold_others()].
#' @export
load_polls <- function(region = "fed") {
  # A REGION THE ANCHOR DOES NOT COVER (the Northern Territory, 2026-10-13) is
  # read from our own file in the anchor's shape,
  # external/reference/anchor-supplement/poll-data-<region>.csv, built from our
  # Wikipedia scrape (scripts/build_nt_polls.R). The anchor file always wins
  # where it exists, so no existing region can change here.
  path <- anchor_data_path(sprintf("poll-data-%s.csv", region), must_exist = FALSE)
  supplement <- FALSE
  if (!file.exists(path)) {
    sp <- file.path(pkg_root(), "external", "reference", "anchor-supplement", sprintf("poll-data-%s.csv", region))
    if (!file.exists(sp)) path <- anchor_data_path(sprintf("poll-data-%s.csv", region))  # the anchor's own error
    else {
      path <- sp; supplement <- TRUE
      message(sprintf("polls[%s]: no anchor poll file; reading our supplement %s", region, sp))
    }
  }
  raw <- data.table::fread(path, na.strings = c("#N/A", "", "NA"))

  party_cols <- grep(" FP$", names(raw), value = TRUE)
  parties <- sub(" FP$", "", party_cols)

  # WESTERN AUSTRALIA CALLS THE LIBERALS "LIB"; EVERY OTHER FILE SAYS "LNP".
  # Checked across all six: fed/nsw/qld/sa/vic use `LNP FP`, wa uses `LIB FP`
  # and additionally breaks out `NAT FP`, which classify_party() folds into LNP
  # anyway.
  #
  # Unmapped, the trend model finds no LNP series for WA, so
  # statewide_draws_as_at() FOLDS the Liberal Party into OTH as though it were
  # an unpollable minor -- then reconstructs it from its share of the prior
  # election's minor bucket. The result is not subtly wrong. wa2017: ALP
  # predicted 16.5 against an actual 42.2, LNP 61.0 against 36.6, while GRN
  # came out at 8.9 against 8.9. The two-party TOTAL was right (77.5 vs 78.8)
  # and the SPLIT was inverted, which is what made it look like a sign error
  # rather than a naming one.
  #
  # Pooled over the 22 pairs this was the entire major-party bias in the
  # predicted statewide: ALP -6.84 and LNP +3.47 with WA in, ALP -1.23 and
  # LNP -1.35 with WA out. Found 2026-09-11 while building level-pred.csv.
  if (identical(region, "wa")) {
    if ("LIB" %in% parties && !"LNP" %in% parties) {
      names(raw)[match("LIB FP", names(raw))] <- "LNP FP"
      party_cols[match("LIB", parties)] <- "LNP FP"
      parties[match("LIB", parties)] <- "LNP"
    }
  }
  out <- data.table::data.table(
    date = as.Date(raw$MidDate),
    firm = trimws(raw$Firm),
    tpp_published = suppressWarnings(as.numeric(raw$`@TPP`))
  )
  for (i in seq_along(party_cols)) {
    out[[parties[i]]] <- suppressWarnings(as.numeric(raw[[party_cols[i]]]))
  }
  if ("GLApp" %in% names(raw)) {
    out$gl_approve <- suppressWarnings(as.numeric(raw$GLApp))
    out$gl_disapprove <- suppressWarnings(as.numeric(raw$GLDis))
  }
  data.table::setattr(out, "parties", parties)
  # AUSPOL_POLL_SOURCE = "layered" (shipped): our Wikipedia scrape over AE's file (R/poll_source.R); "ae" = AE alone.
  # The supplement IS our Wikipedia scrape, so layering the scrape over it again
  # would only re-match every poll to itself.
  if (identical(poll_source_mode(), "layered") && !supplement) {
    out <- poll_layer(out, region)
    data.table::setattr(out, "parties", parties)
  }
  data.table::setattr(out, "region", region)

  sanity_check_polls(out, region, min_rows = if (supplement) 1L else 101L)
  out
}

#' @keywords internal
sanity_check_polls <- function(polls, region, min_rows = 101L) {
  parties <- attr(polls, "parties")
  n <- nrow(polls)
  dr <- range(polls$date, na.rm = TRUE)
  # 101 rows for an anchor file (a truncated download reads as a thin one); a
  # supplement region (the NT has 8 polls in 2012-2024) only has to be non-empty.
  stopifnot(n >= min_rows, dr[1] >= as.Date("1940-01-01"), dr[2] <= Sys.Date() + 14)

  fp <- as.matrix(polls[, parties, with = FALSE])
  sums <- rowSums(fp, na.rm = TRUE)
  # Modern polls (reporting >= 3 parties) should sum near 100
  modern <- rowSums(!is.na(fp)) >= 3
  # A row whose Others is deliberately blank (R/poll_source.R: a party missing that nearby polls report) does not
  # sum to 100 by design; the check is for parsing errors, so leave those rows out of it.
  if ("OTH" %in% parties) modern <- modern & !is.na(polls$OTH)
  bad <- modern & (sums < 95 | sums > 105)
  message(sprintf(
    "polls[%s]: %d rows, %s to %s, %d firms; %d/%d modern rows with FP sums outside 95-105",
    region, n, dr[1], dr[2], data.table::uniqueN(polls$firm), sum(bad), sum(modern)
  ))
  if (sum(bad) > 0.02 * sum(modern)) {
    warning("More than 2% of modern polls have FP sums far from 100 - check parsing")
  }
  invisible(polls)
}

#' Load election cycle boundaries
#'
#' @return data.table: `year`, `region`, `start`, `end` (election day).
#' @export
load_election_cycles <- function() {
  # Read via read_anchor_csv(), not fread(). This is a hand-maintained file in
  # the same directory as preference-estimates.csv, which already carries
  # trailing "#comment" fields on some rows — and fread STOPS EARLY on the
  # first such row without erroring. That is the bug that once trained the
  # fundamentals model on 62% of its data. The file is uniform today; this
  # stops a future annotation silently truncating the cycle table.
  raw <- read_anchor_csv("election-cycles.csv",
                         c("year", "region", "start", "end"))
  raw[, `:=`(year = as.integer(year), region = as.character(region),
             start = as.Date(start), end = as.Date(end))]
  out <- raw[!is.na(year) & !is.na(start) & !is.na(end)]
  # Tasmania and the ACT (2026-10-14): the anchor has no cycles for them; ours are
  # in the supplement (headerless year,region,start,end), added only for a
  # (year, region) the anchor lacks.
  sp <- file.path(pkg_root(), "external", "reference", "anchor-supplement", "election-cycles-extra.csv")
  if (file.exists(sp)) {
    ex <- data.table::fread(sp, header = FALSE, col.names = c("year", "region", "start", "end"), showProgress = FALSE)
    ex[, `:=`(year = as.integer(year), region = as.character(region), start = as.Date(start), end = as.Date(end))]
    ex <- ex[!paste(year, region) %in% paste(out$year, out$region)]
    out <- rbind(out, ex[, names(out), with = FALSE], fill = TRUE)
  }
  if (nrow(out) < 60) {
    warning(sprintf("election-cycles.csv parsed only %d rows - expected ~77",
                    nrow(out)))
  }
  out[]
}

#' Load prior (previous-election) results
#'
#' One row per (cycle year, region, party): the party's vote share at the
#' elections preceding that cycle, most recent first.
#'
#' @return data.table: `year`, `region`, `party`, `prev1`..`prevN`.
#' @export
load_prior_results <- function() {
  lines <- readLines(anchor_data_path("prior-results.csv"), warn = FALSE)
  # Tasmania and the ACT (2026-10-14): rows in the anchor's shape from our own
  # supplement (statewide first preferences, most recent election first).
  sp <- file.path(pkg_root(), "external", "reference", "anchor-supplement", "prior-results-extra.csv")
  if (file.exists(sp)) lines <- c(lines, readLines(sp, warn = FALSE))
  parts <- strsplit(lines, ",")
  parts <- parts[vapply(parts, length, 1L) >= 4]
  n_prev <- max(vapply(parts, length, 1L)) - 3L
  rows <- lapply(parts, function(p) {
    vals <- suppressWarnings(as.numeric(p[4:length(p)]))
    c(p[1], p[2], sub(" FP$", "", p[3]), vals, rep(NA_real_, n_prev - length(vals)))
  })
  dt <- data.table::as.data.table(do.call(rbind, rows))
  data.table::setnames(dt, c("year", "region", "party", paste0("prev", seq_len(n_prev))))
  dt[, year := as.integer(year)]
  for (col in paste0("prev", seq_len(n_prev))) {
    dt[, (col) := suppressWarnings(as.numeric(get(col)))]
  }
  .apply_prior_corrections(dt)
}

#' Corrections to the anchor's prior-results table, applied and printed
#'
#' `external/reference/anchor-corrections/prior-results.csv` holds one row per
#' wrong cell: `year`, `region`, `party`, `slot` (`prev1`...), the corrected
#' `value`, the anchor's wrong value `was`, and a `source`. A cell still at
#' `was` is corrected; a cell already at `value` means upstream fixed it (the row
#' can go); anything else means upstream changed it to a third value and the
#' correction stops rather than overwrite something it has not seen.
#' 2026-10-08: nsw2027 `@TPP` prev1 carried the Coalition's 2023 primary
#' (35.37) instead of Labor's 2023 two-party share (54.27).
#' @keywords internal
.apply_prior_corrections <- function(dt) {
  f <- file.path(pkg_root(), "external", "reference", "anchor-corrections", "prior-results.csv")
  if (!file.exists(f)) return(dt[])
  cr <- data.table::fread(f, showProgress = FALSE)
  if (!nrow(cr)) return(dt[])
  for (i in seq_len(nrow(cr))) {
    k <- which(dt$year == cr$year[i] & dt$region == cr$region[i] & dt$party == cr$party[i])
    sl <- cr$slot[i]
    if (length(k) != 1L || !sl %in% names(dt))
      stop("PRC! prior-results correction ", cr$year[i], " ", cr$region[i], " ", cr$party[i], " ", sl, " matches ", length(k), " row(s)")
    cur <- dt[[sl]][k]
    if (isTRUE(abs(cur - cr$value[i]) < 0.005)) {
      cat(sprintf("PRC  %d %s %s %s already %.2f upstream: this correction can be removed\n", cr$year[i], cr$region[i], cr$party[i], sl, cur))
    } else if (isTRUE(abs(cur - cr$was[i]) < 0.005)) {
      data.table::set(dt, i = k, j = sl, value = cr$value[i])
      cat(sprintf("PRC  %d %s %s %s corrected %.2f -> %.2f (anchor value wrong; %s)\n",
                  cr$year[i], cr$region[i], cr$party[i], sl, cr$was[i], cr$value[i], basename(f)))
    } else {
      stop("PRC! ", cr$year[i], " ", cr$region[i], " ", cr$party[i], " ", sl, " is ", cur, " upstream, neither the wrong value ",
           cr$was[i], " nor the correction ", cr$value[i], ": re-check it")
    }
  }
  dt[]
}

#' Load preference flow estimates (share of each party's preferences to ALP)
#'
#' A second numeric column, where present, is the exhaust rate (share of the
#' party's ballots that express no major-party preference) - nonzero under
#' optional preferential voting (NSW, and Qld before 2016).
#'
#' @return data.table: `year`, `region`, `party`, `flow_alp`, `exhaust`
#'   (percent).
#' @export
load_preference_flows <- function() {
  lines <- readLines(anchor_data_path("preference-estimates.csv"), warn = FALSE)
  parts <- strsplit(lines, ",")
  parts <- parts[vapply(parts, length, 1L) >= 4]
  dt <- data.table::rbindlist(lapply(parts, function(p) {
    exh <- if (length(p) >= 5) suppressWarnings(as.numeric(p[5])) else NA_real_
    data.table::data.table(
      year = as.integer(p[1]),
      region = p[2],
      party = sub(" FP$", "", p[3]),
      flow_alp = suppressWarnings(as.numeric(p[4])),
      exhaust = data.table::fifelse(is.na(exh), 0, exh)
    )
  }))
  dt[!is.na(flow_alp)]
}

#' Preference flows for a cycle, carrying forward when a year is missing
#'
#' The anchor's flow file is hand-maintained and incomplete: Victoria, for
#' instance, has estimates only for 2018, nothing for 2022 or 2026. Selecting
#' on year alone returns zero rows, and [derive_tpp()] then falls back to a
#' 50-50 split for every party — badly wrong for the Greens, who send about
#' 82% of their preferences to Labor. A silent 50-50 would move Victorian TPP
#' by several points with nothing failing.
#'
#' This carries each party's most recent estimate for that region forward to
#' the requested year, and says so. It never reaches across regions:
#' preference behaviour differs by state, and optional preferential voting
#' makes exhaust rates region-specific.
#'
#' @param flows From [load_preference_flows()].
#' @param year,region The cycle wanted.
#' @param quiet Suppress the carry-forward message.
#' @return data.table of the same shape, with a `flow_year` column recording
#'   which election each estimate actually came from.
#' @export
#' @param estimate Replace assumed flows with estimates from the observed
#'   record ([estimate_flows_for()]). A no-op for an election already held,
#'   where the file records what happened; for one still ahead, every value is
#'   an assumption and gets estimated. Defaults to TRUE because a hand-set or
#'   carried-forward number cannot respond to a new election, and this project
#'   estimates its assumptions rather than freezing them.
#' @param cycles From [load_election_cycles()]; loaded if missing.
#' @param as_of Date defining which elections count as already held.
flows_for <- function(flows, year, region, quiet = FALSE, estimate = TRUE,
                      cycles = NULL, as_of = Sys.Date()) {
  # NB: masks and orderings are computed OUTSIDE the data.table [ ] so that
  # the bare argument names `year` and `region` bind to this function's
  # parameters rather than to the same-named columns. Written the obvious way,
  # `flows[flows$region == region & flows$year <= year, ]` becomes
  # `region == region` — always TRUE — and silently returns every row for
  # every region, which handed Victoria the federal 2028 flows (Greens 88.19
  # instead of 81.94) and pushed its 2022 validation TPP 3 points high.
  keep <- flows$region == region & flows$year <= year
  avail <- flows[which(keep), ]
  if (!nrow(avail)) {
    stop("No preference flows at all for region '", region, "' up to ", year)
  }
  # Most recent estimate per party, at or before the requested year
  ord <- order(avail$party, -avail$year)
  avail <- avail[ord, ]
  out <- avail[which(!duplicated(avail$party)), ]
  data.table::setnames(out, "year", "flow_year")
  out$year <- year
  carried <- out[which(out$flow_year != year), ]
  if (nrow(carried) && !quiet) {
    message(sprintf(
      "  preference flows for %s %d: carried forward %s",
      region, year,
      paste(sprintf("%s (from %d)", carried$party, carried$flow_year),
            collapse = ", ")))
  }
  if (estimate) {
    # Estimation needs the election calendar to know which elections have
    # actually been held. That is a real dependency, but the failure it
    # produced was "Anchor data not found at .../election-cycles.csv" from two
    # calls down, which says nothing about why flows_for wanted it -- and it
    # appeared the moment estimation became the default, in tests that had
    # never touched the anchor before. Name the cause and the way out.
    if (is.null(cycles)) {
      cycles <- tryCatch(load_election_cycles(), error = function(e) {
        stop("flows_for(estimate = TRUE) needs the election calendar to tell ",
             "which elections have been held, and it could not be loaded: ",
             conditionMessage(e), "\n  Pass cycles = , or estimate = FALSE to ",
             "select a recorded flow without estimating.", call. = FALSE)
      })
    }
    out <- estimate_flows_for(out, flows, year, cycles = cycles,
                              as_of = as_of, quiet = quiet)
  }
  out[]
}

#' Restrict polls to one election cycle
#'
#' @param polls From [load_polls()].
#' @param year Election year identifying the cycle.
#' @param cycles From [load_election_cycles()]; loaded if missing.
#' @return Filtered polls with attributes `cycle_year`, `cycle_start`,
#'   `cycle_end` set.
#' @export
cycle_polls <- function(polls, year, cycles = NULL) {
  if (is.null(cycles)) cycles <- load_election_cycles()
  reg <- attr(polls, "region")
  # NB: masks computed OUTSIDE the data.table [ ] so bare names like `year`
  # bind to function arguments, not same-named columns.
  keep <- (cycles$year == year) & (cycles$region == reg)
  cyc <- cycles[which(keep), ]
  if (nrow(cyc) != 1) stop("No unique cycle for ", year, " ", reg)
  in_cycle <- polls$date >= cyc$start & polls$date <= cyc$end
  out <- polls[which(in_cycle), ]
  for (a in c("parties", "region")) data.table::setattr(out, a, attr(polls, a))
  data.table::setattr(out, "cycle_year", year)
  data.table::setattr(out, "cycle_start", cyc$start)
  data.table::setattr(out, "cycle_end", cyc$end)
  data.table::setattr(out, "election_date", cyc$end)
  out
}
