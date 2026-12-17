test_that("nswec_feed_read_la() and nswec_booth_table() parse NSWEC v6.3 LA XML and zip", {
  xml_str <- '<?xml version="1.0" encoding="UTF-8"?>
<MediaFeed Verbose="true" Id="000002-SG2701-LA" Created="2027-03-13T19:30:00+11:00" Phase="ElectionNight">
  <EventIdentifier Id="2701"><EventName>NSW State General Election 2027</EventName></EventIdentifier>
  <Election>
    <ElectionIdentifier Id="LA"><ElectionName>Legislative Assembly</ElectionName><ElectionCategory>State</ElectionCategory></ElectionIdentifier>
    <House>
      <Contests>
        <Contest Updated="2027-03-13T19:25:00+11:00">
          <ContestIdentifier Id="101"><ContestName>Parramatta</ContestName></ContestIdentifier>
          <PollingDistrictIdentifier Id="101"><Name>Parramatta</Name></PollingDistrictIdentifier>
          <Declared>false</Declared>
          <NumberOfPositions>1</NumberOfPositions>
          <Enrolment>58000</Enrolment>
          <FirstPreferences Updated="2027-03-13T19:25:00+11:00" PollingPlacesReturned="2" PollingPlacesExpected="20">
            <Candidate Independent="false">
              <CandidateIdentifier Id="1"><CandidateName>Davis Donna</CandidateName></CandidateIdentifier>
              <Affiliation><AffiliationIdentifier Id="10" ShortCode="ALP"><RegisteredName>Labor</RegisteredName></AffiliationIdentifier></Affiliation>
              <Elected>false</Elected><BallotPosition>1</BallotPosition><Votes>1200</Votes>
              <VotesByType><Votes Type="Ordinary">900</Votes><Votes Type="PrePoll">300</Votes></VotesByType>
            </Candidate>
            <Candidate Independent="false">
              <CandidateIdentifier Id="2"><CandidateName>Lib Candidate</CandidateName></CandidateIdentifier>
              <Affiliation><AffiliationIdentifier Id="11" ShortCode="LIB"><RegisteredName>Liberal</RegisteredName></AffiliationIdentifier></Affiliation>
              <Elected>false</Elected><BallotPosition>2</BallotPosition><Votes>1000</Votes>
              <VotesByType><Votes Type="Ordinary">750</Votes><Votes Type="PrePoll">250</Votes></VotesByType>
            </Candidate>
            <Candidate Independent="true">
              <CandidateIdentifier Id="3"><CandidateName>Local Ind</CandidateName></CandidateIdentifier>
              <Elected>false</Elected><BallotPosition>3</BallotPosition><Votes>400</Votes>
              <VotesByType><Votes Type="Ordinary">300</Votes><Votes Type="PrePoll">100</Votes></VotesByType>
            </Candidate>
            <Formal><Votes>2600</Votes></Formal><Informal><Votes>80</Votes></Informal><Total><Votes>2680</Votes></Total>
          </FirstPreferences>
          <TwoCandidatePreferred Updated="2027-03-13T19:25:00+11:00" PollingPlacesReturned="2" PollingPlacesExpected="20">
            <Candidate><CandidateIdentifier Id="1"><CandidateName>Davis Donna</CandidateName></CandidateIdentifier><Votes>1320</Votes></Candidate>
            <Candidate><CandidateIdentifier Id="2"><CandidateName>Lib Candidate</CandidateName></CandidateIdentifier><Votes>1080</Votes></Candidate>
          </TwoCandidatePreferred>
          <PollingPlaces>
            <PollingPlace Updated="2027-03-13T19:25:00+11:00">
              <PollingPlaceIdentifier Id="501" Name="Parramatta Public School"/>
              <FirstPreferences Updated="2027-03-13T19:25:00+11:00">
                <Candidate><CandidateIdentifier Id="1"/><Votes>900</Votes></Candidate>
                <Candidate><CandidateIdentifier Id="2"/><Votes>750</Votes></Candidate>
                <Candidate><CandidateIdentifier Id="3"/><Votes>300</Votes></Candidate>
                <Formal><Votes>1950</Votes></Formal><Informal><Votes>60</Votes></Informal><Total><Votes>2010</Votes></Total>
              </FirstPreferences>
              <TwoCandidatePreferred Updated="2027-03-13T19:25:00+11:00">
                <Candidate><CandidateIdentifier Id="1"/><Votes>990</Votes></Candidate>
                <Candidate><CandidateIdentifier Id="2"/><Votes>810</Votes></Candidate>
              </TwoCandidatePreferred>
            </PollingPlace>
            <PollingPlace Updated="2027-03-13T19:25:00+11:00">
              <PollingPlaceIdentifier Id="502" Name="Postal"/>
              <FirstPreferences Updated="2027-03-13T19:25:00+11:00">
                <Candidate><CandidateIdentifier Id="1"/><Votes>100</Votes></Candidate>
                <Candidate><CandidateIdentifier Id="2"/><Votes>120</Votes></Candidate>
                <Candidate><CandidateIdentifier Id="3"/><Votes>30</Votes></Candidate>
                <Formal><Votes>250</Votes></Formal>
              </FirstPreferences>
            </PollingPlace>
          </PollingPlaces>
        </Contest>
      </Contests>
    </House>
  </Election>
</MediaFeed>'

  f_xml <- tempfile(fileext = ".xml")
  writeLines(xml_str, f_xml)
  on.exit(unlink(f_xml), add = TRUE)

  feed <- nswec_feed_read_la(f_xml)
  expect_equal(feed$meta$id, "000002-SG2701-LA")
  expect_equal(nrow(feed$contests), 1L)
  expect_equal(feed$contests$district[1], "Parramatta")
  expect_equal(feed$contests$enrolment[1], 58000)
  expect_equal(nrow(feed$candidates), 3L)
  expect_equal(nrow(feed$booths), 6L)
  expect_equal(nrow(feed$booth_tcp), 2L)

  places <- data.table::data.table(district = "Parramatta", booth = c("Parramatta Public School", "Northmead High"))
  conv <- nswec_booth_table(feed, places = places)
  expect_equal(conv$n_placeholder_booths, 1L)
  expect_true("Northmead High" %in% conv$live$booth)
  expect_true("postal" %in% conv$live$booth_type)
  expect_true("early" %in% conv$live$booth_type)
  expect_equal(nrow(conv$tcp), 2L)

  # Check OPV exhaustion on Parramatta Public School: formal 1950, 2CP 1800 -> 150 exhausted out of 300 IND = 50%
  sh <- matrix(c(45, 40, 15), nrow = 1, dimnames = list("Parramatta", c("ALP", "LNP", "IND")))
  obs <- night_tcp_obs(conv$tcp, conv$live, list(Parramatta = "Parramatta Public School"), sh, opv = TRUE)
  expect_equal(nrow(obs), 1L)
  expect_equal(obs$exhaust[1], 0.5, tolerance = 1e-6)
  expect_equal(obs$flow[1], 0.6, tolerance = 1e-6)
  expect_equal(nswec_feed_status(feed, expected_seats = 1L), "live")
})

test_that("nswec_feed_read_la() handles final declared XML, DistributionOfPreferences fallback, Maverick TCP, and status flips", {
  xml_final <- '<?xml version="1.0" encoding="UTF-8"?>
<MediaFeed Verbose="true" Id="000145-SG2701-LA" Created="2027-04-12T14:30:00+10:00" Phase="Final">
  <EventIdentifier Id="2701"><EventName>NSW State General Election 2027</EventName></EventIdentifier>
  <Election>
    <ElectionIdentifier Id="LA"><ElectionName>Legislative Assembly</ElectionName></ElectionIdentifier>
    <House>
      <Contests>
        <Contest Updated="2027-04-12T14:00:00+10:00">
          <PollingDistrictIdentifier Id="101"><Name>Parramatta</Name></PollingDistrictIdentifier>
          <Declared>true</Declared>
          <Enrolment>58000</Enrolment>
          <FirstPreferences Updated="2027-04-12T14:00:00+10:00" PollingPlacesReturned="20" PollingPlacesExpected="20">
            <Candidate Independent="false">
              <CandidateIdentifier Id="1"><CandidateName>Davis Donna</CandidateName></CandidateIdentifier>
              <Affiliation><AffiliationIdentifier Id="10" ShortCode="ALP"><RegisteredName>Labor</RegisteredName></AffiliationIdentifier></Affiliation>
              <Elected>true</Elected><Votes>24000</Votes>
            </Candidate>
            <Candidate Independent="false">
              <CandidateIdentifier Id="2"><CandidateName>Lib Candidate</CandidateName></CandidateIdentifier>
              <Affiliation><AffiliationIdentifier Id="11" ShortCode="LIB"><RegisteredName>Liberal</RegisteredName></AffiliationIdentifier></Affiliation>
              <Elected>false</Elected><Votes>19000</Votes>
            </Candidate>
            <Candidate Independent="true">
              <CandidateIdentifier Id="3"><CandidateName>Local Ind</CandidateName></CandidateIdentifier>
              <Elected>false</Elected><Votes>5000</Votes>
            </Candidate>
            <Formal><Votes>48000</Votes></Formal><Informal><Votes>1500</Votes></Informal>
          </FirstPreferences>
          <TwoCandidatePreferred Updated="2027-04-12T14:00:00+10:00">
            <Candidate><CandidateIdentifier Id="1"/><Votes>26200</Votes></Candidate>
            <Candidate><CandidateIdentifier Id="2"/><Votes>20100</Votes></Candidate>
            <Exhausted><Votes>1700</Votes></Exhausted>
          </TwoCandidatePreferred>
        </Contest>
        <Contest Updated="2027-04-12T14:05:00+10:00">
          <PollingDistrictIdentifier Id="102"><Name>Balmain</Name></PollingDistrictIdentifier>
          <Declared>true</Declared>
          <Enrolment>56000</Enrolment>
          <FirstPreferences Updated="2027-04-12T14:05:00+10:00" PollingPlacesReturned="18" PollingPlacesExpected="18">
            <Candidate Independent="false">
              <CandidateIdentifier Id="11"><CandidateName>Shetty Kobi</CandidateName></CandidateIdentifier>
              <Affiliation><AffiliationIdentifier Id="20" ShortCode="GRN"><RegisteredName>The Greens</RegisteredName></AffiliationIdentifier></Affiliation>
              <Elected>true</Elected><Votes>19500</Votes>
            </Candidate>
            <Candidate Independent="false">
              <CandidateIdentifier Id="12"><CandidateName>Alp Candidate</CandidateName></CandidateIdentifier>
              <Affiliation><AffiliationIdentifier Id="10" ShortCode="ALP"><RegisteredName>Labor</RegisteredName></AffiliationIdentifier></Affiliation>
              <Elected>false</Elected><Votes>17500</Votes>
            </Candidate>
            <Candidate Independent="false">
              <CandidateIdentifier Id="13"><CandidateName>Lib Candidate</CandidateName></CandidateIdentifier>
              <Affiliation><AffiliationIdentifier Id="11" ShortCode="LIB"><RegisteredName>Liberal</RegisteredName></AffiliationIdentifier></Affiliation>
              <Elected>false</Elected><Votes>9000</Votes>
            </Candidate>
            <Formal><Votes>46000</Votes></Formal><Informal><Votes>1100</Votes></Informal>
          </FirstPreferences>
          <TwoCandidatePreferred Maverick="true" Updated="2027-04-12T14:05:00+10:00">
            <Candidate><CandidateIdentifier Id="12"/><Votes>0</Votes></Candidate>
            <Candidate><CandidateIdentifier Id="13"/><Votes>0</Votes></Candidate>
          </TwoCandidatePreferred>
          <DistributionOfPreferences>
            <Count Number="1">
              <Candidate><CandidateIdentifier Id="11"/><ProgressiveTotal>19500</ProgressiveTotal></Candidate>
              <Candidate><CandidateIdentifier Id="12"/><ProgressiveTotal>17500</ProgressiveTotal></Candidate>
              <Candidate><CandidateIdentifier Id="13"/><ProgressiveTotal>9000</ProgressiveTotal></Candidate>
              <Exhausted><ProgressiveTotal>0</ProgressiveTotal></Exhausted>
            </Count>
            <Count Number="2">
              <Candidate><CandidateIdentifier Id="11"/><ProgressiveTotal>21300</ProgressiveTotal></Candidate>
              <Candidate><CandidateIdentifier Id="12"/><ProgressiveTotal>20400</ProgressiveTotal></Candidate>
              <Candidate><CandidateIdentifier Id="13"/><ProgressiveTotal>0</ProgressiveTotal></Candidate>
              <Exhausted><ProgressiveTotal>4300</ProgressiveTotal></Exhausted>
            </Count>
          </DistributionOfPreferences>
        </Contest>
      </Contests>
    </House>
  </Election>
</MediaFeed>'

  td <- tempfile("nswec_snap_")
  dir.create(td, recursive = TRUE)
  on.exit(unlink(td, recursive = TRUE), add = TRUE)
  f1 <- file.path(td, "000010-SG2701-LA.xml")
  f2 <- file.path(td, "000145-SG2701-LA.xml")
  writeLines("<MediaFeed/>", f1)
  writeLines(xml_final, f2)

  expect_equal(basename(nswec_feed_latest(td, event = "SG2701")), "000145-SG2701-LA.xml")

  feed <- nswec_feed_read_la(f2)
  expect_equal(nrow(feed$contests), 2L)
  expect_true(all(feed$contests$declared))
  expect_equal(feed$contests$formal, c(48000, 46000))
  expect_equal(feed$contests$tcp_source, c("two_candidate_preferred", "distribution_of_preferences"))
  expect_equal(feed$candidates[elected == TRUE]$name, c("Davis Donna", "Shetty Kobi"))

  # Parramatta came from TwoCandidatePreferred with Exhausted=1700
  p_tcp <- feed$tcp_district[district_id == "101"]
  expect_equal(nrow(p_tcp), 2L)
  expect_equal(p_tcp$votes, c(26200, 20100))
  expect_equal(p_tcp$exhausted[1], 1700)

  # Balmain skipped Maverick TCP and fell back to final Count Number="2" of DistributionOfPreferences
  b_tcp <- feed$tcp_district[district_id == "102"]
  expect_equal(nrow(b_tcp), 2L)
  expect_equal(b_tcp$candidate_id, c("11", "12"))
  expect_equal(b_tcp$votes, c(21300, 20400))
  expect_equal(b_tcp$exhausted[1], 4300)
  expect_equal(b_tcp$source[1], "distribution_of_preferences")

  # Status stays counting_week until all expected seats are declared
  expect_equal(nswec_feed_status(feed, expected_seats = 93L), "counting_week")
  expect_equal(nswec_feed_status(feed, expected_seats = 2L), "final")
})
