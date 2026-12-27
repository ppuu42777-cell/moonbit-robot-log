///|
/// Whitebox tests: internal helpers of the parser.

///|
test "parse_epoch_precise preserves milliseconds and sub-ms nanoseconds" {
  @test.assert_eq(parse_epoch_precise("1797933600"), Some((1797933600000L, 0)))
  @test.assert_eq(
    parse_epoch_precise("1797933600.5"),
    Some((1797933600500L, 0)),
  )
  @test.assert_eq(
    parse_epoch_precise("1797933600.123456789"),
    Some((1797933600123L, 456789)),
  )
  @test.assert_eq(
    parse_epoch_precise("1797933600.123005"),
    Some((1797933600123L, 5000)),
  )
  @test.assert_eq(parse_epoch_precise("not-a-number") is None, true)
  @test.assert_eq(parse_epoch_precise("1797933600.") is None, true)
  @test.assert_eq(parse_epoch_precise("-5") is None, true)
  // Int64 overflow guard rejects absurdly huge numbers cleanly.
  @test.assert_eq(
    parse_epoch_precise("99999999999999999999999.000") is None,
    true,
  )
  @test.assert_eq(parse_epoch_precise("99999999999999999") is None, true)
}

///|
test "parse_iso_precise known values and comma decimal separator" {
  @test.assert_eq(parse_iso_precise("1970-01-01 00:00:00"), Some((0L, 0)))
  @test.assert_eq(
    parse_iso_precise("2026-12-22T10:00:00.250"),
    Some((1797933600250L, 0)),
  )
  @test.assert_eq(
    parse_iso_precise("2026-12-22 10:00:00,250123"),
    Some((1797933600250L, 123000)),
  )
  @test.assert_eq(parse_iso_precise("2026-13-22 10:00:00") is None, true)
  @test.assert_eq(parse_iso_precise("2026/12/22 10:00:00") is None, true)
}

///|
test "parse_iso_precise timezone offsets and calendar validation" {
  // 2026-12-22 10:00:00.250 UTC == 1797933600250 ms
  @test.assert_eq(
    parse_iso_precise("2026-12-22T10:00:00.250Z"),
    Some((1797933600250L, 0)),
  )
  @test.assert_eq(
    parse_iso_precise("2026-12-22T18:00:00.250+08:00"),
    Some((1797933600250L, 0)),
  )
  @test.assert_eq(
    parse_iso_precise("2026-12-22 05:00:00.250-05:00"),
    Some((1797933600250L, 0)),
  )
  @test.assert_eq(
    parse_iso_precise("2026-12-22T15:30:00.250+0530"),
    Some((1797933600250L, 0)),
  )
  @test.assert_eq(
    parse_iso_precise("2026-12-22T18:00:00+08"),
    Some((1797933600000L, 0)),
  )
  // Leap year check: 2024 is leap, 2026 is not; April has 30 days.
  @test.assert_eq(parse_iso_precise("2024-02-29 00:00:00Z") is Some(_), true)
  @test.assert_eq(parse_iso_precise("2026-02-29 00:00:00Z") is None, true)
  @test.assert_eq(parse_iso_precise("2026-04-31 00:00:00Z") is None, true)
  // Out-of-range timezone offsets rejected.
  @test.assert_eq(parse_iso_precise("2026-12-22T10:00:00+25:00") is None, true)
  @test.assert_eq(parse_iso_precise("2026-12-22T10:00:00+08:60") is None, true)
  @test.assert_eq(parse_iso_precise("2026-12-22T10:00:00.Z") is None, true)
}

///|
test "days_from_civil epoch anchors" {
  @test.assert_eq(days_from_civil(1970L, 1L, 1L), 0L)
  @test.assert_eq(days_from_civil(1970L, 1L, 2L), 1L)
  // 2000-01-01 is 10957 days after the epoch.
  @test.assert_eq(days_from_civil(2000L, 1L, 1L), 10957L)
}
