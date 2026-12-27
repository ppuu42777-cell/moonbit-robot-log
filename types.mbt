///|
/// Log severity, mirroring the five ROS 2 / rcl logging levels.
#derive(Eq, Debug)
pub(all) enum Level {
  Debug
  Info
  Warn
  Error
  Fatal
}

///|
/// Numeric severity so levels can be compared and aggregated.
/// Debug=0, Info=1, Warn=2, Error=3, Fatal=4.
pub fn Level::severity(self : Level) -> Int32 {
  match self {
    Debug => 0
    Info => 1
    Warn => 2
    Error => 3
    Fatal => 4
  }
}

///|
/// Canonical upper-case name as printed by ROS 2 (`[INFO]`, `[WARN]`, ...).
pub fn Level::name(self : Level) -> String {
  match self {
    Debug => "DEBUG"
    Info => "INFO"
    Warn => "WARN"
    Error => "ERROR"
    Fatal => "FATAL"
  }
}

///|
/// Parse a level token. Accepts the ROS 2 spellings plus the common
/// `WARNING` alias; matching is case-insensitive.
pub fn parse_level(token : String) -> Level? {
  match token.to_upper() {
    "DEBUG" => Some(Debug)
    "INFO" => Some(Info)
    "WARN" | "WARNING" => Some(Warn)
    "ERROR" => Some(Error)
    "FATAL" => Some(Fatal)
    _ => None
  }
}

///|
/// Fault category inferred from the message text. The set is tuned for
/// mobile-robot bring-up: chassis / lidar / camera / TF / navigation are
/// the subsystems that dominate field debugging on tracked robots.
#derive(Eq, Debug)
pub(all) enum Category {
  EmergencyStop
  Lidar
  Camera
  LocalizationTf
  Navigation
  Actuator
  BatteryPower
  Communication
  Sensor
  Lifecycle
  Unknown
}

///|
/// Stable machine-readable category id (used in JSON output).
pub fn Category::id(self : Category) -> String {
  match self {
    EmergencyStop => "emergency_stop"
    Lidar => "lidar"
    Camera => "camera"
    LocalizationTf => "localization_tf"
    Navigation => "navigation"
    Actuator => "actuator"
    BatteryPower => "battery_power"
    Communication => "communication"
    Sensor => "sensor"
    Lifecycle => "lifecycle"
    Unknown => "unknown"
  }
}

///|
/// Parse a machine-readable category identifier (case-insensitive, supports
/// common aliases like `tf`, `estop`, `battery`, `comm`).
pub fn parse_category(token : String) -> Category? {
  match token.trim().to_owned().to_lower() {
    "emergency_stop" | "estop" | "e-stop" => Some(EmergencyStop)
    "lidar" => Some(Lidar)
    "camera" => Some(Camera)
    "localization_tf" | "tf" | "localization" => Some(LocalizationTf)
    "navigation" | "nav" | "nav2" => Some(Navigation)
    "actuator" | "chassis" | "motor" => Some(Actuator)
    "battery_power" | "battery" | "power" => Some(BatteryPower)
    "communication" | "comm" | "network" => Some(Communication)
    "sensor" => Some(Sensor)
    "lifecycle" => Some(Lifecycle)
    "unknown" => Some(Unknown)
    _ => None
  }
}

///|
/// Human-readable label for reports (Chinese + English id).
pub fn Category::label(self : Category) -> String {
  match self {
    EmergencyStop => "急停 (emergency_stop)"
    Lidar => "激光雷达 (lidar)"
    Camera => "相机 (camera)"
    LocalizationTf => "定位/TF (localization_tf)"
    Navigation => "导航规划 (navigation)"
    Actuator => "执行器/底盘 (actuator)"
    BatteryPower => "电源/电池 (battery_power)"
    Communication => "通信 (communication)"
    Sensor => "传感器 (sensor)"
    Lifecycle => "节点生命周期 (lifecycle)"
    Unknown => "未分类 (unknown)"
  }
}

///|
/// One structured log record.
pub(all) struct LogEntry {
  /// 1-based line number in the source file.
  line_no : Int32
  /// Milliseconds since the Unix epoch.
  timestamp_ms : Int64
  /// Sub-millisecond nanoseconds (`0..999_999`), preserving full ROS 2 nanosecond precision.
  sub_ms_ns : Int32
  level : Level
  /// ROS 2 node name, e.g. `lidar_driver` or `/robot/base_controller`.
  node : String
  message : String
  category : Category
}

///|
/// A timestamp anomaly observed in raw log order prior to chronological sorting
/// (e.g. NTP step-back, RTC reset to 1970, or bag playback loop).
#derive(Eq, Debug)
pub(all) struct ClockAnomaly {
  line_no : Int32
  node : String
  prev_ms : Int64
  curr_ms : Int64
  delta_ms : Int64
  /// `"backward_jump"` or `"forward_jump"`.
  kind : String
}

///|
/// Result of parsing a whole log text.
pub(all) struct ParseResult {
  /// Entries sorted by timestamp (`timestamp_ms`, `sub_ms_ns`), then by source line number.
  entries : Array[LogEntry]
  total_lines : Int32
  /// Non-empty lines that matched no known format and could not be
  /// attached to a previous entry as a continuation line.
  unparsed_lines : Array[String]
  /// Lines attached to the previous entry (stack traces, wrapped text).
  continuation_lines : Int32
  /// Significant clock jumps observed before chronological sorting.
  clock_anomalies : Array[ClockAnomaly]
}

///|
/// Tunable thresholds for the analysis stage.
pub(all) struct Options {
  /// Fault entries from the same node + category closer than this are
  /// merged into a single incident.
  merge_window_ms : Int64
  /// Gaps between consecutive entries longer than this are reported as
  /// silence gaps (possible hang / crash / power loss).
  silence_threshold_ms : Int64
  /// An incident with at least this many fault entries is a "burst".
  burst_min_count : Int32
}

///|
pub fn default_options() -> Options {
  { merge_window_ms: 30000L, silence_threshold_ms: 60000L, burst_min_count: 3, }
}

///|
/// Per-node aggregates.
pub(all) struct NodeStats {
  node : String
  total : Int32
  warn : Int32
  error : Int32
  fatal : Int32
  first_ms : Int64
  last_ms : Int64
}

///|
/// A merged fault incident: repeated faults from one node + category.
pub(all) struct Incident {
  node : String
  category : Category
  start_ms : Int64
  end_ms : Int64
  count : Int32
  max_level : Level
  first_message : String
  burst : Bool
  /// True when the same node later logged an INFO (or lower) entry,
  /// which we treat as a recovery signal.
  recovered : Bool
  /// Milliseconds from incident end to the recovery entry, if recovered.
  recovery_ms : Int64?
}

///|
/// A long gap with no log output at all.
pub(all) struct SilenceGap {
  start_ms : Int64
  end_ms : Int64
  duration_ms : Int64
}

///|
/// Optional filtering criteria applied before analysis.
pub(all) struct Filter {
  /// Empty means keep all nodes.
  nodes : Array[String]
  /// Empty means keep all categories.
  categories : Array[Category]
  /// Minimum severity level to retain (`None` keeps all levels).
  min_level : Level?
  /// Keep entries at or after this offset from the first entry (`None` = unbounded).
  from_offset_ms : Int64?
  /// Keep entries at or before this offset from the first entry (`None` = unbounded).
  to_offset_ms : Int64?
}

///|
/// Default no-op filter that retains every parsed entry.
pub fn default_filter() -> Filter {
  {
    nodes: [],
    categories: [],
    min_level: None,
    from_offset_ms: None,
    to_offset_ms: None,
  }
}

///|
/// Fault counts aggregated into a fixed time window (for trend visualization).
#derive(Eq, Debug)
pub(all) struct TimeBucket {
  start_offset_ms : Int64
  end_offset_ms : Int64
  warn : Int32
  error : Int32
  fatal : Int32
}

///|
/// A node that stopped emitting logs for longer than `silence_threshold_ms`
/// before the end of the log while other nodes remained active.
#derive(Eq, Debug)
pub(all) struct NodeDropout {
  node : String
  last_seen_ms : Int64
  log_end_ms : Int64
  silent_for_ms : Int64
  last_level : Level
  last_category : Category
}

///|
/// A suspected causal fault chain linking related incidents or a subsequent silence gap.
#derive(Eq, Debug)
pub(all) struct FaultChain {
  pattern : String
  title : String
  summary : String
  remediation : String
  start_ms : Int64
  end_ms : Int64
  involved_nodes : Array[String]
}

///|
/// Full analysis result; renderers turn this into Markdown / JSON / CSV / summary.
pub(all) struct Report {
  total_entries : Int32
  total_lines : Int32
  unparsed_count : Int32
  continuation_lines : Int32
  start_ms : Int64?
  end_ms : Int64?
  duration_ms : Int64
  merge_window_ms : Int64
  silence_threshold_ms : Int64
  /// Actual bucket width used for `time_buckets` (auto-scaled on long/clock-jump logs).
  bucket_size_ms : Int64
  /// Objective stability health score (`0..100`, 100 = fault-free).
  health_score : Int32
  debug_count : Int32
  info_count : Int32
  warn_count : Int32
  error_count : Int32
  fatal_count : Int32
  /// Fault entries (WARN and above) in chronological order.
  faults : Array[LogEntry]
  incidents : Array[Incident]
  silence_gaps : Array[SilenceGap]
  /// Per-node silent dropouts detected while other nodes stayed active.
  node_dropouts : Array[NodeDropout]
  /// Significant clock jumps observed during parsing.
  clock_anomalies : Array[ClockAnomaly]
  node_stats : Array[NodeStats]
  /// (category, fault count) pairs, sorted by count descending.
  category_counts : Array[(Category, Int32)]
  /// Fault-rate trend buckets across the log duration.
  time_buckets : Array[TimeBucket]
  /// Suspected multi-subsystem causal fault chains.
  fault_chains : Array[FaultChain]
}
