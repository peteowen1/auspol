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
})
