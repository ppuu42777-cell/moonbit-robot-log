///|
/// Adversarial boundary & hardening regression tests (`v0.4.1`).

///|
test "UTF-8 BOM is stripped cleanly across rcl, JSONL, YAML, and rules files" {
  let rcl = "\u{feff}[ERROR] [1797933600.123456789] [lidar_driver]: mid360 frame lost\n"
  let rules = @ros2-log-timeline.parse_rules_text("\u{feff}lidar: mid360\n")
  @test.assert_eq(rules.length(), 1)
  let r1 = @ros2-log-timeline.parse_log_with_rules(rcl, rules)
  @test.assert_eq(r1.entries.length(), 1)
  @test.assert_eq(r1.unparsed_lines.length(), 0)
  @test.assert_eq(r1.entries[0].category, @ros2-log-timeline.Lidar)

  let jsonl = "\u{feff}{\"sec\": 1797933600, \"nanosec\": 500000, \"level\": 40, \"name\": \"cam\", \"msg\": \"camera drop\"}\n"
  let r2 = @ros2-log-timeline.parse_log(jsonl)
  @test.assert_eq(r2.entries.length(), 1)
  @test.assert_eq(r2.entries[0].sub_ms_ns, 500000)

  let yaml = "\u{feff}stamp:\n  sec: 1797933600\n  nanosec: 123456\nlevel: 40\nname: lidar\nmsg: 'lidar timeout'\n---\n"
  let r3 = @ros2-log-timeline.parse_log(yaml)
  @test.assert_eq(r3.entries.length(), 1)
  @test.assert_eq(r3.entries[0].sub_ms_ns, 123456)
}

///|
test "empty and BOM-only inputs report zero total_lines and valid outputs" {
  for raw in ["", "\u{feff}"] {
    let parsed = @ros2-log-timeline.parse_log(raw)
    @test.assert_eq(parsed.total_lines, 0)
    @test.assert_eq(parsed.entries.length(), 0)
    let yparsed = @ros2-log-timeline.parse_rosout_yaml_stream(raw)
    @test.assert_eq(yparsed.total_lines, 0)
    let rep = @ros2-log-timeline.analyze(parsed)
    @test.assert_eq(rep.health_score, 100)
    @test.assert_eq(
      @ros2-log-timeline.render_svg_timeline(rep).contains(
        "No ROS 2 log entries",
      ),
      true,
    )
  }
}

///|
test "nested ROS 2 /rosout JSONL stamp object, surrogate emoji, and overflow guard" {
  let log =
    #|{"stamp": {"sec": 1797933600, "nanosec": 123456789}, "level": 40, "name": "nav2", "msg": "bot \uD83E\uDD16 goal failed"}
    #|{"stamp": {"sec": 99999999999999999, "nanosec": 0}, "level": 40, "name": "bad", "msg": "overflow"}
    #|{"sec": 99999999999999999, "nanosec": 0, "level": 40, "name": "bad2", "msg": "overflow2"}
  let parsed = @ros2-log-timeline.parse_log(log)
  @test.assert_eq(parsed.entries.length(), 1)
  @test.assert_eq(parsed.entries[0].timestamp_ms, 1797933600123L)
  @test.assert_eq(parsed.entries[0].sub_ms_ns, 456789)
  @test.assert_eq(parsed.entries[0].message.contains("🤖"), true)
  @test.assert_eq(parsed.entries[0].category, @ros2-log-timeline.Navigation)
}

///|
test "YAML double-quoted backslash escapes and blank lines inside block scalar" {
  let yaml =
    #|stamp:
    #|  sec: 1797933600
    #|  nanosec: 0
    #|level: 40
    #|name: lidar_driver
    #|msg: "C:\\new\\test\\lidar_err"
    #|---
    #|stamp:
    #|  sec: 1797933605
    #|  nanosec: 0
    #|level: 40
    #|name: nav2
    #|msg: |
    #|  planner crashed
    #|
    #|  frame 2 after blank line
    #|file: nav2.cpp
    #|---
    #|stamp:
    #|  sec: 99999999999999999
    #|  nanosec: 0
    #|level: 40
    #|name: bad
    #|msg: 'overflow sec'
    #|---
  let parsed = @ros2-log-timeline.parse_log(yaml)
  @test.assert_eq(parsed.entries.length(), 2)
  @test.assert_eq(parsed.unparsed_lines.length(), 1)
  @test.assert_eq(parsed.entries[0].message, "C:\\new\\test\\lidar_err")
  @test.assert_eq(
    parsed.entries[1].message,
    "planner crashed\n\nframe 2 after blank line",
  )
}

///|
test "empty node brackets are rejected consistently across parser paths" {
  let log =
    #|[INFO] [1797933600.000] []: blank node
    #|[ERROR] [1797933601.000] [   ]: spaces node
    #|1797933602.000 [WARN] []: bare blank node
    #|[INFO] [1797933603.000] [real_node]: valid
  let parsed = @ros2-log-timeline.parse_log(log)
  @test.assert_eq(parsed.entries.length(), 1)
  @test.assert_eq(parsed.unparsed_lines.length(), 3)
  @test.assert_eq(parsed.entries[0].node, "real_node")
}

///|
test "filter_parsed isolates clock anomalies by node and time window" {
  let log =
    #|[INFO] [1797933600.000] [node_a]: start
    #|[WARN] [1797933500.000] [node_a]: ntp backward jump -100s
    #|[INFO] [1797933605.000] [node_b]: healthy tick
  let parsed = @ros2-log-timeline.parse_log(log)
  @test.assert_eq(parsed.clock_anomalies.length(), 1)

  let rep_b = @ros2-log-timeline.analyze_filtered(
    parsed,
    @ros2-log-timeline.default_options(),
    { ..@ros2-log-timeline.default_filter(), nodes: ["node_b"], },
  )
  @test.assert_eq(rep_b.clock_anomalies.length(), 0)
  @test.assert_eq(rep_b.health_score, 100)

  let rep_a = @ros2-log-timeline.analyze_filtered(
    parsed,
    @ros2-log-timeline.default_options(),
    { ..@ros2-log-timeline.default_filter(), nodes: ["node_a"], },
  )
  @test.assert_eq(rep_a.clock_anomalies.length(), 1)
}

///|
test "emoji surrogate pairs never split on truncation and SVG strips XML control chars" {
  let prefix = String::make(119, 'a')
  let msg = prefix + "🤖🤖 trailing detail"
  let log = "[ERROR] [1797933600.000123456] [robot_🤖_long_node_name_12345]: \{msg}\u{00}\u{07}\u{08}\n"
  let rep = @ros2-log-timeline.analyze_text(log)
  let md = @ros2-log-timeline.render_markdown_precise(rep)
  @test.assert_eq(md.contains("+00:00.000123456"), true)
  @test.assert_eq(md.contains("🤖…"), true)
  let svg = @ros2-log-timeline.render_svg_timeline(rep)
  @test.assert_eq(svg.contains("\u{00}"), false)
  @test.assert_eq(svg.contains("\u{07}"), false)
  @test.assert_eq(svg.contains("\u{08}"), false)
  @test.assert_eq(svg.contains("robot_🤖_long_node_n…"), true)
}

///|
test "format_offset_ns and high-precision markdown preserve full nanosecond timestamps" {
  @test.assert_eq(
    @ros2-log-timeline.format_offset_ns(1250L, 456789),
    "+00:01.250456789",
  )
  @test.assert_eq(
    @ros2-log-timeline.format_offset_ns(0L, 7),
    "+00:00.000000007",
  )
  let log =
    #|[INFO] [1797933600.000000000] [n]: t0
    #|[ERROR] [1797933601.250456789] [n]: motor stall
  let rep = @ros2-log-timeline.analyze_text(log)
  let normal_md = @ros2-log-timeline.render_markdown(rep)
  let precise_md = @ros2-log-timeline.render_markdown_precise(rep)
  @test.assert_eq(normal_md.contains("+00:01.250456789"), false)
  @test.assert_eq(precise_md.contains("+00:01.250456789"), true)
  @test.assert_eq(
    @ros2-log-timeline.format_offset_ns(0L, -5),
    "+00:00.000000000",
  )
  @test.assert_eq(
    @ros2-log-timeline.format_offset_ns(0L, 1234567),
    "+00:00.000999999",
  )
}

///|
test "fuzz-style adversarial inputs never crash and reject malformed JSON/YAML cleanly" {
  // Trailing garbage after valid JSON object must be rejected
  let bad_json =
    #|{"sec": 1797933600, "level": 40, "name": "n", "msg": "x"} trailing }
    #|{"stamp": {"sec": 1797933600} bad, "level": 40, "name": "n", "msg": "x"}
    #|{"sec": 1797933600, "level": 40, "name": "n", "msg": "lone \uD83D end"}
    #|{"sec": 1797933600, "level": 40, "name": "n", "msg": "short \u12"}
    #|{"sec": 1797933600, "level": 40, "name": "n", "msg": "unterminated
  let parsed_bad = @ros2-log-timeline.parse_log(bad_json)
  // Only line 3 (valid JSON with lone surrogate ignored) should parse; lines 1,2,4,5 rejected
  @test.assert_eq(parsed_bad.entries.length(), 1)

  // ANSI color + Emoji on same line + bare timestamp without colon + short control chars in SVG
  let tricky = "\u{1b}[31m1797933600.000 [ERROR] [bot] 🤖 ctrl\u{00}\u{07}\u{08} fault\u{1b}[0m\n" +
    "[FATAL] [1797933610.000] [bot]: emergency stop at tail\n"
  let rep = @ros2-log-timeline.analyze_with(
    @ros2-log-timeline.parse_log(tricky),
    { merge_window_ms: 0L, silence_threshold_ms: 60000L, burst_min_count: 0, },
  )
  @test.assert_eq(rep.total_entries, 2)
  @test.assert_eq(rep.faults.length(), 2)
  @test.assert_eq(rep.incidents.length(), 2)
  @test.assert_eq(rep.incidents[0].burst, true)
  let svg = @ros2-log-timeline.render_svg_timeline(rep)
  @test.assert_eq(svg.contains("\u{00}"), false)
  @test.assert_eq(svg.contains("\u{07}"), false)
  @test.assert_eq(svg.contains("🤖"), true)
  @test.assert_eq(svg.contains("text-anchor=\"end\""), true)

  // YAML CRLF + >-/|+ scalars + literal Emoji in double quotes + implicit inline stamp split
  let yaml_crlf = "stamp: 1797933600.0\r\nlevel: 40\r\nname: n1\r\nmsg: >-\r\n\tline one\r\n\r\n\r\nstamp: 1797933605.0\r\nlevel: 30\r\nname: n2\r\nmsg: \"🤖 esc\\r\\q\"\r\n"
  let yparsed = @ros2-log-timeline.parse_log(yaml_crlf)
  @test.assert_eq(yparsed.entries.length(), 2)
  @test.assert_eq(yparsed.entries[0].message, "line one")
  @test.assert_eq(yparsed.entries[1].message, "🤖 esc\r\\q")

  // Literal Emoji inside JSONL string (must not split UTF-16 surrogate pair)
  let json_emoji = "{\"sec\": 1797933600, \"level\": 40, \"name\": \"n1\", \"msg\": \"🤖 lidar drop\"}\n"
  let jparsed = @ros2-log-timeline.parse_log(json_emoji)
  @test.assert_eq(jparsed.entries.length(), 1)
  @test.assert_eq(jparsed.entries[0].message, "🤖 lidar drop")

  // Time-window filtering isolates clock anomalies outside [from, to]
  let clk =
    #|[INFO] [1797933600.000] [a]: t0
    #|[WARN] [1797933500.000] [a]: jump1
    #|[WARN] [1797940000.000] [a]: jump2
  let cparsed = @ros2-log-timeline.parse_log(clk)
  @test.assert_eq(cparsed.clock_anomalies.length(), 2)
  @test.assert_eq(
    @ros2-log-timeline.render_json(@ros2-log-timeline.analyze(cparsed)).contains(
      "forward_jump",
    ),
    true,
  )
  let filtered_clk = @ros2-log-timeline.filter_parsed(cparsed, {
    ..@ros2-log-timeline.default_filter(),
    from_offset_ms: Some(50000L),
    to_offset_ms: Some(200000L),
  })
  @test.assert_eq(filtered_clk.clock_anomalies.length(), 0)
}

///|
fn assert_report_invariants(
  parsed : @ros2-log-timeline.ParseResult,
  report : @ros2-log-timeline.Report,
) -> Unit raise {
  @test.assert_eq(
    report.debug_count +
    report.info_count +
    report.warn_count +
    report.error_count +
    report.fatal_count,
    report.total_entries,
  )
  @test.assert_eq(
    report.warn_count + report.error_count + report.fatal_count,
    report.faults.length(),
  )
  @test.assert_eq(report.health_score >= 0 && report.health_score <= 100, true)

  let mut inc_sum = 0
  for inc in report.incidents {
    inc_sum = inc_sum + inc.count
  }
  @test.assert_eq(inc_sum, report.faults.length())

  let mut node_total = 0
  for ns in report.node_stats {
    node_total = node_total + ns.total
  }
  @test.assert_eq(node_total, report.total_entries)

  let mut cat_sum = 0
  for pair in report.category_counts {
    cat_sum = cat_sum + pair.1
  }
  @test.assert_eq(cat_sum, report.faults.length())

  let mut bucket_sum = 0
  for b in report.time_buckets {
    bucket_sum = bucket_sum + b.warn + b.error + b.fatal
  }
  @test.assert_eq(bucket_sum, report.faults.length())

  // Entries strictly non-decreasing in (timestamp_ms, sub_ms_ns)
  for i in 1..<parsed.entries.length() {
    let prev = parsed.entries[i - 1]
    let curr = parsed.entries[i]
    @test.assert_eq(
      curr.timestamp_ms > prev.timestamp_ms ||
      (
        curr.timestamp_ms == prev.timestamp_ms &&
        curr.sub_ms_ns >= prev.sub_ms_ns
      ),
      true,
    )
  }

  // Self-comparison reflexivity
  let self_diff = @ros2-log-timeline.compare_reports(report, report)
  @test.assert_eq(self_diff.verdict, "STABLE")
  @test.assert_eq(self_diff.health_delta, 0)

  // SVG structural integrity
  let svg = @ros2-log-timeline.render_svg_timeline(report)
  @test.assert_eq(svg.has_prefix("<svg "), true)
  @test.assert_eq(svg.has_suffix("</svg>\n"), true)
}

///|
test "algebraic invariants hold across all presets, diff pairs, and empty logs" {
  let (reg_v1, reg_v2) = @ros2-log-timeline.sample_regression_pair()
  let corpora = [
    "",
    @ros2-log-timeline.sample_log(),
    @ros2-log-timeline.sample_ansi_nav2_log(),
    @ros2-log-timeline.sample_rosout_yaml_log(),
    @ros2-log-timeline.sample_clock_jump_log(),
    reg_v1,
    reg_v2,
  ]
  for text in corpora {
    let parsed = @ros2-log-timeline.parse_log(text)
    let report = @ros2-log-timeline.analyze(parsed)
    assert_report_invariants(parsed, report)
  }
}
