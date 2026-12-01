const state = {
    entries: [],       // [{ label, file, data, error }]
    activeIndex: 0,
    localFilesMap: {}  // filename -> parsed JSON (used when loaded via file picker)
};

const tabsBar = document.getElementById("tabsBar");
const dashboardContent = document.getElementById("dashboardContent");
const dashboardTitle = document.getElementById("dashboardTitle");
const reloadBtn = document.getElementById("reloadBtn");
const filePicker = document.getElementById("filePicker");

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
        return `${num.toLocaleString()} MB (${(num / 1024).toFixed(2)} GB)`;
    }
    return `${num.toLocaleString()} MB`;
}

function escapeHtml(value) {
    if (value == null) return "";
    return String(value)
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;");
}

function normalizeReportList(rdJson) {
    const rawList = Array.isArray(rdJson) ? rdJson : (rdJson.reports || rdJson.files || []);
    return rawList.map((item) => {
        if (typeof item === "string") {
            return { label: item.replace(/^i-|\.json$/gi, ""), file: item };
        }
        return {
            label: item.label || item.name || item.file.replace(/^i-|\.json$/gi, ""),
            file: item.file
        };
    });
}

async function fetchJsonResource(filename) {
    if (state.localFilesMap[filename]) {
        return state.localFilesMap[filename];
    }
    const response = await fetch(`${filename}?t=${Date.now()}`, { cache: "no-store" });
    if (!response.ok) {
        throw new Error(`HTTP ${response.status} loading ${filename}`);
    }
    return await response.json();
}

async function loadAllReports() {
    try {
        const rdData = await fetchJsonResource("rd.json");
        if (rdData && rdData.title) {
            dashboardTitle.textContent = rdData.title;
        }

        const definitions = normalizeReportList(rdData);
        if (definitions.length === 0) {
            tabsBar.innerHTML = "";
            dashboardContent.innerHTML = `<div class="empty-state"><code>rd.json</code> contains no report entries.</div>`;
            return;
        }

        state.entries = await Promise.all(
            definitions.map(async (def) => {
                try {
                    const data = await fetchJsonResource(def.file);
                    return { ...def, data, error: null };
                } catch (err) {
                    return { ...def, data: null, error: err.message };
                }
            })
        );

        if (state.activeIndex >= state.entries.length) {
            state.activeIndex = 0;
        }

        renderTabs();
        renderActiveReport();
    } catch (err) {
        tabsBar.innerHTML = "";
        dashboardContent.innerHTML = `
      <div class="empty-state">
        <p><strong>Could not load <code>rd.json</code></strong></p>
        <p style="margin-top:0.5rem;">${escapeHtml(err.message)}</p>
        <p style="margin-top:0.75rem;font-size:0.85rem;">
          Tip: If opening <code>index.html</code> directly from disk (<code>file://</code>), click
          <strong>Load Local JSONs</strong> above and select <code>rd.json</code> together with your <code>i-*.json</code> files,
          or serve this folder with a local web server (e.g., <code>python -m http.server</code>).
        </p>
      </div>
    `;
    }
}

function renderTabs() {
    tabsBar.innerHTML = state.entries
        .map((entry, idx) => {
            const isActive = idx === state.activeIndex;
            const hasErrors =
                Boolean(entry.error) ||
                (entry.data && Array.isArray(entry.data["collection-errors"]) && entry.data["collection-errors"].length > 0);
            const tabTitle = (entry.data && entry.data["server-name"]) || entry.label;

            return `
        <button class="tab-btn ${isActive ? "active" : ""}" data-index="${idx}">
          <span class="tab-badge ${hasErrors ? "has-errors" : ""}"></span>
          <span>${escapeHtml(tabTitle)}</span>
        </button>
      `;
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
    const label = percent == null ? "N/A" : `${safePct}%`;

    return `
    <svg class="donut-svg" viewBox="0 0 120 120">
      <circle class="donut-bg" cx="60" cy="60" r="${radius}"></circle>
      <circle
        class="donut-fg"
        cx="60"
        cy="60"
        r="${radius}"
        stroke="${color}"
        stroke-dasharray="${circumference}"
        stroke-dashoffset="${offset}"
      ></circle>
      <text class="donut-text" x="60" y="60">${escapeHtml(label)}</text>
    </svg>
  `;
}

function renderActiveReport() {
    const entry = state.entries[state.activeIndex];
    if (!entry) return;

    if (entry.error || !entry.data) {
        dashboardContent.innerHTML = `
      <div class="empty-state">
        <p><strong>Failed to load <code>${escapeHtml(entry.file)}</code></strong></p>
        <p style="margin-top:0.5rem;">${escapeHtml(entry.error || "Unknown error")}</p>
      </div>
    `;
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
        ? storage
            .map((disk, idx) => {
                const pct = disk["used-percent"] ?? 0;
                const color = getStatusColor(pct);
                const driveLabel = disk.drive ? `${disk.drive} ${disk["volume-name"] || ""}`.trim() : `Volume #${idx + 1}`;
                return `
            <div class="storage-item">
              <div class="storage-head">
                <strong>${escapeHtml(driveLabel)}</strong>
                <span>${pct}% used • Free: ${escapeHtml(formatMB(disk["free-mb"]))} / Total: ${escapeHtml(formatMB(disk["total-mb"]))}</span>
              </div>
              <div class="bar-track">
                <div class="bar-fill" style="width:${Math.min(100, Math.max(0, pct))}%; background:${color};"></div>
              </div>
            </div>
          `;
            })
            .join("")
        : `<p class="meta-sub">No storage volumes reported.</p>`;

    const servicesHtml = services.length
        ? `
      <div class="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Service Name</th>
              <th>Display Name</th>
              <th>Status</th>
              <th>Start Mode</th>
              <th>PID</th>
              <th>CPU %</th>
              <th>Memory</th>
            </tr>
          </thead>
          <tbody>
            ${services
            .map((svc) => {
                const running = svc.active || String(svc.status).toLowerCase() === "running";
                return `
                  <tr>
                    <td><strong>${escapeHtml(svc.name)}</strong></td>
                    <td>${escapeHtml(svc["display-name"])}</td>
                    <td><span class="pill ${running ? "pill-ok" : "pill-crit"}">${escapeHtml(svc.status || "Unknown")}</span></td>
                    <td>${escapeHtml(svc["start-mode"] || "-")}</td>
                    <td>${svc["process-id"] ?? "-"}</td>
                    <td>${svc["cpu-percent"] != null ? `${svc["cpu-percent"]}%` : "-"}</td>
                    <td>${svc["memory-mb"] != null ? `${svc["memory-mb"]} MB` : "-"}</td>
                  </tr>
                `;
            })
            .join("")}
          </tbody>
        </table>
      </div>
    `
        : `<p class="meta-sub">No matching services found.</p>`;

    const errorsHtml = errors.length
        ? `
      <section class="panel" style="margin-top:1.5rem;">
        <div class="panel-header">
          <h2 class="panel-title">Collection Errors (${errors.length})</h2>
        </div>
        <ul class="error-list">
          ${errors
            .map(
                (err) => `
                <li class="error-item">
                  <span class="error-section">[${escapeHtml(err.section)}]</span>
                  <span>${escapeHtml(err.message)}</span>
                </li>
              `
            )
            .join("")}
        </ul>
      </section>
    `
        : "";

    dashboardContent.innerHTML = `
    <section class="meta-banner">
      <div class="meta-card">
        <div class="meta-label">Server Name</div>
        <div class="meta-value">${escapeHtml(d["server-name"] || entry.label)}</div>
        <div class="meta-sub">Source: ${escapeHtml(entry.file)}</div>
      </div>
      <div class="meta-card">
        <div class="meta-label">Operating System</div>
        <div class="meta-value">${escapeHtml(os.caption || "Unknown OS")}</div>
        <div class="meta-sub">Build ${escapeHtml(os["build-number"] || "-")} • ${escapeHtml(os.architecture || "-")}</div>
      </div>
      <div class="meta-card">
        <div class="meta-label">Uptime</div>
        <div class="meta-value">${os["uptime-hours"] != null ? `${os["uptime-hours"]} hrs` : "N/A"}</div>
        <div class="meta-sub">Last Boot: ${escapeHtml(os["last-boot-time"] || "-")}</div>
      </div>
      <div class="meta-card">
        <div class="meta-label">Report Timestamp</div>
        <div class="meta-value">${escapeHtml(d.date || "-")} ${escapeHtml(d.time || "")}</div>
        <div class="meta-sub">${escapeHtml(d.connection || "")}</div>
      </div>
    </section>

    <section class="charts-grid">
      <div class="panel">
        <div class="panel-header">
          <h2 class="panel-title">CPU Utilization</h2>
          <span class="pill ${cpuPct >= 90 ? "pill-crit" : cpuPct >= 75 ? "pill-warn" : "pill-ok"}">
            ${cpuPct != null ? `${cpuPct}%` : "N/A"}
          </span>
        </div>
        <div class="donut-wrap">
          ${createDonutSvg(cpuPct)}
          <div class="stat-list">
            <div class="stat-row"><span>Current Load</span><strong>${cpuPct != null ? `${cpuPct}%` : "N/A"}</strong></div>
            <div class="stat-row"><span>Idle Capacity</span><strong>${cpuPct != null ? `${Math.max(0, (100 - cpuPct)).toFixed(2)}%` : "N/A"}</strong></div>
          </div>
        </div>
      </div>

      <div class="panel">
        <div class="panel-header">
          <h2 class="panel-title">Memory Usage</h2>
          <span class="pill ${memPct >= 90 ? "pill-crit" : memPct >= 75 ? "pill-warn" : "pill-ok"}">
            ${memPct != null ? `${memPct}%` : "N/A"}
          </span>
        </div>
        <div class="donut-wrap">
          ${createDonutSvg(memPct)}
          <div class="stat-list">
            <div class="stat-row"><span>Total</span><strong>${escapeHtml(formatMB(mem["total-mb"]))}</strong></div>
            <div class="stat-row"><span>Used</span><strong>${escapeHtml(formatMB(mem["used-mb"]))}</strong></div>
            <div class="stat-row"><span>Free</span><strong>${escapeHtml(formatMB(mem["free-mb"]))}</strong></div>
          </div>
        </div>
      </div>

      <div class="panel">
        <div class="panel-header">
          <h2 class="panel-title">Storage Volumes</h2>
          <span class="meta-sub">${storage.length} drive(s)</span>
        </div>
        ${storageHtml}
      </div>
    </section>

    <section class="panel">
      <div class="panel-header">
        <h2 class="panel-title">Monitored Services (${services.length})</h2>
      </div>
      ${servicesHtml}
    </section>

    ${errorsHtml}
  `;
}

reloadBtn.addEventListener("click", () => {
    loadAllReports();
});

filePicker.addEventListener("change", async (event) => {
    const files = Array.from(event.target.files || []);
    if (!files.length) return;

    for (const file of files) {
        try {
            const text = await file.text();
            state.localFilesMap[file.name] = JSON.parse(text);
        } catch (err) {
            console.error(`Failed to parse ${file.name}:`, err);
        }
    }

    await loadAllReports();
});

loadAllReports();