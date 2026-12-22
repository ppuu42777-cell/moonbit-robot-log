///|
/// ros2-log-timeline CLI.
///
/// Usage:
///   moon run cmd/main                     # demo on the built-in sample log
///   moon run cmd/main -- robot.log        # Markdown report to stdout
///   moon run cmd/main -- robot.log --json
///   moon run cmd/main -- robot.log -o report.md
///   moon run cmd/main -- --demo --json -o report.json

///|
fn usage() -> String {
  (
    #|ros2-log-timeline - ROS 2 robot log fault timeline report
    #|
    #|Usage:
    #|  ros2-log-timeline [INPUT.log] [--json] [-o OUTPUT]
    #|  ros2-log-timeline --demo [--json] [-o OUTPUT]
    #|
    #|With no INPUT, the built-in synthetic sample log is analyzed.
    #|Options:
    #|  --demo       analyze the built-in sample log
    #|  --json       output JSON instead of Markdown
    #|  -o OUTPUT    write the report to OUTPUT instead of stdout
    #|  -h, --help   show this help
  )
}

///|
async fn main {
  let argv = @env.args()
  let mut input : String? = None
  let mut output : String? = None
  let mut json = false
  let mut demo = false
  let mut i = 1
  while i < argv.length() {
    let arg = argv[i]
    if arg == "-h" || arg == "--help" {
      println(usage())
      return
    } else if arg == "--json" {
      json = true
    } else if arg == "--demo" {
      demo = true
    } else if arg == "-o" {
      i = i + 1
      if i >= argv.length() {
        println("error: -o needs an output path\n")
        println(usage())
        @env.exit(2)
      }
      output = Some(argv[i])
    } else if arg.has_prefix("-") {
      println("error: unknown option \{arg}\n")
      println(usage())
      @env.exit(2)
    } else {
      input = Some(arg)
    }
    i = i + 1
  }
  let text = match input {
    Some(path) if !demo =>
      @fs.read_text(path) catch {
        _ => {
          println("error: cannot read \{path}")
          @env.exit(1)
        }
      }
    _ => @app.sample_log()
  }
  let report = @app.analyze_text(text)
  let rendered = if json {
    @app.render_json(report)
  } else {
    @app.render_markdown(report)
  }
  match output {
    Some(path) =>
      try {
        @fs.write_text(path, rendered)
        println("wrote \{path}")
      } catch {
        _ => {
          println("error: cannot write \{path}")
          @env.exit(1)
        }
      }
    None => println(rendered)
  }
}
