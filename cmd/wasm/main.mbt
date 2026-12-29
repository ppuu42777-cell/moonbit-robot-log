///|
/// WebAssembly (`wasm-gc`) foreign library bridge for the offline browser
/// ROS 2 fault-timeline viewer (`web/`). Zero host imports required.

///|
let input_sb : StringBuilder = StringBuilder()

///|
let file_buffers : Array[String] = []

///|
let rules_sb : StringBuilder = StringBuilder()

///|
let filter_node_sb : StringBuilder = StringBuilder()

///|
let filter_cat_sb : StringBuilder = StringBuilder()

///|
let filter_min_level : Ref[Int32] = Ref(-1)

///|
let output_json : Ref[Bytes] = Ref(b"")

///|
let output_md : Ref[Bytes] = Ref(b"")

///|
let output_csv : Ref[Bytes] = Ref(b"")

///|
let output_svg : Ref[Bytes] = Ref(b"")

///|
let cmp_base_sb : StringBuilder = StringBuilder()

///|
let cmp_cand_sb : StringBuilder = StringBuilder()

///|
let cmp_base_sample : Ref[Bytes] = Ref(b"")

///|
let cmp_cand_sample : Ref[Bytes] = Ref(b"")

///|
#export_name("rlt_reset_input")
pub fn rlt_reset_input() -> Unit {
  input_sb.reset()
  file_buffers.clear()
}

///|
#export_name("rlt_push_input_char")
pub fn rlt_push_input_char(code_point : Int32) -> Unit {
  if code_point.to_char() is Some(ch) {
    input_sb.write_char(ch)
  }
}

///|
/// Commit the current `input_sb` as an isolated file for multi-file merge
/// (`parse_logs_with_rules`), then reset `input_sb` for the next file.
#export_name("rlt_commit_input_file")
pub fn rlt_commit_input_file() -> Unit {
  let content = input_sb.to_string()
  if !content.is_empty() {
    file_buffers.push(content)
  }
  input_sb.reset()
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
#export_name("rlt_reset_filter")
pub fn rlt_reset_filter() -> Unit {
  filter_node_sb.reset()
  filter_cat_sb.reset()
  filter_min_level.val = -1
}

///|
#export_name("rlt_push_filter_node_char")
pub fn rlt_push_filter_node_char(code_point : Int32) -> Unit {
  if code_point.to_char() is Some(ch) {
    filter_node_sb.write_char(ch)
  }
}

///|
#export_name("rlt_push_filter_cat_char")
pub fn rlt_push_filter_cat_char(code_point : Int32) -> Unit {
  if code_point.to_char() is Some(ch) {
    filter_cat_sb.write_char(ch)
  }
}

///|
/// Set minimum level filter: -1 = all, 0 = DEBUG, 1 = INFO, 2 = WARN, 3 = ERROR, 4 = FATAL.
#export_name("rlt_set_filter_min_level")
pub fn rlt_set_filter_min_level(level_code : Int32) -> Unit {
  filter_min_level.val = level_code
}

///|
#export_name("rlt_load_sample")
pub fn rlt_load_sample() -> Unit {
  rlt_load_preset(0)
}

///|
/// Load one of the 4 built-in ROS 2 demonstration presets:
/// 0 = Tracked robot field log, 1 = ANSI Nav2 + silent dropout,
/// 2 = `ros2 topic echo /rosout` YAML stream, 3 = 1970->2026 clock jump.
#export_name("rlt_load_preset")
pub fn rlt_load_preset(preset_id : Int32) -> Unit {
  let content = match preset_id {
    1 => @app.sample_ansi_nav2_log()
    2 => @app.sample_rosout_yaml_log()
    3 => @app.sample_clock_jump_log()
    _ => @app.sample_log()
  }
  input_sb.reset()
  file_buffers.clear()
  input_sb.write_string(content)
  output_md.val = @utf8.encode(content)
}

///|
fn build_wasm_filter() -> @app.Filter {
  let nodes : Array[String] = []
  let node_str = filter_node_sb.to_string().trim().to_owned()
  if !node_str.is_empty() {
    for part in node_str.split(",") {
      let n = part.trim().to_owned()
      if !n.is_empty() {
        nodes.push(n)
      }
    }
  }
  let categories : Array[@app.Category] = []
  let cat_str = filter_cat_sb.to_string().trim().to_owned()
  if !cat_str.is_empty() {
    for part in cat_str.split(",") {
      if @app.parse_category(part.trim().to_owned()) is Some(cat) {
        categories.push(cat)
      }
    }
  }
  let min_level : @app.Level? = match filter_min_level.val {
    0 => Some(@app.Debug)
    1 => Some(@app.Info)
    2 => Some(@app.Warn)
    3 => Some(@app.Error)
    4 => Some(@app.Fatal)
    _ => None
  }
  { nodes, categories, min_level, from_offset_ms: None, to_offset_ms: None, }
}

///|
/// Analyze buffered log text (or committed multi-file buffers) with custom rules,
/// thresholds, and optional filter; populates JSON, Markdown, and CSV buffers.
/// Returns the total number of retained entries.
#export_name("rlt_analyze")
pub fn rlt_analyze(
  merge_window_sec : Int32,
  silence_sec : Int32,
  burst_min : Int32,
) -> Int32 {
  let raw_rules = rules_sb.to_string()
  let rules = if raw_rules.trim().is_empty() {
    []
  } else {
    @app.parse_rules_text(raw_rules)
  }
  let merge_ms = if merge_window_sec >= 0 {
    merge_window_sec.to_int64() * 1000L
  } else {
    30000L
  }
  let silence_ms = if silence_sec >= 0 {
    silence_sec.to_int64() * 1000L
  } else {
    60000L
  }
  let burst = if burst_min > 0 { burst_min } else { 3 }
  let parsed = if !file_buffers.is_empty() {
    let all_files : Array[String] = []
    for f in file_buffers {
      all_files.push(f)
    }
    let tail = input_sb.to_string()
    if !tail.trim().is_empty() {
      all_files.push(tail)
    }
    @app.parse_logs_with_rules(all_files, rules)
  } else {
    @app.parse_log_with_rules(input_sb.to_string(), rules)
  }
  let report = @app.analyze_filtered(
    parsed,
    {
      merge_window_ms: merge_ms,
      silence_threshold_ms: silence_ms,
      burst_min_count: burst,
    },
    build_wasm_filter(),
  )
  output_json.val = @utf8.encode(@app.render_json(report))
  output_md.val = @utf8.encode(@app.render_markdown(report))
  output_csv.val = @utf8.encode(@app.render_csv(report))
  output_svg.val = @utf8.encode(@app.render_svg_timeline(report))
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

///|
#export_name("rlt_get_csv_len")
pub fn rlt_get_csv_len() -> Int32 {
  output_csv.val.length()
}

///|
#export_name("rlt_get_csv_byte")
pub fn rlt_get_csv_byte(index : Int32) -> Int32 {
  if index >= 0 && index < output_csv.val.length() {
    output_csv.val[index].to_int()
  } else {
    0
  }
}

///|
#export_name("rlt_get_svg_len")
pub fn rlt_get_svg_len() -> Int32 {
  output_svg.val.length()
}

///|
#export_name("rlt_get_svg_byte")
pub fn rlt_get_svg_byte(index : Int32) -> Int32 {
  if index >= 0 && index < output_svg.val.length() {
    output_svg.val[index].to_int()
  } else {
    0
  }
}

///|
#export_name("rlt_reset_compare")
pub fn rlt_reset_compare() -> Unit {
  cmp_base_sb.reset()
  cmp_cand_sb.reset()
}

///|
#export_name("rlt_push_compare_base_char")
pub fn rlt_push_compare_base_char(code_point : Int32) -> Unit {
  if code_point.to_char() is Some(ch) {
    cmp_base_sb.write_char(ch)
  }
}

///|
#export_name("rlt_push_compare_cand_char")
pub fn rlt_push_compare_cand_char(code_point : Int32) -> Unit {
  if code_point.to_char() is Some(ch) {
    cmp_cand_sb.write_char(ch)
  }
}

///|
#export_name("rlt_load_compare_sample")
pub fn rlt_load_compare_sample() -> Unit {
  let (base_txt, cand_txt) = @app.sample_regression_pair()
  cmp_base_sb.reset()
  cmp_cand_sb.reset()
  cmp_base_sb.write_string(base_txt)
  cmp_cand_sb.write_string(cand_txt)
  cmp_base_sample.val = @utf8.encode(base_txt)
  cmp_cand_sample.val = @utf8.encode(cand_txt)
}

///|
#export_name("rlt_get_compare_base_len")
pub fn rlt_get_compare_base_len() -> Int32 {
  cmp_base_sample.val.length()
}

///|
#export_name("rlt_get_compare_base_byte")
pub fn rlt_get_compare_base_byte(index : Int32) -> Int32 {
  if index >= 0 && index < cmp_base_sample.val.length() {
    cmp_base_sample.val[index].to_int()
  } else {
    0
  }
}

///|
#export_name("rlt_get_compare_cand_len")
pub fn rlt_get_compare_cand_len() -> Int32 {
  cmp_cand_sample.val.length()
}

///|
#export_name("rlt_get_compare_cand_byte")
pub fn rlt_get_compare_cand_byte(index : Int32) -> Int32 {
  if index >= 0 && index < cmp_cand_sample.val.length() {
    cmp_cand_sample.val[index].to_int()
  } else {
    0
  }
}

///|
/// Compare buffered baseline vs candidate logs and populate JSON & Markdown diff buffers.
/// Returns 1 when verdict is REGRESSION, 0 otherwise.
#export_name("rlt_compare")
pub fn rlt_compare(
  merge_window_sec : Int32,
  silence_sec : Int32,
  burst_min : Int32,
) -> Int32 {
  let raw_rules = rules_sb.to_string()
  let rules = if raw_rules.trim().is_empty() {
    []
  } else {
    @app.parse_rules_text(raw_rules)
  }
  let opts : @app.Options = {
    merge_window_ms: if merge_window_sec >= 0 {
      merge_window_sec.to_int64() * 1000L
    } else {
      30000L
    },
    silence_threshold_ms: if silence_sec >= 0 {
      silence_sec.to_int64() * 1000L
    } else {
      60000L
    },
    burst_min_count: if burst_min > 0 {
      burst_min
    } else {
      3
    },
  }
  let b_rep = @app.analyze_with(
    @app.parse_log_with_rules(cmp_base_sb.to_string(), rules),
    opts,
  )
  let c_rep = @app.analyze_with(
    @app.parse_log_with_rules(cmp_cand_sb.to_string(), rules),
    opts,
  )
  let diff = @app.compare_reports(b_rep, c_rep)
  output_json.val = @utf8.encode(@app.render_comparison_json(diff))
  output_md.val = @utf8.encode(@app.render_comparison_markdown(diff))
  if diff.verdict == "REGRESSION" {
    1
  } else {
    0
  }
}
