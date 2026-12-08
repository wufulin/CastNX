// Pure HTML view renderers for CastNX Windows 11 x64 Launcher (tokens.css + design spec §4).

export function esc(str) {
  return String(str ?? "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

export function formatBytes(bytes) {
  const n = Number(bytes || 0);
  if (n >= 1024 ** 3) return `${(n / 1024 ** 3).toFixed(2)} GB`;
  if (n >= 1024 ** 2) return `${(n / 1024 ** 2).toFixed(1)} MB`;
  if (n >= 1024) return `${(n / 1024).toFixed(1)} KB`;
  return `${n} B`;
}

export function coverGradient(game) {
  if (game.accent) return game.accent;
  const hash = [...(game.titleId || "CASTNX")].reduce((a, c) => (a * 31 + c.charCodeAt(0)) & 0xffffff, 7);
  const h1 = hash % 360;
  const h2 = (h1 + 42) % 360;
  return `linear-gradient(135deg, hsl(${h1} 45% 22%) 0%, hsl(${h2} 38% 12%) 100%)`;
}

export function renderTopBar(state) {
  const host = state.snapshot?.host;
  const adb = state.adb || { kind: "noDevice", pillText: "检测设备…", message: "" };
  const dotCls = adb.kind === "ready" || adb.kind === "multipleDevices"
    ? "ok"
    : adb.kind === "unauthorized" || adb.kind === "wirelessPairing"
      ? "warn"
      : adb.kind === "offline" || adb.kind === "noAdb"
        ? "err"
        : "";
  const hostLabel = host?.isSupportedWindowsX64
    ? "Windows 11 x64"
    : host?.isWindowsOnArm
      ? "不支持 WoA (D-008)"
      : `跨平台核心预览 · ${host?.os || "host"}/${host?.arch || ""}`;
  const hostWarn = !host?.isSupportedWindowsX64;

  return `
    <button class="brand-btn" data-action="go-home" title="返回 Home">
      <img class="brand-logo" src="./assets/CastNXLogo.png" alt="CastNX">
      <span class="brand-name">CastNX</span>
      <span class="host-tag ${hostWarn ? "warn" : ""}">${esc(hostLabel)}</span>
    </button>
    <div class="spacer"></div>
    <div class="search-box">
      <span>⌕</span>
      <input id="search-input" type="search" placeholder="搜索游戏名 / TitleID…" value="${esc(state.searchQuery)}" />
    </div>
    <div class="pill-wrap">
      <button class="pill" data-action="toggle-device-popover">
        <span class="dot ${dotCls}"></span>
        <span>${esc(adb.pillText || "没有设备")}</span>
      </button>
      ${state.devicePopoverOpen ? renderDevicePopover(state) : ""}
    </div>
    <button class="pill" data-action="open-storage-current" ${state.selectedGame ? "" : "disabled"}>释放空间</button>
    <button class="pill accent" data-action="add-games">＋ 添加游戏</button>
  `;
}

function renderDevicePopover(state) {
  const adb = state.adb || { kind: "noDevice", message: "用数据线连接手机，或使用无线调试" };
  const guides = state.snapshot?.usbGuides || [];
  const isReady = adb.kind === "ready" || adb.kind === "multipleDevices";
  return `
    <div class="popover">
      <h4>Android 设备状态 <span>adb</span></h4>
      <div class="popover-msg">
        <span class="dot ${isReady ? "ok" : "warn"}" style="margin-top:6px"></span>
        <span>${esc(adb.message)}</span>
      </div>
      ${state.usbGuideExpanded ? `
        <div style="margin-top:10px;display:flex;flex-direction:column;gap:8px">
          ${guides.map((g) => `
            <div style="padding:8px 10px;border-radius:10px;background:rgba(255,255,255,0.04)">
              <div style="font-weight:800;margin-bottom:4px">${esc(g.brand)}</div>
              <ol style="padding-left:16px;color:var(--castnx-color-text-secondary);line-height:1.5">
                ${g.steps.map((s) => `<li>${esc(s)}</li>`).join("")}
              </ol>
            </div>
          `).join("")}
        </div>
      ` : ""}
      <div class="popover-actions">
        <button class="btn sm" data-action="toggle-usb-guide">${state.usbGuideExpanded ? "收起调试指引" : "如何开启 USB 调试"}</button>
        <div style="display:flex;gap:6px">
          ${isReady && state.selectedGame ? `<button class="btn sm" data-action="open-save-center">存档中心</button>` : ""}
          <button class="btn sm" data-action="refresh-adb">刷新设备</button>
        </div>
      </div>
    </div>
  `;
}

export function renderHomeView(state) {
  const catalog = state.snapshot?.catalog || [];
  if (catalog.length === 0 || state.previewEmpty) {
    return renderEmptyState(state);
  }

  const filtered = state.filteredGames;
  const sel = state.selectedGame || filtered[0] || catalog[0];
  const winCount = catalog.filter((g) => (g.exportedPlatforms || []).includes("windowsX64")).length;
  const apkCount = catalog.filter((g) => (g.exportedPlatforms || []).includes("android")).length;
  const hasWin = (sel.exportedPlatforms || []).includes("windowsX64");
  const hasApk = (sel.exportedPlatforms || []).includes("android");

  return `
    <div class="tabs-row">
      <button class="tab-btn ${state.filter === "all" ? "active" : ""}" data-action="set-filter" data-filter="all">全部 <b>${catalog.length}</b></button>
      <button class="tab-btn ${state.filter === "win" ? "active" : ""}" data-action="set-filter" data-filter="win">Windows 可玩 <b>${winCount}</b></button>
      <button class="tab-btn ${state.filter === "apk" ? "active" : ""}" data-action="set-filter" data-filter="apk">已出 Android 包 <b>${apkCount}</b></button>
      <div class="pad-hint">
        <span class="kbd">←</span><span class="kbd">→</span> 切换
        <span class="kbd">Enter</span> 主操作
        <span>支持 Xbox / Switch 手柄</span>
      </div>
    </div>

    <div class="shelf" role="listbox" aria-label="游戏库">
      ${filtered.length === 0 ? `<div style="color:var(--castnx-color-text-tertiary)">未匹配到游戏，请清空搜索词或拖入新游戏</div>` : filtered.map((g) => {
        const isSel = sel && g.titleId === sel.titleId;
        const gWin = (g.exportedPlatforms || []).includes("windowsX64");
        const gApk = (g.exportedPlatforms || []).includes("android");
        return `
          <button class="tile ${isSel ? "selected" : ""}" style="background:${coverGradient(g)}" data-action="select-game" data-tid="${esc(g.titleId)}">
            ${g.switchGeneration === "switch2" ? `<span class="tile-ns2">NS2</span>` : ""}
            <span class="tile-badges">
              ${gWin ? `<span class="pbadge win">WIN</span>` : ""}
              ${gApk ? `<span class="pbadge apk">APK</span>` : ""}
            </span>
            <span class="tile-title">${esc(g.title)}</span>
          </button>
        `;
      }).join("")}
    </div>

    <div class="hero">
      <div class="hero-main">
        <div class="hero-meta">
          <span class="chip">${sel.switchGeneration === "switch2" ? "Switch 2 · 免密钥" : "Switch 1"}</span>
          <span>${esc(sel.updateVersion || sel.baseVersion || "v0")}</span>
          <span>·</span>
          <span>${sel.hasBase ? "本体" : "缺本体"}${sel.hasUpdate ? " + 更新" : ""}${sel.dlcCount > 0 ? ` + ${sel.dlcCount} 项 DLC` : ""}</span>
          <span>·</span>
          <span class="chip win">Windows：${esc(sel.windowsCompat?.label || "待 W0 实测")}</span>
          <span class="chip ${sel.androidCompat?.tier === "verifiedOnDevice" ? "ok" : ""}">Android：${esc(sel.androidCompat?.label || "未验证")}</span>
        </div>
        <h1 class="hero-title">${esc(sel.title)}</h1>
        ${(sel.warnings || []).map((w) => `<div class="banner-warn" style="margin-bottom:12px">⚠ ${esc(w.message)}</div>`).join("")}
        <div class="hero-actions">
          ${hasWin
            ? `<button class="btn primary" data-action="launch-win">▶ 开始游戏 (Windows)</button>
               <button class="btn" data-action="open-export">出包…</button>`
            : `<button class="btn primary" data-action="open-export">出包…</button>`
          }
          <button class="btn" data-action="open-save-center">存档中心</button>
          <button class="btn" data-action="open-storage-current">释放空间</button>
        </div>
      </div>
      <aside class="side-card">
        <div class="side-row"><span>TitleID</span><b class="mono">${esc(sel.titleId)}</b></div>
        <div class="side-row"><span>推荐 Windows 引擎</span><b>${esc(engineShortLabel(sel.windowsEngine))}</b></div>
        <div class="side-row"><span>已出平台</span><b class="${hasWin || hasApk ? "ok" : ""}">${hasWin && hasApk ? "Windows + Android" : hasWin ? "Windows .exe" : hasApk ? "Android APK" : "尚未出包"}</b></div>
        <div class="side-row"><span>源文件体积</span><b>${sel.totalSizeBytes ? formatBytes(sel.totalSizeBytes) : "未统计"}</b></div>
        <div class="side-row"><span>Android 包名</span><b class="mono" style="font-size:10.5px">…game.t${esc(sel.titleId.toLowerCase().slice(0, 8))}…</b></div>
      </aside>
    </div>
  `;
}

function renderEmptyState(state) {
  const keysOk = Boolean(state.snapshot?.prodKeys?.isValid);
  return `
    <div class="empty-wrap">
      <div class="empty-card">
        <h2>欢迎使用 CastNX（Windows 11 x64）</h2>
        <p class="empty-sub">一套游戏库直接在本机构建 <b>Windows 11 x64 原生 .exe</b> 与 <b>Android 独立 APK</b>，无需 Mac。所有数据严格隔离在 <span class="mono">%LOCALAPPDATA%\\CastNX</span>。</p>
        <div class="empty-grid">
          <div class="step-box">
            <div style="display:flex;justify-content:space-between;align-items:center;gap:8px">
              <h3>① 导入 prod.keys</h3>
              <span class="chip ${keysOk ? "ok" : ""}">${keysOk ? "已校验" : "Switch 1 必需 · NS2 免密钥"}</span>
            </div>
            <p>${keysOk ? esc(state.snapshot.prodKeys.summary) : "从自有 Switch 导出的 prod.keys，导入时当场校验但不上传或记录密钥内容。如只玩 Switch 2（.nup / .nx / 导出目录）可直接跳过。"}</p>
            <div>
              <button class="btn md" data-action="pick-prod-keys">${keysOk ? "重新导入 prod.keys" : "选择 prod.keys…"}</button>
            </div>
          </div>
          <div class="step-box">
            <div style="display:flex;justify-content:space-between;align-items:center">
              <h3>② 拖入第一款游戏</h3>
              <span class="chip win">非阻断入库</span>
            </div>
            <p>支持直接拖入文件夹、NSP / XCI / NSZ / XCZ、Kirikae 解密目录 / .dnsp，以及 Switch 2 .nup / .nx。按 TitleID 自动合并本体、最新更新与 DLC。</p>
            <div>
              <button class="btn md primary" data-action="add-games">＋ 添加游戏文件或目录…</button>
            </div>
          </div>
        </div>
      </div>
    </div>
  `;
}

export function renderExportView(state) {
  const game = state.selectedGame;
  if (!game) return renderHomeView(state);
  const cfg = state.exportConfig;
  const engines = state.availableEngines || [];
  const isReadyEngine = (e) => e.availability === "readyForW0W1" || e.availability === "readyForW2";
  const selectedWinEngine = engines.find((e) => e.id === cfg.windowsEngine) || engines.find(isReadyEngine);
  const isSwitch2WithoutEngine = game.switchGeneration === "switch2" && !engines.some(isReadyEngine);
  const adb = state.adb || { kind: "noDevice", message: "用数据线连接手机，或使用无线调试" };
  const isMali = adb.device?.gpuVendor === "mali";
  const isLarge = (game.totalSizeBytes || 0) >= 2 * 1024 ** 3;
  const selectedCount = (cfg.windowsSelected ? 1 : 0) + (cfg.androidSelected ? 1 : 0);
  const showCrossArchSaveWarn = cfg.windowsSelected
    && selectedWinEngine
    && !selectedWinEngine.sharesSaveWithAndroid
    && (cfg.androidSelected || (game.exportedPlatforms || []).includes("android"));

  return `
    <div class="page-scroll">
      <div class="page-header">
        <div class="mini-cover" style="background:${coverGradient(game)}"></div>
        <div style="flex:1;min-width:0">
          <h2>${esc(game.title)}</h2>
          <div class="sub">
            <span class="mono">${esc(game.titleId)}</span> ·
            ${game.switchGeneration === "switch2" ? "Switch 2（免密钥）" : "Switch 1"} ·
            ${game.hasBase ? "本体" : "缺本体"}${game.hasUpdate ? " + 更新" : ""}${game.dlcCount > 0 ? ` + ${game.dlcCount} DLC` : ""}
          </div>
        </div>
        <button class="btn sm" data-action="go-home">返回游戏库</button>
      </div>

      <div class="section-label">出包到哪些平台（四端定位透明呈现）</div>
      <div class="platform-grid">
        <button class="pcard win ${cfg.windowsSelected ? "selected" : ""}" data-action="toggle-platform" data-platform="windows" ${isSwitch2WithoutEngine ? "disabled" : ""}>
          <div class="pcard-top">
            <span>🪟 这台 Windows 11 x64</span>
            <span class="pcard-check">${cfg.windowsSelected ? "✓" : ""}</span>
          </div>
          <div class="pcard-sub">${isSwitch2WithoutEngine ? "Switch 2 通用 x64 引擎待 W2" : esc(selectedWinEngine?.shortName || "Kirikae AOT") + " · 原生 .exe (Vulkan 1.3)"}</div>
        </button>

        <button class="pcard android ${cfg.androidSelected ? "selected" : ""}" data-action="toggle-platform" data-platform="android">
          <div class="pcard-top">
            <span>🤖 Android 独立 APK</span>
            <span class="pcard-check">${cfg.androidSelected ? "✓" : ""}</span>
          </div>
          <div class="pcard-sub">免 JDK mkapk/apksign · 无需 Mac · adb 安装</div>
        </button>

        <button class="pcard" disabled>
          <div class="pcard-top"><span>💻 macOS</span><span class="chip">Mac 启动器</span></div>
          <div class="pcard-sub">由 macOS 版 CastNX 启动器提供（Apple Silicon Metal）</div>
        </button>

        <button class="pcard" disabled>
          <div class="pcard-top"><span>📱 iPhone / iPad</span><span class="chip">后续 I1</span></div>
          <div class="pcard-sub">由 macOS 版启动器提供（需 iOS 26+）</div>
        </button>
      </div>

      ${cfg.androidSelected ? `
        <div class="device-strip">
          <span style="font-weight:800">🤖 Android 目标：</span>
          <span class="dot ${adb.kind === "ready" ? "ok" : "warn"}"></span>
          <span style="flex:1;min-width:220px;font-size:12.5px;color:var(--castnx-color-text-secondary)">${esc(adb.message)}</span>
          <div class="seg">
            <button class="${!cfg.androidExportOnly ? "active" : ""}" data-action="set-android-mode" data-mode="install">安装到手机</button>
            <button class="${cfg.androidExportOnly ? "active" : ""}" data-action="set-android-mode" data-mode="export">只导出文件</button>
          </div>
        </div>
      ` : ""}

      <div class="drawer">
        <button class="drawer-toggle" data-action="toggle-drawer">
          <span style="font-weight:800">${cfg.drawerOpen ? "▾" : "▸"} 引擎与高级调优</span>
          <span style="font-size:12px;color:var(--castnx-color-text-secondary)">
            当前：${cfg.windowsSelected ? `Windows ${esc(selectedWinEngine?.shortName || "未选")}` : "未选 Windows"}${cfg.androidSelected ? " · Android 通用引擎（droidplay-core 免 JDK）" : ""}
          </span>
        </button>
        ${cfg.drawerOpen ? `
          <div class="drawer-body">
            ${cfg.windowsSelected ? `
              <div>
                <div class="section-label" style="margin-top:10px">Windows 11 x64 引擎（仅限 MIT / Apache-2.0 / 0BSD）</div>
                ${engines.map((eng) => {
                  const disabled = !isReadyEngine(eng);
                  const checked = cfg.windowsEngine === eng.id;
                  return `
                    <div class="engine-opt ${checked ? "selected" : ""} ${disabled ? "disabled" : ""}" data-action="${disabled ? "" : "select-win-engine"}" data-engine="${esc(eng.id)}">
                      <input type="radio" name="win-eng" ${checked ? "checked" : ""} ${disabled ? "disabled" : ""} style="margin-top:3px">
                      <div style="flex:1;min-width:0">
                        <div style="display:flex;align-items:center;gap:7px;flex-wrap:wrap;font-weight:800">
                          <span>${esc(eng.displayName)}</span>
                          <span class="chip">${esc(eng.spdxLicense)}</span>
                          <span class="chip ${eng.sharesSaveWithAndroid ? "ok" : "warn"}">${esc(eng.saveBadge)}</span>
                        </div>
                        <div style="font-size:11.5px;color:var(--castnx-color-text-secondary);margin-top:4px;line-height:1.45">
                          输入：${esc(eng.acceptedInputs)} · ${esc(eng.notes)}
                        </div>
                      </div>
                    </div>
                  `;
                }).join("")}
              </div>
            ` : ""}

            ${showCrossArchSaveWarn ? `
              <div class="banner-warn">
                ⚠ 跨引擎存档提示：${esc(selectedWinEngine.shortName)} 与 Android（droidplay-core / dm/host）目前使用独立存档布局，互推转换将在 Phase W3 提供。
              </div>
            ` : ""}

            ${cfg.androidSelected ? `
              <div style="display:flex;flex-direction:column;gap:8px;padding-top:6px;border-top:1px solid var(--castnx-color-border)">
                <div class="section-label">Android 选项（droidplay-core · 免 JDK mkapk）</div>
                <label style="display:flex;align-items:center;gap:8px;font-size:12.5px;color:${isMali ? "var(--castnx-color-text-tertiary)" : "var(--castnx-color-text-primary)"}">
                  <input type="checkbox" ${isMali ? "disabled" : ""} ${!isMali && cfg.bundleTurnip ? "checked" : ""} data-action="toggle-turnip">
                  <span>随包附带 Turnip 驱动</span>
                  <span style="font-size:11.5px;color:var(--castnx-color-text-tertiary)">${isMali ? "当前设备为 Mali GPU，不适用（已自动置灰）" : "仅适用于 Adreno GPU"}</span>
                </label>
                <label style="display:flex;align-items:center;gap:8px;font-size:12.5px">
                  <input type="checkbox" ${cfg.externalRomfs ? "checked" : ""} data-action="toggle-romfs">
                  <span>大游戏数据外置（.romfs 放在 APK 旁边）</span>
                  <span style="font-size:11.5px;color:var(--castnx-color-text-tertiary)">${isLarge ? "本作超过 2 GiB，已自动启用" : "小于 2 GiB 可直接内嵌 APK"}</span>
                </label>
              </div>
            ` : ""}
          </div>
        ` : ""}
      </div>
    </div>

    <div class="footer-bar">
      <div style="font-size:12px;color:var(--castnx-color-text-secondary)">
        导出目录：<span class="mono">${esc(state.snapshot?.exportsRoot || "%LOCALAPPDATA%\\CastNX\\exports")}</span>
      </div>
      <div style="display:flex;gap:10px">
        <button class="btn md" data-action="go-home">取消</button>
        <button class="btn md primary" data-action="run-preflight" ${selectedCount === 0 ? "disabled" : ""}>开始出包 · ${selectedCount} 个平台</button>
      </div>
    </div>
  `;
}

export function renderProgressView(state) {
  const s = state.session;
  const game = state.selectedGame;
  if (!s || !game) return renderHomeView(state);

  return `
    <div class="page-scroll">
      <div class="queue-strip">
        ${s.platforms.map((p) => `
          <div class="queue-pill ${s.activePlatform === p ? "active" : ""}">
            <span class="dot ${s.statusByPlatform[p] === "done" ? "ok" : s.statusByPlatform[p] === "failed" ? "err" : s.activePlatform === p ? "warn" : ""}"></span>
            <span>${p === "windowsX64" ? "🪟 Windows 11 x64" : "🤖 Android 独立 APK"} · ${statusZh(s.statusByPlatform[p])}</span>
          </div>
        `).join("")}
      </div>

      <div class="progress-hero">
        <div>
          <div class="progress-big">${Math.round(s.percent)}%</div>
          <div style="font-size:12px;color:var(--castnx-color-text-secondary)">${esc(s.elapsedText)}</div>
        </div>
        <div>
          <div style="font-weight:800;font-size:15px">${esc(s.headline)}</div>
          <div style="font-size:12px;color:var(--castnx-color-text-secondary);margin-top:4px">${esc(s.subline)}</div>
          <div class="bar-track"><div class="bar-fill" style="width:${Math.min(100, Math.max(0, s.percent))}%"></div></div>
        </div>
      </div>

      ${s.failure ? `
        <div class="banner-err">
          <div style="font-weight:800;font-size:14px;margin-bottom:4px">✕ ${esc(s.failure.headline)}</div>
          <div style="margin-bottom:10px">${esc(s.failure.detail)}</div>
          <div style="display:flex;gap:8px">
            <button class="btn sm primary" data-action="retry-build">${esc(s.failure.primaryActionTitle || "重试")}</button>
            <button class="btn sm" data-action="copy-diag">复制脱敏诊断摘要</button>
          </div>
        </div>
      ` : ""}

      <div class="milestone-list">
        ${s.milestones.map((m) => `
          <div class="milestone ${m.state}">
            <div style="display:flex;align-items:center;gap:10px">
              <span class="chip ${m.state === "done" ? "ok" : m.state === "failed" ? "err" : m.state === "running" ? "win" : ""}">${esc(m.badge)}</span>
              <span style="font-weight:700">${esc(m.title)}</span>
            </div>
            <span style="font-size:12px;color:var(--castnx-color-text-secondary)">${esc(m.detail || (m.state === "done" ? "已完成" : m.state === "running" ? "进行中…" : "等待"))}</span>
          </div>
        `).join("")}
      </div>

      ${s.finished ? `
        <div class="done-grid">
          ${s.platforms.includes("windowsX64") ? `
            <div class="done-card">
              <div style="font-weight:800;font-size:15px">✓ Windows 11 x64 原生程序已就绪</div>
              <div class="mono" style="font-size:11.5px;color:var(--castnx-color-text-secondary)">${esc(s.outputs.windowsX64 || "exports\\windows\\Game")}</div>
              <div style="display:flex;gap:8px">
                <button class="btn sm primary" data-action="launch-win">▶ 开始游戏</button>
                <button class="btn sm" data-action="reveal-path" data-path="${esc(s.outputs.windowsX64 || "")}">在资源管理器中显示</button>
              </div>
              <div class="compliance-note">产物包含自有游戏内容，仅限自用，请勿分发或分享。</div>
            </div>
          ` : ""}
          ${s.platforms.includes("android") ? `
            <div class="done-card">
              <div style="font-weight:800;font-size:15px">✓ Android 独立 APK 已封装（免 JDK）</div>
              <div class="mono" style="font-size:11.5px;color:var(--castnx-color-text-secondary)">${esc(s.outputs.android || "exports\\android")}</div>
              <div style="display:flex;gap:8px;flex-wrap:wrap">
                <button class="btn sm primary" data-action="open-save-center">管理跨端存档</button>
                <button class="btn sm" data-action="reveal-path" data-path="${esc(s.outputs.android || "")}">在资源管理器中显示</button>
              </div>
              <div class="compliance-note">首次在手机启动会编译着色器，请耐心等待。卸载游戏会删除存档（请在游戏暂停菜单 ≡ 导出备份）· 产物仅限自用，请勿分享。</div>
            </div>
          ` : ""}
        </div>
      ` : ""}

      <div>
        <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:8px">
          <button class="btn sm" data-action="toggle-logs">${s.logsOpen ? "收起日志" : "展开日志"} (${s.logs.length})</button>
          <button class="btn sm" data-action="copy-diag">复制脱敏诊断摘要</button>
        </div>
        ${s.logsOpen ? `<pre class="log-box mono">${esc(s.logs.join("\n") || "尚无输出日志")}</pre>` : ""}
      </div>
    </div>

    <div class="footer-bar">
      <div style="font-size:12px;color:var(--castnx-color-text-secondary)">数据隔离目录：<span class="mono">${esc(state.snapshot?.dataRoot || "")}</span></div>
      <div style="display:flex;gap:10px">
        ${s.finished || s.failure
          ? `<button class="btn md primary" data-action="go-home">完成并返回 Home</button>`
          : `<button class="btn md danger" data-action="cancel-build">取消出包</button>`
        }
      </div>
    </div>
  `;
}

export function renderModal(state) {
  const modal = state.modal;
  if (!modal) return "";

  if (modal.kind === "preflight") {
    const items = modal.items || [];
    const allOk = items.every((i) => i.isReady);
    return `
      <div class="modal-card wide">
        <h3>出包前环境预检</h3>
        <p class="modal-sub">只在物理上做不下去时才停下。所有检查均来自本机实时探测。</p>
        <div style="display:flex;flex-direction:column;gap:8px">
          ${items.map((it) => `
            <div class="preflight-row">
              <div style="min-width:0">
                <div style="font-weight:800;font-size:13px">${it.isReady ? "✓" : "✕"} ${esc(it.name)}</div>
                <div style="font-size:12px;color:var(--castnx-color-text-secondary);margin-top:2px">${esc(it.detail)}</div>
              </div>
              <span class="chip ${it.isReady ? "ok" : "err"}">${it.isReady ? "通过" : "需处理"}</span>
            </div>
          `).join("")}
        </div>
        <div class="modal-footer">
          <button class="btn md" data-action="close-modal">返回修改</button>
          <button class="btn md primary" data-action="confirm-preflight" ${allOk ? "" : "disabled"}>继续出包</button>
        </div>
      </div>
    `;
  }

  if (modal.kind === "keystore") {
    const backups = state.snapshot?.suggestedBackups || [];
    const done = Boolean(modal.backupDone);
    return `
      <div class="modal-card">
        <h3>为你的 Android 游戏准备专属签名</h3>
        <p class="modal-sub">
          之后每次更新游戏都靠同一个签名覆盖安装。丢失后只能卸载重装，<b>卸载会删除游戏存档</b>。
          首次出 Android 包前必须完成生成或导入并确认备份（决策 D-004）。
        </p>
        <div class="step-box">
          <h3>方式一：生成新的 castnx-user.p12 并写入备份</h3>
          <p>默认使用 OpenSSL 免 JDK 生成标准 RSA-2048 PKCS#12 密钥，并与 macOS 端格式完全兼容。</p>
          <div style="display:flex;gap:8px;flex-wrap:wrap">
            ${backups.map(([label, dir]) => `
              <button class="btn sm primary" data-action="gen-keystore" data-dir="${esc(dir)}" data-label="${esc(label)}">生成并备份到 ${esc(label)}</button>
            `).join("")}
          </div>
        </div>
        <div class="step-box">
          <h3>方式二：我已有密钥（可复用 Mac 端 castnx-user.p12）</h3>
          <label style="display:flex;align-items:center;gap:8px;font-size:12.5px">
            <input type="checkbox" ${modal.importAck ? "checked" : ""} data-action="toggle-import-ack">
            <span>我确认该密钥在安全位置留有备份</span>
          </label>
          <div>
            <button class="btn sm" data-action="import-keystore-btn" ${modal.importAck ? "" : "disabled"}>选择 .p12 / .jks 文件导入…</button>
          </div>
        </div>
        ${done ? `<div class="chip ok" style="align-self:flex-start">✓ 签名密钥备份已校验：${esc(modal.backupHint || "")}</div>` : ""}
        <div class="modal-footer">
          <button class="btn md" data-action="close-modal">取消</button>
          <button class="btn md primary" data-action="continue-after-keystore" ${done ? "" : "disabled"}>继续出包</button>
        </div>
      </div>
    `;
  }

  if (modal.kind === "storage") {
    const survey = modal.survey;
    const selected = modal.selectedParts || new Set();
    const totalSelBytes = (survey.deletableParts || [])
      .filter((p) => selected.has(p.id))
      .reduce((acc, p) => acc + p.bytes, 0);
    return `
      <div class="modal-card wide">
        <h3>释放空间 · ${esc(survey.gameTitle)}</h3>
        <p class="modal-sub">仅清理可重建的编译缓存与导出副本；游戏存档、密钥与外部源文件已由编译期 + 运行期双锁保护。</p>
        <div class="section-label">可安全清理项</div>
        <div style="display:flex;flex-direction:column;gap:8px">
          ${(survey.deletableParts || []).length === 0
            ? `<div class="space-row"><span style="color:var(--castnx-color-text-secondary)">当前没有可清理的缓存或导出副本</span></div>`
            : survey.deletableParts.map((p) => `
              <label class="space-row" style="cursor:pointer">
                <input type="checkbox" ${selected.has(p.id) ? "checked" : ""} data-action="toggle-storage-part" data-part="${esc(p.id)}">
                <div style="flex:1;min-width:0">
                  <div style="font-weight:800;font-size:13px">${esc(p.title)}</div>
                  <div style="font-size:11.5px;color:var(--castnx-color-text-secondary);margin-top:2px">${esc(p.rebuildNote)}</div>
                </div>
                <b class="mono">${formatBytes(p.bytes)}</b>
              </label>
            `).join("")}
        </div>
        <div class="section-label" style="margin-top:4px">永久锁定项（不可勾选、不可删除）</div>
        <div style="display:flex;flex-direction:column;gap:8px">
          ${(survey.protectedItems || []).map((item) => `
            <div class="space-row locked">
              <span class="lock-badge" aria-label="已锁定">🔒</span>
              <div style="flex:1;min-width:0">
                <div style="font-weight:800;font-size:13px">${esc(item.title)}</div>
                <div style="font-size:11.5px;color:var(--castnx-color-text-secondary);margin-top:2px">${esc(item.detail)}</div>
              </div>
              <b class="mono">${formatBytes(item.bytes)}</b>
            </div>
          `).join("")}
        </div>
        <div class="modal-footer">
          <button class="btn md" data-action="close-modal">关闭</button>
          <button class="btn md danger" data-action="execute-free-storage" ${selected.size === 0 ? "disabled" : ""}>清理所选项（释放 ${formatBytes(totalSelBytes)}）</button>
        </div>
      </div>
    `;
  }

  if (modal.kind === "saves") {
    const game = state.selectedGame;
    const snaps = modal.snapshots || [];
    return `
      <div class="modal-card wide">
        <h3>跨端存档中心 · ${esc(game?.title || "")}</h3>
        <p class="modal-sub">
          所有本地快照使用纯 Rust ZIP 校验并在覆盖前自动写入 <span class="mono">pre-restore-*.zip</span> 回滚备份。
          Windows（Kirikae / 特调）与 Android（droidplay-core）之间的跨架构存档自动转换归入 Phase W3。
        </p>
        <div class="section-label">已存档快照（${snaps.length}）</div>
        <div style="display:flex;flex-direction:column;gap:8px">
          ${snaps.length === 0
            ? `<div class="space-row"><span style="color:var(--castnx-color-text-secondary)">暂无备份快照。在手机游戏暂停菜单 ≡ 点「导出存档」后即可在此管理。</span></div>`
            : snaps.map((sn) => `
              <div class="space-row">
                <span class="chip ${sn.origin === "preRestore" ? "warn" : "ok"}">${sn.origin === "preRestore" ? "恢复前备份" : sn.origin === "phone" ? "手机导出" : "Windows"}</span>
                <div style="flex:1;min-width:0">
                  <div class="mono" style="font-size:12.5px;font-weight:700">${esc(sn.fileName)}</div>
                </div>
                <b class="mono">${formatBytes(sn.sizeBytes)}</b>
              </div>
            `).join("")}
        </div>
        <div class="modal-footer">
          <button class="btn md primary" data-action="close-modal">关闭</button>
        </div>
      </div>
    `;
  }

  return "";
}

function engineShortLabel(id) {
  switch (id) {
    case "kirikae": return "Kirikae 通用 AOT";
    case "totkPcRecomp": return "TotK Recomp 特调";
    case "mkwRecomp": return "MKW Recomp 特调";
    case "droidplayX64": return "droidplay x64（四端同源）";
    default: return "暂仅支持 Android";
  }
}

function statusZh(st) {
  switch (st) {
    case "running": return "进行中";
    case "done": return "已完成";
    case "failed": return "失败";
    default: return "等待中";
  }
}
