# Changelog

## 0.4.0 (2026-12-27)

### Added
- **Pure-MoonBit vector SVG swimlane fault timeline (`svg.mbt`)**: Zero-dependency `render_svg_timeline(report)` generating responsive `.svg` diagrams with per-node swimlanes, severity-colored incident bars, burst labels, green recovery markers, silence gap bands, per-node dropout tails, and curved causal fault chain arrows; exposed via CLI `--svg` and rendered live in the Wasm browser studio.
- **`ros2 topic echo /rosout` multi-document YAML stream parser (`yaml_rosout.mbt`)**: Auto-detected inside `parse_log` / `parse_log_with_rules` (supports `---` separators, `sec`/`nanosec`, numeric `rcl_interfaces/msg/Log` levels `10..50`, quoted/single-quoted/`|` multiline messages, and clock-jump anomaly tracking).
- **Upgraded Wasm browser studio (`cmd/wasm` + `web/`)**: Embedded live SVG swimlane canvas + `Export SVG`, 4 curated one-click ROS 2 scenario presets (`sample_ansi_nav2_log`, `sample_rosout_yaml_log`, `sample_clock_jump_log`, `sample_log`), and a dedicated **Version Regression Diff** tab powered by `rlt_compare`.

## 0.3.0 (2026-12-27)

### Added
- **ANSI escape stripping & extended ROS 2 formats**: Automatic CSI color stripping (`strip_ansi`), unbracketed `~/.ros/log/*/launch.log` epoch lines, Python `rclpy` comma-decimal ISO timestamps, and a zero-dependency `/rosout` JSONL parser (`jsonl.mbt`) supporting `rcl_interfaces/msg/Log` numeric levels (`10..50`) and `sec`/`nanosec`.
- **Nanosecond precision & overflow safety**: Preserve `sub_ms_ns` (`0..999_999`) for exact sub-millisecond tie-breaking and guard `Int64` timestamp parsing against overflow; re-classify `Unknown` entries using attached stack-trace continuation lines.
- **Clock-jump detection & OOM-safe adaptive bucketing**: Detect `backward_jump` and `forward_jump` clock anomalies before sorting (`ClockAnomaly`), and bound `time_buckets` via `choose_bucket_size_ms` / `build_adaptive_time_buckets` so multi-day or 1970→2026 clock-jump logs never OOM.
- **Per-node silent dropout detection & health score**: Detect nodes that stop logging while peer nodes remain active (`NodeDropout`), add deterministic `0..100` `health_score`, add `comm_to_subsystem` fault chain + actionable `remediation` hints on all chains.
- **Version-to-version stability comparison (`diff.mbt`)**: `compare_reports` + Markdown/JSON/Summary renderers + CLI `--compare BASELINE.log CANDIDATE.log` and `--fail-on-regression` (exit code 5).
- **CSV export & Unix stdin pipeline**: RFC-4180 `render_csv` / CLI `--csv`, stdin `-` input, and clean `stderr` error diagnostics.
- **Upgraded offline `wasm-gc` studio & benchmarks**: Multi-file isolation, live node/category/level filters, CSV download, health/dropout/clock-anomaly UI (`web/`), realistic ROS 2 example corpora, and `moon bench --release` suite (~170k lines/s native).

### Changed
- **O(N) analysis engine**: Replaced linear scans in incident merging, node stats, category counts, and recovery lookups with `Map`-indexed O(N) / O(log K) binary search algorithms.

## 0.2.0 (2026-12-27)

### Added
- **ISO-8601 timezone offsets & calendar validation**: Support `Z`, `±HH:MM`, `±HHMM`, and `±HH` offsets normalized to UTC epoch ms, plus leap-year and month-day bounds validation (`parse.mbt`).
- **Multi-file chronological log merge**: `parse_logs` / `parse_logs_with_rules` align separate per-node logs without leaking continuation lines across files.
- **Extensible custom classification rules**: New `rules.mbt` module (`ClassificationRule`, `parse_rules_text`, `classify_with_rules`, `parse_category`) and CLI `--rules FILE`.
- **Focused filtering**: New `filter.mbt` (`Filter`, `filter_parsed`, `analyze_filtered`) and CLI `--node`, `--category`, `--min-level`, `--from`, `--to`.
- **Fault-rate time buckets & root-cause fault chains**: New `correlations.mbt` (`build_time_buckets`, `detect_fault_chains`) rendered in Markdown (with ASCII trend bars), JSON, and `render_summary`.
- **CI exit gates**: CLI `--fail-on-fatal` (exit 3), `--fail-on-error` (exit 4), `--summary`, and threshold flags (`--merge-window`, `--silence`, `--burst`).
- **Offline `wasm-gc` browser viewer**: `cmd/wasm` foreign library + `web/` drag-and-drop analyzer + `scripts/build-web.sh`.
- **Cross-platform CI & `mooncakes.io` packaging**: Linux/Windows GitHub Actions workflow (`.github/workflows/ci.yml`), `README.mbt.md` executable doc-tests, `.moonignore`, and expanded 46-test suite.

## 0.1.0 (2026-12-22)

- Initial release: ROS 2 `rcl` / `ros2 launch` / ISO parser, 10-category classifier, incident merging, burst/recovery/silence detection, Markdown/JSON rendering, native CLI, synthetic sample log, and 17 tests.
