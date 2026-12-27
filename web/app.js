const $ = (id) => document.getElementById(id);
const decoder = new TextDecoder("utf-8");

let wasm = null;
let lastMd = "";
let lastJson = "";
let lastCsv = "";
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
  const s = Math.floor(a / 1000);
  const rem = a % 1000;
  const mm = String(Math.floor(s / 60)).padStart(2, "0");
  const ss = String(s % 60).padStart(2, "0");
  return `${sign}${mm}:${ss}.${String(rem).padStart(3, "0")}`;
}

function esc(s) {
  return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

function renderReport(data) {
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
    return `<div class="bar-col"><span>${t}</span><div class="bar-fill" style="height:${h}px"></div><span>${fmtOffset(b.start_offset_ms).slice(0, 6)}</span></div>`;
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

  const m = parseInt($("optMerge").value, 10) || 30;
  const s = parseInt($("optSilence").value, 10) || 60;
  const b = parseInt($("optBurst").value, 10) || 3;
  wasm.rlt_analyze(m, s, b);
  lastJson = readWasmBytes(wasm.rlt_get_json_len, wasm.rlt_get_json_byte);
  lastMd = readWasmBytes(wasm.rlt_get_md_len, wasm.rlt_get_md_byte);
  lastCsv = readWasmBytes(wasm.rlt_get_csv_len, wasm.rlt_get_csv_byte);
  $("btnDlMd").disabled = false;
  $("btnDlJson").disabled = false;
  $("btnDlCsv").disabled = false;
  renderReport(JSON.parse(lastJson));
}

function downloadFile(name, content, mime) {
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([content], { type: mime }));
  a.download = name;
  a.click();
}

async function loadFiles(files) {
  const chunks = [];
  for (const f of files) chunks.push(await f.text());
  stagedFiles = chunks.length > 1 ? chunks : null;
  $("logInput").value = chunks.join("\n");
  runAnalyze();
}

async function init() {
  try {
    const resp = await fetch("ros2_log_timeline.wasm");
    const bytes = await resp.arrayBuffer();
    const { instance } = await WebAssembly.instantiate(bytes, {});
    wasm = instance.exports;
    $("wasmStatus").textContent = `Wasm Ready (${(bytes.byteLength / 1024).toFixed(1)} KB)`;
    $("wasmStatus").classList.add("ready");
    wasm.rlt_load_sample();
    $("logInput").value = readWasmBytes(wasm.rlt_get_md_len, wasm.rlt_get_md_byte);
    runAnalyze();
  } catch (err) {
    $("wasmStatus").textContent = "Wasm 加载失败（请通过本地 HTTP 服务打开）";
    console.error(err);
  }
}

$("logInput").addEventListener("input", () => { stagedFiles = null; });
$("btnAnalyze").addEventListener("click", runAnalyze);
$("btnSample").addEventListener("click", () => {
  if (!wasm) return;
  stagedFiles = null;
  wasm.rlt_load_sample();
  $("logInput").value = readWasmBytes(wasm.rlt_get_md_len, wasm.rlt_get_md_byte);
  runAnalyze();
});
$("btnDlMd").addEventListener("click", () => downloadFile("fault_timeline.md", lastMd, "text/markdown"));
$("btnDlJson").addEventListener("click", () => downloadFile("fault_timeline.json", lastJson, "application/json"));
$("btnDlCsv").addEventListener("click", () => downloadFile("fault_timeline.csv", lastCsv, "text/csv"));
$("fileInput").addEventListener("change", (e) => e.target.files.length && loadFiles(e.target.files));
const dz = $("dropZone");
dz.addEventListener("dragover", (e) => { e.preventDefault(); dz.classList.add("over"); });
dz.addEventListener("dragleave", () => dz.classList.remove("over"));
dz.addEventListener("drop", (e) => { e.preventDefault(); dz.classList.remove("over"); if (e.dataTransfer.files.length) loadFiles(e.dataTransfer.files); });

init();
