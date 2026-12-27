# Roadmap

按真实机器人联调需求排的演进路线，欢迎提 Issue 讨论优先级。

## 已完成（v0.2.0）

- [x] 带时区偏移的 ISO-8601 时间戳解析（`Z` / `±HH:MM` / `±HHMM`）与严格闰年校验
- [x] 自定义分类规则文件（`--rules FILE`，`category: kw1, kw2`），适配不同机器人传感器平台
- [x] CLI 阈值参数：`--merge-window` / `--silence` / `--burst` 与 CI 门禁退出码 `--fail-on-fatal` / `--fail-on-error`
- [x] 定向筛选参数：`--node` / `--category` / `--min-level` / `--from` / `--to`
- [x] 多文件合并分析（多个节点各自的日志文件按时间对齐）
- [x] 报告故障率时间趋势（按分钟分桶的 WARN/ERROR/FATAL 统计与柱状图）
- [x] 多子系统关联故障链自动诊断（雷达/相机 → 定位 TF → 导航、电源 → 执行器 → 急停、严重故障 → 静默）
- [x] `wasm-gc` 离线网页版日志时间线查看器（`cmd/wasm` + `web/`）

## 下一阶段计划

- [ ] stdin 管道流输入，支持 `ros2 launch ... | ros2-log-timeline -`
- [ ] rosbag2 / MCAP 元数据读取，把日志事件和话题录制时间对齐
- [ ] 与 Foxglove Studio 时间线联动：导出可导入的事件标注 JSON
- [ ] 节点上下线生命周期状态机重建（configure / activate / deactivate）
- [ ] 实时 tail 监控模式：日志流爆发时即时告警
