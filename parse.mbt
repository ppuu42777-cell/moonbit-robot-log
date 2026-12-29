///|
/// Parsing ROS 2 log text into structured entries.
///
/// Supported line shapes (ANSI color escape codes are stripped automatically):
///
/// 1. rcl default:        `[INFO] [1797933600.123456789] [node_name]: message`
/// 2. ros2 launch:        `[node_name-1] [INFO] [1797933600.123] [node_name]: message`
/// 3. launch.log epoch:   `1797933600.1234567 [INFO] [launch]: message`
/// 4. ISO-8601 timestamp: `[2026-12-22T18:00:00.250+08:00] [ERROR] [node_name]: message`
///                        or unbracketed `2026-12-22 10:00:00,250 [WARN] [node_name]: message`
/// 5. `/rosout` JSONL:    `{"sec": 1797933600, "nanosec": 123000000, "level": 40, "name": "n", "msg": "..."}`
/// 6. The `:` after the node bracket is optional.

///|
fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
/// Strip an optional leading UTF-8 BOM (`\u{FEFF}`) common in Windows-saved files.
fn strip_bom(text : String) -> String {
  if text.has_prefix("\u{feff}") {
    text[1:].to_owned()
  } else {
    text
  }
}

///|
/// Strip ANSI CSI escape sequences (e.g. `\u001b[33m`, `\u001b[0m`) emitted by
/// `RCUTILS_COLORIZED_OUTPUT=1`, `ros2 launch`, or terminal log capture tools.
pub fn strip_ansi(text : String) -> String {
  if !text.contains("\u{1b}") {
    return text
  }
  let sb = StringBuilder()
  let mut i = 0
  let mut seg_start = 0
  let n = text.length()
  while i < n {
    let cu = text[i]
    if cu == 0x1b && i + 1 < n && text[i + 1] == '['.to_int().to_uint16() {
      if i > seg_start {
        sb.write_string(text[seg_start:i].to_owned())
      }
      i = i + 2
      while i < n {
        let b = text[i].to_int()
        i = i + 1
        if b >= 0x40 && b <= 0x7e {
          break
        }
      }
      seg_start = i
    } else {
      i = i + 1
    }
  }
  if n > seg_start {
    sb.write_string(text[seg_start:n].to_owned())
  }
  sb.to_string()
}

///|
/// Parse an unsigned decimal integer with `Int64` overflow protection.
fn parse_uint(text : String) -> Int64? {
  if text.is_empty() {
    return None
  }
  let max_i64 = 9223372036854775807L
  let mut value : Int64 = 0L
  for c in text {
    if !is_digit(c) {
      return None
    }
    let digit = (c.to_int() - '0'.to_int()).to_int64()
    if value > (max_i64 - digit) / 10L {
      return None
    }
    value = value * 10L + digit
  }
  Some(value)
}

///|
/// Parse a fractional-second digit string into `(milliseconds, sub_ms_nanoseconds)`.
/// Pads or truncates cleanly to 9 digits (nanosecond precision).
fn parse_frac_ms_ns(frac : String) -> (Int64, Int32)? {
  if frac.is_empty() || !frac.all(is_digit) {
    return None
  }
  let padded = if frac.length() >= 9 {
    frac[0:9].to_owned()
  } else {
    frac + String::make(9 - frac.length(), '0')
  }
  guard parse_uint(padded[0:3].to_owned()) is Some(ms) else { return None }
  guard parse_uint(padded[3:9].to_owned()) is Some(ns) else { return None }
  Some((ms, ns.to_int()))
}

///|
/// Parse an epoch timestamp like `1797933600.123456789` into `(epoch_ms, sub_ms_ns)`.
fn parse_epoch_precise(text : String) -> (Int64, Int32)? {
  let trimmed = text.trim().to_owned()
  match trimmed.split_once(".") {
    Some((sec_view, frac_view)) => {
      guard parse_uint(sec_view.to_owned()) is Some(sec) else { return None }
      if sec > 9223372036854774L {
        return None
      }
      guard parse_frac_ms_ns(frac_view.to_owned()) is Some((ms, ns)) else {
        return None
      }
      Some((sec * 1000L + ms, ns))
    }
    None => {
      guard parse_uint(trimmed) is Some(sec) else { return None }
      if sec > 9223372036854775L {
        return None
      }
      Some((sec * 1000L, 0))
    }
  }
}

///|
/// Days since 1970-01-01 for a civil date (Howard Hinnant's algorithm).
fn days_from_civil(year : Int64, month : Int64, day : Int64) -> Int64 {
  let y = if month <= 2L { year - 1L } else { year }
  let era = (if y >= 0L { y } else { y - 399L }) / 400L
  let yoe = y - era * 400L
  let mp = if month > 2L { month - 3L } else { month + 9L }
  let doy = (153L * mp + 2L) / 5L + day - 1L
  let doe = yoe * 365L + yoe / 4L - yoe / 100L + doy
  era * 146097L + doe - 719468L
}

///|
/// Return true when `year` is a Gregorian leap year.
fn is_leap_year(year : Int64) -> Bool {
  (year % 4L == 0L && year % 100L != 0L) || year % 400L == 0L
}

///|
/// Valid day count for a Gregorian `(year, month)`.
fn days_in_month(year : Int64, month : Int64) -> Int64 {
  match month {
    1L | 3L | 5L | 7L | 8L | 10L | 12L => 31L
    4L | 6L | 9L | 11L => 30L
    2L => if is_leap_year(year) { 29L } else { 28L }
    _ => 0L
  }
}

///|
/// Parse an optional ISO-8601 timezone suffix (`Z`, `z`, `+HH:MM`, `-HH:MM`,
/// `+HHMM`, `-HHMM`, `+HH`, `-HH`) into an offset in milliseconds from UTC.
/// Empty string returns `Some(0L)` (bare timestamp treated as UTC).
fn parse_tz_offset_ms(suffix : String) -> Int64? {
  if suffix.is_empty() || suffix == "Z" || suffix == "z" {
    return Some(0L)
  }
  let sign : Int64 = if suffix.has_prefix("+") {
    1L
  } else if suffix.has_prefix("-") {
    -1L
  } else {
    return None
  }
  let body = suffix[1:].to_owned()
  let (h_str, m_str) = if body.length() == 5 &&
    body[2] == ':'.to_int().to_uint16() {
    (body[0:2].to_owned(), body[3:5].to_owned())
  } else if body.length() == 4 {
    (body[0:2].to_owned(), body[2:4].to_owned())
  } else if body.length() == 2 {
    (body, "00")
  } else {
    return None
  }
  guard parse_uint(h_str) is Some(hours) else { return None }
  guard parse_uint(m_str) is Some(minutes) else { return None }
  if hours > 23L || minutes > 59L {
    return None
  }
  Some(sign * (hours * 60L + minutes) * 60000L)
}

///|
/// Parse `YYYY-MM-DD[T| ]HH:MM:SS[.|,frac][Z|±HH[:MM]]` into `(utc_ms, sub_ms_ns)`.
/// Bare timestamps without a timezone designator default to UTC.
fn parse_iso_precise(text : String) -> (Int64, Int32)? {
  let t = text.trim().to_owned()
  // Fixed prefix: 0123456789012345678
  //               YYYY-MM-DD HH:MM:SS
  if t.length() < 19 {
    return None
  }
  if t[4] != '-'.to_int().to_uint16() || t[7] != '-'.to_int().to_uint16() {
    return None
  }
  let sep = t[10]
  if sep != ' '.to_int().to_uint16() && sep != 'T'.to_int().to_uint16() {
    return None
  }
  if t[13] != ':'.to_int().to_uint16() || t[16] != ':'.to_int().to_uint16() {
    return None
  }
  guard parse_uint(t[0:4].to_owned()) is Some(year) else { return None }
  guard parse_uint(t[5:7].to_owned()) is Some(month) else { return None }
  guard parse_uint(t[8:10].to_owned()) is Some(day) else { return None }
  guard parse_uint(t[11:13].to_owned()) is Some(hour) else { return None }
  guard parse_uint(t[14:16].to_owned()) is Some(minute) else { return None }
  guard parse_uint(t[17:19].to_owned()) is Some(second) else { return None }
  let max_day = days_in_month(year, month)
  if month < 1L ||
    month > 12L ||
    day < 1L ||
    day > max_day ||
    hour > 23L ||
    minute > 59L ||
    second > 60L {
    return None
  }
  let mut ms : Int64 = 0L
  let mut sub_ns : Int32 = 0
  let mut pos = 19
  if pos < t.length() &&
    (t[pos] == '.'.to_int().to_uint16() || t[pos] == ','.to_int().to_uint16()) {
    pos = pos + 1
    let frac_start = pos
    while pos < t.length() &&
          t[pos] >= '0'.to_int().to_uint16() &&
          t[pos] <= '9'.to_int().to_uint16() {
      pos = pos + 1
    }
    let frac = t[frac_start:pos].to_owned()
    guard parse_frac_ms_ns(frac) is Some((parsed_ms, parsed_ns)) else {
      return None
    }
    ms = parsed_ms
    sub_ns = parsed_ns
  }
  let tz_suffix = if pos < t.length() { t[pos:].to_owned() } else { "" }
  guard parse_tz_offset_ms(tz_suffix) is Some(tz_offset_ms) else { return None }
  let days = days_from_civil(year, month, day)
  let local_ms = ((days * 24L + hour) * 60L + minute) * 60000L +
    second * 1000L +
    ms
  Some((local_ms - tz_offset_ms, sub_ns))
}

///|
/// Parse either timestamp spelling (epoch seconds or ISO) with nanosecond precision.
fn parse_timestamp_precise(token : String) -> (Int64, Int32)? {
  match parse_epoch_precise(token) {
    Some(pair) => Some(pair)
    None => parse_iso_precise(token)
  }
}

///|
/// Split off a leading `[...]` group.
/// Returns `(inside, rest)` where `rest` is trimmed of leading spaces.
fn take_bracket(line : String) -> (String, String)? {
  let t = line.trim_start().to_owned()
  if !t.has_prefix("[") {
    return None
  }
  guard t.find("]") is Some(close) else { return None }
  let inside = t[1:close].to_owned()
  let rest = t[close + 1:].to_owned().trim_start().to_owned()
  Some((inside, rest))
}

///|
/// Try parsing an unbracketed leading timestamp before `[LEVEL] [node]: msg`
/// (covers `~/.ros/log/*/launch.log` and Python `rclpy` logging formats).
fn take_bare_timestamp(line : String) -> ((Int64, Int32), String)? {
  let t = line.trim_start().to_owned()
  if t.is_empty() || t.has_prefix("[") {
    return None
  }
  guard t.find("[") is Some(open_idx) else { return None }
  if open_idx == 0 {
    return None
  }
  let prefix = t[0:open_idx].to_owned().trim().to_owned()
  guard parse_timestamp_precise(prefix) is Some(ts_pair) else { return None }
  Some((ts_pair, t[open_idx:].to_owned()))
}

///|
/// Parse one log line with custom classification rules checked before built-ins.
pub fn parse_line_with_rules(
  line : String,
  line_no : Int32,
  custom_rules : Array[ClassificationRule],
) -> LogEntry? {
  let clean = strip_ansi(strip_bom(line))
  let trimmed_start = clean.trim_start().to_owned()
  if trimmed_start.has_prefix("{") {
    return parse_rosout_json_line(trimmed_start, line_no, custom_rules)
  }
  // Unbracketed timestamp format: `1797933600.123 [INFO] [node]: msg`
  // or `2026-12-26 10:00:01,250 [WARN] [node]: msg`
  match take_bare_timestamp(trimmed_start) {
    Some(((timestamp_ms, sub_ms_ns), after_ts)) => {
      guard take_bracket(after_ts) is Some((level_token, after_lv)) else {
        return None
      }
      guard parse_level(level_token) is Some(level) else { return None }
      guard take_bracket(after_lv) is Some((node, message_raw)) else {
        return None
      }
      let trimmed_node = node.trim().to_owned()
      if trimmed_node.is_empty() {
        return None
      }
      let message = if message_raw.has_prefix(":") {
        message_raw[1:].to_owned().trim_start().to_owned()
      } else {
        message_raw
      }
      return Some({
        line_no,
        timestamp_ms,
        sub_ms_ns,
        level,
        node: trimmed_node,
        message,
        category: classify_with_rules(message, custom_rules),
      })
    }
    None => ()
  }
  guard take_bracket(trimmed_start) is Some((first, rest1)) else { return None }
  // ros2 launch prefix: [process-1] [INFO] [ts] [node]: msg
  let (head, rest) = if parse_level(first) is None &&
    parse_timestamp_precise(first) is None {
    guard take_bracket(rest1) is Some(pair) else { return None }
    pair
  } else {
    (first, rest1)
  }
  // Two header orders: [LEVEL] [ts] ... and [ts] [LEVEL] ...
  let (level, timestamp_ms, sub_ms_ns, after_ts) = match parse_level(head) {
    Some(level) => {
      guard take_bracket(rest) is Some((ts_token, rest2)) else { return None }
      guard parse_timestamp_precise(ts_token) is Some((ts, ns)) else {
        return None
      }
      (level, ts, ns, rest2)
    }
    None => {
      guard parse_timestamp_precise(head) is Some((ts, ns)) else { return None }
      guard take_bracket(rest) is Some((level_token, rest2)) else {
        return None
      }
      guard parse_level(level_token) is Some(level) else { return None }
      (level, ts, ns, rest2)
    }
  }
  guard take_bracket(after_ts) is Some((node, message_raw)) else { return None }
  let trimmed_node = node.trim().to_owned()
  if trimmed_node.is_empty() {
    return None
  }
  let message = if message_raw.has_prefix(":") {
    message_raw[1:].to_owned().trim_start().to_owned()
  } else {
    message_raw
  }
  Some({
    line_no,
    timestamp_ms,
    sub_ms_ns,
    level,
    node: trimmed_node,
    message,
    category: classify_with_rules(message, custom_rules),
  })
}

///|
/// Parse one log line. `None` means "not a log header line".
pub fn parse_line(line : String, line_no : Int32) -> LogEntry? {
  parse_line_with_rules(line, line_no, [])
}

///|
fn compare_entries(a : LogEntry, b : LogEntry) -> Int32 {
  let by_ts = a.timestamp_ms.compare(b.timestamp_ms)
  if by_ts != 0 {
    return by_ts
  }
  let by_ns = a.sub_ms_ns.compare(b.sub_ms_ns)
  if by_ns != 0 {
    return by_ns
  }
  a.line_no.compare(b.line_no)
}

///|
/// Parse a whole log text using custom classification rules before built-ins.
/// Automatically detects `ros2 topic echo /rosout` multi-document YAML streams.
pub fn parse_log_with_rules(
  text : String,
  custom_rules : Array[ClassificationRule],
) -> ParseResult {
  let clean_text = strip_bom(text)
  if clean_text.is_empty() {
    return {
      entries: [],
      total_lines: 0,
      unparsed_lines: [],
      continuation_lines: 0,
      clock_anomalies: [],
    }
  }
  if looks_like_rosout_yaml(clean_text) {
    return parse_rosout_yaml_stream_with_rules(clean_text, custom_rules)
  }
  let entries : Array[LogEntry] = []
  let unparsed : Array[String] = []
  let clock_anomalies : Array[ClockAnomaly] = []
  let mut total_lines = 0
  let mut continuation_lines = 0
  let mut prev_ms : Int64? = None
  for raw_line in clean_text.split("\n") {
    total_lines = total_lines + 1
    let mut line = raw_line.to_owned()
    if line.has_suffix("\r") {
      line = line[:line.length() - 1].to_owned()
    }
    if line.trim().is_empty() {
      continue
    }
    match parse_line_with_rules(line, total_lines, custom_rules) {
      Some(entry) => {
        match prev_ms {
          Some(p) => {
            let delta = entry.timestamp_ms - p
            if delta < -5000L {
              clock_anomalies.push({
                line_no: entry.line_no,
                node: entry.node,
                prev_ms: p,
                curr_ms: entry.timestamp_ms,
                delta_ms: delta,
                kind: "backward_jump",
              })
            } else if delta > 3600000L {
              clock_anomalies.push({
                line_no: entry.line_no,
                node: entry.node,
                prev_ms: p,
                curr_ms: entry.timestamp_ms,
                delta_ms: delta,
                kind: "forward_jump",
              })
            }
          }
          None => ()
        }
        prev_ms = Some(entry.timestamp_ms)
        entries.push(entry)
      }
      None =>
        if entries.is_empty() {
          unparsed.push(strip_ansi(line))
        } else {
          // Continuation of the previous entry (stack trace etc.).
          let clean_cont = strip_ansi(line)
          let last = entries[entries.length() - 1]
          let updated_cat = if last.category == Unknown {
            classify_with_rules(clean_cont, custom_rules)
          } else {
            last.category
          }
          entries[entries.length() - 1] = {
            ..last,
            message: last.message + "\n" + clean_cont,
            category: updated_cat,
          }
          continuation_lines = continuation_lines + 1
        }
    }
  }
  // A trailing newline produces one phantom empty line; do not count it.
  if clean_text.has_suffix("\n") && total_lines > 0 {
    total_lines = total_lines - 1
  }
  entries.sort_by(compare_entries)
  {
    entries,
    total_lines,
    unparsed_lines: unparsed,
    continuation_lines,
    clock_anomalies,
  }
}

///|
/// Parse a whole log text. Entries come back sorted by timestamp
/// (ties broken by nanosecond fraction, then source line number), so
/// out-of-order lines from merged multi-process logs still form a correct timeline.
pub fn parse_log(text : String) -> ParseResult {
  parse_log_with_rules(text, [])
}

///|
/// Parse and merge multiple log texts with custom classification rules.
pub fn parse_logs_with_rules(
  texts : Array[String],
  custom_rules : Array[ClassificationRule],
) -> ParseResult {
  let entries : Array[LogEntry] = []
  let unparsed : Array[String] = []
  let clock_anomalies : Array[ClockAnomaly] = []
  let mut total_lines = 0
  let mut continuation_lines = 0
  for text in texts {
    let part = parse_log_with_rules(text, custom_rules)
    total_lines = total_lines + part.total_lines
    continuation_lines = continuation_lines + part.continuation_lines
    for line in part.unparsed_lines {
      unparsed.push(line)
    }
    for anomaly in part.clock_anomalies {
      clock_anomalies.push(anomaly)
    }
    for entry in part.entries {
      entries.push(entry)
    }
  }
  entries.sort_by(compare_entries)
  {
    entries,
    total_lines,
    unparsed_lines: unparsed,
    continuation_lines,
    clock_anomalies,
  }
}

///|
/// Parse and chronologically merge multiple independent log texts.
pub fn parse_logs(texts : Array[String]) -> ParseResult {
  parse_logs_with_rules(texts, [])
}
