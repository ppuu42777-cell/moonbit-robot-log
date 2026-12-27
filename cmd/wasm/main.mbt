///|
/// WebAssembly (`wasm-gc`) foreign library bridge for the offline browser
/// ROS 2 fault-timeline viewer (`web/`). Zero host imports required.

///|
let input_sb : StringBuilder = StringBuilder()

///|
let rules_sb : StringBuilder = StringBuilder()

///|
let output_json : Ref[Bytes] = Ref(b"")

///|
let output_md : Ref[Bytes] = Ref(b"")

///|
#export_name("rlt_reset_input")
pub fn rlt_reset_input() -> Unit {
  input_sb.reset()
}

///|
#export_name("rlt_push_input_char")
pub fn rlt_push_input_char(code_point : Int32) -> Unit {
  if code_point.to_char() is Some(ch) {
    input_sb.write_char(ch)
  }
}

///|
#export_name("rlt_reset_rules")
pub fn rlt_reset_rules() -> Unit {
  rules_sb.reset()
}

///|
#export_name("rlt_push_rules_char")
pub fn rlt_push_rules_char(code_point : Int32) -> Unit {
  if code_point.to_char() is Some(ch) {
    rules_sb.write_char(ch)
  }
}

///|
#export_name("rlt_load_sample")
pub fn rlt_load_sample() -> Unit {
  input_sb.reset()
  input_sb.write_string(@app.sample_log())
  output_md.val = @utf8.encode(@app.sample_log())
}

///|
/// Analyze buffered log text with buffered custom rules and thresholds,
/// populating both JSON and Markdown UTF-8 output buffers.
/// Returns the total number of parsed entries.
#export_name("rlt_analyze")
pub fn rlt_analyze(
  merge_window_sec : Int32,
  silence_sec : Int32,
  burst_min : Int32,
) -> Int32 {
  let raw_log = input_sb.to_string()
  let raw_rules = rules_sb.to_string()
  let rules = if raw_rules.trim().is_empty() {
    []
  } else {
    @app.parse_rules_text(raw_rules)
  }
  let merge_ms = if merge_window_sec > 0 {
    merge_window_sec.to_int64() * 1000L
  } else {
    30000L
  }
  let silence_ms = if silence_sec > 0 {
    silence_sec.to_int64() * 1000L
  } else {
    60000L
  }
  let burst = if burst_min > 0 { burst_min } else { 3 }
  let parsed = @app.parse_log_with_rules(raw_log, rules)
  let report = @app.analyze_with(parsed, {
    merge_window_ms: merge_ms,
    silence_threshold_ms: silence_ms,
    burst_min_count: burst,
  })
  output_json.val = @utf8.encode(@app.render_json(report))
  output_md.val = @utf8.encode(@app.render_markdown(report))
  report.total_entries
}

///|
#export_name("rlt_get_json_len")
pub fn rlt_get_json_len() -> Int32 {
  output_json.val.length()
}

///|
#export_name("rlt_get_json_byte")
pub fn rlt_get_json_byte(index : Int32) -> Int32 {
  if index >= 0 && index < output_json.val.length() {
    output_json.val[index].to_int()
  } else {
    0
  }
}

///|
#export_name("rlt_get_md_len")
pub fn rlt_get_md_len() -> Int32 {
  output_md.val.length()
}

///|
#export_name("rlt_get_md_byte")
pub fn rlt_get_md_byte(index : Int32) -> Int32 {
  if index >= 0 && index < output_md.val.length() {
    output_md.val[index].to_int()
  } else {
    0
  }
}
