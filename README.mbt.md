# ros2-log-timeline

A zero-dependency [MoonBit](https://www.moonbitlang.com) library, native CLI, and `wasm-gc` offline browser analyzer that turns noisy ROS 2 multi-node robot logs into structured **fault timeline & root-cause reports** (Markdown / JSON / compact CI summary).

- **Repository**: [github.com/ppuu42777-cell/moonbit-robot-log](https://github.com/ppuu42777-cell/moonbit-robot-log)
- **License**: Apache-2.0

## Installation

Add the library to an existing MoonBit module:

```bash
moon add ppuu42777-cell/ros2-log-timeline
```

Or build the standalone native CLI from source:

```bash
git clone https://github.com/ppuu42777-cell/moonbit-robot-log.git
cd moonbit-robot-log
moon build --target native --release cmd/main
```

## Features

- **Multi-format ROS 2 parser**: `rcl` default format, `ros2 launch` process-prefixed lines, ISO-8601 timestamps with timezone offsets (`Z`, `+08:00`, `-05:00`, `+0530`), strict Gregorian leap-year validation, continuation/stack-trace attachment, and chronological multi-file merging (`parse_logs`).
- **Extensible fault classification**: 10 built-in bilingual (EN + 中文) robot subsystem categories plus custom vendor rules (`parse_rules_text` / `classify_with_rules`) checked ahead of built-ins.
- **Incident aggregation & diagnostics**: Merges repeated faults per `(node, category)` within a tunable window, detects bursts, tracks per-node recovery latency, flags silence gaps, buckets fault rates over time (`TimeBucket`), and correlates multi-subsystem **root-cause fault chains** (`FaultChain`).
- **Focused filtering & dual renderers**: Filter by node, category, minimum severity, or relative time window (`Filter` / `analyze_filtered`), and render Markdown, JSON, or one-screen CI summaries (`render_markdown`, `render_json`, `render_summary`).
- **Native CLI + Offline Wasm Viewer**: Native CLI supports multi-file merge, custom rules, threshold flags, and CI gate exit codes (`--fail-on-fatal`, `--fail-on-error`); `cmd/wasm` compiles to a 62 KB zero-import `wasm-gc` bundle powering `web/index.html`.

## Library Usage

```mbt check
///|
test "parse with custom rules, analyze fault chains, and render reports" {
  let rules = @ros2-log-timeline.parse_rules_text("lidar: mid360, livox\n")
  let log =
    #|[2026-12-26T18:00:00.000+08:00] [INFO] [mid360]: livox started
    #|[2026-12-26T18:00:05.000+08:00] [ERROR] [mid360]: mid360 timeout
    #|[2026-12-26T18:00:06.000+08:00] [ERROR] [mid360]: mid360 timeout
    #|[2026-12-26T18:00:07.000+08:00] [ERROR] [mid360]: mid360 timeout
    #|[2026-12-26T10:00:12.000Z] [WARN] [slam]: tf2 extrapolation error
    #|[2026-12-26T10:00:20.000Z] [INFO] [mid360]: livox recovered
  let parsed = @ros2-log-timeline.parse_log_with_rules(log, rules)
  let report = @ros2-log-timeline.analyze(parsed)
  assert_eq(report.incidents.length(), 2)
  assert_eq(report.incidents[0].burst, true)
  assert_eq(report.incidents[0].recovered, true)
  assert_eq(report.fault_chains.length(), 1)
  assert_eq(report.fault_chains[0].pattern, "perception_to_localization")
  assert_eq(
    @ros2-log-timeline.render_json(report).contains("\"fault_chains\""),
    true,
  )
}
```

## CLI Quick Start

```bash
# Built-in synthetic robot field log demo
moon run cmd/main -- --demo --summary

# Merge multi-node logs across timezones with vendor rules and CI exit gate
moon run cmd/main -- \
  examples/multi_node_field/perception.log \
  examples/multi_node_field/chassis.log \
  --rules examples/multi_node_field/custom_rules.txt \
  --merge-window 20 --silence 45 --fail-on-fatal -o report.md
```
