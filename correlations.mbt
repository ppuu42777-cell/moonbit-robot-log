///|
/// Fault-rate time bucketing and multi-subsystem causal fault-chain detection.

///|
/// Choose a clean bucket width so `num_buckets` never exceeds `max_buckets`,
/// preventing OOM on multi-day logs or RTC-to-NTP clock jumps (e.g. 1970 -> 2026).
pub fn choose_bucket_size_ms(
  span_ms : Int64,
  preferred_step_ms : Int64,
  max_buckets : Int32,
) -> Int64 {
  let cap = if max_buckets > 0 { max_buckets.to_int64() } else { 60L }
  let base = if preferred_step_ms > 0L { preferred_step_ms } else { 60000L }
  if span_ms <= 0L || span_ms / base + 1L <= cap {
    return base
  }
  let candidates : Array[Int64] = [
    300000L, // 5 min
     900000L, // 15 min
     1800000L, // 30 min
     3600000L, // 1 hour
     21600000L, // 6 hours
     86400000L, // 24 hours
  ]
  for cand in candidates {
    if cand > base && span_ms / cand + 1L <= cap {
      return cand
    }
  }
  // Fallback for huge clock jumps (e.g. years): divide span evenly across `cap` buckets.
  let min_step = span_ms / cap + 1L
  if min_step > base {
    min_step
  } else {
    base
  }
}

///|
/// Aggregate faults (WARN / ERROR / FATAL) into bounded adaptive time buckets
/// starting at offset 0. Returns `(bucket_size_ms, buckets)`.
pub fn build_adaptive_time_buckets(
  entries : Array[LogEntry],
  preferred_step_ms : Int64,
  max_buckets : Int32,
) -> (Int64, Array[TimeBucket]) {
  let default_step = if preferred_step_ms > 0L {
    preferred_step_ms
  } else {
    60000L
  }
  if entries.is_empty() {
    return (default_step, [])
  }
  let start_ms = entries[0].timestamp_ms
  let end_ms = entries[entries.length() - 1].timestamp_ms
  let span = if end_ms >= start_ms { end_ms - start_ms } else { 0L }
  let step = choose_bucket_size_ms(span, default_step, max_buckets)
  let num_buckets = (span / step + 1L).to_int()
  let warns : Array[Int32] = Array::make(num_buckets, 0)
  let errors : Array[Int32] = Array::make(num_buckets, 0)
  let fatals : Array[Int32] = Array::make(num_buckets, 0)
  for entry in entries {
    let idx = ((entry.timestamp_ms - start_ms) / step).to_int()
    if idx >= 0 && idx < num_buckets {
      match entry.level {
        Warn => warns[idx] = warns[idx] + 1
        Error => errors[idx] = errors[idx] + 1
        Fatal => fatals[idx] = fatals[idx] + 1
        _ => ()
      }
    }
  }
  let buckets : Array[TimeBucket] = []
  for i in 0..<num_buckets {
    let s = i.to_int64() * step
    buckets.push({
      start_offset_ms: s,
      end_offset_ms: s + step,
      warn: warns[i],
      error: errors[i],
      fatal: fatals[i],
    })
  }
  (step, buckets)
}

///|
/// Aggregate faults (WARN / ERROR / FATAL) into fixed-width (or safely bounded)
/// time buckets starting at offset 0. Returns empty array when there are no entries.
pub fn build_time_buckets(
  entries : Array[LogEntry],
  bucket_size_ms : Int64,
) -> Array[TimeBucket] {
  build_adaptive_time_buckets(entries, bucket_size_ms, 60).1
}

///|
fn push_unique_node(nodes : Array[String], node : String) -> Unit {
  for existing in nodes {
    if existing == node {
      return
    }
  }
  nodes.push(node)
}

///|
/// Detect common multi-subsystem causal failure chains in ROS 2 robots:
/// 1. Perception (Lidar / Camera) -> Localization/TF (and optional Navigation)
/// 2. Battery/Power -> Actuator/Chassis (and optional EmergencyStop)
/// 3. Actuator / Sensor / Communication / Lidar -> EmergencyStop
/// 4. Severe fault (ERROR / FATAL) immediately preceding a SilenceGap
pub fn detect_fault_chains(
  incidents : Array[Incident],
  silence_gaps : Array[SilenceGap],
) -> Array[FaultChain] {
  let chains : Array[FaultChain] = []
  let corr_window_ms = 45000L
  let estop_window_ms = 30000L
  let silence_lead_ms = 10000L

  // 1. Perception -> Localization/TF (-> Navigation)
  for i in 0..<incidents.length() {
    let a = incidents[i]
    if a.category != Lidar && a.category != Camera {
      continue
    }
    for j in (i + 1)..<incidents.length() {
      let b = incidents[j]
      if b.category == LocalizationTf &&
        b.start_ms >= a.start_ms &&
        b.start_ms - a.end_ms <= corr_window_ms {
        let nodes : Array[String] = []
        push_unique_node(nodes, a.node)
        push_unique_node(nodes, b.node)
        let mut end_ms = b.end_ms
        let mut suffix = ""
        for k in (j + 1)..<incidents.length() {
          let c = incidents[k]
          if c.category == Navigation &&
            c.start_ms >= b.start_ms &&
            c.start_ms - b.end_ms <= corr_window_ms {
            push_unique_node(nodes, c.node)
            end_ms = c.end_ms
            suffix = " → \{c.node} 导航规划受阻"
            break
          }
        }
        chains.push({
          pattern: "perception_to_localization",
          title: "感知异常引发定位/TF漂移",
          summary: "\{a.node} (\{a.category.id()}) → \{b.node} (localization_tf)\{suffix}",
          remediation: "检查感知驱动帧率与网口/USB链路，核对传感器时钟同步与 tf2 缓存时长（transform_tolerance）。",
          start_ms: a.start_ms,
          end_ms,
          involved_nodes: nodes,
        })
        break
      }
    }
  }

  // 2. Battery/Power -> Actuator/Chassis (-> EmergencyStop)
  for i in 0..<incidents.length() {
    let a = incidents[i]
    if a.category != BatteryPower {
      continue
    }
    for j in (i + 1)..<incidents.length() {
      let b = incidents[j]
      if b.category == Actuator &&
        b.start_ms >= a.start_ms &&
        b.start_ms - a.end_ms <= corr_window_ms {
        let nodes : Array[String] = []
        push_unique_node(nodes, a.node)
        push_unique_node(nodes, b.node)
        let mut end_ms = b.end_ms
        let mut suffix = ""
        for k in (j + 1)..<incidents.length() {
          let c = incidents[k]
          if c.category == EmergencyStop &&
            c.start_ms >= b.start_ms &&
            c.start_ms - b.end_ms <= estop_window_ms {
            push_unique_node(nodes, c.node)
            end_ms = c.end_ms
            suffix = " → \{c.node} 触发急停"
            break
          }
        }
        chains.push({
          pattern: "power_to_actuator",
          title: "电源异常关联底盘/电机故障",
          summary: "\{a.node} (battery_power) → \{b.node} (actuator)\{suffix}",
          remediation: "检查电池电压压降、BMS 过流保护阈值与电机驱动器母线供电接线。",
          start_ms: a.start_ms,
          end_ms,
          involved_nodes: nodes,
        })
        break
      }
    }
  }

  // 3. Subsystem fault -> EmergencyStop
  for i in 0..<incidents.length() {
    let a = incidents[i]
    if a.category != Actuator &&
      a.category != Sensor &&
      a.category != Communication &&
      a.category != Lidar {
      continue
    }
    for j in (i + 1)..<incidents.length() {
      let b = incidents[j]
      if b.category == EmergencyStop &&
        b.start_ms >= a.start_ms &&
        b.start_ms - a.end_ms <= estop_window_ms {
        let nodes : Array[String] = []
        push_unique_node(nodes, a.node)
        push_unique_node(nodes, b.node)
        chains.push({
          pattern: "subsystem_to_estop",
          title: "子系统故障触发安全急停",
          summary: "\{a.node} (\{a.category.id()}) → \{b.node} (emergency_stop)",
          remediation: "先排查上游子系统故障根因（机械卡阻/过流/通信看门狗超时），再复位安全继电器。",
          start_ms: a.start_ms,
          end_ms: b.end_ms,
          involved_nodes: nodes,
        })
        break
      }
    }
  }

  // 4. Communication/DDS disruption -> Navigation / Actuator / Localization failure
  for i in 0..<incidents.length() {
    let a = incidents[i]
    if a.category != Communication {
      continue
    }
    for j in (i + 1)..<incidents.length() {
      let b = incidents[j]
      if (
          b.category == Navigation ||
          b.category == Actuator ||
          b.category == LocalizationTf
        ) &&
        b.start_ms >= a.start_ms &&
        b.start_ms - a.end_ms <= corr_window_ms {
        let nodes : Array[String] = []
        push_unique_node(nodes, a.node)
        push_unique_node(nodes, b.node)
        chains.push({
          pattern: "comm_to_subsystem",
          title: "通信/DDS 异常波及下游子系统",
          summary: "\{a.node} (communication) → \{b.node} (\{b.category.id()})",
          remediation: "检查 ROS 2 RMW/DDS QoS 匹配、网络丢包、CAN/串口波特率及工控机网卡负载。",
          start_ms: a.start_ms,
          end_ms: b.end_ms,
          involved_nodes: nodes,
        })
        break
      }
    }
  }

  // 5. Severe fault immediately preceding a SilenceGap (crash / power-cut / reboot)
  for gap in silence_gaps {
    let mut best : Incident? = None
    for inc in incidents {
      if inc.max_level.severity() >= Error.severity() &&
        inc.end_ms <= gap.start_ms &&
        gap.start_ms - inc.end_ms <= silence_lead_ms {
        best = Some(inc)
      }
    }
    match best {
      Some(inc) =>
        chains.push({
          pattern: "fault_before_silence",
          title: "严重故障后系统失联/静默",
          summary: "\{inc.node} (\{inc.max_level.name()} \{inc.category.id()}) 后出现 \{format_duration_s(gap.duration_ms)} 静默断档",
          remediation: "检查系统 dmesg / core dump、电源是否瞬断复位，并核实进程看门狗重启记录。",
          start_ms: inc.start_ms,
          end_ms: gap.end_ms,
          involved_nodes: [inc.node],
        })
      None => ()
    }
  }

  chains.sort_by((a, b) => a.start_ms.compare(b.start_ms))
  chains
}
