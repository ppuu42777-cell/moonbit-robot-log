///|
/// Pure-MoonBit vector SVG multi-node swimlane fault timeline renderer.
/// Produces a self-contained, zero-dependency `.svg` chart with:
/// - Horizontal time gridlines (`+MM:SS`)
/// - One swimlane row per ROS 2 node with severity-colored incident bars
/// - Burst count labels & green recovery latency connectors
/// - Shaded global silence gaps & dashed per-node silent dropout bands
/// - Curved directional arrows linking multi-subsystem causal fault chains

///|
fn xml_escape(text : String) -> String {
  let sb = StringBuilder()
  for c in text {
    let cp = c.to_int()
    if cp < 0x20 && cp != 0x09 && cp != 0x0a && cp != 0x0d {
      continue
    }
    match c {
      '&' => sb.write_string("&amp;")
      '<' => sb.write_string("&lt;")
      '>' => sb.write_string("&gt;")
      '"' => sb.write_string("&quot;")
      '\'' => sb.write_string("&#39;")
      _ => sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
fn svg_trunc(text : String, max_len : Int32) -> String {
  if max_len <= 0 {
    return ""
  }
  let chars : Array[Char] = []
  for c in text {
    chars.push(c)
  }
  if chars.length() <= max_len {
    return text
  }
  let keep = if max_len > 1 { max_len - 1 } else { max_len }
  let sb = StringBuilder()
  for i in 0..<keep {
    sb.write_char(chars[i])
  }
  if max_len > 1 {
    sb.write_char('…')
  }
  sb.to_string()
}

///|
fn level_color(lv : Level) -> String {
  match lv {
    Fatal => "#f43f5e"
    Error => "#ef4444"
    Warn => "#f59e0b"
    Info => "#38bdf8"
    Debug => "#94a3b8"
  }
}

///|
fn health_badge_color(score : Int32) -> String {
  if score >= 80 {
    "#15803d"
  } else if score >= 50 {
    "#b45309"
  } else {
    "#be123c"
  }
}

///|
fn format_axis_tick(ms : Int64) -> String {
  let abs_ms = if ms < 0L { -ms } else { ms }
  let total_s = abs_ms / 1000L
  let h = total_s / 3600L
  let m = total_s % 3600L / 60L
  let s = total_s % 60L
  if h > 0L {
    "+\{h}:\{pad2(m)}:\{pad2(s)}"
  } else {
    "+\{pad2(m)}:\{pad2(s)}"
  }
}

///|
fn map_time_x(
  ts_ms : Int64,
  base_ms : Int64,
  span_ms : Int64,
  plot_x : Int32,
  plot_w : Int32,
) -> Int32 {
  if span_ms <= 0L {
    return plot_x
  }
  let mut rel = ts_ms - base_ms
  if rel < 0L {
    rel = 0L
  }
  if rel > span_ms {
    rel = span_ms
  }
  let ratio = rel.to_double() / span_ms.to_double()
  plot_x + (ratio * plot_w.to_double()).to_int()
}

///|
/// Render a self-contained SVG multi-node swimlane fault timeline diagram.
pub fn render_svg_timeline(report : Report) -> String {
  let width = 960
  let plot_x = 196
  let plot_w = 732
  let header_h = 62
  let axis_h = 34
  let row_h = 54
  let footer_h = 40

  if report.node_stats.is_empty() {
    let h = 150
    return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \{width} \{h}\" width=\"100%\" role=\"img\" aria-label=\"ROS 2 Fault Timeline\">\n" +
      "  <rect width=\"\{width}\" height=\"\{h}\" rx=\"12\" fill=\"#0f172a\"/>\n" +
      "  <text x=\"480\" y=\"82\" text-anchor=\"middle\" fill=\"#94a3b8\" font-family=\"system-ui, sans-serif\" font-size=\"15\">No ROS 2 log entries to visualize.</text>\n" +
      "</svg>\n"
  }

  let base_ms = report.start_ms.unwrap_or(0L)
  let raw_span = report.duration_ms
  let span_ms = if raw_span > 0L { raw_span } else { 1000L }
  let rows = report.node_stats.length()
  let lanes_y = header_h + axis_h
  let lanes_h = rows * row_h
  let height = lanes_y + lanes_h + footer_h

  let node_row : Map[String, Int32] = Map([])
  for i in 0..<rows {
    node_row[report.node_stats[i].node] = i
  }

  let sb = StringBuilder()
  sb.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \{width} \{height}\" width=\"100%\" role=\"img\" aria-label=\"ROS 2 Fault Timeline\">\n",
  )
  sb.write_string("  <defs>\n")
  sb.write_string(
    "    <marker id=\"rlt-arrow\" viewBox=\"0 0 10 10\" refX=\"8\" refY=\"5\" markerWidth=\"6\" markerHeight=\"6\" orient=\"auto-start-reverse\">\n",
  )
  sb.write_string("      <path d=\"M 0 1 L 10 5 L 0 9 z\" fill=\"#38bdf8\"/>\n")
  sb.write_string("    </marker>\n")
  sb.write_string("  </defs>\n")

  // Background frame
  sb.write_string(
    "  <rect width=\"\{width}\" height=\"\{height}\" rx=\"12\" fill=\"#0f172a\" stroke=\"#334155\" stroke-width=\"1\"/>\n",
  )

  // Header bar
  sb.write_string(
    "  <text x=\"20\" y=\"28\" fill=\"#f8fafc\" font-family=\"system-ui, -apple-system, sans-serif\" font-size=\"16\" font-weight=\"700\">ROS 2 Multi-Node Fault Timeline</text>\n",
  )
  sb.write_string(
    "  <text x=\"20\" y=\"48\" fill=\"#94a3b8\" font-family=\"system-ui, sans-serif\" font-size=\"12\">\{report.total_entries} entries · \{format_duration_s(report.duration_ms)} · \{report.incidents.length()} incidents · \{report.fault_chains.length()} causal chains · \{report.silence_gaps.length()} silence gaps</text>\n",
  )
  let hbg = health_badge_color(report.health_score)
  sb.write_string(
    "  <rect x=\"812\" y=\"16\" width=\"128\" height=\"28\" rx=\"14\" fill=\"\{hbg}\"/>\n",
  )
  sb.write_string(
    "  <text x=\"876\" y=\"34\" text-anchor=\"middle\" fill=\"#ffffff\" font-family=\"system-ui, sans-serif\" font-size=\"12\" font-weight=\"700\">Health \{report.health_score}/100</text>\n",
  )
  sb.write_string(
    "  <line x1=\"16\" y1=\"\{header_h}\" x2=\"\{width - 16}\" y2=\"\{header_h}\" stroke=\"#1e293b\" stroke-width=\"1\"/>\n",
  )

  // Swimlane zebra rows + node labels
  for i in 0..<rows {
    let s = report.node_stats[i]
    let y = lanes_y + i * row_h
    let row_fill = if i % 2 == 0 { "#131d31" } else { "#17233a" }
    sb.write_string(
      "  <rect x=\"16\" y=\"\{y}\" width=\"\{width - 32}\" height=\"\{row_h}\" fill=\"\{row_fill}\"/>\n",
    )
    let mid_y = y + row_h / 2
    sb.write_string(
      "  <line x1=\"\{plot_x}\" y1=\"\{mid_y}\" x2=\"\{plot_x + plot_w}\" y2=\"\{mid_y}\" stroke=\"#24324a\" stroke-width=\"1\"/>\n",
    )
    sb.write_string(
      "  <text x=\"24\" y=\"\{y + 23}\" fill=\"#e2e8f0\" font-family=\"Consolas, monospace\" font-size=\"12\" font-weight=\"600\">\{xml_escape(svg_trunc(s.node, 20))}</text>\n",
    )
    let fcount = s.warn + s.error + s.fatal
    let sub_txt = if fcount == 0 {
      "healthy (\{s.total})"
    } else {
      "W\{s.warn} E\{s.error} F\{s.fatal}"
    }
    let sub_color = if s.fatal > 0 {
      "#fda4af"
    } else if s.error > 0 {
      "#fca5a5"
    } else if s.warn > 0 {
      "#fcd34d"
    } else {
      "#64748b"
    }
    sb.write_string(
      "  <text x=\"24\" y=\"\{y + 39}\" fill=\"\{sub_color}\" font-family=\"Consolas, monospace\" font-size=\"10.5\">\{sub_txt}</text>\n",
    )
  }

  // Time axis ticks & vertical gridlines (5 ticks: 0..4)
  for t in 0..<=4 {
    let x = plot_x + plot_w * t / 4
    let tick_ms = (span_ms.to_double() * t.to_double() / 4.0).to_int64()
    sb.write_string(
      "  <line x1=\"\{x}\" y1=\"\{lanes_y}\" x2=\"\{x}\" y2=\"\{lanes_y + lanes_h}\" stroke=\"#263449\" stroke-dasharray=\"3 3\" stroke-width=\"1\"/>\n",
    )
    let anchor = if t == 0 {
      "start"
    } else if t == 4 {
      "end"
    } else {
      "middle"
    }
    sb.write_string(
      "  <text x=\"\{x}\" y=\"\{lanes_y - 18}\" text-anchor=\"\{anchor}\" fill=\"#94a3b8\" font-family=\"Consolas, monospace\" font-size=\"11\">\{format_axis_tick(tick_ms)}</text>\n",
    )
  }

  // Global silence gap vertical bands
  for gap in report.silence_gaps {
    let gx1 = map_time_x(gap.start_ms, base_ms, span_ms, plot_x, plot_w)
    let gx2 = map_time_x(gap.end_ms, base_ms, span_ms, plot_x, plot_w)
    let gw = if gx2 - gx1 < 6 { 6 } else { gx2 - gx1 }
    sb.write_string(
      "  <rect x=\"\{gx1}\" y=\"\{lanes_y}\" width=\"\{gw}\" height=\"\{lanes_h}\" fill=\"rgba(245,158,11,0.14)\" stroke=\"#f59e0b\" stroke-dasharray=\"4 3\" stroke-width=\"1\">\n",
    )
    sb.write_string(
      "    <title>Global Silence Gap: \{format_duration_s(gap.duration_ms)}</title>\n",
    )
    sb.write_string("  </rect>\n")
    let label_x = gx1 + gw / 2
    sb.write_string(
      "  <text x=\"\{label_x}\" y=\"\{lanes_y - 4}\" text-anchor=\"middle\" fill=\"#fcd34d\" font-family=\"system-ui, sans-serif\" font-size=\"10\" font-weight=\"700\">SILENCE \{format_duration_s(gap.duration_ms)}</text>\n",
    )
  }

  // Per-node silent dropout dashed tails
  for d in report.node_dropouts {
    if node_row.get(d.node) is Some(row_idx) {
      let dx1 = map_time_x(d.last_seen_ms, base_ms, span_ms, plot_x, plot_w)
      let dx2 = map_time_x(d.log_end_ms, base_ms, span_ms, plot_x, plot_w)
      let dw = if dx2 - dx1 < 8 { 8 } else { dx2 - dx1 }
      let dy = lanes_y + row_idx * row_h + 18
      sb.write_string(
        "  <rect x=\"\{dx1}\" y=\"\{dy}\" width=\"\{dw}\" height=\"18\" rx=\"4\" fill=\"rgba(148,163,184,0.16)\" stroke=\"#94a3b8\" stroke-dasharray=\"3 3\" stroke-width=\"1\">\n",
      )
      sb.write_string(
        "    <title>Node Dropout: \{xml_escape(d.node)} silent for \{format_duration_s(d.silent_for_ms)}</title>\n",
      )
      sb.write_string("  </rect>\n")
      if dw >= 62 {
        sb.write_string(
          "  <text x=\"\{dx1 + dw / 2}\" y=\"\{dy + 12}\" text-anchor=\"middle\" fill=\"#cbd5e1\" font-family=\"Consolas, monospace\" font-size=\"9.5\">silent \{format_duration_s(d.silent_for_ms)}</text>\n",
        )
      }
    }
  }

  // Incident bars + recovery connectors + collision-free top/bottom label tracks
  let top_end_x : Array[Int32] = Array::make(rows, plot_x - 10)
  let bot_end_x : Array[Int32] = Array::make(rows, plot_x - 10)
  for inc in report.incidents {
    if node_row.get(inc.node) is Some(row_idx) {
      let raw_x1 = map_time_x(inc.start_ms, base_ms, span_ms, plot_x, plot_w)
      let x2 = map_time_x(inc.end_ms, base_ms, span_ms, plot_x, plot_w)
      let bar_w = if x2 - raw_x1 < 14 { 14 } else { x2 - raw_x1 }
      let max_x1 = plot_x + plot_w - bar_w
      let x1 = if raw_x1 > max_x1 { max_x1 } else { raw_x1 }
      let row_y = lanes_y + row_idx * row_h
      let by = row_y + 17
      let col = level_color(inc.max_level)
      let tip = "\{inc.node} [\{inc.max_level.name()}] \{inc.category.id()} x\{inc.count}: \{svg_trunc(inc.first_message, 80)}"
      sb.write_string(
        "  <rect x=\"\{x1}\" y=\"\{by}\" width=\"\{bar_w}\" height=\"20\" rx=\"5\" fill=\"\{col}\" fill-opacity=\"0.88\" stroke=\"#0f172a\" stroke-width=\"1\">\n",
      )
      sb.write_string("    <title>\{xml_escape(tip)}</title>\n")
      sb.write_string("  </rect>\n")
      match inc.recovery_ms {
        Some(rms) => {
          let rx = map_time_x(
            inc.end_ms + rms,
            base_ms,
            span_ms,
            plot_x,
            plot_w,
          )
          let ry = row_y + row_h / 2
          let start_rx = x1 + bar_w
          if rx > start_rx {
            sb.write_string(
              "  <line x1=\"\{start_rx}\" y1=\"\{ry}\" x2=\"\{rx}\" y2=\"\{ry}\" stroke=\"#22c55e\" stroke-dasharray=\"2 2\" stroke-width=\"1.5\"/>\n",
            )
          }
          sb.write_string(
            "  <circle cx=\"\{rx}\" cy=\"\{ry}\" r=\"3.5\" fill=\"#22c55e\"><title>Recovered after \{format_duration_s(rms)}</title></circle>\n",
          )
        }
        None => ()
      }
      let tag = if inc.count > 1 {
        "\{inc.category.id()} ×\{inc.count}"
      } else {
        inc.category.id()
      }
      let tag_w = tag.length() * 6 + 6
      let (tag_x, tag_anchor, span_start, span_end) = if x1 + tag_w <=
        plot_x + plot_w {
        (x1, "start", x1, x1 + tag_w)
      } else {
        (x1 + bar_w, "end", x1 + bar_w - tag_w, x1 + bar_w)
      }
      let tag_y = if span_start >= top_end_x[row_idx] {
        top_end_x[row_idx] = span_end + 6
        row_y + 12
      } else if span_start >= bot_end_x[row_idx] {
        bot_end_x[row_idx] = span_end + 6
        row_y + 49
      } else if top_end_x[row_idx] <= bot_end_x[row_idx] {
        top_end_x[row_idx] = span_end + 6
        row_y + 12
      } else {
        bot_end_x[row_idx] = span_end + 6
        row_y + 49
      }
      sb.write_string(
        "  <text x=\"\{tag_x}\" y=\"\{tag_y}\" text-anchor=\"\{tag_anchor}\" fill=\"#f8fafc\" stroke=\"#0f172a\" stroke-width=\"3\" paint-order=\"stroke\" stroke-linejoin=\"round\" font-family=\"Consolas, monospace\" font-size=\"10\">\{xml_escape(tag)}</text>\n",
      )
    }
  }

  // Causal fault chain arrows between consecutive involved nodes
  for ch in report.fault_chains {
    if ch.involved_nodes.length() >= 2 {
      let hops = ch.involved_nodes.length() - 1
      for h in 0..<hops {
        let src = ch.involved_nodes[h]
        let dst = ch.involved_nodes[h + 1]
        match (node_row.get(src), node_row.get(dst)) {
          (Some(r1), Some(r2)) => {
            let span_ch = (ch.end_ms - ch.start_ms).to_double()
            let t1 = ch.start_ms +
              (span_ch * h.to_double() / hops.to_double()).to_int64()
            let t2 = ch.start_ms +
              (span_ch * (h + 1).to_double() / hops.to_double()).to_int64()
            let x1 = map_time_x(t1, base_ms, span_ms, plot_x, plot_w) + 7
            let x2 = map_time_x(t2, base_ms, span_ms, plot_x, plot_w) + 7
            let y1 = lanes_y + r1 * row_h + row_h / 2
            let y2 = lanes_y + r2 * row_h + row_h / 2
            let cx = (x1 + x2) / 2
            sb.write_string(
              "  <path d=\"M \{x1} \{y1} C \{cx} \{y1}, \{cx} \{y2}, \{x2} \{y2}\" fill=\"none\" stroke=\"#38bdf8\" stroke-width=\"2\" stroke-opacity=\"0.85\" marker-end=\"url(#rlt-arrow)\">\n",
            )
            sb.write_string(
              "    <title>\{xml_escape(ch.title)}: \{xml_escape(ch.summary)}</title>\n",
            )
            sb.write_string("  </path>\n")
          }
          _ => ()
        }
      }
    }
  }

  // Legend footer
  let ly = lanes_y + lanes_h + 24
  sb.write_string(
    "  <rect x=\"20\" y=\"\{ly - 10}\" width=\"12\" height=\"12\" rx=\"3\" fill=\"#f59e0b\"/><text x=\"37\" y=\"\{ly}\" fill=\"#cbd5e1\" font-family=\"system-ui, sans-serif\" font-size=\"11\">WARN</text>\n",
  )
  sb.write_string(
    "  <rect x=\"90\" y=\"\{ly - 10}\" width=\"12\" height=\"12\" rx=\"3\" fill=\"#ef4444\"/><text x=\"107\" y=\"\{ly}\" fill=\"#cbd5e1\" font-family=\"system-ui, sans-serif\" font-size=\"11\">ERROR</text>\n",
  )
  sb.write_string(
    "  <rect x=\"164\" y=\"\{ly - 10}\" width=\"12\" height=\"12\" rx=\"3\" fill=\"#f43f5e\"/><text x=\"181\" y=\"\{ly}\" fill=\"#cbd5e1\" font-family=\"system-ui, sans-serif\" font-size=\"11\">FATAL</text>\n",
  )
  sb.write_string(
    "  <circle cx=\"242\" cy=\"\{ly - 4}\" r=\"4\" fill=\"#22c55e\"/><text x=\"252\" y=\"\{ly}\" fill=\"#cbd5e1\" font-family=\"system-ui, sans-serif\" font-size=\"11\">Recovered</text>\n",
  )
  sb.write_string(
    "  <rect x=\"330\" y=\"\{ly - 10}\" width=\"14\" height=\"12\" rx=\"2\" fill=\"rgba(245,158,11,0.2)\" stroke=\"#f59e0b\" stroke-dasharray=\"2 2\"/><text x=\"350\" y=\"\{ly}\" fill=\"#cbd5e1\" font-family=\"system-ui, sans-serif\" font-size=\"11\">Silence Gap</text>\n",
  )
  sb.write_string(
    "  <rect x=\"436\" y=\"\{ly - 10}\" width=\"14\" height=\"12\" rx=\"2\" fill=\"rgba(148,163,184,0.2)\" stroke=\"#94a3b8\" stroke-dasharray=\"2 2\"/><text x=\"456\" y=\"\{ly}\" fill=\"#cbd5e1\" font-family=\"system-ui, sans-serif\" font-size=\"11\">Node Dropout</text>\n",
  )
  sb.write_string(
    "  <line x1=\"554\" y1=\"\{ly - 4}\" x2=\"578\" y2=\"\{ly - 4}\" stroke=\"#38bdf8\" stroke-width=\"2\" marker-end=\"url(#rlt-arrow)\"/><text x=\"586\" y=\"\{ly}\" fill=\"#cbd5e1\" font-family=\"system-ui, sans-serif\" font-size=\"11\">Causal Fault Chain</text>\n",
  )
  sb.write_string("</svg>\n")
  sb.to_string()
}
