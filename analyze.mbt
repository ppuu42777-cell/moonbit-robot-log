///|
/// Analysis stage: turn sorted entries into incidents, silence gaps,
/// per-node statistics and category counts. Pure functions only —
/// no IO — so every rule is unit-testable.

///|
/// Mutable accumulator used while merging incidents.
priv struct IncidentAcc {
  node : String
  category : Category
  start_ms : Int64
  mut end_ms : Int64
  mut count : Int32
  mut max_level : Level
  first_message : String
}

///|
/// Merge fault entries into incidents in O(N) time using a `(node, category)`
/// index map. Two faults merge when they share node + category and are at most
/// `merge_window_ms` apart.
fn merge_incidents(
  faults : Array[LogEntry],
  options : Options,
) -> Array[IncidentAcc] {
  let accs : Array[IncidentAcc] = []
  let open_by_key : Map[String, Int32] = Map([])
  for fault in faults {
    let key = "\{fault.node}\u{0}\{fault.category.id()}"
    let mut merged = false
    match open_by_key.get(key) {
      Some(idx) => {
        let acc = accs[idx]
        if fault.timestamp_ms - acc.end_ms <= options.merge_window_ms {
          acc.end_ms = fault.timestamp_ms
          acc.count = acc.count + 1
          if fault.level.severity() > acc.max_level.severity() {
            acc.max_level = fault.level
          }
          merged = true
        }
      }
      None => ()
    }
    if !merged {
      let idx = accs.length()
      accs.push({
        node: fault.node,
        category: fault.category,
        start_ms: fault.timestamp_ms,
        end_ms: fault.timestamp_ms,
        count: 1,
        max_level: fault.level,
        first_message: fault.message,
      })
      open_by_key[key] = idx
    }
  }
  accs.sort_by((a, b) => a.start_ms.compare(b.start_ms))
  accs
}

///|
/// Build a per-node sorted timestamp index of recovery-eligible (`INFO` / `DEBUG`)
/// entries in O(N), enabling O(log K) binary search recovery lookups.
fn build_recovery_index(entries : Array[LogEntry]) -> Map[String, Array[Int64]] {
  let index : Map[String, Array[Int64]] = Map([])
  for entry in entries {
    if entry.level.severity() <= Info.severity() {
      match index.get(entry.node) {
        Some(ts_list) => ts_list.push(entry.timestamp_ms)
        None => index[entry.node] = [entry.timestamp_ms]
      }
    }
  }
  index
}

///|
/// Find the earliest `INFO`/`DEBUG` entry strictly after `after_ms` for `node`
/// via binary search on the pre-indexed sorted timestamp array.
fn find_recovery_indexed(
  index : Map[String, Array[Int64]],
  node : String,
  after_ms : Int64,
) -> Int64? {
  guard index.get(node) is Some(ts_list) else { return None }
  let mut lo = 0
  let mut hi = ts_list.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if ts_list[mid] <= after_ms {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  if lo < ts_list.length() {
    Some(ts_list[lo] - after_ms)
  } else {
    None
  }
}

///|
fn build_node_stats(entries : Array[LogEntry]) -> Array[NodeStats] {
  let stats : Array[NodeStats] = []
  let idx_by_node : Map[String, Int32] = Map([])
  for entry in entries {
    let index = match idx_by_node.get(entry.node) {
      Some(i) => i
      None => {
        let i = stats.length()
        stats.push({
          node: entry.node,
          total: 0,
          warn: 0,
          error: 0,
          fatal: 0,
          first_ms: entry.timestamp_ms,
          last_ms: entry.timestamp_ms,
        })
        idx_by_node[entry.node] = i
        i
      }
    }
    let s = stats[index]
    stats[index] = {
      node: s.node,
      total: s.total + 1,
      warn: s.warn + (if entry.level == Warn { 1 } else { 0 }),
      error: s.error + (if entry.level == Error { 1 } else { 0 }),
      fatal: s.fatal + (if entry.level == Fatal { 1 } else { 0 }),
      first_ms: if entry.timestamp_ms < s.first_ms {
        entry.timestamp_ms
      } else {
        s.first_ms
      },
      last_ms: if entry.timestamp_ms > s.last_ms {
        entry.timestamp_ms
      } else {
        s.last_ms
      },
    }
  }
  // Most faults first; ties broken by node name for stable output.
  stats.sort_by((a, b) => {
    let fa = a.warn + a.error + a.fatal
    let fb = b.warn + b.error + b.fatal
    if fa != fb {
      fb.compare(fa)
    } else {
      a.node.compare(b.node)
    }
  })
  stats
}

///|
fn build_category_counts(faults : Array[LogEntry]) -> Array[(Category, Int32)] {
  let counts : Array[(Category, Int32)] = []
  let idx_by_cat : Map[String, Int32] = Map([])
  for fault in faults {
    let key = fault.category.id()
    match idx_by_cat.get(key) {
      Some(i) => counts[i] = (fault.category, counts[i].1 + 1)
      None => {
        idx_by_cat[key] = counts.length()
        counts.push((fault.category, 1))
      }
    }
  }
  counts.sort_by((a, b) => {
    if a.1 != b.1 {
      b.1.compare(a.1)
    } else {
      a.0.id().compare(b.0.id())
    }
  })
  counts
}

///|
/// Detect nodes that went silent for longer than `silence_threshold_ms` before
/// the end of the log while at least one other node remained active.
fn detect_node_dropouts(
  entries : Array[LogEntry],
  silence_threshold_ms : Int64,
) -> Array[NodeDropout] {
  if entries.length() < 2 {
    return []
  }
  let log_end_ms = entries[entries.length() - 1].timestamp_ms
  let last_entry_by_node : Map[String, LogEntry] = Map([])
  for entry in entries {
    last_entry_by_node[entry.node] = entry
  }
  if last_entry_by_node.length() < 2 {
    return []
  }
  let dropouts : Array[NodeDropout] = []
  last_entry_by_node.each((node, last) => {
    let silent_for = log_end_ms - last.timestamp_ms
    if silent_for > silence_threshold_ms {
      dropouts.push({
        node,
        last_seen_ms: last.timestamp_ms,
        log_end_ms,
        silent_for_ms: silent_for,
        last_level: last.level,
        last_category: last.category,
      })
    }
  })
  dropouts.sort_by((a, b) => {
    let by_dur = b.silent_for_ms.compare(a.silent_for_ms)
    if by_dur != 0 {
      by_dur
    } else {
      a.node.compare(b.node)
    }
  })
  dropouts
}

///|
/// Compute a deterministic 0..100 stability health score.
/// Penalties: FATAL (-25 each, cap 50), ERROR incident (-8 each, cap 32),
/// WARN incident (-3 each, cap 15), unrecovered incident (-5 each, cap 20),
/// burst (-4 each, cap 12), silence gap (-10 each, cap 20),
/// node dropout (-6 each, cap 18), clock anomaly (-5 each, cap 10).
fn compute_health_score(
  fatal_count : Int32,
  incidents : Array[Incident],
  silence_gaps : Array[SilenceGap],
  node_dropouts : Array[NodeDropout],
  clock_anomalies : Array[ClockAnomaly],
) -> Int32 {
  let clamp_mul = fn(count : Int32, weight : Int32, cap : Int32) -> Int32 {
    if count <= 0 {
      return 0
    }
    let prod = count.to_int64() * weight.to_int64()
    if prod >= cap.to_int64() {
      cap
    } else {
      prod.to_int()
    }
  }
  let mut err_inc = 0
  let mut warn_inc = 0
  let mut unrecovered = 0
  let mut bursts = 0
  for inc in incidents {
    match inc.max_level {
      Error => err_inc = err_inc + 1
      Warn => warn_inc = warn_inc + 1
      _ => ()
    }
    if !inc.recovered {
      unrecovered = unrecovered + 1
    }
    if inc.burst {
      bursts = bursts + 1
    }
  }
  let penalty = clamp_mul(fatal_count, 25, 50) +
    clamp_mul(err_inc, 8, 32) +
    clamp_mul(warn_inc, 3, 15) +
    clamp_mul(unrecovered, 5, 20) +
    clamp_mul(bursts, 4, 12) +
    clamp_mul(silence_gaps.length(), 10, 20) +
    clamp_mul(node_dropouts.length(), 6, 18) +
    clamp_mul(clock_anomalies.length(), 5, 10)
  if penalty >= 100 {
    0
  } else {
    100 - penalty
  }
}

///|
/// Analyze parsed entries with explicit thresholds.
pub fn analyze_with(parsed : ParseResult, options : Options) -> Report {
  let entries = parsed.entries
  let mut debug_count = 0
  let mut info_count = 0
  let mut warn_count = 0
  let mut error_count = 0
  let mut fatal_count = 0
  let faults : Array[LogEntry] = []
  for entry in entries {
    match entry.level {
      Debug => debug_count = debug_count + 1
      Info => info_count = info_count + 1
      Warn => {
        warn_count = warn_count + 1
        faults.push(entry)
      }
      Error => {
        error_count = error_count + 1
        faults.push(entry)
      }
      Fatal => {
        fatal_count = fatal_count + 1
        faults.push(entry)
      }
    }
  }
  let burst_min = if options.burst_min_count >= 1 {
    options.burst_min_count
  } else {
    1
  }
  let recovery_index = build_recovery_index(entries)
  let incidents = merge_incidents(faults, options).map(acc => {
    let recovery = find_recovery_indexed(recovery_index, acc.node, acc.end_ms)
    {
      node: acc.node,
      category: acc.category,
      start_ms: acc.start_ms,
      end_ms: acc.end_ms,
      count: acc.count,
      max_level: acc.max_level,
      first_message: acc.first_message,
      burst: acc.count >= burst_min,
      recovered: recovery is Some(_),
      recovery_ms: recovery,
    }
  })
  let gaps : Array[SilenceGap] = []
  for i in 1..<entries.length() {
    let gap = entries[i].timestamp_ms - entries[i - 1].timestamp_ms
    if gap > options.silence_threshold_ms {
      gaps.push({
        start_ms: entries[i - 1].timestamp_ms,
        end_ms: entries[i].timestamp_ms,
        duration_ms: gap,
      })
    }
  }
  let start_ms = if entries.is_empty() {
    None
  } else {
    Some(entries[0].timestamp_ms)
  }
  let end_ms = if entries.is_empty() {
    None
  } else {
    Some(entries[entries.length() - 1].timestamp_ms)
  }
  let node_dropouts = detect_node_dropouts(
    entries,
    options.silence_threshold_ms,
  )
  let (bucket_size_ms, time_buckets) = build_adaptive_time_buckets(
    entries, 60000L, 60,
  )
  let fault_chains = detect_fault_chains(incidents, gaps)
  let health_score = compute_health_score(
    fatal_count,
    incidents,
    gaps,
    node_dropouts,
    parsed.clock_anomalies,
  )
  {
    total_entries: entries.length(),
    total_lines: parsed.total_lines,
    unparsed_count: parsed.unparsed_lines.length(),
    continuation_lines: parsed.continuation_lines,
    start_ms,
    end_ms,
    duration_ms: match (start_ms, end_ms) {
      (Some(s), Some(e)) => e - s
      _ => 0L
    },
    merge_window_ms: options.merge_window_ms,
    silence_threshold_ms: options.silence_threshold_ms,
    bucket_size_ms,
    health_score,
    debug_count,
    info_count,
    warn_count,
    error_count,
    fatal_count,
    faults,
    incidents,
    silence_gaps: gaps,
    node_dropouts,
    clock_anomalies: parsed.clock_anomalies,
    node_stats: build_node_stats(entries),
    category_counts: build_category_counts(faults),
    time_buckets,
    fault_chains,
  }
}

///|
/// Analyze with the default thresholds (30 s merge window,
/// 60 s silence threshold, burst = 3+ repeated faults).
pub fn analyze(parsed : ParseResult) -> Report {
  analyze_with(parsed, default_options())
}

///|
/// Convenience pipeline: raw log text -> report.
pub fn analyze_text(text : String) -> Report {
  analyze(parse_log(text))
}
