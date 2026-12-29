# ros2-log-timeline

[![CI](https://github.com/ppuu42777-cell/moonbit-robot-log/actions/workflows/ci.yml/badge.svg)](https://github.com/ppuu42777-cell/moonbit-robot-log/actions/workflows/ci.yml)
[![Pages](https://github.com/ppuu42777-cell/moonbit-robot-log/actions/workflows/pages.yml/badge.svg)](https://ppuu42777-cell.github.io/moonbit-robot-log/)
[![mooncakes.io](https://img.shields.io/badge/mooncakes.io-0.4.2-purple.svg)](https://mooncakes.io/docs/ppuu42777-cell/ros2-log-timeline)
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache--2.0-blue.svg)](LICENSE)

- **在线 Wasm 工作台（免安装直接体验）**：[https://ppuu42777-cell.github.io/moonbit-robot-log/](https://ppuu42777-cell.github.io/moonbit-robot-log/)
- **MoonBit 包仓库（mooncakes.io）**：[ppuu42777-cell/ros2-log-timeline](https://mooncakes.io/docs/ppuu42777-cell/ros2-log-timeline)

用 [MoonBit](https://www.moonbitlang.com)（`moonc >= 1.0.0-rc3`）编写的零第三方依赖 ROS 2 机器人日志诊断库、原生命令行工具与离线 `wasm-gc` 浏览器工作台：将杂乱的多节点日志解析为纳秒级结构化事件，自动完成故障分类、O(N) 重复报错聚合、恢复检测、静默断档与**节点静默失联**识别、**时钟跳变异常**检测、**多子系统关联故障链与排障建议**、**纯 MoonBit 矢量 SVG 泳道因果图**与**版本稳定性回归对比**，输出 Markdown / JSON / RFC-4180 CSV / SVG / 终端摘要报告。

![ROS 2 Multi-Node Fault Timeline SVG](examples/sample_timeline.svg)

> Zero-dependency MoonBit library, native CLI & `wasm-gc` Studio for ROS 2 robot log fault timelines, vector SVG swimlane causal graphs, silent node dropouts, clock-jump detection, and version regression CI gates (`moonc >= 1.0.0-rc3`).

## 功能矩阵

| 维度 | 核心能力 |
| :--- | :--- |
| **多格式与高精度解析** | 自动剥离 UTF-8 BOM 与 `RCUTILS_COLORIZED_OUTPUT=1` / `ros2 launch` ANSI 彩色转义码；支持 `rcl` 默认格式、`ros2 launch` 进程前缀、`launch.log` 无括号 epoch、带时区偏移与 Python 逗号小数秒的 ISO-8601（`Z`/`±HH:MM`/`±HHMM`）、ROS 2 `/rosout` JSONL（含平铺与标准嵌套 `stamp: {sec, nanosec}`）及 **`ros2 topic echo /rosout` 多文档 YAML 流**（自动识别 `---`、`sec`/`nanosec` 与数值级别 `10..50`）；保留完整纳秒精度（`sub_ms_ns`，CLI `--precise` / `render_markdown_precise` 可选展开纳秒时间线）与 `Int64` 溢出防护；自动挂载堆栈续行并对 `Unknown` 条目二次分类。 |
| **可扩展分类引擎** | 内置 10 类中英双语机器人子系统规则（含 DDS/RMW/Nav2/BMS/底盘驱动关键词），支持 `--rules` / `parse_rules_text` 注入厂商自定义硬件与优先级规则（自定义规则按行序优先于内置规则生效，可覆盖默认分类）。 |
| **O(N) 诊断与异常检测** | 哈希索引事件聚合与二分查找恢复耗时；自适应分桶时间趋势（防跨天/1970→2026 时钟跳变 OOM）；全局静默断档 + 单节点静默失联（`NodeDropout`）+ 时钟前/后跳变检测（`ClockAnomaly`）+ 0–100 系统健康评分。 |
| **根因链与排障建议** | 自动识别 5 类经典机器人故障链（感知→定位/TF→导航、电源→执行器→急停、子系统→急停、通信/DDS→下游子系统、严重故障→静默），每条链路附带针对性现场排障建议。 |
| **版本对比与 CI 门禁** | `--compare BASELINE.log CANDIDATE.log` 量化版本间健康分变化、新增/恶化/消除故障，输出 `REGRESSION`/`IMPROVED`/`STABLE` 结论；支持 `--fail-on-fatal`(3) / `--fail-on-error`(4) / `--fail-on-regression`(5) 与 Unix `stdin`（`-`）管道。 |
| **多端输出与 Wasm 工作台** | Markdown（含 `--precise` 纳秒时间线选项）/ JSON / RFC-4180 CSV / **纯 MoonBit 矢量 SVG 泳道因果图** / 终端摘要五格式输出；`cmd/wasm` 编译为约 129 KB 零宿主导入 `wasm-gc` 模块，驱动 `web/` 在线/离线工作台（实时 SVG 泳道图、4 场景预设一键切换、多文件隔离合并、实时筛选与浏览器端版本回归 Diff）。 |

## 安装与快速开始

需要 MoonBit 工具链（`moonc >= 1.0.0-rc3`，安装见 [moonbitlang.com/download](https://www.moonbitlang.com/download/)）：

```bash
# 作为 MoonBit 库引入（mooncakes.io）
moon add ppuu42777-cell/ros2-log-timeline
```

从源码构建与验证：

```bash
git clone https://github.com/ppuu42777-cell/moonbit-robot-log.git
cd moonbit-robot-log

moon check --deny-warn          # 静态检查（零告警）
moon test --target all          # 在 wasm / wasm-gc / js / native 全目标运行全部测试
moon bench --release --target native  # 运行吞吐性能基准测试
moon build --target native --release cmd/main
```

### CLI 使用示例

```bash
# 1. 运行内置履带机器人合成样例（终端摘要 / Markdown / JSON / CSV / 矢量 SVG 泳道图）
moon run cmd/main -- --demo --summary
moon run cmd/main -- examples/sample_ros2.log -o report.md
moon run cmd/main -- examples/sample_ros2.log --precise -o report_ns.md
moon run cmd/main -- examples/sample_ros2.log --json -o report.json
moon run cmd/main -- examples/sample_ros2.log --csv -o faults.csv
moon run cmd/main -- examples/sample_ros2.log --svg -o timeline.svg

# 2. 解析带 ANSI 颜色的 ros2 launch、/rosout JSONL 与 ros2 topic echo /rosout YAML 流
moon run cmd/main -- examples/nav2_bringup_ansi.log --summary
moon run cmd/main -- examples/rosout_stream.jsonl --summary
moon run cmd/main -- examples/rosout_echo.yaml --svg -o rosout_timeline.svg

# 3. 合并多个节点的跨时区日志 + 加载厂商自定义规则 + 调节阈值
moon run cmd/main -- \
  examples/multi_node_field/perception.log \
  examples/multi_node_field/chassis.log \
  --rules examples/multi_node_field/custom_rules.txt \
  --merge-window 20 --silence 45 --burst 3 --summary

# 4. 版本稳定性回归对比与 CI 自动化门禁（回归时退出码 5）
moon run cmd/main -- \
  --compare examples/regression_v1.log examples/regression_v2.log \
  --summary --fail-on-regression

# 5. Unix stdin 管道模式（支持直接接 ros2 topic echo /rosout 实时生成 SVG 泳道图）
cat examples/rosout_echo.yaml | moon run cmd/main -- - --svg -o live_timeline.svg
```

### 在线与离线浏览器（`wasm-gc`）演示

直接访问在线演示页：**[https://ppuu42777-cell.github.io/moonbit-robot-log/](https://ppuu42777-cell.github.io/moonbit-robot-log/)**（所有计算均在浏览器本地 `wasm-gc` 中完成，日志零上传）。

也可以本地重新构建并启动：

```bash
# 重新编译 Wasm 包（可选，仓库已包含构建产物 web/ros2_log_timeline.wasm）
bash scripts/build-web.sh

# 启动本地静态服务后浏览器打开 http://localhost:8765
python3 -m http.server 8765 -d web
```

## 性能基准（`moon bench --release --target native`）

在 Windows x86_64（`moonc v1.0.0-rc3`，native release）上的实测结果，验证 O(N) 哈希索引随日志规模呈严格线性扩展（~17 万行/秒）：

| 基准项 | 均值 ± 标准差 | 吞吐量 |
| :--- | :--- | :--- |
| `parse_and_analyze_1k`（1,000 行多节点日志解析 + 分析） | `5.86 ms ± 191 µs` | ~170,600 lines/s |
| `parse_and_analyze_5k`（5,000 行多节点日志解析 + 分析） | `28.56 ms ± 401 µs` | ~175,000 lines/s |
| `full_pipeline_1k`（解析 + 分析 + JSON + Markdown 渲染） | `5.81 ms ± 68 µs` | ~172,000 lines/s |

## 作为库使用

```moonbit
let rules = @ros2-log-timeline.parse_rules_text("lidar: mid360, livox\n")
let parsed = @ros2-log-timeline.parse_logs_with_rules([lidar_log, chassis_log], rules)
let report = @ros2-log-timeline.analyze_filtered(
  parsed,
  { merge_window_ms: 15000L, silence_threshold_ms: 45000L, burst_min_count: 3 },
  { ..@ros2-log-timeline.default_filter(), min_level: Some(@ros2-log-timeline.Warn) },
)
let diff = @ros2-log-timeline.compare_reports(baseline_report, report)
let csv = @ros2-log-timeline.render_csv(report)
```

更多可执行文档测试示例见 [README.mbt.md](README.mbt.md)。

## 项目结构

```text
├── types.mbt                     # Level / Category / ClockAnomaly / NodeDropout / FaultChain / Report
├── rules.mbt                     # 内置与可扩展自定义分类规则引擎
├── parse.mbt                     # ANSI 去色、多格式与 ISO 时区/纳秒解析、时钟跳变检测、多日志合并
├── jsonl.mbt                     # 零依赖 ROS 2 /rosout JSONL 结构化解析器
├── yaml_rosout.mbt               # 零依赖 ros2 topic echo /rosout 多文档 YAML 流解析器
├── filter.mbt                    # 按节点 / 分类 / 级别 / 时间窗筛选
├── correlations.mbt              # 自适应分桶（防 OOM）与 5 类关联故障链及排障建议
├── analyze.mbt                   # O(N) 哈希聚合、二分恢复检测、静默/失联检测与系统健康评分
├── diff.mbt                      # 版本稳定性对比与回归结论判定（Markdown/JSON/Summary）
├── render.mbt                    # Markdown / JSON / RFC-4180 CSV / 终端摘要渲染
├── svg.mbt                       # 纯 MoonBit 矢量 SVG 多节点泳道与因果箭头时间线渲染器
├── sample.mbt                    # 内置 4 套机器人场景合成样例与回归对比样例
├── *_test.mbt / *_wbtest.mbt     # 75 项黑盒/白盒/边界/模糊/不变量测试 + moon bench 吞吐基准
├── cmd/main/                     # 原生 CLI（多文件 / stdin / --svg / --csv / --compare / CI 门禁）
├── cmd/wasm/                     # wasm-gc 导出桥接层（零宿主导入、SVG/多文件/筛选/回归对比）
├── web/                          # 在线/离线 Wasm 工作台（实时 SVG 泳道图 + 4 预设 + Diff 面板）
├── examples/                     # 合成现场、多节点跨时区、ANSI、JSONL、/rosout YAML、SVG 与回归样例
├── .github/workflows/ci.yml      # Linux / Windows 双平台持续集成（check / fmt / build / test / bench / smoke）
└── .github/workflows/pages.yml   # GitHub Pages 自动构建并部署 wasm-gc 在线演示页
```

## License

Apache-2.0，见 [LICENSE](LICENSE)。
