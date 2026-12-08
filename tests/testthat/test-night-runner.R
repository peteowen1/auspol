# Election-night runner (R/night_runner.R, map #148). Synthetic feeds only: the real VEC sample lives under external/
# (gitignored), which CI does not have.

nu_booths <- function(alp, lnp, booths, district = "Seat A") {
  data.table::rbindlist(lapply(seq_along(booths), function(i) data.table::data.table(
    district = district, booth = booths[i], booth_type = "ordinary",
    party = c("Australian Labor Party", "Liberal"), votes = c(alp[i], lnp[i]))))
}

nr_min_xml <- function(district) sprintf('<?xml version="1.0" encoding="utf-8"?><MediaFeed xmlns="http://www.vec.vic.gov.au" xmlns:eml="urn:oasis:names:tc:evs:schema:eml"><Election><House><Contests>
<Contest><eml:ContestIdentifier Id="c1"><eml:ContestName>%s</eml:ContestName></eml:ContestIdentifier><PollingDistrictIdentifier Id="100"><Name>%s</Name></PollingDistrictIdentifier><Enrolment>1000</Enrolment><Declared>false</Declared>
<FirstPreferences PollingPlacesExpected="1" PollingPlacesReturned="0" Updated="2026-11-28T19:00:00+11:00"><Candidate Independent="no"><eml:CandidateIdentifier Id="1"><eml:CandidateName>A</eml:CandidateName></eml:CandidateIdentifier><Affiliation><eml:AffiliationIdentifier Id="5"><eml:RegisteredName>X</eml:RegisteredName></eml:AffiliationIdentifier></Affiliation><BallotPosition>1</BallotPosition><Votes>0</Votes></Candidate><Formal><Votes>0</Votes></Formal><Informal><Votes>0</Votes></Informal></FirstPreferences>
<PollingPlaces/></Contest></Contests></House></Election></MediaFeed>', district, district)

nr_setup_files <- function(dir) {
  writeLines('<EML xmlns="urn:oasis:names:tc:evs:schema:eml"><CandidateList><Election><Contest><Candidate><Affiliation><AffiliationIdentifier Id="5"><RegisteredName>Australian Labor Party</RegisteredName></AffiliationIdentifier></Affiliation></Candidate></Contest></Election></CandidateList></EML>',
             file.path(dir, "TestMediaFileCandidatesV2.xml"))
  writeLines('<PollingDistrictList xmlns="http://www.aec.gov.au/xml/schema/mediafeed" xmlns:eml="urn:oasis:names:tc:evs:schema:eml"><PollingDistrict><PollingDistrictIdentifier Id="100"><Name>Alpha District</Name></PollingDistrictIdentifier><PollingPlaces><PollingPlace><PollingPlaceIdentifier Id="9" Name="Alpha North" Classification="VotingCentre" /></PollingPlace><PollingPlace><PollingPlaceIdentifier Id="10" Name="Alpha South" Classification="VotingCentre" /></PollingPlace><PollingPlace><PollingPlaceIdentifier Id="11" Name="Alpha EVC" Classification="EarlyVotingCentre" /></PollingPlace></PollingPlaces></PollingDistrict></PollingDistrictList>',
             file.path(dir, "TestMediaFilePollingLocationsV2.xml"))
}

nr_cand <- function(did, ids, aff, indep, votes) data.table::data.table(
  district_id = did, candidate_id = ids, name = paste("C", ids), ballot_position = seq_along(ids),
  affiliation_id = aff, independent = indep, votes = votes)

# A parsed-snapshot list shaped like vec_feed_read_lh() output: one district (Alpha) with two ordinary booths, one
# early voting centre, one mobile team, postal at district level only; one booth (Alpha South) has not reported.
nr_feed <- function() {
  cands <- nr_cand("100", c("1", "2", "3"), c("5", "8", NA), c(FALSE, FALSE, TRUE), c(70, 60, 10))
  bo <- data.table::rbindlist(list(
    data.table::data.table(district_id = "100", booth_id = "9", booth = "Alpha North", booth_class = "VotingCentre", candidate_id = c("1", "2", "3"), votes = c(20, 10, 2)),
    data.table::data.table(district_id = "100", booth_id = "10", booth = "Alpha South", booth_class = "VotingCentre", candidate_id = c("1", "2", "3"), votes = c(0, 0, 0)),
    data.table::data.table(district_id = "100", booth_id = "11", booth = "Alpha EVC", booth_class = "EarlyVotingCentre", candidate_id = c("1", "2", "3"), votes = c(30, 30, 4)),
    data.table::data.table(district_id = "100", booth_id = "12", booth = "Alpha Mobile", booth_class = "MobileVoting", candidate_id = c("1", "2", "3"), votes = c(5, 4, 1))))
  bty <- data.table::rbindlist(lapply(c("1", "2", "3"), function(cid) data.table::data.table(
    district_id = "100", candidate_id = cid,
    vote_type = c("Ordinary", "EVCEarly", "MobileVotingEarly", "Postal", "Early", "Absent"),
    votes = c(c(`1` = 20, `2` = 10, `3` = 2)[[cid]], c(`1` = 30, `2` = 30, `3` = 4)[[cid]], c(`1` = 5, `2` = 4, `3` = 1)[[cid]],
              c(`1` = 15, `2` = 16, `3` = 3)[[cid]], 0, 0))))
  contests <- data.table::data.table(district_id = "100", district = "Alpha District", enrolment = 1000, booths_expected = 4, booths_returned = 3,
                                     declared = FALSE, formal = 140, informal = 3, updated = "x", tcp_status = "none")
  cands[, votes := c(70, 60, 10)]
  list(contests = contests, candidates = cands, by_type = bty, booths = bo,
       booth_tcp = data.table::data.table(district_id = character(), booth_id = character(), booth = character(), booth_class = character(), candidate_id = character(), votes = numeric()),
       district_tcp = data.table::data.table())
}
nr_lookup <- function() data.table::data.table(affiliation_id = c("5", "8"), registered_name = c("Australian Labor Party - Victorian Branch", "Liberal Party of Australia - Victorian Division"))

test_that("conversion gives the booth table shape: types, names, parties, no double counting", {
  # the district counts by type repeat the booths' votes for ordinary / EVC / mobile: only one of the two may be used
  cv <- night_booth_table(nr_feed(), nr_lookup(), include_late = TRUE)
  L <- cv$live
  expect_named(L, c("district", "booth", "booth_type", "party", "votes", "candidate"))
  expect_false(anyNA(L$candidate[L$votes > 0]))                             # the night class split needs every counted name
  expect_setequal(unique(L$district), "Alpha")                               # " District" suffix gone
  expect_setequal(unique(L$booth_type), c("ordinary", "early", "postal", "absent", "provisional", "marked_as_voted"))
  expect_equal(sum(L$votes[L$booth_type == "ordinary"]), 32)                  # booths only, not Ordinary by type as well
  expect_equal(sum(L$votes[L$booth_type == "early"]), 64 + 10)                # EVC + mobile = early; the district Early (0) adds nothing
  expect_equal(sum(L$votes[L$booth_type == "postal"]), 34)                    # postal exists only at district level
  expect_equal(sum(L$votes), 140)                                             # equals the formal total: nothing counted twice
  expect_setequal(unique(L$party), c("Australian Labor Party - Victorian Branch", "Liberal Party of Australia - Victorian Division", "Independent"))
  expect_equal(classify_party("Independent"), "IND")
})

test_that("a unit with no votes is not counted, and every district-level type exists as a unit", {
  cv <- night_booth_table(nr_feed(), nr_lookup(), include_late = TRUE)
  expect_false("Alpha South" %in% cv$counted$unit)                            # reported zero everywhere
  expect_true(all(c("Alpha North", "early", "postal") %in% cv$counted$unit))
  expect_false("absent" %in% cv$counted$unit)
  expect_true(all(c("absent", "provisional", "marked_as_voted") %in% cv$live$booth_type))
  expect_true("Alpha South" %in% cv$live$booth)                                # listed, so it can be projected
})

test_that("an unmapped affiliation is reported and stubbed, never silently dropped", {
  cv <- night_booth_table(nr_feed(), nr_lookup()[affiliation_id == "5"])
  expect_equal(cv$unmapped, "8")
  expect_true("UNMAPPED" %in% cv$live$party)
  stub <- night_affiliation_stub(c("5", "8", NA))
  expect_equal(stub$registered_name, c("UNMAPPED", "UNMAPPED"))
})

test_that("a booth vote for a candidate the district does not list is refused", {
  f <- nr_feed(); f$booths[1, candidate_id := "99"]
  expect_error(night_booth_table(f, nr_lookup()), "NW2!")
})

test_that("the sanity check refuses damaged snapshots", {
  expect_true(night_check_feed(nr_feed()))
  f <- nr_feed(); f$candidates[1, votes := 71]
  expect_error(night_check_feed(f), "NW1!.*formal")
  f <- nr_feed(); f$booths[2, votes := -1]
  expect_error(night_check_feed(f), "negative")
  f <- nr_feed(); f$booths[2, votes := NA_real_]
  expect_error(night_check_feed(f), "missing or negative")
  f <- nr_feed(); f$contests <- f$contests[0]
  expect_error(night_check_feed(f), "no contests")
})

test_that("archiving keeps every raw snapshot, byte for byte, and never overwrites", {
  src <- withr::local_tempdir(); arch <- withr::local_tempdir()
  f <- file.path(src, "SE26mediafileverboselhv2_20261128_190500.zip"); writeBin(as.raw(1:50), f)
  a1 <- night_archive_snapshot(f, arch)
  expect_true(a1$new); expect_true(file.exists(file.path(arch, "2026-11-28", basename(f))))
  expect_false(night_archive_snapshot(f, arch)$new)                           # same bytes: left alone
  writeBin(as.raw(51:90), f)                                                  # same name, different bytes
  a3 <- night_archive_snapshot(f, arch)
  expect_true(a3$new); expect_match(basename(a3$path), "\\.v2$")
  expect_equal(length(list.files(file.path(arch, "2026-11-28"))), 2L)
})

test_that("publishing is atomic: a document that does not read back as a full one leaves the old file alone", {
  d <- withr::local_tempdir(); out <- file.path(d, "forecast-night.json")
  good <- list(seats = list(list(seat = "A")), chamber = list(parties = list()), night = list(snapshot = "s"))
  night_publish_json(good, out)
  before <- unname(tools::md5sum(out))
  expect_error(night_publish_json(list(seats = list(), chamber = list(), night = list()), out), "NW4!")
  expect_error(night_publish_json(list(seats = list(list(seat = "A")), chamber = list()), out), "NW4!")   # no night block
  expect_equal(unname(tools::md5sum(out)), before)
  expect_equal(list.files(d), "forecast-night.json")                          # no temp file left behind
  good$seats <- list(list(seat = "A"), list(seat = "B"))
  night_publish_json(good, out)
  expect_equal(length(jsonlite::fromJSON(out, simplifyVector = FALSE)$seats), 2L)
})

nr_write_zip <- function(dir, stamp, xml_text) {
  x <- file.path(dir, sprintf("SE26mediafileverboselhv2_%s.xml", stamp)); writeLines(xml_text, x)
  z <- sub("\\.xml$", ".zip", x); utils::zip(z, basename(x), flags = "-j -q", extras = "", zip = Sys.getenv("R_ZIPCMD", "zip")); z
}

test_that("a broken snapshot does not publish: archived raw, cycle fails, last good JSON untouched", {
  src <- withr::local_tempdir(); arch <- withr::local_tempdir(); outd <- withr::local_tempdir()
  out <- file.path(outd, "forecast-night.json")
  writeLines('{"last":"good"}', out); before <- unname(tools::md5sum(out))
  bad <- file.path(src, "SE26mediafileverboselhv2_20261128_191000.zip"); writeBin(as.raw(c(0x50, 0x4b, 3, 4, rep(7, 40))), bad)   # a ZIP cut off mid-download
  cfg <- list(source = src, archive = arch, setup = src, state = "unused.rds", ref = "unused.csv", out = out)
  r <- night_cycle(cfg)
  expect_identical(r$status, "failed"); expect_match(r$summary, "FAILED 20261128_191000")
  expect_equal(unname(tools::md5sum(out)), before)                            # the last good JSON is still there, byte for byte
  expect_true(file.exists(file.path(arch, "2026-11-28", basename(bad))))      # and the raw file was kept before parsing
  expect_equal(list.files(outd), "forecast-night.json")
  # XML that parses but is not a feed
  junk <- file.path(src, "SE26mediafileverboselhv2_20261128_191500.xml"); writeLines("<Other><a/></Other>", junk)
  r2 <- night_cycle(cfg); expect_identical(r2$status, "failed"); expect_match(r2$message, "VX2!|VX3!")
  expect_equal(unname(tools::md5sum(out)), before)
})

test_that("the cycle stops loudly when the set-up affiliation file is missing, unless the stub is allowed", {
  skip_if_not(nzchar(Sys.which("zip")) || nzchar(Sys.getenv("R_ZIPCMD")), "no zip tool to build a test ZIP")
  src <- withr::local_tempdir(); arch <- withr::local_tempdir(); outd <- withr::local_tempdir()
  f <- nr_feed()
  xml <- '<?xml version="1.0" encoding="utf-8"?><MediaFeed xmlns="http://www.vec.vic.gov.au" xmlns:eml="urn:oasis:names:tc:evs:schema:eml"><Election><House><Contests>
<Contest><eml:ContestIdentifier Id="c1"><eml:ContestName>Alpha District</eml:ContestName></eml:ContestIdentifier><PollingDistrictIdentifier Id="100"><Name>Alpha District</Name></PollingDistrictIdentifier><Enrolment>1000</Enrolment><Declared>false</Declared>
<FirstPreferences PollingPlacesExpected="1" PollingPlacesReturned="0" Updated="2026-11-28T19:00:00+11:00"><Candidate Independent="no"><eml:CandidateIdentifier Id="1"><eml:CandidateName>A</eml:CandidateName></eml:CandidateIdentifier><Affiliation><eml:AffiliationIdentifier Id="5"><eml:RegisteredName>X</eml:RegisteredName></eml:AffiliationIdentifier></Affiliation><BallotPosition>1</BallotPosition><Votes>0</Votes></Candidate><Formal><Votes>0</Votes></Formal><Informal><Votes>0</Votes></Informal></FirstPreferences>
<PollingPlaces/></Contest></Contests></House></Election></MediaFeed>'
  nr_write_zip(src, "20261128_190000", xml)
  nr_setup_files(src); file.remove(file.path(src, "TestMediaFileCandidatesV2.xml"))   # polling list present, party names missing
  r <- night_cycle(list(source = src, archive = arch, setup = src, state = "unused.rds", ref = "unused.csv", out = file.path(outd, "o.json")))
  expect_identical(r$status, "failed"); expect_match(r$message, "NW3!")
  expect_false(file.exists(file.path(outd, "o.json")))
  r_same <- night_cycle(list(source = src, archive = arch, setup = src, state = "unused.rds", ref = "unused.csv", out = file.path(outd, "o.json"), last_stamp = "20261128_190000"))
  expect_identical(r_same$status, "no_new")
})

test_that("live mode (a list of reported units) equals the replay when the same units are counted", {
  ref  <- nu_booths(c(50, 60, 40, 55), c(50, 40, 60, 45), booths = c("B1", "B2", "B3", "B4"))
  live <- nu_booths(c(60, 70, 50, 62), c(40, 30, 50, 38), booths = c("B1", "B2", "B3", "B4"))
  sh <- matrix(c(52, 48), 1, dimnames = list("Seat A", c("ALP", "LNP"))); psd <- matrix(4, 1, 2, dimnames = dimnames(sh))
  rp <- night_booth_update(sh, psd, 0.5, live, ref)
  rep_units <- data.table::data.table(district = "Seat A", unit = rp$units[["Seat A"]])
  expect_gt(nrow(rep_units), 0L); expect_lt(nrow(rep_units), 4L)
  lv <- night_booth_update(sh, psd, 0.123, live, ref, reported = rep_units, total = "table")   # frac is ignored in live mode
  expect_identical(lv$shares, rp$shares); expect_identical(lv$sd, rp$sd); expect_identical(lv$counted, rp$counted)
  # the live denominator is projected from the uncounted booths' reference size, and is a proper share
  lp <- night_booth_update(sh, psd, 0, live, ref, reported = rep_units, total = "projected")
  expect_true(lp$counted["Seat A"] > 0 && lp$counted["Seat A"] < 1)
  # no reported units -> the prior, untouched
  l0 <- night_booth_update(sh, psd, 1, live, ref, reported = data.table::data.table(district = character(), unit = character()))
  expect_identical(l0$shares, sh); expect_identical(l0$n_updated, 0L)
})

# ---- review fixes: seat coverage, unreported booths, staleness, denominator ----

test_that("a feed district the saved state does not have (or a state seat the feed lacks) stops the cycle and publishes nothing", {
  src <- withr::local_tempdir(); arch <- withr::local_tempdir(); outd <- withr::local_tempdir()
  nr_setup_files(src)
  out <- file.path(outd, "forecast-night.json"); writeLines('{"last":"good"}', out); before <- unname(tools::md5sum(out))
  st <- list(shares = matrix(c(50, 50), 1, dimnames = list("Alpha", c("ALP", "LNP"))))
  cfg <- list(source = src, archive = arch, setup = src, state = st, ref = data.table::data.table(), out = out, cache = new.env())
  writeLines(nr_min_xml("Alpha District"), file.path(src, "SE26mediafileverboselhv2_20261128_190000.xml"))
  # the matching name gets past NW7 (it fails later on the stub state, which is not what is tested here)
  r_ok <- night_cycle(cfg); expect_false(grepl("NW7", r_ok$message))
  # a renamed district: the state's "Alpha" is not in the feed, the feed's "Alphaa" is not in the state
  file.remove(file.path(src, "SE26mediafileverboselhv2_20261128_190000.xml"))
  writeLines(nr_min_xml("Alphaa District"), file.path(src, "SE26mediafileverboselhv2_20261128_190500.xml"))
  cfg$cache <- new.env()
  r <- night_cycle(cfg)
  expect_identical(r$status, "failed"); expect_match(r$message, "NW7!.*Alpha.*Alphaa")
  expect_equal(unname(tools::md5sum(out)), before)
  expect_equal(list.files(outd), "forecast-night.json")
  expect_silent(night_check_coverage(c("A", "B"), c("A", "C"), allow = TRUE))
  expect_error(night_check_coverage(c("A", "B"), c("A", "B", "C")), "NW7!")
  expect_error(night_check_coverage(c("A", "B"), "A"), "NW7!")
  expect_silent(night_check_coverage(c("A", "B"), c("B", "A")))
})

test_that("a missing polling-locations file stops the cycle (NW6): without it every booth looks reported", {
  src <- withr::local_tempdir(); arch <- withr::local_tempdir(); outd <- withr::local_tempdir()
  nr_setup_files(src); file.remove(file.path(src, "TestMediaFilePollingLocationsV2.xml"))
  writeLines(nr_min_xml("Alpha District"), file.path(src, "SE26mediafileverboselhv2_20261128_190000.xml"))
  r <- night_cycle(list(source = src, archive = arch, setup = src, state = list(shares = matrix(1, 1, 1, dimnames = list("Alpha", "ALP"))),
                        ref = data.table::data.table(), out = file.path(outd, "o.json")))
  expect_match(r$message, "NW6!")
})

test_that("unreported booths in the polling-locations list get zero-vote rows; district-level Early is kept", {
  pl <- data.table::data.table(district_id = "100", district = "Alpha District", booth_id = c("9", "10", "11"),
                               booth = c("Alpha North", "Alpha South", "Alpha EVC"), booth_class = c("VotingCentre", "VotingCentre", "EarlyVotingCentre"))
  f <- nr_feed(); f$booths <- f$booths[f$booths$booth != "Alpha South"]       # South has not reported: no rows at all
  cv0 <- night_booth_table(f, nr_lookup())
  expect_false("Alpha South" %in% cv0$live$booth)
  cv <- night_booth_table(f, nr_lookup(), pl)
  expect_equal(cv$n_placeholder_booths, 1L)
  expect_equal(sum(cv$live$votes[cv$live$booth == "Alpha South"]), 0)
  expect_false("Alpha South" %in% cv$counted$unit); expect_true("Alpha North" %in% cv$counted$unit)
  expect_equal(sum(cv$live$votes), sum(cv0$live$votes))                       # placeholders add no votes
  # "Early" (outside-district early votes, not in any booth row) is added, not treated as a duplicate
  f$by_type[f$by_type$vote_type == "Early", votes := 5]
  cv5 <- night_booth_table(f, nr_lookup())
  expect_equal(sum(cv5$live$votes[cv5$live$booth_type == "early"]), sum(cv0$live$votes[cv0$live$booth_type == "early"]) + 15)
})

test_that("a contest with no candidate rows is refused rather than silently dropped", {
  f <- nr_feed(); extra <- data.table::copy(f$contests); extra$district_id <- "200"; extra$district <- "Beta District"
  f$contests <- rbind(f$contests, extra)
  expect_error(night_check_feed(f), "NW1!.*no candidates")
})

test_that("a snapshot older than the published one is refused; the same one is skipped", {
  d <- withr::local_tempdir(); out <- file.path(d, "o.json")
  expect_identical(night_check_fresh("20261128_190000", out), "ok")                 # nothing published yet
  writeLines('{"night":{"snapshot_stamp":"20261128_190500"}}', out)
  expect_error(night_check_fresh("20261128_190000", out), "NW8!")
  expect_identical(night_check_fresh("20261128_190500", out), "same")
  expect_identical(night_check_fresh("20261128_191000", out), "ok")
  writeLines('{"last":"good"}', out); expect_identical(night_check_fresh("20261128_190000", out), "ok")   # no night block
})

test_that("turnout comes from the previous ASSEMBLY booth table (all types; night = ordinary+early+postal), not the council count", {
  stats <- data.frame(district = c("A District", "B District"), enrolment = c(100, 200), rbvc_formal = c(999, 999))   # upper-house base must be ignored
  bp <- data.table::rbindlist(list(
    data.table::data.table(district = "A", booth = c("a1", "x", "y"), booth_type = c("ordinary", "postal", "absent"), party = "Liberal", votes = c(70, 10, 6)),
    data.table::data.table(district = "B", booth = c("b1", "x"), booth_type = c("ordinary", "early"), party = "Liberal", votes = c(100, 60))))
  pt <- night_turnout_table(stats, bp)
  expect_equal(pt$total_votes[pt$district == "A"], 86); expect_equal(pt$night_votes[pt$district == "A"], 80)
  expect_equal(pt$enrolment[pt$district == "B"], 200)
  nf <- night_expected_votes(c(A = 110, B = 200, C = 50), pt, "final")
  expect_equal(nf[["A"]], 110 * 0.86); expect_equal(nf[["B"]], 200 * 0.8)
  expect_equal(nf[["C"]], 50 * (86 + 160) / 300)                                  # statewide rate for a new seat
  nn <- night_expected_votes(c(A = 110, B = 200), pt, "night")
  expect_equal(nn[["A"]], 110 * 0.8)                                              # absent votes are not in the night base
})

test_that("the expected denominator sets counted share and rescales the uncounted remainder", {
  ref  <- nu_booths(c(50, 60, 40, 55), c(50, 40, 60, 45), booths = c("B1", "B2", "B3", "B4"))
  live <- nu_booths(c(60, 70, 0, 0), c(40, 30, 0, 0), booths = c("B1", "B2", "B3", "B4"))   # B3, B4 unreported
  rep_units <- data.table::data.table(district = "Seat A", unit = c("B1", "B2"))
  sh <- matrix(c(52, 48), 1, dimnames = list("Seat A", c("ALP", "LNP"))); psd <- matrix(4, 1, 2, dimnames = dimnames(sh))
  u <- night_booth_update(sh, psd, 0, live, ref, reported = rep_units, total = "expected", expected = c(`Seat A` = 400))
  expect_equal(unname(u$counted["Seat A"]), 200 / 400)                              # counted 200 of an expected 400
  u2 <- night_booth_update(sh, psd, 0, live, ref, reported = rep_units, total = "expected", expected = c(`Seat A` = 250))
  expect_equal(unname(u2$counted["Seat A"]), 200 / 250)
  u3 <- night_booth_update(sh, psd, 0, live, ref, reported = rep_units, total = "expected", expected = c(`Seat A` = NA_real_))
  p <- night_booth_update(sh, psd, 0, live, ref, reported = rep_units, total = "projected")
  expect_identical(u3$counted, p$counted)                                           # NA expected -> projected
  rd <- data.table::as.data.table(ref)[, list(unit = booth, booth_type, cls = classify_party(party), v = votes)]
  ld <- data.table::as.data.table(live)[, list(unit = booth, booth_type, cls = classify_party(party), v = votes)]
  pr <- project_seat_from_booths(ld, rd, c("B1", "B2"), total = "expected", expected_total = 400)
  expect_equal(sum(pr$projected), 400)                                              # counted 200 + uncounted rescaled to the 200 left
})

# ---- round 2: late types, projected fallback, polling-list coverage, unreadable JSON ----

test_that("the night base leaves absent, provisional and marked-as-voted out of the table (numerator and projected units)", {
  f <- nr_feed(); f$by_type[f$by_type$vote_type == "Absent", votes := 4]
  full <- night_booth_table(f, nr_lookup(), include_late = TRUE)
  expect_equal(sum(full$live$votes[full$live$booth_type == "absent"]), 12)
  night <- night_booth_table(f, nr_lookup())
  expect_false(any(c("absent", "provisional", "marked_as_voted") %in% night$live$booth_type))
  expect_false(any(c("absent", "provisional", "marked_as_voted") %in% night$counted$unit))
  expect_equal(sum(night$live$votes), sum(full$live$votes) - 12)
})

test_that("no turnout file stops the cycle (NW9) unless the projected denominator is explicitly allowed", {
  src <- withr::local_tempdir(); arch <- withr::local_tempdir(); outd <- withr::local_tempdir()
  nr_setup_files(src)
  out <- file.path(outd, "forecast-night.json"); writeLines('{"last":"good"}', out); before <- unname(tools::md5sum(out))
  writeLines(nr_min_xml("Alpha District"), file.path(src, "SE26mediafileverboselhv2_20261128_190000.xml"))
  st <- list(shares = matrix(c(50, 50), 1, dimnames = list("Alpha", c("ALP", "LNP"))))
  cfg <- list(source = src, archive = arch, setup = src, state = st, ref = data.table::data.table(), out = out, cache = new.env())
  r <- night_cycle(cfg)
  expect_identical(r$status, "failed"); expect_match(r$message, "NW9!")
  expect_equal(unname(tools::md5sum(out)), before); expect_equal(list.files(outd), "forecast-night.json")
  cfg$cache <- new.env(); cfg$allow_projected <- TRUE
  r2 <- night_cycle(cfg); expect_false(grepl("NW9!", r2$message))
})

test_that("a state seat with no voting centre in the polling list stops the cycle (NW10); its district Ordinary rows are kept", {
  pl <- data.table::data.table(district_id = "100", district = "Alpha District", booth_id = "9", booth = "Alpha North", booth_class = "VotingCentre")
  expect_error(night_check_places(c("Alpha", "Beta"), pl), "NW10!.*Beta")
  expect_silent(night_check_places("Alpha", pl))
  expect_silent(night_check_places(c("Alpha", "Beta"), pl, allow = TRUE))
  # a polling file listing only another district: this district's Ordinary count must not be dropped
  other <- data.table::data.table(district_id = "999", district = "Other District", booth_id = "1", booth = "Other", booth_class = "VotingCentre")
  f <- nr_feed(); f$booths <- f$booths[0]
  f$by_type[f$by_type$vote_type == "Ordinary", votes := c(20, 10, 2)]
  kept <- night_booth_table(f, nr_lookup(), other)
  expect_equal(sum(kept$live$votes[kept$live$booth_type == "ordinary"]), 32)
  listed <- night_booth_table(f, nr_lookup(), pl)
  expect_equal(sum(listed$live$votes[listed$live$booth_type == "ordinary"]), 0)       # listed: ordinary votes come from booths only
})

test_that("a booth the polling list spells differently is logged (NW11) and not duplicated by a placeholder", {
  pl <- data.table::data.table(district_id = "100", district = "Alpha District", booth_id = c("9", "10"),
                               booth = c("Mount Alpha", "Alpha South"), booth_class = "VotingCentre")
  f <- nr_feed(); f$booths$booth[f$booths$booth == "Alpha North"] <- "Mt Alpha"      # reported as "Mt Alpha", listed as "Mount Alpha"
  cv <- expect_silent(night_booth_table(f, nr_lookup(), pl))                         # normalised names match: no log, no duplicate
  expect_equal(cv$n_placeholder_booths, 0L)                                         # South already has (zero) rows; Mount Alpha matches Mt Alpha
  expect_false("Mount Alpha" %in% cv$live$booth)
  f$booths$booth[f$booths$booth == "Mt Alpha"] <- "Alfa North"                       # a genuinely unknown name
  expect_message(cv2 <- night_booth_table(f, nr_lookup(), pl), "NW11")
  expect_equal(cv2$n_unlisted_booths, 1L)
})

test_that("the per-seat fallback to the projected denominator is recorded, and a non-positive expected total is not used", {
  ref  <- nu_booths(c(50, 60, 40, 55), c(50, 40, 60, 45), booths = c("B1", "B2", "B3", "B4"))
  live <- nu_booths(c(60, 70, 0, 0), c(40, 30, 0, 0), booths = c("B1", "B2", "B3", "B4"))
  ru <- data.table::data.table(district = "Seat A", unit = c("B1", "B2"))
  sh <- matrix(c(52, 48), 1, dimnames = list("Seat A", c("ALP", "LNP"))); psd <- matrix(4, 1, 2, dimnames = dimnames(sh))
  for (ex in list(c(`Seat A` = NA_real_), c(`Seat A` = 0), c(`Seat A` = -5), c(Other = 100), NULL)) {
    u <- night_booth_update(sh, psd, 0, live, ref, reported = ru, total = "expected", expected = ex)
    expect_equal(u$fallback_projected, "Seat A")
  }
  good <- night_booth_update(sh, psd, 0, live, ref, reported = ru, total = "expected", expected = c(`Seat A` = 400))
  expect_length(good$fallback_projected, 0L)
  rd <- data.table::as.data.table(ref)[, list(unit = booth, booth_type, cls = classify_party(party), v = votes)]
  ld <- data.table::as.data.table(live)[, list(unit = booth, booth_type, cls = classify_party(party), v = votes)]
  p0 <- project_seat_from_booths(ld, rd, c("B1", "B2"), total = "expected", expected_total = 0)
  pp <- project_seat_from_booths(ld, rd, c("B1", "B2"), total = "projected")
  expect_equal(p0$counted_share[1], pp$counted_share[1])
})

test_that("a published JSON that exists but cannot be read stops the cycle instead of being overwritten", {
  d <- withr::local_tempdir(); out <- file.path(d, "o.json"); writeLines('{"night": {"snapshot_stamp": ', out)
  expect_error(night_check_fresh("20261128_190000", out), "NW8!.*cannot be read")
})

test_that("the night JSON carries seat-count histograms, the afternoon primary and the VEC 2CP (#162), and keeps its old keys", {
  sh0 <- matrix(c(50, 45, 40, 55), 2, dimnames = list(c("S1", "S2"), c("ALP", "LNP")))
  sh1 <- sh0 + 2; sdm <- matrix(3, 2, 2, dimnames = dimnames(sh0))
  tot <- cbind(ALP = c(2L, 1L, 1L, 0L), LNP = c(0L, 1L, 1L, 2L))
  sim <- list(totals = tot, win_prob = data.frame(seat = c("S1", "S2"), party = c("ALP", "LNP"), prob = c(0.75, 0.75)),
              tcp_winner = NULL, tcp_runnerup = NULL)
  attr(sim, "night_tcp") <- data.table::data.table(seat = "S1", a = "ALP", b = "LNP", pair_share = 0.9, prior_a = 0.5, post_a = 0.52, obs_a = 0.55, raw_a = 0.6, changed = 1L, flag = FALSE)
  res <- list(sim = sim, shares = sh1, sd = sdm, matched = c("S1", "S2"), n_updated = 2L, n_tcp = 1L,
              nu = list(counted = c(S1 = 0.4, S2 = 0.1), fallback_projected = character()), denominator = "expected", n_placeholder = 0L, n_unlisted = 0L)
  doc <- night_build_json(list(shares = sh0, pair = "t"), res, list(file = "f", stamp = "s", archived = TRUE))
  expect_equal(doc$chamber$parties$ALP$hist, c(1L, 2L, 1L))                          # draws with 0, 1, 2 ALP seats (chamber of 2)
  expect_equal(doc$chamber$parties$LNP$hist, c(1L, 2L, 1L))
  expect_equal(sum(doc$chamber$parties$ALP$hist), doc$n_sims)
  s1 <- doc$seats[[1]]
  expect_equal(vapply(s1$parties, function(x) x$primary_prior, 0)[order(vapply(s1$parties, `[[`, "", "party"))], c(50, 40))
  expect_equal(s1$vec_2cp$vec_share_a, 0.6); expect_equal(s1$vec_2cp$flow_share_a, 0.55);   # raw counted share, not the projection
   expect_false(s1$vec_2cp$wrong_pair)
  expect_null(doc$seats[[2]]$vec_2cp)
  expect_null(s1$swing)                                        # no swing passed: null, the page draws no arrow
  doc_sw <- night_build_json(list(shares = sh0, pair = "t"), res, list(file = "f", stamp = "s", archived = TRUE), swing = c(S2 = -3.5))
  expect_null(doc_sw$seats[[1]]$swing); expect_equal(doc_sw$seats[[2]]$swing, -3.5)
  expect_true(all(c("chamber", "night", "majority", "seats", "n_sims", "built_at") %in% names(doc)))
  # count_cover: how much of the seat each count covers, as a share of expected votes (Pete, 2 Dec 2026)
  expect_equal(s1$count_cover$primary_pct, 40); expect_null(s1$count_cover$cp_kind); expect_null(s1$count_cover$cp_pct)   # no 2CP votes, no expected figure given
  res_cv <- res; res_cv$tcp_votes <- c(S1 = 3000); res_cv$expected_votes <- c(S1 = 5000, S2 = 8000)
  cv <- night_build_json(list(shares = sh0, pair = "t"), res_cv, list(file = "f", stamp = "s", archived = TRUE))$seats
  expect_equal(cv[[1]]$count_cover$cp_kind, "2cp"); expect_equal(cv[[1]]$count_cover$cp_votes, 3000)
  expect_equal(cv[[1]]$count_cover$cp_pct, 60); expect_equal(cv[[1]]$count_cover$expected_votes, 5000)
  expect_null(cv[[2]]$count_cover$cp_kind); expect_equal(cv[[2]]$count_cover$expected_votes, 8000)   # S2 has no count
  js <- jsonlite::fromJSON(jsonlite::toJSON(doc, auto_unbox = TRUE, null = "null"), simplifyVector = FALSE)
  expect_equal(unlist(js$chamber$parties$ALP$hist), c(1, 2, 1))
  expect_length(s1$final_twos, 0L)                                  # no draws of the final two: [] in the JSON
  expect_true(grepl('"final_twos":[]', jsonlite::toJSON(doc$seats[[1]], auto_unbox = TRUE, null = "null"), fixed = TRUE))
})

test_that("night final_twos: every pair at 1%+ of draws, the afternoon file's rules, and final_two's leader 2CP range (23 Nov)", {
  # 200 draws: ALP v LNP 150 (ALP wins 100), GRN v ALP 48 (GRN wins all), ONP v LNP 1 (0.5%, under 1%), one NA
  w <- c(rep("ALP", 100), rep("LNP", 50), rep("GRN", 48), "ONP", NA)
  r <- c(rep("LNP", 100), rep("ALP", 50), rep("ALP", 48), "LNP", NA)
  sh <- c(seq(0.51, 0.60, length.out = 100), rep(0.53, 50), rep(0.70, 48), 0.51, NA)
  ft <- night_final_twos(w, r, sh)
  expect_equal(vapply(ft, `[[`, "", "a"), c("ALP", "GRN"))           # ONP v LNP (1 of 200) dropped, most draws first
  expect_equal(vapply(ft, `[[`, "", "b"), c("LNP", "ALP"))
  expect_equal(vapply(ft, `[[`, 0, "p_pair"), c(0.75, 0.24))
  # ALP's share over the 150 ALP v LNP draws: its own share where it won, 1 - LNP's share where LNP won
  a_sh <- 100 * c(seq(0.51, 0.60, length.out = 100), rep(0.47, 50))
  expect_equal(ft[[1]]$a_tcp$q50, round(stats::quantile(a_sh, 0.5, names = FALSE), 2))
  expect_equal(ft[[2]]$a_tcp, list(q05 = 70, q50 = 70, q95 = 70))
  # a same-class pair (Liberal v National, both LNP): no 2CP range
  expect_null(night_final_twos(c("LNP", "LNP"), c("LNP", "LNP"), c(0.6, 0.55))[[1]]$a_tcp)
  # the most common pair is kept even under the threshold
  expect_length(night_final_twos(c("ALP", "LNP"), c("LNP", "ALP"), c(0.6, 0.6), min_p = 0.99), 1L)
  expect_error(night_final_twos("ALP", c("LNP", "ALP"), 0.6), "NW25!")
  # through night_build_json: final_twos[[1]] is final_two's pair, and final_two carries the leader's 2CP range
  sh0 <- matrix(c(50, 40), 1, dimnames = list("S1", c("ALP", "LNP")))
  tw <- matrix(w, ncol = 1, dimnames = list(NULL, "S1")); tr <- matrix(r, ncol = 1, dimnames = list(NULL, "S1"))
  sim <- list(totals = cbind(ALP = rep(1L, 200), LNP = 0L), win_prob = data.frame(seat = "S1", party = "ALP", prob = 0.6),
              tcp_winner = tw, tcp_runnerup = tr, tcp_share = matrix(sh, ncol = 1, dimnames = list(NULL, "S1")))
  res <- list(sim = sim, shares = sh0, sd = sh0 * 0 + 3, matched = "S1", n_updated = 1L, n_tcp = 0L,
              nu = list(counted = c(S1 = 0.3), fallback_projected = character()), denominator = "expected", n_placeholder = 0L, n_unlisted = 0L)
  s1 <- night_build_json(list(shares = sh0, pair = "t"), res, list(file = "f", stamp = "s", archived = TRUE))$seats[[1]]
  expect_equal(c(s1$final_two$leader, s1$final_two$other), c(s1$final_twos[[1]]$a, s1$final_twos[[1]]$b))
  expect_equal(s1$final_two$p_pair, s1$final_twos[[1]]$p_pair)
  expect_equal(s1$final_two$leader_tcp, s1$final_twos[[1]]$a_tcp)
  # most draws with no final two (three still in): final_two still names the pair the other draws hold (review, 23 Nov)
  res$sim$tcp_winner[1:150, 1] <- NA; res$sim$tcp_runnerup[1:150, 1] <- NA
  s1 <- night_build_json(list(shares = sh0, pair = "t"), res, list(file = "f", stamp = "s", archived = TRUE))$seats[[1]]
  expect_equal(c(s1$final_two$leader, s1$final_two$other), c("GRN", "ALP"))
  expect_equal(s1$final_two$p_pair, s1$final_twos[[1]]$p_pair)
})

test_that("the VEC's raw counted 2CP share is carried through night_tcp_obs and night_apply_tcp, apart from the flow projection (#162)", {
  tcp <- data.table::data.table(district = "S1", booth = c("B1", "B1"), vote_type = "ordinary", party_raw = c("Australian Labor Party", "Liberal"), votes = c(60, 40))
  fp  <- data.table::data.table(district = "S1", booth = "B1", booth_type = "ordinary", party = c("Australian Labor Party", "Liberal", "Independent"), votes = c(45, 35, 20))
  post <- matrix(c(50, 30), 1, dimnames = list("S1", c("ALP", "LNP")))
  obs <- night_tcp_obs(tcp, fp, list(S1 = "B1"), post)
  expect_equal(obs$raw_share_a, 0.6)                       # 60 of 100 counted two-candidate votes, hand-computed
  expect_false(isTRUE(all.equal(obs$raw_share_a, obs$share_a)))   # the projection is a different number
  sim <- list(totals = cbind(ALP = c(1L, 1L, 0L, 1L), LNP = c(0L, 0L, 1L, 0L)),
              win_prob = data.frame(seat = "S1", party = c("ALP", "LNP"), prob = c(0.75, 0.25)),
              tcp_winner = matrix(c("ALP", "ALP", "LNP", "ALP"), 4, 1, dimnames = list(NULL, "S1")),
              tcp_runnerup = matrix(c("LNP", "LNP", "ALP", "LNP"), 4, 1, dimnames = list(NULL, "S1")),
              tcp_share = matrix(c(.6, .55, .52, .58), 4, 1, dimnames = list(NULL, "S1")))
  rep <- attr(night_apply_tcp(sim, obs, pair_min = 0.2), "night_tcp")
  expect_equal(rep$raw_a, 0.6); expect_equal(rep$obs_a, obs$share_a)
  # credited winner (win_prob) and count winner (tcp_winner) disagree after the shrink toss: the credited ALP is
  # already 1 while one count draw is LNP. A flip of that draw to ALP must not push ALP above 1 (Finniss sa2026: 1.003).
  sim2 <- sim; sim2$win_prob <- data.frame(seat = "S1", party = "ALP", prob = 1)
  out2 <- night_apply_tcp(sim2, obs, pair_min = 0.2)
  expect_gte(attr(out2, "night_tcp")$changed, 1L)                    # the flip happened, so the check is not vacuous
  expect_true(all(out2$win_prob$prob <= 1))
  expect_equal(sum(out2$win_prob$prob[out2$win_prob$seat == "S1"]), 1)
})

test_that("pair_r: a counted pair held by few draws moves the other draws onto it (Monash fed2025), and NULL is unchanged", {
  # 20 draws: 3 have the counted pair Labor v Liberal (Liberal wins), 17 an independent v Liberal (independent wins).
  n <- 20L; hitn <- 3L
  W <- c(rep("LNP", hitn), rep("IND", n - hitn)); R <- c(rep("ALP", hitn), rep("LNP", n - hitn))
  tot <- cbind(ALP = 0L, LNP = as.integer(W == "LNP"), IND = as.integer(W == "IND"))
  mk <- function() list(totals = tot, win_prob = data.frame(seat = "Monash", party = c("LNP", "IND"), prob = c(hitn, n - hitn) / n),
                        tcp_winner = matrix(W, n, 1, dimnames = list(NULL, "Monash")),
                        tcp_runnerup = matrix(R, n, 1, dimnames = list(NULL, "Monash")),
                        tcp_share = matrix(c(rep(.58, hitn), rep(.55, n - hitn)), n, 1, dimnames = list(NULL, "Monash")))
  obs <- data.table::data.table(seat = "Monash", a = "ALP", b = "LNP", share_a = 0.42, raw_share_a = 0.43,
                                fp_a = 30, fp_b = 40, flow = 0.4, flow_se = 0.02)
  # today: 3 of 20 (0.15) is under pair_min, so the count is ignored and the seat only flagged
  off <- night_apply_tcp(mk(), obs, pair_min = 0.2)
  rep0 <- attr(off, "night_tcp")
  expect_true(rep0$flag); expect_false("pair_post" %in% names(rep0))
  expect_equal(off$win_prob$prob[off$win_prob$party == "IND"], 17 / 20)
  # with pair_r 0.95: q = .15 * .95 / (.15 * .95 + .85 * .05) = 0.7703, so round(17 * (q - .15) / .85) = 12 draws move
  on <- night_apply_tcp(mk(), obs, pair_min = 0.2, pair_r = 0.95)
  rep1 <- attr(on, "night_tcp")
  expect_false(rep1$flag); expect_equal(rep1$moved, 12L); expect_equal(rep1$pair_post, .1425 / (.1425 + .0425))
  expect_equal(on$win_prob$prob[on$win_prob$party == "IND"], 5 / 20)
  expect_equal(on$win_prob$prob[on$win_prob$party == "LNP"], 15 / 20)
  expect_equal(sum(on$win_prob$prob), 1)
  expect_equal(unname(rowSums(on$totals)), rep(1, n))              # every draw still has exactly one seat
  expect_equal(sum(on$tcp_winner[, 1] == "IND"), 5L)
  # every draw already holding the counted pair: nothing to move
  all_hit <- mk(); all_hit$tcp_winner[, 1] <- "LNP"; all_hit$tcp_runnerup[, 1] <- "ALP"
  all_hit$totals <- cbind(ALP = 0L, LNP = 1L, IND = 0L); all_hit$win_prob <- data.frame(seat = "Monash", party = "LNP", prob = 1)
  expect_equal(attr(night_apply_tcp(all_hit, obs, pair_r = 0.95), "night_tcp")$moved, 0L)
  expect_error(night_apply_tcp(mk(), obs, pair_r = 1), "NX12")
})

test_that("pair_cal: a counted pair NO draw holds still moves draws, built from the count (Monash fed2025 v2)", {
  # 20 draws, none with the counted Labor v Liberal pair: all independent v Liberal, independent wins
  n <- 20L
  mk <- function() list(totals = cbind(ALP = rep(0L, n), LNP = rep(0L, n), IND = rep(1L, n)),
                        win_prob = data.frame(seat = "Monash", party = "IND", prob = 1),
                        tcp_winner = matrix("IND", n, 1, dimnames = list(NULL, "Monash")),
                        tcp_runnerup = matrix("LNP", n, 1, dimnames = list(NULL, "Monash")),
                        tcp_share = matrix(.55, n, 1, dimnames = list(NULL, "Monash")))
  # count: Labor 30, Liberal 40, flow to Labor 0.4 -> Labor 0.30 + 0.4 * 0.30 = 0.42 of the pair: the Liberal wins it
  obs <- data.table::data.table(seat = "Monash", a = "ALP", b = "LNP", share_a = 0.42, raw_share_a = 0.43,
                                fp_a = 30, fp_b = 40, flow = 0.4, flow_se = 0.02)
  expect_equal(attr(night_apply_tcp(mk(), obs, pair_r = 0.95), "night_tcp")$flag, TRUE)    # v1 cannot act here
  cal <- c(qlogis(0.95), 0.5)
  q <- plogis(cal[1] + cal[2] * qlogis(0.5 / (n + 1)))                                       # 0.748
  on <- night_apply_tcp(mk(), obs, pair_cal = cal)
  rp <- attr(on, "night_tcp")
  expect_false(rp$flag); expect_equal(rp$pair_post, q); expect_equal(rp$moved, as.integer(round(n * q)))
  expect_equal(on$win_prob$prob[on$win_prob$party == "LNP"], round(n * q) / n)
  expect_equal(sum(on$win_prob$prob), 1)
  expect_equal(unname(rowSums(on$totals)), rep(1, n))
  moved <- on$tcp_winner[, 1] == "LNP"
  expect_true(all(on$tcp_runnerup[moved, 1] == "ALP"))
  expect_true(all(abs(on$tcp_share[moved, 1] - 0.58) < 0.03))                               # Liberal's share of the pair, from the count
  # beta = 1, alpha = qlogis(r) is v1's posterior: same q as pair_r would give on the same p_s
  q1 <- attr(night_apply_tcp(mk(), obs, pair_cal = c(qlogis(0.95), 1)), "night_tcp")$pair_post
  ps <- 0.5 / (n + 1); expect_equal(q1, ps * .95 / (ps * .95 + (1 - ps) * .05))
  expect_error(night_apply_tcp(mk(), obs, pair_cal = 0.5), "NX14")
  expect_error(night_apply_tcp(mk(), obs, pair_cal = cal, pair_r = 0.9), "NX14")
  # NULL leaves today's behaviour exactly
  expect_identical(night_apply_tcp(mk(), obs), night_apply_tcp(mk(), obs, pair_cal = NULL))
})

test_that("a two-candidate pair the commission replaced with a three-candidate count moves no draws onto it (Ivanhoe, 2 Dec 2026)", {
  # 20 draws: 9 Labor v Liberal (the stale counted pair), 11 Greens v Liberal (the three-candidate count has Labor third)
  n <- 20L; pr <- c(rep("ALP", 9), rep("GRN", 11))
  mk <- function() list(totals = cbind(ALP = rep(0L, n), GRN = rep(0L, n), LNP = rep(1L, n)),
                        win_prob = data.frame(seat = "Ivanhoe", party = "LNP", prob = 1),
                        tcp_winner = matrix("LNP", n, 1, dimnames = list(NULL, "Ivanhoe")),
                        tcp_runnerup = matrix(pr, n, 1, dimnames = list(NULL, "Ivanhoe")),
                        tcp_share = matrix(.55, n, 1, dimnames = list(NULL, "Ivanhoe")))
  obs <- data.table::data.table(seat = "Ivanhoe", a = "ALP", b = "LNP", share_a = 0.44, raw_share_a = 0.65,
                                fp_a = 22.7, fp_b = 36, flow = 0.5, flow_se = 0.05)
  cal <- c(0.945244, 0.681490)
  # as a live pair it is evidence: the calibrated rule takes Labor v Liberal from 9 of 20 draws to about 0.70
  on <- night_apply_tcp(mk(), obs, pair_cal = cal)
  expect_gt(sum(on$tcp_runnerup[, 1] == "ALP"), 12)
  # replaced: no draw moves onto the pair, the Greens v Liberal draws stay, and only the flow update acts
  obs_r <- data.table::copy(obs)[, pair_evidence := FALSE]
  off <- night_apply_tcp(mk(), obs_r, pair_cal = cal)
  expect_identical(off$tcp_runnerup[pr == "GRN", 1], rep("GRN", 11L))
  expect_equal(attr(off, "night_tcp")$moved, 0L)
  expect_true(is.na(attr(off, "night_tcp")$pair_post))
  expect_equal(sum(night_apply_tcp(mk(), obs_r, pair_r = 0.95)$tcp_runnerup[, 1] == "GRN"), 11L)
  # TRUE, or no column at all, is the rule as before
  expect_identical(night_apply_tcp(mk(), data.table::copy(obs)[, pair_evidence := TRUE], pair_cal = cal), on)
})

test_that("per-booth results for the map: reported ordinary booths only, four first-preference classes, final two when posted", {
  dt <- data.table::data.table
  conv <- list(
    live = dt(district = c(rep("Hawthorn", 8), "Hawthorn", "Bass"),
              booth = c(rep("Auburn", 4), rep("Camberwell", 4), "(district postal)", "Bass Hill"),
              booth_type = c(rep("ordinary", 8), "postal", "ordinary"),
              party = c("Australian Labor Party - Victorian Branch", "Liberal", "Independent", "Pauline Hanson's One Nation",
                        "Australian Labor Party - Victorian Branch", "Liberal", "Independent", "Australian Greens", "Liberal", "Liberal"),
              votes = c(100, 300, 250, 20, 0, 0, 0, 0, 900, 0)),
    tcp = dt(district = c("Hawthorn", "Hawthorn", "Hawthorn"), booth = c("Auburn", "Auburn", "Auburn"),
             vote_type = c("ordinary", "ordinary", "postal"), party_raw = c("Liberal", "Independent", "Liberal"), votes = c(330, 340, 5)))
  b <- night_booth_results(conv)
  expect_identical(names(b), "Hawthorn")                       # Camberwell and Bass Hill have no votes; postal is not a booth
  expect_length(b$Hawthorn, 1L)
  a <- b$Hawthorn[[1]]
  expect_identical(a$n, "Auburn"); expect_true(a$counted)
  # One Nation and the independent have their own keys (they stand in this district); OTH is everything else
  expect_identical(unlist(a$now), c(ALP = 100, LNP = 300, GRN = 0, ONP = 20, IND = 250, OTH = 0))
  expect_identical(sum(unlist(a$now)), 670)
  expect_null(a[["c"]])                                          # no candidate column: no rows ([[ ]] because $c would partial-match `counted`)
  conv_c <- conv; conv_c$live$candidate <- paste0("C", seq_len(nrow(conv_c$live)))
  ac <- night_booth_results(conv_c)$Hawthorn[[1]]
  expect_identical(ac[["c"]], list(list("C2", "LNP", 300), list("C3", "IND", 250), list("C1", "ALP", 100), list("C4", "ONP", 20)))
  withr::with_envvar(c(NIGHT_BOOTH_SPLIT = "0"), {             # the switch restores the four pooled keys and drops the rows
    a0 <- night_booth_results(conv_c)$Hawthorn[[1]]
    expect_identical(unlist(a0$now), c(ALP = 100, LNP = 300, GRN = 0, OTH = 270)); expect_null(a0[["c"]])
  })
  expect_identical(a$tn, list(list("IND", 340), list("LNP", 330)))               # larger first, class kept, postal 2CP not mixed in
  js <- jsonlite::fromJSON(jsonlite::toJSON(b, auto_unbox = TRUE, null = "null"), simplifyVector = FALSE)
  expect_identical(js$Hawthorn[[1]]$tn[[1]], list("IND", 340L))

  expect_false("sn" %in% names(a))                             # no reference table: no swing field at all

  # swing toward Labor against last time's booths, matched on letters and digits; the page's replay measure
  ref <- dt(district = c("Hawthorn", "Hawthorn", "Hawthorn", "Hawthorn", "Bass"),
            booth = c("AUBURN", "AUBURN", "AUBURN", "Auburn", "Bass Hill"), booth_type = c(rep("ordinary", 3), "postal", "ordinary"),
            party = c("Australian Labor Party - Victorian Branch", "Liberal", "Independent", "Liberal", "Liberal"),
            votes = c(200, 200, 100, 999, 50))
  conv$live <- rbind(conv$live, dt(district = "Hawthorn", booth = "Glenferrie", booth_type = "ordinary", party = "Liberal", votes = 10))
  bs <- night_booth_results(conv, ref)
  au <- bs$Hawthorn[[which(vapply(bs$Hawthorn, `[[`, "", "n") == "Auburn")]]
  expect_equal(au$sn, round((100 - 300) / 670 * 100 - 0, 2))  # gap -29.85 tonight, 0 last time (the postal 999 is not a booth)
  gl <- bs$Hawthorn[[which(vapply(bs$Hawthorn, `[[`, "", "n") == "Glenferrie")]]
  expect_true("sn" %in% names(gl)); expect_null(gl$sn)         # new booth: no swing, and the field still serialises as null
  expect_identical(night_seat_swing(bs, ref), c(Hawthorn = -29.85))   # like for like: Glenferrie has no match, so it is left out
  expect_null(night_seat_swing_safe(NULL, ref)); expect_null(night_seat_swing_safe(bs, NULL))
  expect_message(expect_null(night_seat_swing_safe(bs, ref[, !"votes"])), "NW14")
  expect_message(bb <- night_booth_results(conv, ref[, !"votes"]), "NW14")   # a damaged reference costs the swing, not the booths
  expect_length(bb$Hawthorn, 2L); expect_false("sn" %in% names(bb$Hawthorn[[1]]))
  conv$live <- conv$live[conv$live$booth != "Glenferrie", ]
  expect_identical(auspol:::.night_norm(c("St Kilda", "Saint Kilda", "Mt. Eliza", "Mount Eliza", "Stanhope")),
                   c("saintkilda", "saintkilda", "mounteliza", "mounteliza", "stanhope"))   # the page's Mt/St rule; whole words only

  conv$tcp <- conv$tcp[0, ]                                    # 2CP not posted yet: first preferences only
  expect_null(night_booth_results(conv)$Hawthorn[[1]]$tn)
  conv$live$votes[] <- 0                                       # nothing reported
  expect_length(night_booth_results(conv), 0L)

  conv$live$votes <- as.character(conv$live$votes)             # a damaged table: the plain builder errors, the cycle's wrapper does not
  expect_error(night_booth_results(conv))
  expect_message(bk <- night_booth_results_safe(conv), "NW13")
  expect_null(bk)
})

test_that("the live runner ships the three night fixes on by default (real-night replays, 2026-10-31)", {
  f <- formals(night_run_update)
  expect_true(f$surge_fade); expect_identical(f$tcp_center, "median"); expect_identical(f$tcp_flow_floor, 0.01)
  # a mistyped --tcp-flow-floor parses to NA; it must stop, not poison the 2CP step
  expect_error(night_run_update(list(), list(), NULL, tcp_flow_floor = NA_real_), "NW17")
  expect_error(night_run_update(list(), list(), NULL, tcp_flow_floor = -1), "NW17")
})

test_that("night_surge_fade scales each seat's surge hazard by its uncounted share (Wentworth fed2022, review 2026-10-30)", {
  h <- night_surge_fade(c(S1 = 0.3, S2 = 0.2, S3 = 0.1), c(S1 = 0.97, S2 = 0.5), c("S1", "S2", "S3"))
  expect_equal(unname(h), c(0.3 * 0.03, 0.2 * 0.5, 0.1))      # S3 not reported: unchanged
  expect_equal(names(h), c("S1", "S2", "S3"))
  expect_equal(unname(night_surge_fade(0.4, c(S2 = 1), c("S1", "S2"))), c(0.4, 0))   # length 1 broadcasts; fully counted -> 0
  expect_error(night_surge_fade(c(S1 = 0.3), c(S1 = 0.5), c("S1", "S2")), "NX10")
})

test_that("night_apply_tcp(center = 'median') stops a minority of outlying draws dragging the rest across 50%", {
  # 7 draws at a = 52.6% two-candidate, 3 surge draws at 80%; counted primaries a 36, b 40, counted flow 0.776.
  n <- 10L; pa <- c(rep(0.526, 7), rep(0.80, 3))
  sim <- list(totals = cbind(IND = rep(1L, n), LNP = rep(0L, n)),
              win_prob = data.frame(seat = "W", party = "IND", prob = 1),
              tcp_winner = matrix("IND", n, 1, dimnames = list(NULL, "W")),
              tcp_runnerup = matrix("LNP", n, 1, dimnames = list(NULL, "W")),
              tcp_share = matrix(pa, n, 1, dimnames = list(NULL, "W")))
  obs <- data.frame(seat = "W", a = "IND", b = "LNP", fp_a = 36, fp_b = 40, flow = 0.776, flow_se = 0.001, share_a = 0.54)
  p_mean <- night_apply_tcp(sim, obs)$win_prob; p_med <- night_apply_tcp(sim, obs, center = "median")$win_prob
  expect_lt(sum(p_mean$prob[p_mean$party == "IND"]), 0.5)      # the defect: the mean shift flips the 7 typical draws
  expect_equal(sum(p_med$prob[p_med$party == "IND"]), 1)        # median: the typical draws stay IND-winning
})

test_that("night_run_update mixes the two Liberal-card runs when the state carries htv_card, and runs once without it", {
  # Stand-ins for the booth update and the simulation: each fake run returns totals that say which card it was given.
  fake_sim <- function(..., conditional_override) {
    lab <- identical(conditional_override, "labor")
    list(totals = cbind(ALP = rep(if (lab) 1L else 0L, 4L), GRN = rep(if (lab) 0L else 1L, 4L)),
         tcp_winner = matrix(if (lab) "ALP" else "GRN", 4, 1, dimnames = list(NULL, "S")),
         tcp_runnerup = matrix(if (lab) "GRN" else "ALP", 4, 1, dimnames = list(NULL, "S")),
         tcp_share = matrix(0.55, 4, 1, dimnames = list(NULL, "S")),
         win_prob = data.frame(seat = "S", party = if (lab) "ALP" else "GRN", prob = 1))
  }
  local_mocked_bindings(
    night_prior_sd = function(...) NULL,
    night_booth_update = function(...) list(n_updated = 0L, counted = c(S = 0), shares = NULL, sd = NULL, resolved = 0),
    simulate_seat_contests = fake_sim)
  st <- list(shares = matrix(50, 1, 2, dimnames = list("S", c("ALP", "GRN"))), n_sims = 4L, swd = NULL, htv_ov = "none",
             htv_card = list(p = 0.75, labor_above = "labor", greens_above = "greens"))
  conv <- list(live = data.frame(district = "S"), counted = data.frame(), tcp = data.frame())
  r <- night_run_update(st, conv, NULL, use_tcp = FALSE)
  expect_equal(unname(r$sim$totals[, "ALP"]), c(1L, 1L, 1L, 0L))               # 3 of 4 draws from the Labor-above run
  expect_equal(attr(r$sim, "htv_card")$p, 0.75)
  st$htv_card <- NULL
  r0 <- night_run_update(st, conv, NULL, use_tcp = FALSE)
  expect_equal(unname(r0$sim$totals[, "ALP"]), rep(0L, 4L))                    # no card: the single run with htv_ov
  expect_null(attr(r0$sim, "htv_card"))
})

test_that("night_run_update passes the state's seat cluster factor to the simulation, and none from an older state", {
  seen <- new.env()
  fake_sim <- function(..., seat_cluster = NULL, cluster_rho = NULL) {
    seen$sc <- seat_cluster; seen$rho <- cluster_rho
    list(totals = cbind(ALP = 1L), tcp_winner = matrix("ALP", 1, 1, dimnames = list(NULL, "S")),
         tcp_runnerup = matrix("GRN", 1, 1, dimnames = list(NULL, "S")), tcp_share = matrix(0.55, 1, 1, dimnames = list(NULL, "S")),
         win_prob = data.frame(seat = "S", party = "ALP", prob = 1))
  }
  local_mocked_bindings(
    night_prior_sd = function(...) NULL,
    night_booth_update = function(...) list(n_updated = 0L, counted = c(S = 0), shares = NULL, sd = NULL, resolved = 0),
    simulate_seat_contests = fake_sim)
  st <- list(shares = matrix(50, 1, 2, dimnames = list("S", c("ALP", "GRN"))), n_sims = 1L, swd = NULL, htv_ov = "none",
             seat_cluster = cbind(region = 1L, type = 2L), cluster_rho = list(region = c(ALP = 0.1), type = c(ALP = 0.2)))
  conv <- list(live = data.frame(district = "S"), counted = data.frame(), tcp = data.frame())
  night_run_update(st, conv, NULL, use_tcp = FALSE)
  expect_identical(seen$sc, st$seat_cluster); expect_identical(seen$rho, st$cluster_rho)
  st$seat_cluster <- NULL; st$cluster_rho <- NULL
  night_run_update(st, conv, NULL, use_tcp = FALSE)
  expect_null(seen$sc); expect_null(seen$rho)
})

test_that("night_apply_tcp(own_fp = TRUE) reads each draw's flow from its own primaries, so outlying draws cannot skew the centre", {
  # 7 typical draws (IND 36, LNP 40, a = 52.6%) and 3 far-off draws (IND 66, LNP 22, a = 74.3%): every draw's OWN
  # implied flow to IND is 0.69. Counted primaries IND 36 / LNP 40 and a counted flow of 0.776, i.e. good news for IND.
  n <- 10L; pa <- c(rep(0.526, 7), rep(0.743, 3))
  fp <- array(0, c(n, 1, 2), dimnames = list(NULL, "W", c("IND", "LNP")))
  fp[, 1, "IND"] <- c(rep(36, 7), rep(66, 3)); fp[, 1, "LNP"] <- c(rep(40, 7), rep(22, 3))
  sim <- list(totals = cbind(IND = rep(1L, n), LNP = rep(0L, n)),
              win_prob = data.frame(seat = "W", party = "IND", prob = 1),
              tcp_winner = matrix("IND", n, 1, dimnames = list(NULL, "W")),
              tcp_runnerup = matrix("LNP", n, 1, dimnames = list(NULL, "W")),
              tcp_share = matrix(pa, n, 1, dimnames = list(NULL, "W")), fp_draws = fp)
  obs <- data.frame(seat = "W", a = "IND", b = "LNP", fp_a = 36, fp_b = 40, flow = 0.776, flow_se = 0.001, share_a = 0.54)
  p_old <- night_apply_tcp(sim, obs)$win_prob; p_own <- night_apply_tcp(sim, obs, own_fp = TRUE)$win_prob
  expect_lt(sum(p_old$prob[p_old$party == "IND"]), 0.5)        # counted primaries: the far draws read as flow 1.6 and drag
  expect_equal(sum(p_own$prob[p_own$party == "IND"]), 1)        # own primaries: every draw moves toward IND, as the count says
  sim$fp_draws <- NULL
  expect_error(night_apply_tcp(sim, obs, own_fp = TRUE), "NX11")
})

test_that("night_apply_tcp: the prior flow's spread widens when few draws hold the pair (NIGHT_TCP_FLOW_TAU2); 0 switches it off", {
  mk <- function(n) {   # n draws, implied flow to a all ~0.60 (sd ~0); counted flow 0.80, se 0.023 (as the floor test below)
    pa <- 0.36 + 0.24 * (0.60 + seq(-1, 1, length.out = n) * 1e-4)
    sim <- list(totals = cbind(IND = rep(0L, n), LNP = rep(1L, n)), win_prob = data.frame(seat = "W", party = "LNP", prob = 1),
                tcp_winner = matrix("LNP", n, 1, dimnames = list(NULL, "W")), tcp_runnerup = matrix("IND", n, 1, dimnames = list(NULL, "W")),
                tcp_share = matrix(1 - pa, n, 1, dimnames = list(NULL, "W")))
    attr(night_apply_tcp(sim, data.frame(seat = "W", a = "IND", b = "LNP", fp_a = 36, fp_b = 40, flow = 0.80, flow_se = 0.023, share_a = 0.552)), "night_tcp")$post_a
  }
  off10 <- withr::with_envvar(c(NIGHT_TCP_FLOW_TAU2 = "0"), mk(10L))
  on10 <- withr::with_envvar(c(NIGHT_TCP_FLOW_TAU2 = "0.028"), mk(10L))
  on10000 <- withr::with_envvar(c(NIGHT_TCP_FLOW_TAU2 = "0.028"), mk(10000L))
  off10000 <- withr::with_envvar(c(NIGHT_TCP_FLOW_TAU2 = "0"), mk(10000L))
  expect_gt(on10, off10 + 0.02)                        # 10 draws: the wide prior lets the counted flow move the share
  expect_lt(abs(on10000 - off10000), (on10 - off10) / 3)   # 10,000 draws: a small fraction of the effect (sd 0.010 to 0.020)
  expect_equal(withr::with_envvar(c(NIGHT_TCP_FLOW_TAU2 = "0"), mk(10L)), off10)   # off is repeatable
})

test_that("night_apply_tcp(unseen = TRUE) keeps the counted result for the counted votes and projects only the unseen ones", {
  # St Albans shape: 80% counted at a = 52.9%, the draws' own pre-election flow far below the counted flow. The old rule
  # applies one blended flow to every vote; the unseen rule keeps 0.8 * 0.529 and projects the other 20% only.
  n <- 10L
  fp <- array(0, c(n, 1, 2), dimnames = list(NULL, "S", c("ALP", "LNP")))
  fp[, 1, "ALP"] <- 31; fp[, 1, "LNP"] <- 26
  sim <- list(totals = cbind(ALP = rep(1L, n), LNP = rep(0L, n)), win_prob = data.frame(seat = "S", party = "ALP", prob = 1),
              tcp_winner = matrix("ALP", n, 1, dimnames = list(NULL, "S")), tcp_runnerup = matrix("LNP", n, 1, dimnames = list(NULL, "S")),
              tcp_share = matrix(seq(0.44, 0.53, length.out = n), n, 1, dimnames = list(NULL, "S")), fp_draws = fp)
  obs <- data.frame(seat = "S", a = "ALP", b = "LNP", fp_a = 31, fp_b = 26, flow = 0.5033, flow_se = 0.0376, share_a = 0.5284,
                    raw_share_a = 0.5288, votes = 29000, fp_votes = 29000, fp_all = 29000, cfa = 8300, cfb = 6800, counted_frac = 0.8)
  r_old <- attr(night_apply_tcp(sim, obs, own_fp = FALSE), "night_tcp")
  r_new <- attr(night_apply_tcp(sim, obs, own_fp = FALSE, unseen = TRUE), "night_tcp")
  sim_new <- night_apply_tcp(sim, obs, own_fp = FALSE, unseen = TRUE)
  expect_gt(length(unique(round(sim_new$tcp_share[, 1], 6))), 1)     # one value PER DRAW (a scalar broadcast to every draw was the NX13! fault)
  expect_gt(r_new$post_a, r_old$post_a)                              # the counted 52.9% is no longer pulled down by the prior flow
  expect_gt(r_new$post_a, 0.8 * 0.5288 + 0.2 * 0.40)               # at least the counted part plus a low unseen share
  expect_lt(r_new$post_a, 0.5288 + 0.01)
  obs100 <- obs; obs100$counted_frac <- 1                            # nothing unseen: the old rule applies unchanged
  expect_equal(attr(night_apply_tcp(sim, obs100, own_fp = FALSE, unseen = TRUE), "night_tcp")$post_a, attr(night_apply_tcp(sim, obs100, own_fp = FALSE), "night_tcp")$post_a)
  obs_lag <- obs; obs_lag$fp_all <- 29000 / 0.9                        # 2CP pages cover only 90% of the counted votes: the rest is unseen too
  r_lag <- attr(night_apply_tcp(sim, obs_lag, own_fp = FALSE, unseen = TRUE), "night_tcp")
  expect_true(is.finite(r_lag$post_a)); expect_lt(r_lag$post_a, r_new$post_a + 0.02)
  r_k <- attr(night_apply_tcp(sim, obs, own_fp = FALSE, unseen = TRUE, unseen_kappa = 1e7), "night_tcp")   # prior flow only for the unseen votes
  expect_lt(r_k$post_a, r_new$post_a)
})

test_that("night_apply_tcp(flow_sd_floor) gives the counted flow its weight when the draws' flows are near-identical", {
  # 10 draws, implied flow to a all ~0.60 (sd ~0); counted flow 0.80 with se 0.023. The floor alone is under test:
  # the few-draws variance term (NIGHT_TCP_FLOW_TAU2) would widen the prior here, so it is off.
  withr::local_envvar(NIGHT_TCP_FLOW_TAU2 = "0")
  n <- 10L; pa <- 0.36 + 0.24 * (0.60 + seq(-1, 1, length.out = n) * 1e-4)
  sim <- list(totals = cbind(IND = rep(0L, n), LNP = rep(1L, n)), win_prob = data.frame(seat = "W", party = "LNP", prob = 1),
              tcp_winner = matrix("LNP", n, 1, dimnames = list(NULL, "W")), tcp_runnerup = matrix("IND", n, 1, dimnames = list(NULL, "W")),
              tcp_share = matrix(1 - pa, n, 1, dimnames = list(NULL, "W")))
  obs <- data.frame(seat = "W", a = "IND", b = "LNP", fp_a = 36, fp_b = 40, flow = 0.80, flow_se = 0.023, share_a = 0.552)
  lo <- attr(night_apply_tcp(sim, obs), "night_tcp"); hi <- attr(night_apply_tcp(sim, obs, flow_sd_floor = 0.065), "night_tcp")
  expect_lt(lo$post_a, 0.52)                       # floor 0.01: the count gets ~16% weight, a stays below 50%
  expect_gt(hi$post_a, 0.52)                       # floor 0.065: the count dominates (prior 0.504, count 0.552)
  expect_equal(hi$changed, n)
})

test_that("rows spliced in from an older election give the booth swing only, not turnout or early share", {
  # booths-vic2026-ref.csv: 2022 booths plus Narracan's 2018 ones (ref_year 2018), whose votes sit on old boundaries.
  ref <- data.frame(district = c("Morwell", "Morwell", "Narracan", "Narracan"),
                    booth = c("Moe", NA, "Warragul", NA), booth_type = c("ordinary", "early", "ordinary", "early"),
                    party = "Liberal", votes = c(500, 500, 900, 100), ref_year = c(2022L, 2022L, 2018L, 2018L))
  stats <- data.frame(district = c("Morwell District", "Narracan District"), enrolment = c(2000, 2000))
  tt <- night_turnout_table(stats, ref)
  expect_identical(tt$district, "Morwell")     # Narracan is left to the statewide rate, as with no rows at all
  expect_equal(tt$night_votes, 1000)
  ef <- night_early_frac(data.frame(district = c("Morwell", "Narracan"), booth_type = "early", votes = 50),
                         c(Morwell = 1000, Narracan = 1000), ref)
  expect_false("Narracan" %in% names(ef))       # no 2018 early share (10% here) applied to 2026
  expect_identical(night_turnout_table(stats, ref[, -6])$district, c("Morwell", "Narracan"))   # no ref_year: unchanged
  ref$ref_year[1] <- NA
  expect_error(night_turnout_table(stats, ref), "NW18!")
})

test_that("the live night cycle runs at the fitted pair_cal unless told otherwise", {
  expect_identical(.night_pair_cal_cfg(NULL), .NIGHT_PAIR_CAL)
  expect_identical(.night_pair_cal_cfg("fitted"), .NIGHT_PAIR_CAL)
  expect_null(.night_pair_cal_cfg("off"))
  expect_equal(.night_pair_cal_cfg("1.5,0.7"), c(1.5, 0.7))
  expect_error(.night_pair_cal_cfg("1.5"), "NW19!")
  expect_error(.night_pair_cal_cfg("a,b"), "NW19!")
  expect_length(.NIGHT_PAIR_CAL, 2L)
})

test_that("night_stale_check warns once per quiet spell and resets on a new snapshot", {
  t0 <- as.POSIXct("2026-11-28 19:00:00", tz = "Australia/Melbourne")
  st <- night_stale_check(NULL, "20261128_190000", t0, 20)
  expect_null(st$message)
  st <- night_stale_check(st, "20261128_190000", t0 + 19 * 60, 20)
  expect_null(st$message)                                   # not yet 20 minutes
  st <- night_stale_check(st, "20261128_190000", t0 + 21 * 60, 20)
  expect_match(st$message, "^NWL3! no new snapshot for 21 minutes")
  st <- night_stale_check(st, "20261128_190000", t0 + 40 * 60, 20)
  expect_null(st$message)                                   # once per spell, not every loop
  st <- night_stale_check(st, "20261128_194000", t0 + 41 * 60, 20)
  expect_null(st$message)                                   # a new stamp ends the spell
  st <- night_stale_check(st, "20261128_194000", t0 + 62 * 60, 20)
  expect_match(st$message, "NWL3!")                         # and a new spell can warn again
  st0 <- night_stale_check(NULL, NA_character_, t0, 20)
  expect_match(night_stale_check(st0, NA_character_, t0 + 25 * 60, 20)$message, "newest none")
  off <- night_stale_check(NULL, "x", t0, 0)
  expect_null(night_stale_check(off, "x", t0 + 999 * 60, 0)$message)   # 0 turns it off
})

test_that("NIGHT_TCP_LATE_SPREAD narrows the spread to the unseen votes, keeps the mean and one draw in 1/p_corr wide; off is unchanged", {
  n <- 600L
  fp <- array(0, c(n, 1, 2), dimnames = list(NULL, "S", c("ALP", "LNP"))); fp[, 1, "ALP"] <- 31; fp[, 1, "LNP"] <- 26
  sim <- list(totals = cbind(ALP = rep(1L, n), LNP = rep(0L, n)), win_prob = data.frame(seat = "S", party = "ALP", prob = 1),
              tcp_winner = matrix("ALP", n, 1, dimnames = list(NULL, "S")), tcp_runnerup = matrix("LNP", n, 1, dimnames = list(NULL, "S")),
              tcp_share = matrix(seq(0.50, 0.56, length.out = n), n, 1, dimnames = list(NULL, "S")), fp_draws = fp)
  obs <- data.frame(seat = "S", a = "ALP", b = "LNP", fp_a = 31, fp_b = 26, flow = 0.5033, flow_se = 0.0376, share_a = 0.5284,
                    raw_share_a = 0.5288, votes = 29000, fp_votes = 29000, fp_all = 29000, cfa = 8300, cfb = 6800, counted_frac = 0.95)
  sh <- function(s) ifelse(s$tcp_winner[, 1] == "ALP", s$tcp_share[, 1], 1 - s$tcp_share[, 1])
  withr::local_envvar(NIGHT_TCP_LATE_SPREAD = NA)
  off <- sh(night_apply_tcp(sim, obs, unseen = TRUE))
  withr::local_envvar(NIGHT_TCP_LATE_SPREAD = "0.055,0.02,0")
  on <- sh(night_apply_tcp(sim, obs, unseen = TRUE))
  expect_equal(mean(on), mean(off), tolerance = 1e-9)                 # the mean is the unseen-votes projection either way
  expect_equal(stats::sd(on), 0.05 * 0.055, tolerance = 1e-6)         # sd = unseen share x tau
  expect_lt(stats::sd(on), stats::sd(off))
  withr::local_envvar(NIGHT_TCP_LATE_SPREAD = "0.055,0.02,0.02")     # one draw in 50 keeps its full spread (a count correction)
  on_c <- sh(night_apply_tcp(sim, obs, unseen = TRUE))
  expect_equal(sum(abs(on_c - off) < 1e-12), n / 50)
  withr::local_envvar(NIGHT_TCP_LATE_SPREAD = "5,0.02,0")             # a target wider than the draws never widens them
  expect_equal(sh(night_apply_tcp(sim, obs, unseen = TRUE)), off)
  obs_full <- obs; obs_full$counted_frac <- 1                          # past the expected total: still read as 2% unseen, not skipped
  withr::local_envvar(NIGHT_TCP_LATE_SPREAD = "0.055,0.02,0")
  expect_equal(stats::sd(sh(night_apply_tcp(sim, obs_full, unseen = TRUE))), 0.02 * 0.055, tolerance = 1e-6)
  withr::local_envvar(NIGHT_TCP_LATE_SPREAD = "0.055,0.9,0")
  expect_error(night_apply_tcp(sim, obs, unseen = TRUE), "NX34")
})
