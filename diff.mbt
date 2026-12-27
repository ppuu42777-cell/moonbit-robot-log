///|
/// Version-to-version stability comparison (`baseline` vs `candidate` run).
/// Built for simulation regression CI gates and firmware upgrade sign-off.

///|
/// Change in fault activity for one `(node, category)` pair between two runs.
#derive(Eq, Debug)
pub(all) struct IncidentDelta {
  node : String
  category : Category
  baseline_count : Int32
  candidate_count : Int32
  baseline_max_level : Level?
  candidate_max_level : Level?
  /// `"new_regression"` | `"worsened"` | `"resolved"` | `"improved"` | `"unchanged"`.
  status : String
}

///|
/// Structured stability comparison between a baseline run and a candidate run.
#derive(Eq, Debug)
pub(all) struct ComparisonReport {
  baseline_entries : Int32
  candidate_entries : Int32
  baseline_health_score : Int32
  candidate_health_score : Int32
  health_delta : Int32
  warn_delta : Int32
  error_delta : Int32
  fatal_delta : Int32
  incident_delta : Int32
  silence_gap_delta : Int32
  dropout_delta : Int32
  chain_delta : Int32
  regressions : Array[IncidentDelta]
  resolved : Array[IncidentDelta]
  unchanged : Array[IncidentDelta]
  /// `"REGRESSION"` | `"IMPROVED"` | `"STABLE"`.
  verdict : String
}

///|
priv struct GroupAgg {
  node : String
  category : Category
  mut count : Int32
  mut max_level : Level
}

///|
fn aggregate_incidents_by_key(report : Report) -> Map[String, GroupAgg] {
  let groups : Map[String, GroupAgg] = Map([])
  for inc in report.incidents {
    let key = "\{inc.node}\u{0}\{inc.category.id()}"
    match groups.get(key) {
      Some(g) => {
        g.count = g.count + inc.count
        if inc.max_level.severity() > g.max_level.severity() {
          g.max_level = inc.max_level
        }
      }
      None =>
        groups[key] = {
          node: inc.node,
          category: inc.category,
          count: inc.count,
          max_level: inc.max_level,
        }
    }
  }
  groups
}

///|
fn sort_deltas(list : Array[IncidentDelta]) -> Unit {
  list.sort_by((a, b) => {
    let by_node = a.node.lexical_compare(b.node)
    if by_node != 0 {
      by_node
    } else {
      a.category.id().lexical_compare(b.category.id())
    }
  })
}

///|
/// Compare a `baseline` report against a `candidate` report and classify
/// new regressions, worsened faults, resolved/improved faults, and overall verdict.
pub fn compare_reports(
  baseline : Report,
  candidate : Report,
) -> ComparisonReport {
  let base_map = aggregate_incidents_by_key(baseline)
  let cand_map = aggregate_incidents_by_key(candidate)
  let seen : Map[String, Bool] = Map([])
  let regressions : Array[IncidentDelta] = []
  let resolved : Array[IncidentDelta] = []
  let unchanged : Array[IncidentDelta] = []

  base_map.each((key, b) => {
    seen[key] = true
    match cand_map.get(key) {
      None =>
        resolved.push({
          node: b.node,
          category: b.category,
          baseline_count: b.count,
          candidate_count: 0,
          baseline_max_level: Some(b.max_level),
          candidate_max_level: None,
          status: "resolved",
        })
      Some(c) => {
        let sev_up = c.max_level.severity() > b.max_level.severity()
        let sev_down = c.max_level.severity() < b.max_level.severity()
        if sev_up || (!sev_down && c.count > b.count) {
          regressions.push({
            node: b.node,
            category: b.category,
            baseline_count: b.count,
            candidate_count: c.count,
            baseline_max_level: Some(b.max_level),
            candidate_max_level: Some(c.max_level),
            status: "worsened",
          })
        } else if sev_down || c.count < b.count {
          resolved.push({
            node: b.node,
            category: b.category,
            baseline_count: b.count,
            candidate_count: c.count,
            baseline_max_level: Some(b.max_level),
            candidate_max_level: Some(c.max_level),
            status: "improved",
          })
        } else {
          unchanged.push({
            node: b.node,
            category: b.category,
            baseline_count: b.count,
            candidate_count: c.count,
            baseline_max_level: Some(b.max_level),
            candidate_max_level: Some(c.max_level),
            status: "unchanged",
          })
        }
      }
    }
  })

  cand_map.each((key, c) => {
    if seen.get(key) is None {
      regressions.push({
        node: c.node,
        category: c.category,
        baseline_count: 0,
        candidate_count: c.count,
        baseline_max_level: None,
        candidate_max_level: Some(c.max_level),
        status: "new_regression",
      })
    }
  })

  sort_deltas(regressions)
  sort_deltas(resolved)
  sort_deltas(unchanged)

  let health_delta = candidate.health_score - baseline.health_score
  let warn_delta = candidate.warn_count - baseline.warn_count
  let error_delta = candidate.error_count - baseline.error_count
  let fatal_delta = candidate.fatal_count - baseline.fatal_count
  let incident_delta = candidate.incidents.length() -
    baseline.incidents.length()
  let silence_gap_delta = candidate.silence_gaps.length() -
    baseline.silence_gaps.length()
  let dropout_delta = candidate.node_dropouts.length() -
    baseline.node_dropouts.length()
  let chain_delta = candidate.fault_chains.length() -
    baseline.fault_chains.length()

  let has_regression = !regressions.is_empty() ||
    fatal_delta > 0 ||
    error_delta > 0 ||
    silence_gap_delta > 0 ||
    dropout_delta > 0 ||
    health_delta < 0
  let has_improvement = !resolved.is_empty() ||
    health_delta > 0 ||
    fatal_delta < 0 ||
    error_delta < 0 ||
    silence_gap_delta < 0 ||
    dropout_delta < 0
  let verdict = if has_regression {
    "REGRESSION"
  } else if has_improvement {
    "IMPROVED"
  } else {
    "STABLE"
  }

  {
    baseline_entries: baseline.total_entries,
    candidate_entries: candidate.total_entries,
    baseline_health_score: baseline.health_score,
    candidate_health_score: candidate.health_score,
    health_delta,
    warn_delta,
    error_delta,
    fatal_delta,
    incident_delta,
    silence_gap_delta,
    dropout_delta,
    chain_delta,
    regressions,
    resolved,
    unchanged,
    verdict,
  }
}

///|
fn signed_i32(n : Int32) -> String {
  if n > 0 {
    "+\{n}"
  } else {
    n.to_string()
  }
}

///|
fn opt_level_name(lv : Level?) -> String {
  match lv {
    Some(l) => l.name()
    None => "-"
  }
}

///|
/// Render a stability comparison report as Markdown.
pub fn render_comparison_markdown(diff : ComparisonReport) -> String {
  let sb = StringBuilder()
  sb.write_string("# 机器人日志版本稳定性对比报告\n\n")
  sb.write_string("- **回归结论**：`\{diff.verdict}`\n")
  sb.write_string(
    "- **健康评分**：\{diff.baseline_health_score} → \{diff.candidate_health_score}（\{signed_i32(diff.health_delta)}）\n\n",
  )
  sb.write_string("## 核心指标变化\n\n")
  sb.write_string("| 指标 | 变化 |\n|---|---|\n")
  sb.write_string(
    "| 日志条目 | \{diff.baseline_entries} → \{diff.candidate_entries} |\n",
  )
  sb.write_string("| WARN 变化 | \{signed_i32(diff.warn_delta)} |\n")
  sb.write_string("| ERROR 变化 | \{signed_i32(diff.error_delta)} |\n")
  sb.write_string("| FATAL 变化 | \{signed_i32(diff.fatal_delta)} |\n")
  sb.write_string(
    "| 故障事件变化 | \{signed_i32(diff.incident_delta)} |\n",
  )
  sb.write_string(
    "| 静默断档变化 | \{signed_i32(diff.silence_gap_delta)} |\n",
  )
  sb.write_string(
    "| 节点失联变化 | \{signed_i32(diff.dropout_delta)} |\n",
  )
  sb.write_string("| 故障链变化 | \{signed_i32(diff.chain_delta)} |\n")
  if !diff.regressions.is_empty() {
    sb.write_string("\n## 新增与恶化故障（Regressions）\n\n")
    sb.write_string(
      "| 节点 | 分类 | 基线 | 候选 | 级别变化 | 状态 |\n",
    )
    sb.write_string("|---|---|---|---|---|---|\n")
    for d in diff.regressions {
      sb.write_string(
        "| \{md_cell(d.node)} | \{d.category.label()} | \{d.baseline_count} | \{d.candidate_count} | \{opt_level_name(d.baseline_max_level)} → \{opt_level_name(d.candidate_max_level)} | \{d.status} |\n",
      )
    }
  }
  if !diff.resolved.is_empty() {
    sb.write_string(
      "\n## 已消除与缓解故障（Resolved / Improved）\n\n",
    )
    sb.write_string(
      "| 节点 | 分类 | 基线 | 候选 | 级别变化 | 状态 |\n",
    )
    sb.write_string("|---|---|---|---|---|---|\n")
    for d in diff.resolved {
      sb.write_string(
        "| \{md_cell(d.node)} | \{d.category.label()} | \{d.baseline_count} | \{d.candidate_count} | \{opt_level_name(d.baseline_max_level)} → \{opt_level_name(d.candidate_max_level)} | \{d.status} |\n",
      )
    }
  }
  sb.to_string()
}

///|
fn render_delta_array_json(list : Array[IncidentDelta]) -> String {
  let sb = StringBuilder()
  sb.write_string("[")
  for i in 0..<list.length() {
    let d = list[i]
    if i > 0 {
      sb.write_string(", ")
    }
    let blv = match d.baseline_max_level {
      Some(l) => json_string(l.name())
      None => "null"
    }
    let clv = match d.candidate_max_level {
      Some(l) => json_string(l.name())
      None => "null"
    }
    sb.write_string(
      "{\"node\": \{json_string(d.node)}, \"category\": \{json_string(d.category.id())}, \"baseline_count\": \{d.baseline_count}, \"candidate_count\": \{d.candidate_count}, \"baseline_max_level\": \{blv}, \"candidate_max_level\": \{clv}, \"status\": \{json_string(d.status)}}",
    )
  }
  sb.write_string("]")
  sb.to_string()
}

///|
/// Render a stability comparison report as JSON.
pub fn render_comparison_json(diff : ComparisonReport) -> String {
  let sb = StringBuilder()
  sb.write_string("{\n")
  sb.write_string("  \"verdict\": \{json_string(diff.verdict)},\n")
  sb.write_string("  \"baseline_entries\": \{diff.baseline_entries},\n")
  sb.write_string("  \"candidate_entries\": \{diff.candidate_entries},\n")
  sb.write_string(
    "  \"baseline_health_score\": \{diff.baseline_health_score},\n",
  )
  sb.write_string(
    "  \"candidate_health_score\": \{diff.candidate_health_score},\n",
  )
  sb.write_string("  \"health_delta\": \{diff.health_delta},\n")
  sb.write_string(
    "  \"deltas\": {\"warn\": \{diff.warn_delta}, \"error\": \{diff.error_delta}, \"fatal\": \{diff.fatal_delta}, \"incidents\": \{diff.incident_delta}, \"silence_gaps\": \{diff.silence_gap_delta}, \"dropouts\": \{diff.dropout_delta}, \"chains\": \{diff.chain_delta}},\n",
  )
  sb.write_string(
    "  \"regressions\": \{render_delta_array_json(diff.regressions)},\n",
  )
  sb.write_string(
    "  \"resolved\": \{render_delta_array_json(diff.resolved)},\n",
  )
  sb.write_string(
    "  \"unchanged\": \{render_delta_array_json(diff.unchanged)}\n",
  )
  sb.write_string("}\n")
  sb.to_string()
}

///|
/// Render a concise one-screen terminal/CI summary of the stability diff.
pub fn render_comparison_summary(diff : ComparisonReport) -> String {
  let sb = StringBuilder()
  sb.write_string(
    "ros2-log-timeline compare [\{diff.verdict}]: health \{diff.baseline_health_score}->\{diff.candidate_health_score} (\{signed_i32(diff.health_delta)}) | WARN \{signed_i32(diff.warn_delta)} ERROR \{signed_i32(diff.error_delta)} FATAL \{signed_i32(diff.fatal_delta)} | regressions=\{diff.regressions.length()} resolved=\{diff.resolved.length()}\n",
  )
  for d in diff.regressions {
    let blv = match d.baseline_max_level {
      Some(l) => l.name()
      None => "none"
    }
    let clv = match d.candidate_max_level {
      Some(l) => l.name()
      None => "none"
    }
    sb.write_string(
      "  [-] \{d.status}: \{d.node} (\{d.category.id()}) \{d.baseline_count}->\{d.candidate_count} (\{blv} -> \{clv})\n",
    )
  }
  for d in diff.resolved {
    sb.write_string(
      "  [+] \{d.status}: \{d.node} (\{d.category.id()}) \{d.baseline_count}->\{d.candidate_count}\n",
    )
  }
  sb.to_string()
}
