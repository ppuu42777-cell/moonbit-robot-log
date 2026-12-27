///|
/// Analysis stage: turn sorted entries into incidents, silence gaps,
/// per-node statistics and category counts. Pure functions only —
/// no IO — so every rule is unit-testable.

///|
fn is_fault(entry : LogEntry) -> Bool {
  entry.level.severity() >= Warn.severity()
}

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
/// Merge fault entries into incidents. Two faults merge when they share
/// node + category and are at most `merge_window_ms` apart; this collapses
/// the classic "same error printed 200 times" flood into one incident.
fn merge_incidents(
  faults : Array[LogEntry],
  options : Options,
) -> Array[IncidentAcc] {
  let accs : Array[IncidentAcc] = []
  for fault in faults {
    let mut merged = false
    // Search from the newest incident backwards: faults are chronological,
    // so the matching open incident is almost always near the end.
    let mut i = accs.length() - 1
    while i >= 0 && !merged {
      let acc = accs[i]
      if acc.node == fault.node &&
        acc.category == fault.category &&
        fault.timestamp_ms - acc.end_ms <= options.merge_window_ms {
        acc.end_ms = fault.timestamp_ms
        acc.count = acc.count + 1
        if fault.level.severity() > acc.max_level.severity() {
          acc.max_level = fault.level
        }
        merged = true
      }
      i = i - 1
    }
    if !merged {
      accs.push({
        node: fault.node,
        category: fault.category,
        start_ms: fault.timestamp_ms,
        end_ms: fault.timestamp_ms,
        count: 1,
        max_level: fault.level,
        first_message: fault.message,
      })
    }
  }
  accs.sort_by((a, b) => a.start_ms.compare(b.start_ms))
  accs
}

///|
/// A node is considered recovered when it logs INFO or below after the
/// incident's last fault. Returns milliseconds until that entry.
fn find_recovery(
  entries : Array[LogEntry],
  node : String,
  after_ms : Int64,
) -> Int64? {
  for entry in entries {
    if entry.timestamp_ms > after_ms &&
      entry.node == node &&
      entry.level.severity() <= Info.severity() {
      return Some(entry.timestamp_ms - after_ms)
    }
  }
  None
}

///|
fn build_node_stats(entries : Array[LogEntry]) -> Array[NodeStats] {
  let stats : Array[NodeStats] = []
  for entry in entries {
    let mut index = -1
    for i in 0..<stats.length() {
      if stats[i].node == entry.node {
        index = i
        break
      }
    }
    if index < 0 {
      stats.push({
        node: entry.node,
        total: 0,
        warn: 0,
        error: 0,
        fatal: 0,
        first_ms: entry.timestamp_ms,
        last_ms: entry.timestamp_ms,
      })
      index = stats.length() - 1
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
  for fault in faults {
    let mut found = false
    for i in 0..<counts.length() {
      if counts[i].0 == fault.category {
        counts[i] = (fault.category, counts[i].1 + 1)
        found = true
        break
      }
    }
    if !found {
      counts.push((fault.category, 1))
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
/// Analyze parsed entries with explicit thresholds.
pub fn analyze_with(parsed : ParseResult, options : Options) -> Report {
  let entries = parsed.entries
  let faults = entries.filter(is_fault)
  let incidents = merge_incidents(faults, options).map(acc => {
    let recovery = find_recovery(entries, acc.node, acc.end_ms)
    {
      node: acc.node,
      category: acc.category,
      start_ms: acc.start_ms,
      end_ms: acc.end_ms,
      count: acc.count,
      max_level: acc.max_level,
      first_message: acc.first_message,
      burst: acc.count >= options.burst_min_count,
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
    debug_count: entries.filter(e => e.level == Debug).length(),
    info_count: entries.filter(e => e.level == Info).length(),
    warn_count: entries.filter(e => e.level == Warn).length(),
    error_count: entries.filter(e => e.level == Error).length(),
    fatal_count: entries.filter(e => e.level == Fatal).length(),
    faults,
    incidents,
    silence_gaps: gaps,
    node_stats: build_node_stats(entries),
    category_counts: build_category_counts(faults),
    time_buckets: build_time_buckets(entries, 60000L),
    fault_chains: detect_fault_chains(incidents, gaps),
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
