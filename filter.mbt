///|
/// Entry filtering helpers for focused subsystem / time-window triage.

///|
fn matches_node(node : String, allow : Array[String]) -> Bool {
  if allow.is_empty() {
    return true
  }
  for target in allow {
    if node == target {
      return true
    }
  }
  false
}

///|
fn matches_category(cat : Category, allow : Array[Category]) -> Bool {
  if allow.is_empty() {
    return true
  }
  for target in allow {
    if cat == target {
      return true
    }
  }
  false
}

///|
/// Filter parsed log entries by node, category, minimum severity, and
/// relative offset window (measured from the earliest entry in `parsed`).
pub fn filter_parsed(parsed : ParseResult, filter : Filter) -> ParseResult {
  if parsed.entries.is_empty() {
    return parsed
  }
  let base_ms = parsed.entries[0].timestamp_ms
  let kept : Array[LogEntry] = []
  for entry in parsed.entries {
    if !matches_node(entry.node, filter.nodes) {
      continue
    }
    if !matches_category(entry.category, filter.categories) {
      continue
    }
    match filter.min_level {
      Some(min_lv) => if entry.level.severity() < min_lv.severity() { continue }
      None => ()
    }
    let offset = entry.timestamp_ms - base_ms
    match filter.from_offset_ms {
      Some(from_ms) => if offset < from_ms { continue }
      None => ()
    }
    match filter.to_offset_ms {
      Some(to_ms) => if offset > to_ms { continue }
      None => ()
    }
    kept.push(entry)
  }
  let kept_anomalies : Array[ClockAnomaly] = []
  for anomaly in parsed.clock_anomalies {
    if !matches_node(anomaly.node, filter.nodes) {
      continue
    }
    let offset = anomaly.curr_ms - base_ms
    match filter.from_offset_ms {
      Some(from_ms) => if offset < from_ms { continue }
      None => ()
    }
    match filter.to_offset_ms {
      Some(to_ms) => if offset > to_ms { continue }
      None => ()
    }
    kept_anomalies.push(anomaly)
  }
  {
    entries: kept,
    total_lines: parsed.total_lines,
    unparsed_lines: parsed.unparsed_lines,
    continuation_lines: parsed.continuation_lines,
    clock_anomalies: kept_anomalies,
  }
}

///|
/// Apply `filter` to `parsed` and analyze with `options`.
pub fn analyze_filtered(
  parsed : ParseResult,
  options : Options,
  filter : Filter,
) -> Report {
  analyze_with(filter_parsed(parsed, filter), options)
}
