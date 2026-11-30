# WHAT SWUNG, files 2 and 3: cuts ready to chart, and one row per booth for maps. Reads seats.rds from build_seats.R.
options(auspol.root = normalizePath(".")); suppressMessages({ library(data.table); devtools::load_all(quiet = TRUE) })
out <- "C:/night28/swung"; X <- readRDS(file.path(out, "seats.rds")); S <- X$S
CL <- c("alp", "lnp", "grn", "onp", "ind", "oth_right", "oth")
# ---- cuts: vote-weighted like-for-like swing by group (weights: matched 2026 votes) ----
cut1 <- function(by, label) { g <- S[, c(list(n_seats = .N, matched_votes_2026 = sum(matched_votes_2026)),
    setNames(lapply(CL, function(c0) round(weighted.mean(get(paste0("mswing_", c0)), matched_votes_2026), 2)), paste0("mswing_", CL)),
    setNames(lapply(CL, function(c0) round(weighted.mean(get(paste0("mbase_", c0)), matched_votes_2026), 2)), paste0("mbase_", CL)),
    list(seats_changed_hands = sum(changed_hands))), by = by]
  setnames(g, by, "group"); g[, group := as.character(group)]; cbind(data.table(cut = label), g) }
qb <- function(col, label) { q <- cut(S[[col]], quantile(S[[col]], 0:4 / 4), include.lowest = TRUE, labels = c("lowest quarter", "second quarter", "third quarter", "highest quarter"))
  S[, .qq := q]; r <- cut1(".qq", label); S[, .qq := NULL]
  rng <- tapply(S[[col]], q, function(v) sprintf("%.1f to %.1f", min(v), max(v))); r[, band_range := rng[group]]; r }
demo <- c(edu_bachelor_plus = "Share with a bachelor degree or higher", median_household_income_wk = "Median weekly household income",
          born_overseas = "Share born overseas", age_65plus = "Share aged 65 and over", tenure_renting = "Share of homes rented",
          tenure_mortgage = "Share of homes with a mortgage", occ_technicians_trades = "Share of workers who are technicians or tradespeople",
          ind_agriculture = "Share of workers in agriculture", travel_public_transport = "Share commuting by public transport",
          rel_no_religion = "Share with no religion", lote_home = "Share speaking a language other than English at home", dwelling_separate_house = "Share of homes that are separate houses")
stopifnot(all(names(demo) %in% names(S)))
S[, .all := "Victoria"]; Cc <- rbindlist(c(list(cut1(".all", "Statewide"), cut1("region", "Upper-house region"), cut1("seat_type", "Seat type"), cut1("margin_band_2022", "2022 margin band (points over 50)"), cut1("winner_2022", "Party that held the seat"),
                       cut1("metro", "Melbourne (1) v country (0)")), lapply(names(demo), function(d) qb(d, demo[[d]]))), fill = TRUE)
fwrite(Cc, file.path(out, "what-swung-cuts-vic2026.csv"))
cat("WC1 cuts rows", nrow(Cc), "\n"); print(Cc[cut %in% c("Seat type", "Upper-house region", "Share with a bachelor degree or higher"), .(cut, group, n_seats, mswing_alp, mswing_lnp, mswing_onp, mswing_grn, seats_changed_hands, band_range)])
# seats ranked: biggest and smallest swings, changed hands
rk <- S[, .(district, region, seat_type, winner_2022, model_favourite, model_favourite_prob, changed_hands, tcp_winner_pct_2022, model_final_two, model_leader_tcp_q50,
            mswing_alp, mswing_lnp, mswing_onp, mswing_grn, mswing_ind, mbase_alp, mbase_lnp, mbase_onp, mbase_grn, mbase_ind, fp_alp_2026, fp_lnp_2026, fp_onp_2026, fp_grn_2026, counted_pct_of_enrolment, matched_share_of_2026_votes)]
fwrite(rk[order(mswing_alp)], file.path(out, "what-swung-seat-ranking-vic2026.csv"))
# ---- booths: one row per booth or vote type, matched to 2022 ----
snap <- night_web_latest("C:/night28/web"); w <- night_web_read(snap)
conv <- vec_web_booth_table(w$fp, w$tcp, places = fread("external/reference/vec/2026/voting-locations/places-2026.csv"))
L <- as.data.table(conv$live); L[is.na(votes), votes := 0L]; L[, kls := tolower(classify_party(party))]
R <- fread("output/booths-vic2026-ref.csv"); R[is.na(votes), votes := 0L]; R[, kls := tolower(classify_party(party))]
nk <- function(x) gsub("[^a-z]", "", tolower(x)); NM <- sort(unique(L$district)); R[, district := NM[match(nk(district), nk(NM))]]
bw <- function(D, sfx) { x <- D[, .(v = sum(votes)), by = .(district, booth, booth_type, kls)]; x[, tot := sum(v), by = .(district, booth, booth_type)]; x <- x[tot > 0]
  y <- dcast(x, district + booth + booth_type + tot ~ kls, value.var = "v", fill = 0); for (c0 in setdiff(CL, names(y))) y[, (c0) := 0]
  for (c0 in CL) y[, (c0) := round(100 * get(c0) / tot, 2)]; setnames(y, c("tot", CL), c(paste0("votes_", sfx), paste0("fp_", CL, "_", sfx))); y[] }
B <- merge(bw(L, "2026"), bw(R, "2022"), by = c("district", "booth", "booth_type"), all.x = TRUE)
for (c0 in CL) B[, (paste0("swing_", c0)) := round(get(paste0("fp_", c0, "_2026")) - get(paste0("fp_", c0, "_2022")), 2)]
B[, matched_2022 := !is.na(votes_2022)]
# coordinates, in order of trust: (1) the 2022 by-booth file, same district and booth name; (2) the 2026 geocode file;
# (3) the 2022 file by booth name alone (a booth shared with a neighbouring district), kept ONLY within 30 km of the
# district's own booths, because a name can repeat across the state. Anything else has no coordinates.
G <- fread("output/booths/vic2022-booth-tcp.csv")[!is.na(lat), .(district, booth, lat, lon)]; G[, district := NM[match(nk(district), nk(NM))]]
g1 <- unique(G, by = c("district", "booth")); B <- merge(B, g1, by = c("district", "booth"), all.x = TRUE); B[, coord_source := ifelse(is.na(lat), NA_character_, "2022 file, same district")]
g26 <- fread("external/reference/vec/2026/voting-locations/places-2026-geo.csv")[ok == TRUE, .(district, booth, la, lo)]
B <- merge(B, g26, by = c("district", "booth"), all.x = TRUE); B[is.na(lat) & !is.na(la), `:=`(lat = la, lon = lo, coord_source = "2026 address geocode")]; B[, c("la", "lo") := NULL]
cen <- B[!is.na(lat), .(clat = median(lat), clon = median(lon)), by = district]
g3 <- G[, .(nlat = lat[1], nlon = lon[1], n_places = uniqueN(paste(round(lat, 3), round(lon, 3)))), by = booth]
B <- merge(merge(B, g3, by = "booth", all.x = TRUE), cen, by = "district", all.x = TRUE)
B[, km := 111 * sqrt((nlat - clat)^2 + (cos(clat * pi / 180) * (nlon - clon))^2)]
B[is.na(lat) & !is.na(nlat) & n_places == 1L & !is.na(km) & km <= 30, `:=`(lat = nlat, lon = nlon, coord_source = "2022 file, booth name in a neighbouring district")]
cat("WB0 coordinates by source:
"); print(B[booth_type == "ordinary", .N, by = coord_source]); B[, c("nlat", "nlon", "n_places", "clat", "clon", "km") := NULL]
B[booth_type != "ordinary", `:=`(lat = NA_real_, lon = NA_real_)]
B <- merge(B, S[, .(district, region, seat_type)], by = "district")
setcolorder(B, c("district", "region", "seat_type", "booth", "booth_type", "lat", "lon", "matched_2022", "votes_2026", "votes_2022"))
fwrite(B, file.path(out, "what-swung-booths-vic2026.csv"))
cat(sprintf("WB1 booth rows %d (ordinary %d, vote types %d); matched to 2022: %d; ordinary booths with coordinates: %d of %d; snapshot %s\n", nrow(B), sum(B$booth_type == "ordinary"), sum(B$booth_type != "ordinary"),
            sum(B$matched_2022), sum(B$booth_type == "ordinary" & !is.na(B$lat)), sum(B$booth_type == "ordinary"), basename(snap)))
stopifnot(all(B[!is.na(lat)]$lat < -33.9 & B[!is.na(lat)]$lat > -39.3), all(B[!is.na(lon)]$lon > 140.9 & B[!is.na(lon)]$lon < 150.1))   # inside Victoria
big <- B[matched_2022 == TRUE & booth_type == "ordinary" & votes_2026 >= 300]
cat("WB2 biggest booth swings among matched ordinary booths with 300+ votes (n", nrow(big), "):\n")
print(big[order(swing_alp)][1:6, .(district, booth, votes_2026, fp_alp_2022, fp_alp_2026, swing_alp, swing_onp, swing_lnp)])
print(big[order(-swing_onp)][1:6, .(district, booth, votes_2026, fp_onp_2026, swing_onp, swing_alp, swing_lnp)])
print(big[order(-swing_alp)][1:4, .(district, booth, votes_2026, fp_alp_2022, fp_alp_2026, swing_alp)])
print(big[order(-swing_grn)][1:4, .(district, booth, votes_2026, fp_grn_2022, fp_grn_2026, swing_grn, swing_alp)])
