# Roadmap

按真实机器人联调需求排的演进路线，欢迎提 Issue 讨论优先级。

## 已完成（v0.2.0 – v0.4.1）

- [x] 带时区偏移的 ISO-8601 时间戳解析（`Z` / `±HH:MM` / `±HHMM` / `±HH`）、Python 逗号小数秒与严格闰年校验
- [x] 纳秒精度保留（`sub_ms_ns`）、`--precise` 高精度时间线输出与 `Int64` 溢出防护
- [x] 多格式扩展：`RCUTILS_COLORIZED_OUTPUT=1` ANSI 自动去色、UTF-8 BOM 剥离、ROS 2 `/rosout` JSONL（平铺及嵌套 `stamp`）与 `ros2 topic echo /rosout` 多文档 YAML 流
- [x] 自定义分类规则文件（`--rules FILE`，行序即优先级，可覆盖内置规则），适配不同机器人传感器平台
- [x] CLI 阈值与门禁：`--merge-window` / `--silence` / `--burst`、`--fail-on-fatal`(3) / `--fail-on-error`(4) / `--fail-on-regression`(5) 与 `stdin` (`-`) 管道流输入
- [x] 定向筛选与多文件合并：`--node` / `--category` / `--min-level` / `--from` / `--to` 与跨文件按时间对齐
- [x] O(N) 诊断引擎：自适应分桶故障率趋势（防 1970→2026 时钟跳变 OOM）、5 类关联故障链及排障建议、单节点静默失联、时钟跳变告警与 0–100 健康评分
- [x] 版本稳定性回归对比（`--compare BASE CAND`）与多端输出（Markdown / JSON / RFC-4180 CSV / 纯 MoonBit 矢量 SVG 泳道因果图 / 终端摘要）
- [x] `wasm-gc` 在线/离线网页工作台（`cmd/wasm` + `web/` + GitHub Pages 自动部署）

## 下一阶段计划

- [ ] rosbag2 / MCAP 元数据读取，把日志事件和话题录制时间对齐
- [ ] 与 Foxglove Studio 时间线联动：导出可导入的事件标注 JSON
- [ ] 节点上下线生命周期状态机重建（configure / activate / deactivate）
- [ ] 实时 tail 监控模式：日志流爆发时即时告警
