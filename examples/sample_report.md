# 机器人日志故障时间线报告

## 概览

| 指标 | 值 |
|---|---|
| 日志总行数 | 24 |
| 成功解析条目 | 21 |
| 续行（堆栈/多行消息） | 2 |
| 未解析行 | 1 |
| 日志时长 | 171.0s |
| 故障条目（WARN 及以上） | 11 |
| 合并后故障事件 | 6 |
| 静默间隔（>60.0s 无输出） | 1 |
| 节点静默失联 | 4 |
| 时钟跳变异常 | 0 |
| 系统健康评分 | 3 / 100 |

## 级别统计

| 级别 | 条数 |
|---|---|
| DEBUG | 0 |
| INFO | 10 |
| WARN | 5 |
| ERROR | 5 |
| FATAL | 1 |

## 故障分类

| 分类 | 故障条数 |
|---|---|
| 激光雷达 (lidar) | 4 |
| 执行器/底盘 (actuator) | 2 |
| 定位/TF (localization_tf) | 2 |
| 相机 (camera) | 1 |
| 电源/电池 (battery_power) | 1 |
| 急停 (emergency_stop) | 1 |

## 节点统计（按故障数排序）

| 节点 | 总条数 | WARN | ERROR | FATAL |
|---|---|---|---|---|
| lidar_driver | 6 | 2 | 2 | 0 |
| chassis_driver | 5 | 0 | 2 | 1 |
| slam_toolbox | 3 | 2 | 0 | 0 |
| camera_driver | 3 | 0 | 1 | 0 |
| battery_monitor | 2 | 1 | 0 | 0 |
| planner_server | 2 | 0 | 0 | 0 |

## 故障事件（同节点同类 30.0s 内合并）

| 起始 | 持续 | 节点 | 分类 | 次数 | 最高级别 | 爆发 | 恢复 |
|---|---|---|---|---|---|---|---|
| +00:12.300 | 6.0s | lidar_driver | 激光雷达 (lidar) | 4 | ERROR | 是 | 是（6.7s 后） |
| +00:30.500 | 2.0s | slam_toolbox | 定位/TF (localization_tf) | 2 | WARN | 否 | 未见恢复 |
| +00:40.100 | 0.0s | camera_driver | 相机 (camera) | 1 | ERROR | 否 | 是（7.9s 后） |
| +01:00.000 | 0.0s | battery_monitor | 电源/电池 (battery_power) | 1 | WARN | 否 | 未见恢复 |
| +01:15.200 | 1.0s | chassis_driver | 执行器/底盘 (actuator) | 2 | ERROR | 否 | 是（93.8s 后） |
| +01:17.000 | 0.0s | chassis_driver | 急停 (emergency_stop) | 1 | FATAL | 否 | 是（93.0s 后） |

## 故障时间线

| 时间 | 级别 | 节点 | 分类 | 消息 |
|---|---|---|---|---|
| +00:12.300 | WARN | lidar_driver | 激光雷达 (lidar) | lidar packet timeout, waiting for data |
| +00:14.300 | WARN | lidar_driver | 激光雷达 (lidar) | lidar packet timeout, waiting for data |
| +00:16.300 | ERROR | lidar_driver | 激光雷达 (lidar) | lidar pointcloud stream disconnected |
| +00:18.300 | ERROR | lidar_driver | 激光雷达 (lidar) | lidar pointcloud stream disconnected |
| +00:30.500 | WARN | slam_toolbox | 定位/TF (localization_tf) | transform extrapolation into the future, tf buffer too short |
| +00:32.500 | WARN | slam_toolbox | 定位/TF (localization_tf) | transform extrapolation into the future, tf buffer too short |
| +00:40.100 | ERROR | camera_driver | 相机 (camera) | camera frame drop, image timestamp jumped backwards<br>  at camera_driver::grab_frame (camera_driver.cpp:212)<br>  at camera_d… |
| +01:00.000 | WARN | battery_monitor | 电源/电池 (battery_power) | battery voltage low, 44.1 V, level 31% |
| +01:15.200 | ERROR | chassis_driver | 执行器/底盘 (actuator) | left track motor overcurrent, current 38.5 A |
| +01:16.200 | ERROR | chassis_driver | 执行器/底盘 (actuator) | left track motor overcurrent, current 41.2 A |
| +01:17.000 | FATAL | chassis_driver | 急停 (emergency_stop) | emergency stop triggered by safety controller |

## 关联故障链诊断

| 时段 | 模式 | 关联链路 | 涉及节点 | 排障建议 |
|---|---|---|---|---|
| +00:12.300 ~ +00:32.500 | 感知异常引发定位/TF漂移 | lidar_driver (lidar) → slam_toolbox (localization_tf) | lidar_driver, slam_toolbox | 检查感知驱动帧率与网口/USB链路，核对传感器时钟同步与 tf2 缓存时长（transform_tolerance）。 |
| +01:00.000 ~ +01:17.000 | 电源异常关联底盘/电机故障 | battery_monitor (battery_power) → chassis_driver (actuator) → chassis_driver 触发急停 | battery_monitor, chassis_driver | 检查电池电压压降、BMS 过流保护阈值与电机驱动器母线供电接线。 |
| +01:15.200 ~ +01:17.000 | 子系统故障触发安全急停 | chassis_driver (actuator) → chassis_driver (emergency_stop) | chassis_driver | 先排查上游子系统故障根因（机械卡阻/过流/通信看门狗超时），再复位安全继电器。 |
| +01:17.000 ~ +02:50.000 | 严重故障后系统失联/静默 | chassis_driver (FATAL emergency_stop) 后出现 93.0s 静默断档 | chassis_driver | 检查系统 dmesg / core dump、电源是否瞬断复位，并核实进程看门狗重启记录。 |

## 故障率时间趋势（分桶宽度 60.0s）

| 时间窗口 | WARN | ERROR | FATAL | 趋势 |
|---|---|---|---|---|
| +00:00.000 ~ +01:00.000 | 4 | 3 | 0 | ███████ |
| +01:00.000 ~ +02:00.000 | 1 | 2 | 1 | ████ |
| +02:00.000 ~ +03:00.000 | 0 | 0 | 0 | - |

## 节点静默失联（其他节点仍活跃）

| 节点 | 最后活跃 | 失联时长 | 末条级别 | 末条分类 |
|---|---|---|---|---|
| lidar_driver | +00:25.000 | 146.0s | INFO | 激光雷达 (lidar) |
| slam_toolbox | +00:32.500 | 138.5s | WARN | 定位/TF (localization_tf) |
| camera_driver | +00:48.000 | 123.0s | INFO | 相机 (camera) |
| battery_monitor | +01:00.000 | 111.0s | WARN | 电源/电池 (battery_power) |

## 静默间隔（疑似卡死/崩溃/断电）

| 起始 | 结束 | 时长 |
|---|---|---|
| +01:17.000 | +02:50.000 | 93.0s |

> 时间均为相对日志首条记录的偏移。分类由消息关键词推断，仅供排查参考。
