///|
/// Edge-case, boundary, escaping, and stress tests for `ros2-log-timeline`.

///|
test "CRLF line endings and blank lines parse identically to LF" {
  let lf = "[INFO] [1797933600.000] [n1]: started\n\n[ERROR] [1797933605.000] [n1]: motor stall\n  stack frame 1\n"
  let crlf = "[INFO] [1797933600.000] [n1]: started\r\n\r\n[ERROR] [1797933605.000] [n1]: motor stall\r\n  stack frame 1\r\n"
  let r1 = @ros2-log-timeline.analyze_text(lf)
  let r2 = @ros2-log-timeline.analyze_text(crlf)
  @test.assert_eq(r1.total_entries, r2.total_entries)
  @test.assert_eq(r1.continuation_lines, r2.continuation_lines)
  @test.assert_eq(r1.faults[0].message, r2.faults[0].message)
}

///|
test "merge window boundary is inclusive and splits strictly above threshold" {
  let log =
    #|[ERROR] [1797933600.000] [lidar]: lidar timeout
    #|[ERROR] [1797933610.000] [lidar]: lidar timeout
    #|[ERROR] [1797933620.001] [lidar]: lidar timeout
  let parsed = @ros2-log-timeline.parse_log(log)
  let report = @ros2-log-timeline.analyze_with(parsed, {
    merge_window_ms: 10000L,
    silence_threshold_ms: 60000L,
    burst_min_count: 2,
  })
  @test.assert_eq(report.incidents.length(), 2)
  @test.assert_eq(report.incidents[0].count, 2)
  @test.assert_eq(report.incidents[0].burst, true)
  @test.assert_eq(report.incidents[1].count, 1)
  @test.assert_eq(report.incidents[1].burst, false)
}

///|
test "silence gap boundary requires gap strictly greater than threshold" {
  let log =
    #|[INFO] [1797933600.000] [n]: boot
    #|[INFO] [1797933660.000] [n]: exact 60s
    #|[INFO] [1797933720.001] [n]: over 60s
  let report = @ros2-log-timeline.analyze_text(log)
  @test.assert_eq(report.silence_gaps.length(), 1)
  @test.assert_eq(report.silence_gaps[0].duration_ms, 60001L)
}

///|
test "interleaved faults from different nodes do not cross-merge" {
  let log =
    #|[ERROR] [1797933600.000] [cam_a]: camera frame drop
    #|[ERROR] [1797933601.000] [cam_b]: camera frame drop
    #|[ERROR] [1797933602.000] [cam_a]: camera frame drop
    #|[ERROR] [1797933603.000] [cam_b]: camera frame drop
  let report = @ros2-log-timeline.analyze_text(log)
  @test.assert_eq(report.incidents.length(), 2)
  @test.assert_eq(report.incidents[0].node, "cam_a")
  @test.assert_eq(report.incidents[0].count, 2)
  @test.assert_eq(report.incidents[1].node, "cam_b")
  @test.assert_eq(report.incidents[1].count, 2)
}

///|
test "same-timestamp entries preserve source line order" {
  let log =
    #|[WARN] [1797933600.000] [nav]: planner warning first
    #|[ERROR] [1797933600.000] [nav]: planner failed second
  let parsed = @ros2-log-timeline.parse_log(log)
  @test.assert_eq(parsed.entries[0].line_no, 1)
  @test.assert_eq(parsed.entries[1].line_no, 2)
  @test.assert_eq(parsed.entries[0].level, @ros2-log-timeline.Warn)
  @test.assert_eq(parsed.entries[1].level, @ros2-log-timeline.Error)
}

///|
test "healthy info-only log has zero faults, zero chains, and clean markdown" {
  let log =
    #|[DEBUG] [1797933600.000] [node_a]: tick 1
    #|[INFO] [1797933605.000] [node_a]: system healthy
  let report = @ros2-log-timeline.analyze_text(log)
  @test.assert_eq(report.debug_count, 1)
  @test.assert_eq(report.info_count, 1)
  @test.assert_eq(report.faults.length(), 0)
  @test.assert_eq(report.incidents.length(), 0)
  @test.assert_eq(report.fault_chains.length(), 0)
  let md = @ros2-log-timeline.render_markdown(report)
  @test.assert_eq(md.contains("无故障条目，日志健康。"), true)
  @test.assert_eq(md.contains("关联故障链诊断"), false)
}

///|
test "markdown table escapes pipes and multiline stack traces" {
  let log =
    #|[ERROR] [1797933600.000] [node|pipe]: value a|b failed
    #|  detail line 2
  let report = @ros2-log-timeline.analyze_text(log)
  let md = @ros2-log-timeline.render_markdown(report)
  @test.assert_eq(md.contains("node\\|pipe"), true)
  @test.assert_eq(md.contains("value a\\|b failed<br>  detail line 2"), true)
}

///|
test "json escapes control characters, backslashes, tabs, and quotes" {
  let log = "[ERROR] [1797933600.000] [n1]: path C:\\ros\\log\t\"err\"\n"
  let report = @ros2-log-timeline.analyze_text(log)
  let json = @ros2-log-timeline.render_json(report)
  @test.assert_eq(json.contains("C:\\\\ros\\\\log\\t\\\"err\\\""), true)
}

///|
test "long message is truncated in markdown table but preserved in json" {
  let long_msg = "lidar packet error " + String::make(180, 'x')
  let log = "[ERROR] [1797933600.000] [lidar]: \{long_msg}\n"
  let report = @ros2-log-timeline.analyze_text(log)
  let md = @ros2-log-timeline.render_markdown(report)
  let json = @ros2-log-timeline.render_json(report)
  @test.assert_eq(md.contains("…"), true)
  @test.assert_eq(json.contains(long_msg), true)
}

///|
test "all category labels, ids, and parse_category round-trip" {
  let cats : Array[@ros2-log-timeline.Category] = [
    @ros2-log-timeline.EmergencyStop,
    @ros2-log-timeline.Lidar,
    @ros2-log-timeline.Camera,
    @ros2-log-timeline.LocalizationTf,
    @ros2-log-timeline.Navigation,
    @ros2-log-timeline.Actuator,
    @ros2-log-timeline.BatteryPower,
    @ros2-log-timeline.Communication,
    @ros2-log-timeline.Sensor,
    @ros2-log-timeline.Lifecycle,
    @ros2-log-timeline.Unknown,
  ]
  for cat in cats {
    @test.assert_eq(@ros2-log-timeline.parse_category(cat.id()), Some(cat))
    @test.assert_eq(cat.label().contains(cat.id()), true)
  }
}

///|
test "negative offset and large hour offset formatting" {
  @test.assert_eq(@ros2-log-timeline.format_offset_ms(-1500L), "-00:01.500")
  @test.assert_eq(@ros2-log-timeline.format_offset_ms(3661005L), "+1:01:01.005")
  @test.assert_eq(@ros2-log-timeline.format_duration_s(-250L), "-0.3s")
}

///|
test "parse_rules_text ignores malformed entries and handles custom override order" {
  let text =
    #|# header comment
    #|no_colon_line
    #|lidar:
    #|unknown_cat: foo
    #|sensor: custom_lidar_tag
    #|lidar: custom_lidar_tag
  let rules = @ros2-log-timeline.parse_rules_text(text)
  @test.assert_eq(rules.length(), 2)
  // First matching custom rule wins.
  @test.assert_eq(
    @ros2-log-timeline.classify_with_rules("custom_lidar_tag spike", rules),
    @ros2-log-timeline.Sensor,
  )
}

///|
test "fault chain covers perception -> localization -> navigation three-hop" {
  let log =
    #|[ERROR] [1797933600.000] [cam_node]: camera frame drop
    #|[WARN] [1797933605.000] [slam]: tf2 extrapolation error
    #|[ERROR] [1797933610.000] [nav2]: navigation planner failed to find path
  let report = @ros2-log-timeline.analyze_text(log)
  @test.assert_eq(report.fault_chains.length(), 1)
  @test.assert_eq(report.fault_chains[0].pattern, "perception_to_localization")
  @test.assert_eq(report.fault_chains[0].involved_nodes.length(), 3)
  @test.assert_eq(
    report.fault_chains[0].summary.contains("导航规划受阻"),
    true,
  )
}

///|
test "synthetic 1000-line multi-node stress test completes accurately" {
  let sb = StringBuilder()
  let base = 1797933600L
  for i in 0..<1000 {
    let ts = base + i.to_int64()
    if i % 50 == 0 {
      sb.write_string("[ERROR] [\{ts}.000] [lidar_driver]: lidar timeout\n")
    } else if i % 25 == 0 {
      sb.write_string("[WARN] [\{ts}.000] [slam_toolbox]: tf extrapolation\n")
    } else {
      sb.write_string("[INFO] [\{ts}.000] [chassis_driver]: heartbeat ok\n")
    }
  }
  let report = @ros2-log-timeline.analyze_text(sb.to_string())
  @test.assert_eq(report.total_entries, 1000)
  @test.assert_eq(report.error_count, 20)
  @test.assert_eq(report.warn_count, 20)
  @test.assert_eq(report.info_count, 960)
  @test.assert_eq(report.duration_ms, 999000L)
  @test.assert_eq(report.time_buckets.length(), 17)
}

///|
test "parse rejects malformed ISO timestamps, timezones, and missing level" {
  let bad =
    #|[INFO] [2026-12-20X10:00:00] [n]: bad date-time sep
    #|[INFO] [2026-12-20 10-00-00] [n]: bad time colon
    #|[INFO] [2026-12-20T10:00:00UTC] [n]: bad tz prefix
    #|[INFO] [2026-12-20T10:00:00+080] [n]: bad tz length
    #|[1797933600.000] missing_level_bracket
    #|[DEBUG] [2026-12-20T10:00:00.5Z] [n]: half second
    #|[INFO] [2026-12-20T10:00:00.05Z] [n]: fifty ms
  let parsed = @ros2-log-timeline.parse_log(bad)
  @test.assert_eq(parsed.unparsed_lines.length(), 5)
  @test.assert_eq(parsed.entries.length(), 2)
  @test.assert_eq(parsed.entries[0].level.name(), "INFO")
  @test.assert_eq(parsed.entries[1].level.name(), "DEBUG")
  @test.assert_eq(
    parsed.entries[1].timestamp_ms - parsed.entries[0].timestamp_ms,
    450L,
  )
}

///|
test "multi-log equal timestamp tie-breaking, empty filter, and multi silence JSON" {
  let a = "[INFO] [1797933600.000] [a]: first\n"
  let b = "[WARN] [1797933600.000] [b]: second\n"
  let merged = @ros2-log-timeline.parse_logs([a, b])
  @test.assert_eq(merged.entries.length(), 2)

  let empty = @ros2-log-timeline.parse_log("")
  let filtered = @ros2-log-timeline.filter_parsed(
    empty,
    @ros2-log-timeline.default_filter(),
  )
  @test.assert_eq(filtered.entries.length(), 0)

  @test.assert_eq(@ros2-log-timeline.format_offset_ms(50L), "+00:00.050")

  let gaps_log = "[INFO] [1797933600.000] [n]: t0\n" +
    "[ERROR] [1797933670.000] [n]: msg\r\u{07}err\n" +
    "[INFO] [1797933750.000] [n]: t2\n"
  let rep = @ros2-log-timeline.analyze_text(gaps_log)
  @test.assert_eq(rep.silence_gaps.length(), 2)
  let json = @ros2-log-timeline.render_json(rep)
  @test.assert_eq(json.contains("\\r\\u0007err"), true)
  @test.assert_eq(json.contains("\"duration_ms\": 70000"), true)
  @test.assert_eq(json.contains("\"duration_ms\": 80000"), true)
}
