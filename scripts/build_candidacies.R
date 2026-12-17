# Build the candidate-level corpus: every candidate, every seat, as many
# elections as there is data for.
#
# WHY THIS EXISTS. `output/ind-candidacies.csv` -- the corpus the Google Trends
# salience AUC of 0.87 rests on -- was UNTRACKED, had NO builder script, and
# covered only fed2019, fed2022 and fed2025. So the claim was not reproducible
# and the cutoff had no recorded reason. Worse, four of the nine seats the model
# most badly misses (Denison and Lyne in 2010, Indi and Fairfax in 2013) sit in
# the elections it left out.
#
# The binding constraint on that AUC is POSITIVES, not negatives: fetching the
# rest of the federal candidacies moves the SE from 0.055 to only 0.051, because
# there are just 21 breakouts in the whole federal corpus. More positives means
# more ELECTIONS, which is why this covers the states too.
#
# NOTHING IS COMMITTED. Outputs land in output/ and external/ which are
# gitignored, the same treatment every other commission extract gets. This file
# is the reproducible recipe.
#
# Emits BC* codes.
options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))

# PUBLISHED DEFAULTS, same mechanism the six harnesses use. Without this the
# script's own inline Sys.getenv() defaults decide what gets fitted, and they
# disagreed with what ships: this file defaulted AUSPOL_HISTORIC_ELECTED_BACKFILL to "0" while
# scripts/published_flags.R ships "1". So the OBVIOUS way to
# refit -- `Rscript scripts/build_candidacies.R` with a clean environment --
# silently produced the non-shipped configuration, wrote a normal-looking
# artifact, and printed nothing to say the two differed. Downstream only ever
# reads the artifact, never the switch, so nothing further could catch it.
# Found 2026-09-16 by the review gate. apply_published_flags() fills only
# UNSET variables, so every explicit arm still works and still has to name
# what it changes.
source("scripts/published_flags.R")
local({
  a <- apply_published_flags()
  cat(sprintf("PF0  published defaults applied to %d unset switch(es)
", length(a)))
})
suppressMessages(library(data.table))

`%||%` <- function(x, y) if (is.null(x)) y else x
# HTML ENTITIES IN SCRAPED TEXT (2026-10-10): vec-2022-vic-candidates.csv was
# scraped from VEC pages and kept `&#39;`, so "O&#39;BRIEN, Michael" (Malvern
# 2022) was a different person from "O'BRIEN, Michael" (2010-18) and Danny
# O'Brien's 2022 result was not linked to his 2026 candidacy. Decoded where the
# sources merge, before any name matching; BCH! stops the build if any survive.
.decode_entities <- function(x) {
  if (!is.character(x)) return(x)
  hit <- !is.na(x) & grepl("&(#[0-9]+|#[xX][0-9a-fA-F]+|amp|quot|apos|lt|gt|nbsp);", x)
  if (!any(hit)) return(x)
  y <- x[hit]
  for (m in unique(unlist(regmatches(y, gregexpr("&#[0-9]+;", y)))))
    y <- gsub(m, intToUtf8(as.integer(gsub("[&#;]", "", m))), y, fixed = TRUE)
  for (m in unique(unlist(regmatches(y, gregexpr("&#[xX][0-9a-fA-F]+;", y)))))
    y <- gsub(m, intToUtf8(strtoi(sub("^&#[xX]", "", sub(";$", "", m)), 16L)), y, fixed = TRUE)
  ent <- c("&quot;" = '"', "&apos;" = "'", "&lt;" = "<", "&gt;" = ">", "&nbsp;" = " ", "&amp;" = "&")
  for (e in names(ent)) y <- gsub(e, ent[[e]], y, fixed = TRUE)   # &amp; last, so "&amp;#39;" is not double-decoded
  x[hit] <- y
  x
}
.decode_all <- function(D, label) {
  n <- 0L
  for (k in names(D)[vapply(D, is.character, logical(1))]) {
    before <- D[[k]]; after <- .decode_entities(before)
    ch <- sum(before != after, na.rm = TRUE)
    if (ch) { data.table::set(D, j = k, value = after); n <- n + ch }
  }
  cat(sprintf("BCH  %s: %d HTML entit%s decoded\n", label, n, if (n == 1L) "y" else "ies"))
  D
}
# AUSPOL_CAND_OUT redirects the write (and the BC11 previous-build snapshot beside
# it) so a trial rebuild can be diffed without touching output/.
OUT <- Sys.getenv("AUSPOL_CAND_OUT", "output/candidacies.csv")
parts <- list()

# ---- FEDERAL 2007-2025 ------------------------------------------------------
# Already on disk: scripts/fetch_preferences_fed.R downloads the AEC's
# HouseFirstPrefsByCandidateByVoteType files, which are candidate-level, and
# then aggregates the names away. Nothing needs downloading.
AEC <- file.path("external", "reference", "aec")
read_aec <- function(path) {
  first <- readLines(path, n = 1L, warn = FALSE)
  skip <- if (grepl("^\\s*$", first) || !grepl(",", first)) 1L else
    if (grepl("Download|Report|generated|Election", first, ignore.case = TRUE)) 1L else 0L
  fread(path, skip = skip, showProgress = FALSE)
}

# 2004 added 2026-09-07: the AEC serves it from a different path, which is why
# it was missing (see scripts/fetch_preferences_fed.R). It makes fed2007 a
# forecastable target rather than only a prior.
fed_years <- c(2004, 2007, 2010, 2013, 2016, 2019, 2022, 2025)
for (y in fed_years) {
  f <- file.path(AEC, sprintf("fed%d-firstprefs.csv", y))
  if (!file.exists(f)) { cat(sprintf("BC1  fed%d: MISSING %s\n", y, f)); next }
  d <- read_aec(f); setnames(d, make.names(names(d)))
  need <- c("DivisionNm", "Surname", "GivenNm", "PartyNm", "TotalVotes")
  miss <- setdiff(need, names(d))
  if (length(miss)) { cat(sprintf("BC1  fed%d: lacks %s\n", y, paste(miss, collapse=", "))); next }
  d <- d[!is.na(TotalVotes)]
  d <- d[!(is.na(PartyNm) | PartyNm == "" | grepl("^Informal$", PartyNm, ignore.case = TRUE))]
  # One row per candidate: the AEC file is already one row per candidate per
  # division, but guard rather than assume -- a vote-type-split file would
  # silently double every candidate and halve every computed share.
  # CARRY EVERY COLUMN THROUGH. The previous version kept seat, party and a
  # vote total, and dropped the rest -- which is how candidate NAMES and the
  # AEC's own seat-level `Swing` came to be "unavailable" while sitting on disk
  # for months. Vote-type splits matter too: postal and pre-poll electorates
  # behave differently from ordinary booths, and none of that is recoverable
  # once summed away.
  #
  # Vote-type columns are SUMMED with the total; per-candidate facts (swing,
  # ballot position, elected) are taken as the first value, since the AEC file
  # is already one row per candidate per division.
  vt <- intersect(c("OrdinaryVotes", "AbsentVotes", "ProvisionalVotes",
                    "PrePollVotes", "PostalVotes"), names(d))
  for (v in vt) d[, (v) := as.numeric(get(v))]
  # 2004 carries SittingMemberFl instead of Elected (see
  # scripts/parse_transfers_fed.R). The winners for that year come from the
  # commission's own winners file, which the transfer parser writes, rather
  # than being re-derived here -- one derivation, in one place.
  if (!"Elected" %in% names(d)) {
    # The AEC's own two-candidate-preferred file names the winning CANDIDATE,
    # so the winner is read from it rather than guessed. aec-fed-winners.csv
    # carries the winning party CLASS, not the candidate, and cannot serve.
    tcpf <- file.path("external", "reference", "aec", sprintf("fed%d-tcp.csv", y))
    if (!file.exists(tcpf)) {
      stop("Federal ", y, " has no Elected column and ", tcpf, " is absent. ",
           "Run scripts/fetch_preferences_fed.R first.")
    }
    tcp <- data.table::fread(tcpf, skip = 1L, showProgress = FALSE)
    data.table::setnames(tcp, make.names(names(tcp)))
    tcp[, tv := suppressWarnings(as.numeric(TotalVotes))]
    tw <- tcp[, .SD[which.max(tv)], by = DivisionNm][, .(DivisionNm, .wid = CandidateID)]
    d <- merge(d, tw, by = "DivisionNm", all.x = TRUE)
    d[, Elected := ifelse(!is.na(.wid) & CandidateID == .wid, "Y", "N")][, .wid := NULL]
    n_win <- uniqueN(d[Elected == "Y", DivisionNm])
    cat(sprintf("BC0  fed%d: `elected` DERIVED from the AEC two-candidate file (this year has no Elected column); %d of %d divisions have a winner
",
                y, n_win, uniqueN(d$DivisionNm)))
    if (n_win != uniqueN(d$DivisionNm)) {
      stop("fed", y, ": only ", n_win, " of ", uniqueN(d$DivisionNm),
           " divisions matched a two-candidate winner.")
    }
  }
  d <- d[, c(list(votes = sum(as.numeric(TotalVotes)),
                  elected = any(toupper(as.character(Elected)) %in% c("Y", "TRUE")),
                  historic_elected = if ("HistoricElected" %in% names(.SD))
                    any(toupper(as.character(.SD$HistoricElected)) %in% c("Y", "TRUE")) else NA,
                  swing = if ("Swing" %in% names(.SD))
                    suppressWarnings(as.numeric(.SD$Swing))[1] else NA_real_,
                  ballot_position = if ("BallotPosition" %in% names(.SD))
                    suppressWarnings(as.integer(.SD$BallotPosition))[1] else NA_integer_,
                  party_ab = if ("PartyAb" %in% names(.SD))
                    as.character(.SD$PartyAb)[1] else NA_character_,
                  # STATE. Needed to scope a Google Trends query to the seat's
                  # own state -- a local candidate's volume divided by national
                  # traffic falls under Google's publishing threshold. Dropped
                  # in the first version of this file; the FIFTH column today
                  # whose loss cost something.
                  state = if ("StateAb" %in% names(.SD))
                    as.character(.SD$StateAb)[1] else NA_character_),
             lapply(setNames(vt, tolower(sub("Votes$", "", vt))),
                    function(v) sum(.SD[[v]]))),
         by = .(seat = DivisionNm, surname = Surname, given = GivenNm,
                party_raw = PartyNm), .SDcols = names(d)]
  # PASS THE CODE, not just the name. The AEC ships PartyNm as a full name in
  # most years and as a bare abbreviation in some -- "LNP" and "A.L.P." both
  # appear -- and no NAME rule in classify_party() matches a bare abbreviation,
  # so both fell through to OTH. That put 16 Queensland LNP winners and Marion
  # Scrymgour into the minor-party bucket, and any question of the form "what
  # did the non-majors poll here last time" then read the Coalition's or
  # Labor's vote as a minor's. Lingiari 2022 is the worked example: Scrymgour's
  # 36.6% became a prior non-major vote, and a genuine minor candidate on 2.9%
  # inherited it in 2025 -- a 33.7-point error that dominated a calibration
  # band and was read as a modelling failure.
  #
  # The code path already classified both correctly. This is the same fault the
  # WA builder carries a comment about at line ~261, in a different builder.
  d[, `:=`(party = classify_party(party_raw, party_ab),
           election = sprintf("fed%d", y), region = "fed", year = y)]
  parts[[sprintf("fed%d", y)]] <- d
  cat(sprintf("BC1  fed%d: %d candidates in %d seats\n", y, nrow(d), uniqueN(d$seat)))
}

# ---- SOUTH AUSTRALIA 2018, 2022, 2026 ---------------------------------------
# ECSA publishes two files per election: a profile carrying districtName and,
# per candidate, candidateId + candidateName + partyName; and a results file
# carrying per-candidate vote counts keyed by the SAME candidateId.
#
# JOIN ON candidateId, NOT on district order. The profile has no districtId and
# the results file has no districtName, so pairing them positionally would be an
# unchecked assumption about two independently-generated files being in the same
# order -- and if it were ever wrong it would attach real votes to the wrong
# candidate silently. The candidateId join needs no such assumption, and the
# coverage assertion below catches it if the ids ever stop lining up.
suppressMessages(library(jsonlite))
ECSA <- file.path("external", "reference", "ecsa")
sa_files <- list(
  list(year = 2018, prof = "ha-2018-03-17.json", res = NA_character_),
  list(year = 2022, prof = "ha-2022-03-19.json", res = "ha-change-2022-03-19.json"),
  list(year = 2026, prof = "ha-2026-03-21.json", res = "ha-change-2026-03-21.json"))

for (E in sa_files) {
  pf <- file.path(ECSA, E$prof)
  # A ZERO-BYTE FILE IS NOT A MISSING FILE, and file.exists() cannot tell them
  # apart. ha-2018-03-17.json is 0 bytes on this machine -- a download that
  # failed and was never noticed. Check the size and say which of the two
  # problems it is: "missing" sends you to the fetcher, "empty" to the download.
  if (!file.exists(pf)) { cat(sprintf("BC2  sa%d: MISSING %s\n", E$year, pf)); next }
  if (file.info(pf)$size < 1000) {
    cat(sprintf("BC2  sa%d: %s is %d bytes -- failed download; REFETCH NEEDED\n",
                E$year, basename(pf), file.info(pf)$size)); next
  }
  prof <- tryCatch(fromJSON(pf, simplifyVector = FALSE), error = function(e) {
    cat(sprintf("BC2  sa%d: %s failed to parse (%s); REFETCH NEEDED\n",
                E$year, basename(pf), conditionMessage(e))); NULL })
  if (is.null(prof)) next
  cand <- rbindlist(lapply(prof$districts, function(d)
    rbindlist(lapply(d$candidates, function(c) data.table(
      seat = d$districtName,
      cand_id = c$candidateId %||% NA_integer_,
      name = c$candidateName %||% NA_character_,
      party_raw = c$partyName %||% "Independent")), fill = TRUE)), fill = TRUE)
  if (is.na(E$res)) {
    cat(sprintf("BC2  sa%d: profile has %d candidates but NO results file on disk; skipped\n",
                E$year, nrow(cand)))
    next
  }
  rf <- file.path(ECSA, E$res)
  if (!file.exists(rf)) { cat(sprintf("BC2  sa%d: MISSING %s\n", E$year, rf)); next }
  res <- fromJSON(rf, simplifyVector = FALSE)
  # candidateId is NUMBERED WITHIN A DISTRICT, not globally: 240 candidates
  # carry only 9 distinct ids. Joining on it alone produced a 9,580-row
  # cartesian blow-up. The results file's `districtId` is the district NAME, so
  # (seat, candidateId) is a real key and no ordering assumption is needed.
  # ABSENT VOTES ARE A SEPARATE LIST in the 2026 file (district `absentOrdinary`: polling-day and early-voting absent
  # declarations), NOT inside a candidate's `declarationVotes`; 2022 has no such list (its absent votes are in
  # declarationVotes). Leaving it out dropped 138,549 votes (12%) from every sa2026 share, total 980,713 against the
  # booth file's 1,116,641, and moved seat shares by up to 2.2 points (Schubert). Found 2026-11-01.
  # A REVERSED DUPLICATE: Cheltenham's list holds batch 2 (1,548) repeating batch 1, then batches 3 and 4 with formal
  # totals -1,547 and -1 and NO candidate votes. Summing candidate votes kept the duplicate (+1,548 against the booth
  # file). When a district's negative-total batches carry no candidate votes, drop the latest positive batch whose
  # formal total equals the reversal (BC2r). Black (+26, a repeated batch with no reversal) and Newland (+1,047, not in
  # the absent list) stay untraced. Found 2026-11-01.
  absent_of <- function(d) {
    bl <- d$absentOrdinary %||% list()
    fv <- vapply(bl, function(t) as.numeric(t$formalVotes %||% 0), 0)
    cs <- vapply(bl, function(t) sum(vapply(t$candidateVotes %||% list(), function(cv) as.numeric(cv$votes %||% 0), 0)), 0)
    rev_total <- -sum(fv[fv < 0 & cs == 0])
    if (rev_total > 0) {
      hit <- rev(which(fv == rev_total & cs == rev_total))[1]
      if (!is.na(hit)) {
        cat(sprintf("BC2r %s: dropped absent batch '%s' (%s votes), reversed by negative batches with no candidate votes\n",
                    d$districtId %||% "?", bl[[hit]]$absentOrdinaryType %||% "?", format(rev_total, big.mark = ",")))
        bl <- bl[-hit]
      } else {
        cat(sprintf("BC2r! %s: negative absent batches reverse %s votes but no batch matches that total; nothing dropped\n",
                    d$districtId %||% "?", format(rev_total, big.mark = ",")))
      }
    }
    a <- unlist(lapply(bl, function(t) lapply(t$candidateVotes %||% list(), function(cv)
      stats::setNames(as.numeric(cv$votes %||% 0), as.character(cv$candidateId)))))
    if (!length(a)) return(numeric(0))
    tapply(a, names(a), sum)
  }
  vt <- rbindlist(lapply(res$districts, function(d) {
    ab <- absent_of(d)
    rbindlist(lapply(d$candidates, function(c) data.table(
      seat = d$districtId %||% NA_character_,
      cand_id = c$candidateId %||% NA_integer_,
      votes = (c$ordinaryVotes %||% 0) + (c$declarationVotes %||% 0) +
        (if (as.character(c$candidateId) %in% names(ab)) ab[[as.character(c$candidateId)]] else 0))), fill = TRUE)
  }), fill = TRUE)
  cat(sprintf("BC2a sa%d: absent-vote list adds %s votes (total now %s)\n", E$year,
              format(sum(unlist(lapply(res$districts, absent_of))), big.mark = ","), format(sum(vt$votes), big.mark = ",")))
  if (anyDuplicated(vt[, .(seat, cand_id)]))
    stop(sprintf("sa%d: (seat, candidateId) is not unique in the results file", E$year))
  m <- merge(cand, vt, by = c("seat", "cand_id"), all.x = TRUE)
  hit <- sum(!is.na(m$votes))
  # A silent partial join here would understate every share in the seats that
  # missed, so require near-total coverage rather than reporting a mean over
  # whatever matched.
  if (hit < 0.98 * nrow(m))
    stop(sprintf("sa%d: candidateId join covered only %d of %d candidates",
                 E$year, hit, nrow(m)))
  m <- m[!is.na(votes)]
  m[, `:=`(party = classify_party(party_raw, NULL), surname = NA_character_,
           given = NA_character_, elected = NA,
           election = sprintf("sa%d", E$year), region = "sa", year = E$year)]
  parts[[sprintf("sa%d", E$year)]] <- m[, .(seat, surname, given, party_raw,
                                            votes, elected, party, election,
                                            region, year, name)]
  cat(sprintf("BC2  sa%d: %d candidates in %d seats\n", E$year, nrow(m), uniqueN(m$seat)))
}

# ---- SOUTH AUSTRALIA 2018 (Wikipedia, not ECSA) ------------------------------
# ECSA never served a results file for 2018 (its API answers with an empty body
# and ha-2018-03-17.json above is a 0-byte failed download), so the join-on-
# candidateId path above always skips this year. scripts/fetch_preferences_sa2018.R
# reads Wikipedia's own "Election box" tables instead -- already candidate-level,
# already checked against external/aus-polling-analyser's eventual-results.csv --
# so this is a separate block, not a branch of the loop above, the same
# reasoning as the qld2017 block below being separate from the qld2020/2024 loop.
sa18f <- file.path(election_data_path(), "wikipedia-2018-sa-firstprefs.csv")
if (!file.exists(sa18f)) {
  cat(sprintf("BC2b sa2018: MISSING %s -- run scripts/fetch_preferences_sa2018.R\n", sa18f))
} else {
  sa18 <- fread(sa18f, showProgress = FALSE)
  if (sa18[is.na(votes), .N])
    stop("sa2018: ", sa18[is.na(votes), .N], " candidates have no vote count")
  if (uniqueN(sa18$seat) != 47L)
    stop("sa2018: parsed ", uniqueN(sa18$seat), " seats, not 47")
  # PARSE surname AND given RATHER THAN LEAVING THEM NA.
  #
  # They were hardcoded to NA_character_, which pushed every consumer onto the
  # combined `name` field -- and sa2018's `name` is the ONE field in the corpus
  # stored in natural "Given Surname" order, because it comes from Wikipedia
  # prose rather than a commission extract. `surname_of()` falls back to the
  # LEADING token when there is no comma, which is correct for "SANDERSON,
  # Rachel" and for "SANDERSON Rachel", and takes the GIVEN name for
  # "Rachel Sanderson".
  #
  # So every sa2018 surname was silently read as a first name, and
  # candidate_returns("sa2018", "sa2022") matched 0 of 219 candidates. Nothing
  # downstream could show it: the call returned 219 rows all marked
  # same = FALSE, which reads as "no South Australian candidate re-stood in
  # 2022" -- a sentence that could have been true. Same shape as the Victorian
  # seat-case bug this file's sibling records, which reported that no Victorian
  # candidate had ever re-stood.
  #
  # The cost was that sa2022 could never be an MP-slope target (no returning
  # non-majors => no panel rows), so the SA harness refused to run that pair at
  # all, and sa2022 sat outside the model while still being scored.
  #
  # 61 of 264 names also carry raw wiki markup -- "[[Rachel Sanderson]]" and
  # the piped "[[Robert Simms (politician)|Robert Simms]]" -- stripped here,
  # display half kept. Audited across the corpus: sa2018 is the only election
  # affected.
  .wiki <- function(x) {
    x <- as.character(x)
    x <- gsub("\\[\\[([^]|]*)\\|([^]]*)\\]\\]", "\\2", x)  # [[Target|Display]] -> Display
    x <- gsub("\\[\\[|\\]\\]", "", x)                       # [[Plain]]          -> Plain
    trimws(gsub("[[:space:]]+", " ", x))
  }
  .n_wiki <- sum(grepl("[[", sa18$name, fixed = TRUE))
  .clean <- .wiki(sa18$name)
  # Natural order: first token is the given name, the REST is the surname.
  # "the rest" rather than "the last token" so a two-word surname survives --
  # "Dominic Wy Kanak" keeps "Wy Kanak", which normalises to the same key as
  # sa2022's "WY KANAK, Dominic". The failure mode it accepts instead is a
  # middle name ("John Paul Smith"), which Wikipedia election boxes rarely
  # carry. The match rate is asserted below rather than assumed.
  .tok <- strsplit(.clean, " ", fixed = TRUE)
  .giv <- vapply(.tok, function(p) if (length(p)) p[1] else NA_character_, character(1))
  .sur <- vapply(.tok, function(p) if (length(p) > 1)
                   paste(p[-1], collapse = " ") else NA_character_, character(1))
  sa18[, `:=`(name = .clean, surname = .sur, given = .giv, elected = NA,
             party = classify_party(party_raw), election = "sa2018",
             region = "sa", year = 2018L)]
  cat(sprintf("BC2b sa2018: parsed %d surnames and %d given names from `name`; %d carried wiki markup\n",
              sum(!is.na(.sur)), sum(!is.na(.giv)), .n_wiki))
  # A name that yields no surname is a parse failure, not a person with one
  # name -- fail rather than write an NA that reads as "not applicable".
  #
  # NAME THE ROWS, DO NOT JUST COUNT THEM. The first version of this check
  # printed only a count and stopped above 5, which let up to five candidates
  # fail to parse with nothing on screen saying who -- the same "a count is not
  # an identity" mistake that fit_mp_slope.R's MP0p! guard exists to fix, in the
  # very commit that fixes it. Caught by the review gate.
  #
  # The tolerance stays above zero rather than at zero because a genuine mononym
  # is possible in a candidate field, and stopping the whole corpus build on one
  # would be worse than surfacing it. But every failure is now printed, so a
  # partial failure cannot be silent -- which is the property that actually
  # matters. Today the count is 0 of 264.
  .bad <- which(is.na(.sur))
  if (length(.bad)) {
    cat(sprintf("BC2b! sa2018: %d name(s) produced no surname -- printed in full, none may pass unseen:\n",
                length(.bad)))
    print(sa18[.bad, .(seat, name)])
  }
  if (length(.bad) > 5)
    stop("sa2018: ", length(.bad), " names produced no surname -- check the wiki strip")

  # ASSERT THE MATCH RATE, because a WRONG surname is the dangerous failure and
  # the NA count above cannot see it.
  #
  # The original bug produced 264 perfectly well-formed surnames that were all
  # the wrong field, and every count-based check passed. A name arriving as
  # "Rachel Sanderson (Liberal)" or from an unclosed "[[..." link would do the
  # same thing again: non-NA, non-empty, silently unmatchable against sa2022.
  #
  # The only thing that distinguishes a right parse from a well-formed wrong one
  # is whether the surnames actually MATCH the next election. A wrong parse gives
  # ~0%, which is what we had.
  #
  # Tested against three deliberately broken inputs before being trusted:
  #   correct parse, as stored                      35.5%  guard quiet
  #   surname taken as the leading token (the bug)    1.7%  guard FIRES
  #   surname with a trailing "(Liberal)" glued on    0.0%  guard FIRES
  #
  # WHAT IT DOES NOT CATCH, stated because a guard oversold is worse than none:
  # a PARTIAL corruption. If 61 of 264 names broke, the other 203 still match and
  # the rate stays near 35%, well clear of the floor. This is a tripwire for a
  # WHOLESALE parse failure -- the failure that actually happened -- not a
  # per-row validator.
  #
  # The floor is 5%, not the 15-26% cross-pair band R/candidate_returns.R
  # records, because this measures a different quantity (share of sa2022
  # surnames seen anywhere in sa2018, not the returning-candidate rate) and a
  # tripwire should sit far from the healthy value, not just below it.
  # Review gate.
  .s22 <- parts[["sa2022"]]
  if (!is.null(.s22) && nrow(.s22)) {
    .k18 <- unique(tolower(gsub("[^A-Za-z]", "", .sur)))
    # rep(), not a bare NA_character_. surname_of() opens with
    # ifelse(is.na(surname), "", surname), and ifelse() returns a result the
    # length of its CONDITION -- so a length-1 NA collapsed 240 names to one and
    # the check reported "100.0% (1 of 1)" and passed. A guard that reports
    # perfect health because it is measuring nothing, which is the exact family
    # of bug this whole block exists to prevent. Caught by reading the printed
    # number rather than the exit code.
    .k22 <- unique(surname_of(rep(NA_character_, nrow(.s22)), .s22$name))
    .k18 <- .k18[nzchar(.k18)]; .k22 <- .k22[nzchar(.k22)]
    .rate <- if (length(.k22)) length(intersect(.k18, .k22)) / length(.k22) else NA_real_
    cat(sprintf("BC2b sa2018->sa2022 surname overlap: %.1f%% (%d of %d sa2022 surnames seen in sa2018)\n",
                100 * .rate, length(intersect(.k18, .k22)), length(.k22)))
    if (!is.finite(.rate) || .rate < 0.05)
      stop("sa2018: surname overlap with sa2022 is ", round(100 * .rate, 1),
           "% -- at or near zero means the names are parsed into the wrong field, ",
           "which is the bug this block exists to fix, not a real absence of returning candidates")
  } else {
    cat("BC2b! sa2022 not built yet -- cannot check the sa2018 surname parse against it\n")
  }
  parts[["sa2018"]] <- sa18[, .(seat, surname, given, party_raw, votes, elected,
                                party, election, region, year, name)]
  cat(sprintf("BC2b sa2018: %d candidates in %d seats\n", nrow(sa18), uniqueN(sa18$seat)))
}

# ---- SOUTH AUSTRALIA 2010 and 2014 (ECSA past-results pages, 2026-10-13) --------
# Candidate-level files built by scripts/build_sa_2010_2014_results.R (the shared
# external/elections/ecsa-20{10,14}-sa-firstprefs-tcp.csv are long-format, party-code
# only and incomplete; that script completes and classifies them). Names are ECSA's own:
# 2010 "SURNAME, Given" (comma), 2014 "SURNAME Given" (no comma, ALL-CAPS surname) --
# neither is sa2018's given-first form, and .key()/surname_of() read both. Leave
# surname/given NA like sa2022 so every consumer reads the combined `name`.
for (.y in c(2006L, 2010L, 2014L)) {
  .f <- file.path("external", "reference", "ecsa", "sa-backtest", sprintf("ecsa-%d-sa-candidates.csv", .y))
  if (!file.exists(.f)) { cat(sprintf("BC2c sa%d: MISSING %s -- run scripts/build_sa_2010_2014_results.R\n", .y, .f)); next }
  .d <- fread(.f, showProgress = FALSE)
  if (uniqueN(.d$seat) != 47L) stop(sprintf("sa%d: %d seats in %s, not 47", .y, uniqueN(.d$seat), .f))
  if (anyNA(.d$votes) || anyDuplicated(.d[, .(seat, name)])) stop(sprintf("sa%d: missing votes or duplicate candidate in %s", .y, .f))
  # sa2006 names are "SURNAME, INITIALS" (a fourth format, see build_sa_2010_2014_results.R).
  # A sitting member re-standing under the ballot's PREFERRED name changes the first initial
  # (Such RB -> Bob, Thompson MG -> Gay, Koutsantonis A -> Tom), which the surname + first
  # initial key reads as a different person. So for each 2006 WINNER whose surname is the only
  # one of that spelling in the same seat's 2010 field, with a different first initial, the 2010
  # given name's initial is put first. Identity resolution of a sitting member, not an outcome.
  if (.y == 2006L) {
    .f10 <- file.path("external", "reference", "ecsa", "sa-backtest", "ecsa-2010-sa-candidates.csv")
    .w6 <- fread(file.path("external", "reference", "ecsa", "sa-backtest", "ecsa-2006-sa-winners.csv"), showProgress = FALSE)
    if (file.exists(.f10)) {
      .c10 <- fread(.f10, showProgress = FALSE)
      .sn <- function(x) tolower(gsub("[^A-Za-z]", "", sub(",.*$", "", x)))
      .in <- function(x) toupper(substr(gsub("[^A-Za-z]", "", sub("^[^,]*,", "", x)), 1, 1))
      .top <- .d[order(.d$seat, -.d$votes)]
      .top <- merge(.top, .w6[, .(seat, winner)], by = "seat")[party == winner]
      .top <- .top[!duplicated(seat)]
      .fix <- character(0)
      for (.i in seq_len(nrow(.top))) {
        .s <- .top$seat[.i]; .cc <- .c10[.c10$seat == .s, ]
        .m <- .cc[.sn(.cc$name) == .sn(.top$name[.i]), ]
        if (nrow(.m) == 1L && .in(.m$name) != .in(.top$name[.i])) {
          .old <- .top$name[.i]
          .ini <- trimws(sub("^[^,]*,", "", .old))
          .new <- sprintf("%s, %s%s", sub(",.*$", "", .old), .in(.m$name), sub(.in(.m$name), "", .ini, fixed = TRUE))
          .d[.d$seat == .s & .d$name == .old, "name" := .new]
          .fix <- c(.fix, sprintf("%s -> %s (2010: %s)", .old, .new, .m$name))
        }
      }
      cat(sprintf("BC2e sa2006: %d sitting member(s) re-stood under a different first initial; initials reordered: %s\n",
                  length(.fix), paste(.fix, collapse = "; ")))
    }
  }
  .d[, `:=`(surname = NA_character_, given = NA_character_, elected = NA,
            election = sprintf("sa%d", .y), region = "sa", year = .y)]
  parts[[sprintf("sa%d", .y)]] <- .d[, .(seat, surname, given, party_raw, votes, elected,
                                         party, election, region, year, name)]
  cat(sprintf("BC2c sa%d: %d candidates in %d seats\n", .y, nrow(.d), uniqueN(.d$seat)))
}
# RETURNER CHECK for the sa2006 -> sa2010 name bridge ("SURNAME, INITIALS" vs "SURNAME, Given"):
# how many sa2006 WINNERS' surnames recur among sa2010 candidates (the real count of sitting MPs
# who re-contested, up to namesakes), against how many the production person key actually joins.
if (all(c("sa2006", "sa2010") %in% names(parts))) {
  .w6 <- fread(file.path("external", "reference", "ecsa", "sa-backtest", "ecsa-2006-sa-winners.csv"), showProgress = FALSE)
  .p6 <- parts[["sa2006"]]; .p10 <- parts[["sa2010"]]
  .k <- function(d, rule) match_key(surname_of(rep(NA_character_, nrow(d)), d$name), given_of(rep(NA_character_, nrow(d)), d$name), rule)
  .win6 <- .p6[.p6$votes > 0, ]
  .win6 <- .win6[order(.win6$seat, -.win6$votes), ]
  .win6 <- .win6[!duplicated(paste(.win6$seat, .win6$party)), ]
  .win6 <- merge(.win6, .w6[, .(seat, winner)], by = "seat")
  .win6 <- .win6[.win6$party == .win6$winner, ]
  .win6 <- .win6[!duplicated(.win6$seat), ]
  .s_hit <- .k(.win6, "surname") %in% .k(.p10, "surname")
  .i_hit <- .k(.win6, "initial") %in% .k(.p10, "initial")
  cat(sprintf("BC2d sa2006 -> sa2010: %d sitting members' surnames recur among the 2010 candidates (the real re-contesting count, up to namesakes); the surname+first-initial key joins %d of them\n",
              sum(.s_hit), sum(.i_hit)))
  if (sum(.s_hit) > sum(.i_hit))
    cat(sprintf("BC2d! initial key misses (nickname or preferred-name initial): %s\n",
                paste(.win6$name[.s_hit & !.i_hit], collapse = "; ")))
}

# ---- NEW SOUTH WALES 2019, 2023 ---------------------------------------------
# The NSWEC workbook's "Data" sheet is one row per candidate PER VENUE, so it
# must be aggregated to candidate level. Informal rows carry no candidate and
# are dropped before aggregating -- leaving them in would inflate every seat's
# denominator and understate every share.
NSWD <- file.path("external", "reference", "nsw")
# 2015 added 2026-09-07 from the NSWEC's archived tally room
# (pastvtr.elections.nsw.gov.au/SGE2015/data/la/state/), which serves the same
# workbook in the same shape -- two sheets, Pivot and Data, verified identical
# in structure to 2019 before wiring. It makes nsw2019 a forecastable target
# rather than only a prior.
nsw_files <- list(list(year = 2015, f = "sge2015-la-final-votes.xlsx"),
                  list(year = 2019, f = "sge2019-la-final-votes.xlsx"),
                  list(year = 2023, f = "sge2023-la-final-votes.xlsx"))
for (E in nsw_files) {
  fp <- file.path(NSWD, E$f)
  if (!file.exists(fp) || file.info(fp)$size < 1000) {
    cat(sprintf("BC3  nsw%d: MISSING or empty %s\n", E$year, E$f)); next
  }
  if (!requireNamespace("readxl", quietly = TRUE)) {
    cat("BC3  nsw: readxl not installed; skipped\n"); break
  }
  d <- as.data.table(readxl::read_excel(fp, sheet = "Data"))
  setnames(d, trimws(names(d)))
  need <- c("District", "Candidate Ballot Name", "Party Name", "Final FP Votes")
  miss <- setdiff(need, names(d))
  if (length(miss)) {
    cat(sprintf("BC3  nsw%d: lacks %s\n", E$year, paste(miss, collapse = ", "))); next
  }
  if ("Formal/Informal" %in% names(d)) d <- d[grepl("^Formal", `Formal/Informal`)]
  d <- d[!is.na(`Candidate Ballot Name`) & `Candidate Ballot Name` != ""]
  agg <- d[, .(votes = sum(as.numeric(`Final FP Votes`), na.rm = TRUE)),
           by = .(seat = District, name = `Candidate Ballot Name`,
                  party_raw = `Party Name`)]
  # An unaffiliated candidate has an empty party in this file, which
  # classify_party() would not read as independent.
  agg[is.na(party_raw) | party_raw == "", party_raw := "Independent"]
  agg[, `:=`(party = classify_party(party_raw, NULL), surname = NA_character_,
             given = NA_character_, elected = NA,
             election = sprintf("nsw%d", E$year), region = "nsw", year = E$year)]
  parts[[sprintf("nsw%d", E$year)]] <- agg
  cat(sprintf("BC3  nsw%d: %d candidates in %d seats\n", E$year, nrow(agg),
              uniqueN(agg$seat)))
}

# ---- NEW SOUTH WALES 2011 (added 2026-10-13, coverage program) ---------------
# Previous election of the new nsw2015 pair. Source: the NSWEC tally-room pages parsed by
# scripts/parse_booths_nsw2011.py (candidate totals validated against the Grand Total rows) plus
# nswec-2011-nsw-candidates.csv ("SURNAME Given" names, 92 districts). Penrith is absent from that
# file and comes from the parser's supplement (surname only). `class` is already a classify_party()
# class. Names are "SURNAME Given", the same form as nsw2015 above.
.n11 <- file.path(election_data_path(), "nswec-2011-nsw-candidates.csv")
.n11s <- file.path(election_data_path(), "nswec-2011-nsw-candidates-supplement.csv")
if (file.exists(.n11) && file.exists(.n11s)) {
  n11 <- fread(.n11, showProgress = FALSE)
  n11s <- fread(.n11s, showProgress = FALSE)
  n11 <- rbind(n11[, .(seat, name = candidate, party_raw = ifelse(nzchar(party), party, "Independent"),
                       votes = as.numeric(first_pref), party = class)],
               n11s[, .(seat, name = candidate, party_raw = party_code, votes = as.numeric(first_pref),
                        party = class)])
  n11[, `:=`(surname = NA_character_, given = NA_character_, elected = NA,
             election = "nsw2011", region = "nsw", year = 2011)]
  parts[["nsw2011"]] <- n11
  cat(sprintf("BC3  nsw2011: %d candidates in %d seats\n", nrow(n11), uniqueN(n11$seat)))
} else cat("BC3  nsw2011: candidate file or Penrith supplement MISSING (run scripts/parse_booths_nsw2011.py)\n")

# ---- NEW SOUTH WALES 2007 (added 2026-10-13) --------------------------------
# Previous election of the new nsw2011 pair. No NSWEC source is scriptable; scripts/parse_nsw2007.py builds the file from
# Antony Green's ABC final pages (web.archive.org captures), cross-checked vote-for-vote against Wikipedia. Names are
# converted to "SURNAME Given" (last token = surname; multi-word surnames may be split wrongly). `class` is already a
# classify_party() class.
.n07 <- file.path(election_data_path(), "nswec-2007-nsw-candidates.csv")
if (file.exists(.n07)) {
  n07 <- fread(.n07, showProgress = FALSE)
  n07 <- n07[, .(seat, name = candidate, party_raw = party_full, votes = as.numeric(first_pref), party = class)]
  n07[, `:=`(surname = NA_character_, given = NA_character_, elected = NA,
             election = "nsw2007", region = "nsw", year = 2007)]
  parts[["nsw2007"]] <- n07
  cat(sprintf("BC3  nsw2007: %d candidates in %d seats\n", nrow(n07), uniqueN(n07$seat)))
} else cat("BC3  nsw2007: candidate file MISSING (run scripts/parse_nsw2007.py)\n")

# ---- VICTORIA 2022 ----------------------------------------------------------
# Already extracted to candidate level by an earlier fetch.
vf <- file.path(election_data_path(), "vec-2022-vic-candidates.csv")
if (file.exists(vf)) {
  v <- fread(vf, showProgress = FALSE)
  if (all(c("seat", "cand", "party", "fp_votes") %in% names(v))) {
    # `party` here is ALREADY a classify_party() class, not a raw party name.
    # Re-classifying it would be a second pass over its own output; harmless for
    # most values but not something to rely on silently. The VEC's own name
    # arrives as `party_raw` since 2026-09-28 (fetch_preferences_vic.R); a file
    # from before that falls back to the class, and says so.
    if (!"party_raw" %in% names(v)) {
      cat("BC4! vic2022 candidate file has no party_raw; minor parties carry only their class. Rerun scripts/fetch_preferences_vic.R.\n")
      v[, party_raw := party]
    }
    v <- v[, .(seat, name = cand, party_raw, votes = as.numeric(fp_votes),
               party = party, surname = NA_character_, given = NA_character_,
               elected = NA, election = "vic2022", region = "vic", year = 2022)]
    parts[["vic2022"]] <- v
    cat(sprintf("BC4  vic2022: %d candidates in %d seats\n", nrow(v), uniqueN(v$seat)))
  } else cat("BC4  vic2022: unexpected columns; skipped\n")
} else cat(sprintf("BC4  vic2022: MISSING %s\n", vf))

# ---- VICTORIA 2006 (added 2026-10-13, coverage program) ----------------------
# Official VEC 2006 first preferences, parsed from the distribution pages by
# scripts/fetch_official_results_2000s.R into vec-2006-vic-candidates.csv
# (seat, candidate "SURNAME, Given", party_code, party_name, fp, class). `class`
# is already a classify_party() class. Previous election of the new vic2010 pair.
vf6 <- file.path(election_data_path(), "vec-2006-vic-candidates.csv")
if (file.exists(vf6)) {
  v6 <- fread(vf6, showProgress = FALSE)
  if (all(c("seat", "candidate", "party_name", "fp", "class") %in% names(v6))) {
    v6 <- v6[, .(seat, name = candidate, party_raw = ifelse(nzchar(party_name), party_name, "Independent"),
                 votes = as.numeric(fp), party = class, surname = NA_character_, given = NA_character_,
                 elected = NA, election = "vic2006", region = "vic", year = 2006)]
    parts[["vic2006"]] <- v6
    cat(sprintf("BC4  vic2006: %d candidates in %d seats\n", nrow(v6), uniqueN(v6$seat)))
  } else cat("BC4! vic2006 candidate file has unexpected columns; skipped\n")
} else cat(sprintf("BC4  vic2006: MISSING %s\n", vf6))

# ---- WESTERN AUSTRALIA 1996-2025 --------------------------------------------
# One JSON per seat per election, already on disk: sg{YEAR}-{CODE}.json, with
# `resultsCandidates` carrying BALLOT_PAPER_NAME, PARTY_AFFILIATION and
# Votes_Counted. Eight elections at ~60 seats each.
#
# Pre-2010 elections are kept even though Google Trends only reaches back to
# 2004 and is thin before ~2008. Whether a candidacy is USABLE for the salience
# signal is a separate filter applied where that signal is built; silently
# dropping elections here would recreate the exact problem this corpus exists to
# fix -- a truncated corpus whose cutoff nobody recorded.
WAEC <- file.path("external", "reference", "waec")
wa_files <- list.files(WAEC, pattern = "^sg[0-9]{4}-[A-Z]+\\.json$")
wa_years <- sort(unique(as.integer(sub("^sg([0-9]{4}).*$", "\\1", wa_files))))
# list.files() on a directory that does not exist returns character(0) without
# complaint, so unlike every other region block this one printed nothing when its
# whole reference tree was absent (CI never populates external/reference/).
if (!length(wa_years))
  cat(sprintf("BC5  wa: no sg<year>-<SEAT>.json files in %s, so no WA election is built\n", WAEC))
for (y in wa_years) {
  ff <- wa_files[grepl(sprintf("^sg%d-", y), wa_files)]
  rows <- list()
  for (f in ff) {
    p <- file.path(WAEC, f)
    if (file.info(p)$size < 500) next
    j <- tryCatch(fromJSON(p, simplifyVector = FALSE), error = function(e) NULL)
    if (is.null(j) || !length(j$resultsCandidates)) next
    sname <- j$toptotals$ELECTORATE_NAME %||% j$currentElectorate$ElectorateName %||% NA_character_
    rows[[f]] <- rbindlist(lapply(j$resultsCandidates, function(c) data.table(
      seat = sname,
      name = c$BALLOT_PAPER_NAME %||% NA_character_,
      ballot_order = as.integer(c$Ballot_Paper_Order %||% NA),
      party_raw = c$PARTY_AFFILIATION %||% "Independent",
      votes = as.numeric(c$Votes_Counted %||% NA))), fill = TRUE)
  }
  if (!length(rows)) { cat(sprintf("BC5  wa%d: no parsable seat files\n", y)); next }
  w <- rbindlist(rows, fill = TRUE)
  w <- w[!is.na(votes) & !is.na(seat)]
  if (!nrow(w)) { cat(sprintf("BC5  wa%d: parsed but no vote rows\n", y)); next }
  w[is.na(party_raw) | party_raw == "", party_raw := "Independent"]
  # WA SUPPLIES ABBREVIATIONS, NOT NAMES: "ALP", "LIB", "GRN", "NAT", "PHON".
  # Passing those as classify_party()'s NAME argument sent every one of them to
  # OTH (~115 "non-major breakouts" per election). Passing them as the
  # ABBREVIATION fixed the majors but still missed any code classify_party()'s
  # code rules do not know: PHO (One Nation 2001, 54 candidates), AC/ACP, CDP,
  # FFP, SFFP, LDP, CEC went to OTH, so wa2001 had no One Nation at all and
  # OTH_RIGHT existed only in wa2025 -- while the per-seat results
  # (fetch_preferences_wa.R) classed the same candidates correctly. Both now go
  # through WA_PARTY (R/wa_party.R, one copy) and classify the full NAME. A code
  # with no WA_PARTY entry falls back to the abbreviation rule and, if that also
  # gives OTH, is printed (BC5!) rather than silently becoming OTH.
  wc <- wa_classify_codes(w$party_raw)
  if (length(wc$unmapped))
    cat(sprintf("BC5! wa%d: party code(s) with no WA_PARTY name and no code rule, left OTH: %s\n",
                y, paste(wc$unmapped, collapse = ", ")))
  w[, `:=`(party = wc$party, surname = NA_character_,
           given = NA_character_, elected = NA,
           election = sprintf("wa%d", y), region = "wa", year = y)]

  # GIVEN NAMES, from the SEPARATE /candidates endpoint (fetch_wa_candidate_names.R
  # -- docs/plans/plan-candidate-level-model.md, D2). /results' resultsCandidates
  # carries BALLOT_PAPER_NAME as surname only ("MOIR"); /candidates' own
  # districtCandidates carries the same field as "SURNAME, Given" for the same
  # seat and ballot position. Matched on (seat, ballot_order), not surname text
  # -- surname alone collides whenever two candidates in one seat share one,
  # which this corpus already treats as a known WA limitation elsewhere
  # (candidate_returns()'s own docs). Ballot order is assigned once per seat per
  # election by the commission and identical across both endpoints.
  cand_files <- list.files(WAEC, pattern = sprintf("^sg%d-[A-Z]+-candidates\\.json$", y))
  gn <- list()
  for (f in cand_files) {
    p <- file.path(WAEC, f)
    if (file.info(p)$size < 200) next
    j <- tryCatch(fromJSON(p, simplifyVector = FALSE), error = function(e) NULL)
    if (is.null(j) || !length(j$districtCandidates)) next
    sname <- j$currentElectorate$ElectorateName %||% NA_character_
    gn[[f]] <- rbindlist(lapply(j$districtCandidates, function(c) {
      bp <- c$BALLOT_PAPER_NAME %||% NA_character_
      parts2 <- if (!is.na(bp) && grepl(",", bp)) trimws(strsplit(bp, ",")[[1]]) else c(bp, NA_character_)
      data.table(seat = sname, ballot_order = as.integer(c$BALLOT_PAPER_ORDER %||% NA),
                surname_cand = parts2[1], given_cand = parts2[2])
    }), fill = TRUE)
  }
  if (length(gn)) {
    G <- rbindlist(gn, fill = TRUE)
    G <- unique(G[!is.na(seat) & !is.na(ballot_order)], by = c("seat", "ballot_order"))
    w <- merge(w, G, by = c("seat", "ballot_order"), all.x = TRUE)
    # Sanity check, not blind trust: only fill given/surname where the two
    # endpoints agree on the surname at that (seat, ballot_order) position --
    # a mismatch means the join key found the wrong candidate, and NA is the
    # correct, honest result there, not a silently wrong name.
    agree <- !is.na(w$surname_cand) & toupper(trimws(w$name)) == toupper(trimws(w$surname_cand))
    w[agree, `:=`(surname = surname_cand, given = given_cand)]
    n_filled <- sum(agree)
    n_mismatch <- sum(!is.na(w$surname_cand) & !agree)
    w[, c("surname_cand", "given_cand") := NULL]
    cat(sprintf("BC5b wa%d: %d/%d candidates matched to a given name (%d ballot-order mismatches, left NA)\n",
                y, n_filled, nrow(w), n_mismatch))
  } else {
    cat(sprintf("BC5b wa%d: no /candidates files found -- run scripts/fetch_wa_candidate_names.R\n", y))
  }

  parts[[sprintf("wa%d", y)]] <- w
  cat(sprintf("BC5  wa%d: %d candidates in %d seats\n", y, nrow(w), uniqueN(w$seat)))
}

# ---- QUEENSLAND 2020, 2024 --------------------------------------------------
# One XML per election. Candidate identity lives under
# district/candidates/candidate (ballotName, party, partyCode); the vote counts
# live in a separate countRound. Joined on ballotName within a district.
#
# TAKE THE OFFICIAL FIRST PREFERENCE COUNT, NOT THE FIRST ROUND. Each district
# carries several countRound nodes and the first is "Unofficial Preliminary
# Count". Reading whichever comes first would silently score the model against
# preliminary numbers, so the round is selected by name and its absence is an
# error rather than a fallback.
ECQ <- file.path("external", "reference", "ecq")
qld_files <- list(list(year = 2020, f = "qld2020.xml"), list(year = 2024, f = "qld2024.xml"))
for (E in qld_files) {
  fp <- file.path(ECQ, E$f)
  if (!file.exists(fp) || file.info(fp)$size < 1000) {
    cat(sprintf("BC6  qld%d: MISSING or empty %s\n", E$year, E$f)); next
  }
  if (!requireNamespace("xml2", quietly = TRUE)) {
    cat("BC6  qld: xml2 not installed; skipped\n"); break
  }
  x <- xml2::read_xml(fp)
  ds <- xml2::xml_find_all(x, "//districts/district")
  rows <- list()
  for (dd in ds) {
    sname <- xml2::xml_attr(dd, "districtName")
    cn <- xml2::xml_find_all(dd, "./candidates/candidate")
    if (!length(cn)) next
    ci <- data.table(
      seat = sname,
      name = xml2::xml_attr(cn, "ballotName"),
      party_raw = xml2::xml_attr(cn, "party"),
      party_ab = xml2::xml_attr(cn, "partyCode"))
    cr <- xml2::xml_find_all(
      dd, "./countRound[@countName='Official First Preference Count']")
    if (!length(cr)) next
    vn <- xml2::xml_find_all(cr[[1]], "./primaryVoteResults/candidate")
    if (!length(vn)) next
    vi <- data.table(
      name = xml2::xml_attr(vn, "ballotName"),
      votes = as.numeric(xml2::xml_text(xml2::xml_find_first(vn, "./count"))))
    if (anyDuplicated(vi$name)) next   # a repeated ballot name cannot be joined
    rows[[sname]] <- merge(ci, vi, by = "name", all.x = TRUE)
  }
  if (!length(rows)) { cat(sprintf("BC6  qld%d: no districts parsed\n", E$year)); next }
  q <- rbindlist(rows, fill = TRUE)
  hit <- sum(!is.na(q$votes))
  if (hit < 0.98 * nrow(q))
    cat(sprintf("BC6  qld%d: WARNING only %d of %d candidates got a vote count\n",
                E$year, hit, nrow(q)))
  q <- q[!is.na(votes)]
  q[is.na(party_raw) | party_raw == "", party_raw := "Independent"]
  q[, `:=`(party = classify_party(party_raw, party_ab), surname = NA_character_,
           given = NA_character_, elected = NA,
           election = sprintf("qld%d", E$year), region = "qld", year = E$year)]
  parts[[sprintf("qld%d", E$year)]] <- q[, .(seat, name, party_raw, votes, party,
                                             surname, given, elected, election,
                                             region, year)]
  cat(sprintf("BC6  qld%d: %d candidates in %d seats\n", E$year, nrow(q), uniqueN(q$seat)))
}

# ---- QUEENSLAND 2017 --------------------------------------------------------
# A SEPARATE BLOCK, not another entry in qld_files, because the 2017 results
# package uses an unrelated schema: the district's name is `name` rather than
# `districtName`, candidates sit directly under `candidates`, and there is no
# countRound element at all. Branching the loop above on year would make it
# read as if the two shapes were similar.
#
# scripts/fetch_preferences_qld2017.R writes this file and explains why "ZZZ"
# is an independent. Same reasoning here: in Queensland a candidate is printed
# with a party only if a registered party endorsed them.
q17f <- file.path(ECQ, "qld2017.xml")
if (!file.exists(q17f) || file.info(q17f)$size < 1e6) {
  cat(sprintf("BC6  qld2017: MISSING or empty %s -- run scripts/fetch_preferences_qld2017.R
",
              q17f))
} else if (!requireNamespace("xml2", quietly = TRUE)) {
  cat("BC6  qld2017: xml2 not installed; skipped
")
} else {
  x17 <- xml2::read_xml(q17f)
  pnodes <- xml2::xml_find_all(x17, "//parties/party")
  P17 <- stats::setNames(xml2::xml_attr(pnodes, "name"), xml2::xml_attr(pnodes, "code"))
  P17[["ZZZ"]] <- "Independent"
  rows17 <- list()
  for (dd in xml2::xml_find_all(x17, "//districts/district")) {
    sname <- xml2::xml_attr(dd, "name")
    decl  <- xml2::xml_attr(dd, "declaredBallotName")
    cn <- xml2::xml_find_all(dd, "./candidates/candidate")
    if (!length(cn)) next
    code <- xml2::xml_attr(cn, "party")
    bal  <- xml2::xml_attr(cn, "ballotName")
    rows17[[sname]] <- data.table(
      seat = sname, name = bal, party_ab = code,
      party_raw = ifelse(code %in% names(P17), unname(P17[code]), NA_character_),
      votes = as.numeric(xml2::xml_text(
        xml2::xml_find_first(cn, "./primaryVotes/count"))),
      elected = !is.na(decl) & bal == decl)
  }
  if (!length(rows17)) {
    cat("BC6  qld2017: no districts parsed
")
  } else {
    q17 <- rbindlist(rows17, fill = TRUE)
    bad17 <- q17[is.na(party_raw), unique(party_ab)]
    if (length(bad17))
      stop("qld2017 party code(s) with no name in the file's own party table: ",
           paste(bad17, collapse = ", "),
           ". Classifying them without a name would silently make them IND.")
    if (q17[is.na(votes), .N])
      stop("qld2017: ", q17[is.na(votes), .N], " candidates have no primary vote count")
    if (uniqueN(q17$seat) != 93L)
      stop("qld2017: parsed ", uniqueN(q17$seat), " districts, not 93")
    if (sum(q17$elected) != 93L)
      stop("qld2017: ", sum(q17$elected), " candidates marked elected, not 93")
    q17[, `:=`(party = classify_party(party_raw, ifelse(party_ab == "ZZZ", "", party_ab)),
               surname = NA_character_, given = NA_character_,
               election = "qld2017", region = "qld", year = 2017L)]
    parts[["qld2017"]] <- q17[, .(seat, name, party_raw, votes, party, surname,
                                  given, elected, election, region, year)]
    cat(sprintf("BC6  qld2017: %d candidates in %d seats
",
                nrow(q17), uniqueN(q17$seat)))
  }
}

# ---- QUEENSLAND 2009, 2012, 2015 ---------------------------------------------------
# Previous elections of the qld2015 and qld2017 pairs. Read from the per-candidate table already
# parsed from the commission's own results file (external/reference/ecq/raw/<year>/candidates.csv:
# ballot name, party code, first-preference votes, and the declared member). ZZZ is an independent,
# as in 2017 above. Party names come from the codes: the 2012 file names Katter's party "The
# Australian Party", which classify_party() files under OTH where every other year files it
# OTH_RIGHT, so the name is written out in full here (same fix as scripts/build_qld_2012_2015_inputs.R).
QLD_CODE_NAME <- c(ALP = "Australian Labor Party", LNP = "Liberal National Party",
                   GRN = "The Greens", ONP = "One Nation", KAP = "Katter's Australian Party",
                   FFP = "Family First Party", PUP = "Palmer United Party", DSQ = "DS4SEQ", ZZZ = "Independent")
for (yq in c(2009L, 2012L, 2015L)) {
  fq <- file.path(ECQ, "raw", yq, "candidates.csv")
  if (!file.exists(fq)) { cat(sprintf("BC6  qld%d: MISSING %s\n", yq, fq)); next }
  cq <- fread(fq, showProgress = FALSE)
  badq <- setdiff(unique(cq$code), names(QLD_CODE_NAME))
  if (length(badq)) stop("qld", yq, " party code(s) with no name: ", paste(badq, collapse = ", "),
                         ". Classifying them without a name would silently make them IND.")
  if (cq[is.na(votes), .N]) stop("qld", yq, ": candidates with no primary vote count")
  if (uniqueN(cq$seat) != 89L) stop("qld", yq, ": parsed ", uniqueN(cq$seat), " districts, not 89")
  if (cq[ballot_name == declared, .N] != 89L) stop("qld", yq, ": declared members not 89")
  cq <- cq[, .(seat, name = ballot_name, party_ab = code, votes = as.numeric(votes),
               elected = ballot_name == declared)]
  cq[, party_raw := unname(QLD_CODE_NAME[party_ab])]
  cq[, `:=`(party = classify_party(party_raw, ifelse(party_ab == "ZZZ", "", party_ab)),
            surname = NA_character_, given = NA_character_,
            election = sprintf("qld%d", yq), region = "qld", year = yq)]
  parts[[sprintf("qld%d", yq)]] <- cq[, .(seat, name, party_raw, votes, party, surname, given,
                                          elected, election, region, year)]
  cat(sprintf("BC6  qld%d: %d candidates in %d seats | classes %s\n", yq, nrow(cq), uniqueN(cq$seat),
              paste(names(table(cq$party)), table(cq$party), sep = "=", collapse = " ")))
}

# ---- VICTORIA 2014, 2018 ----------------------------------------------------
# One HTML page per district, already on disk. Each carries several tables; the
# one wanted has columns Candidate / Party / 1st pref votes.
#
# SELECT THE TABLE BY ITS COLUMN NAMES, NOT BY POSITION. The first-preference
# table sits at index 3 on the pages checked, but a page with an extra banner
# table would shift it, and the neighbouring table is the two-candidate-preferred
# result -- which has the same shape and would parse cleanly as if it were first
# preferences, turning a 63% two-party result into a "63% primary". Position
# indexing would fail silently and plausibly.
VECD <- file.path("external", "reference", "vec")
# 2010 JOINED THIS LOOP rather than getting a parser of its own: the archived
# 2010 result pages are the same site generation as 2014 and 2018 and carry the
# same Candidate / Party / 1st pref votes headers. Only the file NAMING differs
# -- scripts/fetch_preferences_vic2010.R writes "result-AlbertPark.html" where
# the later years use "albertparkdistrict.html" -- so the pattern and the seat
# derivation are per-year and everything else is shared.
VIC_FILES <- list(
  "2010" = list(pat = "^result-.*[.]html$",
                seat = function(f) tolower(sub("[.]html$", "", sub("^result-", "", f)))),
  "2014" = list(pat = "district[.]html$",
                seat = function(f) sub("district[.]html$", "", f)),
  "2018" = list(pat = "district[.]html$",
                seat = function(f) sub("district[.]html$", "", f)))
for (y in c(2010, 2014, 2018)) {
  .vf <- VIC_FILES[[as.character(y)]]
  dir_y <- file.path(VECD, as.character(y))
  if (!dir.exists(dir_y)) { cat(sprintf("BC7  vic%d: no directory\n", y)); next }
  if (!requireNamespace("rvest", quietly = TRUE) ||
      !requireNamespace("xml2", quietly = TRUE)) {
    cat("BC7  vic: rvest/xml2 not installed; skipped\n"); break
  }
  ff <- list.files(dir_y, pattern = .vf$pat)
  rows <- list(); skipped <- 0L
  for (f in ff) {
    p <- file.path(dir_y, f)
    h <- tryCatch(xml2::read_html(p), error = function(e) NULL)
    if (is.null(h)) { skipped <- skipped + 1L; next }
    tb <- tryCatch(rvest::html_table(h, fill = TRUE), error = function(e) list())
    hit <- Filter(function(t) all(c("Candidate", "Party") %in% names(t)) &&
                    any(grepl("1st pref votes", names(t), fixed = TRUE)), tb)
    if (!length(hit)) { skipped <- skipped + 1L; next }
    t <- as.data.table(hit[[1]])
    vcol <- grep("1st pref votes", names(t), fixed = TRUE, value = TRUE)[1]
    t <- t[, .(name = Candidate, party_raw = Party,
               votes = suppressWarnings(as.numeric(gsub("[^0-9]", "", get(vcol)))))]
    t <- t[!is.na(votes) & votes > 0 & name != "" & !is.na(name)]
    if (!nrow(t)) { skipped <- skipped + 1L; next }
    # Seat name from the filename: "albertparkdistrict.html" -> "albertpark".
    # Kept lowercase and unspaced; the corpus is keyed on (election, seat) and
    # nothing here joins to the VEC results files, so inventing a spacing rule
    # would add a matching problem rather than solve one.
    t[, seat := .vf$seat(f)]
    rows[[f]] <- t
  }
  if (!length(rows)) { cat(sprintf("BC7  vic%d: no district tables parsed\n", y)); next }
  v <- rbindlist(rows, fill = TRUE)
  # PROPER SEAT NAMES, resolved from the commission's own first-preference file.
  # These pages are named "albertparkdistrict.html", and this block used to keep
  # the seat as "albertpark" on the reasoning that nothing joined to the VEC
  # results files. That reasoning was true when written and is not true now, and
  # three things were silently failing on it:
  #   * the salience corpus is built from this table, so every Victorian hazard
  #     lookup missed -- vic2014 and vic2018 ran with salience on, a corpus
  #     present, and 0 of 73 and 0 of 88 seats matched;
  #   * remove_transferred_votes() skipped morwell/LNP, which is Russell Northe
  #     carrying his vote from the Nationals to an independent run -- one of the
  #     six worst-scored seats in the whole corpus;
  #   * conditional slopes saw fewer returning candidates than exist.
  # None of it errored. Matched on a normalised key and REFUSED if a seat fails
  # to resolve, because a silent drop here is what caused all three.
  .fp <- file.path(election_data_path(), sprintf("vec-%d-vic-firstprefs.csv", y))
  if (file.exists(.fp)) {
    .key <- function(x) tolower(gsub("[^A-Za-z]", "", x))
    .proper <- unique(fread(.fp, showProgress = FALSE)$seat)
    .map <- stats::setNames(.proper, .key(.proper))
    .want <- .key(v$seat)
    .miss <- unique(v$seat[!.want %in% names(.map)])
    if (length(.miss)) {
      stop("vic", y, ": ", length(.miss), " seat(s) from the district pages have ",
           "no match in ", basename(.fp), ": ",
           paste(utils::head(.miss, 6), collapse = ", "),
           ". A silent drop here disables salience and the personal-vote ",
           "transfer for those seats.")
    }
    v[, seat := unname(.map[.key(seat)])]
    cat(sprintf("BC7  vic%d: seat names resolved to the commission's spelling (%d seats)
",
                y, uniqueN(v$seat)))
  } else {
    # SAME CONSEQUENCE AS THE PARTIAL-MISMATCH CASE ABOVE, so it gets the
    # same stop() rather than a warning execution continues past. A `cat()`
    # here used to be the whole guard for "reference file entirely absent,"
    # which is the identical downstream failure (salience 0-match, a missed
    # personal-vote transfer, an undercounted conditional slope) reached by
    # a different door than the one this block was written to close.
    stop("vic", y, ": ", basename(.fp), " is absent, so seat names would stay ",
         "in the page-slug form. A silent drop here disables salience and the ",
         "personal-vote transfer for every seat this election.")
  }
  v[is.na(party_raw) | party_raw == "", party_raw := "Independent"]
  # THE ABBREVIATION AS WELL AS THE NAME, for the reason the WA block above
  # spells out. The 2010 pages write the party as "ALP" where 2014 and 2018
  # write "AUSTRALIAN LABOR PARTY", and no NAME rule in classify_party() matches
  # a bare "ALP" -- so all 88 Victorian Labor candidates of 2010, 1,147,348
  # votes, were classified OTH. Nothing errored and the first-preference file
  # was right, because that one maps the abbreviation through the page's own
  # party note; only the candidate corpus was wrong, which is where the
  # returning-candidate and surge logic reads from. Found 2026-09-07 while
  # diagnosing why Shepparton scored so badly.
  v[, `:=`(party = classify_party(party_raw, party_raw), surname = NA_character_,
           given = NA_character_, elected = NA,
           election = sprintf("vic%d", y), region = "vic", year = y)]
  parts[[sprintf("vic%d", y)]] <- v
  cat(sprintf("BC7  vic%d: %d candidates in %d seats (%d pages skipped)\n",
              y, nrow(v), uniqueN(v$seat), skipped))
}

# ---- NORTHERN TERRITORY 2012-2024 (added 2026-10-13) -------------------------
# Official NTEC first preferences, parsed by scripts/fetch_results_nt.R into
# ntec-<year>-nt-candidates.csv (seat, candidate "Given SURNAME", surname,
# given, party_code, party_name, fp, class, elected, tcp). `class` is already a
# classify_party() class and `elected` comes from the NTEC page's own "elected"
# line (2016-2024) or the results book's Table 4 (2012), so the state winners
# fill below leaves these rows alone. Pairs nt2016, nt2020, nt2024.
for (y in c(2012L, 2016L, 2020L, 2024L)) {
  nf <- file.path(election_data_path(), sprintf("ntec-%d-nt-candidates.csv", y))
  if (!file.exists(nf)) { cat(sprintf("BC4  nt%d: MISSING %s (scripts/fetch_results_nt.R)\n", y, nf)); next }
  nt <- fread(nf, showProgress = FALSE)
  if (!all(c("seat", "candidate", "party_name", "fp", "class", "elected") %in% names(nt))) {
    cat(sprintf("BC4! nt%d candidate file has unexpected columns; skipped\n", y)); next
  }
  nt <- nt[, .(seat, name = candidate, surname = toupper(surname), given, party_raw = party_name,
               votes = as.numeric(fp), party = class, elected = as.logical(elected),
               election = sprintf("nt%d", y), region = "nt", year = y)]
  if (any(nt[, sum(elected), by = seat]$V1 != 1L)) stop("BC4! nt", y, ": a division without exactly one winner")
  parts[[sprintf("nt%d", y)]] <- nt
  cat(sprintf("BC4  nt%d: %d candidates in %d seats\n", y, nrow(nt), uniqueN(nt$seat)))
}

# ---- assemble ---------------------------------------------------------------
if (!length(parts)) stop("no candidacy source produced rows")
C <- rbindlist(parts, fill = TRUE)
C <- .decode_all(C, "merged sources")
# Federal rows carry surname/given; state rows carry a single name field.
if (!"name" %in% names(C)) C[, name := NA_character_]
C[is.na(name), name := trimws(paste(given, surname))]
C[, tot := sum(votes), by = .(election, seat)]
C[, pcv := 100 * votes / tot]

# BREAKOUT, the label the salience gate predicts: >= 20% of first preferences.
# Kept identical to scripts/gate_independent_salience.R so the two corpora are
# comparable; changing it here would silently change what the AUC means.
C[, breakout := pcv >= 20]

# ---- FILL `elected` FOR STATE ROWS ------------------------------------------
# Only the AEC path sets `elected`; every state section hardcoded NA, so all
# 5,511 state candidate rows carried no winner at all. That is not a cosmetic
# gap: it made every state election report ZERO non-major winners, which read as
# a real answer rather than an empty column, and it is what an emergence count
# across NSW, QLD, SA, VIC and WA silently returned on 2026-08-26. Victoria is
# the live target, so a state corpus that cannot say who won is not usable.
#
# The data was on disk the whole time -- one winners file per commission, listed
# in DATA-REGISTRY.md -- carrying seat and an already-classified winning party.
#
# A winner file names a PARTY, not a person, so `elected` goes to the highest-
# polling candidate of the winning class in that seat. That is right except
# where two candidates of one class both stand and the runner-up won, which
# cannot happen under this data: the winning class's top scorer is the one who
# reached the final count. Every seat that does NOT resolve is reported.
WINF <- list(
  sa  = "ecsa-sa-winners.csv", nsw = "nswec-nsw-winners.csv",
  qld = "ecq-qld-winners.csv", wa  = "waec-wa-winners.csv")
WV <- list()
for (rg in names(WINF)) {
  f <- file.path(election_data_path(), WINF[[rg]])
  if (!file.exists(f)) { cat(sprintf("BC7! %s missing, %s winners unfilled\n", WINF[[rg]], rg)); next }
  w <- fread(f, showProgress = FALSE)
  WV[[length(WV) + 1L]] <- w[, .(election, seat, winner)]
}
# Victoria publishes per-election files rather than one combined file.
# 2022 included since 2026-08-27: derived from the VEC's own transfer file by
# scripts/derive_vic2022_winners.R, replacing the 2026-seat-file proxy the
# Victorian harness had been using. Victoria is the live target.
# 2010 added 2026-10-13 (vic2010 pair; the file existed but was never loaded, so
# vic2010 carried no elected flags; loading it also gives vic2014's returners
# their 2010 incumbency).
for (y in c(2010L, 2014L, 2018L, 2022L)) {
  f <- file.path(election_data_path(), sprintf("vec-%d-vic-winners.csv", y))
  if (!file.exists(f)) next
  w <- fread(f, showProgress = FALSE)
  WV[[length(WV) + 1L]] <- w[, .(election = sprintf("vic%d", y), seat, winner)]
}
# vic2006 winners (2026-11-05): no VEC winners file, so each seat's winner is the larger side of its final two in
# vec-2006-vic-tcp-basis.csv (fetch_official_results_2000s.R; `party` is already a classify_party() class). Without
# it all 459 vic2006 rows had `elected` NA and vic2010 got no departed- or sitting-member flags. Checked against the
# 2006 result: ALP 55, LNP 32 (Liberal 23 + Nationals 9), IND 1 (Gippsland East), 88 seats with exactly two rows each.
.t06 <- file.path(election_data_path(), "vec-2006-vic-tcp-basis.csv")
if (file.exists(.t06)) {
  t6 <- fread(.t06, showProgress = FALSE)
  .n2 <- t6[, .N, by = seat]
  if (nrow(.n2) != 88L || any(.n2$N != 2L)) stop("BC7v! vec-2006-vic-tcp-basis.csv: expected 88 seats with two rows each, got ",
                                                 nrow(.n2), " seats, row counts ", paste(unique(.n2$N), collapse = ","))
  .tie <- t6[, list(tie = uniqueN(votes) < 2L), by = seat][tie == TRUE]
  if (nrow(.tie)) stop("BC7v! vic2006 final two tied on votes, no winner: ", paste(.tie$seat, collapse = ", "))
  t6 <- t6[order(seat, -votes)][, .SD[1L], by = seat]
  cat(sprintf("BC7v vic2006 winners from the final two: %s\n",
              paste(sprintf("%s %d", names(table(t6$party)), as.integer(table(t6$party))), collapse = ", ")))
  WV[[length(WV) + 1L]] <- t6[, .(election = "vic2006", seat, winner = party)]
}
# nsw2011 winners (2026-10-13): the NSWEC ELECTED cell, from scripts/parse_booths_nsw2011.py.
for (n11w in file.path(election_data_path(), c("nswec-2007-nsw-winners.csv", "nswec-2011-nsw-winners.csv"))) {
  if (file.exists(n11w)) {
    w <- fread(n11w, showProgress = FALSE)
    WV[[length(WV) + 1L]] <- w[, .(election, seat, winner)]
  }
}
# sa2018 winners come from Wikipedia (see BC2b above), not ECSA -- a separate
# file so a rerun of fetch_sa2022_and_winners.R (which OVERWRITES
# ecsa-sa-winners.csv wholesale) can never silently drop this year.
sa18w <- file.path(election_data_path(), "wikipedia-2018-sa-winners.csv")
if (file.exists(sa18w)) {
  w <- fread(sa18w, showProgress = FALSE)
  WV[[length(WV) + 1L]] <- w[, .(election, seat, winner)]
}
# sa2010 / sa2014 winners: from each district's own TCP table (scripts/build_sa_2010_2014_results.R)
for (.y in c(2006L, 2010L, 2014L)) {
  .wf <- file.path("external", "reference", "ecsa", "sa-backtest", sprintf("ecsa-%d-sa-winners.csv", .y))
  if (file.exists(.wf)) WV[[length(WV) + 1L]] <- fread(.wf, showProgress = FALSE)[, .(election, seat, winner)]
}
if (length(WV)) {
  W <- unique(rbindlist(WV, fill = TRUE))
  # JOIN ON A NORMALISED KEY, not on the raw seat string. Victoria stores seats
  # stripped and lowercased ("albertpark") while the VEC winners file spells
  # them "Albert Park", so an exact join matched 0 of 88 and left every
  # Victorian row unfilled -- and it did so SILENTLY, reporting "0 seats
  # unresolved" because a seat with no winner row is not an unresolved seat.
  # Caught only by an anchor check asserting vic2018 elects 88 members.
  nk <- function(s) gsub("[^a-z0-9]", "", tolower(s))
  C[, .k := nk(seat)]; W[, .k := nk(seat)]
  # A normalisation that merges two distinct seats would silently mis-assign a
  # winner, so refuse rather than guess.
  dupW <- W[, .N, by = .(election, .k)][N > 1L]
  if (nrow(dupW)) stop("Seat normalisation collides in the winners files: ",
                       paste(dupW$.k, collapse = ", "))
  C <- merge(C, W[, .(election, .k, winner)], by = c("election", ".k"), all.x = TRUE)
  # Rank within (election, seat, class) so only the top scorer of the winning
  # class is flagged. NOT a bare `party` inside `[` -- data.table NSE has bitten
  # this repo five times on exactly that shape.
  C[, .rk := frank(-pcv, ties.method = "first"), by = .(election, seat, party)]
  fillable <- !is.na(C$winner) & is.na(C$elected)
  C[fillable & party == winner & .rk == 1L, elected := TRUE]
  C[fillable & is.na(elected), elected := FALSE]
  # A seat whose winning class fielded nobody is a CLASSIFICATION mismatch, the
  # trap CLAUDE.md records for NSW: the commission files the Shooters as IND and
  # classify_party() calls them OTH_RIGHT, so the seat resolves to nobody.
  chk <- C[!is.na(winner), .(won = sum(elected %in% TRUE)), by = .(election, seat)]
  bad <- chk[won != 1L]
  cat(sprintf("BC7  state winners filled: %d rows across %d elections | %d seats unresolved\n",
              sum(fillable), uniqueN(C[fillable]$election), nrow(bad)))
  if (nrow(bad)) {
    cat("BC7! seats where the winning class fielded no candidate (classification mismatch):\n")
    print(head(merge(bad, unique(C[, .(election, seat, winner)]),
                     by = c("election", "seat")), 20), row.names = FALSE)
  }
  C[, `:=`(winner = NULL, .rk = NULL, .k = NULL)]
}

# LOCAL COUNCIL ROWS DO NOT BELONG IN A STATE CORPUS. Queensland's feed carries
# a handful of council divisions -- "Aurukun Shire Division 1", "Ipswich City
# Division 4" -- which are not Legislative Assembly districts. They surfaced
# only because they were the sole state rows left without a winner after the
# fill above, i.e. the fill worked as a contamination detector. Left in, they
# would count as seats in any per-seat rate and as unresolved seats in any
# coverage check.
# Name -> "SURNAME|G" key shared by BC10 (prior-class lookup) and BC9 (returning
# members); formats and traps are documented at BC9 below.
.parse_name <- function(x) {
  s <- trimws(gsub("[^A-Za-z, ]", "", as.character(x)))
  sur <- character(length(s)); giv <- character(length(s))
  for (i in seq_along(s)) {
    v <- s[i]
    if (grepl(",", v, fixed = TRUE)) {
      sur[i] <- trimws(sub(",.*$", "", v)); giv[i] <- trimws(sub("^[^,]*,", "", v))
      next
    }
    tk <- strsplit(v, "\\s+")[[1]]
    tk <- tk[nzchar(tk)]
    if (length(tk) == 0L) { sur[i] <- ""; giv[i] <- ""; next }
    if (length(tk) == 1L) { sur[i] <- tk[1]; giv[i] <- ""; next }
    # MAJORITY-uppercase, not byte-identical to toupper(). "McKAY" and
    # "MacTIERNAN" are shouted surnames that are NOT equal to their own
    # toupper(), so an exact test drops them into the given-first branch and
    # INVERTS the row -- nsw2015 files "McKAY Jodi" under surname JODI while
    # nsw2019 spells her "MCKAY" and files her correctly, so the same person
    # gets two keys and her 2015 win stops counting as a prior win. 43 of
    # 1,670 NSW rows carry a Mac/Mc surname. Found by review 2026-09-14.
    #
    # Counting letters handles any prefix casing without enumerating them.
    # It still misses a name like "O'Brien" once the apostrophe is stripped
    # (2 of 6 letters upper), which is genuinely ambiguous in a surname-first
    # file and is left to the last-token fallback.
    nup <- nchar(gsub("[^A-Z]", "", tk))
    nlo <- nchar(gsub("[^a-z]", "", tk))
    caps <- nup >= 2 & nup >= nlo
    if (any(caps)) {
      sur[i] <- tk[which(caps)[1]]
      giv[i] <- paste(tk[!caps], collapse = " ")
    } else {
      sur[i] <- tk[length(tk)]
      giv[i] <- paste(tk[-length(tk)], collapse = " ")
    }
  }
  sur <- toupper(trimws(sur)); giv <- toupper(trimws(giv))
  # A surname-only source (WA) can only ever be matched on the surname. That
  # is a limit of the data, not a choice, so it is made explicit with an empty
  # initial rather than arrived at by a parser accident -- and it carries a
  # real collision risk between different people sharing a surname, which the
  # BC9a line below quantifies.
  list(sur = sur, giv = giv)
}
.key <- function(x) {
  p <- .parse_name(x)
  out <- paste0(p$sur, "|", substr(p$giv, 1, 1))
  out[!nzchar(p$sur)] <- NA_character_
  out
}

# ---- BC10: Victoria 2026 candidates, from Wikipedia -------------------------
#
# The Victorian election is 28 November 2026 and nominations have NOT closed,
# so the VEC publishes no candidate list and every candidate-level feature for
# vic2026 falls back: DS2 (candidate returns), DS3 (salience), own_prev_pcv,
# and historic_elected. Wikipedia maintains one, sourced per candidate.
#
# external/reference/wikipedia/vic2026-candidates.csv is produced by
# scripts/parse_wikipedia_candidates.py from the RAW WIKITEXT, which is stored
# beside it. Parsing the rendered page instead would not do: a summariser
# reading the table reported the Greens candidate for Albert Park as the
# Coalition's, because the Coalition cell is empty and it closed the gap.
#
# THIS LIST IS INCOMPLETE BY CONSTRUCTION and nothing here may read absence as
# a decision not to contest. 379 candidacies against vic2022's 731 for the same
# 88 seats -- Labor appears in 74 of 88, and Labor will contest all 88. A blank
# means "not yet announced", and treating it as "not running" would be the same
# fabrication as the NA that deflated the live model
# (docs/reviews/live-path-missing-feature-2026-09-14.md -- NOT NEWS 0.4.36,
# which this cited until 2026-09-16 and which records a different incident,
# trained models missing from the CI runner).
#
# So this supplies NAMES ONLY. No votes, no pcv, no elected flag: those are
# facts about an election that has not happened.
.wiki <- file.path("external", "reference", "wikipedia", "vic2026-candidates.csv")
# BC10v below sits inside this block, so a VEC final list with no Wikipedia file would be skipped without a word
if (!file.exists(.wiki) && file.exists(Sys.getenv("AUSPOL_VEC_CANDIDATES", file.path("external", "reference", "vec", "2026", "vec-candidates-2026.csv"))))
  stop("BC10v! the VEC final list exists but ", .wiki, " does not, and the vic2026 block needs it to run; restore it (any version)")
if (file.exists(.wiki)) {
  W <- fread(.wiki, showProgress = FALSE)
  stopifnot(all(c("seat", "name", "party_raw", "sitting") %in% names(W)))
  # classify_party() and nothing else. CLAUDE.md records a silent corruption
  # caused by trusting a party field someone else classified -- the anchor
  # filing the Shooters as IND where we call them OTH_RIGHT -- so the mapping
  # from "Family First" to a class happens here, over our own function.
  W[, party := classify_party(party_raw)]
  if (any(is.na(W$party))) {
    stop("BC10! classify_party() returned NA for: ",
         paste(unique(W$party_raw[is.na(W$party)]), collapse = ", "))
  }
  # NORMALISE TO THIS REPO'S NAME CONVENTION, "SURNAME, Given".
  #
  # Wikipedia writes "Nina Taylor"; every other Victorian row is
  # "TAYLOR, Nina". surname_of() splits on the comma and otherwise takes the
  # FIRST token, so it read the Wikipedia form as surname "nina", given
  # "taylor" -- the same person with opposite keys in the two elections, and
  # candidate_returns() found 0 of 356 returning candidates when 62 of these
  # people demonstrably won a previous Victorian election. DS2, DS2t and DS2o
  # were all silently inert.
  #
  # Converting here rather than teaching surname_of() a second format: every
  # other consumer of candidacies.csv then works unchanged, and the file stays
  # internally consistent, which is the property that broke.
  #
  # Last token as the surname. Wrong for a multi-word surname -- "Vincenzo De
  # Paolis" becomes "PAOLIS, Vincenzo De" -- which costs a match for those
  # candidates but never mis-assigns one, since both sides of any later
  # comparison get the same treatment.
  .wname_orig <- W$name
  W[, .wname := .wname_orig]
  .tok <- strsplit(trimws(W$name), "\\s+")
  W[, name := vapply(seq_len(.N), function(i) {
    t <- .tok[[i]]
    if (length(t) < 2L) return(toupper(t[1]))
    sprintf("%s, %s", toupper(t[length(t)]), paste(t[-length(t)], collapse = " "))
  }, character(1))]
  cat(sprintf("BC10 names normalised to 'SURNAME, Given' (e.g. %s)\n", W$name[1]))

  # Match key BEFORE the name is rewritten above: seat + match_key() over the
  # last token as surname and the first token as given name, the same last-token
  # rule on both sides so "Vincenzo De Paolis" (Wikipedia) and ABC's family name
  # "De Paolis" meet at "paolis|v".
  .wtok <- strsplit(trimws(.wname_orig), "[[:space:]]+")
  W[, `:=`(.sur = vapply(.wtok, function(t) t[length(t)], ""),
           .giv = vapply(.wtok, function(t) if (length(t) > 1L) t[1L] else "", ""))]
  W[, `:=`(source = "wiki", party_ab = NA_character_)]
  W[, .key := paste(normalise_seat(seat), match_key(.sur, .giv, "initial"))]
  W[, seat_wiki := seat]

  # ---- ABC's guide (scripts/fetch_abc_vic2026_candidates.R) ------------------
  # ABC carries 489 candidacies to Wikipedia's 379 and has far more One Nation
  # candidates. The list is the UNION: a candidate either source names is in.
  # NEWEST BY THE STAMP IN THE NAME, not by a plain string sort: the fetcher
  # writes abc-candidates-YYYYMMDD.csv, then abc-candidates-YYYYMMDD-HHMM.csv
  # for a same-day refetch that changed, and "20261003.csv" sorts AHEAD of
  # "20261003-1405.csv". Not by mtime either: a clone or copy resets it.
  .abcf <- list.files(file.path("external", "reference", "abc-vic2026"),
                      pattern = "^abc-candidates-[0-9]{8}(-[0-9]{4})?[.]csv$", full.names = TRUE)
  .abc_odd <- setdiff(list.files(file.path("external", "reference", "abc-vic2026"),
                                 pattern = "^abc-candidates-.*[.]csv$"), basename(.abcf))
  if (length(.abc_odd))
    cat(sprintf("BC10a! IGNORED, name is not abc-candidates-YYYYMMDD[-HHMM].csv: %s\n",
                paste(.abc_odd, collapse = ", ")))
  .abc_stamp <- sub("^abc-candidates-([0-9]{8})(-([0-9]{4}))?[.]csv$", "\\1\\3", basename(.abcf))
  .abc_stamp <- ifelse(nchar(.abc_stamp) == 8L, paste0(.abc_stamp, "0000"), .abc_stamp)
  .abcf <- .abcf[order(.abc_stamp, decreasing = TRUE)]
  V_abc_n <- 0L; n_both <- 0L; n_conf <- 0L; disagree <- NULL
  if (length(.abcf)) {
    Aabc <- fread(.abcf[1], showProgress = FALSE)
    stopifnot(all(c("given", "surname", "party_abbrev", "seat", "fetched_at") %in% names(Aabc)),
              nrow(Aabc) > 0L)   # a header-only file would otherwise pass as "no ABC rows"
    cat(sprintf("BC10a ABC list: %s (%d rows, fetched_at %s)\n", basename(.abcf[1]),
                nrow(Aabc), paste(unique(Aabc$fetched_at), collapse = ",")))
    # Resolve the seat to Wikipedia's spelling; refuse a seat that does not resolve.
    .smap <- stats::setNames(unique(W$seat), normalise_seat(unique(W$seat)))
    .sk <- normalise_seat(Aabc$seat)
    if (any(!.sk %in% names(.smap)))
      stop("BC10a! ABC seat(s) not in the Wikipedia seat list: ",
           paste(unique(Aabc$seat[!.sk %in% names(.smap)]), collapse = ", "))
    Aabc[, seat := unname(.smap[.sk])]
    # CLASSIFY with classify_party() and nothing else. ABC gives only an
    # abbreviation. For abbreviations classify_party() has a code rule for (ALP,
    # LIB, NAT, GRN, ONP, IND) the abbreviation is passed as the CODE. For the
    # rest the full name is taken from the DATA, not invented: the Wikipedia
    # party name of the people both sources name, used only if every one of
    # them agrees. Anything with no such evidence stays an abbreviation, which
    # classify_party() cannot place and files as OTH -- and is flagged below.
    .coded <- c("ALP", "LIB", "NAT", "GRN", "ONP", "IND")
    .nm_of <- list()
    .ak <- Aabc[, paste(normalise_seat(seat),
                        match_key(vapply(strsplit(surname, "[[:space:]]+"), function(t) t[length(t)], ""),
                                  vapply(strsplit(given, "[[:space:]]+"), function(t) t[1L], ""), "initial"))]
    Aabc[, .key := .ak]
    .mm <- merge(Aabc[, .(.key, party_abbrev)], W[, .(.key, party_raw)], by = ".key")
    for (ab in setdiff(unique(Aabc$party_abbrev), .coded)) {
      pr <- unique(.mm$party_raw[.mm$party_abbrev == ab])
      .nm_of[[ab]] <- if (length(pr) == 1L) pr else NA_character_
    }
    Aabc[, .pname := ifelse(party_abbrev %in% .coded, party_abbrev,
                            unname(vapply(party_abbrev, function(a) {
                              v <- .nm_of[[a]]; if (is.null(v) || is.na(v)) a else v }, "")))]
    Aabc[, party := classify_party(.pname, ifelse(party_abbrev %in% .coded, party_abbrev, ""))]
    cat("BC10a ABC abbreviation -> class (n rows; name used for classification):\n")
    for (ab in sort(unique(Aabc$party_abbrev))) {
      r <- Aabc[party_abbrev == ab]
      cat(sprintf("       %-4s -> %-9s n=%-3d via %s\n", ab, r$party[1], nrow(r),
                  if (ab %in% .coded) "classify_party() code rule" else if (!is.na(.nm_of[[ab]]))
                    sprintf("Wikipedia name '%s' on %d matched people", .nm_of[[ab]], sum(.mm$party_abbrev == ab))
                  else "NO name evidence: abbreviation only, unplaceable"))
    }
    .unpl <- names(.nm_of)[vapply(.nm_of, is.na, NA)]
    if (length(.unpl))
      cat(sprintf("BC10a! cannot place %s beyond OTH (no matched Wikipedia name); full-name rules might put them in OTH_RIGHT -- Pete to confirm\n",
                  paste(.unpl, collapse = ", ")))
    if (any(is.na(Aabc$party))) stop("BC10a! classify_party() returned NA for ABC rows")
    Aabc[, name := sprintf("%s, %s", toupper(surname), given)]
    Aabc[, `:=`(source = "abc", party_raw = party_abbrev, party_ab = party_abbrev)]
    stopifnot(!anyDuplicated(Aabc$.key), !anyDuplicated(W$.key))
    # Union. EACH PERSON APPEARS ONCE PER SEAT.
    mm <- merge(W[, .(.key, w_party = party)], Aabc[, .(.key, a_party = party)], by = ".key")
    mm[, agree := w_party == a_party]
    n_both <- nrow(mm); n_conf <- sum(!mm$agree)
    conf_keys <- mm$.key[!mm$agree]
    disagree <- merge(W[.key %in% conf_keys, .(.key, seat, wiki_name = .wname, wiki_party = party_raw, wiki_class = party)],
                      Aabc[.key %in% conf_keys, .(.key, abc_name = name, abc_abbrev = party_abbrev, abc_class = party)],
                      by = ".key")
    # GENERAL RULE for a class conflict (Pete 2026-10-03): if the person stood in
    # an earlier election anywhere in this corpus (match_key on the same
    # surname + first initial key as BC9), use the class they were given THERE
    # (Victorian elections first, else any jurisdiction; most recent election; if that election gives them two classes, or no
    # prior exists, fall back to Wikipedia's). The losing source's raw party
    # string is kept in party_alt; the rule used is recorded in class_rule.
    .pc <- C[election != "vic2026", .(.pk = .key(name), pclass = party, praw = party_raw, pel = election, pyr = year, pseat = seat, preg = region)]
    .pc <- .pc[!is.na(.pk) & nzchar(sub("^[^|]*[|]", "", .pk))]
    .prior <- function(nm) {
      k <- .key(nm); h <- .pc[.pk == k]
      if (!nrow(h)) return(list(cls = NA_character_, raw = NA_character_, rule = "wiki_default(no prior election)"))
      # Same jurisdiction first (the VEC's label for an unregistered-party
      # candidate is the one this election's list should agree with), else any
      # jurisdiction; most recent election within the chosen pool.
      if (any(h$preg == "vic")) h <- h[preg == "vic"]
      h <- h[pyr == max(pyr)]
      if (uniqueN(h$pclass) != 1L) return(list(cls = NA_character_, raw = NA_character_, rule = sprintf("wiki_default(prior %s ambiguous)", h$pel[1])))
      list(cls = h$pclass[1], raw = h$praw[1], rule = sprintf("prior_corpus:%s %s=%s", h$pel[1], h$pseat[1], h$pclass[1]))
    }
    Wm <- W[, .(seat, name, party, party_raw, party_ab, source, .key)]
    Am <- Aabc[, .(seat, name, party, party_raw, party_ab, source, .key)]
    # People in both sources: ABC's name (explicit family name) and abbreviation;
    # agreeing class -> Wikipedia's full party name.
    both <- merge(Wm[.key %in% mm$.key], Am[.key %in% mm$.key][, .(.key, a_name = name, a_ab = party_ab, a_party = party, a_raw = party_raw)], by = ".key")
    both[, `:=`(class_rule = "agree", party_alt = NA_character_, party_conflict = FALSE)]
    for (i in which(both$party != both$a_party)) {
      pr <- .prior(both$a_name[i]); w_cls <- both$party[i]; w_raw <- both$party_raw[i]
      use <- if (!is.na(pr$cls) && pr$cls == both$a_party[i]) "abc" else if (!is.na(pr$cls) && pr$cls == w_cls) "wiki" else if (!is.na(pr$cls)) "prior" else "wiki"
      alt <- sprintf("wiki:%s | abc:%s", w_raw, both$a_raw[i])
      if (use == "abc") { both[i, `:=`(party = a_party, party_raw = a_raw, party_alt = w_raw)] }
      else if (use == "wiki") { both[i, party_alt := both$a_raw[i]] }
      else { both[i, `:=`(party = pr$cls, party_raw = pr$raw, party_alt = alt)] }
      both[i, `:=`(class_rule = pr$rule, party_conflict = TRUE)]
    }
    both[, `:=`(name = a_name, party_ab = a_ab, source = "both")][, c("a_name", "a_ab", "a_party", "a_raw") := NULL]
    U <- rbindlist(list(Wm[!.key %in% mm$.key][, `:=`(class_rule = "single_source", party_alt = NA_character_, party_conflict = FALSE)],
                        Am[!.key %in% mm$.key][, `:=`(class_rule = "single_source", party_alt = NA_character_, party_conflict = FALSE)],
                        both), use.names = TRUE)
    V_abc_n <- nrow(Aabc)
    # Every candidacy from either source must be accounted for.
    stopifnot(nrow(U) == nrow(W) + nrow(Aabc) - n_both)
    stopifnot(!anyDuplicated(U[, .(seat, .key)]))   # one row per person per seat
    stopifnot(all(Aabc$.key %in% U$.key), all(W$.key %in% U$.key))
  } else {
    cat("BC10a! NO ABC candidate file found (external/reference/abc-vic2026/abc-candidates-*.csv): vic2026 is Wikipedia-only. Run scripts/fetch_abc_vic2026_candidates.R\n")
    U <- W[, .(seat, name, party, party_raw, party_ab, source, .key)][, `:=`(party_conflict = FALSE, class_rule = "single_source", party_alt = NA_character_)]
  }
  # ---- BC10v: the VEC's FINAL list replaces the provisional union once it exists -----------------------------------
  # scripts/fetch_vec_candidates.R --year=2026 writes it from the VEC's Candidates set-up file after nominations close
  # (9 Nov 2026; docs/PIPELINE.md section E). Proven on 2022: the same parser on the VEC's 2022 file matched all 731
  # vic2022 candidacies here with the same class on every one (scripts/check_vec_candidates_vic2022.R; the 9 extra
  # were Narracan's, a deferred election). The official list is the answer, so it is not unioned with Wikipedia/ABC:
  # they are only compared with it, and every name either side lacks is printed.
  .vecf <- Sys.getenv("AUSPOL_VEC_CANDIDATES", file.path("external", "reference", "vec", "2026", "vec-candidates-2026.csv"))   # override: dry runs only
  vec_final <- file.exists(.vecf)
  if (vec_final) {
    VE <- fread(.vecf, showProgress = FALSE)
    stopifnot(all(c("district", "name", "independent", "registered_name", "ballot_position", "candidate_id") %in% names(VE)),
              nrow(VE) > 0L)
    .s22 <- unique(C$seat[C$election == "vic2022"]); .s22 <- c(.s22, "Narracan")
    .sm <- stats::setNames(.s22, normalise_seat(.s22))
    .dk <- normalise_seat(VE$district)
    if (!all(.dk %in% names(.sm)))
      stop("BC10v! VEC districts not in vic2022's seat list (a redistribution or a typo; map them here): ",
           paste(unique(VE$district[!.dk %in% names(.sm)]), collapse = ", "))
    VE[, seat := unname(.sm[.dk])]
    VE[, party_raw := ifelse(independent == "yes", "Independent", registered_name)]   # BC11 needs party_raw on every vic2026 row
    VE[, party := classify_party(ifelse(independent == "yes", "Independent", registered_name))]
    if (anyNA(VE$party)) stop("BC10v! classify_party() returned NA for: ", paste(unique(VE$registered_name[is.na(VE$party)]), collapse = ", "))
    .vk <- function(seat, name) paste(normalise_seat(seat), gsub("[^a-z]", "", tolower(sub(",.*$", "", name))),
                                      substr(gsub("[^a-z]", "", tolower(sub("^[^,]*,", "", name))), 1, 1))
    .pk <- .vk(U$seat, U$name); .ek <- .vk(VE$seat, VE$name)
    cat(sprintf("BC10v VEC FINAL list %s: %d candidacies in %d districts (md5 %s); replaces the provisional %d (Wikipedia/ABC)\n",
                basename(.vecf), nrow(VE), uniqueN(VE$seat), substr(VE$source_md5[1], 1, 8), nrow(U)))
    cat(sprintf("BC10v   provisional names NOT on the VEC list (withdrew, or never nominated): %d%s\n", sum(!.pk %in% .ek),
                if (any(!.pk %in% .ek)) paste0(": ", paste(sprintf("%s/%s", U$seat, U$name)[!.pk %in% .ek], collapse = "; ")) else ""))
    cat(sprintf("BC10v   VEC names the provisional list lacked: %d\n", sum(!.ek %in% .pk)))
    .pc <- merge(data.table(.k = .pk, prov = U$party), data.table(.k = .ek, vec = VE$party), by = ".k")
    cat(sprintf("BC10v   class agrees with the provisional list on %d of %d matched%s\n", sum(.pc$prov == .pc$vec), nrow(.pc),
                if (any(.pc$prov != .pc$vec)) paste0(" (differ: ", paste(sprintf("%s %s->%s", .pc$.k, .pc$prov, .pc$vec)[.pc$prov != .pc$vec], collapse = "; "), ")") else ""))
    U <- VE[, list(seat, name, party, party_raw, party_ab = NA_character_, source = "vec", party_conflict = FALSE,
                   class_rule = "vec_official", party_alt = NA_character_, ballot_position = as.integer(ballot_position))]
    U[, .key := .ek]   # a column, so the provisional-merge code below never reaches the builder's .key() function instead
    disagree <- NULL   # the Wikipedia/ABC disagreement table describes rows the official list has replaced
  }
  V <- U[, list(election = "vic2026", region = "vic", year = 2026L,
                seat = seat, name = name, party = party, party_raw = party_raw,
                party_ab = party_ab, source = source, party_conflict = party_conflict,
                class_rule = class_rule, party_alt = party_alt,
                votes = NA_real_, pcv = NA_real_,
                elected = NA, historic_elected = NA,
                breakout = NA, swing = NA_real_,
                ballot_position = if (vec_final) ballot_position else NA_integer_, tot = NA_real_)]
  # Official post-election VEC 2026 results (scripts/fetch_preferences_vic2026.R):
  # when external/elections/vec-2026-vic-candidates.csv exists, populate final votes,
  # pcv, elected, tot, and breakout on the VEC final candidacy rows (88/88 seats).
  .vec26_res <- file.path(election_data_path(), "vec-2026-vic-candidates.csv")
  if (file.exists(.vec26_res)) {
    R26 <- fread(.vec26_res, showProgress = FALSE)
    stopifnot(all(c("seat", "cand", "party", "fp_votes", "pcv", "elected") %in% names(R26)), nrow(R26) > 0L)
    .rn26 <- function(s, nm) paste(normalise_seat(s), toupper(gsub("[^A-Za-z]", "", nm)), sep = "\r")
    R26[, .rk := .rn26(seat, cand)]
    R26[, .tot := sum(fp_votes), by = seat]
    V[, .rk := .rn26(seat, name)]
    m26 <- match(V$.rk, R26$.rk)
    # Fallback surname + first initial match for any minor punctuation/middle-name difference
    miss26 <- which(is.na(m26))
    if (length(miss26)) {
      .fk <- function(s, nm) paste(normalise_seat(s), gsub("[^a-z]", "", tolower(sub(",.*$", "", nm))),
                                   substr(gsub("[^a-z]", "", tolower(sub("^[^,]*,", "", nm))), 1, 1), sep = "\r")
      m26[miss26] <- match(.fk(V$seat[miss26], V$name[miss26]), .fk(R26$seat, R26$cand))
    }
    hit26 <- which(!is.na(m26))
    V[hit26, `:=`(
      votes = as.numeric(R26$fp_votes[m26[hit26]]),
      pcv = as.numeric(R26$pcv[m26[hit26]]),
      elected = as.logical(R26$elected[m26[hit26]]),
      tot = as.numeric(R26$.tot[m26[hit26]])
    )]
    V[, breakout := !party %in% c("ALP", "LNP", "NAT") & is.finite(pcv) & pcv >= 20]
    V[, .rk := NULL]
    cat(sprintf("BC10r vic2026 FINAL results attached from %s: %d/%d candidacies with votes, %d elected winners\n",
                basename(.vec26_res), sum(is.finite(V$votes)), nrow(V), sum(V$elected %in% TRUE)))
  }
  if (vec_final) cat(sprintf("BC10 vic2026: %d candidacies across %d seats from the VEC FINAL list (the provisional union below was compared, not used)\n",
                             nrow(V), uniqueN(V$seat)))
  else cat(sprintf("BC10 vic2026: %d candidacies across %d seats = Wikipedia %d + ABC %d - %d people in both (%d wiki, %d abc, %d both; %d with conflicting class resolved to ONE row each)\n",
              nrow(V), uniqueN(V$seat), nrow(W), V_abc_n, n_both,
              sum(V$source == "wiki"), sum(V$source == "abc"), sum(V$source == "both"), n_conf))
  if (!is.null(disagree) && nrow(disagree)) {
    cat("BC10b PARTY DISAGREEMENTS (same seat + surname + first initial, different class; ONE row kept, rule in class_rule, losing raw string in party_alt):
")
    .res <- U[party_conflict == TRUE, .(.key, kept = party, class_rule, party_alt)]
    print(merge(disagree, .res, by = ".key")[order(seat), .(seat, wiki_name, wiki_party, wiki_class, abc_name, abc_abbrev, abc_class, kept, class_rule, party_alt)], row.names = FALSE)
  }
  # Columns a source does not carry are said so, never filled in silently.
  cat("BC10c column provenance: Wikipedia lacks party_ab (abbreviation) and surname/given; ABC lacks the full party name (party_raw falls back to the abbreviation for ABC-only rows) and any vote data. votes, pcv, elected, historic_elected, breakout, swing, ballot_position, tot are NA by design for a future election. ABC's `Sitting MP` badge (",
      if (exists("Aabc")) sum(Aabc$sitting_mp) else 0L, " rows) and Wikipedia's `sitting` flag are not carried: candidacies.csv has no sitting column.\n", sep = "")
  .wnames_changed <- if (length(.abcf)) sum(both$name != W$name[match(both$.key, W$.key)]) else 0L
  cat(sprintf("BC10c %d agreeing rows took ABC's family-name spelling instead of Wikipedia's last-token surname (multi-word surnames)\n", .wnames_changed))
  cat(sprintf("     by class: %s\n",
              paste(sprintf("%s=%d", names(table(V$party)), table(V$party)),
                    collapse = " ")))
  # Coverage, stated rather than assumed. vic2022 ran 731 candidacies over the
  # same chamber; anything near that means nominations have closed and this
  # comment needs revisiting.
  if (vec_final) cat(sprintf("     coverage: %d candidacies, %.0f%% of vic2022's 731 -- the VEC's FINAL list: absence IS a decision not to contest\n",
                             nrow(V), 100 * nrow(V) / 731)) else
  cat(sprintf("     coverage: %.0f%% of vic2022's 731 candidacies -- nominations are NOT closed, absence is NOT a decision not to contest\n",
              100 * nrow(V) / 731))
  C <- rbindlist(list(C, V), fill = TRUE)
}

# ---- BC12: NSW 2027 provisional candidates ----------------------------------
#
# Polling day 13 March 2027; nominations close weeks before it. Two layers,
# NAMES ONLY like BC10 (no votes, pcv or elected flag):
#
#   1. Wikipedia's "Candidates of the 2027 New South Wales state election"
#      (scripts/parse_wikipedia_candidates.py ... nsw2027, raw wikitext kept
#      beside the CSV). On 2026-10-08 it named 116 candidates and only 8
#      sitting members, so on its own it hid every incumbent from the model:
#      Scruby (Pittwater) was forecast 8 points under her 2023 vote.
#   2. PRESUMED SITTING: each seat's member, presumed to recontest unless
#      Wikipedia lists them as retiring. The member is the 2023 winner (party
#      from nswec-nsw-winners.csv; name = that party's top-polling candidate in
#      the seat, because candidacies.csv flags a winner in only 68 of 93 nsw2023
#      seats), replaced by any later by-election winner (byelection-winners.csv
#      party, name from byelection-results.csv). Rows carry source
#      "presumed_sitting" so they are never mistaken for an announced candidacy.
#
# A presumption, stated: most sitting members do recontest, and the error it
# risks (one incumbent wrongly assumed to stand) is smaller than the one it
# removes (every incumbent treated as gone). It is replaced wholesale by the
# NSWEC list when nominations close.
.nw <- file.path("external", "reference", "wikipedia", "nsw2027-candidates.csv")
if (file.exists(.nw)) {
  W2 <- fread(.nw, showProgress = FALSE)
  stopifnot(all(c("seat", "name", "party_raw", "sitting") %in% names(W2)), nrow(W2) > 0L)
  W2[, party := classify_party(party_raw)]
  if (anyNA(W2$party)) stop("BC12! classify_party() returned NA for: ", paste(unique(W2$party_raw[is.na(W2$party)]), collapse = ", "))
  .tok2 <- strsplit(trimws(W2$name), "[[:space:]]+")
  W2[, name := vapply(.tok2, function(t) if (length(t) < 2L) toupper(t[1]) else
    sprintf("%s, %s", toupper(t[length(t)]), paste(t[-length(t)], collapse = " ")), character(1))]
  W2[, source := "wiki"]

  # 2023 members: winning party per seat, that party's top-polling candidate.
  .wn <- fread(file.path(election_data_path(), "nswec-nsw-winners.csv"), showProgress = FALSE)
  .wn <- .wn[.wn$election == "nsw2023", list(seat, win_party = winner)]
  .c23 <- C[C$election == "nsw2023", list(seat, name, party, party_raw, votes)]
  .m23 <- merge(.c23, .wn, by = "seat")
  .m23 <- .m23[.m23$party == .m23$win_party]
  .m23 <- .m23[order(-.m23$votes)][!duplicated(seat)]
  if (nrow(.m23) != 93L) stop("BC12! found a 2023 member for ", nrow(.m23), " of 93 NSW seats")
  S2 <- .m23[, list(seat, name, party, party_raw)]

  # By-election winners since nsw2023 replace the 2023 member.
  .bw <- fread(file.path("external", "reference", "byelections", "byelection-winners.csv"), showProgress = FALSE)
  .bw <- .bw[.bw$region == "nsw" & as.Date(.bw$date) > as.Date(unname(election_dates()["nsw2023"]))]
  .br <- fread(file.path("external", "reference", "byelections", "byelection-results.csv"), showProgress = FALSE)
  for (i in seq_len(nrow(.bw))) {
    .st <- .bw$seat[i]; .dt <- .bw$date[i]; .wc <- classify_party(.bw$winner_party_raw[i])
    r <- .br[.br$region == "nsw" & .br$seat == .st & as.character(.br$date) == as.character(.dt)]
    r <- r[classify_party(r$party_raw) == .wc][order(-votes)]
    if (!nrow(r)) stop("BC12! by-election ", .st, " ", .dt, ": no ", .wc, " candidate in byelection-results.csv")
    .tk <- strsplit(trimws(r$candidate[1]), "[[:space:]]+")[[1]]
    S2[S2$seat == .st, `:=`(name = sprintf("%s, %s", toupper(.tk[length(.tk)]), paste(.tk[-length(.tk)], collapse = " ")),
                            party = .wc, party_raw = r$party_raw[1])]
    cat(sprintf("BC12 by-election member: %s (%s) -> %s %s\n", .st, .dt, S2$name[S2$seat == .st], .wc))
  }

  # Announced retirements leave.
  .rf <- file.path("external", "reference", "wikipedia", "nsw2027-retiring.csv")
  .ret <- if (file.exists(.rf)) fread(.rf, showProgress = FALSE) else data.table(seat = character(0), name = character(0))
  .gone <- normalise_seat(S2$seat) %in% normalise_seat(.ret$seat)
  cat(sprintf("BC12 retiring (not presumed to stand): %s\n", if (any(.gone)) paste(S2$seat[.gone], collapse = ", ") else "none"))
  S2 <- S2[!.gone]

  # A member Wikipedia already lists in their seat is not added twice.
  .k_w <- paste(normalise_seat(W2$seat), .key(W2$name))
  .k_s <- paste(normalise_seat(S2$seat), .key(S2$name))
  S2 <- S2[!.k_s %in% .k_w]
  # Nor is one whose party has already announced SOMEONE ELSE for the seat: the
  # member lost preselection or is leaving without being on the retiring list.
  # Castle Hill had Mark Hodges presumed beside the announced Liberal Peter
  # Gangemi (2026-10-16), two Liberals in one seat. Liberal and National are kept
  # apart, so a sitting National facing an announced Liberal still stands.
  .wing <- function(cls, raw) ifelse(cls == "LNP" & grepl("national", tolower(raw)), "NAT", cls)
  .p_w <- paste(normalise_seat(W2$seat), .wing(W2$party, W2$party_raw))
  .p_s <- paste(normalise_seat(S2$seat), .wing(S2$party, S2$party_raw))
  # Only parties that preselect ONE candidate per seat: a second independent (or
  # One Nation, Family First...) beside a sitting independent is a challenger,
  # not a replacement (review 2026-10-16: Wakehurst's Regan would otherwise go
  # the day Wikipedia lists another independent there).
  .pre <- .p_s %in% .p_w & S2$party %in% c("ALP", "LNP", "GRN")
  cat(sprintf("BC12 presumed member dropped, party already announced another candidate: %s\n",
              if (any(.pre)) paste(sprintf("%s (%s)", S2$seat[.pre], S2$name[.pre]), collapse = ", ") else "none"))
  S2 <- S2[!.pre]
  S2[, source := "presumed_sitting"]
  V2 <- rbindlist(list(W2[, list(seat, name, party, party_raw, source)], S2), use.names = TRUE)
  V2 <- V2[, list(election = "nsw2027", region = "nsw", year = 2027L, seat, name, party, party_raw, source,
                  votes = NA_real_, pcv = NA_real_, elected = NA, historic_elected = NA,
                  breakout = NA, swing = NA_real_, ballot_position = NA_integer_, tot = NA_real_)]
  cat(sprintf("BC12 nsw2027: %d candidacies across %d seats = Wikipedia %d + presumed sitting %d (retiring removed %d)\n",
              nrow(V2), uniqueN(V2$seat), nrow(W2), nrow(S2), sum(.gone)))
  C <- rbindlist(list(C, V2), fill = TRUE)
}

council <- grepl(" (Shire|City|Regional|Council) Division ", C$seat)
if (any(council)) {
  cat(sprintf("BC8  dropping %d local-council rows in %d pseudo-seats: %s\n",
              sum(council), uniqueN(C$seat[council]),
              paste(unique(C$seat[council]), collapse = ", ")))
  C <- C[!council]
}

# ---- BC9: historic_elected for STATE elections, derived from our own data ---
#
# `historic_elected` comes from the AEC's HistoricElected column, which exists
# ONLY in federal files -- the `else NA` branch above fires for every state
# commission. Downstream, %in% c("Y","TRUE","1") turns that NA into FALSE, so
# all 21 state elections recorded a CONSTANT 0: zero returning members, ever,
# in any state parliament. That is false about the world, and it made the
# column a federal/state label inside the model -- the constant-within-subgroup
# trap CLAUDE.md documents, where a tree splits on it to separate jurisdictions
# rather than to learn anything.
#
# It also broke the live Victorian forecast, because handing that model an NA
# for a feature it had only ever seen as 0 or 1 deflated every prediction by
# ~45% (see R/xgb_primary_override.R, whose own comment cites the right
# file: docs/reviews/live-path-missing-feature-2026-09-14.md. This line said
# NEWS 0.4.36 until 2026-09-16; that entry is about models missing from the
# runner, not about this NA.)
#
# We can derive it ourselves. `elected` and `name` are populated for every
# state candidacy, so a candidate is historically elected if THE SAME NAME won
# a seat at any EARLIER election in the same region. Federal rows keep the
# AEC's own value -- it is authoritative and covers people elected before our
# corpus starts, which name matching here cannot.
#
# Matching on `name` and not `surname`: state rows leave `surname` blank while
# `name` is populated, which is exactly the hazard that made the first attempt
# at this report every candidate as a prior winner.
#
# AND THE NAME FORMAT IS NOT CONSISTENT ACROSS ELECTIONS. sa2018 stores
# "Rachel Sanderson" while sa2022 stores "SANDERSON, Rachel" -- the same
# person, and a plain uppercase-and-strip comparison matched NEITHER, giving
# sa2022 zero returning members when the true answer is 40. So parse both
# shapes into (surname, first initial) rather than comparing the raw string.
# The first initial rather than the full given name, because middle names and
# preferred forms drift between commission files in a way surnames do not.
# FOUR NAME FORMATS LIVE IN THIS CORPUS and a single rule fits none of them:
#
#   federal        "Trish WORTH"       given first, SURNAME capitalised
#   nsw            "APLIN Greg"        SURNAME first, no comma
#   sa2018         "Rachel Sanderson"  given first, title case
#   vic/qld/sa22+  "HOOD, Lucy"        SURNAME, given
#   wa             "PRINCE"            SURNAME ONLY, 97-100% of rows
#
# Taking the last token as the surname -- the obvious rule -- INVERTS every
# NSW row, and on a one-token WA name sets surname and given to the same word.
# Both then "work" anyway, because each jurisdiction is internally consistent
# and a wrong key matches a wrong key. That is luck, not correctness, and it
# broke the moment a jurisdiction changed format mid-corpus: sa2018 and sa2022
# disagree, and SA matched ZERO returning members until this was handled.
#
# So: comma wins if present; otherwise the ALL-CAPS token is the surname;
# otherwise fall back to the last token.
# (.key() is defined above BC10 now: BC10 needs it to look up a person's prior class.)
C[, .nm := .key(name)]
# OFF BY DEFAULT, and that is a decision rather than caution.
#
# The backfill is correct -- 21 state parliaments do not have zero returning
# members -- but it does not earn its place in the model and it cannot ship
# alone:
#
#   * Measured, isolated (same code, only this feature differing): pooled
#     primary RMSE 3.8078 -> 3.8219, WORSE by 0.0141 and worse in 5 of 6
#     jurisdictions. On seat log loss, the metric that decides, sa2026 moved
#     0.3260 -> 0.3256 -- 0.0004, nothing.
#   * It BREAKS the live path. R/xgb_primary_override.R defaults
#     historic_elected_i to 0 for a state election precisely because that is
#     what every state election carries in training. Turn this on and 0 stops
#     meaning "the universal state default" and starts meaning "no returning
#     members anywhere in Victoria", which is false and which the model would
#     then read as signal. The two changes are a package.
#
# So it waits for the Victorian candidate list (docs/NEXT-STEPS.md step 3),
# which makes the live value real and gives this something to pair with. The
# code stays because deriving it was the hard part and the name-format traps
# below are worth not rediscovering.
.backfill <- identical(Sys.getenv("AUSPOL_HISTORIC_ELECTED_BACKFILL", "0"), "1")
.state <- C$region != "fed" & .backfill
if (!.backfill) {
  cat("BC9  state historic_elected backfill OFF (AUSPOL_HISTORIC_ELECTED_BACKFILL=0):\n",
      "     reproducing what the shipped model was fitted on. Measured worse\n",
      "     and cannot ship without the live-path change -- see the note here.\n")
}
if (any(.state)) {
  # TWO RULES FOR WHAT THE FLAG MEANS, chosen by AUSPOL_RETURNING_MEMBER_RULE:
  #
  #   "0" (legacy, what the trees were fitted on until 2026-10-26): the
  #       candidate's SURNAME|FIRST-INITIAL key equals a winner's key at ANY
  #       earlier election in the region. Byte-identical to the file built before
  #       2026-10-25.
  #   "1" (default since 2026-10-26, shipped with a retrain from stage 3): the candidate is the SAME PERSON as
  #       the member who held this seat when the election was called -- the winner
  #       of the region's PREVIOUS general election, or of a later by-election or
  #       supplementary election, which supersedes that seat's general-election
  #       winner. See returning_member_flags() / same_person() in
  #       R/returning_member.R.
  #
  # Rule "0" flagged Jess KENNEDY (Bayswater) because of John Kennedy (Hawthorn,
  # 2018), Reece CLARK (Werribee) because of Robert Clark (Box Hill, 2010/2014)
  # and Ali CUPPER (Mildura, lost her seat in 2022); and it missed every
  # by-election winner (docs/reviews/vic2026-sitting-member-audit-2026-10-25.md).
  # The default changes only with a retrain, because the flag is also a TRAINING feature
  # (historic_elected_i): flipping the meaning at build time without retraining
  # makes the live feature and the fitted trees disagree. Flip it for training
  # and live together -- the rebuild sequence is in the audit doc.
  .rule <- Sys.getenv("AUSPOL_RETURNING_MEMBER_RULE", "1")
  if (!.rule %in% c("0", "1")) stop("AUSPOL_RETURNING_MEMBER_RULE must be \"0\" or \"1\", got \"", .rule, "\"")
  cat(sprintf("BC9r returning-member rule %s (%s)\n", .rule,
              if (.rule == "1") "same person, previous general election + later by-elections"
              else "legacy: surname+initial at ANY earlier election"))
  if (.rule == "1") {
    .pn <- .parse_name(C$name)
    .candp <- data.table(region = C$region, year = C$year, seat = C$seat,
                         sur = .pn$sur, giv = .pn$giv)
    .isw <- C$elected %in% c(TRUE, "TRUE", "Y", "1") & nzchar(.pn$sur)
    .wonp <- .candp[.isw]
    .bdir <- file.path("external", "reference", "byelections")
    .bnames <- fread(file.path(.bdir, "byelection-winner-names.csv"), showProgress = FALSE)
    .ball <- fread(file.path(.bdir, "byelection-winners.csv"), showProgress = FALSE)
    .ball <- .ball[region != "fed"]
    .edates <- election_dates()
    # A by-election in a window with no winner name would leave the member it
    # replaced flagged as sitting, silently. Stop, naming each one.
    .mb <- missing_byelection_names(unique(C$election[.state]), .ball, .bnames, .edates)
    if (nrow(.mb)) {
      stop("BC9! ", nrow(.mb), " by-election(s) between a general election and its predecessor have no winner name in ",
           "external/reference/byelections/byelection-winner-names.csv: ",
           paste(sprintf("%s %s %s (for %s)", .mb$region, .mb$seat, .mb$date, .mb$label), collapse = "; "))
    }
    .bef <- .bnames[, list(region, date = as.Date(date), seat,
                           sur = toupper(surname), giv = toupper(given))]
    cat(sprintf("BC9b by-election/supplementary winner names loaded: %d across %s\n", nrow(.bef),
                paste(sprintf("%s %d", names(table(.bef$region)), as.integer(table(.bef$region))), collapse = ", ")))
    .before <- returning_member_flags(.candp[which(.state)], .wonp, .bef, .edates)
  } else {
    .nm_won <- C[elected %in% c(TRUE, "TRUE", "Y", "1") & nzchar(.nm),
                 list(region, year, .nm)]
    .before <- vapply(which(.state), function(i) {
      w <- .nm_won[.nm_won$region == C$region[i] & .nm_won$year < C$year[i]]
      C$.nm[i] %in% w$.nm
    }, logical(1))
  }
  .n_before <- sum(C$historic_elected[.state] %in% c(TRUE, "TRUE", "Y", "1"),
                   na.rm = TRUE)
  C[which(.state), historic_elected := .before]
  # HOW MUCH OF THE MATCH IS SURNAME-ONLY, and therefore exposed to two
  # different people sharing a surname being treated as one. Reported rather
  # than silently accepted: WA's commission files carry no given names at all,
  # so its entire backfill rests on this and the number should be visible next
  # to it.
  .so <- sum(.state & grepl("\\|$", C$.nm))
  cat(sprintf("BC9a surname-only names (no given name in the source): %d of %d state rows (%.0f%%)\n",
              .so, sum(.state), 100 * .so / sum(.state)))
  cat(sprintf("BC9  state historic_elected derived from prior winners: %d of %d state candidacies (was %d)\n",
              sum(.before), sum(.state), .n_before))
  # ZERO IS ONLY LEGITIMATE WHEN THERE WAS NOBODY TO MATCH. An election whose
  # region has no EARLIER election, or whose earlier elections carry no winner
  # rows, can honestly return none -- vic2010 has 502 candidacies and 0
  # recorded winners, so vic2014 cannot have a returning member no matter how
  # good the match is. (This example USED to add "and wa1996 has exactly 1, so
  # wa2001 can have at most 1". Checked 2026-09-16: wa1996 has 232 candidacies
  # and 57 winners -- a full Legislative Assembly. The "1" was wrong by 57x
  # and made the rule look tighter than it is. vic2010's 502/0 is right and is
  # the only genuine instance in the corpus.)
  # Gate on prior winners AVAILABLE, not on position in the sequence:
  # otherwise the check either fires on vic2014 forever or is loosened until
  # it cannot fire at all.
  .by <- C[.state, list(n = .N, hits = sum(historic_elected %in% c(TRUE, "TRUE"))),
           by = list(region, year)][order(region, year)]
  .wn <- C[.state & C$elected %in% c(TRUE, "TRUE", "Y", "1"),
           list(w = .N), by = list(region, year)]
  # Winners who can be returning members: the previous general election's
  # winners (a seat won at a by-election swaps one for another, so the count
  # does not grow by the by-election rows).
  if (.rule == "1") {
    .by[, avail := vapply(seq_len(.N), function(k) {
      py <- suppressWarnings(max(.wn$year[.wn$region == region[k] & .wn$year < year[k]]))
      if (!is.finite(py)) return(0)
      sum(.wn$w[.wn$region == region[k] & .wn$year == py])
    }, numeric(1))]
  } else {
    .by[, avail := vapply(seq_len(.N), function(k)
      sum(.wn$w[.wn$region == region[k] & .wn$year < year[k]]), numeric(1))]
  }
  for (k in seq_len(nrow(.by))) {
    cat(sprintf("     %s%d: %d of %d  (prior winners available: %d)\n",
                .by$region[k], .by$year[k], .by$hits[k], .by$n[k], .by$avail[k]))
  }
  # MORE RETURNING MEMBERS THAN THERE WERE WINNERS TO RETURN is arithmetically
  # impossible and means two different people were treated as one. It is not
  # fatal -- WA's files carry surnames only, so a collision there is a limit of
  # the source -- but it must be visible, because "59 returning from 57
  # winners" is the kind of number that reads as fine until someone checks it.
  .over <- .by[hits > avail & avail > 0]
  if (nrow(.over)) {
    cat(sprintf("BC9! %d election(s) matched MORE returning members than there were prior winners -- surname collisions: %s\n",
                nrow(.over), paste(sprintf("%s%d (%d from %d)", .over$region,
                                           .over$year, .over$hits, .over$avail),
                                   collapse = ", ")))
  }
  .bad <- .by[hits == 0 & avail > 0]
  if (nrow(.bad)) {
    stop("BC9! ", nrow(.bad), " state election(s) matched ZERO returning ",
         "members despite having prior winners to match against: ",
         paste(sprintf("%s%d (%d available)", .bad$region, .bad$year,
                       .bad$avail), collapse = ", "),
         ". That is the constant-zero bug this block replaces, so the name ",
         "match has failed rather than found nothing.")
  }
}
C[, .nm := NULL]

setorder(C, election, seat, -pcv)
# WRITE EVERY COLUMN. Selecting a subset here is the same mistake one layer
# down: whatever is not written cannot be found later, and "we don't have it"
# then gets written into a plan and reasoned from.
setcolorder(C, intersect(c("election", "region", "year", "seat", "name",
                           "surname", "given", "party", "party_raw", "party_ab",
                           "state", "votes", "pcv", "elected", "historic_elected",
                           "breakout", "swing", "ballot_position",
                           "ordinary", "absent", "provisional", "prepoll",
                           "postal"), names(C)))

# ---- BC11: guard the vic2026 union and prove nothing else moved --------------
# PREV is the file this run is about to replace. Every NON-vic2026 line of the new
# file must equal the old line (the union only appends columns, so an old line
# plus one empty field per new column); otherwise another source changed under
# us and the run stops BEFORE overwriting. AUSPOL_CAND_ALLOW_OTHER_CHANGE=1
# overrides, for a deliberate rebuild of an older election.
PREV <- file.path(dirname(OUT), "snapshots-candidacies-prev-build.csv")
.cov <- function(D, label) {
  v <- D[election == "vic2026"]
  cls <- c("ALP", "LNP", "GRN", "ONP", "IND")
  tot <- uniqueN(v$seat)
  r <- vapply(cls, function(k) uniqueN(v$seat[v$party == k]), 1L)
  n <- vapply(cls, function(k) sum(v$party == k), 1L)
  cat(sprintf("BC11 %-7s vic2026 rows=%d seats=%d | seats with class (rows): %s\n", label, nrow(v), tot,
              paste(sprintf("%s %d/%d (n=%d)", cls, r, tot, n), collapse = "  ")))
}
.old_exists <- file.exists(OUT)
.old_v <- if (.old_exists) fread(OUT, showProgress = FALSE) else NULL
if (!is.null(.old_v)) .cov(.old_v, "BEFORE")
.cov(C, "AFTER")
# Column coverage on the union: these must be fully populated for vic2026, and no
# column of the whole file may be 100% empty.
.v <- C[election == "vic2026"]
.need <- c("election", "region", "year", "seat", "name", "party", "party_raw", "source", "party_conflict", "class_rule")
if (anyDuplicated(data.table(seat = normalise_seat(.v$seat), k = .key(.v$name))))
  stop("BC11! duplicate (seat, person) within vic2026: ", paste(unique(.v$name[duplicated(data.table(seat = normalise_seat(.v$seat), k = .key(.v$name)))]), collapse = "; "))
cat(sprintf("BC11 vic2026 rows after merge: %d (no duplicate seat+person)
", nrow(.v)))
.emptyv <- .need[vapply(.need, function(k) any(is.na(.v[[k]]) | (is.character(.v[[k]]) & !nzchar(.v[[k]]))), NA)]
if (length(.emptyv)) stop("BC11! vic2026 required column(s) not fully populated: ", paste(.emptyv, collapse = ", "))
.cv <- vapply(names(C), function(k) mean(!is.na(C[[k]]) & !(is.character(C[[k]]) & !nzchar(C[[k]]))), 0)
.dead <- names(.cv)[.cv == 0]
# party_ab and party_alt only ever come from ABC's list, so with no ABC file
# (the documented Wikipedia-only fallback, announced at BC10a) they are empty by
# construction. Exempt them in that case only, and say so.
if (!any(.v$source %in% c("abc", "both"))) {
  .exempt <- intersect(.dead, c("party_ab", "party_alt"))
  if (length(.exempt))
    cat(sprintf("BC11 no ABC rows: %s 100%% empty by construction (Wikipedia-only fallback), not a failure\n",
                paste(.exempt, collapse = ", ")))
  .dead <- setdiff(.dead, .exempt)
}
if (length(.dead)) stop("BC11! column(s) 100% empty after the union: ", paste(.dead, collapse = ", "))
.cvv <- vapply(names(.v), function(k) mean(!is.na(.v[[k]])), 0)
cat(sprintf("BC11 vic2026 column coverage (n=%d): %s\n", nrow(.v),
            paste(sprintf("%s %.0f%%", names(.cvv), 100 * .cvv), collapse = ", ")))
cat(sprintf("BC11 vic2026 `source`: %s\n", paste(sprintf("%s=%d", names(table(.v$source)), table(.v$source)), collapse = " ")))
C <- .decode_all(C, "late sources (vic2026, nsw2027)")
.left <- vapply(C, function(v) is.character(v) && any(grepl("&(#[0-9]+|#[xX][0-9a-fA-F]+|[a-zA-Z]+);", v)), logical(1))
if (any(.left)) stop("BCH! HTML entity left after decoding in column(s): ", paste(names(C)[.left], collapse = ", "))
if (.old_exists) invisible(file.copy(OUT, PREV, overwrite = TRUE))
fwrite(C, OUT)
if (.old_exists) {
  o <- readLines(PREV, encoding = "UTF-8", warn = FALSE); nw <- readLines(OUT, encoding = "UTF-8", warn = FALSE)
  n_new <- length(strsplit(nw[1], ",", fixed = TRUE)[[1]]) - length(strsplit(o[1], ",", fixed = TRUE)[[1]])
  stopifnot(n_new >= 0L, startsWith(nw[1], o[1]))
  # vic2026 and nsw2027 are the provisional (pre-nomination) elections, rebuilt
  # from their candidate lists every run; every other line must be unchanged.
  .prov <- function(x) startsWith(x, "vic2026,") | startsWith(x, "nsw2027,")
  ov <- o[-1][!.prov(o[-1])]; nv <- nw[-1][!.prov(nw[-1])]
  same <- length(ov) == length(nv) && all(paste0(ov, strrep(",", n_new)) == nv)
  cat(sprintf("BC11 rows outside vic2026/nsw2027 byte-identical to the previous file (+%d empty new column field(s)): %s  (n=%d old, %d new)\n",
              n_new, same, length(ov), length(nv)))
  if (!same && !identical(Sys.getenv("AUSPOL_CAND_ALLOW_OTHER_CHANGE"), "1")) {
    file.copy(PREV, OUT, overwrite = TRUE)
    stop("BC11! rows outside vic2026/nsw2027 changed: another source moved. Old file restored; set AUSPOL_CAND_ALLOW_OTHER_CHANGE=1 to accept.")
  }
}

cat(sprintf("\nBC9  %d candidacies across %d elections -> %s\n",
            nrow(C), uniqueN(C$election), OUT))
print(C[, .(candidates = .N, seats = uniqueN(seat),
            ind = sum(party == "IND"),
            ind_breakouts = sum(party == "IND" & breakout),
            nonmajor_breakouts = sum(!party %in% c("ALP","LNP","NAT") & breakout)),
        by = .(election)][order(election)], row.names = FALSE)
cat(sprintf("\nBC9  non-major breakouts in total: %d  (the salience corpus had 21)\n",
            C[!party %in% c("ALP","LNP","NAT") & breakout == TRUE, .N]))
