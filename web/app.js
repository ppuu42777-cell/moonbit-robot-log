const $ = (id) => document.getElementById(id);
const decoder = new TextDecoder("utf-8");

let wasm = null;
let lastMd = "";
let lastJson = "";
let lastCsv = "";
let lastSvg = "";
let lastCmpMd = "";
let lastCmpJson = "";
let stagedFiles = null;

function readWasmBytes(lenFn, byteFn) {
  const len = lenFn();
  const buf = new Uint8Array(len);
  for (let i = 0; i < len; i++) buf[i] = byteFn(i) & 0xff;
  return decoder.decode(buf);
}

function pushString(resetFn, pushCharFn, str) {
  if (resetFn) resetFn();
  for (const ch of str) pushCharFn(ch.codePointAt(0));
}

function fmtOffset(ms) {
  const sign = ms < 0 ? "-" : "+";
  const a = Math.abs(ms);
  const totalS = Math.floor(a / 1000);
  const rem = a % 1000;
  const h = Math.floor(totalS / 3600);
  const mm = String(Math.floor((totalS % 3600) / 60)).padStart(2, "0");
  const ss = String(totalS % 60).padStart(2, "0");
  const mmm = String(rem).padStart(3, "0");
  return h > 0 ? `${sign}${h}:${mm}:${ss}.${mmm}` : `${sign}${mm}:${ss}.${mmm}`;
}

function fmtBucketLabel(ms) {
  const totalS = Math.floor(Math.abs(ms) / 1000);
  if (totalS >= 86400 * 365) return `+${Math.floor(totalS / (86400 * 365))}y`;
  if (totalS >= 86400) return `+${Math.floor(totalS / 86400)}d`;
  if (totalS >= 3600) return `+${Math.floor(totalS / 3600)}h`;
  const mm = String(Math.floor(totalS / 60)).padStart(2, "0");
  const ss = String(totalS % 60).padStart(2, "0");
  return `+${mm}:${ss}`;
}

function parseIntOpt(id, fallback, minVal) {
  const n = parseInt($(id).value, 10);
  return Number.isNaN(n) || n < minVal ? fallback : n;
}

function esc(s) {
  return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

function signed(n) {
  return n > 0 ? `+${n}` : `${n}`;
}

function renderReport(data, svgText) {
  const lv = data.levels || {};
  const hs = data.health_score ?? 100;
  const hsClass = hs >= 80 ? "ok" : hs >= 50 ? "warn" : "fatal";
  $("kpis").innerHTML = [
    ["健康评分", `${hs}/100`, hsClass],
    ["日志条目", data.total_entries, ""],
    ["时长", `${(data.duration_ms / 1000).toFixed(1)}s`, ""],
    ["WARN", lv.WARN || 0, "warn"],
    ["ERROR", lv.ERROR || 0, "err"],
    ["FATAL", lv.FATAL || 0, "fatal"],
    ["故障事件", data.incidents.length, ""],
    ["故障链", (data.fault_chains || []).length, "fatal"],
    ["静默/失联", data.silence_gaps.length + (data.node_dropouts || []).length, "warn"],
  ].map(([k, v, c]) => `<div class="kpi ${c}"><span>${k}</span><b>${v}</b></div>`).join("");

  $("svgCanvas").innerHTML = svgText || "";

  const chains = data.fault_chains || [];
  $("chainsBox").classList.toggle("hidden", !chains.length);
  $("chainsList").innerHTML = chains.map((c) =>
    `<div class="chain-card"><b>${esc(c.title)} (${fmtOffset(c.start_offset_ms)} ~ ${fmtOffset(c.end_offset_ms)})</b><div>${esc(c.summary)}</div>${c.remediation ? `<div class="chain-hint">建议：${esc(c.remediation)}</div>` : ""}</div>`
  ).join("");

  const dropouts = data.node_dropouts || [];
  const clocks = data.clock_anomalies || [];
  $("anomaliesBox").classList.toggle("hidden", !dropouts.length && !clocks.length);
  $("anomaliesList").innerHTML = [
    ...dropouts.map((d) => `<div class="silence-card">节点失联：<b>${esc(d.node)}</b> 已静默 ${(d.silent_for_ms / 1000).toFixed(1)}s（末条 ${esc(d.last_level)} / ${esc(d.last_category)}）</div>`),
    ...clocks.map((a) => `<div class="silence-card">时钟跳变：第 ${a.line_no} 行 <b>${esc(a.node)}</b> 发生 ${esc(a.kind)}（${(a.delta_ms / 1000).toFixed(1)}s）</div>`),
  ].join("");

  const buckets = data.time_buckets || [];
  const maxB = Math.max(1, ...buckets.map((b) => b.warn + b.error + b.fatal));
  const stepS = ((data.bucket_size_ms || 60000) / 1000).toFixed(0);
  $("trendTitle").textContent = `故障率时间趋势（分桶宽度 ${stepS}s）`;
  $("trendBox").classList.toggle("hidden", !buckets.length || !data.faults.length);
  $("trendBars").innerHTML = buckets.map((b) => {
    const t = b.warn + b.error + b.fatal;
    const h = Math.max(4, Math.round((t / maxB) * 64));
    return `<div class="bar-col"><span>${t}</span><div class="bar-fill" style="height:${h}px"></div><span>${fmtBucketLabel(b.start_offset_ms)}</span></div>`;
  }).join("");

  $("incidentsTable").innerHTML = `<thead><tr><th>起始</th><th>节点</th><th>分类</th><th>次数</th><th>级别</th><th>爆发</th><th>恢复</th></tr></thead><tbody>` +
    (data.incidents.length ? data.incidents.map((inc) =>
      `<tr><td>${fmtOffset(inc.start_offset_ms)}</td><td>${esc(inc.node)}</td><td>${esc(inc.category)}</td><td>${inc.count}</td><td><span class="lv ${inc.max_level}">${inc.max_level}</span></td><td>${inc.burst ? "是" : "否"}</td><td>${inc.recovered ? `${(inc.recovery_ms / 1000).toFixed(1)}s后` : "未恢复"}</td></tr>`
    ).join("") : `<tr><td colspan="7">无故障事件</td></tr>`) + `</tbody>`;

  $("silenceBox").classList.toggle("hidden", !data.silence_gaps.length);
  $("silenceList").innerHTML = data.silence_gaps.map((g) =>
    `<div class="silence-card">全局静默 ${(g.duration_ms / 1000).toFixed(1)}s（${fmtOffset(g.start_offset_ms)} → ${fmtOffset(g.end_offset_ms)}）</div>`
  ).join("");

  $("timelineTable").innerHTML = `<thead><tr><th>时间</th><th>级别</th><th>节点</th><th>分类</th><th>消息</th></tr></thead><tbody>` +
    (data.faults.length ? data.faults.map((f) =>
      `<tr><td>${fmtOffset(f.offset_ms)}</td><td><span class="lv ${f.level}">${f.level}</span></td><td>${esc(f.node)}</td><td>${esc(f.category)}</td><td>${esc(f.message)}</td></tr>`
    ).join("") : `<tr><td colspan="5">日志健康，无 WARN 以上条目</td></tr>`) + `</tbody>`;
}

function runAnalyze() {
  if (!wasm) return;
  wasm.rlt_reset_input();
  if (stagedFiles && stagedFiles.length > 1) {
    for (const chunk of stagedFiles) {
      pushString(null, wasm.rlt_push_input_char, chunk);
      wasm.rlt_commit_input_file();
    }
  } else {
    pushString(null, wasm.rlt_push_input_char, $("logInput").value);
  }
  pushString(wasm.rlt_reset_rules, wasm.rlt_push_rules_char, $("rulesInput").value);
  wasm.rlt_reset_filter();
  pushString(null, wasm.rlt_push_filter_node_char, $("fltNode").value);
  pushString(null, wasm.rlt_push_filter_cat_char, $("fltCat").value);
  wasm.rlt_set_filter_min_level(parseInt($("fltLevel").value, 10));

  const m = parseIntOpt("optMerge", 30, 0);
  const s = parseIntOpt("optSilence", 60, 0);
  const b = parseIntOpt("optBurst", 3, 1);
  wasm.rlt_analyze(m, s, b);
  lastJson = readWasmBytes(wasm.rlt_get_json_len, wasm.rlt_get_json_byte);
  lastMd = readWasmBytes(wasm.rlt_get_md_len, wasm.rlt_get_md_byte);
  lastCsv = readWasmBytes(wasm.rlt_get_csv_len, wasm.rlt_get_csv_byte);
  lastSvg = readWasmBytes(wasm.rlt_get_svg_len, wasm.rlt_get_svg_byte);
  $("btnDlSvg").disabled = false;
  $("btnDlMd").disabled = false;
  $("btnDlJson").disabled = false;
  $("btnDlCsv").disabled = false;
  renderReport(JSON.parse(lastJson), lastSvg);
}

function renderDeltaRows(list) {
  return `<thead><tr><th>节点</th><th>分类</th><th>基线次数</th><th>候选次数</th><th>级别变化</th><th>状态</th></tr></thead><tbody>` +
    list.map((d) =>
      `<tr><td>${esc(d.node)}</td><td>${esc(d.category)}</td><td>${d.baseline_count}</td><td>${d.candidate_count}</td><td>${esc(d.baseline_max_level || "none")} → ${esc(d.candidate_max_level || "none")}</td><td>${esc(d.status)}</td></tr>`
    ).join("") + `</tbody>`;
}

function runCompare() {
  if (!wasm) return;
  wasm.rlt_reset_compare();
  pushString(null, wasm.rlt_push_compare_base_char, $("cmpBaseInput").value);
  pushString(null, wasm.rlt_push_compare_cand_char, $("cmpCandInput").value);
  pushString(wasm.rlt_reset_rules, wasm.rlt_push_rules_char, $("rulesInput").value);
  const m = parseIntOpt("optMerge", 30, 0);
  const s = parseIntOpt("optSilence", 60, 0);
  const b = parseIntOpt("optBurst", 3, 1);
  wasm.rlt_compare(m, s, b);
  lastCmpJson = readWasmBytes(wasm.rlt_get_json_len, wasm.rlt_get_json_byte);
  lastCmpMd = readWasmBytes(wasm.rlt_get_md_len, wasm.rlt_get_md_byte);
  $("btnCmpDlMd").disabled = false;
  $("btnCmpDlJson").disabled = false;

  const d = JSON.parse(lastCmpJson);
  const banner = $("cmpBanner");
  banner.className = `cmp-banner ${d.verdict}`;
  banner.textContent = `回归结论：${d.verdict} · 健康评分 ${d.baseline_health_score} → ${d.candidate_health_score} (${signed(d.health_delta)})`;

  const dl = d.deltas || {};
  $("cmpKpis").innerHTML = [
    ["健康分变化", signed(d.health_delta), d.health_delta < 0 ? "fatal" : d.health_delta > 0 ? "ok" : ""],
    ["WARN 变化", signed(dl.warn || 0), (dl.warn || 0) > 0 ? "warn" : ""],
    ["ERROR 变化", signed(dl.error || 0), (dl.error || 0) > 0 ? "err" : ""],
    ["FATAL 变化", signed(dl.fatal || 0), (dl.fatal || 0) > 0 ? "fatal" : ""],
    ["新增/恶化项", d.regressions.length, d.regressions.length ? "fatal" : "ok"],
    ["消除/缓解项", d.resolved.length, d.resolved.length ? "ok" : ""],
  ].map(([k, v, c]) => `<div class="kpi ${c}"><span>${k}</span><b>${v}</b></div>`).join("");

  $("cmpRegBox").classList.toggle("hidden", !d.regressions.length);
  if (d.regressions.length) $("cmpRegTable").innerHTML = renderDeltaRows(d.regressions);
  $("cmpResBox").classList.toggle("hidden", !d.resolved.length);
  if (d.resolved.length) $("cmpResTable").innerHTML = renderDeltaRows(d.resolved);
}

function loadPreset(id) {
  if (!wasm) return;
  stagedFiles = null;
  wasm.rlt_load_preset(id);
  $("logInput").value = readWasmBytes(wasm.rlt_get_md_len, wasm.rlt_get_md_byte);
  runAnalyze();
}

function loadCompareSample() {
  if (!wasm) return;
  wasm.rlt_load_compare_sample();
  $("cmpBaseInput").value = readWasmBytes(wasm.rlt_get_compare_base_len, wasm.rlt_get_compare_base_byte);
  $("cmpCandInput").value = readWasmBytes(wasm.rlt_get_compare_cand_len, wasm.rlt_get_compare_cand_byte);
  runCompare();
}

function downloadFile(name, content, mime) {
  const url = URL.createObjectURL(new Blob([content], { type: mime }));
  const a = document.createElement("a");
  a.href = url;
  a.download = name;
  a.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

async function loadFiles(files) {
  const chunks = [];
  for (const f of files) chunks.push(await f.text());
  stagedFiles = chunks.length > 1 ? chunks : null;
  $("logInput").value = chunks.join("\n");
  runAnalyze();
}

function switchTab(mode) {
  const isCmp = mode === "compare";
  $("tabAnalyze").classList.toggle("active", !isCmp);
  $("tabCompare").classList.toggle("active", isCmp);
  $("analyzeView").classList.toggle("hidden", isCmp);
  $("compareView").classList.toggle("hidden", !isCmp);
  if (isCmp && !$("cmpBaseInput").value) loadCompareSample();
}

async function init() {
  try {
    const resp = await fetch("ros2_log_timeline.wasm");
    const bytes = await resp.arrayBuffer();
    const { instance } = await WebAssembly.instantiate(bytes, {});
    wasm = instance.exports;
    $("wasmStatus").textContent = `Wasm Ready (${(bytes.byteLength / 1024).toFixed(1)} KB)`;
    $("wasmStatus").classList.add("ready");
    loadPreset(0);
  } catch (err) {
    $("wasmStatus").textContent = "Wasm 加载失败（请通过本地 HTTP 服务打开）";
    console.error(err);
  }
}

$("tabAnalyze").addEventListener("click", () => switchTab("analyze"));
$("tabCompare").addEventListener("click", () => switchTab("compare"));
$("presetSelect").addEventListener("change", (e) => loadPreset(parseInt(e.target.value, 10) || 0));
$("logInput").addEventListener("input", () => { stagedFiles = null; });
$("btnAnalyze").addEventListener("click", runAnalyze);
$("btnDlSvg").addEventListener("click", () => downloadFile("fault_timeline.svg", lastSvg, "image/svg+xml"));
$("btnDlMd").addEventListener("click", () => downloadFile("fault_timeline.md", lastMd, "text/markdown"));
$("btnDlJson").addEventListener("click", () => downloadFile("fault_timeline.json", lastJson, "application/json"));
$("btnDlCsv").addEventListener("click", () => downloadFile("fault_timeline.csv", lastCsv, "text/csv"));
$("btnCmpSample").addEventListener("click", loadCompareSample);
$("btnRunCompare").addEventListener("click", runCompare);
$("btnCmpDlMd").addEventListener("click", () => downloadFile("regression_diff.md", lastCmpMd, "text/markdown"));
$("btnCmpDlJson").addEventListener("click", () => downloadFile("regression_diff.json", lastCmpJson, "application/json"));
$("fileInput").addEventListener("change", (e) => e.target.files.length && loadFiles(e.target.files));
const dz = $("dropZone");
dz.addEventListener("dragover", (e) => { e.preventDefault(); dz.classList.add("over"); });
dz.addEventListener("dragleave", () => dz.classList.remove("over"));
dz.addEventListener("drop", (e) => { e.preventDefault(); dz.classList.remove("over"); if (e.dataTransfer.files.length) loadFiles(e.dataTransfer.files); });

init();
