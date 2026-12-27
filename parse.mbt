///|
/// Parsing ROS 2 log text into structured entries.
///
/// Supported line shapes:
///
/// 1. rcl default:      `[INFO] [1797933600.123456789] [node_name]: message`
/// 2. ros2 launch:      `[node_name-1] [INFO] [1797933600.123] [node_name]: message`
/// 3. ISO timestamp:    `[2026-12-22 10:00:00.250] [ERROR] [node_name]: message`
///                      (`T` separator also accepted, treated as UTC)
/// 4. The `:` after the node bracket is optional.
///
/// Lines that match none of these are treated as continuation lines of the
/// previous entry (stack traces, multi-line messages). If there is no
/// previous entry they are collected as unparsed lines.

///|
fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
/// Parse an unsigned decimal integer; `None` on any non-digit character.
fn parse_uint(text : String) -> Int64? {
  if text.is_empty() {
    return None
  }
  let mut value : Int64 = 0L
  for c in text {
    if !is_digit(c) {
      return None
    }
    value = value * 10L + (c.to_int() - '0'.to_int()).to_int64()
  }
  Some(value)
}

///|
/// Parse an epoch timestamp like `1797933600.123456789` into milliseconds.
/// The fractional part is padded / truncated to millisecond precision.
fn parse_epoch_ms(text : String) -> Int64? {
  let trimmed = text.trim().to_owned()
  match trimmed.split_once(".") {
    Some((sec_view, frac_view)) => {
      guard parse_uint(sec_view.to_owned()) is Some(sec) else { return None }
      let frac = frac_view.to_owned()
      if frac.is_empty() || !frac.all(is_digit) {
        return None
      }
      let padded = if frac.length() >= 3 {
        frac[0:3].to_owned()
      } else {
        frac + String::make(3 - frac.length(), '0')
      }
      guard parse_uint(padded) is Some(ms) else { return None }
      Some(sec * 1000L + ms)
    }
    None => {
      guard parse_uint(trimmed) is Some(sec) else { return None }
      Some(sec * 1000L)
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
/// Parse `YYYY-MM-DD[T| ]HH:MM:SS[.frac][Z|±HH[:MM]]` into UTC epoch ms.
/// Bare timestamps without a timezone designator default to UTC.
fn parse_iso_ms(text : String) -> Int64? {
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
  let mut pos = 19
  if pos < t.length() && t[pos] == '.'.to_int().to_uint16() {
    pos = pos + 1
    let frac_start = pos
    while pos < t.length() &&
          t[pos] >= '0'.to_int().to_uint16() &&
          t[pos] <= '9'.to_int().to_uint16() {
      pos = pos + 1
    }
    let frac = t[frac_start:pos].to_owned()
    if frac.is_empty() {
      return None
    }
    let padded = if frac.length() >= 3 {
      frac[0:3].to_owned()
    } else {
      frac + String::make(3 - frac.length(), '0')
    }
    guard parse_uint(padded) is Some(parsed_ms) else { return None }
    ms = parsed_ms
  }
  let tz_suffix = if pos < t.length() { t[pos:].to_owned() } else { "" }
  guard parse_tz_offset_ms(tz_suffix) is Some(tz_offset_ms) else { return None }
  let days = days_from_civil(year, month, day)
  let local_ms = ((days * 24L + hour) * 60L + minute) * 60000L +
    second * 1000L +
    ms
  Some(local_ms - tz_offset_ms)
}

///|
/// Parse either timestamp spelling (epoch seconds or ISO).
fn parse_timestamp(token : String) -> Int64? {
  match parse_epoch_ms(token) {
    Some(ts) => Some(ts)
    None => parse_iso_ms(token)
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
/// Parse one log line with custom classification rules checked before built-ins.
pub fn parse_line_with_rules(
  line : String,
  line_no : Int32,
  custom_rules : Array[ClassificationRule],
) -> LogEntry? {
  guard take_bracket(line) is Some((first, rest1)) else { return None }
  // ros2 launch prefix: [process-1] [INFO] [ts] [node]: msg
  let (head, rest) = if parse_level(first) is None &&
    parse_epoch_ms(first) is None &&
    parse_iso_ms(first) is None {
    guard take_bracket(rest1) is Some(pair) else { return None }
    pair
  } else {
    (first, rest1)
  }
  // Two header orders: [LEVEL] [ts] ... and [ts] [LEVEL] ...
  let (level, timestamp_ms, after_ts) = match parse_level(head) {
    Some(level) => {
      guard take_bracket(rest) is Some((ts_token, rest2)) else { return None }
      guard parse_timestamp(ts_token) is Some(ts) else { return None }
      (level, ts, rest2)
    }
    None => {
      guard parse_timestamp(head) is Some(ts) else { return None }
      guard take_bracket(rest) is Some((level_token, rest2)) else {
        return None
      }
      guard parse_level(level_token) is Some(level) else { return None }
      (level, ts, rest2)
    }
  }
  guard take_bracket(after_ts) is Some((node, message_raw)) else { return None }
  let message = if message_raw.has_prefix(":") {
    message_raw[1:].to_owned().trim_start().to_owned()
  } else {
    message_raw
  }
  Some({
    line_no,
    timestamp_ms,
    level,
    node: node.trim().to_owned(),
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
/// Parse a whole log text using custom classification rules before built-ins.
pub fn parse_log_with_rules(
  text : String,
  custom_rules : Array[ClassificationRule],
) -> ParseResult {
  let entries : Array[LogEntry] = []
  let unparsed : Array[String] = []
  let mut total_lines = 0
  let mut continuation_lines = 0
  for raw_line in text.split("\n") {
    total_lines = total_lines + 1
    let mut line = raw_line.to_owned()
    if line.has_suffix("\r") {
      line = line[:line.length() - 1].to_owned()
    }
    if line.trim().is_empty() {
      continue
    }
    match parse_line_with_rules(line, total_lines, custom_rules) {
      Some(entry) => entries.push(entry)
      None =>
        if entries.is_empty() {
          unparsed.push(line)
        } else {
          // Continuation of the previous entry (stack trace etc.).
          let last = entries[entries.length() - 1]
          entries[entries.length() - 1] = {
            ..last,
            message: last.message + "\n" + line,
          }
          continuation_lines = continuation_lines + 1
        }
    }
  }
  // A trailing newline produces one phantom empty line; do not count it.
  if text.has_suffix("\n") && total_lines > 0 {
    total_lines = total_lines - 1
  }
  entries.sort_by((a, b) => {
    let by_ts = a.timestamp_ms.compare(b.timestamp_ms)
    if by_ts != 0 {
      by_ts
    } else {
      a.line_no.compare(b.line_no)
    }
  })
  { entries, total_lines, unparsed_lines: unparsed, continuation_lines, }
}

///|
/// Parse a whole log text. Entries come back sorted by timestamp
/// (ties broken by source line number), so out-of-order lines from
/// merged multi-process logs still form a correct timeline.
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
  let mut total_lines = 0
  let mut continuation_lines = 0
  for text in texts {
    let part = parse_log_with_rules(text, custom_rules)
    total_lines = total_lines + part.total_lines
    continuation_lines = continuation_lines + part.continuation_lines
    for line in part.unparsed_lines {
      unparsed.push(line)
    }
    for entry in part.entries {
      entries.push(entry)
    }
  }
  entries.sort_by((a, b) => {
    let by_ts = a.timestamp_ms.compare(b.timestamp_ms)
    if by_ts != 0 {
      by_ts
    } else {
      a.line_no.compare(b.line_no)
    }
  })
  { entries, total_lines, unparsed_lines: unparsed, continuation_lines, }
}

///|
/// Parse and chronologically merge multiple independent log texts.
pub fn parse_logs(texts : Array[String]) -> ParseResult {
  parse_logs_with_rules(texts, [])
}
