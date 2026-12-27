// Learn more about moon.mod configuration:
// https://docs.moonbitlang.com/en/latest/toolchain/moon/module.html

name = "ppuu42777-cell/ros2-log-timeline"

version = "0.3.0"

readme = "README.mbt.md"

repository = "https://github.com/ppuu42777-cell/moonbit-robot-log"

license = "Apache-2.0"

keywords = [
  "ros2",
  "robot",
  "log",
  "timeline",
  "diagnostics",
  "cli",
  "wasm",
  "jsonl",
]

preferred_target = "native"

description = "Zero-dependency MoonBit library, CLI & wasm-gc viewer for ROS 2 robot log diagnostics: ANSI/JSONL/ISO-TZ/nanosecond parsing, O(N) fault timelines, root-cause chains, silent node dropouts, version diff gates & CSV/JSON/Markdown reports."
