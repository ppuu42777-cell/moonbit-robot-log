///|
/// Extensible fault classification rule engine.
///
/// Users can supply custom rules (for example, vendor-specific sensors such as
/// `livox`, `hikrobot`, or `vesc`) either programmatically via
/// `ClassificationRule` or from a plain-text config file parsed by
/// `parse_rules_text`:
///
/// ```text
/// # Comments start with '#'
/// lidar: livox, hesai, mid360
/// camera: hikrobot, realsense, zed
/// actuator: vesc, servo, bldc
/// ```

///|
/// A single classification rule mapping keywords to a fault category.
#derive(Eq, Debug)
pub(all) struct ClassificationRule {
  category : Category
  keywords : Array[String]
}

///|
/// Built-in default rules ordered from most specific hardware subsystem to
/// generic communication/lifecycle categories.
pub fn default_rules() -> Array[ClassificationRule] {
  [
    {
      category: EmergencyStop,
      keywords: [
        "emergency stop", "e-stop", "estop", "emergency_stop", "safety relay", "safety_relay",
        "急停",
      ],
    },
    {
      category: Lidar,
      keywords: [
        "lidar", "laser scan", "laserscan", "pointcloud", "point cloud", "velodyne",
        "ouster", "rplidar", "激光雷达", "雷达",
      ],
    },
    {
      category: Camera,
      keywords: [
        "camera", "image", "frame drop", "realsense", "相机", "图像",
      ],
    },
    {
      category: LocalizationTf,
      keywords: [
        "transform", "tf2", " tf ", "extrapolation", "localization", "odometry",
        "odom", "amcl", "ekf", "slam", "定位", "里程计",
      ],
    },
    {
      category: Navigation,
      keywords: [
        "planner", "planning", "navigation", "nav2", "costmap", "path planning",
        "find path", "no path", "global path", "local path", "follow_path", "waypoint",
        "bt_navigator", "controller_server", "goal aborted", "goal rejected", "goal failed",
        "goal accepted", "navigate_to_pose", "导航", "规划", "路径规划",
      ],
    },
    {
      category: Actuator,
      keywords: [
        "motor", "actuator", "chassis", "wheel", "track", "overcurrent", "overheat",
        "stall", "torque", "底盘", "电机", "履带", "驱动",
      ],
    },
    {
      category: BatteryPower,
      keywords: [
        "battery", "voltage", "undervoltage", "overvoltage", "power", "bms", "电池",
        "电压", "电源", "电量",
      ],
    },
    {
      category: Communication,
      keywords: [
        "timeout", "timed out", "disconnect", "connection", "udp", "tcp", "serial",
        "can bus", "socket", "dds", "rmw", "cyclonedds", "fastdds", "qos", "service call",
        "超时", "断开", "通信", "串口",
      ],
    },
    {
      category: Sensor,
      keywords: [
        "sensor", "imu", "gps", "gnss", "encoder", "ultrasonic", "sonar", "传感器",
        "编码器",
      ],
    },
    {
      category: Lifecycle,
      keywords: [
        "started", "starting", "shutdown", "shutting down", "initialized", "ready",
        "restarted", "configured", "activated", "deactivated", "启动", "关闭",
        "初始化",
      ],
    },
  ]
}

///|
/// Parse a plain-text custom rule specification (`category: kw1, kw2`).
/// Lines starting with `#` and blank lines are ignored; unknown categories or
/// empty keyword lists are skipped safely.
pub fn parse_rules_text(text : String) -> Array[ClassificationRule] {
  let clean_text = strip_bom(text)
  let rules : Array[ClassificationRule] = []
  for raw_line in clean_text.split("\n") {
    let line = raw_line.trim().to_owned()
    if line.is_empty() || line.has_prefix("#") {
      continue
    }
    guard line.split_once(":") is Some((cat_view, kws_view)) else { continue }
    guard parse_category(cat_view.trim().to_owned()) is Some(category) else {
      continue
    }
    let keywords : Array[String] = []
    for kw_view in kws_view.to_owned().split(",") {
      let kw = kw_view.trim().to_owned().to_lower()
      if !kw.is_empty() {
        keywords.push(kw)
      }
    }
    if !keywords.is_empty() {
      rules.push({ category, keywords, })
    }
  }
  rules
}

///|
fn rule_matches(message_lower : String, rule : ClassificationRule) -> Bool {
  for kw in rule.keywords {
    let normalized = kw.to_lower()
    if !normalized.is_empty() && message_lower.contains(normalized) {
      return true
    }
  }
  false
}

///|
/// Classify a message checking `custom_rules` first, then built-in rules.
pub fn classify_with_rules(
  message : String,
  custom_rules : Array[ClassificationRule],
) -> Category {
  let m = message.to_lower()
  for rule in custom_rules {
    if rule_matches(m, rule) {
      return rule.category
    }
  }
  for rule in default_rules() {
    if rule_matches(m, rule) {
      return rule.category
    }
  }
  Unknown
}

///|
/// Infer the fault category from a message using built-in rules
/// (case-insensitive, EN + 中文).
pub fn classify(message : String) -> Category {
  classify_with_rules(message, [])
}
