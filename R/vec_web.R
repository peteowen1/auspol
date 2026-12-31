# VEC RESULTS WEBSITE -> the night model's booth table.
#
# The VEC refused the results feed (11 Nov 2026: "monitor the VEC website on election night"), so the night runner can
# read each district's two "results by voting centre" pages instead: first preferences and the two-candidate count.
# vec_web_parse() reads one page (the 2026 layout, and the 2022 one so the path can be checked against the 2022 feed);
# vec_web_booth_table() turns a set of parsed pages into exactly the list night_booth_table() makes from the feed.
# Check codes VWB1-VWB5 and VWB7 (VWB6 is scripts/vec_web_booths.R's summary line).

.vw_cells <- function(r) {
  cc <- regmatches(r, gregexpr("(?s)<t[hd][^>]*>.*?</t[hd]>", r, perl = TRUE))[[1]]
  lapply(cc, function(x) {
    parts <- strsplit(gsub("(?s)<[^>]+>", "\u0001", x, perl = TRUE), "\u0001", fixed = TRUE)[[1]]
    parts <- trimws(gsub("\\s+", " ", gsub("&#39;|&rsquo;", "'", gsub("&amp;", "&", gsub("&nbsp;", " ", .vw_entities(parts))))))
    parts[nzchar(parts)]
  })
}
# Numeric character references to the characters they stand for ("DOLEJ&#352;&#205;" -> the real letters; 29 Nov 2026,
# three candidate names reached the site with the entity in them). &#39; is left for the caller's own rule.
.vw_entities <- function(x) {
  hit <- grepl("&#[xX]?[0-9a-fA-F]+;", x)
  if (!any(hit)) return(x)
  x[hit] <- vapply(x[hit], function(s) {
    m <- gregexpr("&#[xX]?[0-9a-fA-F]+;", s)[[1]]; ent <- regmatches(s, list(m))[[1]]
    rep <- vapply(ent, function(e) {
      body <- substr(e, 3L, nchar(e) - 1L)
      code <- if (grepl("^[xX]", body)) strtoi(substring(body, 2L), 16L) else suppressWarnings(as.integer(body))
      if (is.na(code) || code == 39L || code < 32L || code > 0x10FFFFL || (code >= 0xD800L && code <= 0xDFFFL)) e else intToUtf8(code)
    }, "")
    regmatches(s, list(m)) <- list(rep); s
  }, "", USE.NAMES = FALSE)
  x
}
.vw_num <- function(x) suppressWarnings(as.integer(gsub(",", "", x)))
.vw_decl <- c("absent votes" = "absent", "postal votes" = "postal", "provisional votes" = "provisional",
              "marked as voted votes" = "marked_as_voted", "early votes" = "early", "early votes total" = "early")

#' Parse one VEC "results by voting centre" page
#'
#' @param path Saved HTML of a district's first-preference or two-candidate "results by voting centre" page.
#' @param district District name (no " District").
#' @return `district, booth, booth_type, candidate, party, votes`: one row per candidate per voting centre
#'   (`booth_type` "ordinary"; "early" for an early voting centre row) and per declaration type (`booth` `NA`). A page
#'   with nothing counted yet (no rows, a total of nothing or none) gives one zero-vote row per candidate with
#'   `booth_type` "none", which [vec_web_booth_table()] uses for the candidates only. Stops (VWB1) on a truncated page or an unknown layout,
#'   and (VWB2) when the parsed rows do not sum to the page's own total.
#' @export
vec_web_parse <- function(path, district) {
  h <- paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  if (!grepl("</html>", h, fixed = TRUE)) stop("VWB1! ", district, " ", basename(path), ": page truncated (no closing tag)", call. = FALSE)
  tbls <- regmatches(h, gregexpr("(?s)<table.*?</table>", h, perl = TRUE))[[1]]
  # 2022 layout: a cell that is exactly "Voting Centres" (2026 two-candidate pages carry "Early voting centres")
  vc22 <- tbls[grepl("(?i)>\\s*Voting Centres\\s*<", tbls, perl = TRUE)]
  layout <- if (length(vc22)) "2022" else if (length(tbls) == 1L) "2026" else "unknown"
  if (layout == "unknown") stop("VWB1! ", district, " ", basename(path), ": unknown page layout (", length(tbls), " tables)", call. = FALSE)
  tbl <- if (layout == "2022") vc22[1] else tbls
  cells <- lapply(regmatches(tbl, gregexpr("(?s)<tr.*?</tr>", tbl, perl = TRUE))[[1]], .vw_cells)
  first <- function(cl) if (length(cl) && length(cl[[1]])) cl[[1]][1] else ""
  if (layout == "2026") {
    hdr <- cells[[1]]
    # VEC PAGE BUG, election night 28 Nov 2026: a hyphenated surname is split at the hyphen on the first-preference page,
    # "MATTHEWS" in the name slot and "WARD, Kathleen" where the party goes, so the column had no comma and was DROPPED
    # (the sitting Labor member for Broadmeadows vanished). Such a column is kept, the name rejoined, and its party marked
    # "__SPLIT__" for night_web_read() to fill from the VEC candidate list.
    is_split <- function(p) length(p) >= 2 && !grepl(",", p[1], fixed = TRUE) &&
      grepl("^\\p{L}[\\p{L}' ]*$", trimws(p[1]), perl = TRUE) &&
      grepl("^\\p{L}[\\p{L}' ]+, ", trimws(p[2]), perl = TRUE)
    # The same bug on a hyphenated GIVEN name (30 Nov 2026, Oakleigh: "HSIEH, Hsiang" over "Han" for HSIEH, Hsiang-Han,
    # the Greens, whose 20% was read as a party called "Han" and filed as Other). "Han" looks like a one-word party, so
    # the cell is rejoined only when the rejoined name is a real candidate for this district on the VEC candidate list.
    gsplit <- function(p) length(p) >= 2 && grepl(",", p[1]) && .vw_is_candidate(district, paste0(trimws(p[1]), "-", trimws(p[2])))
    cc <- which(vapply(hdr, function(p) length(p) >= 1 && (grepl(",", p[1]) || is_split(p)), logical(1)))
    cands <- vapply(hdr[cc], function(p) if (is_split(p) || gsplit(p)) paste0(trimws(p[1]), "-", trimws(p[2])) else p[1], "")
    parties <- vapply(hdr[cc], function(p) if (is_split(p) || gsplit(p)) "__SPLIT__" else if (length(p) >= 2) p[2] else "", "")
    body <- cells[-1]
    # the 2023 variant (Narracan supplementary) puts the parties in a second header row with an empty first cell
    r2 <- if (length(cells) >= 2) cells[[2]] else list()   # a header-only page (nothing counted yet)
    if (!any(nzchar(parties)) && length(r2) >= max(cc) && !length(r2[[1]])) {
      parties <- vapply(r2[cc], function(p) if (length(p)) p[1] else "", ""); body <- cells[-(1:2)]
    }
  } else {
    if (length(cells) < 2) stop("VWB1! ", district, " ", basename(path), ": the 2022 layout needs a candidate row and a party row", call. = FALSE)
    nm <- vapply(cells[[1]], function(p) if (length(p)) p[1] else "", ""); pt <- vapply(cells[[2]], function(p) if (length(p)) p[1] else "", "")
    cc <- which(nzchar(nm)); cc <- cc[cc > 1]; cands <- nm[cc]; parties <- pt[cc]
    body <- cells[-(1:2)]
  }
  if (!length(cc)) stop("VWB1! ", district, " ", basename(path), ": no candidate columns", call. = FALSE)
  val <- function(cl) vapply(cc, function(j) if (j <= length(cl) && length(cl[[j]])) .vw_num(cl[[j]][1]) else NA_integer_, 1L)
  rec <- function(cl, booth, type) data.table::data.table(booth = booth, booth_type = type, candidate = cands, party = parties, votes = val(cl))
  section <- if (layout == "2022") "ordinary" else NA_character_; out <- list(); tot <- NULL; have_early <- FALSE; have_decl <- FALSE
  for (cl in body) {
    l <- tolower(first(cl))
    if (!nzchar(l) || grepl("^percentage|^all votes", l)) next
    if (grepl("^total first preference|^total two|^total 2cp|^total$", l)) { tot <- val(cl); next }
    # a section heading carries no numbers ("Early votes" is a heading on 2026 pages but a data row on 2022 ones)
    if (grepl("^(ordinary votes|early votes|early voting centres|declaration votes)$", l) && all(is.na(val(cl)))) { section <- sub(" .*$", "", l); next }
    if (l == "ordinary votes total") next
    if (l == "declaration votes total") {
      if (!have_decl) {   # no breakdown by type on the page (2023 variant): one unit, counted as postal (the night base type)
        message("VWB3  ", district, " ", basename(path), ": declaration votes given only as a total; counted as one postal unit")
        out[[length(out) + 1]] <- rec(cl, NA_character_, "postal")
      }
      next
    }
    if (l == "early votes total") { if (!have_early) out[[length(out) + 1]] <- rec(cl, NA_character_, "early"); next }
    if (l %in% names(.vw_decl)) { out[[length(out) + 1]] <- rec(cl, NA_character_, .vw_decl[[l]]); if (.vw_decl[[l]] != "early") have_decl <- TRUE; next }
    if (identical(section, "ordinary")) out[[length(out) + 1]] <- rec(cl, first(cl), "ordinary")
    else if (identical(section, "early")) { out[[length(out) + 1]] <- rec(cl, first(cl), "early"); have_early <- TRUE }
    else message("VWB3  ", district, " ", basename(path), ": row '", first(cl), "' outside a known section, skipped")
  }
  if (!length(out)) {
    if (!is.null(tot) && any(tot > 0, na.rm = TRUE)) stop("VWB2! ", district, " ", basename(path), ": no rows but the page total is ", paste(tot, collapse = ","), call. = FALSE)
    # nothing counted yet: one zero-vote "none" row per candidate, so the district keeps its candidates and gets its
    # placeholders in vec_web_booth_table() (zero rows stopped the whole state's cycle on NW7, ITG review 11 Nov 2026)
    return(data.table::data.table(district = district, booth = NA_character_, booth_type = "none", candidate = cands, party = parties, votes = 0L))
  }
  if (is.null(tot)) stop("VWB2! ", district, " ", basename(path), ": no total row", call. = FALSE)
  d <- data.table::rbindlist(out); d[, district := district]
  sums <- vapply(cands, function(c0) sum(d$votes[d$candidate == c0], na.rm = TRUE), numeric(1))
  if (!isTRUE(all(sums == tot, na.rm = TRUE)) || (anyNA(tot) && any(sums > 0)))
    stop("VWB2! ", district, " ", basename(path), ": parsed totals ", paste(sums, collapse = ","), " vs page ", paste(tot, collapse = ","), call. = FALSE)
  d[, list(district, booth, booth_type, candidate, party, votes)]
}

#' Night booth table from parsed VEC website pages
#'
#' The website counterpart of [night_booth_table()]: same return value, from [vec_web_parse()] output instead of the feed.
#' @param fp,tcp First-preference and two-candidate rows from [vec_web_parse()] for every district (rbind of pages).
#' @param places Optional `district, booth`: every ordinary voting centre of each district. A centre missing from `fp`
#'   gets a zero-vote placeholder (an unreported unit, so it is projected). `NULL` adds none.
#' @param include_late As in [night_booth_table()]: `FALSE` drops absent, provisional and marked-as-voted rows.
#' @return List: `live` (`district, booth, booth_type, candidate, party, votes`), `counted` (`district, unit`), `tcp`
#'   (`district, booth, vote_type, candidate, party_raw, votes`; parties from the first-preference page, VWB4),
#'   `unmapped` (always empty), `n_placeholder_booths`, `n_unlisted_booths`.
#' @export
vec_web_booth_table <- function(fp, tcp = NULL, places = NULL, include_late = FALSE) {
  fp <- data.table::as.data.table(fp)
  if (!nrow(fp)) stop("VWB5! no first-preference rows", call. = FALSE)
  live <- data.table::copy(fp)
  # every district's candidates, including one with nothing counted yet (vec_web_parse's "none" rows), which then
  # gets placeholders like any other; the "none" rows themselves are not units
  first_c <- live[!duplicated(live$district), list(district, candidate, party)]
  live <- live[live$booth_type != "none"]
  live[is.na(booth), booth := paste0("(district ", booth_type, ")")]
  live[is.na(votes), votes := 0L]
  n_placeholder <- 0L; n_unlisted <- 0L
  if (!is.null(places) && nrow(places)) {
    pl <- unique(data.table::as.data.table(places)[, list(district, booth)])
    ob <- unique(live[live$booth_type == "ordinary", list(district, booth)])
    nb <- function(x) .norm_booth(x)
    n_unlisted <- sum(!paste(ob$district, nb(ob$booth)) %in% paste(pl$district, nb(pl$booth)))
    if (n_unlisted) message("VWB5  ", n_unlisted, " website booth(s) not in the voting-centre list (no placeholder made for them)")
    pl <- pl[!paste(pl$district, nb(pl$booth)) %in% paste(live$district, nb(live$booth))]
    pl <- merge(pl, first_c, by = "district")
    if (nrow(pl)) { n_placeholder <- nrow(pl); live <- rbind(live, pl[, list(district, booth, booth_type = "ordinary", candidate, party, votes = 0L)]) }
  }
  if (!include_late) live <- live[!live$booth_type %in% .night_late_types]
  ph <- data.table::rbindlist(lapply(if (include_late) .night_unit_types else setdiff(.night_unit_types, .night_late_types), function(ty) {
    x <- first_c[!first_c$district %in% live$district[live$booth_type == ty]]
    if (!nrow(x)) NULL else x[, list(district, booth = paste0("(district ", ty, ")"), booth_type = ty, candidate, party, votes = 0L)]
  }))
  if (!is.null(ph) && nrow(ph)) live <- rbind(live, ph)
  live[, unit := data.table::fifelse(booth_type == "ordinary", booth, booth_type)]
  tot <- live[, list(tv = sum(votes)), by = c("district", "unit")]
  counted <- tot[tot$tv > 0, c("district", "unit")]
  live[, unit := NULL]
  tc <- data.table::data.table(district = character(), booth = character(), vote_type = character(), candidate = character(),
                               party_raw = character(), votes = numeric())
  if (!is.null(tcp) && nrow(tcp)) {
    t2 <- data.table::as.data.table(tcp); t2 <- t2[t2$booth_type != "none"]
    fpp <- unique(fp[, list(district, candidate, party_fp = party)])
    if (anyDuplicated(fpp[, list(district, candidate)])) stop("VWB4! a candidate name appears twice in one district's first preferences", call. = FALSE)
    t2 <- merge(t2, fpp, by = c("district", "candidate"), all.x = TRUE, sort = FALSE)
    if (anyNA(t2$party_fp)) stop("VWB4! two-candidate rows for a candidate not in that district's first preferences: ",
                                 paste(unique(paste(t2$district, t2$candidate)[is.na(t2$party_fp)]), collapse = "; "), call. = FALSE)
    bad <- unique(t2[t2$party != t2$party_fp, list(district, candidate, party, party_fp)])
    if (nrow(bad)) message("VWB4  two-candidate page party differs from the first-preference page (first-preference used): ",
                           paste(sprintf("%s %s ('%s' -> '%s')", bad$district, bad$candidate, bad$party, bad$party_fp), collapse = "; "))
    t2[is.na(booth), booth := paste0("(district ", booth_type, ")")]
    tc <- t2[, list(district, booth, vote_type = booth_type, candidate, party_raw = party_fp, votes)]
  }
  list(live = live[], counted = counted[], tcp = tc[], unmapped = character(), n_placeholder_booths = n_placeholder, n_unlisted_booths = n_unlisted)
}

#' The elected member named on a VEC results page
#'
#' Every 2026 district results page (first preferences or two-candidate) carries an "Elected member" block once the
#' VEC declares the district: the member's name in bold, the party in italics under it (blank for an independent).
#' @param path Saved HTML of a district results page.
#' @return `list(name, party)`; both `NA` when the page names no elected member (not yet declared). An independent's
#'   blank party is returned as "Independent". Stops (VWB1) on a truncated page.
#' @export
vec_web_elected <- function(path) {
  h <- paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  if (!grepl("</html>", h, fixed = TRUE)) stop("VWB1! ", basename(path), ": page truncated (no closing tag)", call. = FALSE)
  blk <- regmatches(h, regexpr("(?s)<h2>\\s*Elected member\\s*</h2>.*?</p>", h, perl = TRUE))
  none <- list(name = NA_character_, party = NA_character_)
  if (!length(blk)) return(none)
  nm <- regmatches(blk, regexpr("(?s)<b>.*?</b>", blk, perl = TRUE))
  txt <- function(x) trimws(gsub("\\s+", " ", xml2::xml_text(xml2::read_html(paste0("<p>", x, "</p>")))))   # decodes every entity
  nm <- if (length(nm)) txt(nm) else ""
  if (!nzchar(nm)) return(none)
  pt <- regmatches(blk, regexpr("(?s)<em>.*?</em>", blk, perl = TRUE))
  pt <- if (length(pt)) txt(pt) else ""
  list(name = nm, party = if (nzchar(pt)) pt else "Independent")
}

#' Newest complete website snapshot
#'
#' A website snapshot is a folder `<source>/<YYYYMMDD_HHMMSS>/` written by `scripts/fetch_vec_web_snapshot.R`: one
#' first-preference and one two-candidate page per district, `manifest.csv` (`district, fp, tcp`), and a `DONE` marker
#' written last, so a folder still being fetched is never read.
#' @param source Folder holding the snapshot folders.
#' @return Path of the newest folder with a `DONE` marker, or `NA`.
#' @export
night_web_latest <- function(source) {
  d <- list.dirs(source, recursive = FALSE, full.names = TRUE)
  d <- d[grepl("^[0-9]{8}_[0-9]{6}$", basename(d)) & file.exists(file.path(d, "DONE"))]
  if (!length(d)) NA_character_ else d[order(basename(d), decreasing = TRUE)][1]
}

#' Read a website snapshot into first-preference and two-candidate rows
#'
#' @param snap A snapshot folder ([night_web_latest()]).
#' @return List: `fp`, `tcp` ([vec_web_parse()] rows over every district in the manifest), `districts`.
#'   Stops (VWB7) on a missing manifest or page; a page that fails its own checks stops the cycle too (VWB1, VWB2),
#'   so a half-parsed snapshot is never published.
#' @export
night_web_read <- function(snap) {
  mf <- file.path(snap, "manifest.csv")
  if (!file.exists(mf)) stop("VWB7! no manifest.csv in ", snap, call. = FALSE)
  m <- data.table::fread(mf, showProgress = FALSE)
  if (!nrow(m) || !all(c("district", "fp", "tcp") %in% names(m))) stop("VWB7! ", mf, " needs district, fp, tcp and at least one row", call. = FALSE)
  miss <- c(m$fp, m$tcp)[!file.exists(file.path(snap, c(m$fp, m$tcp)))]
  if (length(miss)) stop("VWB7! ", length(miss), " page(s) listed in the manifest are missing: ", paste(utils::head(miss, 4), collapse = ", "), call. = FALSE)
  fp <- data.table::rbindlist(lapply(seq_len(nrow(m)), function(i) vec_web_parse(file.path(snap, m$fp[i]), m$district[i])))
  # A 2CP page the VEC had not published yet (28 Nov 2026: linked, but HTTP 404) is saved by the fetcher as a one-line
  # placeholder; it holds no table, so it is skipped: that seat simply has no 2CP count in this snapshot.
  tcp <- data.table::rbindlist(lapply(seq_len(nrow(m)), function(i) {
    f <- file.path(snap, m$tcp[i])
    if (file.size(f) < 200 && any(grepl("2CP page not published", readLines(f, n = 2L, warn = FALSE), fixed = TRUE))) return(NULL)
    # A 2CP page whose table the VEC has EMPTIED (8 Dec 2026 6:14pm, Eureka, during the recheck: the page is whole and
    # its one table has no rows, so no candidates either). Read as "no 2CP count for this seat in this snapshot", the
    # same as the unpublished page above; before this it stopped every seat's cycle on "subscript out of bounds" for
    # 15 hours. Said every cycle (VWB10), and a truncated page still goes to vec_web_parse() to stop on VWB1.
    if (.vw_table_no_rows(f)) { message("VWB10 ", m$district[i], " ", basename(f), ": the two-candidate table has no rows; no 2CP count for this seat in this snapshot"); return(NULL) }
    vec_web_parse(f, m$district[i]) }))
  # VEC PAGE BUG, election night 28 Nov 2026: the first-preference page splits a hyphenated surname at the hyphen and
  # prints the rest where the party goes ("MATTHEWS" over "WARD, Kathleen" for MATTHEWS-WARD, Kathleen, Labor), so the
  # two-candidate page's name matched nobody (VWB4) and the party was lost. Rejoin the name; take the party from the
  # two-candidate page, else from the VEC candidate list, else leave it blank (an independent).
  fp <- data.table::as.data.table(fp)
  split <- fp$party == "__SPLIT__"
  if (any(split)) {
    full <- fp$candidate[split]
    key <- unique(data.table::data.table(district = fp$district[split], candidate = full))
    key[, party := NA_character_]
    cl <- file.path(getOption("auspol.root", "."), "external", "reference", "vec", "2026", "vec-candidates-2026.csv")
    if (anyNA(key$party) && file.exists(cl)) { cc <- data.table::fread(cl, showProgress = FALSE, encoding = "UTF-8")
      nk <- function(x) gsub("[^a-z]", "", tolower(x)); hit <- match(paste(nk(key$district), nk(key$candidate)), paste(nk(cc$district), nk(cc$name)))
      key[is.na(party) & !is.na(hit), party := cc$registered_name[hit[is.na(key$party) & !is.na(hit)]]] }
    key[is.na(party), party := ""]
    message("VWB8  hyphenated names rejoined (VEC first-preference page splits them): ", paste(sprintf("%s %s [%s]", key$district, key$candidate, key$party), collapse = "; "))
    pm <- key$party[match(paste(fp$district[split], full), paste(key$district, key$candidate))]
    fp[split, `:=`(candidate = full, party = pm)]
  }
  # EVERY PARSED CANDIDATE AGAINST THE VEC CANDIDATE LIST (30 Nov 2026, Pete: "Why didn't we catch this before when
  # matching candidates?"). Oakleigh's Greens candidate was parsed as "HSIEH, Hsiang" of a party called "Han" from Saturday
  # to Monday 9pm and her 20% was filed as Other; nothing compared the parse with the list we already held. A name not
  # on the list, or on it under a different party, is now said every cycle (VWB9!), so a mis-parse cannot be silent.
  .vw_list_check(fp)
  list(fp = fp, tcp = tcp, districts = m$district)
}

# Is `name` a candidate for `district` on the VEC candidate list (external/reference/vec/2026/vec-candidates-2026.csv)?
# Read once per session. FALSE when the list is missing, so a page parses exactly as before.
.vw_cand_cache <- new.env(parent = emptyenv())
# TRUE for a complete page (closing tag present) holding exactly one table with no rows at all: the VEC's emptied
# two-candidate page. A truncated page, a page with no table or several, or a table with a header row is FALSE.
.vw_table_no_rows <- function(path) {
  h <- paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  if (!grepl("</html>", h, fixed = TRUE)) return(FALSE)
  tbls <- regmatches(h, gregexpr("(?s)<table.*?</table>", h, perl = TRUE))[[1]]
  length(tbls) == 1L && !grepl("<tr", tbls, fixed = TRUE)
}

.vw_is_candidate <- function(district, name) {
  if (is.null(.vw_cand_cache$keys)) {
    cl <- file.path(getOption("auspol.root", "."), "external", "reference", "vec", "2026", "vec-candidates-2026.csv")
    nk <- function(x) gsub("[^a-z]", "", tolower(x))
    .vw_cand_cache$keys <- if (file.exists(cl)) { cc <- data.table::fread(cl, showProgress = FALSE, encoding = "UTF-8"); paste(nk(cc$district), nk(cc$name)) } else character()
  }
  nk <- function(x) gsub("[^a-z]", "", tolower(x))
  paste(nk(district), nk(name)) %in% .vw_cand_cache$keys
}

# VWB9!: parsed candidates (and their parties) that do not match the VEC candidate list. Silent when the list is missing.
.vw_list_check <- function(fp) {
  cl <- file.path(getOption("auspol.root", "."), "external", "reference", "vec", "2026", "vec-candidates-2026.csv")
  if (!file.exists(cl) || !nrow(fp) || !all(c("district", "candidate", "party") %in% names(fp))) return(invisible(NULL))
  cc <- data.table::fread(cl, showProgress = FALSE, encoding = "UTF-8")
  nk <- function(x) gsub("[^a-z]", "", tolower(x))
  u <- unique(data.table::as.data.table(fp)[, c("district", "candidate", "party"), with = FALSE])
  u <- u[!is.na(u$candidate) & nzchar(u$candidate)]
  hit <- match(paste(nk(u$district), nk(u$candidate)), paste(nk(cc$district), nk(cc$name)))
  bad_name <- u[is.na(hit)]
  lp <- cc$registered_name[hit]; lp[is.na(lp)] <- ""
  bad_party <- u[!is.na(hit) & nk(u$party) != nk(lp) & !(nzchar(u$party) == FALSE & nzchar(lp) == FALSE)]
  if (nrow(bad_name)) message("VWB9! ", nrow(bad_name), " parsed candidate(s) not on the VEC candidate list (a mis-parse?): ",
                              paste(sprintf("%s %s [%s]", bad_name$district, bad_name$candidate, bad_name$party), collapse = "; "))
  if (nrow(bad_party)) message("VWB9! ", nrow(bad_party), " parsed candidate(s) under a different party from the VEC list: ",
                               paste(sprintf("%s %s [%s, list says %s]", bad_party$district, bad_party$candidate, bad_party$party,
                                             lp[!is.na(hit) & nk(u$party) != nk(lp) & !(nzchar(u$party) == FALSE & nzchar(lp) == FALSE)]), collapse = "; "))
  invisible(list(bad_name = bad_name, bad_party = bad_party))
}
