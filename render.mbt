///|
/// Rendering stage: `Report` -> Markdown fault-timeline report or JSON.
/// Both renderers are pure string functions.

///|
fn pad2(value : Int64) -> String {
  let s = value.to_string()
  if s.length() >= 2 {
    s
  } else {
    "0" + s
  }
}

///|
fn pad3(value : Int64) -> String {
  let s = value.to_string()
  if s.length() >= 3 {
    s
  } else if s.length() == 2 {
    "0" + s
  } else {
    "00" + s
  }
}

///|
/// Format a duration / offset as `+MM:SS.mmm` (hours added when needed),
/// e.g. `+01:23.450`, `+1:02:03.000`. Negative values get a `-` sign.
pub fn format_offset_ms(ms : Int64) -> String {
  let sign = if ms < 0L { "-" } else { "+" }
  let abs_ms = if ms < 0L { -ms } else { ms }
  let total_seconds = abs_ms / 1000L
  let millis = abs_ms % 1000L
  let hours = total_seconds / 3600L
  let minutes = total_seconds % 3600L / 60L
  let seconds = total_seconds % 60L
  if hours > 0L {
    "\{sign}\{hours}:\{pad2(minutes)}:\{pad2(seconds)}.\{pad3(millis)}"
  } else {
    "\{sign}\{pad2(minutes)}:\{pad2(seconds)}.\{pad3(millis)}"
  }
}

///|
fn pad6(value : Int32) -> String {
  let clamped = if value < 0 {
    0
  } else if value > 999999 {
    999999
  } else {
    value
  }
  let s = clamped.to_string()
  if s.length() >= 6 {
    s
  } else {
    String::make(6 - s.length(), '0') + s
  }
}

///|
/// Format a high-precision offset with full nanosecond resolution
/// (`+MM:SS.mmmnnnnnn`, e.g. `+00:01.250123456`).
pub fn format_offset_ns(ms : Int64, sub_ms_ns : Int32) -> String {
  "\{format_offset_ms(ms)}\{pad6(sub_ms_ns)}"
}

///|
/// Format a plain duration in seconds with one decimal, e.g. `83.5s`.
pub fn format_duration_s(ms : Int64) -> String {
  let sign = if ms < 0L { "-" } else { "" }
  let abs_ms = if ms < 0L { -ms } else { ms }
  let tenths = (abs_ms + 50L) / 100L
  "\{sign}\{tenths / 10L}.\{tenths % 10L}s"
}

///|
/// Escape text for a Markdown table cell.
fn md_cell(text : String) -> String {
  text
  .replace_all(old="\r\n", new="\n")
  .replace_all(old="\r", new="")
  .replace_all(old="|", new="\\|")
  .replace_all(old="\n", new="<br>")
}

///|
/// Truncate long messages by Unicode scalar value count so multi-byte CJK
/// characters and UTF-16 surrogate pairs (e.g. emojis) are never split.
fn truncate(text : String, max_len : Int32) -> String {
  let sb = StringBuilder()
  let mut count = 0
  for c in text {
    if count >= max_len {
      sb.write_char('…')
      return sb.to_string()
    }
    sb.write_char(c)
    count = count + 1
  }
  text
}

///|
fn render_markdown_impl(report : Report, high_precision : Bool) -> String {
  let sb = StringBuilder()
  let base = report.start_ms.unwrap_or(0L)
  sb.write_string("# 机器人日志故障时间线报告\n\n")
  sb.write_string("## 概览\n\n")
  sb.write_string("| 指标 | 值 |\n|---|---|\n")
  sb.write_string("| 日志总行数 | \{report.total_lines} |\n")
  sb.write_string("| 成功解析条目 | \{report.total_entries} |\n")
  sb.write_string(
    "| 续行（堆栈/多行消息） | \{report.continuation_lines} |\n",
  )
  sb.write_string("| 未解析行 | \{report.unparsed_count} |\n")
  sb.write_string(
    "| 日志时长 | \{format_duration_s(report.duration_ms)} |\n",
  )
  sb.write_string(
    "| 故障条目（WARN 及以上） | \{report.faults.length()} |\n",
  )
  sb.write_string("| 合并后故障事件 | \{report.incidents.length()} |\n")
  sb.write_string(
    "| 静默间隔（>\{format_duration_s(report.silence_threshold_ms)} 无输出） | \{report.silence_gaps.length()} |\n",
  )
  sb.write_string("| 节点静默失联 | \{report.node_dropouts.length()} |\n")
  sb.write_string(
    "| 时钟跳变异常 | \{report.clock_anomalies.length()} |\n",
  )
  sb.write_string("| 系统健康评分 | \{report.health_score} / 100 |\n")
  sb.write_string("\n## 级别统计\n\n")
  sb.write_string("| 级别 | 条数 |\n|---|---|\n")
  sb.write_string("| DEBUG | \{report.debug_count} |\n")
  sb.write_string("| INFO | \{report.info_count} |\n")
  sb.write_string("| WARN | \{report.warn_count} |\n")
  sb.write_string("| ERROR | \{report.error_count} |\n")
  sb.write_string("| FATAL | \{report.fatal_count} |\n")
  sb.write_string("\n## 故障分类\n\n")
  if report.category_counts.is_empty() {
    sb.write_string("无故障条目。\n")
  } else {
    sb.write_string("| 分类 | 故障条数 |\n|---|---|\n")
    for (category, count) in report.category_counts {
      sb.write_string("| \{category.label()} | \{count} |\n")
    }
  }
  sb.write_string("\n## 节点统计（按故障数排序）\n\n")
  if report.node_stats.is_empty() {
    sb.write_string("无节点数据。\n")
  } else {
    sb.write_string("| 节点 | 总条数 | WARN | ERROR | FATAL |\n")
    sb.write_string("|---|---|---|---|---|\n")
    for s in report.node_stats {
      sb.write_string(
        "| \{md_cell(s.node)} | \{s.total} | \{s.warn} | \{s.error} | \{s.fatal} |\n",
      )
    }
  }
  sb.write_string(
    "\n## 故障事件（同节点同类 \{format_duration_s(report.merge_window_ms)} 内合并）\n\n",
  )
  if report.incidents.is_empty() {
    sb.write_string("无故障事件。\n")
  } else {
    sb.write_string(
      "| 起始 | 持续 | 节点 | 分类 | 次数 | 最高级别 | 爆发 | 恢复 |\n",
    )
    sb.write_string("|---|---|---|---|---|---|---|---|\n")
    for inc in report.incidents {
      let recovery = match inc.recovery_ms {
        Some(ms) => "是（\{format_duration_s(ms)} 后）"
        None => "未见恢复"
      }
      sb.write_string(
        "| \{format_offset_ms(inc.start_ms - base)} | \{format_duration_s(inc.end_ms - inc.start_ms)} | \{md_cell(inc.node)} | \{inc.category.label()} | \{inc.count} | \{inc.max_level.name()} | \{if inc.burst { "是" } else { "否" }} | \{recovery} |\n",
      )
    }
  }
  sb.write_string("\n## 故障时间线\n\n")
  if report.faults.is_empty() {
    sb.write_string("无故障条目，日志健康。\n")
  } else {
    sb.write_string("| 时间 | 级别 | 节点 | 分类 | 消息 |\n")
    sb.write_string("|---|---|---|---|---|\n")
    for fault in report.faults {
      let ts_label = if high_precision {
        format_offset_ns(fault.timestamp_ms - base, fault.sub_ms_ns)
      } else {
        format_offset_ms(fault.timestamp_ms - base)
      }
      sb.write_string(
        "| \{ts_label} | \{fault.level.name()} | \{md_cell(fault.node)} | \{fault.category.label()} | \{md_cell(truncate(fault.message, 120))} |\n",
      )
    }
  }
  if !report.fault_chains.is_empty() {
    sb.write_string("\n## 关联故障链诊断\n\n")
    sb.write_string(
      "| 时段 | 模式 | 关联链路 | 涉及节点 | 排障建议 |\n",
    )
    sb.write_string("|---|---|---|---|---|\n")
    for ch in report.fault_chains {
      let span = "\{format_offset_ms(ch.start_ms - base)} ~ \{format_offset_ms(ch.end_ms - base)}"
      let nodes = ch.involved_nodes.join(", ")
      sb.write_string(
        "| \{span} | \{md_cell(ch.title)} | \{md_cell(ch.summary)} | \{md_cell(nodes)} | \{md_cell(ch.remediation)} |\n",
      )
    }
  }
  if !report.time_buckets.is_empty() && !report.faults.is_empty() {
    sb.write_string(
      "\n## 故障率时间趋势（分桶宽度 \{format_duration_s(report.bucket_size_ms)}）\n\n",
    )
    sb.write_string("| 时间窗口 | WARN | ERROR | FATAL | 趋势 |\n")
    sb.write_string("|---|---|---|---|---|\n")
    for b in report.time_buckets {
      let total = b.warn + b.error + b.fatal
      let bar_len = if total > 20 { 20 } else { total }
      let bar = if bar_len == 0 { "-" } else { String::make(bar_len, '█') }
      sb.write_string(
        "| \{format_offset_ms(b.start_offset_ms)} ~ \{format_offset_ms(b.end_offset_ms)} | \{b.warn} | \{b.error} | \{b.fatal} | \{bar} |\n",
      )
    }
  }
  if !report.node_dropouts.is_empty() {
    sb.write_string("\n## 节点静默失联（其他节点仍活跃）\n\n")
    sb.write_string(
      "| 节点 | 最后活跃 | 失联时长 | 末条级别 | 末条分类 |\n",
    )
    sb.write_string("|---|---|---|---|---|\n")
    for d in report.node_dropouts {
      sb.write_string(
        "| \{md_cell(d.node)} | \{format_offset_ms(d.last_seen_ms - base)} | \{format_duration_s(d.silent_for_ms)} | \{d.last_level.name()} | \{d.last_category.label()} |\n",
      )
    }
  }
  if !report.clock_anomalies.is_empty() {
    sb.write_string(
      "\n## 时钟跳变异常（疑似 NTP 同步/RTC 复位）\n\n",
    )
    sb.write_string("| 行号 | 节点 | 类型 | 跳变幅度 |\n")
    sb.write_string("|---|---|---|---|\n")
    for a in report.clock_anomalies {
      sb.write_string(
        "| \{a.line_no} | \{md_cell(a.node)} | \{md_cell(a.kind)} | \{format_duration_s(a.delta_ms)} |\n",
      )
    }
  }
  if !report.silence_gaps.is_empty() {
    sb.write_string("\n## 静默间隔（疑似卡死/崩溃/断电）\n\n")
    sb.write_string("| 起始 | 结束 | 时长 |\n|---|---|---|\n")
    for gap in report.silence_gaps {
      sb.write_string(
        "| \{format_offset_ms(gap.start_ms - base)} | \{format_offset_ms(gap.end_ms - base)} | \{format_duration_s(gap.duration_ms)} |\n",
      )
    }
  }
  sb.write_string(
    "\n> 时间均为相对日志首条记录的偏移。分类由消息关键词推断，仅供排查参考。\n",
  )
  sb.to_string()
}

///|
/// Render the Markdown fault-timeline report (millisecond offsets).
pub fn render_markdown(report : Report) -> String {
  render_markdown_impl(report, false)
}

///|
/// Render the Markdown fault-timeline report with full nanosecond timestamps
/// (`+MM:SS.mmmnnnnnn`) in the fault timeline table.
pub fn render_markdown_precise(report : Report) -> String {
  render_markdown_impl(report, true)
}

///|
/// Escape a string for JSON output.
fn json_escape(text : String) -> String {
  let sb = StringBuilder()
  for c in text {
    match c {
      '"' => sb.write_string("\\\"")
      '\\' => sb.write_string("\\\\")
      '\n' => sb.write_string("\\n")
      '\r' => sb.write_string("\\r")
      '\t' => sb.write_string("\\t")
      _ =>
        if c.to_int() < 0x20 {
          sb.write_string("\\u00")
          let hex = "0123456789abcdef"
          sb.write_string(hex[c.to_int() / 16:c.to_int() / 16 + 1].to_owned())
          sb.write_string(hex[c.to_int() % 16:c.to_int() % 16 + 1].to_owned())
        } else {
          sb.write_char(c)
        }
    }
  }
  sb.to_string()
}

///|
fn json_string(text : String) -> String {
  "\"" + json_escape(text) + "\""
}

///|
/// Render the report as JSON for downstream tooling / dashboards.
pub fn render_json(report : Report) -> String {
  let sb = StringBuilder()
  let base = report.start_ms.unwrap_or(0L)
  sb.write_string("{\n")
  sb.write_string("  \"total_lines\": \{report.total_lines},\n")
  sb.write_string("  \"total_entries\": \{report.total_entries},\n")
  sb.write_string("  \"unparsed_count\": \{report.unparsed_count},\n")
  sb.write_string("  \"continuation_lines\": \{report.continuation_lines},\n")
  sb.write_string("  \"duration_ms\": \{report.duration_ms},\n")
  sb.write_string("  \"bucket_size_ms\": \{report.bucket_size_ms},\n")
  sb.write_string("  \"health_score\": \{report.health_score},\n")
  sb.write_string(
    "  \"levels\": {\"DEBUG\": \{report.debug_count}, \"INFO\": \{report.info_count}, \"WARN\": \{report.warn_count}, \"ERROR\": \{report.error_count}, \"FATAL\": \{report.fatal_count}},\n",
  )
  sb.write_string("  \"category_counts\": [")
  for i in 0..<report.category_counts.length() {
    let (category, count) = report.category_counts[i]
    if i > 0 {
      sb.write_string(", ")
    }
    sb.write_string(
      "{\"category\": \{json_string(category.id())}, \"count\": \{count}}",
    )
  }
  sb.write_string("],\n")
  sb.write_string("  \"nodes\": [")
  for i in 0..<report.node_stats.length() {
    let s = report.node_stats[i]
    if i > 0 {
      sb.write_string(", ")
    }
    sb.write_string(
      "{\"node\": \{json_string(s.node)}, \"total\": \{s.total}, \"warn\": \{s.warn}, \"error\": \{s.error}, \"fatal\": \{s.fatal}}",
    )
  }
  sb.write_string("],\n")
  sb.write_string("  \"incidents\": [\n")
  for i in 0..<report.incidents.length() {
    let inc = report.incidents[i]
    if i > 0 {
      sb.write_string(",\n")
    }
    let recovery = match inc.recovery_ms {
      Some(ms) => ms.to_string()
      None => "null"
    }
    sb.write_string(
      "    {\"node\": \{json_string(inc.node)}, \"category\": \{json_string(inc.category.id())}, \"start_offset_ms\": \{inc.start_ms - base}, \"end_offset_ms\": \{inc.end_ms - base}, \"count\": \{inc.count}, \"max_level\": \{json_string(inc.max_level.name())}, \"burst\": \{inc.burst}, \"recovered\": \{inc.recovered}, \"recovery_ms\": \{recovery}, \"first_message\": \{json_string(inc.first_message)}}",
    )
  }
  sb.write_string("\n  ],\n")
  sb.write_string("  \"silence_gaps\": [")
  for i in 0..<report.silence_gaps.length() {
    let gap = report.silence_gaps[i]
    if i > 0 {
      sb.write_string(", ")
    }
    sb.write_string(
      "{\"start_offset_ms\": \{gap.start_ms - base}, \"end_offset_ms\": \{gap.end_ms - base}, \"duration_ms\": \{gap.duration_ms}}",
    )
  }
  sb.write_string("],\n")
  sb.write_string("  \"node_dropouts\": [")
  for i in 0..<report.node_dropouts.length() {
    let d = report.node_dropouts[i]
    if i > 0 {
      sb.write_string(", ")
    }
    sb.write_string(
      "{\"node\": \{json_string(d.node)}, \"last_seen_offset_ms\": \{d.last_seen_ms - base}, \"silent_for_ms\": \{d.silent_for_ms}, \"last_level\": \{json_string(d.last_level.name())}, \"last_category\": \{json_string(d.last_category.id())}}",
    )
  }
  sb.write_string("],\n")
  sb.write_string("  \"clock_anomalies\": [")
  for i in 0..<report.clock_anomalies.length() {
    let a = report.clock_anomalies[i]
    if i > 0 {
      sb.write_string(", ")
    }
    sb.write_string(
      "{\"line_no\": \{a.line_no}, \"node\": \{json_string(a.node)}, \"kind\": \{json_string(a.kind)}, \"prev_ms\": \{a.prev_ms}, \"curr_ms\": \{a.curr_ms}, \"delta_ms\": \{a.delta_ms}}",
    )
  }
  sb.write_string("],\n")
  sb.write_string("  \"time_buckets\": [")
  for i in 0..<report.time_buckets.length() {
    let b = report.time_buckets[i]
    if i > 0 {
      sb.write_string(", ")
    }
    sb.write_string(
      "{\"start_offset_ms\": \{b.start_offset_ms}, \"end_offset_ms\": \{b.end_offset_ms}, \"warn\": \{b.warn}, \"error\": \{b.error}, \"fatal\": \{b.fatal}}",
    )
  }
  sb.write_string("],\n")
  sb.write_string("  \"fault_chains\": [\n")
  for i in 0..<report.fault_chains.length() {
    let ch = report.fault_chains[i]
    if i > 0 {
      sb.write_string(",\n")
    }
    let nodes_sb = StringBuilder()
    nodes_sb.write_string("[")
    for j in 0..<ch.involved_nodes.length() {
      if j > 0 {
        nodes_sb.write_string(", ")
      }
      nodes_sb.write_string(json_string(ch.involved_nodes[j]))
    }
    nodes_sb.write_string("]")
    sb.write_string(
      "    {\"pattern\": \{json_string(ch.pattern)}, \"title\": \{json_string(ch.title)}, \"summary\": \{json_string(ch.summary)}, \"remediation\": \{json_string(ch.remediation)}, \"start_offset_ms\": \{ch.start_ms - base}, \"end_offset_ms\": \{ch.end_ms - base}, \"involved_nodes\": \{nodes_sb.to_string()}}",
    )
  }
  sb.write_string("\n  ],\n")
  sb.write_string("  \"faults\": [\n")
  for i in 0..<report.faults.length() {
    let f = report.faults[i]
    if i > 0 {
      sb.write_string(",\n")
    }
    sb.write_string(
      "    {\"line_no\": \{f.line_no}, \"offset_ms\": \{f.timestamp_ms - base}, \"timestamp_ms\": \{f.timestamp_ms}, \"sub_ms_ns\": \{f.sub_ms_ns}, \"level\": \{json_string(f.level.name())}, \"node\": \{json_string(f.node)}, \"category\": \{json_string(f.category.id())}, \"message\": \{json_string(f.message)}}",
    )
  }
  sb.write_string("\n  ]\n}\n")
  sb.to_string()
}

///|
/// Escape one field for RFC-4180 CSV output.
fn csv_field(text : String) -> String {
  if text.contains(",") ||
    text.contains("\"") ||
    text.contains("\n") ||
    text.contains("\r") {
    "\"" + text.replace_all(old="\"", new="\"\"") + "\""
  } else {
    text
  }
}

///|
/// Render all fault entries as RFC-4180 CSV for spreadsheet / pandas / Grafana ingestion.
pub fn render_csv(report : Report) -> String {
  let sb = StringBuilder()
  let base = report.start_ms.unwrap_or(0L)
  sb.write_string(
    "line_no,timestamp_ms,sub_ms_ns,offset,level,node,category,message\n",
  )
  for f in report.faults {
    sb.write_string(
      "\{f.line_no},\{f.timestamp_ms},\{f.sub_ms_ns},\{format_offset_ms(f.timestamp_ms - base)},\{f.level.name()},\{csv_field(f.node)},\{f.category.id()},\{csv_field(f.message)}\n",
    )
  }
  sb.to_string()
}

///|
/// Render a concise one-screen terminal/CI summary of the report.
pub fn render_summary(report : Report) -> String {
  let sb = StringBuilder()
  let base = report.start_ms.unwrap_or(0L)
  sb.write_string(
    "ros2-log-timeline summary: \{report.total_entries} entries (\{format_duration_s(report.duration_ms)}) | health=\{report.health_score}/100 | WARN=\{report.warn_count} ERROR=\{report.error_count} FATAL=\{report.fatal_count} | incidents=\{report.incidents.length()} silence_gaps=\{report.silence_gaps.length()} dropouts=\{report.node_dropouts.length()} chains=\{report.fault_chains.length()}\n",
  )
  for inc in report.incidents {
    let burst_tag = if inc.burst { " [BURST]" } else { "" }
    let rec_tag = match inc.recovery_ms {
      Some(ms) => " recovered(\{format_duration_s(ms)})"
      None => " unrecovered"
    }
    sb.write_string(
      "  - \{format_offset_ms(inc.start_ms - base)} [\{inc.max_level.name()}] \{inc.node} (\{inc.category.id()}) x\{inc.count}\{burst_tag}\{rec_tag}\n",
    )
  }
  if !report.node_dropouts.is_empty() {
    sb.write_string("Silent node dropouts:\n")
    for d in report.node_dropouts {
      sb.write_string(
        "  ! \{d.node} silent for \{format_duration_s(d.silent_for_ms)} (last=\{d.last_level.name()} \{d.last_category.id()})\n",
      )
    }
  }
  if !report.clock_anomalies.is_empty() {
    sb.write_string("Clock anomalies:\n")
    for a in report.clock_anomalies {
      sb.write_string(
        "  ! line \{a.line_no} \{a.node}: \{a.kind} (\{format_duration_s(a.delta_ms)})\n",
      )
    }
  }
  if !report.fault_chains.is_empty() {
    sb.write_string("Suspected fault chains:\n")
    for ch in report.fault_chains {
      sb.write_string("  * [\{ch.pattern}] \{ch.summary}\n")
    }
  }
  sb.to_string()
}
