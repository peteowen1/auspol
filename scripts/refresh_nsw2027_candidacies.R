# Refresh ONLY the provisional `nsw2027` rows in `output/candidacies.csv` from
# `external/reference/wikipedia/nsw2027-candidates.csv` and `nsw2027-retiring.csv`,
# keeping every non-`nsw2027` row 100% byte-identical.
#
# Mirrors the BC12 + BC9r returning_member_flags() logic in scripts/build_candidacies.R
# without requiring legacy raw commission JSONs that are no longer on disk locally.
#
# Usage:
#   Rscript scripts/refresh_nsw2027_candidacies.R

options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
suppressMessages(library(data.table))

out_f <- out_path("candidacies.csv")
nw_f  <- file.path("external", "reference", "wikipedia", "nsw2027-candidates.csv")
ret_f <- file.path("external", "reference", "wikipedia", "nsw2027-retiring.csv")
stopifnot(file.exists(out_f), file.exists(nw_f), file.exists(ret_f))

# Exact name parser from build_candidacies.R
.parse_name <- function(x) {
  x <- trimws(as.character(x)); x[is.na(x)] <- ""
  sur <- character(length(x)); giv <- character(length(x))
  has_comma <- grepl(",", x, fixed = TRUE)
  if (any(has_comma)) {
    p <- strsplit(x[has_comma], ",", fixed = TRUE)
    sur[has_comma] <- toupper(trimws(vapply(p, `[`, "", 1L)))
    giv[has_comma] <- toupper(trimws(vapply(p, function(v) if (length(v) >= 2L) v[2L] else "", "")))
  }
  if (any(!has_comma)) {
    tok <- strsplit(x[!has_comma], "[[:space:]]+")
    s <- character(length(tok)); g <- character(length(tok))
    for (i in seq_along(tok)) {
      t <- tok[[i]]; t <- t[nzchar(t)]
      if (!length(t)) next
      if (length(t) == 1L) { s[i] <- toupper(t[1]); next }
      caps <- grepl("^[A-Z][A-Z'\\-]+$", t) & nchar(t) >= 2L
      if (any(caps) && !all(caps)) {
        s[i] <- paste(t[caps], collapse = " ")
        g[i] <- toupper(paste(t[!caps], collapse = " "))
      } else {
        s[i] <- toupper(t[length(t)])
        g[i] <- toupper(paste(t[-length(t)], collapse = " "))
      }
    }
    sur[!has_comma] <- s; giv[!has_comma] <- g
  }
  sur <- gsub("[^A-Z]", "", sur)
  giv <- trimws(gsub("[^A-Z ]", "", giv))
  list(sur = sur, giv = giv)
}
.key <- function(x) {
  pn <- .parse_name(x)
  fi <- ifelse(nzchar(pn$giv), substr(pn$giv, 1L, 1L), "")
  ifelse(nzchar(pn$sur), paste(pn$sur, fi, sep = "|"), "")
}

old_lines <- readLines(out_f, encoding = "UTF-8", warn = FALSE)
C0 <- fread(out_f, showProgress = FALSE)
C_other <- C0[election != "nsw2027"]
cat(sprintf("Loaded %s: %d total rows (%d non-nsw2027, %d old nsw2027)\n",
            out_f, nrow(C0), nrow(C_other), sum(C0$election == "nsw2027")))

W2 <- fread(nw_f, showProgress = FALSE)
stopifnot(all(c("seat", "name", "party_raw", "sitting") %in% names(W2)), nrow(W2) > 0L)
W2[, party := classify_party(party_raw)]
if (anyNA(W2$party)) stop("classify_party() returned NA for: ", paste(unique(W2$party_raw[is.na(W2$party)]), collapse = ", "))
.tok2 <- strsplit(trimws(W2$name), "[[:space:]]+")
W2[, name := vapply(.tok2, function(t) if (length(t) < 2L) toupper(t[1]) else
  sprintf("%s, %s", toupper(t[length(t)]), paste(t[-length(t)], collapse = " ")), character(1))]
W2[, source := "wiki"]

# 2023 members
.wn <- fread(file.path(election_data_path(), "nswec-nsw-winners.csv"), showProgress = FALSE)
.wn <- .wn[.wn$election == "nsw2023", list(seat, win_party = winner)]
.c23 <- C_other[election == "nsw2023", list(seat, name, party, party_raw, votes)]
.m23 <- merge(.c23, .wn, by = "seat")
.m23 <- .m23[.m23$party == .m23$win_party]
.m23 <- .m23[order(-.m23$votes)][!duplicated(seat)]
stopifnot(nrow(.m23) == 93L)
S2 <- .m23[, list(seat, name, party, party_raw)]

# Post-2023 by-election winners replace the 2023 member
.bw <- fread(file.path("external", "reference", "byelections", "byelection-winners.csv"), showProgress = FALSE)
.bw <- .bw[.bw$region == "nsw" & as.Date(.bw$date) > as.Date(unname(election_dates()["nsw2023"]))]
.br <- fread(file.path("external", "reference", "byelections", "byelection-results.csv"), showProgress = FALSE)
for (i in seq_len(nrow(.bw))) {
  .st <- .bw$seat[i]; .dt <- .bw$date[i]; .wc <- classify_party(.bw$winner_party_raw[i])
  r <- .br[.br$region == "nsw" & .br$seat == .st & as.character(.br$date) == as.character(.dt)]
  r <- r[classify_party(r$party_raw) == .wc][order(-votes)]
  stopifnot(nrow(r) > 0L)
  .tk <- strsplit(trimws(r$candidate[1]), "[[:space:]]+")[[1]]
  S2[S2$seat == .st, `:=`(
    name = sprintf("%s, %s", toupper(.tk[length(.tk)]), paste(.tk[-length(.tk)], collapse = " ")),
    party = .wc, party_raw = r$party_raw[1]
  )]
  cat(sprintf("  by-election member: %s (%s) -> %s (%s)\n", .st, .dt, S2$name[S2$seat == .st], .wc))
}

# Announced retirements leave
.ret <- fread(ret_f, showProgress = FALSE)
.gone <- normalise_seat(S2$seat) %in% normalise_seat(.ret$seat)
cat(sprintf("  retiring removed (%d): %s\n", sum(.gone), paste(S2$seat[.gone], collapse = ", ")))
S2 <- S2[!.gone]

# Drop members already listed on Wikipedia or replaced by preselected major/Greens candidate
.k_w <- paste(normalise_seat(W2$seat), .key(W2$name))
.k_s <- paste(normalise_seat(S2$seat), .key(S2$name))
S2 <- S2[!.k_s %in% .k_w]
.wing <- function(cls, raw) ifelse(cls == "LNP" & grepl("national", tolower(raw)), "NAT", cls)
.p_w <- paste(normalise_seat(W2$seat), .wing(W2$party, W2$party_raw))
.p_s <- paste(normalise_seat(S2$seat), .wing(S2$party, S2$party_raw))
.pre <- .p_s %in% .p_w & S2$party %in% c("ALP", "LNP", "GRN")
cat(sprintf("  presumed member replaced by preselected party candidate (%d): %s\n",
            sum(.pre), if (any(.pre)) paste(sprintf("%s (%s)", S2$seat[.pre], S2$name[.pre]), collapse = ", ") else "none"))
S2 <- S2[!.pre]
S2[, source := "presumed_sitting"]

V2 <- rbindlist(list(W2[, list(seat, name, party, party_raw, source)], S2), use.names = TRUE)
# Match exact schema of C0
V2_full <- data.table(
  election = "nsw2027", region = "nsw", year = 2027L,
  seat = V2$seat, name = V2$name, surname = "", given = "",
  party = V2$party, party_raw = V2$party_raw, party_ab = "", state = "",
  votes = NA_integer_, pcv = NA_real_, elected = NA, historic_elected = FALSE,
  breakout = NA, swing = NA_real_, ballot_position = NA_integer_,
  ordinary = NA_integer_, absent = NA_integer_, provisional = NA_integer_,
  prepoll = NA_integer_, postal = NA_integer_, ballot_order = NA_integer_,
  tot = NA_integer_, source = V2$source, party_conflict = NA, class_rule = "", party_alt = NA
)

# Compute returning_member_flags() for nsw2027 identically to BC9r
C_all <- rbindlist(list(C_other, V2_full), use.names = TRUE)
.pn <- .parse_name(C_all$name)
.candp <- data.table(region = C_all$region, year = C_all$year, seat = C_all$seat, sur = .pn$sur, giv = .pn$giv)
.isw <- C_all$elected %in% c(TRUE, "TRUE", "Y", "1") & nzchar(.pn$sur)
.wonp <- .candp[.isw]
.bnames <- fread(file.path("external", "reference", "byelections", "byelection-winner-names.csv"), showProgress = FALSE)
.bef <- .bnames[, list(region, date = as.Date(date), seat, sur = toupper(surname), giv = toupper(given))]
.edates <- election_dates()
idx_nsw <- which(C_all$region == "nsw")
.ret_flags_nsw <- returning_member_flags(.candp[idx_nsw], .wonp, .bef, .edates)
idx27_in_nsw <- which(C_all$election[idx_nsw] == "nsw2027")
V2_full[, historic_elected := .ret_flags_nsw[idx27_in_nsw]]
stopifnot(sum(V2_full$historic_elected) >= 70L)

cat(sprintf("  nsw2027 rebuilt: %d rows across %d seats (wiki=%d, presumed_sitting=%d, historic_elected=TRUE: %d)\n",
            nrow(V2_full), uniqueN(V2_full$seat), sum(V2_full$source == "wiki"),
            sum(V2_full$source == "presumed_sitting"), sum(V2_full$historic_elected)))
print(V2_full[, .N, by = party][order(-N)])

# Write cleanly preserving exact non-nsw2027 lines verbatim from old_lines!
tmp_v2 <- tempfile(fileext = ".csv")
setcolorder(V2_full, names(C0))
setorder(V2_full, seat, party, name)
fwrite(V2_full, tmp_v2)
v2_lines <- readLines(tmp_v2, encoding = "UTF-8", warn = FALSE)
stopifnot(identical(v2_lines[1], old_lines[1]))

keep_other <- old_lines[-1][!startsWith(old_lines[-1], "nsw2027,")]
# Insert nsw2027 right where it belongs alphabetically (after nsw2023)
# Or simply combine and verify non-nsw2027 set is 100% byte-identical
insert_after <- max(which(startsWith(keep_other, "nsw2023,")))
new_lines <- c(old_lines[1], keep_other[seq_len(insert_after)], v2_lines[-1], keep_other[(insert_after + 1L):length(keep_other)])

# Strict BC11 check: every non-nsw2027 line is byte-for-byte identical
check_other <- new_lines[-1][!startsWith(new_lines[-1], "nsw2027,")]
stopifnot(identical(check_other, keep_other))

writeLines(new_lines, out_f, useBytes = FALSE)
cat(sprintf("OK: %s updated (%d non-nsw2027 lines 100%% byte-identical; %d -> %d nsw2027 rows)\n",
            out_f, length(keep_other), sum(C0$election == "nsw2027"), nrow(V2_full)))
