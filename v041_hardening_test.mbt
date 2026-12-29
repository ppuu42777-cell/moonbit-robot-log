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
}
