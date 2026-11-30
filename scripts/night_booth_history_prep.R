# BOOTH HISTORY TABLES FOR THE NIGHT MODEL (lane E, docs/plans/prereg-night-booth-history-2026-12-01.md).
#
#   Rscript scripts/night_booth_history_prep.R --out=<dir outside output/>
#
# Writes <dir>/<election>.csv for every booth first-preference set we hold, in the night schema
# (district, booth, booth_type, candidate, party, votes) plus `cls`:
#   state: output/booths/<election>-booth-fp.csv (vic2006-22, nsw2011-23, qld2015-24, sa2018-26, wa2005-25)
#   federal: output/booths-fed2019/2022/2025.csv (already night schema) and external/reference/aec/booths/fed2016-<STATE>.csv
#            (NSW, QLD, SA, VIC only; ordinary votes only)
# Class from output/candidacies.csv (election, seat, surname), else classify_party(party_raw, code = party_raw); `party`
# is written as a name classify_party() files under that class, so night_booth_update() reads the same class.
# booth_type from vote_type: ordinary; postal (any "postal" / "by post"); absent; early (prepoll / pre-poll / early /
# ivote); everything else provisional. The mapping is printed per election.
# Never writes under output/. Check codes NBHP1-NBHP3.
options(auspol.root = normalizePath("."))
suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
a <- commandArgs(trailingOnly = TRUE)
flag <- function(name, default = NULL) { h <- grep(paste0("^--", name, "="), a, value = TRUE); if (length(h)) sub("^[^=]*=", "", h[1]) else default }
out_dir <- flag("out"); if (is.null(out_dir)) stop("NBHP1! --out=<dir> is required")
if (grepl("(^|[/\\\\])output([/\\\\]|$)", normalizePath(out_dir, winslash = "/", mustWork = FALSE))) stop("NBHP1! --out must not be under output/")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

canon <- c(ALP = "Australian Labor Party", LNP = "Liberal National Party", GRN = "The Greens", ONP = "One Nation",
           IND = "Independent", OTH = "Other", OTH_RIGHT = "Family First", OTH_LEFT = "Animal Justice Party")
canon <- canon[unname(classify_party(canon)) == names(canon)]   # keep only names that classify to their own label
map_type <- function(vt) {
  v <- tolower(trimws(vt)); out <- rep("provisional", length(v))
  out[grepl("prepoll|pre-poll|early|ivote", v)] <- "early"
  out[grepl("absent", v)] <- "absent"
  out[grepl("postal|by post", v)] <- "postal"
  out[v == "ordinary"] <- "ordinary"
  out
}
# name key: the name's letter runs, upper-cased and sorted, so "SURNAME, Given", "SURNAME Given" and "Given SURNAME" agree
skey <- function(x) vapply(strsplit(toupper(gsub("[^A-Za-z ,]", "", ifelse(is.na(x), "", x))), "[ ,]+"), function(z) paste(sort(z[nzchar(z)]), collapse = " "), "")
cand <- fread("output/candidacies.csv", select = c("election", "seat", "name", "party"), showProgress = FALSE)
cand[, k := skey(name)]
cand <- cand[, list(cls_c = if (data.table::uniqueN(party) == 1L) party[1] else NA_character_), by = c("election", "seat", "k")]

finish <- function(d, el) {
  d[is.na(votes), votes := 0]
  cc <- cand[cand$election == el, list(district = seat, k, cls_c)]
  d[, k := skey(candidate)]
  d <- merge(d, cc, by = c("district", "k"), all.x = TRUE, sort = FALSE)
  rawp <- ifelse(is.na(d$party_raw), "", d$party_raw)
  fb <- is.na(d$cls_c) | !d$cls_c %in% names(canon)
  d[, cls := cls_c]
  d$cls[fb] <- classify_party(rawp[fb], code = rawp[fb])
  d$cls[fb & toupper(rawp) %in% c("LAB", "ALP")] <- "ALP"
  d$cls[!d$cls %in% names(canon)] <- "OTH"
  d[, party := unname(canon[cls])]
  stopifnot(all(classify_party(d$party) == d$cls))
  cat(sprintf("NBHP2 %s: %d rows, %d votes, %d districts, %d ordinary booths; class from candidacies %.1f%% of votes\n", el, nrow(d),
              sum(d$votes), uniqueN(d$district), uniqueN(d[booth_type == "ordinary", paste(district, booth)]),
              100 * sum(d$votes[!fb]) / sum(d$votes)))
  print(d[, list(votes = sum(votes)), by = c("booth_type", "cls")][order(booth_type, -votes)][, dcast(.SD, booth_type ~ cls, value.var = "votes", fill = 0)])
  o <- d[, list(district, booth, booth_type, candidate, party, votes, cls)]
  fwrite(o, file.path(out_dir, sprintf("%s.csv", el)))
  invisible(o)
}

state_files <- list.files("output/booths", pattern = "^(vic|nsw|qld|sa|wa)[0-9]{4}-booth-fp[.]csv$", full.names = TRUE)
for (f in state_files) {
  el <- sub("-booth-fp[.]csv$", "", basename(f))
  d <- fread(f, showProgress = FALSE)
  d <- d[d$vote_type != "vote_type"]
  d[, votes := as.numeric(votes)]
  d[, booth_type := map_type(vote_type)]
  m <- d[, list(votes = sum(votes, na.rm = TRUE)), by = c("vote_type", "booth_type")][order(booth_type, -votes)]
  cat(sprintf("\n== %s vote_type -> booth_type\n", el)); print(m, nrows = 60)
  finish(d[, list(district, booth, booth_type, candidate, party_raw, votes)], el)
}
for (yr in c(2019, 2022, 2025)) {
  el <- sprintf("fed%d", yr); d <- fread(sprintf("output/booths-%s.csv", el), showProgress = FALSE)
  cat(sprintf("\n== %s (night schema)\n", el))
  finish(d[, list(district, booth, booth_type, candidate, party_raw = party, votes = as.numeric(votes))], el)
}
f16 <- list.files("external/reference/aec/booths", pattern = "^fed2016-[A-Z]+[.]csv$", full.names = TRUE)
d16 <- rbindlist(lapply(f16, function(f) fread(f, skip = 1, showProgress = FALSE)))
d16 <- d16[, list(district = DivisionNm, booth = PollingPlace, booth_type = "ordinary", candidate = paste0(Surname, ", ", GivenNm),
                  party_raw = ifelse(nzchar(PartyNm), PartyNm, PartyAb), votes = as.numeric(OrdinaryVotes))]
cat(sprintf("\n== fed2016 (%s; ordinary only)\n", paste(sub("[.]csv$", "", basename(f16)), collapse = ", ")))
finish(d16, "fed2016")
cat(sprintf("NBHP3 wrote %d elections to %s\n", length(list.files(out_dir, pattern = "[.]csv$")), out_dir))
