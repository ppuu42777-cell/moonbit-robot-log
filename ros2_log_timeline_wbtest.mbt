///|
/// Whitebox tests: internal helpers of the parser.

///|
test "parse_epoch_ms precision handling" {
  @test.assert_eq(parse_epoch_ms("1797933600"), Some(1797933600000L))
  @test.assert_eq(parse_epoch_ms("1797933600.5"), Some(1797933600500L))
  @test.assert_eq(parse_epoch_ms("1797933600.123456789"), Some(1797933600123L))
  @test.assert_eq(parse_epoch_ms("not-a-number") is None, true)
  @test.assert_eq(parse_epoch_ms("1797933600.") is None, true)
  @test.assert_eq(parse_epoch_ms("-5") is None, true)
}

///|
test "parse_iso_ms known values" {
  @test.assert_eq(parse_iso_ms("1970-01-01 00:00:00"), Some(0L))
  @test.assert_eq(parse_iso_ms("2026-12-22T10:00:00.250"), Some(1797933600250L))
  @test.assert_eq(parse_iso_ms("2026-13-22 10:00:00") is None, true)
  @test.assert_eq(parse_iso_ms("2026/12/22 10:00:00") is None, true)
}

///|
test "days_from_civil epoch anchors" {
  @test.assert_eq(days_from_civil(1970L, 1L, 1L), 0L)
  @test.assert_eq(days_from_civil(1970L, 1L, 2L), 1L)
  // 2000-01-01 is 10957 days after the epoch.
  @test.assert_eq(days_from_civil(2000L, 1L, 1L), 10957L)
}
