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

///|
/// Built-in ANSI-colored `ros2 launch` + Python traceback + node silent dropout sample.
pub fn sample_ansi_nav2_log() -> String {
  "[component_container-2] \u{1b}[32m[INFO] [1797934000.000123456] [lidar_driver]: velodyne lidar started @ 10Hz\u{1b}[0m\n" +
  "[component_container-2] \u{1b}[32m[INFO] [1797934000.500000000] [nav2_bt]: bt_navigator ready\u{1b}[0m\n" +
  "[chassis_node-1] \u{1b}[32m[INFO] [1797934001.000000000] [chassis_driver]: chassis CAN bus initialized\u{1b}[0m\n" +
  "[dds_router-3] \u{1b}[33m[WARN] [1797934010.250000000] [dds_bridge]: cyclonedds qos reliability mismatch, udp packet timeout\u{1b}[0m\n" +
  "[component_container-2] \u{1b}[31m[ERROR] [1797934014.800000000] [lidar_driver]: lidar pointcloud stream disconnected\u{1b}[0m\n" +
  "[component_container-2] \u{1b}[31m[ERROR] [1797934016.800000000] [lidar_driver]: lidar pointcloud stream disconnected\u{1b}[0m\n" +
  "[component_container-2] \u{1b}[31m[ERROR] [1797934018.800000000] [lidar_driver]: lidar pointcloud stream disconnected\u{1b}[0m\n" +
  "2026-12-22 10:07:05,120 [ERROR] [nav2_py_monitor]: unhandled exception in costmap callback\n" +
  "  Traceback (most recent call last):\n" +
  "    tf2.ExtrapolationException: Lookup would require extrapolation into the future\n" +
  "[component_container-2] \u{1b}[31m[ERROR] [1797934030.000000000] [nav2_bt]: nav2 planner failed to find path, goal aborted\u{1b}[0m\n" +
  "[chassis_node-1] \u{1b}[32m[INFO] [1797934060.000000000] [chassis_driver]: heartbeat ok, speed 0.0 m/s\u{1b}[0m\n" +
  "[component_container-2] \u{1b}[32m[INFO] [1797934095.000000000] [nav2_bt]: bt_navigator waiting for new goal\u{1b}[0m\n" +
  "[chassis_node-1] \u{1b}[32m[INFO] [1797934115.000000000] [chassis_driver]: heartbeat ok, battery 47.8 V\u{1b}[0m\n"
}

///|
/// Built-in `ros2 topic echo /rosout` multi-document YAML stream sample.
pub fn sample_rosout_yaml_log() -> String {
  (
    #|stamp:
    #|  sec: 1797935000
    #|  nanosec: 123456789
    #|level: 20
    #|name: lidar_node
    #|msg: '激光雷达初始化完成，频率 10Hz'
    #|---
    #|stamp:
    #|  sec: 1797935008
    #|  nanosec: 500000000
    #|level: 30
    #|name: lidar_node
    #|msg: 'lidar udp packet timeout'
    #|---
    #|stamp:
    #|  sec: 1797935010
    #|  nanosec: 500123000
    #|level: 40
    #|name: lidar_node
    #|msg: 'lidar pointcloud stream disconnected'
    #|---
    #|stamp:
    #|  sec: 1797935012
    #|  nanosec: 500456000
    #|level: 40
    #|name: lidar_node
    #|msg: 'lidar pointcloud stream disconnected'
    #|---
    #|stamp:
    #|  sec: 1797935018
    #|  nanosec: 100000000
    #|level: 30
    #|name: slam_node
    #|msg: |
    #|  tf2 extrapolation into the future
    #|  frame map -> odom lag 0.42s
    #|---
    #|stamp:
    #|  sec: 1797935025
    #|  nanosec: 0
    #|level: 20
    #|name: lidar_node
    #|msg: 'lidar scan recovered'
    #|---
    #|stamp:
    #|  sec: 1797935040
    #|  nanosec: 0
    #|level: 30
    #|name: bms_node
    #|msg: 'battery undervoltage warning 43.0V'
    #|---
    #|stamp:
    #|  sec: 1797935048
    #|  nanosec: 0
    #|level: 40
    #|name: chassis_ctl
    #|msg: 'left track motor overcurrent 42A'
    #|---
    #|stamp:
    #|  sec: 1797935050
    #|  nanosec: 0
    #|level: 50
    #|name: chassis_ctl
    #|msg: 'emergency stop triggered by safety_relay'
    #|---
  )
}

///|
/// Built-in RTC 1970 -> NTP 2026 clock jump + backward NTP step sample.
pub fn sample_clock_jump_log() -> String {
  (
    #|[INFO] [10.000] [boot_ctl]: RTC boot before NTP sync (1970 epoch)
    #|[INFO] [1797933600.000] [clock_sync]: NTP synced system clock to 2026
    #|[WARN] [1797933605.000] [dds_bridge]: cyclonedds connection timeout
    #|[ERROR] [1797933612.000] [nav2_planner]: nav2 costmap failed to find path
    #|[INFO] [1797933580.000] [clock_sync]: NTP stepped clock backwards by 32s
    #|[INFO] [1797933625.000] [nav2_planner]: nav2 planner recovered
  )
}

///|
/// Built-in baseline vs candidate regression comparison pair.
pub fn sample_regression_pair() -> (String, String) {
  let baseline =
    #|[INFO] [1797936000.000] [lidar_driver]: lidar started
    #|[WARN] [1797936010.000] [lidar_driver]: lidar packet timeout
    #|[INFO] [1797936015.000] [lidar_driver]: lidar recovered
    #|[INFO] [1797936020.000] [camera_driver]: camera started
    #|[WARN] [1797936025.000] [camera_driver]: camera frame drop
    #|[INFO] [1797936030.000] [camera_driver]: camera stream resumed
    #|[INFO] [1797936040.000] [chassis_driver]: chassis ready
  let candidate =
    #|[INFO] [1797936000.000] [lidar_driver]: lidar started
    #|[ERROR] [1797936010.000] [lidar_driver]: lidar pointcloud stream disconnected
    #|[ERROR] [1797936012.000] [lidar_driver]: lidar pointcloud stream disconnected
    #|[ERROR] [1797936014.000] [lidar_driver]: lidar pointcloud stream disconnected
    #|[INFO] [1797936020.000] [camera_driver]: camera started
    #|[INFO] [1797936030.000] [camera_driver]: camera stream ok
    #|[FATAL] [1797936045.000] [chassis_driver]: emergency stop triggered
  (baseline, candidate)
}
