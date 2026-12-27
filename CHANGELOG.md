# Changelog

## 0.2.0 (2026-12-27)

### Added
- **ISO-8601 timezone offsets & calendar validation**: Support `Z`, `±HH:MM`, `±HHMM`, and `±HH` offsets normalized to UTC epoch ms, plus leap-year and month-day bounds validation (`parse.mbt`).
- **Multi-file chronological log merge**: `parse_logs` / `parse_logs_with_rules` align separate per-node logs without leaking continuation lines across files.
- **Extensible custom classification rules**: New `rules.mbt` module (`ClassificationRule`, `parse_rules_text`, `classify_with_rules`, `parse_category`) and CLI `--rules FILE`.
- **Focused filtering**: New `filter.mbt` (`Filter`, `filter_parsed`, `analyze_filtered`) and CLI `--node`, `--category`, `--min-level`, `--from`, `--to`.
- **Fault-rate time buckets & root-cause fault chains**: New `correlations.mbt` (`build_time_buckets`, `detect_fault_chains`) rendered in Markdown (with ASCII trend bars), JSON, and `render_summary`.
- **CI exit gates**: CLI `--fail-on-fatal` (exit 3), `--fail-on-error` (exit 4), `--summary`, and threshold flags (`--merge-window`, `--silence`, `--burst`).
- **Offline `wasm-gc` browser viewer**: `cmd/wasm` foreign library (`62 KB` zero-import Wasm) + `web/` drag-and-drop analyzer + `scripts/build-web.sh`.
- **Cross-platform CI & `mooncakes.io` packaging**: 3-OS GitHub Actions workflow (`.github/workflows/ci.yml`), `README.mbt.md` executable doc-tests, `.moonignore`, and expanded 42+ test suite.

## 0.1.0 (2026-12-22)

- Initial release: ROS 2 `rcl` / `ros2 launch` / ISO parser, 10-category classifier, incident merging, burst/recovery/silence detection, Markdown/JSON rendering, native CLI, synthetic sample log, and 17 tests.
