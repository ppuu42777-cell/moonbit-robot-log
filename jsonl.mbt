///|
/// Zero-dependency structured ROS 2 `/rosout` JSON Lines (JSONL) parser.
///
/// Supports both human-readable JSONL and `rcl_interfaces/msg/Log` payloads:
/// - `{"stamp": 1797933600.123456, "level": "ERROR", "name": "lidar", "msg": "..."}`
/// - `{"sec": 1797933600, "nanosec": 123456789, "level": 40, "name": "lidar", "msg": "..."}`
/// - `{"timestamp": "2026-12-26T18:00:00.250+08:00", "severity": "WARN", "node": "slam", "message": "..."}`

///|
fn json_skip_ws(s : String, pos : Int32) -> Int32 {
  let mut i = pos
  while i < s.length() {
    let ch = s[i]
    if ch == ' '.to_int().to_uint16() ||
      ch == '\t'.to_int().to_uint16() ||
      ch == '\r'.to_int().to_uint16() ||
      ch == '\n'.to_int().to_uint16() {
      i = i + 1
    } else {
      break
    }
  }
  i
}

///|
fn parse_hex4(s : String, start : Int32) -> Int32? {
  if start + 4 > s.length() {
    return None
  }
  let mut v = 0
  for i in 0..<4 {
    let c = s[start + i].to_int()
    let d = if c >= '0'.to_int() && c <= '9'.to_int() {
      c - '0'.to_int()
    } else if c >= 'a'.to_int() && c <= 'f'.to_int() {
      c - 'a'.to_int() + 10
    } else if c >= 'A'.to_int() && c <= 'F'.to_int() {
      c - 'A'.to_int() + 10
    } else {
      return None
    }
    v = v * 16 + d
  }
  Some(v)
}

///|
fn json_read_string(s : String, pos : Int32) -> (String, Int32)? {
  if pos >= s.length() || s[pos] != '"'.to_int().to_uint16() {
    return None
  }
  let sb = StringBuilder()
  let mut i = pos + 1
  let mut seg_start = i
  while i < s.length() {
    let cu = s[i]
    if cu == '"'.to_int().to_uint16() {
      if i > seg_start {
        sb.write_string(s[seg_start:i].to_owned())
      }
      return Some((sb.to_string(), i + 1))
    }
    if cu == '\\'.to_int().to_uint16() {
      if i > seg_start {
        sb.write_string(s[seg_start:i].to_owned())
      }
      i = i + 1
      if i >= s.length() {
        return None
      }
      let esc = s[i].to_int()
      if esc == '"'.to_int() {
        sb.write_char('"')
      } else if esc == '\\'.to_int() {
        sb.write_char('\\')
      } else if esc == '/'.to_int() {
        sb.write_char('/')
      } else if esc == 'n'.to_int() {
        sb.write_char('\n')
      } else if esc == 'r'.to_int() {
        sb.write_char('\r')
      } else if esc == 't'.to_int() {
        sb.write_char('\t')
      } else if esc == 'b'.to_int() {
        sb.write_char('\u{08}')
      } else if esc == 'f'.to_int() {
        sb.write_char('\u{0c}')
      } else if esc == 'u'.to_int() {
        guard parse_hex4(s, i + 1) is Some(cp) else { return None }
        if cp >= 0xd800 &&
          cp <= 0xdbff &&
          i + 6 < s.length() &&
          s[i + 5] == '\\'.to_int().to_uint16() &&
          s[i + 6] == 'u'.to_int().to_uint16() {
          match parse_hex4(s, i + 7) {
            Some(lo) if lo >= 0xdc00 && lo <= 0xdfff => {
              let full = 0x10000 + (cp - 0xd800) * 1024 + (lo - 0xdc00)
              if full.to_char() is Some(ch) {
                sb.write_char(ch)
              }
              i = i + 10
            }
            _ => i = i + 4
          }
        } else {
          if cp.to_char() is Some(ch) {
            sb.write_char(ch)
          }
          i = i + 4
        }
      } else {
        return None
      }
      i = i + 1
      seg_start = i
    } else {
      i = i + 1
    }
  }
  None
}

///|
fn json_skip_value(s : String, pos : Int32) -> Int32? {
  let i = json_skip_ws(s, pos)
  if i >= s.length() {
    return None
  }
  let ch = s[i]
  if ch == '"'.to_int().to_uint16() {
    match json_read_string(s, i) {
      Some((_, next)) => Some(next)
      None => None
    }
  } else if ch == '{'.to_int().to_uint16() || ch == '['.to_int().to_uint16() {
    let mut depth = 1
    let mut j = i + 1
    while j < s.length() && depth > 0 {
      let c = s[j]
      if c == '"'.to_int().to_uint16() {
        match json_read_string(s, j) {
          Some((_, next)) => j = next
          None => return None
        }
      } else if c == '{'.to_int().to_uint16() || c == '['.to_int().to_uint16() {
        depth = depth + 1
        j = j + 1
      } else if c == '}'.to_int().to_uint16() || c == ']'.to_int().to_uint16() {
        depth = depth - 1
        j = j + 1
      } else {
        j = j + 1
      }
    }
    if depth == 0 {
      Some(j)
    } else {
      None
    }
  } else {
    let mut j = i
    while j < s.length() {
      let c = s[j]
      if c == ','.to_int().to_uint16() ||
        c == '}'.to_int().to_uint16() ||
        c == ']'.to_int().to_uint16() ||
        c == ' '.to_int().to_uint16() ||
        c == '\t'.to_int().to_uint16() ||
        c == '\r'.to_int().to_uint16() ||
        c == '\n'.to_int().to_uint16() {
        break
      }
      j = j + 1
    }
    if j == i {
      None
    } else {
      Some(j)
    }
  }
}

///|
/// Parse ROS 2 `rcl_interfaces/msg/Log` numeric severity (10/20/30/40/50)
/// or string level token.
fn parse_rosout_level(raw : String) -> Level? {
  match parse_level(raw) {
    Some(lv) => Some(lv)
    None =>
      match raw.trim().to_owned() {
        "10" => Some(Debug)
        "20" => Some(Info)
        "30" => Some(Warn)
        "40" => Some(Error)
        "50" => Some(Fatal)
        _ => None
      }
  }
}

///|
/// Parse a nested ROS 2 `builtin_interfaces/msg/Time` JSON object
/// (`{"sec": 1797933600, "nanosec": 123456789}`) into `(epoch_ms, sub_ms_ns)`.
fn parse_nested_stamp_object(raw : String) -> (Int64, Int32)? {
  let trimmed = raw.trim().to_owned()
  if !trimmed.has_prefix("{") || !trimmed.has_suffix("}") {
    return None
  }
  let mut i = json_skip_ws(trimmed, 1)
  let mut sec_val : Int64? = None
  let mut nanosec_val : Int64? = None
  while i < trimmed.length() {
    i = json_skip_ws(trimmed, i)
    if i < trimmed.length() && trimmed[i] == '}'.to_int().to_uint16() {
      break
    }
    guard json_read_string(trimmed, i) is Some((key, after_key)) else {
      return None
    }
    let colon = json_skip_ws(trimmed, after_key)
    if colon >= trimmed.length() || trimmed[colon] != ':'.to_int().to_uint16() {
      return None
    }
    let val_start = json_skip_ws(trimmed, colon + 1)
    guard json_skip_value(trimmed, val_start) is Some(after_val) else {
      return None
    }
    let vraw = trimmed[val_start:after_val].to_owned().trim().to_owned()
    match key {
      "sec" => sec_val = parse_uint(vraw)
      "nanosec" | "nsec" => nanosec_val = parse_uint(vraw)
      _ => ()
    }
    i = json_skip_ws(trimmed, after_val)
    if i < trimmed.length() && trimmed[i] == ','.to_int().to_uint16() {
      i = i + 1
    } else if i < trimmed.length() && trimmed[i] == '}'.to_int().to_uint16() {
      if json_skip_ws(trimmed, i + 1) != trimmed.length() {
        return None
      }
      break
    } else {
      return None
    }
  }
  match sec_val {
    Some(sec) => {
      let ns = nanosec_val.unwrap_or(0L)
      if sec > 9223372036854774L || ns < 0L || ns >= 1000000000L {
        return None
      }
      Some((sec * 1000L + ns / 1000000L, (ns % 1000000L).to_int()))
    }
    None => None
  }
}

///|
/// Parse one JSONL `/rosout` log line into a `LogEntry`.
fn parse_rosout_json_line(
  line : String,
  line_no : Int32,
  custom_rules : Array[ClassificationRule],
) -> LogEntry? {
  let trimmed = line.trim().to_owned()
  if !trimmed.has_prefix("{") || !trimmed.has_suffix("}") {
    return None
  }
  let mut i = json_skip_ws(trimmed, 1)
  let mut stamp_raw : String? = None
  let mut sec_val : Int64? = None
  let mut nanosec_val : Int64? = None
  let mut level_val : Level? = None
  let mut node_val : String? = None
  let mut msg_val : String? = None
  while i < trimmed.length() {
    i = json_skip_ws(trimmed, i)
    if i < trimmed.length() && trimmed[i] == '}'.to_int().to_uint16() {
      break
    }
    guard json_read_string(trimmed, i) is Some((key, after_key)) else {
      return None
    }
    let colon = json_skip_ws(trimmed, after_key)
    if colon >= trimmed.length() || trimmed[colon] != ':'.to_int().to_uint16() {
      return None
    }
    let val_start = json_skip_ws(trimmed, colon + 1)
    if val_start >= trimmed.length() {
      return None
    }
    let next_pos = if trimmed[val_start] == '"'.to_int().to_uint16() {
      guard json_read_string(trimmed, val_start) is Some((sval, after_val)) else {
        return None
      }
      match key {
        "stamp" | "timestamp" | "time" | "ts" => stamp_raw = Some(sval)
        "level" | "severity" => level_val = parse_rosout_level(sval)
        "name" | "node" | "logger" => node_val = Some(sval.trim().to_owned())
        "msg" | "message" => msg_val = Some(sval)
        _ => ()
      }
      after_val
    } else {
      guard json_skip_value(trimmed, val_start) is Some(after_val) else {
        return None
      }
      let raw = trimmed[val_start:after_val].to_owned().trim().to_owned()
      match key {
        "stamp" | "timestamp" | "time" | "ts" => stamp_raw = Some(raw)
        "sec" => sec_val = parse_uint(raw)
        "nanosec" | "nsec" => nanosec_val = parse_uint(raw)
        "level" | "severity" => level_val = parse_rosout_level(raw)
        _ => ()
      }
      after_val
    }
    i = json_skip_ws(trimmed, next_pos)
    if i < trimmed.length() && trimmed[i] == ','.to_int().to_uint16() {
      i = i + 1
    } else if i < trimmed.length() && trimmed[i] == '}'.to_int().to_uint16() {
      if json_skip_ws(trimmed, i + 1) != trimmed.length() {
        return None
      }
      break
    } else {
      return None
    }
  }
  let (timestamp_ms, sub_ms_ns) = match stamp_raw {
    Some(raw) =>
      if raw.has_prefix("{") {
        match parse_nested_stamp_object(raw) {
          Some(pair) => pair
          None => return None
        }
      } else {
        match parse_timestamp_precise(raw) {
          Some(pair) => pair
          None => return None
        }
      }
    None =>
      match sec_val {
        Some(sec) => {
          let ns = nanosec_val.unwrap_or(0L)
          if sec > 9223372036854774L || ns < 0L || ns >= 1000000000L {
            return None
          }
          (sec * 1000L + ns / 1000000L, (ns % 1000000L).to_int())
        }
        None => return None
      }
  }
  guard level_val is Some(level) else { return None }
  guard node_val is Some(node) else { return None }
  guard msg_val is Some(message) else { return None }
  if node.is_empty() {
    return None
  }
  Some({
    line_no,
    timestamp_ms,
    sub_ms_ns,
    level,
    node,
    message,
    category: classify_with_rules(message, custom_rules),
  })
}
