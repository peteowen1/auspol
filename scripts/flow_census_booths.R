# Lane B of docs/plans/more-flow-data-2026-12-01.md, step 2: every booth with a two-candidate count, oriented,
# with its first preferences by role (left / right / excluded class) and its catchment's Census profile.
#
# Reads output/booths/*-booth-{fp,tcp}.csv (state) and external/reference/aec/booths/ (federal, NSW/QLD/SA/VIC),
# plus AUSPOL_FLOW_CENSUS_DIR/sa1-census-2021.csv from scripts/flow_census_prep.R. Writes ONLY to
# AUSPOL_FLOW_CENSUS_DIR: fc-votes.csv, fc-booths.csv, fc-pairs.csv, fc-coverage.csv.
# Run: powershell.exe -Command 'Rscript "scripts/flow_census_booths.R"'
options(auspol.root = normalizePath("."))
suppressMessages(devtools::load_all(quiet = TRUE))
suppressPackageStartupMessages({ library(data.table); library(sf) })
OUT <- Sys.getenv("AUSPOL_FLOW_CENSUS_DIR", "")
if (!nzchar(OUT) || grepl("(^|/)output(/|$)", normalizePath(OUT, winslash = "/", mustWork = FALSE))) stop("bad AUSPOL_FLOW_CENSUS_DIR")
STATE_ELECTIONS <- c("vic2006", "vic2010", "vic2014", "vic2018", "vic2022", "qld2020", "qld2024", "sa2018", "sa2022", "sa2026")
FED <- c(`2016` = 20499L, `2019` = 24310L, `2022` = 27966L, `2025` = 31496L)
FED_STATES <- c("NSW", "QLD", "SA", "VIC")
# Booths that draw from everywhere: excluded from catchments and fitting, kept in seat totals.
NONLOCAL <- "(early|evc|pre-?poll|ppvc|mobile|hospital|special|divisional|office|absent|postal|declaration|provisional|marked|interstate|telephone|sitting day|evac|\\bvotes\\b|^ev )"
nkey <- function(x) gsub("\\s+", " ", trimws(gsub("[^a-z0-9 ]", " ", tolower(gsub("\\(.*?\\)", "", x)))))

# ------------------------------------------------------------------ state booth files
sv <- list(); st_coords <- list()
for (e in STATE_ELECTIONS) {
  fp <- fread(sprintf("output/booths/%s-booth-fp.csv", e), showProgress = FALSE)
  tc <- fread(sprintf("output/booths/%s-booth-tcp.csv", e), showProgress = FALSE)
  st <- toupper(sub("[0-9]+$", "", e))
  fp[, cls := classify_party(party_raw)]
  ckey <- unique(fp[, list(district, candidate, cls)])
  ckey <- ckey[!duplicated(ckey[, list(district, candidate)])]
  pr <- unique(tc[, list(district, candidate, party_raw)])
  pr <- merge(pr, ckey, by = c("district", "candidate"), all.x = TRUE)
  pr[is.na(cls), cls := classify_party(party_raw)]
  pr <- pr[order(district, candidate)]
  nper <- pr[, .N, by = district]
  if (any(nper$N != 2L)) cat(sprintf("FCB0 %s: %d district(s) without exactly two counted candidates dropped: %s\n", e,
                                     sum(nper$N != 2L), paste(head(nper[N != 2L, district], 5), collapse = ", ")))
  pr <- pr[district %in% nper[N == 2L, district]]
  pp <- pr[, list(ca = candidate[1], cb = candidate[2], ka = cls[1], kb = cls[2]), by = district]
  o <- flow_census_orient(pp$ka, pp$kb)
  pp[, `:=`(left = o$left, right = o$right, pairing = o$pairing,
            cand_left = ifelse(o$a_is_left, ca, cb), cand_right = ifelse(o$a_is_left, cb, ca))]
  pp[, `:=`(election = e, state = st)]
  fp <- merge(fp, pp[, list(district, cand_left, cand_right)], by = "district")
  fp[, role := fifelse(candidate == cand_left, "L", fifelse(candidate == cand_right, "R", cls))]
  tc <- merge(tc, pp[, list(district, cand_left, cand_right)], by = "district")
  tc[, side := fifelse(candidate == cand_left, "L", fifelse(candidate == cand_right, "R", NA_character_))]
  v1 <- fp[, list(votes = sum(votes)), by = list(district, booth, vote_type, role)]
  v2 <- tc[!is.na(side), list(votes = sum(votes)), by = list(district, booth, vote_type, role = paste0("tcp_", side))]
  v <- rbind(v1, v2); v[, `:=`(election = e, state = st)]
  sv[[e]] <- list(v = v, pairs = pp)
  # coordinates carried by the file itself
  if ("lat" %in% names(fp)) {
    cc <- unique(fp[is.finite(lat) & is.finite(lon) & lat != 0, list(district, booth, lat, lon)])
    cc <- cc[!duplicated(cc[, list(district, booth)])]
    if (nrow(cc)) st_coords[[e]] <- cbind(cc, election = e, state = st)
  }
}

# ------------------------------------------------------------------ federal booth files
fv <- list(); fed_coords <- list(); fed_pp_names <- list()
A <- "external/reference/aec/booths"
for (yr in names(FED)) {
  e <- paste0("fed", yr); ev <- FED[[yr]]
  pp <- fread(file.path(A, sprintf("pp-fed%s.csv", yr)), skip = 1, showProgress = FALSE)
  pp <- pp[, list(PollingPlaceID, state = State, lat = Latitude, lon = Longitude, PollingPlaceNm)]
  fed_pp_names[[yr]] <- pp
  tcr <- fread(file.path(A, "raw-tcp", sprintf("HouseTcpByCandidateByPollingPlaceDownload-%d.csv", ev)), skip = 1,
               showProgress = FALSE)
  for (st in FED_STATES) {
    f <- file.path(A, sprintf("fed%s-%s.csv", yr, st))
    if (!file.exists(f)) { cat(sprintf("FCB1 %s %s: no first-preference file\n", e, st)); next }
    fp <- fread(f, skip = 1, showProgress = FALSE)
    # The AEC file carries the booth's informal votes as candidate 999 "Informal": not a candidate.
    fp <- fp[fp$CandidateID != 999L & fp$Surname != "Informal"]
    fp <- fp[, list(district = DivisionNm, PollingPlaceID, booth = PollingPlace, CandidateID,
                    cls = classify_party(PartyNm, PartyAb), votes = OrdinaryVotes)]
    tc <- tcr[StateAb == st, list(district = DivisionNm, PollingPlaceID, CandidateID, votes = OrdinaryVotes)]
    ck <- unique(fp[, list(district, CandidateID, cls)])
    pr <- unique(tc[, list(district, CandidateID)])
    pr <- merge(pr, ck, by = c("district", "CandidateID"), all.x = TRUE)
    stopifnot(!anyNA(pr$cls))
    pr <- pr[order(district, CandidateID)]
    nper <- pr[, .N, by = district]
    pr <- pr[district %in% nper[N == 2L, district]]
    pq <- pr[, list(ca = CandidateID[1], cb = CandidateID[2], ka = cls[1], kb = cls[2]), by = district]
    o <- flow_census_orient(pq$ka, pq$kb)
    pq[, `:=`(left = o$left, right = o$right, pairing = o$pairing,
              cand_left = ifelse(o$a_is_left, ca, cb), cand_right = ifelse(o$a_is_left, cb, ca))]
    pq[, `:=`(election = e, state = st)]
    fp <- merge(fp, pq[, list(district, cand_left, cand_right)], by = "district")
    fp[, role := fifelse(CandidateID == cand_left, "L", fifelse(CandidateID == cand_right, "R", cls))]
    tc <- merge(tc, pq[, list(district, cand_left, cand_right)], by = "district")
    tc[, side := fifelse(CandidateID == cand_left, "L", fifelse(CandidateID == cand_right, "R", NA_character_))]
    bn <- unique(fp[, list(PollingPlaceID, booth)])
    v1 <- fp[, list(votes = sum(votes)), by = list(district, PollingPlaceID, role)]
    v2 <- tc[!is.na(side), list(votes = sum(votes)), by = list(district, PollingPlaceID, role = paste0("tcp_", side))]
    v <- rbind(v1, v2)
    v <- merge(v, bn, by = "PollingPlaceID", all.x = TRUE)
    v[, booth := paste0(booth, " #", PollingPlaceID)]
    v[, `:=`(vote_type = "ordinary", election = e, state = st)]
    cc <- merge(bn, pp[, list(PollingPlaceID, lat, lon)], by = "PollingPlaceID")
    cc <- unique(cc[is.finite(lat) & is.finite(lon) & lat != 0])
    fed_coords[[paste(e, st)]] <- merge(unique(v[, list(district, PollingPlaceID, booth)]), cc[, list(PollingPlaceID, lat, lon)],
                                        by = "PollingPlaceID")[, list(district, booth, lat, lon, election = e, state = st)]
    fv[[paste(e, st)]] <- list(v = v[, list(district, booth, vote_type, role, votes, election, state)], pairs = pq)
  }
}

V <- rbindlist(c(lapply(sv, `[[`, "v"), lapply(fv, `[[`, "v")), use.names = TRUE)
P <- rbindlist(c(lapply(sv, function(z) z$pairs[, list(election, state, district, left, right, pairing)]),
                 lapply(fv, function(z) z$pairs[, list(election, state, district, left, right, pairing)])), use.names = TRUE)
cat(sprintf("FCB2 %d vote rows, %d seat-elections, %d elections\n", nrow(V), nrow(P), uniqueN(P$election)))

# ------------------------------------------------------------------ booths and their coordinates
B <- unique(V[, list(election, state, district, booth, vote_type)])
B[, local := vote_type == "ordinary" & !grepl(NONLOCAL, tolower(booth), perl = TRUE)]
own <- rbindlist(c(st_coords, fed_coords), use.names = TRUE)
B <- merge(B, own[, list(election, district, booth, lat, lon)], by = c("election", "district", "booth"), all.x = TRUE)
B[, coord_src := fifelse(is.finite(lat), "own", NA_character_)]
# name lookup within the state: other state elections' coordinates first, then federal polling places, newest first
look <- rbind(
  rbindlist(st_coords)[, list(state, key = nkey(booth), lat, lon, src = "state file", rank = 1L,
                              yr = as.integer(sub("^[a-z]+", "", election)))],
  rbindlist(lapply(names(fed_pp_names), function(y) fed_pp_names[[y]][, list(state, key = nkey(PollingPlaceNm), lat, lon,
                                                                              src = "federal polling place", rank = 2L, yr = as.integer(y))])))
look <- look[is.finite(lat) & lat != 0 & nzchar(key)]
setorder(look, state, key, rank, -yr)
look <- look[!duplicated(look[, list(state, key)])]
need <- which(!is.finite(B$lat) & B$local)
mk <- match(paste(B$state[need], nkey(B$booth[need])), paste(look$state, look$key))
B$lat[need] <- look$lat[mk]; B$lon[need] <- look$lon[mk]; B$coord_src[need] <- look$src[mk]
pts <- st_transform(st_as_sf(data.frame(lon = ifelse(is.finite(B$lon), B$lon, 0), lat = ifelse(is.finite(B$lat), B$lat, 0)),
                             coords = c("lon", "lat"), crs = 4326), 3577)
xy <- st_coordinates(pts)
B[, `:=`(x = fifelse(is.finite(lat), xy[, 1], NA_real_), y = fifelse(is.finite(lat), xy[, 2], NA_real_))]

# ------------------------------------------------------------------ Census catchments, per election x state
CEN <- fread(file.path(OUT, "sa1-census-2021.csv"), colClasses = list(character = "SA1"), showProgress = FALSE)
cat(sprintf("FCB3 Census: %d SA1s in %s\n", nrow(CEN), paste(unique(CEN$state), collapse = ", ")))
feat <- names(FLOW_CENSUS_FEATURES)
for (f in c(feat, "n_sa1", "adults")) set(B, j = f, value = NA_real_)
for (g in split(seq_len(nrow(B)), paste(B$election, B$state))) {
  st <- B$state[g[1]]
  cen <- CEN[CEN$state == st]
  idx <- g[B$local[g] & is.finite(B$x[g])]
  if (!nrow(cen) || !length(idx)) next
  near <- flow_census_nearest(cen$x, cen$y, B$x[idx], B$y[idx])
  M <- flow_census_profile(cen, near, length(idx), FLOW_CENSUS_FEATURES)
  for (f in feat) set(B, i = idx, j = f, value = M[, f])
  set(B, i = idx, j = "n_sa1", value = as.numeric(attr(M, "n_sa1")))
  set(B, i = idx, j = "adults", value = as.vector(.fc_sum(cen$adults, near, length(idx))))
}
B[, joined := local & is.finite(n_sa1) & n_sa1 > 0 & stats::complete.cases(B[, feat, with = FALSE])]

# ------------------------------------------------------------------ coverage
tcpb <- unique(V[grepl("^tcp_", role), list(election, district, booth, vote_type)])
B[, has_tcp := paste(election, district, booth, vote_type) %in% paste(tcpb$election, tcpb$district, tcpb$booth, tcpb$vote_type)]
COV <- B[, list(seats = uniqueN(district), booths_local_tcp = sum(local & has_tcp),
                with_coords = sum(local & has_tcp & is.finite(x)),
                coords_by_name = sum(local & has_tcp & coord_src %in% c("state file", "federal polling place")),
                joined_census = sum(joined & has_tcp)), by = list(election, state)]
setorder(COV, election, state)
print(COV)
fwrite(V, file.path(OUT, "fc-votes.csv")); fwrite(B, file.path(OUT, "fc-booths.csv"))
fwrite(P, file.path(OUT, "fc-pairs.csv")); fwrite(COV, file.path(OUT, "fc-coverage.csv"))
cat(sprintf("FCB4 wrote fc-votes (%d), fc-booths (%d; %d joined), fc-pairs (%d)\n", nrow(V), nrow(B), sum(B$joined), nrow(P)))
