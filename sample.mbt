///|
/// Built-in synthetic sample log, identical to `examples/sample_ros2.log`.
/// It models a tracked-robot field run: lidar timeouts, TF extrapolation,
/// a camera frame drop with a stack trace, low battery, track-motor
/// overcurrent, an emergency stop, a 93 s silence gap and a restart.
/// All data is fabricated for demonstration; no real robot log is included.
pub fn sample_log() -> String {
  (
    #|=== tracked robot field test, synthetic sample log ===
    #|[INFO] [1797933600.000000000] [chassis_driver]: chassis communication initialized, udp link up
    #|[INFO] [1797933600.420000000] [lidar_driver]: lidar started, scan rate 10 Hz
    #|[INFO] [1797933600.860000000] [camera_driver]: camera started, 1280x720 @ 30 fps
    #|[INFO] [1797933601.200000000] [slam_toolbox]: localization initialized, map loaded
    #|[INFO] [1797933601.650000000] [planner_server]: navigation planner ready
    #|[INFO] [1797933605.000000000] [battery_monitor]: battery voltage 48.2 V, level 86%
    #|[WARN] [1797933612.300000000] [lidar_driver]: lidar packet timeout, waiting for data
    #|[WARN] [1797933614.300000000] [lidar_driver]: lidar packet timeout, waiting for data
    #|[ERROR] [1797933616.300000000] [lidar_driver]: lidar pointcloud stream disconnected
    #|[ERROR] [1797933618.300000000] [lidar_driver]: lidar pointcloud stream disconnected
    #|[INFO] [1797933625.000000000] [lidar_driver]: lidar scan recovered, pointcloud resumed
    #|[WARN] [1797933630.500000000] [slam_toolbox]: transform extrapolation into the future, tf buffer too short
    #|[WARN] [1797933632.500000000] [slam_toolbox]: transform extrapolation into the future, tf buffer too short
    #|[ERROR] [1797933640.100000000] [camera_driver]: camera frame drop, image timestamp jumped backwards
    #|  at camera_driver::grab_frame (camera_driver.cpp:212)
    #|  at camera_driver::spin (camera_driver.cpp:98)
    #|[INFO] [1797933648.000000000] [camera_driver]: camera stream resumed
    #|[WARN] [1797933660.000000000] [battery_monitor]: battery voltage low, 44.1 V, level 31%
    #|[ERROR] [1797933675.200000000] [chassis_driver]: left track motor overcurrent, current 38.5 A
    #|[ERROR] [1797933676.200000000] [chassis_driver]: left track motor overcurrent, current 41.2 A
    #|[FATAL] [1797933677.000000000] [chassis_driver]: emergency stop triggered by safety controller
    #|[INFO] [1797933770.000000000] [chassis_driver]: chassis communication initialized after restart
    #|[INFO] [1797933771.000000000] [planner_server]: navigation planner ready, goal accepted
  )
}
