# ros2-log-timeline

A zero-dependency [MoonBit](https://www.moonbitlang.com) library, native CLI, and `wasm-gc` offline browser analyzer that turns noisy ROS 2 multi-node robot logs into structured **fault timelines, root-cause chains, silent node dropout alerts, and version regression reports** (Markdown / JSON / RFC-4180 CSV / compact CI summary).

- **Live Wasm Browser Demo**: [https://ppuu42777-cell.github.io/moonbit-robot-log/](https://ppuu42777-cell.github.io/moonbit-robot-log/)
- **Repository**: [github.com/ppuu42777-cell/moonbit-robot-log](https://github.com/ppuu42777-cell/moonbit-robot-log)
- **Package**: [ppuu42777-cell/ros2-log-timeline on mooncakes.io](https://mooncakes.io/docs/ppuu42777-cell/ros2-log-timeline)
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

## Feature Matrix

| Area | Capabilities |
| :--- | :--- |
| **Multi-Format Parser** | Automatic UTF-8 BOM & ANSI color escape stripping (`RCUTILS_COLORIZED_OUTPUT=1`); `rcl` default, `ros2 launch` prefixes, unbracketed `launch.log` epoch, ISO-8601 with timezone offsets (`Z`, `±HH:MM`, `±HHMM`) & Python comma decimals, ROS 2 `/rosout` JSONL (both flat and nested `stamp: {sec, nanosec}`), and **`ros2 topic echo /rosout` multi-document YAML streams** (`---`, `sec`/`nanosec`, numeric levels `10..50`); nanosecond precision (`sub_ms_ns`, `--precise` / `render_markdown_precise`) with `Int64` overflow guards and continuation-line reclassification. |
| **Extensible Rules** | 10 built-in bilingual (EN + 中文) robot subsystem categories (including DDS/RMW/Nav2/BMS keywords) plus custom vendor & priority override rules (`parse_rules_text` / `classify_with_rules`, evaluated top-to-bottom before built-ins). |
| **O(N) Diagnostics** | Hash-indexed incident merging & binary-search recovery latency (~170k lines/sec native release); adaptive time buckets (OOM-safe across 1970→2026 clock jumps); global silence gaps, per-node silent dropouts (`NodeDropout`), clock anomalies (`ClockAnomaly`), and a deterministic `0..100` `health_score`. |
| **Causal Chains & Diff** | 5 multi-subsystem root-cause chain detectors with actionable remediation hints; version-to-version stability comparison (`compare_reports`) yielding `REGRESSION` / `IMPROVED` / `STABLE` verdicts for CI gating. |
| **CLI + Offline Wasm** | Native CLI with multi-file merge, Unix stdin pipe (`-`), `--svg`, `--csv`, `--compare`, and exit codes (`3` fatal, `4` error, `5` regression); pure-MoonBit vector SVG swimlane timeline (`render_svg_timeline`); ~126 KB zero-import `wasm-gc` studio powering `web/index.html` with live SVG swimlanes, 4 presets, filters, and in-browser regression Diff. |

## Library Usage

```mbt check
///|
test "parse JSONL + ISO-TZ with custom rules, detect chains, compare versions, and export CSV" {
  let rules = @ros2-log-timeline.parse_rules_text("lidar: mid360, livox\n")
  let baseline_log =
    #|[2026-12-26T18:00:00.000+08:00] [INFO] [mid360]: livox started
    #|[2026-12-26T18:00:05.000+08:00] [WARN] [mid360]: mid360 timeout
    #|[2026-12-26T10:00:10.000Z] [INFO] [mid360]: livox recovered
  let candidate_log =
    #|{"sec": 1798279200, "nanosec": 123456, "level": 20, "name": "mid360", "msg": "livox started"}
    #|{"sec": 1798279205, "nanosec": 0, "level": 40, "name": "mid360", "msg": "mid360 timeout"}
    #|{"sec": 1798279206, "nanosec": 0, "level": 40, "name": "mid360", "msg": "mid360 timeout"}
    #|{"sec": 1798279207, "nanosec": 0, "level": 40, "name": "mid360", "msg": "mid360 timeout"}
    #|[2026-12-26T10:00:12.000Z] [WARN] [slam]: tf2 extrapolation error
    #|[2026-12-26T10:00:20.000Z] [INFO] [mid360]: livox recovered
  let base_rep = @ros2-log-timeline.analyze(
    @ros2-log-timeline.parse_log_with_rules(baseline_log, rules),
  )
  let cand_rep = @ros2-log-timeline.analyze(
    @ros2-log-timeline.parse_log_with_rules(candidate_log, rules),
  )
  assert_eq(cand_rep.incidents.length(), 2)
  assert_eq(cand_rep.incidents[0].burst, true)
  assert_eq(cand_rep.fault_chains[0].pattern, "perception_to_localization")
  let diff = @ros2-log-timeline.compare_reports(base_rep, cand_rep)
  assert_eq(diff.verdict, "REGRESSION")
  assert_eq(@ros2-log-timeline.render_csv(cand_rep).contains("mid360"), true)
  let svg = @ros2-log-timeline.render_svg_timeline(cand_rep)
  assert_eq(svg.contains("marker-end=\"url(#rlt-arrow)\""), true)
  let yaml_rep = @ros2-log-timeline.analyze_text(
    @ros2-log-timeline.sample_rosout_yaml_log(),
  )
  assert_eq(yaml_rep.total_entries, 9)
}
```

## CLI Quick Start

```bash
# Built-in synthetic robot field log demo & CSV export
moon run cmd/main -- --demo --summary
moon run cmd/main -- examples/rosout_stream.jsonl --csv -o faults.csv

# Analyze ANSI-colored ros2 launch logs or pipe directly from stdin
moon run cmd/main -- examples/nav2_bringup_ansi.log --summary
cat examples/rosout_stream.jsonl | moon run cmd/main -- - --summary

# Compare two firmware runs and fail CI (exit 5) on regression
moon run cmd/main -- \
  --compare examples/regression_v1.log examples/regression_v2.log \
  --summary --fail-on-regression
```
