# ros2-log-timeline

[![CI](https://github.com/ppuu42777-cell/moonbit-robot-log/actions/workflows/ci.yml/badge.svg)](https://github.com/ppuu42777-cell/moonbit-robot-log/actions/workflows/ci.yml)
[![mooncakes.io](https://img.shields.io/badge/mooncakes.io-0.2.0-purple.svg)](https://mooncakes.io/docs/ppuu42777-cell/ros2-log-timeline)
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache--2.0-blue.svg)](LICENSE)

用 [MoonBit](https://www.moonbitlang.com)（`moonc >= 1.0.0-rc3`）编写的 ROS 2 机器人日志结构化分析与故障时间线工具：将杂乱的多节点日志解析为结构化事件，自动完成故障分类、重复报错合并、恢复检测、静默断档识别、分钟级故障率趋势分桶与**多子系统关联故障链诊断**，输出 Markdown / JSON / 终端摘要报告，并提供离线 WebAssembly 浏览器查看器。

> Parse ROS 2 robot logs into structured fault timeline & root-cause reports (Markdown / JSON / Wasm), written in pure zero-dependency MoonBit (`moonc >= 1.0.0-rc3`).

## 核心特性

- **多格式与多文件合并解析**：支持 `rcl` 默认格式、`ros2 launch` 进程前缀、带时区偏移的 ISO-8601 时间戳（`Z` / `+08:00` / `-05:00` / `+0530`）与严格公历闰年校验；自动挂载堆栈续行，支持多文件按 UTC 毫秒重排合并（`parse_logs`）。
- **可扩展故障分类引擎**：内置急停、激光雷达、相机、定位 TF、导航规划、执行器底盘、电源电池、通信、传感器、生命周期 10 类中英关键词规则，并支持通过 `--rules` 或 `parse_rules_text` 注入厂商自定义硬件规则（如 `livox` / `hikrobot` / `vesc`）。
- **事件聚合、恢复检测与静默断档**：同节点同类报错按窗口自动合并（默认 30s），标注次数、最高级别与爆发标记（默认 ≥3 次）；基于后续 `INFO` 推断恢复耗时，单独标出超阈值静默间隔（默认 >60s）。
- **关联故障链诊断与故障率趋势**：自动识别「感知异常 → 定位/TF漂移 → 导航受阻」「电池低压 → 电机/底盘故障 → 急停」「子系统故障 → 急停」「严重故障 → 系统静默」四类经典机器人故障链，并按时间分桶输出故障率趋势。
- **定向筛选与 CI 自动化门禁**：支持按节点 `--node`、分类 `--category`、最低级别 `--min-level`、相对时间窗 `--from`/`--to` 筛选，并提供 `--fail-on-fatal`（退出码 3）/ `--fail-on-error`（退出码 4）用于仿真回归 CI 门禁。
- **纯函数核心库 + 离线 Wasm 网页分析器**：核心库零 IO、零第三方依赖，可同时编译为 `native` / `js` / `wasm` / `wasm-gc`；`web/` 目录内置 62 KB 零宿主导入的 `wasm-gc` 离线网页分析器，浏览器拖入 `.log` 即看报告。

## 安装与快速开始

需要 MoonBit 工具链（`moonc >= 1.0.0-rc3`，安装见 [moonbitlang.com/download](https://www.moonbitlang.com/download/)）：

```bash
# 作为 MoonBit 库引入（mooncakes.io）
moon add ppuu42777-cell/ros2-log-timeline
```

从源码运行与验证：

```bash
git clone https://github.com/ppuu42777-cell/moonbit-robot-log.git
cd moonbit-robot-log

moon check --deny-warn          # 静态检查（零告警）
moon test --target all          # 在 wasm / wasm-gc / js / native 全目标运行全部测试
moon build --target native --release cmd/main
```

### CLI 使用示例

```bash
# 1. 运行内置履带机器人合成样例（终端精简摘要）
moon run cmd/main -- --demo --summary

# 2. 生成 Markdown / JSON 完整报告
moon run cmd/main -- examples/sample_ros2.log -o report.md
moon run cmd/main -- examples/sample_ros2.log --json -o report.json

# 3. 合并多个节点的跨时区日志 + 加载厂商自定义规则 + 调节阈值
moon run cmd/main -- \
  examples/multi_node_field/perception.log \
  examples/multi_node_field/chassis.log \
  --rules examples/multi_node_field/custom_rules.txt \
  --merge-window 20 --silence 45 --burst 3 --summary

# 4. 定向筛选与 CI 回归门禁
moon run cmd/main -- examples/sample_ros2.log --node chassis_driver --min-level ERROR --fail-on-fatal
```

### 离线浏览器（`wasm-gc`）演示

```bash
# 重新编译 Wasm 包（可选，仓库已包含构建产物 web/ros2_log_timeline.wasm）
bash scripts/build-web.sh

# 启动本地静态服务后浏览器打开 http://localhost:8765
python3 -m http.server 8765 -d web
```

## 作为库使用

```moonbit
let rules = @ros2-log-timeline.parse_rules_text("lidar: mid360, livox\n")
let parsed = @ros2-log-timeline.parse_logs_with_rules([lidar_log, chassis_log], rules)
let report = @ros2-log-timeline.analyze_filtered(
  parsed,
  { merge_window_ms: 15000L, silence_threshold_ms: 45000L, burst_min_count: 3 },
  { ..@ros2-log-timeline.default_filter(), min_level: Some(@ros2-log-timeline.Warn) },
)
let md = @ros2-log-timeline.render_markdown(report)
let json = @ros2-log-timeline.render_json(report)
```

更多可执行示例见 [README.mbt.md](README.mbt.md)。

## 项目结构

```text
├── types.mbt                     # Level / Category / Filter / TimeBucket / FaultChain / Report
├── rules.mbt                     # 内置与可扩展自定义分类规则引擎
├── parse.mbt                     # 多格式与 ISO 时区解析、续行挂载、多日志合并
├── filter.mbt                    # 按节点 / 分类 / 级别 / 时间窗筛选
├── correlations.mbt              # 故障率时间分桶与多子系统关联故障链检测
├── analyze.mbt                   # 事件合并、爆发识别、恢复检测与静默分析
├── render.mbt                    # Markdown / JSON / 终端摘要渲染
├── sample.mbt                    # 内置履带机器人合成样例日志
├── ros2_log_timeline_test.mbt    # 核心公开 API 黑盒测试
├── ros2_log_timeline_wbtest.mbt  # 内部时间戳/日历辅助函数白盒测试
├── edge_cases_test.mbt           # 边界条件、转义、三跳故障链与千行压测
├── cmd/main/                     # 原生 CLI（支持多文件/自定义规则/筛选/CI门禁）
├── cmd/wasm/                     # wasm-gc 导出桥接层（零宿主导入）
├── web/                          # 离线浏览器拖拽分析器（HTML/CSS/JS + .wasm）
├── examples/                     # 单文件与跨时区多文件样例日志及参考报告
└── .github/workflows/ci.yml      # 三平台（Linux/macOS/Windows）持续集成
```

## License

Apache-2.0，见 [LICENSE](LICENSE)。
