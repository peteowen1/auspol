# Surgically attach official VEC 2026 final results (from scripts/fetch_preferences_vic2026.R)
# onto the 734 vic2026 candidacy rows in output/candidacies.csv without modifying any other election.
options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
suppressMessages(library(data.table))

CAND_F <- "output/candidacies.csv"
RES_F  <- file.path(election_data_path(), "vec-2026-vic-candidates.csv")
stopifnot(file.exists(CAND_F), file.exists(RES_F))

C <- fread(CAND_F, showProgress = FALSE)
R26 <- fread(RES_F, showProgress = FALSE)
stopifnot(all(c("seat", "cand", "party", "fp_votes", "pcv", "elected") %in% names(R26)))

C_other_before <- C[election != "vic2026"]
V <- copy(C[election == "vic2026"])
stopifnot(nrow(V) == nrow(R26), nrow(V) == 734L)

rn <- function(s, nm) paste(normalise_seat(s), toupper(gsub("[^A-Za-z]", "", nm)), sep = "\r")
fk <- function(s, nm) paste(normalise_seat(s), gsub("[^a-z]", "", tolower(sub(",.*$", "", nm))),
                            substr(gsub("[^a-z]", "", tolower(sub("^[^,]*,", "", nm))), 1, 1), sep = "\r")

R26[, .rk := rn(seat, cand)]
R26[, .tot := sum(fp_votes), by = seat]
V[, .rk := rn(seat, name)]
m <- match(V$.rk, R26$.rk)
miss <- which(is.na(m))
if (length(miss)) m[miss] <- match(fk(V$seat[miss], V$name[miss]), fk(R26$seat, R26$cand))
if (anyNA(m) || anyDuplicated(m)) {
  stop(sprintf("vic2026 candidacy match failed: %d NA, %d duplicates", sum(is.na(m)), sum(duplicated(m))))
}

# Attach official final votes, pcv, elected, tot, breakout
V[, `:=`(
  votes = as.integer(round(R26$fp_votes[m])),
  pcv = as.numeric(R26$pcv[m]),
  elected = as.logical(R26$elected[m]),
  tot = as.integer(round(R26$.tot[m])),
  breakout = !party %in% c("ALP", "LNP", "NAT") & as.numeric(R26$pcv[m]) >= 20
)]
V[, .rk := NULL]

# Compute party-level swing vs vic2022 where available
p22 <- C[election == "vic2022", .(pcv22 = sum(pcv, na.rm = TRUE)), by = .(s = normalise_seat(seat), party)]
V[, .s := normalise_seat(seat)]
V <- merge(V, p22, by.x = c(".s", "party"), by.y = c("s", "party"), all.x = TRUE, sort = FALSE)
V[, swing := ifelse(is.finite(pcv22), pcv - pcv22, NA_real_)]
V[, c(".s", "pcv22") := NULL]
setcolorder(V, names(C))
setorder(V, seat, -pcv)

stopifnot(sum(is.finite(V$votes)) == 734L,
          sum(V$elected %in% TRUE) == 88L,
          uniqueN(V$seat) == 88L)

# Reassemble and assert every non-vic2026 row is untouched
out <- rbindlist(list(C_other_before, V), use.names = TRUE)
setorder(out, election, seat, -pcv)
stopifnot(nrow(out) == nrow(C), nrow(out[election != "vic2026"]) == nrow(C_other_before))

fwrite(out, CAND_F)
cat(sprintf("OK attached vic2026 official results: 734/734 candidacies, 88/88 winners (%s), total votes %s -> %s\n",
            paste(sprintf("%s=%d", names(table(V[elected == TRUE]$party)), as.integer(table(V[elected == TRUE]$party))), collapse = ", "),
            format(sum(V$votes), big.mark = ","), CAND_F))
