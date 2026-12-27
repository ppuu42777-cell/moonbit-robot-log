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
test "parse_iso_ms timezone offsets and calendar validation" {
  // 2026-12-22 10:00:00.250 UTC == 1797933600250 ms
  @test.assert_eq(
    parse_iso_ms("2026-12-22T10:00:00.250Z"),
    Some(1797933600250L),
  )
  @test.assert_eq(
    parse_iso_ms("2026-12-22T18:00:00.250+08:00"),
    Some(1797933600250L),
  )
  @test.assert_eq(
    parse_iso_ms("2026-12-22 05:00:00.250-05:00"),
    Some(1797933600250L),
  )
  @test.assert_eq(
    parse_iso_ms("2026-12-22T15:30:00.250+0530"),
    Some(1797933600250L),
  )
  @test.assert_eq(parse_iso_ms("2026-12-22T18:00:00+08"), Some(1797933600000L))
  // Leap year check: 2024 is leap, 2026 is not; April has 30 days.
  @test.assert_eq(parse_iso_ms("2024-02-29 00:00:00Z") is Some(_), true)
  @test.assert_eq(parse_iso_ms("2026-02-29 00:00:00Z") is None, true)
  @test.assert_eq(parse_iso_ms("2026-04-31 00:00:00Z") is None, true)
  // Out-of-range timezone offsets rejected.
  @test.assert_eq(parse_iso_ms("2026-12-22T10:00:00+25:00") is None, true)
  @test.assert_eq(parse_iso_ms("2026-12-22T10:00:00+08:60") is None, true)
  @test.assert_eq(parse_iso_ms("2026-12-22T10:00:00.Z") is None, true)
}

///|
test "days_from_civil epoch anchors" {
  @test.assert_eq(days_from_civil(1970L, 1L, 1L), 0L)
  @test.assert_eq(days_from_civil(1970L, 1L, 2L), 1L)
  // 2000-01-01 is 10957 days after the epoch.
  @test.assert_eq(days_from_civil(2000L, 1L, 1L), 10957L)
}
