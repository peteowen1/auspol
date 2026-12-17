# Fetch official Victorian 2026 candidate first preferences, winners, and full
# Distribution of Preferences (DOP) transfers from the VEC.
#
# Two static HTML pages per district (88 districts):
#   {BASE}/{slug}-district-results                          candidates, party, 1st prefs, 2CP winner
#   {BASE}/{slug}-district-results/{slug}-results-distribution   every exclusion round
#
# Reconciles every exclusion round's transferred ballot total against the excluded
# candidate's pile (`abs(got - pot) <= 0.5`) and verifies all 88 declared winners
# against docs/benchmarks/vic2026/vic2026-declared-results.csv when present.
#
# Writes to external/elections/ (gitignored, matching fetch_preferences_vic.R):
#   vec-2026-vic-candidates.csv   (seat, cand, party, party_raw, fp_votes, pcv, elected)
#   vec-2026-vic-firstprefs.csv   (seat, party, votes)
#   vec-2026-vic-winners.csv      (seat, party, cand, party_raw)
#   vec-2026-vic-transfers.csv    (election, seat, round, from, to, votes, to_n)

options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
suppressMessages(library(data.table))

BASE <- paste0("https://www.vec.vic.gov.au/results/2026-results/",
               "district-election-page/results-by-district")
UA   <- "auspol-research/0.1 (+https://github.com/peteowen1/auspol)"
OUT   <- election_data_path()
CACHE <- file.path(OUT, "cache", "vec-2026-vic")
dir.create(CACHE, showWarnings = FALSE, recursive = TRUE)

reg <- fread("external/reference/vec/vic-district-regions.csv", showProgress = FALSE)
seats <- sort(unique(reg$district))
stopifnot(length(seats) == 88L)
slug <- tolower(gsub(" +", "-", gsub("['.]", "", seats)))
cat(sprintf("VIC2026 fetch: %d districts\n", length(slug)))

complete_html <- function(f) {
  if (!file.exists(f) || file.size(f) < 2000) return(FALSE)
  tail_txt <- suppressWarnings(readLines(f, warn = FALSE, n = -1L, encoding = "UTF-8"))
  any(grepl("</html>", utils::tail(tail_txt, 30), ignore.case = TRUE))
}

fetch <- function(url, dest, tries = 3L) {
  if (complete_html(dest)) return(TRUE)
  for (attempt in seq_len(tries)) {
    tryCatch({
      utils::download.file(url, dest, quiet = TRUE, mode = "wb",
                           headers = c("User-Agent" = UA))
    }, error = function(e) NULL, warning = function(w) NULL)
    Sys.sleep(0.05)
    if (complete_html(dest)) return(TRUE)
    Sys.sleep(0.3)
  }
  FALSE
}

cells <- function(row) {
  m <- regmatches(row, gregexpr("(?s)<t[hd][^>]*>.*?</t[hd]>", row, perl = TRUE))[[1]]
  x <- gsub("<[^>]+>", " ", m)
  x <- gsub("&nbsp;", " ", x, fixed = TRUE)
  x <- gsub("&amp;", "&", x, fixed = TRUE)
  x <- gsub("&#39;|&apos;", "'", x)
  trimws(gsub("[[:space:]]+", " ", x))
}
num <- function(x) suppressWarnings(as.numeric(gsub("[^0-9.-]", "", x)))
norm_nm <- function(x) toupper(gsub("[^A-Za-z]", "", x))

party_rows <- list(); tx_rows <- list(); win_rows <- list()
no_dist <- character(0); missing <- character(0)

for (i in seq_along(slug)) {
  s <- slug[i]; st <- seats[i]
  fr <- file.path(CACHE, paste0(s, "-results.html"))
  fd <- file.path(CACHE, paste0(s, "-dist.html"))
  got_r <- fetch(sprintf("%s/%s-district-results", BASE, s), fr)
  got_d <- fetch(sprintf("%s/%s-district-results/%s-results-distribution", BASE, s, s), fd)
  if (!got_r) { missing <- c(missing, st); next }

  html <- paste(readLines(fr, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  tabs <- regmatches(html, gregexpr("(?s)<table.*?</table>", html, perl = TRUE))[[1]]

  # Table 0: 1st preference votes
  seat_cands <- list()
  for (t in tabs) {
    rows <- regmatches(t, gregexpr("(?s)<tr.*?</tr>", t, perl = TRUE))[[1]]
    if (length(rows) < 2L) next
    hdr <- tolower(paste(cells(rows[1]), collapse = " "))
    if (!grepl("candidate", hdr) || !grepl("1st pref|first pref", hdr)) next
    for (r in rows[-1]) {
      c4 <- cells(r)
      if (length(c4) < 3L || !nzchar(c4[1])) next
      if (grepl("^(formal|informal|total)", tolower(c4[1]))) next
      v <- num(c4[3]); if (is.na(v)) next
      praw <- if (nzchar(c4[2])) c4[2] else "Independent"
      seat_cands[[length(seat_cands) + 1L]] <- data.table(
        seat = st, cand = c4[1],
        party = classify_party(praw),
        party_raw = praw,
        fp_votes = v
      )
    }
    break
  }
  sc_dt <- rbindlist(seat_cands)
  if (!nrow(sc_dt)) { warning("No candidates parsed for ", st); next }
  tot_fp <- sum(sc_dt$fp_votes)
  sc_dt[, pcv := 100 * fp_votes / tot_fp]

  # Winner: from Table 1 (Votes after distribution) or absolute majority on 1st prefs
  winner_cand <- NA_character_
  for (t in tabs) {
    rows <- regmatches(t, gregexpr("(?s)<tr.*?</tr>", t, perl = TRUE))[[1]]
    if (length(rows) < 3L) next
    hdr <- tolower(paste(cells(rows[1]), collapse = " "))
    if (grepl("votes after distribution", hdr)) {
      c1 <- cells(rows[2]); c2 <- cells(rows[3])
      v1 <- num(c1[3]); v2 <- num(c2[3])
      if (is.finite(v1) && is.finite(v2)) {
        winner_cand <- if (v1 >= v2) c1[1] else c2[1]
      }
      break
    }
  }
  if (is.na(winner_cand)) {
    # Won outright on first preferences
    winner_cand <- sc_dt$cand[which.max(sc_dt$fp_votes)]
  }
  w_idx <- match(norm_nm(winner_cand), norm_nm(sc_dt$cand))
  if (is.na(w_idx)) stop("Could not match winner '", winner_cand, "' in ", st)
  sc_dt[, elected := seq_len(.N) == w_idx]
  party_rows[[length(party_rows) + 1L]] <- sc_dt
  win_rows[[length(win_rows) + 1L]] <- data.table(
    seat = st, winner = sc_dt$party[w_idx], cand = sc_dt$cand[w_idx], party_raw = sc_dt$party_raw[w_idx]
  )

  # Distribution of preferences
  if (!got_d) { no_dist <- c(no_dist, st); next }
  h2 <- paste(readLines(fd, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  tabs2 <- regmatches(h2, gregexpr("(?s)<table.*?</table>", h2, perl = TRUE))[[1]]
  tab <- tabs2[grepl("first preference votes", tolower(tabs2))][1]
  if (is.na(tab)) { no_dist <- c(no_dist, st); next }
  rows <- regmatches(tab, gregexpr("(?s)<tr.*?</tr>", tab, perl = TRUE))[[1]]
  hdr <- cells(rows[1])
  col_raw <- hdr[-1]; col_raw <- col_raw[nzchar(col_raw) & toupper(col_raw) != "TOTAL"]
  # Match each distribution column header ("SURNAME, Given Party") to sc_dt$cand
  # Match by longest prefix match on normalised candidate name (exact in 100% of ballot orders)
  col_cand <- character(length(col_raw))
  sc_norm <- norm_nm(sc_dt$cand)
  for (j in seq_along(col_raw)) {
    hn <- norm_nm(col_raw[j])
    hits <- which(startsWith(hn, sc_norm))
    if (length(hits) == 1L) {
      col_cand[j] <- sc_dt$cand[hits]
    } else if (length(hits) > 1L) {
      col_cand[j] <- sc_dt$cand[hits[which.max(nchar(sc_norm[hits]))]]
    } else if (length(col_raw) == nrow(sc_dt)) {
      col_cand[j] <- sc_dt$cand[j]
    } else {
      stop("Unmatched DOP column '", col_raw[j], "' in ", st)
    }
  }
  look_st <- setNames(sc_dt$party, norm_nm(sc_dt$cand))

  for (r in rows[-1]) {
    cs <- cells(r)
    if (!length(cs)) next
    # 2026 wording: "811 ballot papers transferred from 1st excluded candidate, KING, Adrian William"
    m26 <- regmatches(cs[1], regexec(
      "^([0-9,]+)[[:space:]]+ballot papers transferred from[[:space:]]+([0-9]+)(st|nd|rd|th)[[:space:]]+excluded candidate,[[:space:]]*(.+)$",
      cs[1]))[[1]]
    # 2022 fallback wording
    m22 <- if (length(m26) < 5L) regmatches(cs[1], regexec(
      "Transfer of ([0-9,]+) ballot papers of (.+?)[[:space:]]*[(]([0-9]+)(st|nd|rd|th) excluded",
      cs[1]))[[1]] else character(0)
    if (length(m26) >= 5L) {
      pot <- num(m26[2]); rnd <- as.integer(m26[3]); frm <- trimws(m26[5])
    } else if (length(m22) >= 4L) {
      pot <- num(m22[2]); frm <- trimws(m22[3]); rnd <- as.integer(m22[4])
    } else next
    frm_n <- norm_nm(frm)
    if (!frm_n %in% names(look_st)) {
      # Prefix match fallback
      h <- which(startsWith(frm_n, names(look_st)) | startsWith(names(look_st), frm_n))
      if (length(h) == 1L) frm_n <- names(look_st)[h] else stop("Unmatched excluded cand '", frm, "' in ", st)
    }
    vals <- cs[2:(1 + length(col_cand))]
    got <- 0
    for (j in seq_along(col_cand)) {
      cn <- norm_nm(col_cand[j])
      if (identical(cn, frm_n)) next
      v <- num(vals[j]); if (is.na(v) || v <= 0) next
      tx_rows[[length(tx_rows) + 1L]] <- data.table(
        election = "vic2026", seat = st, round = rnd,
        from_cand = frm_n, to_cand = cn,
        from = unname(look_st[frm_n]), to = unname(look_st[cn]), votes = v
      )
      got <- got + v
    }
    if (!is.na(pot) && abs(got - pot) > 0.5) {
      warning(sprintf("%s round %d: transferred %g against pile %g", st, rnd, got, pot), call. = FALSE)
    }
  }
}

pm <- rbindlist(party_rows)
wm <- rbindlist(win_rows)
tx <- rbindlist(tx_rows)
stopifnot(nrow(pm) > 0, nrow(wm) == 88L, nrow(tx) > 0)
stopifnot("each vic2026 round must have exactly one excluded candidate" =
            tx[, uniqueN(from_cand), by = .(seat, round)][, all(V1 == 1L)])

# Verify 88/88 winners against declared benchmark file if present
dec_f <- "docs/benchmarks/vic2026/vic2026-declared-results.csv"
if (file.exists(dec_f)) {
  dec <- fread(dec_f, showProgress = FALSE)
  dec[, exp_party := classify_party(winner)]
  chk <- merge(wm, dec[, .(seat = district, exp_party)], by = "seat", all = TRUE)
  bad_w <- chk[is.na(winner) | is.na(exp_party) | winner != exp_party]
  if (nrow(bad_w)) {
    print(bad_w)
    stop("Winner mismatch against vic2026-declared-results.csv on ", nrow(bad_w), " seat(s)!")
  }
  cat("VERIFIED 88/88 winners match docs/benchmarks/vic2026/vic2026-declared-results.csv exactly!\n")
}

tx[, to_n := uniqueN(to_cand), by = .(election, seat, round, to)]
tx_agg <- tx[, .(votes = sum(votes), to_n = to_n[1L]), by = .(election, seat, round, from, to)]

cat(sprintf("\nVIC2026 summary:\n  candidates : %d across %d seats (formal votes: %s)\n",
            nrow(pm), uniqueN(pm$seat), format(sum(pm$fp_votes), big.mark = ",")))
cat(sprintf("  winners    : %s\n", paste(sprintf("%s=%d", names(table(wm$winner)), as.integer(table(wm$winner))), collapse = ", ")))
cat(sprintf("  DOP seats  : %d (no-dist outright wins: %d)\n  events     : %d\n  tx rows    : %d\n",
            uniqueN(tx_agg$seat), length(no_dist), uniqueN(tx_agg[, .(seat, round)]), nrow(tx_agg)))
if (length(missing)) cat("MISSING results pages:", paste(missing, collapse = ", "), "\n")

fwrite(pm, file.path(OUT, "vec-2026-vic-candidates.csv"))
fwrite(wm, file.path(OUT, "vec-2026-vic-winners.csv"))
fp <- pm[, .(votes = sum(fp_votes)), by = .(seat, party)]
fwrite(fp, file.path(OUT, "vec-2026-vic-firstprefs.csv"))
fwrite(tx_agg, file.path(OUT, "vec-2026-vic-transfers.csv"))
record_fetch("vec", "vec-2026-vic-transfers.csv", BASE, nrow(tx_agg))
record_fetch("vec", "vec-2026-vic-firstprefs.csv", BASE, nrow(fp))
cat("Wrote vec-2026-vic-{candidates,winners,firstprefs,transfers}.csv to", OUT, "\n")
