# NSW Electoral Commission (NSWEC) State General Election (SGE) Legislative Assembly
# media feed parser and live-night booth converter (NSWEC SGE/LGE Media Feed v6.3).
#
# Spec reference: external/reference/nswec/media-feed/nswec-state-and-local-election-media-feeds.pdf
# Filenames: <seq>-<event>-LA.xml.zip (e.g. 000001-SG2701-LA.xml.zip) or extracted .xml.
#
# Output shape matches vec_feed_read_lh() / night_booth_table() so night_run_update()
# (with automatic NSW OPV exhaustion via is_opv_election() + opv = TRUE) runs unchanged.

.nswec_booth_type <- function(name) {
  nm <- tolower(trimws(as.character(name)))
  out <- rep("ordinary", length(nm))
  out[nm == "postal" | grepl("^postal\\b", nm)] <- "postal"
  out[nm == "absent" | grepl("^absent\\b", nm)] <- "absent"
  out[nm %in% c("enrolment", "enrolment/provisional", "provisional") | grepl("enrolment|provisional|namav", nm)] <- "provisional"
  out[nm == "ivote" | grepl("pre-?poll|early|declared facility|mobile|ivote", nm)] <- "early"
  out
}

.nswec_vote_type_map <- c(
  Ordinary = "ordinary",
  PrePoll = "early",
  PrePollOrdinary = "early",
  DeclaredInstitution = "early",
  DeclaredFacility = "early",
  iVote = "early",
  Postal = "postal",
  Absent = "absent",
  Enrolment = "provisional",
  Provisional = "provisional",
  `Enrolment/Provisional` = "provisional"
)

.nswec_parse_tcp_node <- function(tcp_node) {
  if (inherits(tcp_node, "xml_missing")) return(NULL)
  mav <- tolower(trimws(as.character(xml2::xml_attr(tcp_node, "Maverick"))))
  if (mav %in% c("true", "yes", "1")) return(NULL)
  upd <- xml2::xml_attr(tcp_node, "Updated")
  if (!is.na(upd) && !nzchar(trimws(upd))) return(NULL)
  tc_cands <- xml2::xml_find_all(tcp_node, "*[local-name()='Candidate']")
  if (length(tc_cands) != 2L) return(NULL)
  cids <- as.character(xml2::xml_attr(xml2::xml_find_first(tc_cands, "*[local-name()='CandidateIdentifier']"), "Id"))
  votes <- suppressWarnings(as.numeric(xml2::xml_text(xml2::xml_find_first(tc_cands, "*[local-name()='Votes']"))))
  if (anyNA(cids) || any(!nzchar(cids)) || anyNA(votes)) return(NULL)
  exh_node <- xml2::xml_find_first(tcp_node, "*[local-name()='Exhausted']/*[local-name()='Votes']")
  if (inherits(exh_node, "xml_missing")) exh_node <- xml2::xml_find_first(tcp_node, "*[local-name()='Exhausted']")
  exh <- if (inherits(exh_node, "xml_missing")) NA_real_ else suppressWarnings(as.numeric(xml2::xml_text(exh_node)))
  list(
    rows = data.table::data.table(candidate_id = cids, votes = votes),
    exhausted = exh
  )
}

.nswec_parse_dop_final <- function(cn) {
  dop_node <- xml2::xml_find_first(cn, "*[local-name()='DistributionOfPreferences' or local-name()='PreferenceDistribution']")
  if (inherits(dop_node, "xml_missing")) return(NULL)
  counts <- xml2::xml_find_all(dop_node, ".//*[local-name()='Count']")
  if (!length(counts)) return(NULL)
  cnums <- suppressWarnings(as.integer(xml2::xml_attr(counts, "Number")))
  if (all(is.na(cnums))) cnums <- suppressWarnings(as.integer(xml2::xml_attr(counts, "CountNumber")))
  last_idx <- if (any(is.finite(cnums))) which.max(cnums) else length(counts)
  last_cnt <- counts[[last_idx]]
  cands <- xml2::xml_find_all(last_cnt, "*[local-name()='Candidate']")
  if (!length(cands)) return(NULL)
  cids <- as.character(xml2::xml_attr(xml2::xml_find_first(cands, "*[local-name()='CandidateIdentifier']"), "Id"))
  v_txt <- xml2::xml_text(xml2::xml_find_first(cands, "*[local-name()='ProgressiveTotal' or local-name()='TotalVotes' or local-name()='Votes']"))
  votes <- suppressWarnings(as.numeric(v_txt))
  keep <- !is.na(cids) & nzchar(cids) & is.finite(votes) & votes > 0
  if (sum(keep) != 2L) return(NULL)
  exh_node <- xml2::xml_find_first(last_cnt, "*[local-name()='Exhausted']/*[local-name()='ProgressiveTotal' or local-name()='Votes']")
  if (inherits(exh_node, "xml_missing")) exh_node <- xml2::xml_find_first(last_cnt, "*[local-name()='Exhausted']")
  exh <- if (inherits(exh_node, "xml_missing")) NA_real_ else suppressWarnings(as.numeric(xml2::xml_text(exh_node)))
  list(
    rows = data.table::data.table(candidate_id = cids[keep], votes = votes[keep]),
    exhausted = exh
  )
}

#' Newest NSWEC LA snapshot in a folder of media-feed XML/ZIP files
#'
#' Selects the highest sequence-numbered (`000042-SG2701-LA.xml.zip`) or newest
#' timestamped (`*_YYYYMMDD_HHMMSS.xml(.zip)`) snapshot in `dir`.
#'
#' @param dir Folder holding NSWEC media-feed XML or ZIP snapshots.
#' @param event Optional event code filter (e.g. `"SG2701"`).
#' @return Path to the newest snapshot, or `NA_character_` if none found.
#' @export
nswec_feed_latest <- function(dir, event = NULL) {
  if (!dir.exists(dir)) return(NA_character_)
  f <- list.files(dir, pattern = "\\.(xml|xml\\.zip|zip)$", full.names = TRUE,
                  recursive = TRUE, ignore.case = TRUE)
  if (!length(f)) return(NA_character_)
  bn <- basename(f)
  if (!is.null(event) && nzchar(event)) {
    f <- f[grepl(event, bn, ignore.case = TRUE)]
    bn <- basename(f)
  }
  if (!length(f)) return(NA_character_)
  # Prefer explicit YYYYMMDD_HHMMSS stamps if present, else leading sequence numbers, else lexical basename.
  has_ts <- grepl("[0-9]{8}_[0-9]{6}", bn)
  if (all(has_ts)) {
    key <- sub(".*([0-9]{8}_[0-9]{6}).*", "\\1", bn)
    return(f[order(key, bn, decreasing = TRUE)][1L])
  }
  has_seq <- grepl("^[0-9]+[-_]", bn)
  if (any(has_seq)) {
    seq_n <- suppressWarnings(as.numeric(sub("^([0-9]+)[-_].*", "\\1", bn)))
    seq_n[!has_seq] <- -Inf
    return(f[order(seq_n, bn, decreasing = TRUE)][1L])
  }
  f[order(bn, decreasing = TRUE)][1L]
}

#' Classify a parsed NSWEC LA feed into the site's canonical lifecycle status
#'
#' Returns `"final"` only when all `expected_seats` districts are present and
#' officially declared (`Declared == true`); prevents premature final banners or
#' stale `"PAUSED"` alarms during counting week.
#'
#' @param feed Output of [nswec_feed_read_la()].
#' @param expected_seats Total Legislative Assembly districts (93 for NSW).
#' @return One of `"pre"`, `"live"`, `"counting_week"`, `"final"`.
#' @export
nswec_feed_status <- function(feed, expected_seats = 93L) {
  ct <- feed$contests
  if (is.null(ct) || !nrow(ct)) return("pre")
  phase <- tolower(trimws(as.character(feed$meta$phase %||% "")))
  n_decl <- sum(isTRUE_vec <- !is.na(ct$declared) & ct$declared)
  if (nrow(ct) >= as.integer(expected_seats) && n_decl >= as.integer(expected_seats)) {
    return("final")
  }
  if (phase %in% c("checkcount", "distribution", "postelection", "countingweek", "final")) {
    return("counting_week")
  }
  tot_votes <- sum(feed$candidates$votes, na.rm = TRUE)
  if (tot_votes <= 0 && n_decl == 0L) return("pre")
  if (n_decl > 0L) return("counting_week")
  "live"
}

#' Read a NSWEC SGE Legislative Assembly media-feed XML (or .xml.zip) snapshot
#'
#' Parses the official NSWEC Media Feed v6.3 Legislative Assembly XML structure:
#' `MediaFeed/Election/House/Contests/Contest` with `PollingDistrictIdentifier`,
#' `Enrolment`, `FirstPreferences`, `TwoCandidatePreferred` (and final-declared
#' `DistributionOfPreferences` / `PreferenceDistribution` fallback), and `PollingPlaces`.
#'
#' @param path Path to a `.xml` or `.xml.zip` NSWEC LA media-feed file.
#' @return List matching the live-night feed contract: `meta`, `contests`,
#'   `candidates`, `by_type`, `booths`, `booth_tcp`, `tcp_district`.
#' @export
nswec_feed_read_la <- function(path) {
  if (!file.exists(path)) stop("NSWEC feed file not found: ", path, call. = FALSE)
  xml_path <- path
  tmp_dir <- NULL
  if (grepl("[.]zip$", path, ignore.case = TRUE)) {
    tmp_dir <- tempfile("nswec_la_")
    dir.create(tmp_dir, recursive = TRUE)
    on.exit(unlink(tmp_dir, recursive = TRUE), add = TRUE)
    files <- utils::unzip(path, exdir = tmp_dir)
    xmls <- files[grepl("[.]xml$", files, ignore.case = TRUE)]
    if (!length(xmls)) stop("NSWEC zip contains no .xml file: ", path, call. = FALSE)
    xml_path <- xmls[1L]
  }
  doc <- xml2::read_xml(xml_path)
  root <- xml2::xml_root(doc)
  meta <- list(
    id = xml2::xml_attr(root, "Id"),
    created = xml2::xml_attr(root, "Created"),
    phase = xml2::xml_attr(root, "Phase"),
    verbose = xml2::xml_attr(root, "Verbose"),
    event_id = xml2::xml_attr(xml2::xml_find_first(root, ".//*[local-name()='EventIdentifier']"), "Id"),
    event_name = xml2::xml_text(xml2::xml_find_first(root, ".//*[local-name()='EventIdentifier']/*[local-name()='EventName']"))
  )

  contests_nodes <- xml2::xml_find_all(root, ".//*[local-name()='House']/*[local-name()='Contests']/*[local-name()='Contest']")
  if (!length(contests_nodes)) {
    contests_nodes <- xml2::xml_find_all(root, ".//*[local-name()='Contest']")
  }

  con_list <- list(); cand_list <- list(); bt_list <- list(); b_list <- list(); btcp_list <- list(); dtcp_list <- list()

  for (cn in contests_nodes) {
    pd <- xml2::xml_find_first(cn, "*[local-name()='PollingDistrictIdentifier']")
    cid_node <- xml2::xml_find_first(cn, "*[local-name()='ContestIdentifier']")
    did <- xml2::xml_attr(pd, "Id")
    if (is.na(did) || !nzchar(did)) did <- xml2::xml_attr(cid_node, "Id")
    dname <- xml2::xml_text(xml2::xml_find_first(pd, "*[local-name()='Name']"))
    if (is.na(dname) || !nzchar(dname)) dname <- xml2::xml_text(xml2::xml_find_first(cid_node, "*[local-name()='ContestName']"))
    dname <- trimws(dname)
    enr <- suppressWarnings(as.numeric(xml2::xml_text(xml2::xml_find_first(cn, "*[local-name()='Enrolment']"))))
    decl <- tolower(trimws(xml2::xml_text(xml2::xml_find_first(cn, "*[local-name()='Declared']")))) %in% c("true", "yes", "1")

    fp_node <- xml2::xml_find_first(cn, "*[local-name()='FirstPreferences']")
    pp_ret <- suppressWarnings(as.integer(xml2::xml_attr(fp_node, "PollingPlacesReturned")))
    pp_exp <- suppressWarnings(as.integer(xml2::xml_attr(fp_node, "PollingPlacesExpected")))
    formal_v <- suppressWarnings(as.numeric(xml2::xml_text(xml2::xml_find_first(fp_node, "*[local-name()='Formal']/*[local-name()='Votes']"))))
    informal_v <- suppressWarnings(as.numeric(xml2::xml_text(xml2::xml_find_first(fp_node, "*[local-name()='Informal']/*[local-name()='Votes']"))))

    # District-level 2CP: prefer TwoCandidatePreferred, falling back to final Count of
    # DistributionOfPreferences / PreferenceDistribution when declared XML drops 2CP.
    tcp_parsed <- .nswec_parse_tcp_node(xml2::xml_find_first(cn, "*[local-name()='TwoCandidatePreferred']"))
    tcp_source <- "none"
    if (!is.null(tcp_parsed)) {
      tcp_source <- "two_candidate_preferred"
    } else {
      tcp_parsed <- .nswec_parse_dop_final(cn)
      if (!is.null(tcp_parsed)) tcp_source <- "distribution_of_preferences"
    }
    if (!is.null(tcp_parsed)) {
      dtcp_list[[length(dtcp_list) + 1L]] <- data.table::data.table(
        district_id = as.character(did),
        candidate_id = tcp_parsed$rows$candidate_id,
        votes = tcp_parsed$rows$votes,
        exhausted = tcp_parsed$exhausted,
        source = tcp_source
      )
    }

    con_list[[length(con_list) + 1L]] <- data.table::data.table(
      district_id = as.character(did), district = dname, enrolment = enr,
      declared = decl, pp_returned = pp_ret, pp_expected = pp_exp,
      formal = formal_v, informal = informal_v, tcp_source = tcp_source
    )

    # Candidates + VotesByType
    cands <- xml2::xml_find_all(fp_node, "*[local-name()='Candidate']")
    for (ca in cands) {
      ca_id_node <- xml2::xml_find_first(ca, "*[local-name()='CandidateIdentifier']")
      ca_id <- as.character(xml2::xml_attr(ca_id_node, "Id"))
      ca_name <- trimws(xml2::xml_text(xml2::xml_find_first(ca_id_node, "*[local-name()='CandidateName']")))
      ind <- tolower(trimws(as.character(xml2::xml_attr(ca, "Independent")))) %in% c("true", "yes", "1")
      elec <- tolower(trimws(xml2::xml_text(xml2::xml_find_first(ca, "*[local-name()='Elected']")))) %in% c("true", "yes", "1")
      aff_id_node <- xml2::xml_find_first(ca, "*[local-name()='Affiliation']/*[local-name()='AffiliationIdentifier']")
      aff_id <- if (inherits(aff_id_node, "xml_missing")) NA_character_ else as.character(xml2::xml_attr(aff_id_node, "Id"))
      aff_code <- if (inherits(aff_id_node, "xml_missing")) NA_character_ else as.character(xml2::xml_attr(aff_id_node, "ShortCode"))
      aff_name <- if (inherits(aff_id_node, "xml_missing")) NA_character_ else trimws(xml2::xml_text(xml2::xml_find_first(aff_id_node, "*[local-name()='RegisteredName']")))
      if (is.na(aff_name) || !nzchar(aff_name)) aff_name <- if (ind) "Independent" else aff_code
      tot_v <- suppressWarnings(as.numeric(xml2::xml_text(xml2::xml_find_first(ca, "*[local-name()='Votes']"))))
      cand_list[[length(cand_list) + 1L]] <- data.table::data.table(
        district_id = as.character(did), candidate_id = ca_id, name = ca_name,
        independent = ind, elected = elec, affiliation_id = aff_id, party_name = aff_name, votes = tot_v
      )
      vbts <- xml2::xml_find_all(ca, "*[local-name()='VotesByType']/*[local-name()='Votes']")
      if (length(vbts)) {
        bt_list[[length(bt_list) + 1L]] <- data.table::data.table(
          district_id = as.character(did), candidate_id = ca_id,
          vote_type = as.character(xml2::xml_attr(vbts, "Type")),
          votes = suppressWarnings(as.numeric(xml2::xml_text(vbts)))
        )
      }
    }

    # Polling places (ordinary + DV types: Absent, Postal, Enrolment/Provisional, iVote, Pre-Poll)
    pps <- xml2::xml_find_all(cn, "*[local-name()='PollingPlaces']/*[local-name()='PollingPlace']")
    for (pp in pps) {
      ppi <- xml2::xml_find_first(pp, "*[local-name()='PollingPlaceIdentifier']")
      pp_id <- as.character(xml2::xml_attr(ppi, "Id"))
      pp_name <- trimws(as.character(xml2::xml_attr(ppi, "Name")))
      pp_type <- .nswec_booth_type(pp_name)

      pfp <- xml2::xml_find_all(pp, "*[local-name()='FirstPreferences']/*[local-name()='Candidate']")
      if (length(pfp)) {
        b_list[[length(b_list) + 1L]] <- data.table::data.table(
          district_id = as.character(did), booth_id = pp_id, booth = pp_name, booth_type = pp_type,
          candidate_id = as.character(xml2::xml_attr(xml2::xml_find_first(pfp, "*[local-name()='CandidateIdentifier']"), "Id")),
          votes = suppressWarnings(as.numeric(xml2::xml_text(xml2::xml_find_first(pfp, "*[local-name()='Votes']"))))
        )
      }

      ptcp <- .nswec_parse_tcp_node(xml2::xml_find_first(pp, "*[local-name()='TwoCandidatePreferred']"))
      if (!is.null(ptcp)) {
        btcp_list[[length(btcp_list) + 1L]] <- data.table::data.table(
          district_id = as.character(did), booth_id = pp_id, booth = pp_name, vote_type = pp_type,
          candidate_id = ptcp$rows$candidate_id,
          votes = ptcp$rows$votes
        )
      }
    }
  }

  empty_con <- data.table::data.table(district_id = character(), district = character(), enrolment = numeric(), declared = logical(), pp_returned = integer(), pp_expected = integer(), formal = numeric(), informal = numeric(), tcp_source = character())
  empty_cand <- data.table::data.table(district_id = character(), candidate_id = character(), name = character(), independent = logical(), elected = logical(), affiliation_id = character(), party_name = character(), votes = numeric())
  empty_bt <- data.table::data.table(district_id = character(), candidate_id = character(), vote_type = character(), votes = numeric())
  empty_b <- data.table::data.table(district_id = character(), booth_id = character(), booth = character(), booth_type = character(), candidate_id = character(), votes = numeric())
  empty_btcp <- data.table::data.table(district_id = character(), booth_id = character(), booth = character(), vote_type = character(), candidate_id = character(), votes = numeric())
  empty_dtcp <- data.table::data.table(district_id = character(), candidate_id = character(), votes = numeric(), exhausted = numeric(), source = character())

  list(
    meta = meta,
    contests = if (length(con_list)) data.table::rbindlist(con_list, use.names = TRUE) else empty_con,
    candidates = if (length(cand_list)) data.table::rbindlist(cand_list, use.names = TRUE) else empty_cand,
    by_type = if (length(bt_list)) data.table::rbindlist(bt_list, use.names = TRUE) else empty_bt,
    booths = if (length(b_list)) data.table::rbindlist(b_list, use.names = TRUE) else empty_b,
    booth_tcp = if (length(btcp_list)) data.table::rbindlist(btcp_list, use.names = TRUE) else empty_btcp,
    tcp_district = if (length(dtcp_list)) data.table::rbindlist(dtcp_list, use.names = TRUE) else empty_dtcp
  )
}

#' Convert a parsed NSWEC LA snapshot into the booth table shape [night_run_update()] expects
#'
#' Handles NSWEC's DV polling-place naming (`Postal`, `Absent`, `Enrolment/Provisional`,
#' `Pre-Poll`/`iVote`), preserves exact candidate names for `night_class_split()`,
#' and builds zero-vote placeholders for listed ordinary polling places not yet returned.
#'
#' @param feed Output of [nswec_feed_read_la()].
#' @param places Optional data.table (`district, booth`) of expected ordinary polling places.
#' @param include_late Keep absent/provisional declaration votes (`FALSE` on election night).
#' @return List `live`, `counted`, `tcp`, `unmapped`, `n_placeholder_booths`, `n_unlisted_booths`.
#' @export
nswec_booth_table <- function(feed, places = NULL, include_late = FALSE) {
  cd <- data.table::copy(feed$candidates)
  dis <- feed$contests[, c("district_id", "district")]
  cd <- merge(cd, dis, by = "district_id", sort = FALSE)
  cd[, party := data.table::fifelse(independent | is.na(party_name) | !nzchar(party_name), "Independent", party_name)]
  cmap <- cd[, list(district_id, candidate_id, seat = district, party, candidate = name)]

  rows <- list()
  bo <- feed$booths
  if (!is.null(bo) && nrow(bo)) {
    bo <- merge(data.table::copy(bo), cmap, by = c("district_id", "candidate_id"), all.x = TRUE, sort = FALSE)
    if (anyNA(bo$party)) stop("NSWEC2! booth votes reference unknown candidate_id", call. = FALSE)
    rows[[1L]] <- bo[, list(district = seat, booth, booth_type, party, votes, candidate)]
  }
  have_booth <- if (length(rows)) unique(rows[[1L]][, c("district", "booth_type")]) else data.table::data.table(district = character(), booth_type = character())

  bty <- feed$by_type
  if (!is.null(bty) && nrow(bty)) {
    tt <- unname(.nswec_vote_type_map[bty$vote_type])
    bty <- data.table::copy(bty); bty[, booth_type := tt]; bty <- bty[!is.na(bty$booth_type), ]
    if (nrow(bty)) {
      bty <- merge(bty, cmap, by = c("district_id", "candidate_id"), all.x = TRUE, sort = FALSE)
      covered <- paste(have_booth$district, have_booth$booth_type)
      bty <- bty[!paste(bty$seat, bty$booth_type) %in% covered, ]
      if (nrow(bty)) {
        rows[[length(rows) + 1L]] <- bty[, list(district = seat, booth = paste0("(district ", booth_type, ")"), booth_type, party, votes, candidate)]
      }
    }
  }

  live <- if (length(rows)) data.table::rbindlist(rows, use.names = TRUE) else
    data.table::data.table(district = character(), booth = character(), booth_type = character(), party = character(), votes = numeric(), candidate = character())

  n_placeholder <- 0L
  if (!is.null(places) && nrow(places)) {
    pl <- data.table::as.data.table(places)[, c("district", "booth")]
    p1 <- cmap[!duplicated(cmap$seat), list(district = seat, party)]
    pl <- merge(pl, p1, by = "district")
    seen <- paste(live$district[live$booth_type == "ordinary"], .norm_booth(live$booth[live$booth_type == "ordinary"]))
    pl <- pl[!paste(pl$district, .norm_booth(pl$booth)) %in% seen, ]
    if (nrow(pl)) {
      n_placeholder <- nrow(pl)
      live <- rbind(live, pl[, list(district, booth, booth_type = "ordinary", party, votes = 0, candidate = NA_character_)])
    }
  }
  if (!include_late) live <- live[!live$booth_type %in% .night_late_types, ]

  # Ensure every district has placeholders for unreported non-ordinary unit types
  p1 <- cmap[!duplicated(cmap$seat), list(seat, party)]
  req_types <- if (include_late) .night_unit_types else setdiff(.night_unit_types, .night_late_types)
  ph <- data.table::rbindlist(lapply(req_types, function(ty) {
    have <- live$district[live$booth_type == ty]
    x <- p1[!p1$seat %in% have, ]
    if (!nrow(x)) NULL else x[, list(district = seat, booth = paste0("(district ", ty, ")"), booth_type = ty, party, votes = 0, candidate = NA_character_)]
  }))
  if (!is.null(ph) && nrow(ph)) live <- rbind(live, ph)

  live[, unit := data.table::fifelse(booth_type == "ordinary", booth, booth_type)]
  tot <- live[, list(tv = sum(votes, na.rm = TRUE)), by = c("district", "unit")]
  counted <- tot[tot$tv > 0, c("district", "unit")]
  live[, unit := NULL]

  tcp <- data.table::data.table(district = character(), booth = character(), vote_type = character(), party_raw = character(), votes = numeric())
  bt2 <- feed$booth_tcp
  if (!is.null(bt2) && nrow(bt2)) {
    bt2 <- merge(data.table::copy(bt2), cmap, by = c("district_id", "candidate_id"), all.x = TRUE, sort = FALSE)
    bt2 <- bt2[!is.na(bt2$party), ]
    if (nrow(bt2)) tcp <- bt2[, list(district = seat, booth, vote_type, party_raw = party, votes)]
  }
  list(live = live[], counted = counted[], tcp = tcp[], unmapped = character(),
       n_placeholder_booths = n_placeholder, n_unlisted_booths = 0L)
}
