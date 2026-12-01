# The PREVIOUS election's postal and absent vote share by seat, for every election whose predecessor publishes votes
# by type. Read by R/vote_type_adjust.R when AUSPOL_VOTE_TYPE_FEAT is on
# (plans/prereg-vote-type-followup-2026-12-01.md).
#
# Run:  Rscript scripts/build_prev_vote_type_share.R [--out=PATH]
# Out:  external/reference/vote-type/prev-vote-type-share.csv (pair, seat, prev_el, prev_postal, prev_absent; % of
#       formal votes; TRACKED in git, so every checkout and worktree reads one vintage), or PATH.
#       Rerun by rebuild_forecasts.sh when AUSPOL_VOTE_TYPE_FEAT is on; commit the table when it changes.
#
# Sources: state booth files output/booths/*-booth-fp.csv (vote type per row); federal: the candidate file's postal
# and absent columns (output/candidacies.csv, 2004 on). Labels as in scripts/vote_type_screen.R: "absent" anywhere in
# the label is absent (out-of-district votes, incl. "absent early"); "postal" or "by post" is postal.
#
# LEAKAGE: the value for election X comes only from the election immediately BEFORE X in the same jurisdiction, a
# counted result public years ahead of X. An election whose predecessor has no split (sa2026, nsw2015) gets no rows
# rather than an older election's value. Log codes VTB1-VTB2.
suppressPackageStartupMessages(library(data.table))
args <- commandArgs(trailingOnly = TRUE)
OUT <- sub("^--out=", "", c(grep("^--out=", args, value = TRUE), "--out=external/reference/vote-type/prev-vote-type-share.csv")[1])
NO_SPLIT <- c("sa2018", "sa2022", "nsw2011")   # ordinary vs "declaration" only

files <- list.files("output/booths", pattern = "-booth-fp\\.csv$", full.names = TRUE)
files <- files[!grepl("^fed", basename(files))]
st <- rbindlist(lapply(files, function(f) {
  b <- fread(f, encoding = "UTF-8", select = c("election", "district", "vote_type", "votes"),
             colClasses = list(character = c("district", "vote_type")))
  b[, .(votes = sum(votes, na.rm = TRUE)), by = .(election, seat = district, vote_type)]
}))
st <- st[!(election %in% NO_SPLIT)]
st[, v := tolower(vote_type)]
st <- st[, .(tot = sum(votes), postal = sum(votes[grepl("postal|by post", v) & !grepl("absent", v)]),
             absent = sum(votes[grepl("absent", v)])), by = .(election, seat)]
cand <- fread("output/candidacies.csv", encoding = "UTF-8")
fed <- cand[grepl("^fed", election), .(tot = sum(ordinary + absent + provisional + prepoll + postal, na.rm = TRUE),
                                       postal = sum(postal, na.rm = TRUE), absent = sum(absent, na.rm = TRUE)),
            by = .(election, seat)]
seat <- rbind(fed, st)[tot > 0 & postal + absent > 0]   # an "all votes" seat (vic2014, vic2018 Ripon) has no split
seat[, `:=`(postal_sh = 100 * postal / tot, absent_sh = 100 * absent / tot)]
# an election only "has" a type if the commission separates it statewide
has <- seat[, .(has_postal = sum(postal) / sum(tot) > 0.02, has_absent = sum(absent) / sum(tot) > 0.01), by = election]
seat <- merge(seat, has, by = "election")
seat[!(has_postal), postal_sh := NA_real_]; seat[!(has_absent), absent_sh := NA_real_]

el <- unique(cand[, .(election)])
el[, `:=`(juris = sub("[0-9]+$", "", election), year = as.integer(sub("^[a-z]+", "", election)))]
setorder(el, juris, year)
el[, prev_el := shift(election), by = juris]
el <- el[!is.na(prev_el) & prev_el %in% seat$election]
seats <- unique(cand[election %in% el$election, .(pair = election, seat)])
seats <- merge(seats, el[, .(pair = election, prev_el)], by = "pair")
out <- merge(seats, seat[, .(prev_el = election, seat, prev_postal = round(postal_sh, 3), prev_absent = round(absent_sh, 3))],
             by = c("prev_el", "seat"))
setcolorder(out, c("pair", "seat", "prev_el", "prev_postal", "prev_absent")); setorder(out, pair, seat)
cov <- merge(seats[, .(seats = .N), by = pair],
             out[, .(with_value = .N, mean_postal = round(mean(prev_postal), 1), mean_absent = round(mean(prev_absent), 1)), by = pair],
             by = "pair", all.x = TRUE)
cat("VTB1 previous election's postal and absent share: seats with a value / seats, and the means (% of formal votes):\n")
print(merge(cov, el[, .(pair = election, prev_el)], by = "pair")[order(pair)], nrows = 100)
stopifnot(nrow(out) > 1500, !anyDuplicated(out[, .(pair, seat)]),
          all(is.na(out$prev_postal) | (out$prev_postal > 0 & out$prev_postal < 60)),
          all(is.na(out$prev_absent) | (out$prev_absent >= 0 & out$prev_absent < 60)),
          "vic2026" %in% out$pair, out[pair == "vic2026", .N] >= 80,
          sum(!is.na(out$prev_postal)) > 1500, sum(!is.na(out$prev_absent)) > 1500)
dir.create(dirname(OUT), showWarnings = FALSE, recursive = TRUE)
fwrite(out, OUT)
cat(sprintf("VTB2 wrote %s: %d rows, %d elections\n", OUT, nrow(out), uniqueN(out$pair)))
