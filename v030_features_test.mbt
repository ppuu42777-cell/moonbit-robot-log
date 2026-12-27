///|
/// Tests for v0.3.0 real-world ROS 2 format support, safety guards,
/// per-node dropouts, clock anomalies, CSV export, and 10k-line throughput.

///|
test "ANSI colored ros2 launch logs parse cleanly without dropping lines" {
  let log = "\u{1b}[32m[INFO] [1797933600.000] [nav2_bt]: nav2 started\u{1b}[0m\n" +
    "[lidar_node-1] \u{1b}[1;33m[WARN] [1797933605.123456789] [lidar_node]: lidar timeout\u{1b}[0m\n" +
    "\u{1b}[31m[ERROR] [1797933608.000] [chassis]: motor stall\u{1b}[0m\n"
  let parsed = @ros2-log-timeline.parse_log(log)
  @test.assert_eq(parsed.entries.length(), 3)
  @test.assert_eq(parsed.unparsed_lines.length(), 0)
  @test.assert_eq(parsed.entries[1].sub_ms_ns, 456789)
  @test.assert_eq(parsed.entries[1].category, @ros2-log-timeline.Lidar)
  @test.assert_eq(parsed.entries[2].category, @ros2-log-timeline.Actuator)
  @test.assert_eq(
    @ros2-log-timeline.strip_ansi("\u{1b}[31mERR\u{1b}[0m"),
    "ERR",
  )
}

///|
test "sub-millisecond nanoseconds break ties accurately during sorting" {
  let log =
    #|[ERROR] [1797933600.123900000] [n]: later_ns
    #|[WARN] [1797933600.123050000] [n]: earlier_ns
  let parsed = @ros2-log-timeline.parse_log(log)
  @test.assert_eq(parsed.entries.length(), 2)
  @test.assert_eq(parsed.entries[0].message, "earlier_ns")
  @test.assert_eq(parsed.entries[0].sub_ms_ns, 50000)
  @test.assert_eq(parsed.entries[1].message, "later_ns")
  @test.assert_eq(parsed.entries[1].sub_ms_ns, 900000)
}

///|
test "rosout JSONL supports numeric rcl levels, sec/nanosec, escapes, and CJK" {
  let jsonl =
    #|{"sec": 1797933600, "nanosec": 123456789, "level": 20, "name": "lidar_node", "msg": "激光雷达启动"}
    #|{"stamp": 1797933605.5, "level": 40, "name": "lidar_node", "msg": "lidar \"udp\"\tpacket timeout", "extra": [1, {"k": "v"}]}
    #|{"timestamp": "2026-12-22T18:00:10.250+08:00", "severity": "FATAL", "node": "safety_ctl", "message": "emergency stop\nlatched \u0021"}
    #|{"sec": 1797933612, "nanosec": 0, "level": 10, "name": "dbg", "msg": "trace"}
    #|{"sec": 1797933613, "nanosec": 0, "level": 30, "name": "imu", "msg": "imu drift"}
    #|{"sec": 1797933614, "nanosec": 0, "level": 50, "name": "safety_ctl", "msg": "e-stop"}
  let parsed = @ros2-log-timeline.parse_log(jsonl)
  @test.assert_eq(parsed.entries.length(), 6)
  @test.assert_eq(parsed.entries[0].sub_ms_ns, 456789)
  @test.assert_eq(parsed.entries[0].category, @ros2-log-timeline.Lidar)
  @test.assert_eq(parsed.entries[1].level, @ros2-log-timeline.Error)
  @test.assert_eq(parsed.entries[1].message.contains("\"udp\"\t"), true)
  @test.assert_eq(parsed.entries[2].level, @ros2-log-timeline.Fatal)
  @test.assert_eq(parsed.entries[2].message.contains("\nlatched !"), true)
  // Malformed JSON lines do not crash and fall back safely
  @test.assert_eq(@ros2-log-timeline.parse_line("{bad json}", 1) is None, true)
  @test.assert_eq(
    @ros2-log-timeline.parse_line(
      "{\"sec\": 1, \"level\": 99, \"name\": \"n\", \"msg\": \"x\"}", 1,
    )
    is None,
    true,
  )
}

///|
test "unbracketed launch.log epoch, Python comma ISO, and traceback reclassification" {
  let log =
    #|1797933600.1234567 [INFO] [launch]: launching robot stack
    #|2026-12-22 10:00:05,250 [ERROR] [nav_py]: unhandled exception in callback
    #|  Traceback (most recent call last):
    #|    tf2.ExtrapolationException: lookup transform failed
  let parsed = @ros2-log-timeline.parse_log(log)
  @test.assert_eq(parsed.entries.length(), 2)
  @test.assert_eq(parsed.entries[0].node, "launch")
  @test.assert_eq(parsed.entries[0].sub_ms_ns, 456700)
  @test.assert_eq(parsed.entries[1].node, "nav_py")
  @test.assert_eq(parsed.entries[1].category, @ros2-log-timeline.LocalizationTf)
  @test.assert_eq(parsed.continuation_lines, 2)
}

///|
test "1970-to-2026 clock jump triggers anomaly and bounded adaptive buckets without OOM" {
  let log =
    #|[INFO] [10.000] [boot_ctl]: RTC boot before NTP sync
    #|[WARN] [1797933600.000] [dds_bridge]: cyclonedds connection timeout
    #|[ERROR] [1797933610.000] [nav2_planner]: nav2 costmap failed
    #|[INFO] [1797933500.000] [clock_sync]: ntp stepped clock backwards
  let report = @ros2-log-timeline.analyze_text(log)
  @test.assert_eq(report.clock_anomalies.length(), 2)
  @test.assert_eq(report.clock_anomalies[0].kind, "forward_jump")
  @test.assert_eq(report.clock_anomalies[1].kind, "backward_jump")
  // Adaptive buckets MUST stay safely bounded <= 60 (never millions of buckets!)
  @test.assert_eq(report.time_buckets.length() <= 60, true)
  @test.assert_eq(report.bucket_size_ms > 86400000L, true)
  // Also verifies comm_to_subsystem chain + remediation hint
  let patterns = report.fault_chains.map(c => c.pattern)
  @test.assert_eq(patterns.contains("comm_to_subsystem"), true)
  @test.assert_eq(!report.fault_chains[0].remediation.is_empty(), true)
}

///|
test "per-node silent dropout detection catches dead node while peers stay active" {
  let log =
    #|[INFO] [1797933600.000] [lidar_driver]: lidar started
    #|[ERROR] [1797933605.000] [lidar_driver]: lidar packet timeout
    #|[INFO] [1797933630.000] [chassis_driver]: heartbeat ok
    #|[INFO] [1797933660.000] [chassis_driver]: heartbeat ok
    #|[INFO] [1797933700.000] [chassis_driver]: heartbeat ok
  let report = @ros2-log-timeline.analyze_text(log)
  // No global silence gap (chassis kept logging every 30-40s),
  // yet lidar_driver went completely silent for 95s!
  @test.assert_eq(report.silence_gaps.length(), 0)
  @test.assert_eq(report.node_dropouts.length(), 1)
  @test.assert_eq(report.node_dropouts[0].node, "lidar_driver")
  @test.assert_eq(report.node_dropouts[0].silent_for_ms, 95000L)
  @test.assert_eq(report.node_dropouts[0].last_level, @ros2-log-timeline.Error)
  let md = @ros2-log-timeline.render_markdown(report)
  @test.assert_eq(md.contains("节点静默失联"), true)
  let json = @ros2-log-timeline.render_json(report)
  @test.assert_eq(json.contains("\"node_dropouts\""), true)
  let summary = @ros2-log-timeline.render_summary(report)
  @test.assert_eq(summary.contains("Silent node dropouts:"), true)
}

///|
test "render_csv produces RFC-4180 escaped rows and health score respects bounds" {
  let log =
    #|[ERROR] [1797933600.123456] [cam,1]: frame "drop", retry
    #|  line 2
  let report = @ros2-log-timeline.analyze_text(log)
  @test.assert_eq(report.health_score >= 0 && report.health_score <= 100, true)
  @test.assert_eq(report.health_score < 100, true)
  let csv = @ros2-log-timeline.render_csv(report)
  @test.assert_eq(
    csv.has_prefix(
      "line_no,timestamp_ms,sub_ms_ns,offset,level,node,category,message\n",
    ),
    true,
  )
  @test.assert_eq(csv.contains("\"cam,1\""), true)
  @test.assert_eq(csv.contains("\"frame \"\"drop\"\", retry\n  line 2\""), true)
  // Healthy log gets 100/100
  let healthy = @ros2-log-timeline.analyze_text(
    "[INFO] [1797933600.000] [n]: system ready\n",
  )
  @test.assert_eq(healthy.health_score, 100)
}

///|
test "10000-line multi-node stress test exercises O(N) indexing accurately" {
  let sb = StringBuilder()
  let base = 1797933600L
  for i in 0..<10000 {
    let ts = base + i.to_int64() / 10L
    let ms = i % 10 * 100
    let node_id = i % 12
    if i % 100 == 0 {
      sb.write_string(
        "[ERROR] [\{ts}.\{ms}000000] [lidar_\{node_id}]: lidar timeout\n",
      )
    } else if i % 40 == 0 {
      sb.write_string(
        "[WARN] [\{ts}.\{ms}000000] [slam_\{node_id}]: tf2 extrapolation\n",
      )
    } else {
      sb.write_string(
        "[INFO] [\{ts}.\{ms}000000] [chassis_\{node_id}]: tick ok\n",
      )
    }
  }
  let report = @ros2-log-timeline.analyze_text(sb.to_string())
  @test.assert_eq(report.total_entries, 10000)
  @test.assert_eq(report.error_count, 100)
  @test.assert_eq(report.warn_count, 200)
  @test.assert_eq(report.time_buckets.length() <= 60, true)
  @test.assert_eq(report.node_stats.length(), 18)
}
