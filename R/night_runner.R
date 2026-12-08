# ELECTION-NIGHT RUNNER (map #148): one cycle of poll -> archive -> parse -> convert -> update -> simulate -> JSON.
#
# The pieces are separate functions so each can be tested alone; scripts/night_runner.R runs one cycle and
# scripts/night_loop.R polls. Nothing here holds a credential: the SOURCE of snapshots is one function,
# `night_fetch_snapshot()`, which today reads a folder of ZIPs (the VEC's 2026 sample) and on the night is
# swapped for the SharePoint download (needs the token and site from the access request, 4 Nov; the token
# goes in an environment variable on the laptop, never in the repo).
#
# Check codes: NW1 (feed fails a sanity check), NW2 (bad conversion input), NW3 (no affiliation lookup),
# NW4 (output failed validation, nothing published), NW5 (no snapshot in the source).

#' Newest snapshot in the source (THE function to swap for the real feed)
#'
#' Today: the newest `verboselhv2` ZIP or XML in a folder. On the night: download whatever the VEC site
#' lists that is newer than the newest archived snapshot, save it into a folder, and return its path.
#' @param source A folder of snapshots.
#' @return Path of the newest snapshot, or `NA`.
#' @export
night_fetch_snapshot <- function(source) vec_feed_latest(source)

#' Stamp (`YYYYMMDD_HHMMSS`) in a snapshot's file name
#' @param path Snapshot file path.
#' @export
night_snapshot_stamp <- function(path) {
  m <- regmatches(basename(path), regexpr("[0-9]{8}_[0-9]{6}", basename(path)))
  if (!length(m)) NA_character_ else m
}

#' Has the snapshot source gone quiet? (the loop's stale-source warning, NWL3)
#'
#' A failed page fetch writes no DONE, so the loop keeps the old snapshot; without this a long VEC outage
#' looks exactly like a quiet count. Tracks when the newest stamp last CHANGED, by the loop's own clock (not
#' the stamp's, which is the fetcher's), and warns once per quiet spell when that is more than `stale_min`
#' minutes ago. A new stamp ends the spell.
#' @param st State from the previous call, or `NULL` on the first.
#' @param newest The newest snapshot stamp now (`NA` when there is none yet).
#' @param now Current time (`POSIXct`).
#' @param stale_min Minutes without a new stamp before warning; `0` or less turns the check off.
#' @return List: `stamp`, `since` (when it last changed), `warned`, and `message` (a warning to log, or `NULL`).
#' @export
night_stale_check <- function(st, newest, now, stale_min) {
  if (is.null(st) || !identical(st$stamp, newest)) st <- list(stamp = newest, since = now, warned = FALSE)
  st$message <- NULL
  quiet_min <- as.numeric(difftime(now, st$since, units = "mins"))
  if (stale_min > 0 && !st$warned && quiet_min > stale_min) {
    st$warned <- TRUE
    st$message <- sprintf("NWL3! no new snapshot for %.0f minutes (newest %s): check the fetcher and the VEC site; the published JSON is that old",
                          quiet_min, if (is.na(newest)) "none" else newest)
  }
  st
}

#' Copy a snapshot, byte for byte, into the dated raw archive (before anything parses it)
#'
#' Layout `<archive>/<YYYY-MM-DD>/<file name>`; the date is the one in the file name. An identical copy already
#' there is left alone; a DIFFERENT file with the same name is kept too (renamed `.v2`, `.v3`), so no raw
#' snapshot is ever overwritten.
#' @return List: `path` (the archived copy), `new` (TRUE when a copy was made).
#' @param path Snapshot file to archive.
#' @param archive_dir Root of the raw archive.
#' @export
night_archive_snapshot <- function(path, archive_dir) {
  stamp <- night_snapshot_stamp(path)
  day <- if (is.na(stamp)) "undated" else sub("^([0-9]{4})([0-9]{2})([0-9]{2}).*$", "\\1-\\2-\\3", stamp)
  dest_dir <- file.path(archive_dir, day); dir.create(dest_dir, recursive = TRUE, showWarnings = FALSE)
  dest <- file.path(dest_dir, basename(path)); k <- 1L
  repeat {
    if (!file.exists(dest)) { ok <- file.copy(path, dest); if (!isTRUE(ok)) stop("NW2! could not copy ", path, " to ", dest, call. = FALSE)
      return(list(path = dest, new = TRUE)) }
    if (unname(tools::md5sum(dest)) == unname(tools::md5sum(path))) return(list(path = dest, new = FALSE))
    k <- k + 1L; dest <- file.path(dest_dir, sprintf("%s.v%d", basename(path), k))
  }
}

#' Affiliation id -> registered party name, from the VEC set-up "Candidates" file
#'
#' @param setup_dir Folder holding `*MediaFileCandidates*.xml` (set-up files; on the sample, in the sample folder).
#' @return data.table `affiliation_id, registered_name`, or `NULL` when the file is not there.
#' @export
night_party_lookup <- function(setup_dir) {
  f <- list.files(setup_dir, pattern = "Candidates.*\\.xml$", full.names = TRUE, ignore.case = TRUE)
  if (!length(f)) return(NULL)
  doc <- xml2::read_xml(f[1])
  aff <- xml2::xml_find_all(doc, "//*[local-name()='AffiliationIdentifier']")
  if (!length(aff)) return(NULL)
  out <- data.table::data.table(
    affiliation_id = xml2::xml_attr(aff, "Id"),
    registered_name = vapply(aff, function(a) xml2::xml_text(xml2::xml_find_first(a, "*[local-name()='RegisteredName']")), ""))
  out <- unique(out[!is.na(out$affiliation_id) & nzchar(out$affiliation_id), ])
  dup <- out[, list(n = data.table::uniqueN(registered_name)), by = "affiliation_id"]
  if (any(dup$n > 1L)) stop("NW2! affiliation ids with two names in ", basename(f[1]), ": ", paste(dup$affiliation_id[dup$n > 1L], collapse = ", "), call. = FALSE)
  unique(out, by = "affiliation_id")
}

#' STUB affiliation lookup, used only when the set-up file is missing and the caller allows it
#'
#' Every party candidate becomes "UNMAPPED" (which `classify_party()` files under OTH). Results from this are
#' NOT a usable update: it exists so the pipeline can be exercised without the set-up files (due 10 Nov).
#' @param ids Affiliation ids to map.
#' @export
night_affiliation_stub <- function(ids) {
  ids <- unique(ids[!is.na(ids)])
  data.table::data.table(affiliation_id = ids, registered_name = rep("UNMAPPED", length(ids)))
}

# VEC booth classification -> the booth_type night_booth_update() expects. An early voting centre is one
# unit per district ("early"), as are mobile teams; anything unrecognised is treated as ordinary and said so.
.night_class_map <- c(VotingCentre = "ordinary", EarlyVotingCentre = "early", MobileVoting = "early")
# District-level vote types (counts the VEC gives per district instead of per booth).
.night_type_map <- c(Ordinary = "ordinary", EVCEarly = "early", MobileVotingEarly = "early", Early = "early",
                     Postal = "postal", Absent = "absent", Provisional = "provisional", MarkedAsVoted = "marked_as_voted")
.night_unit_types <- c("early", "postal", "absent", "provisional", "marked_as_voted")
# Counted later than election night (the VEC guide: declaration votes admitted after checking). The night base is
# ordinary + early + postal, so with include_late = FALSE these are left out of the numerator AND the projected units.
.night_late_types <- c("absent", "provisional", "marked_as_voted")

#' Sanity-check a parsed snapshot; stops (NW1) rather than let a damaged one reach the model
#' @param feed Output of [vec_feed_read_lh()].
#' @export
night_check_feed <- function(feed) {
  if (is.null(feed$contests) || !nrow(feed$contests)) stop("NW1! snapshot has no contests", call. = FALSE)
  if (is.null(feed$candidates) || !nrow(feed$candidates)) stop("NW1! snapshot has no candidates", call. = FALSE)
  for (nm in c("candidates", "booths", "by_type")) {
    v <- feed[[nm]]$votes
    if (length(v) && (anyNA(v) || any(v < 0))) stop("NW1! snapshot table '", nm, "' has missing or negative votes", call. = FALSE)
  }
  cs <- feed$candidates[, list(s = sum(votes)), by = "district_id"]
  m <- merge(cs, feed$contests[, c("district_id", "formal")], by = "district_id")
  bad <- m$district_id[!is.finite(m$formal) | abs(m$s - m$formal) > 0.5]
  if (length(bad)) stop("NW1! candidate votes do not add to the formal total in district id(s): ", paste(bad, collapse = ", "), call. = FALSE)
  nocand <- setdiff(feed$contests$district_id, feed$candidates$district_id)
  if (length(nocand)) stop("NW1! contest(s) with no candidates in snapshot (district id ", paste(nocand, collapse = ", "), "): a seat would silently drop out", call. = FALSE)
  if (anyDuplicated(feed$contests$district)) stop("NW1! duplicate district names in snapshot", call. = FALSE)
  invisible(TRUE)
}

.norm_booth <- function(x) {
  x <- tolower(x); x <- gsub("[^a-z0-9 ]", " ", x)
  x <- gsub("\\bmt\\b", "mount", x); x <- gsub("\\bst\\b", "saint", x)
  trimws(gsub(" +", " ", x))
}

#' Stop (NW10) when a state seat has no voting centre in the polling list
#'
#' With the list in use, a seat with none listed would have no way to know its unreported booths (and its district-level
#' ordinary count is dropped), so its counted share would read as complete.
#' @param seats State seat names.
#' @param places [night_polling_places()] output.
#' @param allow `TRUE` to report the missing seats instead of stopping.
#' @export
night_check_places <- function(seats, places, allow = FALSE) {
  have <- sub(" District$", "", places$district[places$booth_class == "VotingCentre"])
  miss <- setdiff(seats, have)
  if (length(miss) && !isTRUE(allow))
    stop(sprintf("NW10! %d state seat(s) have no voting centre in the polling-locations list (%s)", length(miss), paste(utils::head(miss, 8), collapse = ", ")), call. = FALSE)
  invisible(miss)
}

#' Every polling place the VEC lists, from the set-up "PollingLocations" file
#'
#' A snapshot carries booth rows only for booths that have reported (checked on the 2026 sample: the first
#' snapshot has none, the second one per district), so this list is what says which booths are still to come.
#' @return data.table `district_id, district, booth_id, booth, booth_class`, or `NULL` when the file is not there.
#' @param setup_dir Folder holding the VEC set-up files.
#' @export
night_polling_places <- function(setup_dir) {
  f <- list.files(setup_dir, pattern = "PollingLocations.*[.]xml$", full.names = TRUE, ignore.case = TRUE)
  if (!length(f)) return(NULL)
  doc <- xml2::read_xml(f[1])
  pds <- xml2::xml_find_all(doc, "//*[local-name()='PollingDistrict']")
  out <- data.table::rbindlist(lapply(pds, function(pd) {
    id <- xml2::xml_find_first(pd, "*[local-name()='PollingDistrictIdentifier']")
    pp <- xml2::xml_find_all(pd, ".//*[local-name()='PollingPlaceIdentifier']")
    if (!length(pp)) return(NULL)
    data.table::data.table(district_id = xml2::xml_attr(id, "Id"), district = xml2::xml_text(xml2::xml_find_first(id, "*[local-name()='Name']")),
                           booth_id = xml2::xml_attr(pp, "Id"), booth = xml2::xml_attr(pp, "Name"), booth_class = xml2::xml_attr(pp, "Classification"))
  }))
  if (is.null(out) || !nrow(out)) NULL else out
}

#' A replay's polling list from the replayed election's own ordinary booths
#'
#' The live night makes a placeholder for every voting centre still to report from the commission's polling list
#' (`places-2026.csv` on the website path). The 2022 set-up file carries no Classification, so [night_polling_places()]
#' gives `booth_class` NA there and [night_booth_table()] made NO placeholders: on the vic2022 replay the uncounted
#' ordinary booths were never projected (found 27 Nov 2026 on Mildura). This builds the list the replay should use, the
#' same role the live list plays: one `VotingCentre` row per ORDINARY booth of the replayed election's final booth file
#' (early voting centres are not in it as ordinary booths, so nothing doubles against the district early unit).
#'
#' @param booths Final booth table of the replayed election (`district, booth, booth_type`), e.g. `output/booths-vic2022.csv`.
#' @param contests The snapshot's `feed$contests` (`district_id, district`), for the district ids.
#' @return data.table `district_id, district, booth_id, booth, booth_class` ([night_polling_places()]'s shape).
#' @export
night_places_from_booths <- function(booths, contests) {
  B <- data.table::as.data.table(booths)
  B <- unique(B[B$booth_type == "ordinary" & !is.na(B$booth) & nzchar(B$booth), c("district", "booth")])
  C <- data.table::as.data.table(contests)[, c("district_id", "district")]
  C[, seat := sub(" District$", "", district)]
  out <- merge(B, C[, list(district_id, seat)], by.x = "district", by.y = "seat")
  if (!nrow(out)) stop("NW31! no replayed booth's district matches the snapshot's contests", call. = FALSE)
  out[, list(district_id = as.character(district_id), district, booth_id = NA_character_, booth, booth_class = "VotingCentre")]
}

#' Convert a parsed Assembly snapshot into the booth table shape the night update expects
#'
#' @param feed Output of [vec_feed_read_lh()].
#' @param lookup [night_party_lookup()] output (or [night_affiliation_stub()]).
#' @param include_late Keep absent, provisional and marked-as-voted rows (counted after election night). `FALSE` (default)
#'   drops them from the table, so they are neither counted nor projected: the night base is ordinary + early + postal.
#' @param places [night_polling_places()] output. Ordinary booths listed there but absent from the snapshot get a
#'   zero-vote row (unreported units, so they can be projected); `NULL` adds none.
#' @return List: `live` (`district, booth, booth_type, party, votes`; every unit of every district, reported
#'   or not), `counted` (`district, unit` of units with votes), `tcp` (`district, booth, vote_type, party_raw,
#'   votes`: the VEC's 2CP in booths, empty when none), `unmapped` (affiliation ids with no name),
#'   `n_placeholder_booths` (listed booths with no row in the snapshot).
#'   District names lose a trailing " District" (2026 contests are "Bass District", our seats "Bass").
#'   Counts per booth where the district has booth rows of that kind, per district vote type otherwise: never both.
#' @export
night_booth_table <- function(feed, lookup, places = NULL, include_late = FALSE) {
  dn <- function(x) sub(" District$", "", x)
  cd <- data.table::copy(feed$candidates)
  cd[, affiliation_id := as.character(affiliation_id)]
  cd <- merge(cd, lookup, by = "affiliation_id", all.x = TRUE, sort = FALSE)
  unmapped <- unique(cd$affiliation_id[!cd$independent & is.na(cd$registered_name) & !is.na(cd$affiliation_id)])
  cd[, party := data.table::fifelse(independent, "Independent", data.table::fifelse(is.na(registered_name), "UNMAPPED", registered_name))]
  dis <- feed$contests[, c("district_id", "district")]; dis[, seat := dn(district)]
  cd <- merge(cd, dis[, c("district_id", "seat")], by = "district_id", sort = FALSE)
  # `candidate` (the feed's name) rides along: the night class split counts candidates of one class separately
  data.table::set(cd, j = "candidate", value = cd$name)
  cmap <- cd[, c("district_id", "candidate_id", "seat", "party", "candidate")]

  rows <- list()
  bo <- feed$booths
  if (!is.null(bo) && nrow(bo)) {
    bt <- unname(.night_class_map[bo$booth_class])
    unk <- is.na(bt)
    if (any(unk)) { message("NW2  unrecognised booth classification(s) treated as ordinary: ", paste(unique(bo$booth_class[unk]), collapse = ", ")); bt[unk] <- "ordinary" }
    bo <- data.table::copy(bo); bo[, booth_type := bt]
    bo <- merge(bo, cmap, by = c("district_id", "candidate_id"), all.x = TRUE, sort = FALSE)
    if (anyNA(bo$party)) stop("NW2! booth votes for a candidate id that is not in the district's candidate list", call. = FALSE)
    rows[[1]] <- bo[, list(district = seat, booth, booth_type, party, votes, candidate)]
  }
  have_booth <- if (length(rows)) unique(rows[[1]][, c("district", "booth_type")]) else data.table::data.table(district = character(), booth_type = character())
  bty <- feed$by_type
  if (!is.null(bty) && nrow(bty)) {
    bty <- bty[!bty$candidate_id %in% c("FORMAL", "INFORMAL"), ]
    tt <- unname(.night_type_map[bty$vote_type])
    if (anyNA(tt)) { message("NW2  unrecognised vote type(s) skipped: ", paste(unique(bty$vote_type[is.na(tt)]), collapse = ", ")) }
    bty <- data.table::copy(bty); bty[, booth_type := tt]; bty <- bty[!is.na(bty$booth_type), ]
    bty <- merge(bty, cmap, by = c("district_id", "candidate_id"), all.x = TRUE, sort = FALSE)
    if (anyNA(bty$party)) stop("NW2! district vote-type counts for a candidate id that is not in the district's list", call. = FALSE)
    # booth rows of a kind exist for the district -> its per-type district count would count the same votes twice
    # (only the three types a booth can carry; postal, absent etc. exist only at district level)
    covered <- paste(have_booth$district, have_booth$booth_type)
    # "Early" is deliberately NOT in this list: the VEC guide defines it as early votes cast OUTSIDE the elector's
    # district (not EVCEarly), which no in-district booth row carries. It is 0 on every 2026 sample snapshot, so this
    # is from the guide, not confirmed on data; revisit on the 25 Nov trial.
    carried <- bty$vote_type %in% c("Ordinary", "EVCEarly", "MobileVotingEarly")
    drop <- carried & paste(bty$seat, bty$booth_type) %in% covered
    # ordinary votes exist only in booths: for a district with listed voting centres a district-level "Ordinary" row would be a
    # phantom unit; a district with none listed keeps it (night_check_places() stops the cycle on that anyway, NW10)
    if (!is.null(places)) {
      listed <- merge(places[places$booth_class == "VotingCentre", "district_id"], cmap[!duplicated(cmap$district_id), c("district_id", "seat")], by = "district_id")$seat
      drop <- drop | (bty$vote_type == "Ordinary" & bty$seat %in% listed)
    }
    bty <- bty[!drop, ]
    rows[[length(rows) + 1L]] <- bty[, list(district = seat, booth = paste0("(district ", booth_type, ")"), booth_type, party, votes, candidate)]
  }
  live <- data.table::rbindlist(rows, use.names = TRUE)
  if (!nrow(live)) live <- data.table::data.table(district = character(), booth = character(), booth_type = character(), party = character(), votes = numeric(), candidate = character())
  n_placeholder_booths <- 0L; n_unlisted <- 0L
  if (!is.null(places)) {
    pl <- places[places$booth_class == "VotingCentre", ]
    pl <- merge(pl, cmap[!duplicated(cmap$district_id), c("district_id", "seat", "party")], by = "district_id")
    # snapshot booths the polling list does not know (a renamed or missing entry): logged, never stopping (NW11)
    ob <- unique(live[live$booth_type == "ordinary", c("district", "booth")])
    ob <- ob[!paste(ob$district, .norm_booth(ob$booth)) %in% paste(pl$seat, .norm_booth(pl$booth)), ]
    if (nrow(ob)) message("NW11  ", nrow(ob), " snapshot booth(s) not in the polling list (no placeholder made for them): ", paste(utils::head(paste0(ob$booth, " [", ob$district, "]"), 8), collapse = "; "))
    n_unlisted <- nrow(ob)
    # no placeholder where a reported booth matches by name after normalising (Mt/Mount, St/Saint, case, punctuation)
    pl <- pl[!paste(pl$seat, .norm_booth(pl$booth)) %in% paste(live$district, .norm_booth(live$booth)), ]
    if (nrow(pl)) { n_placeholder_booths <- nrow(pl)
      live <- rbind(live, pl[, list(district = seat, booth, booth_type = "ordinary", party, votes = 0, candidate = NA_character_)]) }
  }
  if (!include_late) live <- live[!live$booth_type %in% .night_late_types, ]
  # placeholders: a district-level unit with no rows at all still has to exist (uncounted) so it is projected
  p1 <- cmap[!duplicated(cmap$seat), c("seat", "party")]
  ph <- data.table::rbindlist(lapply(if (include_late) .night_unit_types else setdiff(.night_unit_types, .night_late_types), function(ty) {
    have <- live$district[live$booth_type == ty]
    x <- p1[!p1$seat %in% have, ]
    if (!nrow(x)) NULL else x[, list(district = seat, booth = paste0("(district ", ty, ")"), booth_type = ty, party, votes = 0, candidate = NA_character_)]
  }))
  if (!is.null(ph) && nrow(ph)) live <- rbind(live, ph)
  live[, unit := data.table::fifelse(booth_type == "ordinary", booth, booth_type)]
  tot <- live[, list(tv = sum(votes)), by = c("district", "unit")]
  counted <- tot[tot$tv > 0, c("district", "unit")]
  live[, unit := NULL]

  tcp <- data.table::data.table(district = character(), booth = character(), vote_type = character(), party_raw = character(), votes = numeric())
  bt2 <- feed$booth_tcp
  if (!is.null(bt2) && nrow(bt2)) {
    btt <- unname(.night_class_map[bt2$booth_class]); btt[is.na(btt)] <- "ordinary"
    bt2 <- data.table::copy(bt2); bt2[, vote_type := btt]
    bt2 <- merge(bt2, cmap, by = c("district_id", "candidate_id"), all.x = TRUE, sort = FALSE)
    bt2 <- bt2[!is.na(bt2$party), ]
    tcp <- bt2[, list(district = seat, booth, vote_type, party_raw = party, votes)]
  }
  list(live = live[], counted = counted[], tcp = tcp[], unmapped = unmapped, n_placeholder_booths = n_placeholder_booths, n_unlisted_booths = n_unlisted)
}

#' Per-booth results for the live page's map: every ordinary booth that has reported
#'
#' Only booths with counted votes appear; an unreported booth is absent (the page draws it from last time's file). First
#' preferences are in the map's four classes (`ALP`, `LNP`, `GRN`, `OTH`: One Nation, independents and minor-right all fall in
#' `OTH`, as in the page's `booths-vic2022.json`). The two-candidate count keeps [classify_party()]'s class, so an independent
#' in the final two reads as `IND`.
#' @param conv [night_booth_table()] output.
#' @param ref Booth table of the previous election (`district, booth, booth_type, party, votes`), for `sn`; `NULL` leaves
#'   `sn` out.
#' @return Named list by district of lists `{n, counted = TRUE, now = {ALP, LNP, GRN, [ONP], [IND], OTH}, c = [[candidate, class, votes], ...], tn = [[party, votes], [party, votes]] | NULL, sn}`
#'   (`tn` classes are [classify_party()]'s, so `ONP` and `OTH_RIGHT` can appear there, unlike `now`),
#'   `tn` larger first and `NULL` until the VEC posts that booth's two-candidate count (or when two candidates share a class).
#'   `sn` is the booth's swing toward Labor ([night_seat_swing()] has the measure), `NULL` when the booth has no match last time.
#' @export
night_booth_results <- function(conv, ref = NULL) {
  lv <- conv$live[conv$live$booth_type == "ordinary", ]
  if (!nrow(lv)) return(stats::setNames(list(), character()))
  # a damaged reference table costs the swing (NW14), never the booths themselves
  prev <- if (is.null(ref)) NULL else tryCatch(.night_ref_four(ref), error = function(e) { message("NW14  booth swing skipped: ", conditionMessage(e)); NULL })
  # One Nation and independents get their own keys, and each booth lists its candidates, unless NIGHT_BOOTH_SPLIT=0
  # (ITG for Pete, 29 Nov 2026: One Nation showed as "Other" on the booth map). OTH is then everything else.
  split_on <- !identical(Sys.getenv("NIGHT_BOOTH_SPLIT", "1"), "0")
  keep <- if (split_on) c("ALP", "LNP", "GRN", "ONP", "IND") else c("ALP", "LNP", "GRN")
  cls4 <- classify_party(lv$party); cls4[!cls4 %in% keep] <- "OTH"
  has <- split(cls4, lv$district)   # the classes standing in each district
  fp <- data.table::data.table(district = lv$district, booth = lv$booth, cls = cls4, votes = lv$votes)[, list(votes = sum(votes)), by = c("district", "booth", "cls")]
  tot <- fp[, list(tv = sum(votes)), by = c("district", "booth")]
  tot <- tot[tot$tv > 0, ]
  tc <- conv$tcp
  tc <- if (!is.null(tc) && nrow(tc)) tc[tc$vote_type == "ordinary", ] else tc
  tkey <- if (!is.null(tc) && nrow(tc)) paste(tc$district, tc$booth, sep = "\r") else character()
  tcls <- if (length(tkey)) classify_party(tc$party_raw) else character()
  fkey <- paste(fp$district, fp$booth, sep = "\r")
  by_f <- split(seq_len(nrow(fp)), fkey); by_t <- split(seq_along(tkey), tkey)
  by_c <- split(seq_len(nrow(lv)), paste(lv$district, lv$booth, sep = "\r")); cls_all <- classify_party(lv$party)
  rows <- lapply(seq_len(nrow(tot)), function(i) {
    k <- paste(tot$district[i], tot$booth[i], sep = "\r"); r <- by_f[[k]]
    extra <- intersect(c("ONP", "IND"), has[[tot$district[i]]])
    kk <- c("ALP", "LNP", "GRN", extra, "OTH")
    now <- lapply(stats::setNames(kk, kk), function(p) sum(fp$votes[r][fp$cls[r] == p]))
    tn <- NULL; hit <- by_t[[k]]
    if (length(hit)) {
      v <- tapply(tc$votes[hit], tcls[hit], sum)
      if (length(v) == 2L && sum(v) > 0) { v <- sort(v, decreasing = TRUE); tn <- lapply(seq_along(v), function(j) list(names(v)[j], unname(v[[j]]))) }
    }
    out <- list(n = tot$booth[i], counted = TRUE, now = now, tn = tn)
    if (split_on && "candidate" %in% names(lv)) {
      cr <- by_c[[k]]; cr <- cr[order(-lv$votes[cr])]
      out$c <- lapply(cr, function(q) list(lv$candidate[q], cls_all[q], lv$votes[q]))
    }
    if (!is.null(prev)) {
      j <- match(paste(.night_dkey(tot$district[i]), .night_norm(tot$booth[i]), sep = "\r"), prev$key4)
      out["sn"] <- list(if (is.na(j)) NULL else round(.night_gap(now$ALP, now$LNP, tot$tv[i]) - .night_gap(prev$alp[j], prev$lnp[j], prev$tot[j]), 2))
    }
    out
  })
  split(rows, tot$district)
}

# Booth-name key: the live page's normB() (ITG politics/night-maps/night-maps.js, mergeNight: case, punctuation, Mt -> Mount,
# St -> Saint), then spaces dropped as the page's builder does (build-booths.py: letters and digits only).
.night_norm <- function(x) {
  x <- gsub("[^a-z0-9 ]", " ", tolower(x))
  x <- gsub("\\bmt\\b", "mount", x, perl = TRUE)
  x <- gsub("\\bst\\b", "saint", x, perl = TRUE)
  gsub(" ", "", x, fixed = TRUE)
}
# District key: letters and digits only, no Mt/St rule (the page looks districts up by name, and the 2018 booth file
# spells St Albans "Stalbans", which the St rule would split from 2022's "St Albans").
.night_dkey <- function(x) gsub("[^a-z0-9]", "", tolower(x))
# Labor minus Coalition, in points of every first preference (other candidates stay in the denominator).
.night_gap <- function(alp, lnp, total) (alp - lnp) / total * 100
# The previous election's ordinary booths as Labor, Coalition and all votes, keyed by normalised district and booth; booths
# with no votes are dropped so a match always has a denominator.
.night_ref_four <- function(ref) {
  miss <- setdiff(c("district", "booth", "booth_type", "party", "votes"), names(ref))
  if (length(miss)) stop("previous-election booth table lacks ", paste(miss, collapse = ", "), call. = FALSE)
  r <- ref[ref$booth_type == "ordinary", ]
  cls <- classify_party(r$party)
  d <- data.table::data.table(key4 = paste(.night_dkey(r$district), .night_norm(r$booth), sep = "\r"),
                              is_alp = cls == "ALP", is_lnp = cls == "LNP", v = as.numeric(r$votes))
  d <- d[, list(alp = sum(v[is_alp]), lnp = sum(v[is_lnp]), tot = sum(v)), by = "key4"]
  d[d$tot > 0, ]
}

#' Each seat's swing toward Labor so far, for the live map's district arrows
#'
#' The measure the page's replay file carries (`s` per booth, `dswing` per district; ITG
#' `politics/night-maps/build-booths.py`): the change in Labor's share minus the Coalition's share of ordinary first
#' preferences, in points, positive toward Labor, every other candidate kept in the denominator. Like for like: only the
#' seat's reported booths that match a booth last time (by district and booth name, letters and digits, case ignored),
#' summed tonight against the same booths last time, so a partial count is never set against a whole-district total.
#' @param booths [night_booth_results()] output.
#' @param ref Booth table of the previous election (`district, booth, booth_type, party, votes`).
#' @return Named numeric by district, rounded to 2 dp; a seat with no matched booth is absent.
#' @export
night_seat_swing <- function(booths, ref) {
  prev <- .night_ref_four(ref)
  sw <- vapply(names(booths), function(d) {
    a <- c(0, 0, 0); o <- c(0, 0, 0)
    for (b in booths[[d]]) {
      j <- match(paste(.night_dkey(d), .night_norm(b$n), sep = "\r"), prev$key4)
      if (is.na(j)) next
      a <- a + c(b$now$ALP, b$now$LNP, sum(unlist(b$now))); o <- o + c(prev$alp[j], prev$lnp[j], prev$tot[j])
    }
    if (a[3] > 0 && o[3] > 0) round(.night_gap(a[1], a[2], a[3]) - .night_gap(o[1], o[2], o[3]), 2) else NA_real_
  }, numeric(1))
  sw[!is.na(sw)]
}

#' [night_booth_results()] that never stops a cycle: on any error the map's booth block is left out (`NULL`, logged NW13)
#' and the seats still publish.
#' @param conv [night_booth_table()] output.
#' @param ref See [night_booth_results()].
#' @export
night_booth_results_safe <- function(conv, ref = NULL) {
  tryCatch(night_booth_results(conv, ref), error = function(e) { message("NW13  booth block skipped: ", conditionMessage(e)); NULL })
}

#' [night_seat_swing()] that never stops a cycle: no booths, no reference table or any error gives `NULL` (an error is
#' logged NW14), and the seats publish without `swing`.
#' @inheritParams night_seat_swing
#' @export
night_seat_swing_safe <- function(booths, ref) {
  if (is.null(booths) || is.null(ref) || !length(booths)) return(NULL)
  tryCatch(night_seat_swing(booths, ref), error = function(e) { message("NW14  seat swing skipped: ", conditionMessage(e)); NULL })
}

#' Stop (NW7) unless the saved state's seats and the feed's districts are the same set
#'
#' A seat missing from the feed would silently keep its prior as if nothing had been counted there, and a feed
#' district the state does not know would be ignored; either means the wrong state, a renamed district or a damaged
#' conversion, so the cycle refuses to publish. `allow` is for exercising the pipeline on mismatched data (the
#' 2026 sample against the vic2022 state) only.
#' @param seats Seat names in the saved state.
#' @param feed_districts District names in the converted feed.
#' @param allow `TRUE` to report the mismatch instead of stopping.
#' @export
night_check_coverage <- function(seats, feed_districts, allow = FALSE) {
  # NB: names are first put through .night_seat_names(); without it the VEC's "South-West Coast" never matched the
  # model's "South West Coast" and this stopped every live cycle (found 11 Nov 2026; the replays ran with allow).
  miss <- setdiff(seats, feed_districts); extra <- setdiff(feed_districts, seats)
  if ((length(miss) || length(extra)) && !isTRUE(allow))
    stop(sprintf("NW7! seats and feed districts differ: %d state seat(s) not in the feed (%s); %d feed district(s) not in the state (%s)",
                 length(miss), paste(utils::head(miss, 6), collapse = ", "), length(extra), paste(utils::head(extra, 6), collapse = ", ")), call. = FALSE)
  invisible(list(missing = miss, extra = extra))
}

#' Put commission district names into the model's seat names
#'
#' Matches on letters only, case-blind, with any " District" suffix removed: the VEC writes "South-West Coast", the
#' model's seats (and the reference table) "South West Coast". A name that matches no seat is returned unchanged, so
#' [night_check_coverage()] still stops on it.
#' @param x Character: district names as the commission writes them.
#' @param seats Character: the model's seat names (`rownames(state$shares)`).
#' @return `x` with every matchable name replaced by its seat name.
#' @keywords internal
.night_seat_names <- function(x, seats) {
  k <- function(v) gsub("[^a-z]", "", tolower(sub(" District$", "", v)))
  ks <- k(seats); if (anyDuplicated(ks)) stop("NW22! two seats share a name once punctuation is ignored: ", paste(seats[duplicated(ks)], collapse = ", "), call. = FALSE)
  i <- match(k(x), ks); out <- x; out[!is.na(i)] <- seats[i[!is.na(i)]]; out
}

#' Refuse a snapshot that is older than the one the last published JSON came from (NW8)
#' @return `"ok"`, or `"same"` when it is the snapshot already published.
#' @param stamp Stamp of the snapshot about to be used ([night_snapshot_stamp()]).
#' @param out_file The published JSON.
#' @export
night_check_fresh <- function(stamp, out_file) {
  if (!file.exists(out_file)) return("ok")
  doc <- tryCatch(jsonlite::fromJSON(out_file, simplifyVector = FALSE), error = function(e) NULL)
  if (is.null(doc)) stop("NW8! the published JSON ", out_file, " exists but cannot be read; not overwriting it blindly (inspect or move it)", call. = FALSE)
  prev <- doc$night$snapshot_stamp
  if (is.null(prev) || is.na(stamp)) return("ok")
  if (identical(prev, stamp)) return("same")
  if (stamp < prev) stop("NW8! snapshot ", stamp, " is older than the published JSON's (", prev, "): stale or reordered file, not published", call. = FALSE)
  "ok"
}

# A booth reference may splice in an older election for a district the previous one lacks (Narracan 2018 in
# output/booths-vic2026-ref.csv, column `ref_year`). Those rows are for the booth SWING only: their votes are on old
# boundaries and an old turnout, so turnout and vote-type shares use only the latest election's rows, and a spliced
# district takes the statewide rate as it did with no rows at all. A table without `ref_year` is returned unchanged.
.night_ref_latest <- function(ref) {
  b <- data.table::as.data.table(ref)
  if (!"ref_year" %in% names(b)) return(b)
  yr <- b$ref_year
  if (anyNA(yr)) stop("NW18! booth reference has rows with no ref_year", call. = FALSE)
  b[yr == max(yr)]
}

#' Previous election's Assembly votes per district, as a turnout table
#'
#' The turnout base must be the Assembly count the night counts: `rbvc_formal` in the council stats file is the
#' UPPER-HOUSE formal count (1.026x the Assembly booth-file total in 2022, n = 86), so it is not used. Enrolment is a
#' district roll and is taken from the council stats file. Rows of a booth reference spliced in from an older
#' election (`ref_year` below the newest) are left out, so that district takes the statewide rate.
#' @param stats Data frame `district` (names ending " District"), `enrolment` (previous election's council stats file).
#' @param booths_prev Previous election's booth table (`district, booth, booth_type, party, votes`).
#' @return data.table `district, enrolment, total_votes` (all vote types, final), `night_votes` (ordinary + early +
#'   postal: what is counted on the night; absent, provisional and marked-as-voted come later).
#' @export
night_turnout_table <- function(stats, booths_prev) {
  b <- .night_ref_latest(booths_prev)
  v <- ifelse(is.na(b$votes), 0, b$votes)
  tot <- data.table::data.table(district = b$district, v = v, night = b$booth_type %in% c("ordinary", "early", "postal"))
  agg <- tot[, list(total_votes = sum(v), night_votes = sum(v[night])), by = "district"]
  e <- data.table::data.table(district = sub(" District$", "", stats$district), enrolment = stats$enrolment)
  merge(e, agg, by = "district")
}

#' Expected votes per seat: enrolment x the seat's Assembly turnout at the previous election
#'
#' `basis = "final"`: the final all-vote-type Assembly total. `basis = "night"`: the part counted on the night
#' (ordinary + early + postal), i.e. expected-final times the seat's previous night share. A seat not in the
#' table takes the statewide rate.
#' @param enrolment Named numeric: enrolment per seat now (the feed's contests carry it).
#' @param prev [night_turnout_table()] output.
#' @param basis `"night"` or `"final"`.
#' @export
night_expected_votes <- function(enrolment, prev, basis = c("night", "final")) {
  basis <- match.arg(basis)
  col <- if (basis == "night") prev$night_votes else prev$total_votes
  rate <- col / prev$enrolment
  state_rate <- sum(col) / sum(prev$enrolment)
  r <- rate[match(names(enrolment), prev$district)]; r[is.na(r)] <- state_rate
  stats::setNames(unname(enrolment) * r, names(enrolment))
}

#' Run the night update, simulation and 2CP flow update from a prior state and a live booth table
#'
#' The same steps as `scripts/night_replay.R` (`run_one`), driven by a table of reported units instead of a
#' simulated fraction. A seat with no feed data (or none that matches a reference booth) keeps the prior.
#' @param st Saved prior state (`AUSPOL_NIGHT_DUMP` shape).
#' @param conv [night_booth_table()] output.
#' @param ref Booth table of the election before the one being counted (`output/booths-vicYYYY.csv`).
#' @param gap_k Pooled vote-type gap shrinkage (5 = the setting rehearsed in #160); `NULL` off.
#' @param total Counted-share denominator: `"expected"` (live: enrolment x turnout, see [night_expected_votes()], night basis),
#'   `"projected"` (from previous-election booth sizes; the over-confident fallback) or `"table"` (replay equivalence).
#' @param expected Named numeric of expected final votes per seat, for `total = "expected"`.
#' @param sims Simulations (default the state's).
#' @param use_tcp Condition on the VEC's 2CP flow where its pair is plausible.
#' @param lean Upper-house booth lean ([night_council_lean()]) for parties new to a seat; passed to
#'   [night_booth_update()]. `NULL` (default) leaves the update as before.
#' @param early_frac Share of each seat's early vote counted so far ([night_early_frac()]); passed to
#'   [night_booth_update()]. `NULL` (default) treats a reported early unit as complete, as before.
#' @param surge_fade `TRUE` (default since 2026-10-31) fades each seat's surge hazard by its counted share
#'   ([night_surge_fade()]); `FALSE` lets the pre-election surge keep firing after the count.
#' @param tcp_center Passed to [night_apply_tcp()] as `center`: `"median"` (default since 2026-10-31) or `"mean"`.
#' @param tcp_flow_floor Passed to [night_apply_tcp()] as `flow_sd_floor`: 0.01 (default). The measured
#'   between-seat flow error, 0.065, was ON for a day (31 Oct) and taken off: alone it never helped on the real-night
#'   replays (fed2022, fed2025, vic2022) and it made vic2022 worse at 10pm (Northcote). Replays and the per-fix split:
#'   `docs/reviews/night-replay-real-feed-2026-10-31.md`.
#' @param tcp_own_fp Passed to [night_apply_tcp()] as `own_fp`: `TRUE` reads each draw's implied flow from its own
#'   primaries (simulated with `keep_fp = TRUE`). `FALSE` (default) until measured on the real-night replays.
#' @param tcp_pair_r Passed to [night_apply_tcp()] as `pair_r`: `NULL` (default, unchanged) or the commission's
#'   night-pair reliability (`docs/plans/prereg-night-pair-trust-2026-11-11.md`).
#' @param tcp_pair_cal Passed to [night_apply_tcp()] as `pair_cal`: `NULL` (default, unchanged) or `c(alpha, beta)`,
#'   the calibrated pair prior (`docs/plans/prereg-night-pair-cal-2026-11-11.md`).
#' @param cand_ref Passed to [night_booth_update()]: `FALSE` (default, unchanged) or `TRUE`, a returning candidate's
#'   previous votes as their current class's booth reference (`docs/plans/prereg-night-candidate-ref-2026-11-11.md`).
#' @param class_split `NULL` (default, unchanged) or [night_class_split_params()]: two candidates of one minor class
#'   run separately from their counted figures (`docs/plans/prereg-night-class-split-2026-11-14.md`).
#' @param proj_sd Passed to [night_booth_update()]: `"old"` (default, unchanged) or `"fitted"`, the projection sd fitted on
#'   the three real replayed nights (`scripts/fit_night_projection_sd.R`).
#' @param lane_a `NULL` (default, unchanged) or a list (see [night_lane_a_args()]) of lane A switches passed to [night_booth_update()]:
#'   `booth_reg_k`, `booth_reg_all`, `type_pool_k`, `rep_sd` (`docs/plans/prereg-night-lane-a-2026-11-27.md`), and lane D's
#'   `type_sd`, `proj_tails` (`docs/plans/prereg-night-lane-d-2026-11-28.md`), and lane F's `booth_knn`
#'   (`docs/plans/prereg-night-booth-guess-2026-11-28.md`).
#' @param same_class `FALSE` (default, unchanged), `TRUE` (parameters from [night_same_class_params()] for the
#'   state's election) or a named `g`: switch B1, same-class candidates the simulator did not split moved by their own
#'   flow ([night_same_class_shift()]).
#' @param tcp_cand `FALSE` (default here, unchanged) or `TRUE`: switch B1c, the counted 2CP flow read against each
#'   finalist class's senior candidate ([night_tcp_obs()] `cand_level`). [night_cycle()] turns it on unless
#'   `cfg$tcp_cand` is `"off"`.
#' @param flow_group `NULL` (default) or a named seat -> region vector: [night_flow_pool()] also pulls each seat
#'   toward its own region's seats, by how much regions differ (30 Nov 2026).
#' @param flow_pool `FALSE` (default, unchanged) or `TRUE`: switch B2, counted flow errors pooled across seats of
#'   one final-pair type ([night_flow_pool()]) before each seat's own count is applied.
#' @param tcp_by_type `FALSE` (default, unchanged) or `TRUE`: switch B3, the counted flow mixed by vote type
#'   ([night_tcp_obs()] `by_type`, weights from `ref`).
#' @param flow_shift `FALSE` (default, unchanged) or `TRUE`: the night's measured preference-flow shift
#'   ([night_flow_shift_est()]) applied to the flow tables before the simulation (`docs/plans/flows-baseline-shift-2026-11-30.md`).
#' @param flow_shift_prior Named list of per-pair prior centres and scales for [night_flow_shift_est()]; `list()` uses its defaults.
#' @param flow_shift_mode `"pair"` (default: one logit shift per pair of parties) or `"pulls"` (party pulls,
#'   [night_flow_pulls_est()]; measured worse, kept off) or `"pulls2"` ([night_flow_pulls2_est()]: priors from past
#'   elections, pair departures at every cell, three-candidate counts as observations; `NIGHT_FLOW_SHIFT=pulls2`).
#' @param booth_hist Lane E: `NULL` (default, unchanged) or [night_booth_history()]'s table, passed to [night_booth_update()]
#'   (`docs/plans/prereg-night-booth-history-2026-12-01.md`; live switch `NIGHT_BOOTH_HISTORY`).
#' @return List: `sim`, `nu` (the update), `shares`, `sd`, `matched` (seats in both state and feed),
#'   `n_updated`, `class_split` (the split seats, or `NULL`); with any lane B switch on, also `same_class`,
#'   `flow_pool` and `tcp_by_type` (their per-seat detail, or `NULL`).
#' @export
night_run_update <- function(st, conv, ref, gap_k = 5, total = c("projected", "table", "expected"), expected = NULL, sims = NULL, use_tcp = TRUE,
                             lean = NULL, early_frac = NULL, surge_fade = TRUE, tcp_center = "median", tcp_flow_floor = 0.01, tcp_own_fp = FALSE,
                             tcp_pair_r = NULL, tcp_pair_cal = NULL, cand_ref = FALSE, class_split = NULL, proj_sd = "old", lane_a = NULL,
                             same_class = FALSE, flow_pool = FALSE, flow_group = NULL, tcp_by_type = FALSE, tcp_cand = FALSE,
                             flow_shift = FALSE, flow_shift_prior = list(), flow_shift_mode = "pair", booth_hist = NULL) {
  total <- match.arg(total)
  la_ok <- c("booth_reg_k", "booth_reg_all", "type_pool_k", "rep_sd", "type_sd", "proj_tails", "booth_knn")
  if (!is.null(lane_a) && (!is.list(lane_a) || !all(names(lane_a) %in% la_ok)))
    stop("NW30! lane_a must be a list with names among ", paste(la_ok, collapse = ", "), call. = FALSE)
  if (!is.numeric(tcp_flow_floor) || length(tcp_flow_floor) != 1L || !is.finite(tcp_flow_floor) || tcp_flow_floor < 0)
    stop("NW17! tcp_flow_floor must be one finite number >= 0 (got ", paste(format(tcp_flow_floor), collapse = ", "), ")", call. = FALSE)
  if (is.null(sims)) sims <- st$n_sims
  if (!is.null(st$swd) && nrow(st$swd) != sims) stop("NW2! the saved state has ", nrow(st$swd), " statewide draws; sims must equal that (dump the state at the sim count wanted)", call. = FALSE)
  seats <- rownames(st$shares)
  matched <- intersect(seats, unique(conv$live$district))
  shares <- st$shares; sdo <- st$sdo; swd <- st$swd
  nu <- do.call(night_booth_update, c(list(shares, night_prior_sd(shares, st$level_sd, st$level_mult, sdo), 1, conv$live, ref,
                           gap_k = gap_k, reported = conv$counted, total = total, expected = expected, lean = lean,
                           early_frac = early_frac, cand_ref = cand_ref, proj_sd = proj_sd, booth_hist = booth_hist), lane_a))
  if (nu$n_updated > 0L) {
    shares <- nu$shares; sdo <- nu$sd; swd <- night_shrink_draws(swd, 1 - nu$resolved)
  }
  # a state with no surge (surge_h NULL) has nothing to fade; night_surge_fade() would stop on it
  sh <- if (surge_fade && nu$n_updated > 0L && length(st$surge_h)) night_surge_fade(st$surge_h, nu$counted, seats) else st$surge_h
  # a split that fails this cycle (e.g. a booth table without candidate names, NCS1!) leaves the cycle as without it
  ncs <- if (!is.null(class_split) && nu$n_updated > 0L) tryCatch(night_class_split(conv$live, nu$units, nu$counted, class_split, seats),
    error = function(e) { message("NW24! night class split skipped this cycle: ", conditionMessage(e)); NULL }) else NULL
  csp <- .night_merge_split(st$coalition_split, ncs, seats)
  # seat_cluster / cluster_rho: the seat cluster factor the afternoon forecast ran with (AUSPOL_SEAT_CLUSTER_COR,
  # saved by fit_seats_full.R since 26 Nov 2026); NULL in an older state, which is the run without it.
  opv_mode <- is_opv_election(st$pair) || identical(Sys.getenv("NIGHT_OPV"), "1")
  run <- function(ov) simulate_seat_contests(seat_cluster = st[["seat_cluster"]], cluster_rho = st[["cluster_rho"]],
                                level_sd = st$level_sd, sd_override = sdo, level_mult = st$level_mult, shares, st$fm,
                                party_sd = st$psd, statewide_draws = swd, seat_sd = st$seat_sd, n_sims = sims,
                                breakout_p = st$bo$p, breakout_q = st$bo$q, coalition_split = csp, error_q = st$error_q,
                                smooth = st$smooth, seed = st$seed, party_cor = st$party_cor, shrink = st$shrink,
                                conditional_override = ov, conditional_override_sd = attr(ov, "sd"),
                                fallback_smooth = st$fb_smooth, shrink_k = st$shrink_k, flow_sd = st$flow_sd,
                                surge_h = sh, surge_party = st$surge_party, surge_from_zero = st$surge_from_zero,
                                surge_mu = st$surge_mu, surge_sd = st$surge_sd, keep_fp = use_tcp && isTRUE(tcp_own_fp),
                                exhaust = if (is.null(st[["exhaust"]])) 0 else st[["exhaust"]],
                                # the sets of four and three still in, for "who comes second" (reading only; NIGHT_STAGES=0 turns it off)
                                keep_stages = !identical(Sys.getenv("NIGHT_STAGES"), "0"))
  # Liberal card still unknown when the state was saved (fit_seats_full.R HTV2): mix the two card runs exactly as the
  # afternoon forecast did, so the night starts from the published forecast (review 31 Oct).
  hc <- st$htv_card
  # missing multi-survivor cells built from each seat's own two-way cells (R/night_fill_cells.R; NIGHT_FILL_CELLS=0: off),
  # before every shift below so the shifts and the three-candidate pull see them too
  if (.night_fill_on()) {
    st$htv_ov <- night_fill_cells(st$htv_ov, shares, st$fm)
    nf <- attr(st$htv_ov, "filled"); attr(st$htv_ov, "filled") <- NULL
    if (!is.null(hc)) { hc$labor_above <- night_fill_cells(hc$labor_above, shares, st$fm); hc$greens_above <- night_fill_cells(hc$greens_above, shares, st$fm)
      attr(hc$labor_above, "filled") <- NULL; attr(hc$greens_above, "filled") <- NULL }
    if (length(nf)) message(sprintf("NFC1 missing multi-survivor flow cells built from the seat's own two-way cells: %d cells in %d seats (e.g. %s)",
                                    sum(nf), length(nf), paste(utils::head(sprintf("%s %d", names(nf), nf), 4), collapse = ", ")))
  }
  # flow_shift (OFF by default; R/night_flow_shift.R): the shift per preference pair measured on the counted seats is
  # applied to EVERY exclusion where the pair both survive, before the simulation, in the per-seat flows and the shared
  # table alike. Off, nothing here runs and the cycle is the cycle before it.
  fshift <- NULL
  if (isTRUE(flow_shift) && use_tcp && nu$n_updated > 0L && nrow(conv$tcp)) {
    obs0 <- night_tcp_obs(conv$tcp, conv$live, nu$units, shares, opv = opv_mode)
    fs_early <- suppressWarnings(as.numeric(Sys.getenv("NIGHT_FLOW_SHIFT_EARLY", "0.15")))
    if (!is.finite(fs_early) || fs_early < 0) fs_early <- 0.15
    .k <- function(o, A, B) paste0(o, "|", paste(sort(c(A, B)), collapse = "+"))
    base <- function(s, o, A, B) {
      for (src in list(st$htv_ov[[s]], st$fm$conditional, st$fm$superset)) {
        v <- src[[.k(o, A, B)]]
        if (is.numeric(v) && all(c(A, B) %in% names(v)) && (v[[A]] + v[[B]]) > 0) return(v[[A]] / (v[[A]] + v[[B]]))
      }
      NA_real_
    }
    if (identical(flow_shift_mode, "pulls2")) {
      # version 2 (R/night_flow_pulls2.R): data-based priors, the pair departure at every cell where both survive, and
      # the three-candidate counts as observations; posterior mode applied (no draw propagation)
      cellf <- function(s, o, S) {
        k <- paste0(o, "|", paste(sort(S), collapse = "+"))
        for (src in list(st$htv_ov[[s]], st$fm$conditional, st$fm$superset)) {
          v <- src[[k]]
          if (is.numeric(v) && all(S %in% names(v)) && sum(v[S]) > 0) return(v[S] / sum(v[S]))
        }
        NULL
      }
      three0 <- .night_three_cp_file()
      cap <- Sys.getenv("NIGHT_FLOW_CAPTURE")   # scratch evaluation only: the fit's inputs, as this cycle saw them
      if (nzchar(cap)) saveRDS(list(obs = obs0, shares = shares, htv_ov = st$htv_ov, conditional = st$fm$conditional,
                                    superset = st$fm$superset, three = three0), cap)
      pf <- night_flow_pulls2_est(obs0, shares, cellf, three = three0, early = fs_early)
      if (!is.null(pf)) {
        shift_ov2 <- function(ov) { if (is.null(ov)) return(ov); o2 <- lapply(ov, night_flow_pulls2_apply, fit = pf); attributes(o2) <- attributes(ov); o2 }
        st$htv_ov <- shift_ov2(st$htv_ov)
        if (!is.null(hc)) { hc$labor_above <- shift_ov2(hc$labor_above); hc$greens_above <- shift_ov2(hc$greens_above) }
        st$fm$conditional <- night_flow_pulls2_apply(st$fm$conditional, pf); st$fm$superset <- night_flow_pulls2_apply(st$fm$superset, pf)
        sdp <- if (is.null(pf$cov)) rep(NA_real_, length(pf$p)) else sqrt(diag(pf$cov))[paste0("p:", names(pf$p))]
        message(sprintf("NFS3  party pulls v2 (logit, against Labor; %d two-candidate seats, %d three-candidate, optim %d): %s | class departures over 0.2: %s | pair departures: %s",
          pf$n2, pf$n3, pf$conv, paste(sprintf("%s %+.2f (sd %.2f)", names(pf$p_rel), pf$p_rel, sdp), collapse = ", "),
          { big <- pf$q[abs(pf$q) > 0.2]; if (length(big)) paste(sprintf("%s %+.2f", names(big), big), collapse = ", ") else "none" },
          paste(sprintf("%s %+.2f", names(pf$d), pf$d), collapse = ", ")))
        fshift <- data.table::data.table(mode = "pulls2", party = names(pf$p_rel), pull = unname(pf$p_rel))
      }
    } else if (identical(flow_shift_mode, "pulls")) {
      # party pulls + class departures + pair departures (R/night_flow_shift.R, night_flow_pulls_est)
      pf <- night_flow_pulls_est(obs0, shares, base)
      if (!is.null(pf)) {
        shift_ovp <- function(ov) { if (is.null(ov)) return(ov); o2 <- lapply(ov, night_flow_pulls_apply, fit = pf); attributes(o2) <- attributes(ov); o2 }
        st$htv_ov <- shift_ovp(st$htv_ov)
        if (!is.null(hc)) { hc$labor_above <- shift_ovp(hc$labor_above); hc$greens_above <- shift_ovp(hc$greens_above) }
        st$fm$conditional <- night_flow_pulls_apply(st$fm$conditional, pf); st$fm$superset <- night_flow_pulls_apply(st$fm$superset, pf)
        message(sprintf("NFS2  party pulls (logit, Labor 0; %d seats, optim %d): %s | class departures over 0.2: %s | pair departures: %s", pf$n, pf$conv,
          paste(sprintf("%s %+.2f", names(pf$p), pf$p), collapse = ", "),
          { big <- which(abs(pf$q) > 0.2, arr.ind = TRUE); if (nrow(big)) paste(sprintf("%s<-%s %+.2f", rownames(pf$q)[big[, 1]], colnames(pf$q)[big[, 2]], pf$q[big]), collapse = ", ") else "none" },
          paste(sprintf("%s %+.2f", names(pf$d), pf$d), collapse = ", ")))
        fshift <- data.table::data.table(mode = "pulls", party = names(pf$p), pull = unname(pf$p))
      }
    } else fshift <- night_flow_shift_est(obs0, shares, base, prior = flow_shift_prior, early = fs_early)
    if (!flow_shift_mode %in% c("pulls", "pulls2") && nrow(fshift)) {
      shift_ov <- function(ov) { if (is.null(ov)) return(ov); o2 <- lapply(ov, night_flow_shift_apply, est = fshift); attributes(o2) <- attributes(ov); o2 }
      st$htv_ov <- shift_ov(st$htv_ov)
      if (!is.null(hc)) { hc$labor_above <- shift_ov(hc$labor_above); hc$greens_above <- shift_ov(hc$greens_above) }
      st$fm$conditional <- night_flow_shift_apply(st$fm$conditional, fshift)
      st$fm$superset <- night_flow_shift_apply(st$fm$superset, fshift)
      message(sprintf("NFS1  flow shift per pair (logit, toward the first): %s", paste(sprintf("%s %+.2f (%+.2f to %+.2f; %d seats)",
        fshift$pair, fshift$shift, fshift$lo90, fshift$hi90, fshift$seats), collapse = "; ")))
    }
  }
  # preference flows learned from this election's counted booths (R/night_class_flow.R; NIGHT_CLASS_FLOW=1 or "all",
  # default off): "1" moves major/ONP/GRN cells via night_class_flow_est(); "all" (or NIGHT_ALL_PAIR_FLOWS=1) discovers
  # and updates ALL finalist pairings (including IND/LNP, ALP/IND, ALP/GRN, LNP/ONP) via night_all_pair_flows_est().
  cf_est <- NULL
  .ncf_mode <- Sys.getenv("NIGHT_CLASS_FLOW", "")
  .all_pairs_on <- identical(.ncf_mode, "all") || identical(Sys.getenv("NIGHT_ALL_PAIR_FLOWS"), "1")
  if ((identical(.ncf_mode, "1") || .all_pairs_on) && !is.null(fshift)) {
    # flow_shift has already moved every cell where a pair survives from the same booths: counting them twice
    message("NCF2! NIGHT_CLASS_FLOW skipped: flow_shift is on and has already moved these cells from the same counted booths")
  } else if (.all_pairs_on && use_tcp && nu$n_updated > 0L && nrow(conv$tcp)) {
    cf_est <- tryCatch(night_all_pair_flows_est(conv$tcp, conv$live, nu$units, opv = opv_mode),
                       error = function(e) { message("NCF9! all-pair flow skipped this cycle: ", conditionMessage(e)); NULL })
    if (!is.null(cf_est) && nrow(cf_est)) {
      kp <- suppressWarnings(as.numeric(Sys.getenv("NIGHT_CLASS_FLOW_KAPPA", as.character(.NCF_KAPPA)))); if (!is.finite(kp) || kp < 0) kp <- .NCF_KAPPA
      ap_ov <- function(ov) { if (is.null(ov)) return(ov); o2 <- lapply(ov, night_all_pair_flows_apply, est = cf_est, kappa = kp); attributes(o2) <- attributes(ov); o2 }
      cf_new <- tryCatch(list(ov = ap_ov(st$htv_ov), la = if (is.null(hc)) NULL else ap_ov(hc$labor_above), ga = if (is.null(hc)) NULL else ap_ov(hc$greens_above),
                              cond = night_all_pair_flows_apply(st$fm$conditional, cf_est, kp), sup = night_all_pair_flows_apply(st$fm$superset, cf_est, kp)),
                         error = function(e) { message("NCF9! all-pair flow cells not applied this cycle: ", conditionMessage(e)); NULL })
      if (!is.null(cf_new)) {
        st$htv_ov <- cf_new$ov
        if (!is.null(hc)) { hc$labor_above <- cf_new$la; hc$greens_above <- cf_new$ga }
        st$fm$conditional <- cf_new$cond; st$fm$superset <- cf_new$sup
        message(sprintf("NCF1  all-pair flows counted this election (%s, kappa %.0f, %d rows across %d pairs): %s",
                        if (opv_mode) "OPV" else "CPV", kp, nrow(cf_est), length(unique(cf_est$pair)),
                        paste(utils::head(sprintf("%s from %s %.3f (se %.3f; %d booths)", cf_est$pair, cf_est$from, cf_est$share_a, cf_est$se, cf_est$units), 8), collapse = "; ")))
      }
    }
  } else if (identical(.ncf_mode, "1") && use_tcp && nu$n_updated > 0L && nrow(conv$tcp)) {
    cf_est <- tryCatch(night_class_flow_est(conv$tcp, conv$live, nu$units, opv = opv_mode), error = function(e) { message("NCF9! class flow skipped this cycle: ", conditionMessage(e)); NULL })
    if (!is.null(cf_est) && nrow(cf_est)) {
      kp <- suppressWarnings(as.numeric(Sys.getenv("NIGHT_CLASS_FLOW_KAPPA", as.character(.NCF_KAPPA)))); if (!is.finite(kp) || kp < 0) kp <- .NCF_KAPPA
      cf_cl <- trimws(strsplit(Sys.getenv("NIGHT_CLASS_FLOW_CLASSES", "GRN"), ",", fixed = TRUE)[[1]])
      if (!length(cf_cl) || !all(cf_cl %in% c("GRN", "ALP", "LNP", "ONP"))) { message("NCF3! NIGHT_CLASS_FLOW_CLASSES must be a comma list of GRN, ALP, LNP, ONP (got '", Sys.getenv("NIGHT_CLASS_FLOW_CLASSES"), "'): Greens only"); cf_cl <- "GRN" }
      cf_ov <- function(ov) { if (is.null(ov)) return(ov); o2 <- lapply(ov, night_class_flow_apply, est = cf_est, kappa = kp, classes = cf_cl); attributes(o2) <- attributes(ov); o2 }
      # every new object is built before any is stored, so a failure leaves the cycle as without the class flows
      cf_new <- tryCatch(list(ov = cf_ov(st$htv_ov), la = if (is.null(hc)) NULL else cf_ov(hc$labor_above), ga = if (is.null(hc)) NULL else cf_ov(hc$greens_above),
                              cond = night_class_flow_apply(st$fm$conditional, cf_est, kp, cf_cl), sup = night_class_flow_apply(st$fm$superset, cf_est, kp, cf_cl)),
                         error = function(e) { message("NCF9! class flow cells not applied this cycle: ", conditionMessage(e)); NULL })
      if (!is.null(cf_new)) {
        st$htv_ov <- cf_new$ov
        if (!is.null(hc)) { hc$labor_above <- cf_new$la; hc$greens_above <- cf_new$ga }
        st$fm$conditional <- cf_new$cond; st$fm$superset <- cf_new$sup
        message(sprintf("NCF1  flow counted this election, cells moved for %s (share of the excluded class's votes to the first named, kappa %.0f): %s", paste(cf_cl, collapse = "+"), kp,
                        paste(sprintf("%s from %s %.3f (se %.3f; %d booths, %s votes)", cf_est$pair, cf_est$from, cf_est$share_a, cf_est$se, cf_est$units, format(round(cf_est$votes), big.mark = ",")), collapse = "; ")))
      }
    }
  }
  # seat cells changed by a flow step, c(cells, seats): what each step's log line reports
  cells_moved <- function(o, n) { if (is.null(o) || is.null(n)) return(c(0L, 0L)); k <- vapply(names(o), function(s) sum(!mapply(identical, o[[s]], n[[s]])), 0L); c(sum(k), sum(k > 0L)) }
  # Labor's share over the Greens of the others' and One Nation's votes, from the Labor v Greens booths (NIGHT_AG_FLOW=1,
  # default off; R/night_class_flow.R night_ag_flow_est): only the Labor:Greens split inside each cell moves
  if (identical(Sys.getenv("NIGHT_AG_FLOW"), "1") && is.null(fshift) && use_tcp && nu$n_updated > 0L && nrow(conv$tcp)) {
    ag_est <- tryCatch(night_ag_flow_est(conv$tcp, conv$live, nu$units), error = function(e) { message("NAG9! Labor v Greens flow skipped this cycle: ", conditionMessage(e)); NULL })
    if (!is.null(ag_est) && nrow(ag_est)) {
      kp <- suppressWarnings(as.numeric(Sys.getenv("NIGHT_CLASS_FLOW_KAPPA", as.character(.NCF_KAPPA)))); if (!is.finite(kp) || kp < 0) kp <- .NCF_KAPPA
      ag_cl <- trimws(strsplit(Sys.getenv("NIGHT_AG_FLOW_CLASSES", "OTH,ONP"), ",", fixed = TRUE)[[1]])
      if (!length(ag_cl) || !all(ag_cl %in% c("LNP", "ONP", "OTH", "IND", "OTH_RIGHT"))) { message("NAG3! NIGHT_AG_FLOW_CLASSES must be a comma list of LNP, ONP, OTH, IND, OTH_RIGHT (got '", Sys.getenv("NIGHT_AG_FLOW_CLASSES"), "'): OTH,ONP"); ag_cl <- c("OTH", "ONP") }
      ag_ov <- function(ov) { if (is.null(ov)) return(ov); o2 <- lapply(ov, night_ag_flow_apply, est = ag_est, kappa = kp, classes = ag_cl); attributes(o2) <- attributes(ov); o2 }
      ag_new <- tryCatch(list(ov = ag_ov(st$htv_ov), la = if (is.null(hc)) NULL else ag_ov(hc$labor_above), ga = if (is.null(hc)) NULL else ag_ov(hc$greens_above),
                              cond = night_ag_flow_apply(st$fm$conditional, ag_est, kp, ag_cl), sup = night_ag_flow_apply(st$fm$superset, ag_est, kp, ag_cl)),
                         error = function(e) { message("NAG9! Labor v Greens flow cells not applied this cycle: ", conditionMessage(e)); NULL })
      if (!is.null(ag_new)) {
        mv_ag <- cells_moved(st$htv_ov, ag_new$ov); st$htv_ov <- ag_new$ov
        if (!is.null(hc)) { hc$labor_above <- ag_new$la; hc$greens_above <- ag_new$ga }
        st$fm$conditional <- ag_new$cond; st$fm$superset <- ag_new$sup
        message(sprintf("NAG1%s Labor v Greens flow counted this election, %d seat cell(s) moved in %d seat(s) for %s (kappa %.0f): %s", if (mv_ag[1] > 0L) " " else "!", mv_ag[1], mv_ag[2], paste(ag_cl, collapse = "+"), kp,
                        paste(sprintf("%s to ALP over GRN %.3f (seat-bootstrap se %.3f; %d booths in %d seats, %s votes)", ag_est$from, ag_est$share_a, ag_est$se, ag_est$units, ag_est$seats, format(round(ag_est$votes), big.mark = ",")), collapse = "; ")))
      }
    } else if (!is.null(ag_est)) message("NAG2  Labor v Greens flow: too few counted Labor v Greens booths this cycle; cells left as they were")
  } else if (identical(Sys.getenv("NIGHT_AG_FLOW"), "1")) { message("NAG8! NIGHT_AG_FLOW is set but skipped this cycle (flow shift on, two-candidate counts off or none counted, or no seat updated)")
  }
  # The three-way split of each class's votes from the VEC's three-candidate counts by voting centre (NIGHT_3WAY_FLOW=1,
  # default off; R/night_class_flow.R night_3way_flow_est), applied to every seat's cells that hold all three survivors.
  # After the Labor v Greens flow, so where both speak the three-candidate counts have the last word.
  # Labor's share to the Greens over the Liberal, from the Greens v Liberal booths (NIGHT_GL_FLOW=1, default off;
  # night_ag_flow_est(a = "GRN", b = "LNP")): Labor's cells only, every seat and the shared tables. Essendon, 6 Dec 2026:
  # Greens 60.6% on a cell worth 77% while the count says 74.5% (se 8.6).
  if (identical(Sys.getenv("NIGHT_GL_FLOW"), "1") && is.null(fshift) && use_tcp && nu$n_updated > 0L && nrow(conv$tcp)) {
    gl_est <- tryCatch(night_ag_flow_est(conv$tcp, conv$live, nu$units, a = "GRN", b = "LNP"), error = function(e) { message("NGL9! Greens v Liberal flow skipped this cycle: ", conditionMessage(e)); NULL })
    gl_err <- is.null(gl_est); gl_est <- if (gl_err) NULL else gl_est[gl_est$from == "ALP"]
    if (!is.null(gl_est) && nrow(gl_est) == 1L) {
      gl_ov <- function(ov) { if (is.null(ov)) return(ov); o2 <- lapply(ov, night_pair_flow_apply, est = gl_est); attributes(o2) <- attributes(ov); o2 }
      gl_new <- tryCatch(list(ov = gl_ov(st$htv_ov), la = if (is.null(hc)) NULL else gl_ov(hc$labor_above), ga = if (is.null(hc)) NULL else gl_ov(hc$greens_above),
                              cond = night_pair_flow_apply(st$fm$conditional, gl_est), sup = night_pair_flow_apply(st$fm$superset, gl_est)),
                         error = function(e) { message("NGL9! Greens v Liberal flow cells not applied this cycle: ", conditionMessage(e)); NULL })
      if (!is.null(gl_new)) {
        mv_gl <- cells_moved(st$htv_ov, gl_new$ov); st$htv_ov <- gl_new$ov
        if (!is.null(hc)) { hc$labor_above <- gl_new$la; hc$greens_above <- gl_new$ga }
        st$fm$conditional <- gl_new$cond; st$fm$superset <- gl_new$sup
        message(sprintf("NGL1%s Labor to the Greens over the Liberal %.3f from the count (seat-bootstrap se %.3f; %d booths in %d seats, %s votes), %d seat cell(s) moved in %d seat(s)", if (mv_gl[1] > 0L) " " else "!", gl_est$share_a, gl_est$se, gl_est$units, gl_est$seats, format(round(gl_est$votes), big.mark = ","), mv_gl[1], mv_gl[2]))
      }
    } else if (!gl_err) message("NGL2  Greens v Liberal flow: too few counted Greens v Liberal booths this cycle; cells left as they were")
  } else if (identical(Sys.getenv("NIGHT_GL_FLOW"), "1")) { message("NGL8! NIGHT_GL_FLOW is set but skipped this cycle (flow shift on, two-candidate counts off or none counted, or no seat updated)")
  }
  # the three-way flow's seats, for NIGHT_PAIR_REACH below: NULL = that flow is off (reach applies everywhere);
  # character(0) = it is on but moved no seat this cycle (reach then applies NOWHERE: review, 7 Dec 2026)
  g3_seats <- if (identical(Sys.getenv("NIGHT_3WAY_FLOW"), "1")) character(0) else NULL
  if (identical(Sys.getenv("NIGHT_3WAY_FLOW"), "1") && is.null(fshift) && nu$n_updated > 0L) {
    bd3 <- Sys.getenv("NIGHT_TCP_3CP_BOOTH_DIR"); t23 <- Sys.getenv("NIGHT_TCP_SEAT_TOTALS")
    if (!nzchar(bd3) && nzchar(t23)) bd3 <- file.path(dirname(t23), "3cp-booth")
    w3 <- if (nzchar(bd3) && dir.exists(bd3)) tryCatch(night_3way_flow_est(bd3, conv$live), error = function(e) { message("N3W9! three-way flow skipped this cycle: ", conditionMessage(e)); NULL }) else NULL
    if (!is.null(w3) && nrow(w3)) {
      # SCOPE (Pete, 6 Dec 2026): only the seats whose last three are the estimate's three (Labor, Greens, Liberal), by the
      # seat's own cells as they stand. Read from the last FOUR: all three in it, the Greens not the lowest, and the fourth
      # not in the top two (two independents count as one class here, so Essendon's last three read wrongly as holding one). The rates come from two inner-suburban seats; applied everywhere they took 1.4-2.6
      # points off the Liberal before the last three in One Nation contests (Sunbury LIB 95 to 79). Seat cells only: the
      # shared tables every other seat falls back on are left alone.
      tri3 <- unique(w3$to)
      g3 <- tryCatch(names(Filter(isTRUE, vapply(rownames(shares), function(s) { l4 <- .night_last_three(shares[s, ], st$htv_ov[[s]], st$fm, n = 4L); if (is.null(l4) || !all(tri3 %in% names(l4))) return(FALSE)
        x4 <- setdiff(names(l4), tri3)
        if ("GRN" %in% tri3) l4[["GRN"]] > min(l4) && !x4 %in% names(sort(l4, decreasing = TRUE))[1:2]
        else min(l4[tri3]) > min(l4) && !x4 %in% names(sort(l4, decreasing = TRUE))[1:2] }, NA))),
                     error = function(e) { message("N3W9! three-way flow: last three not found (", conditionMessage(e), ")"); character(0) })
      w3_ov <- function(ov) { if (is.null(ov)) return(ov); o2 <- ov; for (s in intersect(names(ov), g3)) o2[[s]] <- night_3way_flow_apply(ov[[s]], w3); o2 }
      ov3_before <- st$htv_ov
      w3_new <- tryCatch(list(ov = w3_ov(st$htv_ov), la = if (is.null(hc)) NULL else w3_ov(hc$labor_above), ga = if (is.null(hc)) NULL else w3_ov(hc$greens_above)),
                         error = function(e) { message("N3W9! three-way flow cells not applied this cycle: ", conditionMessage(e)); NULL })
      if (!is.null(w3_new) && length(g3)) {
        st$htv_ov <- w3_new$ov
        if (!is.null(hc)) { hc$labor_above <- w3_new$la; hc$greens_above <- w3_new$ga }
        g3_seats <- g3; mv3 <- cells_moved(ov3_before, st$htv_ov)
        message(sprintf("N3W3%s three-way flow: %d cell(s) moved in %d of %d seat(s) ending %s: %s", if (mv3[1] > 0L) " " else "!", mv3[1], mv3[2], length(g3), paste(tri3, collapse = ", "), paste(g3, collapse = ", ")))
        message(sprintf("N3W1  three-way flow from the three-candidate counts (%d centres in %d seats), cells moved for ONP, OTH, IND: %s", w3$units[1], w3$seats[1],
                        paste(vapply(unique(w3$from), function(f) { e <- w3[w3$from == f]; sprintf("%s to %s (se %.2f; %s votes)", f, paste(sprintf("%s %.2f", e$to, e$share), collapse = " / "), max(e$se), format(round(e$votes[1]), big.mark = ",")) }, ""), collapse = "; ")))
      }
      else if (!is.null(w3_new)) message("N3W2  three-way flow: no seat ends Labor, Greens, Liberal by its own cells this cycle; cells left as they were")
    } else message(sprintf("N3W2  three-way flow: nothing learned this cycle (folder %s, %d workbook file(s)); cells left as they were", if (nzchar(bd3)) bd3 else "not set", if (nzchar(bd3) && dir.exists(bd3)) length(list.files(bd3, pattern = "[.]xlsx?$")) else 0L))
  } else if (identical(Sys.getenv("NIGHT_3WAY_FLOW"), "1")) { message("N3W8! NIGHT_3WAY_FLOW is set but skipped this cycle (flow shift on, or no seat updated)")
  }
  # three-candidate counts (R/night_three_cp.R): the seat's own cells pulled toward the VEC's three-way split
  three <- .night_three_cp_file(); t3det <- NULL
  three_file <- three   # the VEC's seat totals as published: what seats[].vec_3cp shows, whatever the model reads below
  # three-candidate counts BY BOOTH (R/night_three_cp_booth.R; NIGHT_TCP_3CP_BOOTH=1, default off): the seat's three-way split
  # from the VEC's booth spreadsheet, each booth weighted by its whole share of the seat's others' votes. A seat with a
  # workbook takes this reading in place of the seat-total one; folder NIGHT_TCP_3CP_BOOTH_DIR (default 3cp-booth beside
  # NIGHT_TCP_SEAT_TOTALS).
  if (identical(Sys.getenv("NIGHT_TCP_3CP_BOOTH", "0"), "1")) {
    bd <- Sys.getenv("NIGHT_TCP_3CP_BOOTH_DIR"); t2 <- Sys.getenv("NIGHT_TCP_SEAT_TOTALS")
    if (!nzchar(bd) && nzchar(t2)) bd <- file.path(dirname(t2), "3cp-booth")
    b3 <- if (nzchar(bd) && dir.exists(bd)) tryCatch(night_3cp_booth_seats(bd, conv$live), error = function(e) { message("T3B10! booth three-candidate counts skipped: ", conditionMessage(e)); NULL }) else NULL
    if (!is.null(b3)) {
      three <- if (is.null(three)) list(seats = list()) else three
      for (s3 in names(b3$seats)) three$seats[[s3]] <- b3$seats[[s3]]
      d3 <- attr(b3, "detail")
      message("T3B0 three-candidate counts by booth: ", paste(d3[, sprintf("%s %d booths (%d matched to first preferences), n_eff %.0f", seat, units, matched, n_eff)], collapse = "; "))
    }
  }
  if (!is.null(three)) {
    keep_attr <- function(new, old) { attributes(new) <- c(attributes(old)[setdiff(names(attributes(old)), "three_cp")], list(three_cp = attr(new, "three_cp"))); new }
    # the pull is sized on the seat's own exclusion cascade, read and smoothed as the simulation below reads it (2 Dec 2026)
    t3 <- function(ov) night_three_cp_apply(ov, shares, three, fm = st$fm, smooth = st$smooth, fallback_smooth = st$fb_smooth)
    st$htv_ov <- keep_attr(t3(st$htv_ov), st$htv_ov); t3det <- attr(st$htv_ov, "three_cp")
    if (!is.null(hc)) { hc$labor_above <- t3(hc$labor_above); hc$greens_above <- t3(hc$greens_above) }
    if (!is.null(t3det) && nrow(t3det)) message("NT3C three-candidate counts used: ", paste(t3det[, sprintf("%s %s model %.2f count %.2f used %.2f realised %.2f", seat, party, model_split, count_split, used_split, realised_split)], collapse = "; "),
                                                # (not `sh`: that name holds the surge hazard the simulation below reads)
                                                { t3un <- unique(t3det[t3det$cells_shared > 0 | t3det$cells_missing > 0, c("seat", "cells_shared", "cells_missing")])
                                                  if (nrow(t3un)) paste0(" | NOT reachable by the pull (shared-table or missing cells on the way to the last three): ",
                                                                         paste(sprintf("%s %d shared, %d missing", t3un$seat, t3un$cells_shared, t3un$cells_missing), collapse = "; ")) else "" })
  }
  # full distributions of preferences (R/night_dop.R; NIGHT_DOP=1, default off): a seat with a published distribution has
  # its cells replaced by the exact ones, and counts as exact evidence for the other seats' flow pooling. File NIGHT_DOP_FILE
  # (default dop.csv beside NIGHT_TCP_SEAT_TOTALS), a tidy CSV from dop_write().
  dop_obs <- NULL; dop_seats <- character()
  if (identical(Sys.getenv("NIGHT_DOP", "0"), "1")) {
    df <- Sys.getenv("NIGHT_DOP_FILE"); t2 <- Sys.getenv("NIGHT_TCP_SEAT_TOTALS")
    if (!nzchar(df) && nzchar(t2)) df <- file.path(dirname(t2), "dop.csv")
    dp <- if (nzchar(df) && file.exists(df)) tryCatch(dop_read_csv(df), error = function(e) { message("DOP16! distributions skipped: ", conditionMessage(e)); NULL }) else NULL
    if (!is.null(dp) && nrow(dp)) {
      dcells <- dop_cells(dp)
      st$htv_ov <- night_dop_apply(st$htv_ov, dcells)
      if (!is.null(hc)) { hc$labor_above <- night_dop_apply(hc$labor_above, dcells); hc$greens_above <- night_dop_apply(hc$greens_above, dcells) }
      dop_obs <- night_dop_obs(dp); dop_seats <- intersect(names(dcells), rownames(shares))
      message("DOP0 published distributions used: ", paste(sprintf("%s (%d cells)", dop_seats, lengths(dcells[dop_seats])), collapse = "; "))
    }
  }
  # our estimate of the final two and three on the votes counted so far (R/night_counted_est.R), with the seat's flow
  # cells as they stand after this cycle's shifts; reading only, the simulation does not use it (NIGHT_COUNTED_EST=0: off)
  cest <- NULL
  if (!identical(Sys.getenv("NIGHT_COUNTED_EST"), "0") && nrow(conv$live) && all(c("votes", "party") %in% names(conv$live))) {
    lv <- conv$live[conv$live$votes > 0, ]
    cv <- tapply(lv$votes, list(lv$district, classify_party(lv$party)), sum)
    cest <- lapply(stats::setNames(intersect(rownames(cv), seats), intersect(rownames(cv), seats)), function(s) {
      x <- cv[s, ]; x <- x[!is.na(x)]
      tryCatch(night_counted_est(x, st$htv_ov[[s]], st$fm), error = function(e) NULL) })
  }
  sim <- if (!is.null(hc) && is.finite(hc$p)) htv_mix_sims(run(hc$labor_above), run(hc$greens_above), hc$p) else run(st$htv_ov)
  n_tcp <- 0L
  # Lane B switches (R/night_flow.R, docs/plans/prereg-night-lane-b-2026-11-27.md), each OFF by default: off, the
  # code below is the code before them.
  sc_g <- if (isTRUE(same_class)) night_same_class_params(st$pair) else if (is.numeric(same_class)) same_class else NULL
  sc_det <- NULL; fpool_det <- NULL; obs <- NULL
  if (!is.null(sc_g) && nu$n_updated > 0L) {
    sim <- night_same_class_shift(sim, .night_cand_votes(conv$live, nu$units, seats), shares, sc_g, st$coalition_split, ncs)
    sc_det <- attr(sim, "same_class")
  }
  if (use_tcp && nu$n_updated > 0L && nrow(conv$tcp)) {
    obs <- if (!isTRUE(tcp_cand) && !isTRUE(tcp_by_type)) night_tcp_obs(conv$tcp, conv$live, nu$units, shares, opv = opv_mode) else
      night_tcp_obs(conv$tcp, conv$live, nu$units, shares, cand_level = isTRUE(tcp_cand), by_type = if (isTRUE(tcp_by_type)) ref else NULL, opv = opv_mode)
    n_tcp <- nrow(obs)
    if (nrow(obs)) obs[, counted_frac := unname(nu$counted[seat])]   # share of the seat's expected votes counted (the unseen-votes projection, night_apply_tcp)
    # late-count spread (NIGHT_TCP_LATE_SPREAD): the votes the VEC's own figures say are still out, a floor on the unseen votes
    if (nrow(obs) && nzchar(Sys.getenv("NIGHT_TCP_LATE_SPREAD")) && !nzchar(Sys.getenv("NIGHT_POSTAL_EARLY_FILE"))) message("NPE5! NIGHT_TCP_LATE_SPREAD is set without NIGHT_POSTAL_EARLY_FILE: the late-count spread uses the expected total alone")
    if (nrow(obs) && nzchar(Sys.getenv("NIGHT_TCP_LATE_SPREAD")) && !identical(Sys.getenv("NIGHT_INCLUDE_LATE"), "1")) message("NPE6! NIGHT_TCP_LATE_SPREAD without NIGHT_INCLUDE_LATE=1: absent and provisional votes already counted read as still to come")
    if (nrow(obs) && nzchar(Sys.getenv("NIGHT_TCP_LATE_SPREAD")) && nzchar(Sys.getenv("NIGHT_POSTAL_EARLY_FILE"))) {
      uk <- tryCatch(night_unseen_known(conv$live, ref, vec_postal_early_read(Sys.getenv("NIGHT_POSTAL_EARLY_FILE"))),
                     error = function(e) { message("NPE3! votes still out not built (", conditionMessage(e), "): the late-count spread uses the expected total alone"); NULL })
      if (is.null(uk)) message("NPE5! votes still out: nothing built from the postal and early summary (empty sheet or no live votes); the late-count spread uses the expected total alone")
      if (!is.null(uk)) { obs[, unseen_known := unname(uk[seat])]
        message(sprintf("NPE4  votes still out from the VEC's figures: %d of %d seats, median %.0f, total %.0f", sum(is.finite(obs$unseen_known)), nrow(obs), stats::median(obs$unseen_known, na.rm = TRUE), sum(obs$unseen_known, na.rm = TRUE))) }
    }
    # A seat whose two-candidate count the VEC has replaced with a three-candidate one: the two-candidate pair is no longer
    # the commission's pick of the final two (it dropped that count because the pair was in doubt), so it moves no draws
    # onto its pair. Its counted flow still updates the draws that already hold the pair. Ivanhoe, 2 Dec 2026: a 34-vote
    # Labor v Liberal page from 7:50pm on the night, carried 495 rounds after the VEC withdrew it, moved 4,773 of 20,000
    # draws onto Labor v Liberal (0.46 -> 0.70) while the three-candidate count had Labor third.
    if (nrow(obs) && !is.null(t3det) && nrow(t3det)) obs[, pair_evidence := !seat %in% t3det$seat]
    # NIGHT_PAIR_REACH=<points> (Pete, 6 Dec 2026; unset = off): where the third of the seat's last three is within that many
    # points of the lower of the VEC's counted pair, the VEC's choice of pair is no evidence of the final two (it was made
    # before the count showed a three-way contest) and moves no draws. Broadmeadows: Labor 31.2 v Greens 31.0 at the last
    # three, 48% of draws on Labor v Liberal, 71% after the VEC's Labor v Liberal count was read as evidence.
    # With the three-way flow on, only in ITS seats (the last three Labor, Greens, Liberal, where the flows are learned from real
    # counts): everywhere, it flipped Melton to Liberal 77% on unlearned flows (Labor third by 1.2 points), against the count-watchers.
    reach <- suppressWarnings(as.numeric(Sys.getenv("NIGHT_PAIR_REACH")))
    if (nzchar(Sys.getenv("NIGHT_PAIR_REACH")) && !(is.finite(reach) && reach >= 0)) message("NPR8! NIGHT_PAIR_REACH='", Sys.getenv("NIGHT_PAIR_REACH"), "' is not a number of points: pair reach is off")
    if (is.finite(reach) && reach >= 0 && !is.null(g3_seats) && !length(g3_seats)) message("NPR2  pair reach: the three-way flow moved no seat this cycle, so the VEC's counted pair is read as usual everywhere")
    if (nrow(obs) && is.finite(reach) && reach >= 0) {
      near <- tryCatch(vapply(seq_len(nrow(obs)), function(i) { s <- obs$seat[i]; if (!s %in% rownames(shares) || (!is.null(g3_seats) && !s %in% g3_seats)) return(FALSE)
        l3 <- .night_last_three(shares[s, ], st$htv_ov[[s]], st$fm); pr <- c(obs$a[i], obs$b[i])
        if (is.null(l3) || !all(pr %in% names(l3))) return(FALSE)
        isTRUE(l3[[setdiff(names(l3), pr)]] >= min(l3[pr]) - reach) }, NA), error = function(e) { message("NPR9! pair reach skipped: ", conditionMessage(e)); rep(FALSE, nrow(obs)) })
      if (any(near)) { if (!"pair_evidence" %in% names(obs)) obs[, pair_evidence := TRUE]
        obs[near, pair_evidence := FALSE]
        message(sprintf("NPR1  the VEC's counted pair moves no draws in %d seat(s) with a third candidate within %.1f points (looked in %s): %s", sum(near), reach, if (is.null(g3_seats)) "every seat" else sprintf("the three-way flow's %d seats", length(g3_seats)), paste(obs$seat[near], collapse = ", "))) }
    }
    if (isTRUE(flow_pool)) {
      obs_pool <- obs
      if (!is.null(dop_obs) && nrow(dop_obs)) obs_pool <- data.table::rbindlist(list(obs[!obs$seat %in% dop_obs$seat], dop_obs), use.names = TRUE, fill = TRUE)
      sim <- night_flow_pool(sim, obs_pool, shares, group = flow_group, exact = dop_seats); fpool_det <- attr(sim, "flow_pool")
    }
    sim <- night_apply_tcp(sim, obs, center = tcp_center, flow_sd_floor = tcp_flow_floor, own_fp = tcp_own_fp, pair_r = tcp_pair_r, pair_cal = tcp_pair_cal)
  }
  if (!is.null(fshift)) attr(sim, "flow_shift") <- fshift
  out <- list(sim = sim, nu = nu, shares = shares, sd = sdo, matched = matched, n_updated = nu$n_updated, n_tcp = n_tcp,
       class_split = if (is.null(ncs)) NULL else attr(ncs, "detail"), counted_est = cest, three_cp = three_file,
       # votes in the commission's two-candidate count, by seat, and the seat's expected votes (the count-cover block of the JSON)
       tcp_votes = if (!is.null(obs) && nrow(obs)) stats::setNames(obs$votes, obs$seat) else NULL, expected_votes = expected,
       # each seat's early and postal votes: counted, last time's, and the VEC summary's (NIGHT_POSTAL_EARLY_FILE; the VEC figures are left out when it is unset or unreadable)
       votes_by_type = tryCatch({
         pef <- Sys.getenv("NIGHT_POSTAL_EARLY_FILE"); sh <- NULL
         if (nzchar(pef)) sh <- tryCatch(vec_postal_early_read(pef), error = function(e) { message("NPE1! the postal and early summary could not be read (", conditionMessage(e), "): publishing without the VEC totals"); NULL })
         night_votes_by_type(conv$live, ref, sh) }, error = function(e) { message("NPE2! early and postal votes by seat not built (", conditionMessage(e), ")"); NULL }))
  if (!is.null(sc_g) || isTRUE(flow_pool) || isTRUE(tcp_by_type) || isTRUE(tcp_cand)) {
    out$same_class <- sc_det; out$flow_pool <- fpool_det
    out$tcp_by_type <- if (isTRUE(tcp_by_type) && !is.null(obs) && nrow(obs) && "type_mix" %in% names(obs)) obs[obs$type_mix] else NULL
  }
  out
}

#' Build the published-shape JSON document from a night update
#'
#' Same top-level keys as `forecast-vic2026.json` (scripts/build_forecast_json.R) plus `counted_pct` per seat and
#' a `night` block (built_at, the snapshot it came from, how many seats had feed data). Fields the night
#' model does not recompute (`track_record`, `poll_source`, `region`) are copied from `base` when given, else NULL.
#' `primary_q` is not produced (the update gives a posterior sd, not draws); `primary_sd` is given instead.
#' Added for the live page (#162), all additive: per party `chamber$parties[[p]]$hist` (draws giving k seats, k = 0..`chamber_seats`),
#' per seat party `primary_prior` (the afternoon first preference, so the page can show movement) and per seat `vec_2cp`
#' (the VEC's two-candidate count where the update used it, else `null`: `vec_share_a` is the RAW counted share of `a` over `a` + `b`
#' in the booths reported, `flow_share_a` the flow-based projection of the final share from first preferences and flow, `model_share_a` the
#' simulated posterior mean, and `wrong_pair` TRUE when the VEC's pair is not one the model expected).
#' Added 23 Nov 2026 for the seat panel: per seat `final_twos` ([night_final_twos()], the afternoon file's shape) and
#' `final_two$leader_tcp` (the leader's 2CP share in percent over the draws with that pair: q05, q50, q95; `null` for a same-class pair).
#' @param base A parsed published `forecast-vic2026.json` (list), or `NULL`.
#' @param st Saved afternoon state (an `AUSPOL_NIGHT_DUMP` RDS, read).
#' @param res Result of [night_run_update()].
#' @param snapshot Path of the snapshot the update came from.
#' @param election Election label.
#' @param election_date Polling day, `YYYY-MM-DD`.
#' @param booths [night_booth_results()] output, written as top-level `booths` (by district: the booths reported so far); `NULL` writes `"booths": null`, which the page reads as none reported.
#' @param swing [night_seat_swing()] output, written as `swing` on each seat it names (points toward Labor); a seat it
#'   does not name, or `NULL`, writes `"swing": null`, which the page draws without an arrow.
#' @export
night_build_json <- function(st, res, snapshot, base = NULL, election = "vic2026", election_date = "2026-11-28", booths = NULL,
                             swing = NULL) {
  sim <- res$sim; tot <- as.data.frame(sim$totals); parties <- colnames(sim$totals)
  seats <- rownames(res$shares); n_seats <- length(seats)
  majority <- if (!is.null(base$majority)) base$majority else floor(n_seats / 2) + 1L
  q <- function(x) as.list(round(stats::quantile(x, c(0.05, 0.25, 0.5, 0.75, 0.95), type = 1), 1))
  row_max <- do.call(pmax, as.list(tot)); n_at_max <- Reduce(`+`, lapply(parties, function(p) tot[[p]] == row_max))
  chamber <- lapply(parties, function(p) list(party = p, expected = round(mean(tot[[p]]), 2),
                                              p_majority = round(mean(tot[[p]] >= majority), 4),
                                              p_most_seats = round(mean(tot[[p]] == row_max), 4),
                                              p_most_seats_strict = round(mean(tot[[p]] == row_max & n_at_max == 1L), 4),
                                              quantiles = q(tot[[p]]),
                                              # draws that gave this party k seats, k = 0..chamber_seats (index k + 1): the page's histograms
                                              hist = unname(as.integer(table(factor(as.integer(tot[[p]]), levels = 0:n_seats))))))
  names(chamber) <- parties
  maj_l <- if ("LNP" %in% parties) tot$LNP else 0; maj_a <- if ("ALP" %in% parties) tot$ALP else 0
  onp <- if ("ONP" %in% parties) tot$ONP else 0
  onp_bop <- mean(pmax(maj_l, maj_a) < majority & pmax(maj_l, maj_a) + onp >= majority & onp > 0)
  region <- if (!is.null(base$seats)) stats::setNames(vapply(base$seats, function(s) if (is.null(s$region)) NA_character_ else s$region, ""), vapply(base$seats, `[[`, "", "seat")) else NULL
  wp <- as.data.frame(sim$win_prob)
  nt <- attr(sim, "night_tcp"); if (!is.null(nt)) nt <- as.data.frame(nt)
  tw <- sim$tcp_winner; tr <- sim$tcp_runnerup
  seat_rows <- lapply(seats, function(s) {
    w <- wp[wp$seat == s, ]
    # label: the name a reader knows (R/night_labels.R: "Victorian Socialists", not OTH), from the count's candidates
    lab <- if (!is.null(res$class_labels)) res$class_labels[[s]] else NULL
    labof <- function(p) if (!is.null(lab) && p %in% names(lab)) unname(lab[[p]]) else NULL
    ps <- lapply(colnames(res$shares), function(p) list(party = p, label = labof(p), win_prob = round(if (p %in% w$party) w$prob[w$party == p] else 0, 4),
                                                         primary = round(res$shares[s, p], 2), primary_sd = round(res$sd[s, p], 2),
                                                         primary_prior = if (!is.null(st$shares) && s %in% rownames(st$shares) && p %in% colnames(st$shares)) round(st$shares[s, p], 2) else NULL,
                                                         candidate = NULL, sitting = NULL))
    # stages: the likeliest sets of four and of three candidates still in during the count, how often each comes up in
    # the simulations, and each member's vote share at that moment ("who comes second"; keep_stages, 30 Nov 2026)
    stg <- NULL
    if (!is.null(sim$stages)) {
      one <- function(tab) { if (is.null(tab) || !nrow(tab)) return(I(list())); tab <- tab[order(-tab$p), , drop = FALSE]; tab <- tab[tab$p >= 0.02, , drop = FALSE]
        lapply(utils::head(seq_len(nrow(tab)), 4L), function(r) { mem <- strsplit(tab$set[r], "+", fixed = TRUE)[[1]]
          mem <- mem[order(-unlist(tab[r, mem]))]
          list(p = round(tab$p[r], 4), members = lapply(mem, function(m) list(party = m, label = labof(m), share = round(100 * tab[r, m], 1)))) }) }
      stg <- list(four = one(sim$stages$four[[s]]), three = one(sim$stages$three[[s]]))
    }
    ps <- ps[order(-vapply(ps, `[[`, numeric(1), "win_prob"))]
    ft <- NULL
    # draws with no final two (three or more still in at the count) are left out, as in night_final_twos(), so the
    # pair here is always final_twos[[1]]'s and an "NA|NA" pair can never come first
    okd <- if (!is.null(tw) && s %in% colnames(tw)) !is.na(tw[, s]) & !is.na(tr[, s]) else FALSE
    if (any(okd)) {
      pr <- paste(pmin(tw[, s], tr[, s]), pmax(tw[, s], tr[, s]), sep = "|"); top <- names(sort(table(pr[okd]), decreasing = TRUE))[1]
      hit <- okd & pr == top; ab <- strsplit(top, "|", fixed = TRUE)[[1]]
      lead <- names(sort(table(tw[hit, s]), decreasing = TRUE))[1]
      # one copy of the leader removed, so a same-class pair ("LNP|LNP", Liberal v National) keeps other = LNP; there the
      # draws cannot say which candidate won, so no leader-win share (as fit_seats_full.R's seat ranges)
      other <- ab[-match(lead, ab)]
      lq <- if (identical(lead, other) || is.null(sim$tcp_share)) NULL else .night_tcp_q(tw[hit, s], sim$tcp_share[hit, s], lead)
      ft <- list(leader = lead, other = other, p_pair = round(mean(hit), 4),
                 p_leader_wins_pair = if (identical(lead, other)) NULL else round(mean(tw[hit, s] == lead), 4),
                 leader_tcp = lq)
    }
    fts <- if (!is.null(tw) && !is.null(sim$tcp_share) && s %in% colnames(tw)) night_final_twos(tw[, s], tr[, s], sim$tcp_share[, s]) else I(list())
    # the VEC's two-candidate count where the update used it: `wrong_pair` TRUE = the VEC's pair is not one the model expected
    v2 <- NULL
    if (!is.null(nt) && s %in% nt$seat) { r <- nt[nt$seat == s, ][1L, ]
      v2 <- list(a = r$a, b = r$b, vec_share_a = if (is.finite(r$raw_a)) round(r$raw_a, 4) else NULL, flow_share_a = round(r$obs_a, 4), model_share_a = if (is.finite(r$post_a)) round(r$post_a, 4) else NULL,
                 pair_share = round(r$pair_share, 4), wrong_pair = isTRUE(r$flag)) }
    row <- list(seat = s, vec_2cp = v2, region = if (!is.null(region) && s %in% names(region) && !is.na(region[[s]])) region[[s]] else NULL,
         favourite = ps[[1]]$party, favourite_prob = ps[[1]]$win_prob, final_two = ft, final_twos = fts,
         counted_pct = round(100 * unname(res$nu$counted[s]), 1), parties = ps, stages = stg,
         swing = if (!is.null(swing) && s %in% names(swing)) unname(swing[s]) else NULL,
         # OUR ESTIMATE on the votes counted so far (not a count): the counted first preferences run through the
         # model's flows (R/night_counted_est.R); null when the seat has no counted votes
         counted_est = if (!is.null(res$counted_est[[s]])) c(res$counted_est[[s]], list(kind = "estimate")) else NULL)
    # THE VEC'S OWN three-candidate count (a count, not our estimate), only on seats that have one: the key is absent
    # elsewhere, so every other seat's JSON is unchanged (Pete, 2 Dec 2026: the page showed only our projections)
    v3 <- night_vec_3cp_json(res$three_cp, s, labof, cov = if (!is.null(res$counted_est[[s]])) res$counted_est[[s]]$votes_covered else NULL)
    if (!is.null(v3)) row$vec_3cp <- v3
    # HOW MUCH OF THE SEAT EACH COUNT COVERS (Pete, 2 Dec 2026: "show both: primary counted % and 2CP/3CP counted %"), as a
    # share of the seat's EXPECTED votes (the same denominator as counted_pct): primary_pct is counted_pct; cp_kind says
    # which commission count (the VEC's three-candidate count where the seat has one, else its two-candidate count);
    # cp_votes the votes in it; cp_pct the share of expected_votes. NULL where the seat has no such count or no expected figure.
    ev <- if (!is.null(res$expected_votes) && s %in% names(res$expected_votes)) unname(res$expected_votes[[s]]) else NA_real_
    cpv <- if (!is.null(v3)) v3$votes else if (!is.null(res$tcp_votes) && s %in% names(res$tcp_votes)) unname(res$tcp_votes[[s]]) else NA_real_
    cpk <- if (!is.null(v3)) "3cp" else if (is.finite(cpv)) "2cp" else NULL
    row$count_cover <- list(primary_pct = row$counted_pct, cp_kind = cpk, cp_votes = if (is.finite(cpv)) round(cpv) else NULL,
                            cp_pct = if (is.finite(cpv) && is.finite(ev) && ev > 0) round(100 * cpv / ev, 1) else NULL,
                            expected_votes = if (is.finite(ev)) round(ev) else NULL,
                            by_type = if (!is.null(res$votes_by_type)) res$votes_by_type[[s]] else NULL)
    row
  })
  list(election = election, election_date = election_date, built_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
       git_sha = tryCatch(trimws(system2("git", c("rev-parse", "--short", "HEAD"), stdout = TRUE, stderr = FALSE)), error = function(e) NA_character_),
       models_promoted_at = base$models_promoted_at, track_record = base$track_record, poll_source = base$poll_source,
       chamber_seats = n_seats, seats_simulated = n_seats, seats_not_simulated = I(character()), majority = majority,
       n_sims = nrow(tot),
       chamber = list(parties = chamber, p_hung = round(mean(row_max < majority), 4), p_onp_balance_of_power = round(onp_bop, 4),
                      p_tie_most = round(mean(n_at_max > 1L), 4)),
       night = list(snapshot = snapshot$file, snapshot_stamp = snapshot$stamp, snapshot_archived = snapshot$archived,
                    seats_with_feed_data = length(res$matched), seats_updated = res$n_updated, seats_with_2cp = res$n_tcp,
                    prior_state = st$pair, counted_denominator = res$denominator, unreported_booths_listed = res$n_placeholder, snapshot_booths_not_listed = res$n_unlisted, seats_on_projected_denominator = length(res$nu$fallback_projected), mean_counted_pct = round(100 * mean(res$nu$counted), 1)),
       seats = seat_rows, booths = booths)
}

# `lead`'s 2CP share in percent over draws w (count winners) / sh (winner's share, 0-1): q05, q50, q95
.night_tcp_q <- function(w, sh, lead) {
  v <- 100 * ifelse(w == lead, sh, 1 - sh); v <- v[is.finite(v)]
  if (!length(v)) return(NULL)
  q <- round(stats::quantile(v, c(0.05, 0.5, 0.95), names = FALSE, type = 7), 2)
  list(q05 = q[1], q50 = q[2], q95 = q[3])
}

#' Every final-two pair in at least `min_p` of the night's draws, for one seat
#'
#' The night version of the afternoon file's `seats[].final_twos` (`scripts/fit_seats_full.R`, TCP2): same rules and
#' the same JSON shape, so a page reads both files the same way. Pairs run most draws first, ties alphabetically; `a`
#' is whichever of the pair wins it more often, `a_tcp` its 2CP share in percent over the draws with that pair (q05,
#' q50, q95), `NULL` for a same-class pair, where the draws cannot say which candidate won. The most common pair is
#' always kept, even under `min_p`.
#' @param w,r Character vectors, one per draw: the count winner and runner-up (`sim$tcp_winner[, seat]`, `tcp_runnerup`).
#' @param sh Numeric vector, one per draw: the winner's share of the two-candidate total, 0-1 (`sim$tcp_share[, seat]`).
#' @param min_p Smallest share of draws a pair needs to be listed (0.01, a display threshold).
#' @return A list (wrapped in `I()`, so an empty one writes `[]`) of `list(a, b, p_pair, a_tcp)`.
#' @export
night_final_twos <- function(w, r, sh, min_p = 0.01) {
  if (length(w) != length(r) || length(w) != length(sh)) stop("NW25! night_final_twos: w, r and sh differ in length", call. = FALSE)
  ok <- !is.na(w) & !is.na(r) & is.finite(sh)
  if (!any(ok)) return(I(list()))
  pair <- ifelse(w < r, paste(w, r, sep = "|"), paste(r, w, sep = "|"))
  tb <- table(pair[ok]); tb <- tb[order(-as.numeric(tb), names(tb))]
  tb <- tb[as.numeric(tb) / length(w) >= min_p | names(tb) == names(tb)[1]]
  I(lapply(names(tb), function(pr) {
    k <- ok & pair == pr; ab <- strsplit(pr, "|", fixed = TRUE)[[1]]
    lead <- ab[which.max(c(sum(w[k] == ab[1]), sum(w[k] == ab[2])))]; other <- ab[-match(lead, ab)]
    list(a = lead, b = other, p_pair = round(mean(k), 4),
         a_tcp = if (identical(lead, other)) NULL else .night_tcp_q(w[k], sh[k], lead))
  }))
}

#' Write a JSON document atomically and validated: temp file, read it back, then rename over the target
#' @return The target path. Stops (NW4) without touching the target if the document does not read back as expected.
#' @param doc The document (a list) to write.
#' @param out_file Target path.
#' @param min_seats Fewest seats the read-back document must hold.
#' @export
night_publish_json <- function(doc, out_file, min_seats = 1L) {
  dir.create(dirname(out_file), recursive = TRUE, showWarnings = FALSE)
  tmp <- paste0(out_file, ".tmp-", Sys.getpid())
  on.exit(if (file.exists(tmp)) unlink(tmp), add = TRUE)
  writeLines(jsonlite::toJSON(doc, auto_unbox = TRUE, null = "null", digits = 4), tmp)
  back <- tryCatch(jsonlite::fromJSON(tmp, simplifyVector = FALSE), error = function(e) NULL)
  if (is.null(back) || length(back$seats) < min_seats || is.null(back$chamber) || is.null(back$night))
    stop("NW4! output did not read back as a full document; nothing published", call. = FALSE)
  if (!isTRUE(file.rename(tmp, out_file))) stop("NW4! could not rename ", tmp, " to ", out_file, call. = FALSE)
  out_file
}

# The calibrated night-pair prior the live night runs at (docs/plans/prereg-night-pair-cal-2026-11-11.md, PASSED on the
# three real-night replays 11 Nov, deciding-runs/20261111-1130-night-pair-cal-r2/). Fitted by scripts/fit_night_pair_cal.R
# on fed2022 + vic2022 + fed2025 (388 seats with a shown pair, 33 wrong), r 0.944; docs/CONSTANTS.md. Refit after any
# new real night.
.NIGHT_PAIR_CAL <- c(0.945244, 0.681490)

# cfg$tcp_pair_cal: NULL or "fitted" -> .NIGHT_PAIR_CAL; "off" -> NULL (the pair_min cliff); "alpha,beta" or a
# length-2 numeric -> that pair.
.night_pair_cal_cfg <- function(x) {
  if (is.null(x) || identical(x, "fitted")) return(.NIGHT_PAIR_CAL)
  if (identical(x, "off")) return(NULL)
  v <- if (is.character(x)) suppressWarnings(as.numeric(strsplit(x, ",", fixed = TRUE)[[1]])) else as.numeric(x)
  if (length(v) != 2L || any(!is.finite(v)))
    stop("NW19! tcp_pair_cal must be \"fitted\", \"off\" or \"alpha,beta\" (got ", paste(format(x), collapse = ","), ")", call. = FALSE)
  v
}

# cfg$cand_ref: NULL -> "copy" on the website source (Pete, 11 Nov 2026: on for the 28 Nov night; the website pages
# carry candidate names, the feed table does not) and off on the feed; "off" -> FALSE; "copy" / "move" as given.
.night_cand_ref_cfg <- function(x, web) {
  if (is.null(x)) return(if (isTRUE(web)) "copy" else FALSE)
  if (identical(x, "off") || isFALSE(x)) return(FALSE)
  if (identical(x, "copy") || identical(x, "move")) return(x)
  stop("NW20! cand_ref must be \"off\", \"copy\" or \"move\" (got ", paste(format(x), collapse = ","), ")", call. = FALSE)
}

# cfg$proj_sd: NULL or "old" -> the rehearsal-table projection sd (unchanged); "fitted" -> the curve fitted on the three real
# replayed nights (scripts/fit_night_projection_sd.R). Opt-in until Pete decides.
.night_proj_sd_cfg <- function(x) {
  if (is.null(x) || identical(x, "old")) return("old")
  if (identical(x, "fitted")) return("fitted")
  if (identical(x, "max")) return("max")
  stop("NW26! proj_sd must be \"old\", \"fitted\" or \"max\" (got ", paste(format(x), collapse = ","), ")", call. = FALSE)
}

# cfg$rep_sd (lane A3, docs/plans/prereg-night-lane-a-2026-11-27.md; seat-level replay PASSED 28 Nov 2026 12:40am, all three
# real nights): NULL -> ON at the fitted c(0.0458, 0) (Pete's rule: a fix that passes overnight is switched on); "off" or
# "0,0" -> off (the night command's --loop=--rep-sd=off turns it off mid-count); "a,b" as given. Widens the projection sd
# by how unlike the counted booths are the ones still to come (night_booth_update()'s rep_sd).
.NIGHT_REP_SD <- c(0.0458, 0)
.NIGHT_BOOTH_KNN <- "10,1,10,2"   # lane F default for the live night (night_cycle): per-booth guess on polling booths, and each vote type matched to the booths most like it (h,k,size_w,types; types 2 = "knn"); "off" turns it off. Pete's overrides of the prereg, 28 Nov 2026 (Amendments 1 and 3)
.NIGHT_PROJ_TAILS <- "t"   # lane D2 default for the live night (night_cycle); "normal" is the old normal-normal combine
.night_rep_sd_cfg <- function(x) {
  if (is.null(x)) return(list(rep_sd = .NIGHT_REP_SD))
  if (identical(x, "off")) return(NULL)
  v <- suppressWarnings(as.numeric(strsplit(as.character(x), ",", fixed = TRUE)[[1]]))
  if (length(v) != 2L || any(!is.finite(v)) || any(v < 0))
    stop("NW32! rep_sd must be \"off\" or \"a,b\" with a, b >= 0 (got ", paste(format(x), collapse = ","), ")", call. = FALSE)
  if (all(v == 0)) NULL else list(rep_sd = v)
}

# cfg$class_split (NW23, NW24): NULL or "on" -> two candidates of one minor class run separately from their counted figures (Pete,
# 14 Nov 2026: on for the 28 Nov night; docs/plans/prereg-night-class-split-2026-11-14.md PASSED); "off" -> as before.
# Parameters fitted once per election from earlier ones (night_class_split_params()), kept in the cycle cache.
.night_class_split_cfg <- function(x, election, cache) {
  if (identical(x, "off") || isFALSE(x)) return(NULL)
  if (!(is.null(x) || identical(x, "on") || isTRUE(x)))
    stop("NW23! class_split must be \"on\" or \"off\" (got ", paste(format(x), collapse = ","), ")", call. = FALSE)
  key <- paste0("class_split_", election)
  if (!is.null(cache) && exists(key, envir = cache, inherits = FALSE)) return(get(key, envir = cache))
  # never stops the night: its inputs (output/minor-candidate-oof-resid-v2.csv, the transfers files) are machine-local,
  # so a missing or unreadable one turns the split OFF for the night, says so, and is cached so cycles do not retry
  p <- tryCatch(night_class_split_params(election), error = function(e) {
    message("NW23! night class split OFF for the night, its parameters failed: ", conditionMessage(e)); NULL })
  message(sprintf("NW23  night class split %s: %s", election, if (is.null(p)) "NO parameters, off" else
    sprintf("sd0 %.3f, f %s", p$sd0, paste(names(p$f), sprintf("%.3f", p$f), collapse = " "))))
  if (!is.null(cache)) assign(key, p, envir = cache)
  p
}

# cfg$same_class / flow_pool / tcp_by_type (lane B, docs/plans/prereg-night-lane-b-2026-11-27.md): NULL or "off" ->
# FALSE (unchanged); "on" -> TRUE, and for same_class its parameters, fitted once per election and cached (a failure
# turns it off for the night and says so, NSC3!).
.night_lane_b_cfg <- function(x, what, election = NULL, cache = NULL) {
  if (is.null(x) || identical(x, "off") || isFALSE(x)) return(FALSE)
  if (!(identical(x, "on") || isTRUE(x)))
    stop("NSC3! ", what, " must be \"on\" or \"off\" (got ", paste(format(x), collapse = ","), ")", call. = FALSE)
  if (what != "same_class") return(TRUE)
  key <- paste0("same_class_", election)
  if (!is.null(cache) && exists(key, envir = cache, inherits = FALSE)) return(get(key, envir = cache))
  g <- tryCatch(night_same_class_params(election), error = function(e) {
    message("NSC3! same-class step OFF for the night, its parameters failed: ", conditionMessage(e)); FALSE })
  if (!isFALSE(g)) message(sprintf("NSC3  same-class step %s: g %s", election, paste(names(g), sprintf("%.3f", g), collapse = " ")))
  if (!is.null(cache)) assign(key, g, envir = cache)
  g
}

# cfg$tcp_cand (lane B1c, docs/plans/prereg-night-lane-b-2026-11-27.md): NULL -> ON (.NIGHT_TCP_CAND; Pete approves the
# default in its PR: every replayed night better, though the prereg's clause refused it because two development seats
# carried the pass); "off" turns it off (the night command's --loop=--tcp-cand=off), "on" turns it on.
.NIGHT_TCP_CAND <- TRUE
.night_tcp_cand_cfg <- function(x) {
  if (is.null(x)) return(.NIGHT_TCP_CAND)
  isTRUE(.night_lane_b_cfg(x, "tcp_cand"))
}

#' One election-night cycle
#'
#' @param cfg List: `source`, `archive`, `setup`, `state` (RDS path or already-read list), `ref` (booth CSV path),
#'   `out` (JSON path), optional `base_json`, `gap_k` (5), `sims`, `use_tcp` (TRUE), `allow_stub` (FALSE),
#'   `turnout` (previous-election `council-district-stats-<year>.csv`, for its enrolment; turnout comes from the `ref` Assembly table; without it the cycle falls
#'   back to the over-confident projected one and says so), `allow_unmatched` (NW7 and NW10 off; sample-vs-vic2022 test only), `allow_projected` (accept the over-confident
#'   projected denominator when `turnout` is missing; otherwise NW9 stops the cycle),
#'   `source_type` (`"web"`: `source` holds VEC website snapshot folders, [night_web_latest()]; with it `enrolment`
#'   (CSV `district, enrolment`), optional `places` (CSV `district, booth` of this year's voting centres; default the
#'   reference table's ordinary booths); anything else: the VEC feed),
#'   `cand_ref` (`"copy"` by default on the website source, off on the feed; `"off"`, `"copy"`, `"move"`:
#'   [night_booth_update()]),
#'   `tcp_pair_cal` (`"fitted"` by default: the calibrated night-pair prior, `docs/plans/prereg-night-pair-cal-2026-11-11.md`;
#'   `"off"` for the old 0.2 pair cliff; or `"alpha,beta"`),
#'   `class_split` (`"on"` by default: two candidates of one minor class counted separately, `docs/plans/prereg-night-class-split-2026-11-14.md`;
#'   `"off"`),
#'   `proj_sd` (`"old"` by default, the rehearsal table; `"fitted"`: [booth_projection_sd()]'s fitted curve),
#'   `same_class`, `flow_pool`, `tcp_by_type` (`"off"` by default; `"on"`: lane B switches B1-B3 of
#'   [night_run_update()], `docs/plans/prereg-night-lane-b-2026-11-27.md`), `tcp_cand` (B1c: on by default, `"off"`
#'   turns it off),
#'   `last_stamp` (skip when the newest snapshot has this stamp), `cache` (environment for the state and lookup).
#' @return List: `status` ("ok", "no_new" or "failed"), `stamp`, `timings` (seconds per step), `message`, `summary`.
#' @export
night_cycle <- function(cfg) {
  tm <- list(); t0 <- proc.time()[["elapsed"]]; stamp_t <- function(nm) { t1 <- proc.time()[["elapsed"]]; tm[[nm]] <<- round(t1 - t0, 2); t0 <<- t1 }
  cache <- if (is.null(cfg$cache)) new.env() else cfg$cache
  fail <- function(e, stamp = NA_character_) list(status = "failed", stamp = stamp, timings = tm, message = conditionMessage(e),
                                                   summary = sprintf("FAILED %s: %s", stamp, conditionMessage(e)))
  # source_type "web": the VEC results website (the VEC refused the feed, 11 Nov 2026). `source` then holds snapshot
  # folders written by scripts/fetch_vec_web_snapshot.R (night_web_latest()), already raw on disk, so not re-archived.
  web <- identical(cfg$source_type, "web")
  snap <- if (web) night_web_latest(cfg$source) else night_fetch_snapshot(cfg$source); stamp_t("fetch")
  if (is.na(snap)) return(list(status = "failed", stamp = NA_character_, timings = tm, message = "NW5! no snapshot in source",
                               summary = "FAILED: NW5! no snapshot in source"))
  stamp <- night_snapshot_stamp(snap)
  if (!is.null(cfg$last_stamp) && identical(stamp, cfg$last_stamp)) return(list(status = "no_new", stamp = stamp, timings = tm, message = "", summary = paste("no new snapshot after", stamp)))
  tryCatch({
    feed <- NULL; webp <- NULL
    if (web) {
      arch <- list(path = snap, new = TRUE); stamp_t("archive")
      webp <- night_web_read(snap); stamp_t("parse")
    } else {
      arch <- night_archive_snapshot(snap, cfg$archive); stamp_t("archive")
      feed <- vec_feed_read_lh(arch$path); stamp_t("parse")
      night_check_feed(feed)
    }
    if (identical(night_check_fresh(stamp, cfg$out), "same"))
      return(list(status = "no_new", stamp = stamp, timings = tm, message = "", summary = paste("snapshot", stamp, "is already published")))
    if (!web && !isTRUE(cache$places_done)) {
      pl <- night_polling_places(cfg$setup)
      if (is.null(pl)) {
        if (!isTRUE(cfg$allow_stub)) stop("NW6! no *PollingLocations*.xml set-up file in ", cfg$setup, ": unreported booths cannot be known, so counted share would read 100%", call. = FALSE)
        message("NW6  NO POLLING LOCATIONS FILE (stub allowed): unreported booths are unknown and counted share is overstated")
        pl <- NULL
      }
      cache$places <- pl; cache$places_done <- TRUE
    }
    if (!web && is.null(cache$lookup)) {
      lk <- night_party_lookup(cfg$setup)
      if (is.null(lk)) {
        if (!isTRUE(cfg$allow_stub)) stop("NW3! no *Candidates*.xml set-up file in ", cfg$setup, " (party names unknown); pass allow_stub only to exercise the pipeline", call. = FALSE)
        message("NW3  USING THE STUB AFFILIATION LOOKUP: every party is UNMAPPED; the update below is NOT meaningful")
        lk <- night_affiliation_stub(feed$candidates$affiliation_id)
      }
      cache$lookup <- lk
    }
    if (is.null(cache$st)) cache$st <- if (is.character(cfg$state)) readRDS(cfg$state) else cfg$state
    if (is.null(cache$ref)) cache$ref <- if (is.character(cfg$ref)) data.table::fread(cfg$ref, showProgress = FALSE) else cfg$ref
    if (is.null(cache$base) && !is.null(cfg$base_json)) cache$base <- jsonlite::fromJSON(cfg$base_json, simplifyVector = FALSE)
    stamp_t("load")
    # every commission district name into the model's seat names (.night_seat_names: "South-West Coast")
    seats <- rownames(cache$st$shares)
    # ... and the reference table's, once: booths-vic2026-ref.csv writes "South West Coast" (booths-vic2018.csv even
    # "Albertpark"), and match_booth_units() joins declaration votes on the exact district name, so that seat's early,
    # postal and absent votes had no reference and its turnout fell to the state rate (11 Nov 2026).
    if (!isTRUE(cache$ref_named) && "district" %in% names(cache$ref)) { cache$ref <- data.table::as.data.table(cache$ref); cache$ref$district <- .night_seat_names(cache$ref$district, seats)
      bad <- setdiff(unique(cache$ref$district), seats)
      if (length(bad)) message("NW22  reference-table districts matching no seat (left as they are): ", paste(utils::head(bad, 8), collapse = ", "))
      cache$ref_named <- TRUE }
    if (web) { webp$fp$district <- .night_seat_names(webp$fp$district, seats)
      if (!is.null(webp$tcp)) webp$tcp$district <- .night_seat_names(webp$tcp$district, seats)
    } else { feed$contests$district <- .night_seat_names(feed$contests$district, seats)
      if (!is.null(cache$places) && !isTRUE(cache$places_named)) { cache$places$district <- .night_seat_names(cache$places$district, seats); cache$places_named <- TRUE } }
    if (web) {
      # Voting centres not yet on the page need a placeholder so they are projected: the reference table's ordinary
      # booths (last election's centres, on this year's districts), unless a 2026 list is given (cfg$places, district, booth).
      if (is.null(cache$web_places)) {
        cache$web_places <- if (!is.null(cfg$places)) data.table::fread(cfg$places, showProgress = FALSE)[, c("district", "booth")] else {
          message("NW21  no --places list: unreported voting centres are taken from the reference table's ordinary booths")
          unique(cache$ref[cache$ref$booth_type == "ordinary", c("district", "booth")]) }
        cache$web_places$district <- .night_seat_names(cache$web_places$district, seats)
        # a district with no listed centre would read 100% counted the moment its first centre reports (as NW10 on the feed)
        miss <- setdiff(seats, cache$web_places$district)
        if (length(miss) && !isTRUE(cfg$allow_unmatched)) stop(sprintf("NW10! %d seat(s) have no voting centre in the places list (%s)", length(miss), paste(utils::head(miss, 8), collapse = ", ")), call. = FALSE)
      }
      # NIGHT_INCLUDE_LATE=1 (6 Dec 2026): keep the absent, provisional and marked-as-voted votes. Off (the election-night
      # setting) the count a week on was missing every absent vote already counted (about 97,000 formal votes statewide;
      # Prahran 1,900 at 53.7% Greens). Use with NIGHT_EXPECTED_BASIS=final, whose expected total holds every vote type.
      inc_late <- identical(Sys.getenv("NIGHT_INCLUDE_LATE"), "1")
      if (inc_late && !identical(Sys.getenv("NIGHT_EXPECTED_BASIS"), "final")) message("NIL1! NIGHT_INCLUDE_LATE=1 without NIGHT_EXPECTED_BASIS=final: absent votes are counted against an expected total that leaves them out, so the counted share reads too high")
      conv <- vec_web_booth_table(webp$fp, webp$tcp, places = cache$web_places, include_late = inc_late)
    } else conv <- night_booth_table(feed, cache$lookup, cache$places, include_late = identical(Sys.getenv("NIGHT_INCLUDE_LATE"), "1"))
    stamp_t("convert")
    night_check_coverage(rownames(cache$st$shares), conv$live$district, cfg$allow_unmatched)
    if (!web && !is.null(cache$places)) night_check_places(rownames(cache$st$shares), cache$places, cfg$allow_unmatched)
    if (length(conv$unmapped)) message("NW3  affiliation ids with no name: ", paste(conv$unmapped, collapse = ", "))
    expected <- NULL; denom <- "projected"
    if (!is.null(cfg$turnout)) {
      if (is.null(cache$turnout)) cache$turnout <- data.table::fread(cfg$turnout, showProgress = FALSE)
      enr <- if (web) {   # the website pages carry no enrolment: from cfg$enrolment (district, enrolment), e.g. the VEC candidate file
        if (is.null(cfg$enrolment)) stop("NW9! source_type web needs cfg$enrolment (district, enrolment) for the expected-votes denominator", call. = FALSE)
        if (is.null(cache$enrolment)) { e <- unique(data.table::fread(cfg$enrolment, showProgress = FALSE)[, c("district", "enrolment")])
          e[, district := .night_seat_names(district, seats)]
          if (anyDuplicated(e$district)) stop("NW9! ", cfg$enrolment, " gives a district two enrolments", call. = FALSE)
          # the VEC website candidate list has an enrolment column that is EMPTY for every district (dress rehearsal,
          # 11 Nov 2026): every seat then fell back to the over-stating projected denominator. Use
          # external/reference/vec/2026/enrolment/enrolment-2026.csv (scripts/build_vec_enrolment_2026.R).
          if (!any(is.finite(e$enrolment) & e$enrolment > 0)) stop("NW9! ", cfg$enrolment, " has no usable enrolment figures (all empty or zero)", call. = FALSE)
          miss <- setdiff(seats, e$district[is.finite(e$enrolment) & e$enrolment > 0])
          if (length(miss) && !isTRUE(cfg$allow_unmatched)) stop(sprintf("NW9! %d seat(s) have no enrolment in %s (%s)", length(miss), cfg$enrolment, paste(utils::head(miss, 8), collapse = ", ")), call. = FALSE)
          cache$enrolment <- stats::setNames(e$enrolment, e$district) }
        cache$enrolment
      } else stats::setNames(feed$contests$enrolment, sub(" District$", "", feed$contests$district))
      # ELECTION NIGHT 29 Nov 2026, 2:20am (Pete): NIGHT_EXPECTED_BASIS=final makes the counted share votes counted over
      # the seat's expected FINAL vote (enrolment x last election's full turnout), not over what was counted on the night
      # last time. On the night basis 56 seats read 100% counted at 2am with absent, provisional and most postal votes
      # still out (and booths: Clarinda had 3 unreported), so their uncertainty sat at its floor. Unset: unchanged.
      nb <- if (identical(Sys.getenv("NIGHT_EXPECTED_BASIS"), "final")) "final" else "night"
      expected <- night_expected_votes(enr, night_turnout_table(cache$turnout, cache$ref), nb); denom <- "expected"
    } else if (!isTRUE(cfg$allow_projected)) {
      stop("NW9! no turnout file: the live counted share would fall back to previous-election booth sizes, which over-states it (vic2022 check: 56.5% vs 33.8%). Pass --turnout, or --allow-projected=1 to accept that", call. = FALSE)
    } else message("NW9  --allow-projected: counted share projected from previous-election booth sizes, which over-states it")
    # Upper-house booth lean for parties new to a seat (One Nation in 2026): read once. Without --council-lean the
    # update is exactly as before, and it says so once.
    if (is.null(cache$lean) && !is.null(cfg$council_lean) && is.null(cache$lean_failed)) {
      # An optional improvement must not take the night down: a missing or damaged file is reported (NW15!) once and
      # the cycle runs without it, exactly as before the lean existed.
      cache$lean <- tryCatch(night_council_lean(data.table::fread(cfg$council_lean, showProgress = FALSE)), error = function(e) {
        message("NW15! --council-lean could not be read (", conditionMessage(e), "): running WITHOUT the booth lean"); NULL })
      if (is.null(cache$lean)) cache$lean_failed <- TRUE else
        message(sprintf("NW15  upper-house booth lean loaded from %s: %d units, classes %s", basename(cfg$council_lean),
                        data.table::uniqueN(paste(cache$lean$district, cache$lean$unit)), paste(sort(unique(cache$lean$cls)), collapse = " ")))
    } else if (is.null(cfg$council_lean) && is.null(cache$lean_warned)) {
      message("NW15! no --council-lean: a party new to a seat (One Nation) takes its counted share unadjusted for booth lean")
      cache$lean_warned <- TRUE
    }
    # A partly reported early unit: OFF unless --early-partial=1. Tested 2026-10-30 on an approximated vic2022 replay
    # (scripts/test_early_partial_replay.R): projecting the remainder made the night share WORSE (RMSE 0.95 -> 1.15),
    # because the early swing is measured on whichever centre reported first and the remainder inherits that skew.
    # Kept for a re-test on the VEC's 25 Nov trial, where 2026 centre names allow a per-centre lean correction.
    ef <- if (isTRUE(cfg$early_partial) && identical(denom, "expected")) night_early_frac(conv$live, expected, cache$ref) else NULL
    if (length(ef) && any(ef < 1))
      message(sprintf("NW16  early vote part-counted in %d seat(s); remainder projected (median %.0f%% of early counted)", sum(ef < 1), 100 * stats::median(ef[ef < 1])))
    res <- night_run_update(cache$st, conv, cache$ref, gap_k = if (is.null(cfg$gap_k)) 5 else cfg$gap_k, total = denom, expected = expected,
                            sims = cfg$sims, use_tcp = !isFALSE(cfg$use_tcp), lean = cache$lean, early_frac = ef,
                            surge_fade = !isFALSE(cfg$surge_fade), tcp_center = if (is.null(cfg$tcp_center)) "median" else cfg$tcp_center,
                            tcp_flow_floor = if (is.null(cfg$tcp_flow_floor)) 0.01 else cfg$tcp_flow_floor,
                            tcp_own_fp = isTRUE(cfg$tcp_own_fp), tcp_pair_cal = .night_pair_cal_cfg(cfg$tcp_pair_cal),
                            cand_ref = .night_cand_ref_cfg(cfg$cand_ref, web),
                            class_split = .night_class_split_cfg(cfg$class_split, cache$st$pair, cache),
                            proj_sd = .night_proj_sd_cfg(cfg$proj_sd),
                            # lane D (docs/plans/prereg-night-lane-d-2026-11-28.md): D1 cfg$type_sd OFF unless set (refused);
                            # D2 cfg$proj_tails "t" by default (full 20k replay PASSED 28 Nov 3:40am, 1.04 SE, every night better;
                            # Pete's overnight rule), "normal" turns it off (--loop=--proj-tails=normal).
                            lane_a = c(.night_rep_sd_cfg(cfg$rep_sd), night_lane_a_args(type_sd = cfg$type_sd,
                                       proj_tails = if (is.null(cfg$proj_tails)) .NIGHT_PROJ_TAILS else cfg$proj_tails,
                                       # lane F (docs/plans/prereg-night-booth-guess-2026-11-28.md): per-booth best guess, OFF unless --booth-knn=h,k,size_w,types
                                       booth_knn = if (is.null(cfg$booth_knn)) .NIGHT_BOOTH_KNN else cfg$booth_knn)),
                            # lane B (docs/plans/prereg-night-lane-b-2026-11-27.md): B1, B2, B3 OFF unless set (refused);
                            # B1c cfg$tcp_cand ON by default (.NIGHT_TCP_CAND), "off" turns it off (--loop=--tcp-cand=off).
                            same_class = .night_lane_b_cfg(cfg$same_class, "same_class", cache$st$pair, cache),
                            flow_pool = isTRUE(.night_lane_b_cfg(cfg$flow_pool, "flow_pool")),
                            # seats grouped by region for the cross-seat flow pooling (NIGHT_FLOW_GROUP=0 turns it off)
                            flow_group = .night_flow_group(cache),
                            tcp_by_type = isTRUE(.night_lane_b_cfg(cfg$tcp_by_type, "tcp_by_type")),
                            tcp_cand = .night_tcp_cand_cfg(cfg$tcp_cand),
                            # flow shift (R/night_flow_shift.R), OFF unless cfg$flow_shift is "on" or NIGHT_FLOW_SHIFT=1 (an
                            # environment switch, so a replay can turn it on without editing the running loop script)
                            flow_shift = identical(cfg$flow_shift, "on") || Sys.getenv("NIGHT_FLOW_SHIFT") %in% c("1", "pulls", "pulls2"),
                            flow_shift_prior = .night_flow_shift_prior_cfg(cache),
                            flow_shift_mode = if (Sys.getenv("NIGHT_FLOW_SHIFT") %in% c("pulls", "pulls2")) Sys.getenv("NIGHT_FLOW_SHIFT") else "pair",
                            # lane E (docs/plans/prereg-night-booth-history-2026-12-01.md): booth history, OFF unless NIGHT_BOOTH_HISTORY=1
                            booth_hist = .night_booth_hist_cfg(cache)); stamp_t("update_simulate")
    # names a reader knows for each class in each seat (R/night_labels.R), for the page; display only
    res$class_labels <- tryCatch(night_class_labels(conv$live, split = res$class_split), error = function(e) { message("NW25! class labels skipped: ", conditionMessage(e)); NULL })
    if (!is.null(res$class_split)) message(sprintf("NW24  night class split: %d seat(s) counting 2+ candidates of one class separately", nrow(res$class_split)))
    res$denominator <- denom; res$n_placeholder <- conv$n_placeholder_booths; res$n_unlisted <- conv$n_unlisted_booths
    if (length(res$nu$fallback_projected)) message("NW12  ", length(res$nu$fallback_projected), " seat(s) fell back to the projected denominator (no usable expected votes): ", paste(res$nu$fallback_projected, collapse = ", "))
    bk <- night_booth_results_safe(conv, cache$ref)
    doc <- night_build_json(cache$st, res, list(file = basename(snap), stamp = stamp, archived = arch$new), base = cache$base, booths = bk,
                            swing = night_seat_swing_safe(bk, cache$ref))
    night_publish_json(doc, cfg$out, min_seats = nrow(cache$st$shares)); stamp_t("publish")
    sm <- sprintf("OK %s | seats with feed data %d of %d, updated %d, 2CP %d | mean counted %.1f%% | chamber ALP %.1f LNP %.1f | %s",
                  stamp, length(res$matched), nrow(cache$st$shares), res$n_updated, res$n_tcp, 100 * mean(res$nu$counted),
                  doc$chamber$parties$ALP$expected, if (is.null(doc$chamber$parties$LNP)) NA_real_ else doc$chamber$parties$LNP$expected,
                  paste(sprintf("%s %.1fs", names(tm), unlist(tm)), collapse = ", "))
    list(status = "ok", stamp = stamp, timings = tm, message = "", summary = sm, doc = doc, res = res)
  }, error = function(e) fail(e, stamp))
}

# Lane E booth history (docs/plans/prereg-night-booth-history-2026-12-01.md), built once per night into each reference
# booth's and vote-type block's expected deviation (night_booth_history()) and kept in the cycle cache; NULL = the update
# exactly as before. A file that cannot be read, or a mistyped switch, is reported (NBH2!) and the night runs without it.
#
# Two parts, switched separately (Pete, 1 Dec 2026, 12:05pm):
#   H3, the vote-type blocks' gap reversion: NIGHT_BOOTH_HISTORY_TYPES unset -> ON by default, but ONLY for an election
#     after .NIGHT_H3_FROM (28 Nov 2026), so the Victorian 2026 count running now is unchanged; "1" forces it on, "0" off.
#   H1, polling-booth history: NIGHT_BOOTH_HISTORY unset or "0" -> off; "1" on at full weight; "shrunk" on at the weight
#     the replayed nights have earned (.NIGHT_BOOTH_SHRINK, amendment 2).
# The history tables are found BY ELECTION (.night_history_files(): the two elections before the reference one, from
# external/reference/night-history/, built by scripts/night_booth_history_prep.R); NIGHT_BOOTH_HISTORY_FILES (comma-separated
# paths, newest first) overrides. No tables -> NBH4! once, and the night runs without the history, exactly as before.
.NIGHT_H3_FROM <- as.Date("2026-11-28")
.night_booth_hist_cfg <- function(cache) {
  if (!is.null(cache$booth_hist) || isTRUE(cache$booth_hist_failed)) return(cache$booth_hist)
  v1 <- Sys.getenv("NIGHT_BOOTH_HISTORY", "0"); v3 <- Sys.getenv("NIGHT_BOOTH_HISTORY_TYPES", "")
  bad <- c(if (!v1 %in% c("", "0", "1", "shrunk")) paste0("NIGHT_BOOTH_HISTORY='", v1, "'"), if (!v3 %in% c("", "0", "1")) paste0("NIGHT_BOOTH_HISTORY_TYPES='", v3, "'"))
  if (length(bad)) {   # a mistyped value must not take the night down: say so once, run without it
    message("NBH2! ", paste(bad, collapse = ", "), " must be 0 or 1 (or shrunk for NIGHT_BOOTH_HISTORY): running WITHOUT the booth history")
    cache$booth_hist_failed <- TRUE; return(NULL) }
  election <- if (!is.null(cache$st$pair)) as.character(cache$st$pair)[1] else NA_character_
  h1 <- v1 %in% c("1", "shrunk")   # "shrunk" (H1s, amendment 2): the booth slopes times .NIGHT_BOOTH_SHRINK
  h3 <- if (identical(v3, "1")) TRUE else if (identical(v3, "0")) FALSE else .night_h3_default(election)
  if (!h1 && !h3) return(NULL)   # silent, and decided again each cycle: today's behaviour
  fe <- Sys.getenv("NIGHT_BOOTH_HISTORY_FILES")
  fl <- if (nzchar(fe)) trimws(strsplit(fe, ",", fixed = TRUE)[[1]]) else .night_history_files(election)
  if (!length(fl) || !all(nzchar(fl)) || !all(file.exists(fl))) {
    message(sprintf("NBH4! no booth history tables for %s (%s): running WITHOUT the %s", if (is.na(election)) "this election" else election,
                    if (nzchar(fe)) paste0("NIGHT_BOOTH_HISTORY_FILES='", fe, "'") else paste0("looked in ", .night_history_dir(), "; build with scripts/night_booth_history_prep.R"),
                    paste(c(if (h3) "vote-type history", if (h1) "booth history"), collapse = " and ")))
    cache$booth_hist_failed <- TRUE; return(NULL) }
  bh <- tryCatch({
    # H1 off: the polling-booth slopes are zeroed (the booths' h is 0, so only the vote-type blocks move).
    # NIGHT_BOOTH_HISTORY_BOOTHS=0 zeroes them even with H1 on (kept for the replays' H3-only arm).
    rb <- .NIGHT_BOOTH_RHO
    if (!h1 || identical(Sys.getenv("NIGHT_BOOTH_HISTORY_BOOTHS", "1"), "0")) rb[, c("lag1", "l2_e1", "l2_e2")] <- 0
    if (identical(v1, "shrunk")) rb[, c("lag1", "l2_e1", "l2_e2")] <- rb[, c("lag1", "l2_e1", "l2_e2")] * .NIGHT_BOOTH_SHRINK
    # readLines() decompresses .gz itself; fread() on a .gz path needs R.utils, which the package does not declare (review)
    night_booth_history(cache$ref, lapply(fl, function(p) data.table::fread(text = readLines(p, encoding = "UTF-8"), showProgress = FALSE)), rho = rb,
                        rho_type = if (h3) .NIGHT_BOOTH_RHO_TYPE else NULL)
  }, error = function(e) { message("NBH2! booth history could not be built (", conditionMessage(e), "): running WITHOUT it"); NULL })
  if (is.null(bh)) { cache$booth_hist_failed <- TRUE; return(NULL) }
  cv <- attr(bh, "coverage")
  message(sprintf("NBH3  booth history for %s from %s: vote-type history %s, booth history %s; %d reference booths, %.0f%% of the reference ordinary vote with one earlier swing%s",
                  election, paste(basename(fl), collapse = ", "), if (h3) "ON" else "off", if (h1) "ON" else "off",
                  data.table::uniqueN(paste(bh$district, bh$unit)), 100 * cv[["one"]],
                  if ("type_blocks" %in% names(cv)) sprintf(", %d vote-type blocks", as.integer(cv[["type_blocks"]])) else ""))
  cache$booth_hist <- bh
  bh
}

# H3 is on by default only for an election after .NIGHT_H3_FROM: its polling day if election_dates() knows it, else the
# year in its label (a label we have no date for is a future election). vic2026 and anything earlier: off.
.night_h3_default <- function(election) {
  if (is.na(election) || !nzchar(election)) return(FALSE)
  d <- tryCatch(as.Date(unname(election_dates(election))), error = function(e) NA)
  if (length(d) == 1L && !is.na(d)) return(d > .NIGHT_H3_FROM)
  yr <- suppressWarnings(as.integer(sub("^[a-z]+", "", election)))
  !is.na(yr) && yr > as.integer(format(.NIGHT_H3_FROM, "%Y"))
}

.night_history_dir <- function() Sys.getenv("NIGHT_HISTORY_DIR", file.path(getOption("auspol.root", "."), "external", "reference", "night-history"))

# The history tables for `election`: the same jurisdiction's elections held before it, newest first, found in the
# history directory, BEFORE the reference election (the jurisdiction's newest election before this one, by election_dates()
# or the tables: vic2026 for vic2030, nsw2023 for nsw2027), newest first, at most two. Empty when there are none.
.night_history_files <- function(election, dir = .night_history_dir()) {
  if (is.na(election) || !dir.exists(dir)) return(character(0))
  jur <- sub("[0-9]{4}$", "", election); yr <- suppressWarnings(as.integer(sub("^[a-z]+", "", election)))
  f <- list.files(dir, pattern = paste0("^", jur, "[0-9]{4}[.]csv([.]gz)?$"), full.names = TRUE)
  if (!length(f) || is.na(yr)) return(character(0))
  fy <- as.integer(sub("^[a-z]+([0-9]{4}).*$", "\\1", basename(f)))
  # the reference election = the jurisdiction's newest election before this one, from the known polling days or the tables
  known <- tryCatch(names(election_dates()), error = function(e) character(0))
  ky <- suppressWarnings(as.integer(sub("^[a-z]+", "", known[grepl(paste0("^", jur, "[0-9]{4}$"), known)])))
  ref_yr <- max(c(ky[!is.na(ky) & ky < yr], fy[fy < yr]), -Inf)
  keep <- fy < ref_yr
  f <- f[keep][order(-fy[keep])]
  if (!length(f)) return(character(0))
  f[seq_len(min(2L, length(f)))]
}

#' Seat -> region for the cross-seat flow pooling ([night_flow_pool()] `group`), from the base forecast; NULL when
#' NIGHT_FLOW_GROUP=0 or the base has no regions.
#' @keywords internal
.night_flow_group <- function(cache) {
  if (identical(Sys.getenv("NIGHT_FLOW_GROUP"), "0")) return(NULL)
  if (!is.null(cache$flow_group)) return(cache$flow_group)
  g <- if (!is.null(cache$base$seats)) stats::setNames(vapply(cache$base$seats, function(z) if (is.null(z$region)) NA_character_ else as.character(z$region), ""),
                                                       vapply(cache$base$seats, function(z) as.character(z$seat), "")) else NULL
  gf <- Sys.getenv("NIGHT_FLOW_GROUP_FILE")   # a CSV with district and region (the upper-house region: tested best, 30 Nov)
  if ((is.null(g) || all(is.na(g))) && nzchar(gf) && file.exists(gf)) {
    rg <- tryCatch(unique(data.table::fread(gf, select = c("district", "region"))), error = function(e) { message("NFG2! ", gf, " not read: ", conditionMessage(e)); NULL })
    if (!is.null(rg)) g <- stats::setNames(rg$region, rg$district)
  }
  if (is.null(g) || all(is.na(g))) {   # no base forecast and no file: the seat files' own (14 local) region labels
    lab <- tryCatch(seat_region_labels("vic", 2026), error = function(e) NULL)
    seats <- if (!is.null(cache$st$shares)) rownames(cache$st$shares) else character()
    if (!is.null(lab) && nrow(lab) && length(seats)) g <- stats::setNames(lab$seat_region[match(.seat_key(seats), lab$skey)], seats)
  }
  g <- if (is.null(g) || all(is.na(g))) NULL else g
  message(sprintf("NFG1 cross-seat flow pooling by region: %s", if (is.null(g)) "no regions found, pair only" else sprintf("%d seats in %d regions", sum(!is.na(g)), length(unique(stats::na.omit(g))))))
  cache$flow_group <- g
  g
}

#' Carried pre-election pair flow shift prior for [night_flow_shift_est()]
#'
#' Computed once per night from [flow_carry_shifts()] for `cache$st$pair` and
#' cached on `cache$flow_shift_prior`. Returns `list()` if unavailable or if
#' `NIGHT_FLOW_SHIFT_CARRY=0`.
#' @keywords internal
.night_flow_shift_prior_cfg <- function(cache) {
  if (identical(Sys.getenv("NIGHT_FLOW_SHIFT_CARRY"), "0")) return(list())
  if (!is.null(cache$flow_shift_prior)) return(cache$flow_shift_prior)
  pair <- if (!is.null(cache$st$pair)) cache$st$pair else NULL
  if (is.null(pair) || !nzchar(pair)) { cache$flow_shift_prior <- list(); return(list()) }
  est <- tryCatch(flow_carry_shifts(pair), error = function(e) {
    message("NFS8! carried flow shift prior unavailable for ", pair, ": ", conditionMessage(e))
    NULL
  })
  pr <- list()
  if (!is.null(est) && nrow(est)) {
    for (i in seq_len(nrow(est))) {
      p_key <- est$pair[i]
      mu <- est$shift[i]
      sc <- if ("se" %in% names(est) && is.finite(est$se[i]) && est$se[i] > 0) est$se[i] else 0.35
      if (is.finite(mu)) pr[[p_key]] <- list(centre = mu, scale = sc)
    }
    if (length(pr)) message(sprintf("NFS0  carried flow shift prior for %s: %s", pair,
                                    paste(sprintf("%s %+.2f (sd %.2f)", names(pr), vapply(pr, `[[`, 0, "centre"), vapply(pr, `[[`, 0, "scale")), collapse = "; ")))
  }
  cache$flow_shift_prior <- pr
  pr
}
