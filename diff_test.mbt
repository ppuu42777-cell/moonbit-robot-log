///|
/// Blackbox tests for version-to-version stability comparison (`diff.mbt`).

///|
test "compare_reports detects new regression and worsened severity" {
  let baseline_log =
    #|[INFO] [1797933600.000] [lidar_driver]: lidar started
    #|[WARN] [1797933605.000] [lidar_driver]: lidar packet timeout
    #|[INFO] [1797933610.000] [lidar_driver]: lidar recovered
  let candidate_log =
    #|[INFO] [1797933600.000] [lidar_driver]: lidar started
    #|[ERROR] [1797933605.000] [lidar_driver]: lidar packet timeout
    #|[ERROR] [1797933607.000] [lidar_driver]: lidar pointcloud disconnected
    #|[FATAL] [1797933615.000] [chassis_driver]: emergency stop triggered
  let b = @ros2-log-timeline.analyze_text(baseline_log)
  let c = @ros2-log-timeline.analyze_text(candidate_log)
  let diff = @ros2-log-timeline.compare_reports(b, c)
  @test.assert_eq(diff.verdict, "REGRESSION")
  @test.assert_eq(diff.regressions.length(), 2)
  @test.assert_eq(diff.resolved.length(), 0)
  @test.assert_eq(diff.fatal_delta, 1)
  @test.assert_eq(diff.health_delta < 0, true)
  // Sorted alphabetically by node: chassis_driver (new_regression), lidar_driver (worsened)
  @test.assert_eq(diff.regressions[0].node, "chassis_driver")
  @test.assert_eq(diff.regressions[0].status, "new_regression")
  @test.assert_eq(diff.regressions[1].node, "lidar_driver")
  @test.assert_eq(diff.regressions[1].status, "worsened")

  let md = @ros2-log-timeline.render_comparison_markdown(diff)
  @test.assert_eq(md.contains("REGRESSION"), true)
  @test.assert_eq(md.contains("new_regression"), true)
  @test.assert_eq(md.contains("worsened"), true)

  let json = @ros2-log-timeline.render_comparison_json(diff)
  @test.assert_eq(json.contains("\"verdict\": \"REGRESSION\""), true)
  @test.assert_eq(json.contains("\"baseline_max_level\": null"), true)

  let summary = @ros2-log-timeline.render_comparison_summary(diff)
  @test.assert_eq(summary.contains("compare [REGRESSION]"), true)
  @test.assert_eq(summary.contains("[-] new_regression: chassis_driver"), true)
}

///|
test "compare_reports identifies resolved and improved faults" {
  let baseline_log =
    #|[ERROR] [1797933600.000] [camera_driver]: camera frame drop
    #|[ERROR] [1797933602.000] [camera_driver]: camera frame drop
    #|[WARN] [1797933610.000] [lidar_driver]: lidar packet timeout
  let candidate_log =
    #|[WARN] [1797933600.000] [camera_driver]: camera frame drop
    #|[INFO] [1797933605.000] [camera_driver]: camera stream resumed
    #|[INFO] [1797933610.000] [lidar_driver]: lidar scan ok
  let diff = @ros2-log-timeline.compare_reports(
    @ros2-log-timeline.analyze_text(baseline_log),
    @ros2-log-timeline.analyze_text(candidate_log),
  )
  @test.assert_eq(diff.verdict, "IMPROVED")
  @test.assert_eq(diff.regressions.length(), 0)
  @test.assert_eq(diff.resolved.length(), 2)
  @test.assert_eq(diff.resolved[0].node, "camera_driver")
  @test.assert_eq(diff.resolved[0].status, "improved")
  @test.assert_eq(diff.resolved[1].node, "lidar_driver")
  @test.assert_eq(diff.resolved[1].status, "resolved")
  @test.assert_eq(diff.health_delta > 0, true)

  let md = @ros2-log-timeline.render_comparison_markdown(diff)
  @test.assert_eq(md.contains("已消除与缓解故障"), true)
  let json = @ros2-log-timeline.render_comparison_json(diff)
  @test.assert_eq(json.contains("\"candidate_max_level\": null"), true)
  let summary = @ros2-log-timeline.render_comparison_summary(diff)
  @test.assert_eq(summary.contains("[+] resolved: lidar_driver"), true)
}

///|
test "compare_reports returns STABLE for identical runs and tracks unchanged faults" {
  let log =
    #|[INFO] [1797933600.000] [slam]: localization started
    #|[WARN] [1797933610.000] [slam]: tf2 extrapolation warning
    #|[WARN] [1797933680.000] [slam]: tf2 extrapolation warning
  let r1 = @ros2-log-timeline.analyze_text(log)
  let r2 = @ros2-log-timeline.analyze_text(log)
  let diff = @ros2-log-timeline.compare_reports(r1, r2)
  @test.assert_eq(diff.verdict, "STABLE")
  @test.assert_eq(diff.health_delta, 0)
  @test.assert_eq(diff.regressions.length(), 0)
  @test.assert_eq(diff.resolved.length(), 0)
  @test.assert_eq(diff.unchanged.length(), 1)
  @test.assert_eq(diff.unchanged[0].baseline_count, 2)
  @test.assert_eq(diff.unchanged[0].candidate_count, 2)
  let json = @ros2-log-timeline.render_comparison_json(diff)
  @test.assert_eq(json.contains("\"verdict\": \"STABLE\""), true)
}

///|
test "compare_reports aggregates repeated incidents and sorts ties by category" {
  let base_log =
    #|[WARN] [1797933600.000] [chassis]: motor stall
    #|[ERROR] [1797933680.000] [chassis]: motor overcurrent
  let cand_log =
    #|[ERROR] [1797933600.000] [chassis]: motor stall
    #|[ERROR] [1797933680.000] [chassis]: motor overcurrent
    #|[ERROR] [1797933685.000] [chassis]: motor overcurrent
    #|[FATAL] [1797933690.000] [chassis]: emergency stop triggered
  let diff = @ros2-log-timeline.compare_reports(
    @ros2-log-timeline.analyze_text(base_log),
    @ros2-log-timeline.analyze_text(cand_log),
  )
  @test.assert_eq(diff.verdict, "REGRESSION")
  @test.assert_eq(diff.regressions.length(), 2)
  // Same node `chassis`: `actuator` sorts before `emergency_stop`
  @test.assert_eq(diff.regressions[0].category, @ros2-log-timeline.Actuator)
  @test.assert_eq(
    diff.regressions[0].baseline_max_level,
    Some(@ros2-log-timeline.Error),
  )
  @test.assert_eq(
    diff.regressions[1].category,
    @ros2-log-timeline.EmergencyStop,
  )
  let summary = @ros2-log-timeline.render_comparison_summary(diff)
  @test.assert_eq(summary.contains("(none -> FATAL)"), true)
}
