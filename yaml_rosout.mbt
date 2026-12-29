///|
/// Zero-dependency parser for `ros2 topic echo /rosout` multi-document YAML streams.
///
/// Typical ROS 2 `/rosout` YAML message shape (`rcl_interfaces/msg/Log`):
/// ```yaml
/// stamp:
///   sec: 1797935000
///   nanosec: 123456789
/// level: 40
/// name: lidar_driver
/// msg: 'lidar pointcloud stream disconnected'
/// file: lidar_driver.cpp
/// function: spin
/// line: 142
/// ---
/// ```

///|
fn unquote_yaml_scalar(raw : String) -> String {
  let t = raw.trim().to_owned()
  if t.length() >= 2 && t.has_prefix("'") && t.has_suffix("'") {
    t[1:t.length() - 1].to_owned().replace_all(old="''", new="'")
  } else if t.length() >= 2 && t.has_prefix("\"") && t.has_suffix("\"") {
    let inner = t[1:t.length() - 1].to_owned()
    let sb = StringBuilder()
    let mut i = 0
    let mut seg_start = 0
    while i < inner.length() {
      if inner[i] == '\\'.to_int().to_uint16() && i + 1 < inner.length() {
        if i > seg_start {
          sb.write_string(inner[seg_start:i].to_owned())
        }
        let esc = inner[i + 1].to_int()
        if esc == 'n'.to_int() {
          sb.write_char('\n')
        } else if esc == 'r'.to_int() {
          sb.write_char('\r')
        } else if esc == 't'.to_int() {
          sb.write_char('\t')
        } else if esc == '"'.to_int() {
          sb.write_char('"')
        } else if esc == '\\'.to_int() {
          sb.write_char('\\')
        } else {
          sb.write_char('\\')
          seg_start = i + 1
          i = i + 1
          continue
        }
        i = i + 2
        seg_start = i
      } else {
        i = i + 1
      }
    }
    if inner.length() > seg_start {
      sb.write_string(inner[seg_start:inner.length()].to_owned())
    }
    sb.to_string()
  } else {
    t
  }
}

///|
/// Heuristic detector for `ros2 topic echo /rosout` YAML stream inputs.
fn looks_like_rosout_yaml(text : String) -> Bool {
  let clean_text = strip_bom(text)
  let mut saw_stamp = false
  let mut saw_level_or_msg = false
  let mut checked = 0
  for raw_line in clean_text.split("\n") {
    let line = strip_ansi(raw_line.to_owned()).trim().to_owned()
    if line.is_empty() || line.has_prefix("#") || line == "---" {
      continue
    }
    // Classic bracketed / JSONL / bare-timestamp logs start with `[`, `{`, or digit
    if checked == 0 &&
      (
        line.has_prefix("[") ||
        line.has_prefix("{") ||
        (
          line.length() > 0 &&
          line[0] >= '0'.to_int().to_uint16() &&
          line[0] <= '9'.to_int().to_uint16()
        )
      ) {
      return false
    }
    if line == "stamp:" || line.has_prefix("stamp:") {
      saw_stamp = true
    } else if line.has_prefix("level:") ||
      line.has_prefix("msg:") ||
      line.has_prefix("nanosec:") {
      saw_level_or_msg = true
    }
    checked = checked + 1
    if checked >= 12 {
      break
    }
  }
  saw_stamp && saw_level_or_msg
}

///|
/// Parse a `ros2 topic echo /rosout` multi-document YAML stream into a `ParseResult`.
pub fn parse_rosout_yaml_stream_with_rules(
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
  let entries : Array[LogEntry] = []
  let unparsed : Array[String] = []
  let clock_anomalies : Array[ClockAnomaly] = []
  let mut total_lines = 0
  let mut continuation_lines = 0
  let mut prev_ms : Int64? = None

  let mut doc_start_line = 1
  let mut has_doc_fields = false
  let mut sec_val : Int64? = None
  let mut nanosec_val : Int64? = None
  let mut stamp_inline : String? = None
  let mut level_val : Level? = None
  let mut node_val : String? = None
  let mut msg_val : String? = None
  let mut in_msg_block = false
  let msg_block_lines : Array[String] = []

  let finish_msg_block = fn() -> Unit {
    if in_msg_block {
      while !msg_block_lines.is_empty() &&
            msg_block_lines[msg_block_lines.length() - 1].is_empty() {
        ignore(msg_block_lines.pop())
      }
      if !msg_block_lines.is_empty() {
        if msg_block_lines.length() > 1 {
          continuation_lines = continuation_lines +
            (msg_block_lines.length() - 1)
        }
        msg_val = Some(msg_block_lines.join("\n"))
      }
      in_msg_block = false
      msg_block_lines.clear()
    }
  }

  let flush_doc = fn() -> Unit {
    finish_msg_block()
    if !has_doc_fields {
      return
    }
    let ts_pair : (Int64, Int32)? = match stamp_inline {
      Some(raw) => parse_timestamp_precise(raw)
      None =>
        match sec_val {
          Some(sec) => {
            let ns = nanosec_val.unwrap_or(0L)
            if sec <= 9223372036854774L && ns >= 0L && ns < 1000000000L {
              Some((sec * 1000L + ns / 1000000L, (ns % 1000000L).to_int()))
            } else {
              None
            }
          }
          None => None
        }
    }
    match (ts_pair, level_val, node_val, msg_val) {
      (Some((timestamp_ms, sub_ms_ns)), Some(level), Some(node), Some(message)) if !node.is_empty() => {
        match prev_ms {
          Some(p) => {
            let delta = timestamp_ms - p
            if delta < -5000L {
              clock_anomalies.push({
                line_no: doc_start_line,
                node,
                prev_ms: p,
                curr_ms: timestamp_ms,
                delta_ms: delta,
                kind: "backward_jump",
              })
            } else if delta > 3600000L {
              clock_anomalies.push({
                line_no: doc_start_line,
                node,
                prev_ms: p,
                curr_ms: timestamp_ms,
                delta_ms: delta,
                kind: "forward_jump",
              })
            }
          }
          None => ()
        }
        prev_ms = Some(timestamp_ms)
        entries.push({
          line_no: doc_start_line,
          timestamp_ms,
          sub_ms_ns,
          level,
          node,
          message,
          category: classify_with_rules(message, custom_rules),
        })
      }
      _ => unparsed.push("yaml document at line \{doc_start_line}")
    }
    has_doc_fields = false
    sec_val = None
    nanosec_val = None
    stamp_inline = None
    level_val = None
    node_val = None
    msg_val = None
  }

  for raw_line in clean_text.split("\n") {
    total_lines = total_lines + 1
    let mut line = strip_ansi(raw_line.to_owned())
    if line.has_suffix("\r") {
      line = line[:line.length() - 1].to_owned()
    }
    let trimmed = line.trim().to_owned()
    if trimmed == "---" {
      flush_doc()
      continue
    }
    if in_msg_block {
      if trimmed.is_empty() {
        msg_block_lines.push("")
        continue
      } else if line.has_prefix("  ") || line.has_prefix("\t") {
        let content = if line.has_prefix("  ") {
          line[2:].to_owned()
        } else {
          line[1:].to_owned()
        }
        msg_block_lines.push(content)
        continue
      } else {
        finish_msg_block()
      }
    }
    if trimmed.is_empty() || trimmed.has_prefix("#") {
      continue
    }
    // Start a new implicit document if `stamp:` appears after an already-complete doc
    if trimmed.has_prefix("stamp:") && has_doc_fields && msg_val is Some(_) {
      flush_doc()
    }
    if !has_doc_fields {
      doc_start_line = total_lines
      has_doc_fields = true
    }
    match trimmed.split_once(":") {
      Some((k_view, v_view)) => {
        let key = k_view.trim().to_owned()
        let val = v_view.trim().to_owned()
        match key {
          "stamp" =>
            if !val.is_empty() {
              stamp_inline = Some(unquote_yaml_scalar(val))
            }
          "sec" => sec_val = parse_uint(val)
          "nanosec" | "nsec" => nanosec_val = parse_uint(val)
          "level" | "severity" =>
            level_val = parse_rosout_level(unquote_yaml_scalar(val))
          "name" | "node" | "logger" =>
            node_val = Some(unquote_yaml_scalar(val))
          "msg" | "message" =>
            if val == "|" ||
              val == "|-" ||
              val == "|+" ||
              val == ">" ||
              val == ">-" ||
              val == ">+" {
              in_msg_block = true
              msg_block_lines.clear()
            } else {
              msg_val = Some(unquote_yaml_scalar(val))
            }
          _ => ()
        }
      }
      None => ()
    }
  }
  flush_doc()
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
/// Parse a `ros2 topic echo /rosout` YAML stream using built-in classification rules.
pub fn parse_rosout_yaml_stream(text : String) -> ParseResult {
  parse_rosout_yaml_stream_with_rules(text, [])
}
