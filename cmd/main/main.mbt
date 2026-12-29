///|
/// ros2-log-timeline CLI (native).

///|
priv struct CliConfig {
  inputs : Array[String]
  compare_pair : (String, String)?
  output : String?
  rules_path : String?
  format : String // "markdown" | "json" | "csv" | "svg" | "summary"
  high_precision : Bool
  demo : Bool
  show_help : Bool
  fail_on_fatal : Bool
  fail_on_error : Bool
  fail_on_regression : Bool
  options : @app.Options
  filter : @app.Filter
}

///|
fn usage() -> String {
  (
    #|ros2-log-timeline - ROS 2 robot log fault timeline & root-cause analyzer
    #|
    #|Usage:
    #|  ros2-log-timeline [INPUT1.log INPUT2.log ... | -] [OPTIONS]
    #|  ros2-log-timeline --compare BASELINE.log CANDIDATE.log [OPTIONS]
    #|  ros2-log-timeline --demo [OPTIONS]
    #|
    #|With no INPUT files, the built-in synthetic sample log is analyzed.
    #|Use `-` as INPUT to read raw ROS 2 logs from stdin.
    #|
    #|Output & CI options:
    #|  --demo                 analyze the built-in sample log
    #|  --compare BASE CAND    compare baseline vs candidate run for regressions
    #|  --json                 output structured JSON instead of Markdown
    #|  --csv                  output RFC-4180 CSV of fault entries
    #|  --svg                  output standalone vector SVG swimlane timeline
    #|  --summary              output concise one-screen terminal summary
    #|  --precise              show full nanosecond timestamps in Markdown timeline
    #|  -o, --output PATH      write report to PATH instead of stdout
    #|  --fail-on-fatal        exit with code 3 when any FATAL entry exists
    #|  --fail-on-error        exit with code 4 when any ERROR/FATAL exists
    #|  --fail-on-regression   exit with code 5 when --compare verdict is REGRESSION
    #|
    #|Analysis & filtering options:
    #|  --rules FILE           load custom classification rules (`category: kw1, kw2`)
    #|  --merge-window SEC     incident merge window in seconds (default: 30)
    #|  --silence SEC          silence gap threshold in seconds (default: 60)
    #|  --burst N              minimum fault count for burst flag (default: 3)
    #|  --node NAME            keep only entries from NODE (repeatable)
    #|  --category ID          keep only entries in CATEGORY (repeatable)
    #|  --min-level LEVEL      keep only LEVEL and above (DEBUG/INFO/WARN/ERROR/FATAL)
    #|  --from SEC             keep entries at or after +SEC from log start
    #|  --to SEC               keep entries at or before +SEC from log start
    #|  -h, --help             show this help
  )
}

///|
fn parse_pos_int64(text : String) -> Int64? {
  if text.is_empty() {
    return None
  }
  let max_i64 = 9223372036854775807L
  let mut val = 0L
  for c in text {
    if c < '0' || c > '9' {
      return None
    }
    let digit = (c.to_int() - '0'.to_int()).to_int64()
    if val > (max_i64 - digit) / 10L {
      return None
    }
    val = val * 10L + digit
  }
  Some(val)
}

///|
fn parse_seconds_ms(text : String) -> Int64? {
  match parse_pos_int64(text) {
    Some(sec) if sec <= 9223372036854775L => Some(sec * 1000L)
    _ => None
  }
}

///|
fn parse_args(argv : Array[String]) -> Result[CliConfig, String] {
  let inputs : Array[String] = []
  let nodes : Array[String] = []
  let categories : Array[@app.Category] = []
  let mut compare_pair : (String, String)? = None
  let mut output : String? = None
  let mut rules_path : String? = None
  let mut format = "markdown"
  let mut high_precision = false
  let mut demo = false
  let mut show_help = false
  let mut fail_on_fatal = false
  let mut fail_on_error = false
  let mut fail_on_regression = false
  let defaults = @app.default_options()
  let mut merge_window_ms = defaults.merge_window_ms
  let mut silence_threshold_ms = defaults.silence_threshold_ms
  let mut burst_min_count = defaults.burst_min_count
  let mut min_level : @app.Level? = None
  let mut from_offset_ms : Int64? = None
  let mut to_offset_ms : Int64? = None

  let mut i = 1
  while i < argv.length() {
    let arg = argv[i]
    let next_val = fn(flag : String) -> Result[String, String] {
      i = i + 1
      if i >= argv.length() {
        Err("option \{flag} requires a value")
      } else {
        Ok(argv[i])
      }
    }
    if arg == "-h" || arg == "--help" {
      show_help = true
    } else if arg == "--json" {
      format = "json"
    } else if arg == "--csv" {
      format = "csv"
    } else if arg == "--svg" {
      format = "svg"
    } else if arg == "--summary" {
      format = "summary"
    } else if arg == "--precise" {
      high_precision = true
    } else if arg == "--demo" {
      demo = true
    } else if arg == "--fail-on-fatal" {
      fail_on_fatal = true
    } else if arg == "--fail-on-error" {
      fail_on_error = true
    } else if arg == "--fail-on-regression" {
      fail_on_regression = true
    } else if arg == "--compare" {
      match next_val(arg) {
        Ok(base_path) =>
          match next_val(arg) {
            Ok(cand_path) => compare_pair = Some((base_path, cand_path))
            Err(_) =>
              return Err(
                "option --compare requires BASELINE and CANDIDATE paths",
              )
          }
        Err(_) =>
          return Err("option --compare requires BASELINE and CANDIDATE paths")
      }
    } else if arg == "-" {
      inputs.push("-")
    } else if arg == "-o" || arg == "--output" {
      match next_val(arg) {
        Ok(v) => output = Some(v)
        Err(e) => return Err(e)
      }
    } else if arg == "--rules" {
      match next_val(arg) {
        Ok(v) => rules_path = Some(v)
        Err(e) => return Err(e)
      }
    } else if arg == "--merge-window" {
      match next_val(arg) {
        Ok(v) =>
          match parse_seconds_ms(v) {
            Some(ms) => merge_window_ms = ms
            None => return Err("invalid --merge-window seconds: \{v}")
          }
        Err(e) => return Err(e)
      }
    } else if arg == "--silence" {
      match next_val(arg) {
        Ok(v) =>
          match parse_seconds_ms(v) {
            Some(ms) => silence_threshold_ms = ms
            None => return Err("invalid --silence seconds: \{v}")
          }
        Err(e) => return Err(e)
      }
    } else if arg == "--burst" {
      match next_val(arg) {
        Ok(v) =>
          match parse_pos_int64(v) {
            Some(n) if n >= 1L && n <= 2147483647L =>
              burst_min_count = n.to_int()
            _ => return Err("invalid --burst count: \{v}")
          }
        Err(e) => return Err(e)
      }
    } else if arg == "--node" {
      match next_val(arg) {
        Ok(v) => nodes.push(v)
        Err(e) => return Err(e)
      }
    } else if arg == "--category" {
      match next_val(arg) {
        Ok(v) =>
          match @app.parse_category(v) {
            Some(cat) => categories.push(cat)
            None => return Err("unknown --category: \{v}")
          }
        Err(e) => return Err(e)
      }
    } else if arg == "--min-level" {
      match next_val(arg) {
        Ok(v) =>
          match @app.parse_level(v) {
            Some(lv) => min_level = Some(lv)
            None => return Err("unknown --min-level: \{v}")
          }
        Err(e) => return Err(e)
      }
    } else if arg == "--from" {
      match next_val(arg) {
        Ok(v) =>
          match parse_seconds_ms(v) {
            Some(ms) => from_offset_ms = Some(ms)
            None => return Err("invalid --from seconds: \{v}")
          }
        Err(e) => return Err(e)
      }
    } else if arg == "--to" {
      match next_val(arg) {
        Ok(v) =>
          match parse_seconds_ms(v) {
            Some(ms) => to_offset_ms = Some(ms)
            None => return Err("invalid --to seconds: \{v}")
          }
        Err(e) => return Err(e)
      }
    } else if arg.has_prefix("-") {
      return Err("unknown option \{arg}")
    } else {
      inputs.push(arg)
    }
    i = i + 1
  }
  match (from_offset_ms, to_offset_ms) {
    (Some(f), Some(t)) if f > t =>
      return Err("option --from cannot exceed --to")
    _ => ()
  }
  if compare_pair is Some(_) && (format == "csv" || format == "svg") {
    return Err(
      "option --compare supports Markdown (default), --json, and --summary only",
    )
  }
  Ok({
    inputs,
    compare_pair,
    output,
    rules_path,
    format,
    high_precision,
    demo,
    show_help,
    fail_on_fatal,
    fail_on_error,
    fail_on_regression,
    options: { merge_window_ms, silence_threshold_ms, burst_min_count, },
    filter: { nodes, categories, min_level, from_offset_ms, to_offset_ms, },
  })
}

///|
async fn write_stderr(msg : String) -> Unit {
  @stdio.stderr.write(@utf8.encode("\{msg}\n")) catch {
    _ => ()
  }
}

///|
async fn read_input_source(path : String) -> String {
  if path == "-" {
    let raw_bytes = @stdio.stdin.read_all() catch {
      _ => {
        write_stderr("error: failed to read stdin")
        @env.exit(1)
      }
    }
    @utf8.decode(raw_bytes) catch {
      _ => {
        write_stderr("error: stdin is not valid UTF-8")
        @env.exit(1)
      }
    }
  } else {
    @fs.read_text(path) catch {
      _ => {
        write_stderr("error: cannot read \{path}")
        @env.exit(1)
      }
    }
  }
}

///|
async fn emit_output(output : String?, rendered : String) -> Unit {
  match output {
    Some(path) =>
      try {
        @fs.write_text(path, rendered)
        write_stderr("wrote \{path}")
      } catch {
        _ => {
          write_stderr("error: cannot write \{path}")
          @env.exit(1)
        }
      }
    None => println(rendered)
  }
}

///|
async fn main {
  let cfg = match parse_args(@env.args()) {
    Ok(c) => c
    Err(msg) => {
      write_stderr("error: \{msg}\n")
      write_stderr(usage())
      @env.exit(2)
    }
  }
  if cfg.show_help {
    println(usage())
    return
  }
  let custom_rules = match cfg.rules_path {
    Some(rpath) => {
      let raw = @fs.read_text(rpath) catch {
        _ => {
          write_stderr("error: cannot read rules file \{rpath}")
          @env.exit(1)
        }
      }
      @app.parse_rules_text(raw)
    }
    None => []
  }
  match cfg.compare_pair {
    Some((base_path, cand_path)) => {
      let base_text = read_input_source(base_path)
      let cand_text = read_input_source(cand_path)
      let base_report = @app.analyze_filtered(
        @app.parse_log_with_rules(base_text, custom_rules),
        cfg.options,
        cfg.filter,
      )
      let cand_report = @app.analyze_filtered(
        @app.parse_log_with_rules(cand_text, custom_rules),
        cfg.options,
        cfg.filter,
      )
      let diff = @app.compare_reports(base_report, cand_report)
      let rendered = if cfg.format == "json" {
        @app.render_comparison_json(diff)
      } else if cfg.format == "summary" {
        @app.render_comparison_summary(diff)
      } else {
        @app.render_comparison_markdown(diff)
      }
      emit_output(cfg.output, rendered)
      if cfg.fail_on_regression && diff.verdict == "REGRESSION" {
        @env.exit(5)
      }
      return
    }
    None => ()
  }
  let parsed = if cfg.demo || cfg.inputs.is_empty() {
    @app.parse_log_with_rules(@app.sample_log(), custom_rules)
  } else {
    let texts : Array[String] = []
    for path in cfg.inputs {
      texts.push(read_input_source(path))
    }
    @app.parse_logs_with_rules(texts, custom_rules)
  }
  let report = @app.analyze_filtered(parsed, cfg.options, cfg.filter)
  let rendered = if cfg.format == "json" {
    @app.render_json(report)
  } else if cfg.format == "csv" {
    @app.render_csv(report)
  } else if cfg.format == "svg" {
    @app.render_svg_timeline(report)
  } else if cfg.format == "summary" {
    @app.render_summary(report)
  } else if cfg.high_precision {
    @app.render_markdown_precise(report)
  } else {
    @app.render_markdown(report)
  }
  emit_output(cfg.output, rendered)
  if cfg.fail_on_fatal && report.fatal_count > 0 {
    @env.exit(3)
  }
  if cfg.fail_on_error && (report.error_count > 0 || report.fatal_count > 0) {
    @env.exit(4)
  }
}
