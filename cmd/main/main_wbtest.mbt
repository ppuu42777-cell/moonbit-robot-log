///|
test "parse_args handles multi-file, thresholds, filters, rules, and CI flags" {
  let res = parse_args([
    "ros2-log-timeline", "lidar.log", "chassis.log", "--json", "--rules", "rules.txt",
    "--merge-window", "15", "--silence", "45", "--burst", "4", "--node", "lidar_driver",
    "--category", "lidar", "--min-level", "WARN", "--from", "5", "--to", "120", "--fail-on-fatal",
    "-o", "out.json",
  ])
  guard res is Ok(cfg) else { fail("expected Ok") }
  @test.assert_eq(cfg.inputs.length(), 2)
  @test.assert_eq(cfg.format, "json")
  @test.assert_eq(cfg.rules_path, Some("rules.txt"))
  @test.assert_eq(cfg.output, Some("out.json"))
  @test.assert_eq(cfg.options.merge_window_ms, 15000L)
  @test.assert_eq(cfg.options.silence_threshold_ms, 45000L)
  @test.assert_eq(cfg.options.burst_min_count, 4)
  @test.assert_eq(cfg.filter.nodes, ["lidar_driver"])
  @test.assert_eq(cfg.filter.categories, [@app.Lidar])
  @test.assert_eq(cfg.filter.min_level, Some(@app.Warn))
  @test.assert_eq(cfg.filter.from_offset_ms, Some(5000L))
  @test.assert_eq(cfg.filter.to_offset_ms, Some(120000L))
  @test.assert_eq(cfg.fail_on_fatal, true)
}

///|
test "parse_args handles help, demo, summary, and fail-on-error flags" {
  @test.assert_eq(usage().contains("ros2-log-timeline"), true)
  let res = parse_args([
    "ros2-log-timeline", "--demo", "--summary", "--fail-on-error", "--help",
  ])
  guard res is Ok(cfg) else { fail("expected Ok") }
  @test.assert_eq(cfg.demo, true)
  @test.assert_eq(cfg.format, "summary")
  @test.assert_eq(cfg.fail_on_error, true)
  @test.assert_eq(cfg.show_help, true)
}

///|
test "parse_args rejects invalid options cleanly" {
  @test.assert_eq(parse_args(["app", "--unknown"]) is Err(_), true)
  @test.assert_eq(parse_args(["app", "--category", "nope"]) is Err(_), true)
  @test.assert_eq(parse_args(["app", "--merge-window", "abc"]) is Err(_), true)
  @test.assert_eq(parse_args(["app", "--silence", ""]) is Err(_), true)
  @test.assert_eq(parse_args(["app", "--silence", "abc"]) is Err(_), true)
  @test.assert_eq(parse_args(["app", "--burst", "0"]) is Err(_), true)
  @test.assert_eq(parse_args(["app", "--min-level", "bad"]) is Err(_), true)
  @test.assert_eq(parse_args(["app", "--from", "bad"]) is Err(_), true)
  @test.assert_eq(parse_args(["app", "--to", "bad"]) is Err(_), true)
  @test.assert_eq(parse_args(["app", "--compare"]) is Err(_), true)
  @test.assert_eq(
    parse_args(["app", "--compare", "only_one.log"]) is Err(_),
    true,
  )
  for
    flag in [
      "-o", "--rules", "--merge-window", "--silence", "--burst", "--node", "--category",
      "--min-level", "--from", "--to",
    ] {
    @test.assert_eq(parse_args(["app", flag]) is Err(_), true)
  }
}

///|
test "parse_args handles stdin dash, --csv, --compare, and --fail-on-regression" {
  let stdin_res = parse_args(["ros2-log-timeline", "-", "--csv"])
  guard stdin_res is Ok(scfg) else { fail("expected Ok for stdin") }
  @test.assert_eq(scfg.inputs, ["-"])
  @test.assert_eq(scfg.format, "csv")

  let svg_res = parse_args(["ros2-log-timeline", "--demo", "--svg"])
  guard svg_res is Ok(vcfg) else { fail("expected Ok for svg") }
  @test.assert_eq(vcfg.format, "svg")

  let cmp_res = parse_args([
    "ros2-log-timeline", "--compare", "v1.log", "v2.log", "--summary", "--fail-on-regression",
  ])
  guard cmp_res is Ok(ccfg) else { fail("expected Ok for compare") }
  @test.assert_eq(ccfg.compare_pair, Some(("v1.log", "v2.log")))
  @test.assert_eq(ccfg.format, "summary")
  @test.assert_eq(ccfg.fail_on_regression, true)

  let prec_res = parse_args(["ros2-log-timeline", "--demo", "--precise"])
  guard prec_res is Ok(pcfg) else { fail("expected Ok for --precise") }
  @test.assert_eq(pcfg.high_precision, true)

  // Adversarial CLI validation checks
  @test.assert_eq(
    parse_args(["app", "--from", "60", "--to", "10"]) is Err(_),
    true,
  )
  @test.assert_eq(
    parse_args(["app", "--compare", "a.log", "b.log", "--csv"]) is Err(_),
    true,
  )
  @test.assert_eq(
    parse_args(["app", "--compare", "a.log", "b.log", "--svg"]) is Err(_),
    true,
  )
  @test.assert_eq(
    parse_args(["app", "--merge-window", "99999999999999999999"]) is Err(_),
    true,
  )
  @test.assert_eq(
    parse_args(["app", "--silence", "9223372036854776"]) is Err(_),
    true,
  )
  @test.assert_eq(parse_args(["app", "--burst", "99999999999"]) is Err(_), true)
}
