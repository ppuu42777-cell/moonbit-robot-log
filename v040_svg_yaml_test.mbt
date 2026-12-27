///|
/// Blackbox tests for pure-MoonBit SVG swimlane timeline rendering (`svg.mbt`),
/// `ros2 topic echo /rosout` YAML stream parsing (`yaml_rosout.mbt`), and built-in presets.

///|
test "render_svg_timeline renders swimlanes, silence gap, recovery, and causal arrows" {
  let rep = @ros2-log-timeline.analyze_text(@ros2-log-timeline.sample_log())
  let svg = @ros2-log-timeline.render_svg_timeline(rep)
  @test.assert_eq(svg.has_prefix("<svg "), true)
  @test.assert_eq(svg.has_suffix("</svg>\n"), true)
  @test.assert_eq(svg.contains("ROS 2 Multi-Node Fault Timeline"), true)
  @test.assert_eq(svg.contains("SILENCE 93.0s"), true)
  @test.assert_eq(svg.contains("marker-end=\"url(#rlt-arrow)\""), true)
  @test.assert_eq(svg.contains("lidar_driver"), true)
  @test.assert_eq(svg.contains("fill=\"#22c55e\""), true)
  @test.assert_eq(svg.contains("Health \{rep.health_score}/100"), true)
}

///|
test "render_svg_timeline handles empty log, dropouts, long names, and XML escaping" {
  let empty_svg = @ros2-log-timeline.render_svg_timeline(
    @ros2-log-timeline.analyze_text(""),
  )
  @test.assert_eq(
    empty_svg.contains("No ROS 2 log entries to visualize."),
    true,
  )

  let special_log =
    #|[INFO] [1797933600.000] [very_long_robot_sensor_node_alpha]: sensor started
    #|[ERROR] [1797933605.000] [node<a&b>"']: error <x & "y" 'z'>
    #|[INFO] [1797937300.000] [very_long_robot_sensor_node_alpha]: sensor ok after 1h
  let rep = @ros2-log-timeline.analyze_text(special_log)
  let svg = @ros2-log-timeline.render_svg_timeline(rep)
  @test.assert_eq(svg.contains("&lt;a&amp;b&gt;&quot;&#39;"), true)
  @test.assert_eq(svg.contains("Node Dropout:"), true)
  @test.assert_eq(svg.contains("+1:"), true)
  @test.assert_eq(svg.contains("…"), true)
}

///|
test "parse_log auto-detects ros2 topic echo /rosout YAML streams" {
  let rep = @ros2-log-timeline.analyze_text(
    @ros2-log-timeline.sample_rosout_yaml_log(),
  )
  @test.assert_eq(rep.total_entries, 9)
  @test.assert_eq(rep.continuation_lines, 1)
  @test.assert_eq(rep.fatal_count, 1)
  @test.assert_eq(rep.fault_chains.length() >= 2, true)
  @test.assert_eq(rep.faults[0].category, @ros2-log-timeline.Lidar)
}

///|
test "parse_rosout_yaml_stream handles quotes, inline stamp, clock jumps, and bad docs" {
  let yaml =
    #|# ros2 topic echo /rosout capture
    #|stamp:
    #|  sec: 10
    #|  nanosec: 500000000
    #|level: "INFO"
    #|name: "boot_node"
    #|msg: "rtc boot\nline \"2\"\t\\ok"
    #|---
    #|stamp: '2026-12-22T18:00:00.250+08:00'
    #|level: 40
    #|name: 'lidar_node'
    #|msg: 'can''t read lidar packet'
    #|---
    #|stamp:
    #|  sec: 1797933500
    #|  nanosec: 0
    #|level: 30
    #|name: ntp_node
    #|msg: |
    #|  clock stepped backward
    #|  drift detected
    #|stamp:
    #|  sec: 1797933610
    #|  nanosec: 999999999999
    #|level: 20
    #|name: bad_ns
    #|msg: invalid nanosec
    #|---
  let parsed = @ros2-log-timeline.parse_rosout_yaml_stream(yaml)
  @test.assert_eq(parsed.entries.length(), 3)
  @test.assert_eq(parsed.unparsed_lines.length(), 1)
  @test.assert_eq(parsed.clock_anomalies.length(), 2)
  @test.assert_eq(parsed.clock_anomalies[0].kind, "forward_jump")
  @test.assert_eq(parsed.clock_anomalies[1].kind, "backward_jump")
  @test.assert_eq(parsed.entries[0].message.contains("line \"2\"\t\\ok"), true)
  @test.assert_eq(parsed.entries[2].message, "can't read lidar packet")
  @test.assert_eq(parsed.entries[2].category, @ros2-log-timeline.Lidar)
}

///|
test "built-in presets for ANSI Nav2, clock jump, and regression pair are valid" {
  let nav_rep = @ros2-log-timeline.analyze_text(
    @ros2-log-timeline.sample_ansi_nav2_log(),
  )
  @test.assert_eq(nav_rep.total_entries, 12)
  @test.assert_eq(nav_rep.node_dropouts.length() >= 1, true)
  let nav_svg = @ros2-log-timeline.render_svg_timeline(nav_rep)
  @test.assert_eq(nav_svg.contains("Node Dropout:"), true)

  let clk_rep = @ros2-log-timeline.analyze_text(
    @ros2-log-timeline.sample_clock_jump_log(),
  )
  @test.assert_eq(clk_rep.clock_anomalies.length(), 2)
  @test.assert_eq(clk_rep.time_buckets.length() <= 60, true)

  let (b_txt, c_txt) = @ros2-log-timeline.sample_regression_pair()
  let diff = @ros2-log-timeline.compare_reports(
    @ros2-log-timeline.analyze_text(b_txt),
    @ros2-log-timeline.analyze_text(c_txt),
  )
  @test.assert_eq(diff.verdict, "REGRESSION")
}
