///|
/// Blackbox tests: only the public API of the package is used.

///|
test "parse rcl default line" {
  let entry = @ros2-log-timeline.parse_line(
    "[INFO] [1797933600.123456789] [lidar_driver]: lidar started", 7,
  )
  guard entry is Some(e) else { fail("expected a parsed entry") }
  @test.assert_eq(e.line_no, 7)
  @test.assert_eq(e.timestamp_ms, 1797933600123L)
  @test.assert_eq(e.level, @ros2-log-timeline.Info)
  @test.assert_eq(e.node, "lidar_driver")
  @test.assert_eq(e.message, "lidar started")
  @test.assert_eq(e.category, @ros2-log-timeline.Lidar)
}

///|
test "parse ros2 launch prefix line" {
  let entry = @ros2-log-timeline.parse_line(
    "[talker-1] [WARN] [1797933601.500] [talker]: hello world", 1,
  )
  guard entry is Some(e) else { fail("expected a parsed entry") }
  @test.assert_eq(e.level, @ros2-log-timeline.Warn)
  @test.assert_eq(e.node, "talker")
  @test.assert_eq(e.timestamp_ms, 1797933601500L)
}

///|
test "parse ISO timestamp line as UTC" {
  // 2026-12-22 10:00:00.250 UTC == 1797933600250 ms
  let entry = @ros2-log-timeline.parse_line(
    "[2026-12-22 10:00:00.250] [ERROR] [camera_driver]: camera frame drop", 1,
  )
  guard entry is Some(e) else { fail("expected a parsed entry") }
  @test.assert_eq(e.timestamp_ms, 1797933600250L)
  @test.assert_eq(e.category, @ros2-log-timeline.Camera)
}

///|
test "WARNING alias and missing colon are accepted" {
  let entry = @ros2-log-timeline.parse_line(
    "[WARNING] [1797933602] [battery_monitor] battery voltage low", 1,
  )
  guard entry is Some(e) else { fail("expected a parsed entry") }
  @test.assert_eq(e.level, @ros2-log-timeline.Warn)
  @test.assert_eq(e.category, @ros2-log-timeline.BatteryPower)
}

///|
test "non-header lines do not parse" {
  @test.assert_eq(
    @ros2-log-timeline.parse_line("just some text", 1) is None,
    true,
  )
  @test.assert_eq(@ros2-log-timeline.parse_line("", 1) is None, true)
  @test.assert_eq(
    @ros2-log-timeline.parse_line("[INFO] not-a-time [node]: msg", 1) is None,
    true,
  )
}

///|
test "classification prefers device over generic communication" {
  @test.assert_eq(
    @ros2-log-timeline.classify("lidar packet timeout"),
    @ros2-log-timeline.Lidar,
  )
  @test.assert_eq(
    @ros2-log-timeline.classify("udp socket timeout"),
    @ros2-log-timeline.Communication,
  )
  @test.assert_eq(
    @ros2-log-timeline.classify("emergency stop triggered"),
    @ros2-log-timeline.EmergencyStop,
  )
  @test.assert_eq(
    @ros2-log-timeline.classify("激光雷达数据超时"),
    @ros2-log-timeline.Lidar,
  )
  @test.assert_eq(
    @ros2-log-timeline.classify("something entirely different"),
    @ros2-log-timeline.Unknown,
  )
}

///|
test "continuation lines attach to previous entry" {
  let parsed = @ros2-log-timeline.parse_log(
    (
      #|boot banner
      #|[ERROR] [1797933600.000] [camera_driver]: camera failed
      #|  at grab_frame (camera.cpp:212)
      #|[INFO] [1797933601.000] [camera_driver]: camera resumed
    ),
  )
  @test.assert_eq(parsed.entries.length(), 2)
  @test.assert_eq(parsed.unparsed_lines.length(), 1)
  @test.assert_eq(parsed.continuation_lines, 1)
  @test.assert_eq(parsed.entries[0].message.contains("grab_frame"), true)
}

///|
test "entries are sorted by timestamp" {
  let parsed = @ros2-log-timeline.parse_log(
    (
      #|[INFO] [1797933610.000] [b_node]: later
      #|[INFO] [1797933600.000] [a_node]: earlier
    ),
  )
  @test.assert_eq(parsed.entries[0].node, "a_node")
  @test.assert_eq(parsed.entries[1].node, "b_node")
}

///|
test "incident merging, burst flag and recovery" {
  let report = @ros2-log-timeline.analyze_text(
    (
      #|[INFO] [1797933600.000] [lidar_driver]: lidar started
      #|[WARN] [1797933601.000] [lidar_driver]: lidar timeout
      #|[WARN] [1797933603.000] [lidar_driver]: lidar timeout
      #|[ERROR] [1797933605.000] [lidar_driver]: lidar disconnected
      #|[INFO] [1797933610.000] [lidar_driver]: lidar recovered
      #|[ERROR] [1797933700.000] [lidar_driver]: lidar disconnected again
    ),
  )
  @test.assert_eq(report.faults.length(), 4)
  @test.assert_eq(report.incidents.length(), 2)
  let first = report.incidents[0]
  @test.assert_eq(first.count, 3)
  @test.assert_eq(first.burst, true)
  @test.assert_eq(first.max_level, @ros2-log-timeline.Error)
  @test.assert_eq(first.recovered, true)
  @test.assert_eq(first.recovery_ms, Some(5000L))
  @test.assert_eq(report.incidents[1].recovered, false)
  // 90 s between recovery and the second incident is a silence gap.
  @test.assert_eq(report.silence_gaps.length(), 1)
  @test.assert_eq(report.silence_gaps[0].duration_ms, 90000L)
}

///|
test "empty log produces an empty report" {
  let report = @ros2-log-timeline.analyze_text("")
  @test.assert_eq(report.total_entries, 0)
  @test.assert_eq(report.faults.length(), 0)
  @test.assert_eq(report.incidents.length(), 0)
  let md = @ros2-log-timeline.render_markdown(report)
  @test.assert_eq(md.contains("无故障条目"), true)
}

///|
test "sample log aggregates" {
  let report = @ros2-log-timeline.analyze_text(@ros2-log-timeline.sample_log())
  @test.assert_eq(report.total_entries, 21)
  @test.assert_eq(report.unparsed_count, 1)
  @test.assert_eq(report.continuation_lines, 2)
  @test.assert_eq(report.warn_count, 5)
  @test.assert_eq(report.error_count, 5)
  @test.assert_eq(report.fatal_count, 1)
  @test.assert_eq(report.faults.length(), 11)
  @test.assert_eq(report.incidents.length(), 6)
  @test.assert_eq(report.silence_gaps.length(), 1)
  @test.assert_eq(report.silence_gaps[0].duration_ms, 93000L)
  // Lidar is the top fault category in the sample.
  @test.assert_eq(report.category_counts[0].0, @ros2-log-timeline.Lidar)
  @test.assert_eq(report.category_counts[0].1, 4)
}

///|
test "markdown and json rendering" {
  let report = @ros2-log-timeline.analyze_text(@ros2-log-timeline.sample_log())
  let md = @ros2-log-timeline.render_markdown(report)
  @test.assert_eq(md.contains("故障时间线"), true)
  @test.assert_eq(md.contains("lidar_driver"), true)
  @test.assert_eq(md.contains("+00:12.300"), true)
  let json = @ros2-log-timeline.render_json(report)
  @test.assert_eq(json.contains("\"total_entries\": 21"), true)
  @test.assert_eq(json.contains("\"category\": \"lidar\""), true)
  @test.assert_eq(json.contains("\"burst\": true"), true)
}

///|
test "json escaping of quotes and newlines" {
  let report = @ros2-log-timeline.analyze_text(
    "[ERROR] [1797933600.000] [node_a]: said \"stop\" now\n",
  )
  let json = @ros2-log-timeline.render_json(report)
  @test.assert_eq(json.contains("said \\\"stop\\\" now"), true)
}

///|
test "offset formatting" {
  @test.assert_eq(@ros2-log-timeline.format_offset_ms(0L), "+00:00.000")
  @test.assert_eq(@ros2-log-timeline.format_offset_ms(83450L), "+01:23.450")
  @test.assert_eq(@ros2-log-timeline.format_offset_ms(3723000L), "+1:02:03.000")
  @test.assert_eq(@ros2-log-timeline.format_duration_s(93000L), "93.0s")
}

///|
test "parse ISO timestamp with timezone offset normalizes to UTC" {
  // Both represent the exact same instant (1797933600250 ms)
  let log =
    #|[2026-12-22T18:00:01.000+08:00] [ERROR] [lidar_driver]: lidar timeout
    #|[2026-12-22T10:00:00.250Z] [INFO] [lidar_driver]: lidar started
    #|[2026-12-22T05:00:02.500-05:00] [INFO] [lidar_driver]: lidar recovered
  let report = @ros2-log-timeline.analyze_text(log)
  @test.assert_eq(report.total_entries, 3)
  @test.assert_eq(report.duration_ms, 2250L)
  @test.assert_eq(report.incidents.length(), 1)
  @test.assert_eq(report.incidents[0].recovered, true)
  @test.assert_eq(report.incidents[0].recovery_ms, Some(1500L))
}

///|
test "parse_logs merges multiple node logs chronologically without leaking continuations" {
  let lidar_log =
    #|[INFO] [1797933600.000] [lidar_driver]: lidar started
    #|[ERROR] [1797933610.000] [lidar_driver]: lidar packet timeout
  let chassis_log =
    #|=== chassis log banner ===
    #|[INFO] [1797933605.000] [chassis_driver]: chassis ready
    #|[FATAL] [1797933615.000] [chassis_driver]: emergency stop triggered
  let parsed = @ros2-log-timeline.parse_logs([lidar_log, chassis_log])
  @test.assert_eq(parsed.entries.length(), 4)
  @test.assert_eq(parsed.unparsed_lines.length(), 1)
  @test.assert_eq(parsed.continuation_lines, 0)
  @test.assert_eq(parsed.entries[0].node, "lidar_driver")
  @test.assert_eq(parsed.entries[1].node, "chassis_driver")
  @test.assert_eq(parsed.entries[2].node, "lidar_driver")
  @test.assert_eq(parsed.entries[3].node, "chassis_driver")
}

///|
test "parse_category supports canonical ids and aliases" {
  @test.assert_eq(
    @ros2-log-timeline.parse_category("lidar"),
    Some(@ros2-log-timeline.Lidar),
  )
  @test.assert_eq(
    @ros2-log-timeline.parse_category("ESTOP"),
    Some(@ros2-log-timeline.EmergencyStop),
  )
  @test.assert_eq(
    @ros2-log-timeline.parse_category("tf"),
    Some(@ros2-log-timeline.LocalizationTf),
  )
  @test.assert_eq(@ros2-log-timeline.parse_category("not_a_cat") is None, true)
}

///|
test "custom rules classify vendor hardware and override built-ins" {
  let cfg =
    #|# Robot-specific device rules
    #|lidar: mid360, livox
    #|camera: hikrobot, mv_usb
    #|invalid_cat: ignored_kw
    #|actuator: bldc_esc
  let rules = @ros2-log-timeline.parse_rules_text(cfg)
  @test.assert_eq(rules.length(), 3)
  @test.assert_eq(
    @ros2-log-timeline.classify_with_rules("mid360 udp timeout", rules),
    @ros2-log-timeline.Lidar,
  )
  @test.assert_eq(
    @ros2-log-timeline.classify_with_rules("hikrobot grab failed", rules),
    @ros2-log-timeline.Camera,
  )
  @test.assert_eq(
    @ros2-log-timeline.classify_with_rules("bldc_esc thermal limit", rules),
    @ros2-log-timeline.Actuator,
  )
  let log = "[ERROR] [1797933600.000] [front_cam]: hikrobot usb reset\n"
  let parsed = @ros2-log-timeline.parse_log_with_rules(log, rules)
  @test.assert_eq(parsed.entries[0].category, @ros2-log-timeline.Camera)
}

///|
test "filter_parsed narrows by node, level, category, and time window" {
  let parsed = @ros2-log-timeline.parse_log(@ros2-log-timeline.sample_log())
  let by_node = @ros2-log-timeline.filter_parsed(parsed, {
    ..@ros2-log-timeline.default_filter(),
    nodes: ["lidar_driver"],
    min_level: Some(@ros2-log-timeline.Error),
  })
  @test.assert_eq(by_node.entries.length(), 2)
  @test.assert_eq(by_node.entries[0].node, "lidar_driver")
  let by_window = @ros2-log-timeline.filter_parsed(parsed, {
    ..@ros2-log-timeline.default_filter(),
    from_offset_ms: Some(60000L),
    to_offset_ms: Some(80000L),
  })
  // battery warn (+60s), 2x chassis overcurrent (+75.2s, +76.2s), estop (+77s)
  @test.assert_eq(by_window.entries.length(), 4)
  let by_cat = @ros2-log-timeline.analyze_filtered(
    parsed,
    @ros2-log-timeline.default_options(),
    {
      ..@ros2-log-timeline.default_filter(),
      categories: [@ros2-log-timeline.EmergencyStop],
    },
  )
  @test.assert_eq(by_cat.fatal_count, 1)
  @test.assert_eq(by_cat.total_entries, 1)
}

///|
test "time buckets aggregate fault rates across log duration" {
  let report = @ros2-log-timeline.analyze_text(@ros2-log-timeline.sample_log())
  // Sample spans 171s -> 3 one-minute buckets: [0..60s), [60..120s), [120..180s)
  @test.assert_eq(report.time_buckets.length(), 3)
  @test.assert_eq(report.time_buckets[0].warn, 4)
  @test.assert_eq(report.time_buckets[0].error, 3)
  @test.assert_eq(report.time_buckets[1].warn, 1)
  @test.assert_eq(report.time_buckets[1].error, 2)
  @test.assert_eq(report.time_buckets[1].fatal, 1)
  @test.assert_eq(report.time_buckets[2].fatal, 0)
}

///|
test "detect_fault_chains finds multi-subsystem robot failure chains in sample" {
  let report = @ros2-log-timeline.analyze_text(@ros2-log-timeline.sample_log())
  let patterns = report.fault_chains.map(c => c.pattern)
  @test.assert_eq(patterns.contains("perception_to_localization"), true)
  @test.assert_eq(patterns.contains("power_to_actuator"), true)
  @test.assert_eq(patterns.contains("subsystem_to_estop"), true)
  @test.assert_eq(patterns.contains("fault_before_silence"), true)
}

///|
test "markdown and json include fault chains, time buckets, and dynamic thresholds" {
  let parsed = @ros2-log-timeline.parse_log(@ros2-log-timeline.sample_log())
  let report = @ros2-log-timeline.analyze_with(parsed, {
    merge_window_ms: 15000L,
    silence_threshold_ms: 45000L,
    burst_min_count: 3,
  })
  let md = @ros2-log-timeline.render_markdown(report)
  @test.assert_eq(md.contains("关联故障链诊断"), true)
  @test.assert_eq(md.contains("故障率时间趋势"), true)
  @test.assert_eq(md.contains("15.0s 内合并"), true)
  @test.assert_eq(md.contains(">45.0s 无输出"), true)
  let json = @ros2-log-timeline.render_json(report)
  @test.assert_eq(json.contains("\"time_buckets\":"), true)
  @test.assert_eq(json.contains("\"fault_chains\":"), true)
  @test.assert_eq(json.contains("\"perception_to_localization\""), true)
  let summary = @ros2-log-timeline.render_summary(report)
  @test.assert_eq(summary.contains("WARN=5 ERROR=5 FATAL=1"), true)
  @test.assert_eq(summary.contains("Suspected fault chains:"), true)
}
