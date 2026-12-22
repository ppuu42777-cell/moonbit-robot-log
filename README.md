# ros2-log-timeline

用 [MoonBit](https://www.moonbitlang.com) 写的机器人日志结构化工具：把 ROS 2
日志解析成结构化条目，自动分类故障、合并重复报错、标注恢复与静默间隔，
输出一份可直接贴进排障记录的**故障时间线报告**（Markdown / JSON）。

> Parse ROS 2 robot logs into a structured fault timeline report
> (Markdown / JSON), written in MoonBit. Pure library core + thin native CLI,
> 17 unit tests, no third-party dependencies.

## 为什么做这个

履带特种机器人真机联调时，底盘通信、激光雷达、工业相机、三维建图、导航
几个节点同时刷日志。出了问题靠 `grep ERROR` 很难回答三个问题：

1. 故障按时间顺序到底先发生什么、后发生什么？
2. 同一个错误刷了 200 遍，是一个事件还是 200 个事件？
3. 节点后来恢复了没有？中间有没有一段完全没输出（卡死/崩溃/断电）？

这个工具就是把这三件事自动化：解析 → 分类 → 合并事件 → 时间线报告。

## 功能

- **多格式解析**：rcl 默认格式 `[INFO] [epoch] [node]: msg`、
  `ros2 launch` 前缀格式、ISO 时间戳格式；`WARNING` 别名、冒号可省。
- **续行处理**：堆栈跟踪等多行消息自动挂到上一条记录，不丢失上下文。
- **故障分类**：急停 / 激光雷达 / 相机 / 定位 TF / 导航规划 / 执行器底盘 /
  电源电池 / 通信 / 传感器 / 生命周期，中英关键词；设备类优先于通用通信类
  （"lidar packet timeout" 归雷达，不归通信）。
- **事件合并**：同节点同分类、30 秒内的重复故障合并为一个事件，
  标出次数、最高级别、是否爆发（≥3 次）。
- **恢复检测**：事件后同节点出现 INFO 及以下日志视为恢复，算出恢复耗时。
- **静默间隔**：超过 60 秒无任何输出的时间段单独列出，提示卡死/崩溃/断电。
- **双格式输出**：Markdown 报告给人看，JSON 给脚本/看板用。
- **乱序容忍**：多进程合并日志按时间戳重排，时间线始终正确。

## 快速开始

需要 MoonBit 工具链（`moon`）。安装见
[moonbitlang.com/download](https://www.moonbitlang.com/download/)，
Linux/macOS 一条命令：

```bash
curl -fsSL https://cli.moonbitlang.com/install/unix.sh | bash
```

运行（无参数 = 分析内置合成样例日志，直接看效果）：

```bash
moon run cmd/main
```

分析自己的日志：

```bash
moon run cmd/main -- robot.log                 # Markdown 报告打到终端
moon run cmd/main -- robot.log -o report.md    # 写到文件
moon run cmd/main -- robot.log --json -o report.json
moon run cmd/main -- --help
```

构建原生二进制：

```bash
moon build --target native
```

跑测试：

```bash
moon test
```

## 样例

`examples/sample_ros2.log` 是一段合成的履带机器人外场日志（非真实数据）：
雷达超时爆发 → TF 外推警告 → 相机丢帧带堆栈 → 电池低压 → 履带电机过流 →
急停 → 93 秒静默 → 重启恢复。

生成好的报告在 `examples/sample_report.md` 和 `examples/sample_report.json`，
节选：

| 起始 | 持续 | 节点 | 分类 | 次数 | 最高级别 | 爆发 | 恢复 |
|---|---|---|---|---|---|---|---|
| +00:12.300 | 6.0s | lidar_driver | 激光雷达 (lidar) | 4 | ERROR | 是 | 是（6.7s 后） |
| +00:30.500 | 2.0s | slam_toolbox | 定位/TF (localization_tf) | 2 | WARN | 否 | 未见恢复 |
| +01:17.000 | 0.0s | chassis_driver | 急停 (emergency_stop) | 1 | FATAL | 否 | 是（93.0s 后） |

## 作为库使用

核心逻辑是纯函数，无 IO，可独立引用：

```moonbit
let report = @ros2-log-timeline.analyze_text(log_text)
let markdown = @ros2-log-timeline.render_markdown(report)
let json = @ros2-log-timeline.render_json(report)
```

阈值可调（合并窗口 / 静默阈值 / 爆发次数）：

```moonbit
let parsed = @ros2-log-timeline.parse_log(log_text)
let report = @ros2-log-timeline.analyze_with(parsed, {
  merge_window_ms: 10000L,
  silence_threshold_ms: 30000L,
  burst_min_count: 5,
})
```

## 项目结构

```
├── types.mbt                     # Level / Category / LogEntry / Report 等类型
├── parse.mbt                     # 日志行解析 + 故障分类
├── analyze.mbt                   # 事件合并 / 恢复 / 静默 / 节点统计
├── render.mbt                    # Markdown / JSON 渲染
├── sample.mbt                    # 内置合成样例日志
├── ros2_log_timeline_test.mbt    # 黑盒测试（公开 API）
├── ros2_log_timeline_wbtest.mbt  # 白盒测试（内部解析辅助函数）
├── cmd/main/main.mbt             # CLI 入口（native，文件 IO）
├── examples/                     # 样例日志 + 生成的报告
└── docs/ROADMAP.md               # 后续计划
```

设计原则：库纯函数、CLI 只做 IO，这样解析/分析/渲染全部可单测，
也方便以后编到 Wasm 做网页版日志查看器。

## 已知限制

- 分类靠关键词推断，不是语义理解；新设备的报错可能落到"未分类"。
- ISO 时间戳按 UTC 处理，不带时区偏移。
- 时间戳精度到毫秒（ROS 2 纳秒尾数截断）。
- 恢复判定是启发式：同节点后续 INFO 即视为恢复，不验证功能真恢复。

## License

Apache-2.0，见 [LICENSE](LICENSE)。
