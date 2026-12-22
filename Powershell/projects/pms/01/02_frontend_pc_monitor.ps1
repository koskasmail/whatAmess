#requires -Version 5.1
<#
    Build-Dashboard.ps1

    Reads rd.json and all listed i-*.json report files from the script's folder
    (or a custom folder), generates a self-contained dashboard.html with graphs
    and per-server tabs, and opens it in your default browser.
#>

$ErrorActionPreference = "Stop"


# ---------------------------- Configuration ----------------------------

$ScriptDirectory = Split-Path -Parent $MyInvocation.MyCommand.Path
$RdPath = Join-Path $ScriptDirectory "rd.json"
$DefaultOutputHtmlPath = Join-Path $ScriptDirectory "dashboard.html"

if (-not (Test-Path -LiteralPath $RdPath -PathType Leaf)) {
    throw "Index file not found: $RdPath. Create rd.json listing your report JSON files first."
}

try {
    $RdConfig = Get-Content -LiteralPath $RdPath -Raw -Encoding UTF8 | ConvertFrom-Json
}
catch {
    throw "Failed to parse rd.json: $($_.Exception.Message)"
}

$DashboardTitle = if ($RdConfig.title) { [string]$RdConfig.title } else { "Server Monitor Dashboard" }

$OutputHtmlPath = if ($RdConfig.output -and -not [string]::IsNullOrWhiteSpace([string]$RdConfig.output)) {
    ([string]$RdConfig.output).Trim()
}
else {
    $DefaultOutputHtmlPath
}

if (-not [System.IO.Path]::IsPathRooted($OutputHtmlPath)) {
    $OutputHtmlPath = Join-Path $ScriptDirectory $OutputHtmlPath
}

$OutputParentDir = Split-Path -Parent $OutputHtmlPath
if (-not [string]::IsNullOrWhiteSpace($OutputParentDir) -and -not (Test-Path -LiteralPath $OutputParentDir -PathType Container)) {
    New-Item -ItemType Directory -Path $OutputParentDir -Force | Out-Null
}

# # ---------------------------- Configuration ----------------------------

# $ScriptDirectory = Split-Path -Parent $MyInvocation.MyCommand.Path
# $RdPath = Join-Path $ScriptDirectory "rd.json"
# $OutputHtmlPath = Join-Path $ScriptDirectory "dashboard.html"


# if (-not (Test-Path -LiteralPath $RdPath -PathType Leaf)) {
#     throw "Index file not found: $RdPath. Create rd.json listing your report JSON files first."
# }

# try {
#     $RdConfig = Get-Content -LiteralPath $RdPath -Raw -Encoding UTF8 | ConvertFrom-Json
# }
# catch {
#     throw "Failed to parse rd.json: $($_.Exception.Message)"
# }

# $DashboardTitle = if ($RdConfig.title) { [string]$RdConfig.title } else { "Server Monitor Dashboard" }

# Normalize entries from rd.json (supports array of strings or objects with label/file)
$RawItems = @()
if ($RdConfig -is [System.Array]) {
    $RawItems = $RdConfig
}
elseif ($RdConfig.reports) {
    $RawItems = @($RdConfig.reports)
}
elseif ($RdConfig.files) {
    $RawItems = @($RdConfig.files)
}

if ($RawItems.Count -eq 0) {
    throw "rd.json does not contain any report entries."
}

$LoadedReports = New-Object System.Collections.Generic.List[object]

foreach ($Item in $RawItems) {
    $FileName = $null
    $Label = $null

    if ($Item -is [string]) {
        $FileName = $Item.Trim()
        $Label = ($FileName -replace '^i-|\.json$', '')
    }
    else {
        $FileName = ([string]$Item.file).Trim()
        $Label = if ($Item.label) { [string]$Item.label } elseif ($Item.name) { [string]$Item.name } else { ($FileName -replace '^i-|\.json$', '') }
    }

    if ([string]::IsNullOrWhiteSpace($FileName)) { continue }

    $FullReportPath = if ([System.IO.Path]::IsPathRooted($FileName)) {
        $FileName
    }
    else {
        Join-Path $ScriptDirectory $FileName
    }

    if (-not (Test-Path -LiteralPath $FullReportPath -PathType Leaf)) {
        $LoadedReports.Add([PSCustomObject]@{
            label = $Label
            file  = $FileName
            data  = $null
            error = "File not found: $FullReportPath"
        }) | Out-Null
        continue
    }

    try {
        $ParsedData = Get-Content -LiteralPath $FullReportPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $LoadedReports.Add([PSCustomObject]@{
            label = $Label
            file  = $FileName
            data  = $ParsedData
            error = $null
        }) | Out-Null
    }
    catch {
        $LoadedReports.Add([PSCustomObject]@{
            label = $Label
            file  = $FileName
            data  = $null
            error = "Invalid JSON in ${FileName}: $($_.Exception.Message)"
        }) | Out-Null
    }
}

# Serialize all loaded reports into JSON to embed safely inside HTML
$PayloadObject = [PSCustomObject]@{
    title       = $DashboardTitle
    generatedAt = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
    entries     = $LoadedReports.ToArray()
}

# Prevent closing script tag injection inside JSON strings
$EmbeddedJson = ($PayloadObject | ConvertTo-Json -Depth 15 -Compress) -replace '</', '<\/'

# ---------------------------- HTML + CSS + JS Template ----------------------------

$HtmlContent = @"
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>$DashboardTitle</title>
  <style>
    :root {
      --bg: #0f172a;
      --surface: #1e293b;
      --surface-alt: #263349;
      --border: #334155;
      --text: #f8fafc;
      --muted: #94a3b8;
      --accent: #38bdf8;
      --ok: #22c55e;
      --warn: #f59e0b;
      --crit: #ef4444;
      --radius: 14px;
    }

    * {
      box-sizing: border-box;
      margin: 0;
      padding: 0;
    }

    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background: var(--bg);
      color: var(--text);
      line-height: 1.5;
      min-height: 100vh;
    }

    .topbar {
      display: flex;
      justify-content: space-between;
      align-items: center;
      flex-wrap: wrap;
      gap: 1rem;
      padding: 1.25rem 2rem;
      background: var(--surface);
      border-bottom: 1px solid var(--border);
    }

    .brand {
      display: flex;
      align-items: center;
      gap: 0.9rem;
    }

    .logo-dot {
      width: 14px;
      height: 14px;
      border-radius: 50%;
      background: var(--accent);
      box-shadow: 0 0 14px var(--accent);
    }

    .brand h1 {
      font-size: 1.25rem;
      font-weight: 700;
    }

    .subtitle {
      font-size: 0.82rem;
      color: var(--muted);
    }

    .controls {
      display: flex;
      align-items: center;
      gap: 0.75rem;
    }

    .btn {
      border: 1px solid var(--border);
      background: var(--surface-alt);
      color: var(--text);
      padding: 0.55rem 1rem;
      border-radius: 9px;
      font-size: 0.88rem;
      font-weight: 600;
      cursor: pointer;
      transition: 0.18s ease;
      display: inline-flex;
      align-items: center;
      gap: 0.4rem;
    }

    .btn:hover {
      border-color: var(--accent);
      background: #2f3f59;
    }

    .tabs-bar {
      display: flex;
      gap: 0.5rem;
      padding: 0.9rem 2rem 0;
      border-bottom: 1px solid var(--border);
      overflow-x: auto;
      background: rgba(30, 41, 59, 0.45);
    }

    .tab-btn {
      background: transparent;
      border: 1px solid transparent;
      border-bottom: none;
      color: var(--muted);
      padding: 0.7rem 1.25rem;
      border-radius: 10px 10px 0 0;
      font-size: 0.92rem;
      font-weight: 600;
      cursor: pointer;
      display: flex;
      align-items: center;
      gap: 0.5rem;
      white-space: nowrap;
      transition: 0.15s ease;
    }

    .tab-btn:hover {
      color: var(--text);
      background: rgba(255, 255, 255, 0.04);
    }

    .tab-btn.active {
      background: var(--bg);
      color: var(--accent);
      border-color: var(--border);
      position: relative;
    }

    .tab-btn.active::after {
      content: "";
      position: absolute;
      bottom: -1px;
      left: 0;
      right: 0;
      height: 2px;
      background: var(--bg);
    }

    .tab-badge {
      width: 8px;
      height: 8px;
      border-radius: 50%;
      background: var(--ok);
    }

    .tab-badge.has-errors {
      background: var(--crit);
    }

    .container {
      max-width: 1320px;
      margin: 0 auto;
      padding: 1.75rem 2rem 3rem;
    }

    .meta-banner {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(210px, 1fr));
      gap: 1rem;
      margin-bottom: 1.5rem;
    }

    .meta-card,
    .panel {
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: var(--radius);
      padding: 1.25rem;
    }

    .meta-label {
      font-size: 0.78rem;
      text-transform: uppercase;
      letter-spacing: 0.05em;
      color: var(--muted);
    }

    .meta-value {
      font-size: 1.05rem;
      font-weight: 700;
      margin-top: 0.25rem;
    }

    .meta-sub {
      font-size: 0.8rem;
      color: var(--muted);
      margin-top: 0.2rem;
    }

    .charts-grid {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(320px, 1fr));
      gap: 1.25rem;
      margin-bottom: 1.5rem;
    }

    .panel-header {
      display: flex;
      justify-content: space-between;
      align-items: center;
      margin-bottom: 1rem;
    }

    .panel-title {
      font-size: 1rem;
      font-weight: 700;
    }

    .donut-wrap {
      display: flex;
      align-items: center;
      gap: 1.5rem;
    }

    .donut-svg {
      width: 132px;
      height: 132px;
      flex-shrink: 0;
    }

    .donut-bg {
      fill: none;
      stroke: var(--surface-alt);
      stroke-width: 12;
    }

    .donut-fg {
      fill: none;
      stroke-width: 12;
      stroke-linecap: round;
      transform: rotate(-90deg);
      transform-origin: 50% 50%;
      transition: stroke-dashoffset 0.5s ease;
    }

    .donut-text {
      fill: var(--text);
      font-size: 1.25rem;
      font-weight: 700;
      text-anchor: middle;
      dominant-baseline: central;
    }

    .stat-list {
      display: flex;
      flex-direction: column;
      gap: 0.55rem;
      width: 100%;
    }

    .stat-row {
      display: flex;
      justify-content: space-between;
      font-size: 0.9rem;
      border-bottom: 1px solid rgba(255, 255, 255, 0.05);
      padding-bottom: 0.35rem;
    }

    .stat-row span:first-child {
      color: var(--muted);
    }

    .stat-row strong {
      font-variant-numeric: tabular-nums;
    }

    .storage-item {
      margin-bottom: 1rem;
    }

    .storage-item:last-child {
      margin-bottom: 0;
    }

    .storage-head {
      display: flex;
      justify-content: space-between;
      font-size: 0.88rem;
      margin-bottom: 0.35rem;
      gap: 0.5rem;
    }

    .bar-track {
      width: 100%;
      height: 12px;
      background: var(--surface-alt);
      border-radius: 999px;
      overflow: hidden;
    }

    .bar-fill {
      height: 100%;
      border-radius: 999px;
      transition: width 0.45s ease;
    }

    .table-wrap {
      overflow-x: auto;
    }

    table {
      width: 100%;
      border-collapse: collapse;
      font-size: 0.9rem;
    }

    th, td {
      text-align: left;
      padding: 0.75rem 0.85rem;
      border-bottom: 1px solid var(--border);
    }

    th {
      color: var(--muted);
      font-size: 0.78rem;
      text-transform: uppercase;
      letter-spacing: 0.04em;
    }

    .pill {
      display: inline-block;
      padding: 0.2rem 0.6rem;
      border-radius: 999px;
      font-size: 0.76rem;
      font-weight: 700;
    }

    .pill-ok {
      background: rgba(34, 197, 94, 0.16);
      color: var(--ok);
    }

    .pill-warn {
      background: rgba(245, 158, 11, 0.16);
      color: var(--warn);
    }

    .pill-crit {
      background: rgba(239, 68, 68, 0.16);
      color: var(--crit);
    }

    .error-list {
      list-style: none;
      display: flex;
      flex-direction: column;
      gap: 0.6rem;
    }

    .error-item {
      background: rgba(239, 68, 68, 0.1);
      border: 1px solid rgba(239, 68, 68, 0.35);
      border-radius: 9px;
      padding: 0.7rem 0.95rem;
      font-size: 0.88rem;
    }

    .error-section {
      font-weight: 700;
      color: var(--crit);
      text-transform: uppercase;
      margin-right: 0.5rem;
    }

    .empty-state {
      background: var(--surface);
      border: 1px dashed var(--border);
      border-radius: var(--radius);
      padding: 2.5rem;
      text-align: center;
      color: var(--muted);
    }
  </style>
</head>
<body>
  <header class="topbar">
    <div class="brand">
      <div class="logo-dot"></div>
      <div>
        <h1 id="dashboardTitle">$DashboardTitle</h1>
        <p id="generatedSubtitle" class="subtitle"></p>
      </div>
    </div>

    <div class="controls">
      <label class="btn" title="Load additional i-*.json files manually">
        + Load Extra JSON
        <input id="filePicker" type="file" accept=".json" multiple hidden />
      </label>
    </div>
  </header>

  <nav id="tabsBar" class="tabs-bar" aria-label="Server Tabs"></nav>

  <main id="dashboardContent" class="container"></main>

  <script id="embeddedData" type="application/json">$EmbeddedJson</script>
  <script>
    const payload = JSON.parse(document.getElementById("embeddedData").textContent);
    const state = {
      entries: Array.isArray(payload.entries) ? payload.entries : [],
      activeIndex: 0
    };

    const tabsBar = document.getElementById("tabsBar");
    const dashboardContent = document.getElementById("dashboardContent");
    const generatedSubtitle = document.getElementById("generatedSubtitle");
    const filePicker = document.getElementById("filePicker");

    generatedSubtitle.textContent = "Built by PowerShell • " + (payload.generatedAt || "");

    function getStatusColor(percent) {
      if (percent == null || Number.isNaN(Number(percent))) return "var(--accent)";
      if (percent >= 90) return "var(--crit)";
      if (percent >= 75) return "var(--warn)";
      return "var(--ok)";
    }

    function formatMB(mb) {
      if (mb == null || Number.isNaN(Number(mb))) return "N/A";
      const num = Number(mb);
      if (num >= 1024) {
        return num.toLocaleString() + " MB (" + (num / 1024).toFixed(2) + " GB)";
      }
      return num.toLocaleString() + " MB";
    }

    function escapeHtml(value) {
      if (value == null) return "";
      return String(value)
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;");
    }

    function renderTabs() {
      tabsBar.innerHTML = state.entries
        .map((entry, idx) => {
          const isActive = idx === state.activeIndex;
          const hasErrors =
            Boolean(entry.error) ||
            (entry.data && Array.isArray(entry.data["collection-errors"]) && entry.data["collection-errors"].length > 0);
          const tabTitle = (entry.data && entry.data["server-name"]) || entry.label;

          return '<button class="tab-btn ' + (isActive ? "active" : "") + '" data-index="' + idx + '">' +
            '<span class="tab-badge ' + (hasErrors ? "has-errors" : "") + '"></span>' +
            '<span>' + escapeHtml(tabTitle) + '</span>' +
            '</button>';
        })
        .join("");

      tabsBar.querySelectorAll(".tab-btn").forEach((btn) => {
        btn.addEventListener("click", () => {
          state.activeIndex = Number(btn.dataset.index);
          renderTabs();
          renderActiveReport();
        });
      });
    }

    function createDonutSvg(percent) {
      const safePct = percent == null || Number.isNaN(Number(percent))
        ? 0
        : Math.max(0, Math.min(100, Number(percent)));
      const radius = 50;
      const circumference = 2 * Math.PI * radius;
      const offset = circumference - (safePct / 100) * circumference;
      const color = getStatusColor(safePct);
      const label = percent == null ? "N/A" : safePct + "%";

      return '<svg class="donut-svg" viewBox="0 0 120 120">' +
        '<circle class="donut-bg" cx="60" cy="60" r="' + radius + '"></circle>' +
        '<circle class="donut-fg" cx="60" cy="60" r="' + radius + '" stroke="' + color + '" ' +
        'stroke-dasharray="' + circumference + '" stroke-dashoffset="' + offset + '"></circle>' +
        '<text class="donut-text" x="60" y="60">' + escapeHtml(label) + '</text>' +
        '</svg>';
    }

    function renderActiveReport() {
      const entry = state.entries[state.activeIndex];
      if (!entry) {
        dashboardContent.innerHTML = '<div class="empty-state">No report data available.</div>';
        return;
      }

      if (entry.error || !entry.data) {
        dashboardContent.innerHTML =
          '<div class="empty-state">' +
          '<p><strong>Failed to load <code>' + escapeHtml(entry.file) + '</code></strong></p>' +
          '<p style="margin-top:0.5rem;">' + escapeHtml(entry.error || "Unknown error") + '</p>' +
          '</div>';
        return;
      }

      const d = entry.data;
      const os = d["operating-system"] || {};
      const cpu = d.cpu || {};
      const mem = d.memory || {};
      const storage = Array.isArray(d.storage) ? d.storage : [];
      const services = Array.isArray(d.services) ? d.services : [];
      const errors = Array.isArray(d["collection-errors"]) ? d["collection-errors"] : [];

      const cpuPct = cpu["used-percent"];
      const memPct = mem["used-percent"];

      const storageHtml = storage.length
        ? storage.map((disk, idx) => {
            const pct = disk["used-percent"] ?? 0;
            const color = getStatusColor(pct);
            const driveLabel = disk.drive
              ? (disk.drive + " " + (disk["volume-name"] || "")).trim()
              : "Volume #" + (idx + 1);

            return '<div class="storage-item">' +
              '<div class="storage-head">' +
              '<strong>' + escapeHtml(driveLabel) + '</strong>' +
              '<span>' + pct + '% used • Used: ' + escapeHtml(formatMB(disk["used-mb"])) +
              ' • Free: ' + escapeHtml(formatMB(disk["free-mb"])) +
              ' / Total: ' + escapeHtml(formatMB(disk["total-mb"])) + '</span>' +
              '</div>' +
              '<div class="bar-track">' +
              '<div class="bar-fill" style="width:' + Math.min(100, Math.max(0, pct)) + '%; background:' + color + ';"></div>' +
              '</div></div>';
          }).join("")
        : '<p class="meta-sub">No storage volumes reported.</p>';

      const servicesHtml = services.length
        ? '<div class="table-wrap"><table><thead><tr>' +
          '<th>Service Name</th><th>Display Name</th><th>Status</th><th>Start Mode</th><th>PID</th><th>CPU %</th><th>Memory</th>' +
          '</tr></thead><tbody>' +
          services.map((svc) => {
            const running = svc.active || String(svc.status).toLowerCase() === "running";
            return '<tr>' +
              '<td><strong>' + escapeHtml(svc.name) + '</strong></td>' +
              '<td>' + escapeHtml(svc["display-name"]) + '</td>' +
              '<td><span class="pill ' + (running ? "pill-ok" : "pill-crit") + '">' + escapeHtml(svc.status || "Unknown") + '</span></td>' +
              '<td>' + escapeHtml(svc["start-mode"] || "-") + '</td>' +
              '<td>' + (svc["process-id"] ?? "-") + '</td>' +
              '<td>' + (svc["cpu-percent"] != null ? svc["cpu-percent"] + "%" : "-") + '</td>' +
              '<td>' + (svc["memory-mb"] != null ? svc["memory-mb"] + " MB" : "-") + '</td>' +
              '</tr>';
          }).join("") +
          '</tbody></table></div>'
        : '<p class="meta-sub">No matching services found.</p>';

      const errorsHtml = errors.length
        ? '<section class="panel" style="margin-top:1.5rem;">' +
          '<div class="panel-header"><h2 class="panel-title">Collection Errors (' + errors.length + ')</h2></div>' +
          '<ul class="error-list">' +
          errors.map((err) =>
            '<li class="error-item"><span class="error-section">[' + escapeHtml(err.section) + ']</span>' +
            '<span>' + escapeHtml(err.message) + '</span></li>'
          ).join("") +
          '</ul></section>'
        : "";

      dashboardContent.innerHTML =
        '<section class="meta-banner">' +
          '<div class="meta-card"><div class="meta-label">Server Name</div>' +
          '<div class="meta-value">' + escapeHtml(d["server-name"] || entry.label) + '</div>' +
          '<div class="meta-sub">Source: ' + escapeHtml(entry.file) + '</div></div>' +

          '<div class="meta-card"><div class="meta-label">Operating System</div>' +
          '<div class="meta-value">' + escapeHtml(os.caption || "Unknown OS") + '</div>' +
          '<div class="meta-sub">Build ' + escapeHtml(os["build-number"] || "-") + ' • ' + escapeHtml(os.architecture || "-") + '</div></div>' +

          '<div class="meta-card"><div class="meta-label">Uptime</div>' +
          '<div class="meta-value">' + (os["uptime-hours"] != null ? os["uptime-hours"] + " hrs" : "N/A") + '</div>' +
          '<div class="meta-sub">Last Boot: ' + escapeHtml(os["last-boot-time"] || "-") + '</div></div>' +

          '<div class="meta-card"><div class="meta-label">Report Timestamp</div>' +
          '<div class="meta-value">' + escapeHtml(d.date || "-") + ' ' + escapeHtml(d.time || "") + '</div>' +
          '<div class="meta-sub">' + escapeHtml(d.connection || "") + '</div></div>' +
        '</section>' +

        '<section class="charts-grid">' +
          '<div class="panel">' +
            '<div class="panel-header"><h2 class="panel-title">CPU Utilization</h2>' +
            '<span class="pill ' + (cpuPct >= 90 ? "pill-crit" : cpuPct >= 75 ? "pill-warn" : "pill-ok") + '">' +
            (cpuPct != null ? cpuPct + "%" : "N/A") + '</span></div>' +
            '<div class="donut-wrap">' + createDonutSvg(cpuPct) +
            '<div class="stat-list">' +
            '<div class="stat-row"><span>Current Load</span><strong>' + (cpuPct != null ? cpuPct + "%" : "N/A") + '</strong></div>' +
            '<div class="stat-row"><span>Idle Capacity</span><strong>' + (cpuPct != null ? Math.max(0, (100 - cpuPct)).toFixed(2) + "%" : "N/A") + '</strong></div>' +
            '</div></div></div>' +

          '<div class="panel">' +
            '<div class="panel-header"><h2 class="panel-title">Memory Usage</h2>' +
            '<span class="pill ' + (memPct >= 90 ? "pill-crit" : memPct >= 75 ? "pill-warn" : "pill-ok") + '">' +
            (memPct != null ? memPct + "%" : "N/A") + '</span></div>' +
            '<div class="donut-wrap">' + createDonutSvg(memPct) +
            '<div class="stat-list">' +
            '<div class="stat-row"><span>Total</span><strong>' + escapeHtml(formatMB(mem["total-mb"])) + '</strong></div>' +
            '<div class="stat-row"><span>Used</span><strong>' + escapeHtml(formatMB(mem["used-mb"])) + '</strong></div>' +
            '<div class="stat-row"><span>Free</span><strong>' + escapeHtml(formatMB(mem["free-mb"])) + '</strong></div>' +
            '</div></div></div>' +

          '<div class="panel">' +
            '<div class="panel-header"><h2 class="panel-title">Storage Volumes</h2>' +
            '<span class="meta-sub">' + storage.length + ' volume(s)</span></div>' +
            storageHtml +
          '</div>' +
        '</section>' +

        '<section class="panel">' +
          '<div class="panel-header"><h2 class="panel-title">Monitored Services (' + services.length + ')</h2></div>' +
          servicesHtml +
        '</section>' +
        errorsHtml;
    }

    filePicker.addEventListener("change", async (event) => {
      const files = Array.from(event.target.files || []);
      for (const file of files) {
        try {
          const parsed = JSON.parse(await file.text());
          state.entries.push({
            label: file.name.replace(/^i-|\.json$/gi, ""),
            file: file.name,
            data: parsed,
            error: null
          });
        } catch (err) {
          alert("Could not parse " + file.name + ": " + err.message);
        }
      }
      if (files.length > 0) {
        state.activeIndex = state.entries.length - 1;
        renderTabs();
        renderActiveReport();
      }
    });

    renderTabs();
    renderActiveReport();
  </script>
</body>
</html>
"@

Set-Content -LiteralPath $OutputHtmlPath -Value $HtmlContent -Encoding UTF8 -Force

Write-Host "Dashboard generated successfully: $OutputHtmlPath" -ForegroundColor Green
#Start-Process $OutputHtmlPath