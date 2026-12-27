///|
/// Throughput benchmarks (`moon bench --release`) measuring parse + analyze + render
/// performance on multi-node ROS 2 field logs.

///|
fn make_synthetic_log(lines : Int32) -> String {
  let sb = StringBuilder()
  let base = 1797933600L
  for i in 0..<lines {
    let ts = base + i.to_int64() / 10L
    let ms = i % 10 * 100
    let nid = i % 8
    if i % 80 == 0 {
      sb.write_string(
        "[ERROR] [\{ts}.\{ms}123456] [lidar_\{nid}]: lidar pointcloud packet timeout\n",
      )
    } else if i % 40 == 0 {
      sb.write_string(
        "[WARN] [\{ts}.\{ms}123456] [slam_\{nid}]: tf2 extrapolation into the future\n",
      )
    } else {
      sb.write_string(
        "[INFO] [\{ts}.\{ms}123456] [chassis_\{nid}]: heartbeat ok\n",
      )
    }
  }
  sb.to_string()
}

///|
test "bench parse+analyze 1000 ROS 2 lines" (b : @bench.T) {
  let log = make_synthetic_log(1000)
  b.bench(name="parse_and_analyze_1k", fn() {
    b.keep(@ros2-log-timeline.analyze_text(log))
  })
}

///|
test "bench parse+analyze 5000 ROS 2 lines" (b : @bench.T) {
  let log = make_synthetic_log(5000)
  b.bench(name="parse_and_analyze_5k", fn() {
    b.keep(@ros2-log-timeline.analyze_text(log))
  })
}

///|
test "bench full pipeline (parse+analyze+json+md) 1000 lines" (b : @bench.T) {
  let log = make_synthetic_log(1000)
  b.bench(name="full_pipeline_1k", fn() {
    let rep = @ros2-log-timeline.analyze_text(log)
    b.keep(@ros2-log-timeline.render_json(rep))
    b.keep(@ros2-log-timeline.render_markdown(rep))
  })
}
