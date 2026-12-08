// CastNX Windows 11 x64 Launcher Controller — state, IPC, keyboard/gamepad, drag-drop & preview bar.

import {
  IS_LIVE_TAURI,
  PREVIEW_ADB_PRESETS,
  availableEnginesForGame,
  cancelExportSession,
  createSaveSnapshot,
  exportSaveArchive,
  freeStorageParts,
  generateAndBackupKeystore,
  getAppSnapshot,
  importDroppedPaths,
  importKeystore,
  inspectGameSaves,
  launchGameOnPhone,
  launchWindowsGame,
  listenBuildEvents,
  listenNativeDrop,
  migrateSaveBetweenEngines,
  openPathPicker,
  openSaveDialog,
  previewSaveArchive,
  probeAdbDevices,
  probeHostAndToolchains,
  pullPhoneSaves,
  pushSaveToPhone,
  recordExportCompletion,
  restoreSaveArchive,
  revealInExplorer,
  setPreviewPreset,
  startExportSession,
  surveyGameStorage,
} from "./bridge.js";
import {
  coverGradient,
  renderExportView,
  renderHomeView,
  renderModal,
  renderProgressView,
  renderTopBar,
} from "./views.js";

const state = {
  view: "home", // home | export | progress
  snapshot: null,
  adb: null,
  filter: "all",
  searchQuery: "",
  selectedTitleId: null,
  devicePopoverOpen: false,
  usbGuideExpanded: false,
  availableEngines: [],
  exportConfig: {
    windowsSelected: true,
    androidSelected: true,
    windowsEngine: null,
    androidExportOnly: false,
    externalRomfs: true,
    bundleTurnip: false,
    drawerOpen: false,
  },
  modal: null,
  session: null,
  previewEmpty: false,
  previewAdbKey: "ready",
  get filteredGames() {
    const catalog = this.snapshot?.catalog || [];
    const q = this.searchQuery.trim().toLowerCase();
    return catalog.filter((g) => {
      if (this.filter === "win" && !(g.exportedPlatforms || []).includes("windowsX64")) return false;
      if (this.filter === "apk" && !(g.exportedPlatforms || []).includes("android")) return false;
      if (!q) return true;
      return (
        (g.title || "").toLowerCase().includes(q) ||
        (g.englishTitle || "").toLowerCase().includes(q) ||
        (g.titleId || "").toLowerCase().includes(q)
      );
    });
  },
  get selectedGame() {
    const list = this.filteredGames;
    if (list.length === 0) return (this.snapshot?.catalog || [])[0] || null;
    return list.find((g) => g.titleId === this.selectedTitleId) || list[0];
  },
};

const elTopbar = document.getElementById("topbar");
const elStage = document.getElementById("stage");
const elModal = document.getElementById("modal-root");
const elBackdrop = document.getElementById("backdrop");
const elPreviewBar = document.getElementById("preview-bar");
const elDropOverlay = document.getElementById("drop-overlay");
const elToast = document.getElementById("toast");

let toastTimer = null;
function showToast(msg) {
  elToast.textContent = msg;
  elToast.classList.remove("hidden");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => elToast.classList.add("hidden"), 3200);
}

function renderPreviewBar() {
  if (IS_LIVE_TAURI) {
    elPreviewBar.classList.add("hidden");
    document.body.classList.remove("has-preview-bar");
    return;
  }
  document.body.classList.add("has-preview-bar");
  elPreviewBar.classList.remove("hidden");
  elPreviewBar.innerHTML = `
    <span class="preview-tag">W1 交互原型预览（离线示例数据，非实测值）</span>
    <span class="preview-group">
      <span>视图：</span>
      <button class="rv-btn ${!state.previewEmpty && state.view === "home" ? "on" : ""}" data-preview="home">Home</button>
      <button class="rv-btn ${state.previewEmpty ? "on" : ""}" data-preview="empty">空状态</button>
      <button class="rv-btn ${state.view === "export" ? "on" : ""}" data-preview="export">出包页</button>
      <button class="rv-btn ${state.view === "progress" ? "on" : ""}" data-preview="progress">进度页</button>
      <button class="rv-btn ${state.modal?.kind === "keystore" ? "on" : ""}" data-preview="keystore">D-004 密钥</button>
      <button class="rv-btn ${state.modal?.kind === "saves" ? "on" : ""}" data-preview="saves">存档中心</button>
      <button class="rv-btn ${state.modal?.kind === "storage" ? "on" : ""}" data-preview="storage">释放空间</button>
    </span>
    <span class="preview-group">
      <span>ADB：</span>
      <select id="preview-adb-select">
        ${Object.keys(PREVIEW_ADB_PRESETS).map((k) => `<option value="${k}" ${state.previewAdbKey === k ? "selected" : ""}>${k}</option>`).join("")}
      </select>
    </span>
  `;
}

function render() {
  renderPreviewBar();
  const sel = state.selectedGame;
  if (sel) {
    elBackdrop.style.background = coverGradient(sel);
  }
  elBackdrop.classList.toggle("blurred", state.view !== "home");

  const activeEl = document.activeElement;
  const keepSearchFocus = activeEl && activeEl.id === "search-input";
  const caretPos = keepSearchFocus ? activeEl.selectionStart : null;

  elTopbar.innerHTML = renderTopBar(state);
  if (keepSearchFocus) {
    const input = document.getElementById("search-input");
    if (input) {
      input.focus();
      if (caretPos !== null) input.setSelectionRange(caretPos, caretPos);
    }
  }

  if (state.view === "home") {
    elStage.innerHTML = renderHomeView(state);
  } else if (state.view === "export") {
    elStage.innerHTML = renderExportView(state);
  } else if (state.view === "progress") {
    elStage.innerHTML = renderProgressView(state);
  }

  if (state.modal) {
    elModal.innerHTML = renderModal(state);
    elModal.classList.remove("hidden");
  } else {
    elModal.innerHTML = "";
    elModal.classList.add("hidden");
  }
}

async function hydrate() {
  state.snapshot = await getAppSnapshot();
  state.adb = await probeAdbDevices();
  if (!state.selectedTitleId && state.snapshot.catalog?.length) {
    state.selectedTitleId = state.snapshot.catalog[0].titleId;
  }
  render();
}

async function openExportPage() {
  const game = state.selectedGame;
  if (!game) return;
  state.availableEngines = await availableEnginesForGame(game.titleId, game.switchGeneration);
  const readyWin = state.availableEngines.find(
    (e) => e.availability === "readyForW0W1" || e.availability === "readyForW2"
  );
  state.exportConfig = {
    windowsSelected: Boolean(readyWin),
    androidSelected: true,
    windowsEngine: game.windowsEngine || readyWin?.id || null,
    androidExportOnly: state.adb?.kind !== "ready" && state.adb?.kind !== "multipleDevices",
    externalRomfs: (game.totalSizeBytes || 0) >= 2 * 1024 ** 3,
    bundleTurnip: false,
    drawerOpen: false,
  };
  state.view = "export";
  state.devicePopoverOpen = false;
  render();
}

async function openPreflight() {
  const game = state.selectedGame;
  if (!game) return;
  const cfg = state.exportConfig;
  const report = await probeHostAndToolchains(cfg.windowsSelected, cfg.androidSelected, cfg.windowsEngine);
  const items = [...(report.components || [])];

  // Switch 2 is keyless; Switch 1 checks prod.keys unless decrypted/Kirikae-only
  const needsKeys = game.requiresProdKeys && !(cfg.windowsSelected && !cfg.androidSelected && game.hasKirikaeDirectInput);
  if (game.switchGeneration === "switch2") {
    items.push({ id: "keys", name: "游戏密钥（Switch 2）", isReady: true, detail: "Switch 2 游戏免 prod.keys，直接通过" });
  } else if (needsKeys) {
    const ok = Boolean(state.snapshot?.prodKeys?.isValid);
    items.push({
      id: "keys",
      name: "Switch 1 密钥 (prod.keys)",
      isReady: ok,
      detail: ok ? state.snapshot.prodKeys.summary : "请先导入自有 Switch 的 prod.keys",
    });
  }

  if (cfg.androidSelected && !cfg.androidExportOnly) {
    const ok = state.adb?.kind === "ready" || state.adb?.kind === "multipleDevices";
    items.push({
      id: "adb-auth",
      name: "Android 设备连接与授权",
      isReady: ok,
      detail: ok ? state.adb.message : "未检测到已授权设备（可切为「只导出文件」或连接手机）",
    });
  }

  state.modal = { kind: "preflight", items };
  render();
}

async function proceedAfterPreflight() {
  const cfg = state.exportConfig;
  const ksReady = Boolean(state.snapshot?.keystoreStatus?.canProceedWithAndroidExport);
  if (cfg.androidSelected && !ksReady) {
    state.modal = { kind: "keystore", importAck: false, backupDone: false, backupHint: "" };
    render();
    return;
  }
  state.modal = null;
  await launchExportSession();
}

function milestonesForPlatform(plat) {
  return plat === "windowsX64"
    ? [
        { badge: "①", title: "检查游戏文件与引擎环境", state: "running", detail: "准备中…" },
        { badge: "②", title: "提升 ARM64 代码并重编译（Cranelift / AOT）", state: "pending", detail: "" },
        { badge: "③", title: "准备 Vulkan 着色器与管线缓存", state: "pending", detail: "" },
        { badge: "④", title: "MSVC 链接并封装 Windows .exe", state: "pending", detail: "" },
      ]
    : [
        { badge: "①", title: "检查 Profile 与解包", state: "running", detail: "准备中…" },
        { badge: "②", title: "改写游戏代码", state: "pending", detail: "" },
        { badge: "③", title: "翻译着色器", state: "pending", detail: "" },
        { badge: "④", title: "链接与封装签名包（免 JDK mkapk）", state: "pending", detail: "" },
        { badge: "⑤", title: "安装与推送数据（ColorOS 确认 / 同哈希跳过）", state: "pending", detail: "" },
      ];
}

function resolveSharedSourcePath(game) {
  const list = game?.sourcePaths || [];
  if (list.length === 0) return "";
  if (list.length === 1) return list[0];
  const dirs = list.map((p) => p.replace(/[\\/][^\\/]+$/, ""));
  const firstDir = dirs[0];
  if (firstDir && dirs.every((d) => d.toLowerCase() === firstDir.toLowerCase())) {
    return firstDir;
  }
  return list[0];
}

let elapsedTimer = null;
function stopElapsedTimer() {
  if (elapsedTimer) {
    clearInterval(elapsedTimer);
    elapsedTimer = null;
  }
}

async function launchExportSession() {
  const game = state.selectedGame;
  const cfg = state.exportConfig;
  const platforms = [];
  if (cfg.windowsSelected) platforms.push("windowsX64");
  if (cfg.androidSelected) platforms.push("android");

  const statusByPlatform = {};
  for (const p of platforms) statusByPlatform[p] = "pending";
  statusByPlatform[platforms[0]] = "running";

  const milestones = milestonesForPlatform(platforms[0]);
  const startedAt = Date.now();
  stopElapsedTimer();

  state.session = {
    titleId: game.titleId,
    gameTitle: game.title,
    platforms,
    activePlatform: platforms[0],
    statusByPlatform,
    startedAt,
    percent: IS_LIVE_TAURI ? 4 : 68,
    elapsedText: IS_LIVE_TAURI ? "已用 0s" : "示例预览（无实测耗时）",
    headline: platforms[0] === "windowsX64" ? `正在构建 ${game.title}（Windows 11 x64）` : `正在封装 ${game.title}（Android 独立 APK）`,
    subline: IS_LIVE_TAURI ? "正在调用本地引擎子进程…" : "交互原型演示状态：真实编译请在 RTX 4060 Windows 11 机器执行",
    milestones,
    logs: [],
    logsOpen: false,
    failure: null,
    finished: !IS_LIVE_TAURI,
    outputs: {
      windowsX64: `exports\\windows\\${game.title}`,
      android: `exports\\android\\${game.titleId}`,
    },
  };
  if (IS_LIVE_TAURI) {
    elapsedTimer = setInterval(() => {
      if (!state.session || state.session.finished || state.session.failure) {
        stopElapsedTimer();
        return;
      }
      const secs = Math.max(0, Math.floor((Date.now() - state.session.startedAt) / 1000));
      state.session.elapsedText = secs < 60 ? `已用 ${secs}s` : `已用 ${Math.floor(secs / 60)}m ${secs % 60}s`;
      if (state.view === "progress") render();
    }, 1000);
  }
  if (!IS_LIVE_TAURI) {
    state.session.percent = 100;
    for (const p of platforms) state.session.statusByPlatform[p] = "done";
    for (const m of state.session.milestones) {
      m.state = "done";
      m.detail = "示例完成态";
    }
  }
  state.view = "progress";
  render();

  if (IS_LIVE_TAURI) {
    try {
      await startExportSession({
        titleId: game.titleId,
        displayName: game.title,
        sourcePath: resolveSharedSourcePath(game),
        switchGeneration: game.switchGeneration,
        requiresProdKeys: Boolean(game.requiresProdKeys),
        platforms,
        windowsEngine: cfg.windowsEngine,
        kirikaeProfilePath: null,
        androidExportOnly: cfg.androidExportOnly,
        androidExternalRomfs: cfg.externalRomfs,
        targetDeviceSerial: state.adb?.device?.serial || null,
        targetDeviceName: state.adb?.device?.displayName || null,
        exportRootDir: null,
        experimentalBuild: false,
      });
    } catch (err) {
      state.session.failure = {
        headline: "无法启动出包任务",
        detail: String(err),
        primaryActionTitle: "重试",
      };
      state.session.statusByPlatform[platforms[0]] = "failed";
      render();
    }
  }
}

async function openStorageModal() {
  const game = state.selectedGame;
  if (!game) return;
  const survey = await surveyGameStorage(game);
  state.modal = { kind: "storage", survey, selectedParts: new Set() };
  render();
}

async function openSaveCenterModal(preserveBanners = false) {
  const game = state.selectedGame;
  if (!game) return;
  const overview = await inspectGameSaves(game.titleId);
  const prev = preserveBanners && state.modal?.kind === "saves" ? state.modal : {};
  state.modal = {
    kind: "saves",
    overview,
    snapshots: overview.snapshots || [],
    pendingPreview: prev.pendingPreview || null,
    restoreTargetSlot: prev.restoreTargetSlot || "droidplayShared",
    bannerOk: prev.bannerOk || null,
    phoneHint: prev.phoneHint || null,
    bannerErr: prev.bannerErr || null,
  };
  render();
}

// Event delegation
document.addEventListener("click", async (ev) => {
  const previewBtn = ev.target.closest("[data-preview]");
  if (previewBtn) {
    const mode = previewBtn.dataset.preview;
    state.previewEmpty = mode === "empty";
    state.modal = null;
    if (mode === "home" || mode === "empty") state.view = "home";
    else if (mode === "export") await openExportPage();
    else if (mode === "progress") await launchExportSession();
    else if (mode === "keystore") state.modal = { kind: "keystore", importAck: false, backupDone: false };
    else if (mode === "saves") await openSaveCenterModal();
    else if (mode === "storage") await openStorageModal();
    render();
    return;
  }

  const target = ev.target.closest("[data-action]");
  if (!target) {
    if (state.devicePopoverOpen && !ev.target.closest(".pill-wrap")) {
      state.devicePopoverOpen = false;
      render();
    }
    return;
  }
  const action = target.dataset.action;

  try {
    switch (action) {
      case "go-home":
        state.view = "home";
        state.modal = null;
        render();
        break;
      case "set-filter":
        state.filter = target.dataset.filter;
        render();
        break;
      case "select-game":
        state.selectedTitleId = target.dataset.tid;
        render();
        break;
      case "toggle-device-popover":
        state.devicePopoverOpen = !state.devicePopoverOpen;
        render();
        break;
      case "toggle-usb-guide":
        state.usbGuideExpanded = !state.usbGuideExpanded;
        render();
        break;
      case "refresh-adb":
        state.adb = await probeAdbDevices();
        showToast("已刷新 Android 设备状态");
        render();
        break;
      case "add-games": {
        const picked = await openPathPicker(true);
        if (picked) {
          const list = Array.isArray(picked) ? picked : [picked];
          const res = await importDroppedPaths(list);
          state.snapshot.catalog = res.catalog;
          showToast(`已导入 ${res.importedCount} 款游戏`);
          render();
        } else if (!IS_LIVE_TAURI) {
          state.previewEmpty = false;
          showToast("原型模式已加载示例游戏库");
          render();
        }
        break;
      }
      case "pick-prod-keys": {
        const picked = await openPathPicker(false);
        if (picked) {
          const list = Array.isArray(picked) ? picked : [picked];
          const res = await importDroppedPaths(list);
          if (res.prodKeysResult) state.snapshot.prodKeys = res.prodKeysResult;
          showToast("prod.keys 已校验并安全保存");
          render();
        } else if (!IS_LIVE_TAURI) {
          setPreviewPreset({ prodKeysValid: true });
          await hydrate();
          showToast("示例模式：prod.keys 已就绪");
        }
        break;
      }
      case "open-export":
        await openExportPage();
        break;
      case "toggle-platform":
        if (target.dataset.platform === "windows") state.exportConfig.windowsSelected = !state.exportConfig.windowsSelected;
        if (target.dataset.platform === "android") state.exportConfig.androidSelected = !state.exportConfig.androidSelected;
        render();
        break;
      case "set-android-mode":
        state.exportConfig.androidExportOnly = target.dataset.mode === "export";
        render();
        break;
      case "toggle-drawer":
        state.exportConfig.drawerOpen = !state.exportConfig.drawerOpen;
        render();
        break;
      case "select-win-engine":
        state.exportConfig.windowsEngine = target.dataset.engine;
        render();
        break;
      case "toggle-romfs":
        state.exportConfig.externalRomfs = !state.exportConfig.externalRomfs;
        render();
        break;
      case "toggle-turnip":
        state.exportConfig.bundleTurnip = !state.exportConfig.bundleTurnip;
        render();
        break;
      case "run-preflight":
        await openPreflight();
        break;
      case "confirm-preflight":
        await proceedAfterPreflight();
        break;
      case "close-modal":
        state.modal = null;
        render();
        break;
      case "gen-keystore": {
        const st = await generateAndBackupKeystore(target.dataset.dir, target.dataset.label);
        state.snapshot.keystoreStatus = st;
        state.modal.backupDone = st.canProceedWithAndroidExport;
        state.modal.backupHint = st.backupLocationHint;
        showToast("专属签名密钥已生成并完成 SHA-256 备份核验");
        render();
        break;
      }
      case "toggle-import-ack":
        state.modal.importAck = !state.modal.importAck;
        render();
        break;
      case "import-keystore-btn": {
        const picked = await openPathPicker(false);
        const path = Array.isArray(picked) ? picked[0] : picked || "castnx-user.p12";
        const st = await importKeystore(path, Boolean(state.modal.importAck));
        state.snapshot.keystoreStatus = st;
        state.modal.backupDone = st.canProceedWithAndroidExport;
        state.modal.backupHint = st.backupLocationHint;
        showToast("签名密钥已导入并确认外部备份");
        render();
        break;
      }
      case "continue-after-keystore":
        state.modal = null;
        await launchExportSession();
        break;
      case "cancel-build":
        await cancelExportSession();
        showToast("已取消当前出包任务");
        state.view = "home";
        render();
        break;
      case "retry-build":
        await launchExportSession();
        break;
      case "toggle-logs":
        state.session.logsOpen = !state.session.logsOpen;
        render();
        break;
      case "copy-diag":
        await navigator.clipboard?.writeText((state.session?.logs || ["CastNX diagnostic summary"]).join("\n")).catch(() => {});
        showToast("已复制脱敏诊断摘要");
        break;
      case "open-storage-current":
        await openStorageModal();
        break;
      case "toggle-storage-part": {
        const part = target.dataset.part;
        if (state.modal.selectedParts.has(part)) state.modal.selectedParts.delete(part);
        else state.modal.selectedParts.add(part);
        render();
        break;
      }
      case "execute-free-storage": {
        const ids = [...state.modal.selectedParts];
        const res = await freeStorageParts(state.selectedGame, ids);
        showToast(`已安全释放空间（保留所有存档与密钥）`);
        state.modal = null;
        render();
        break;
      }
      case "open-save-center":
        state.devicePopoverOpen = false;
        await openSaveCenterModal();
        break;
      case "save-refresh":
        await openSaveCenterModal(false);
        showToast("已刷新本地与手机存档状态");
        break;
      case "save-snapshot": {
        const game = state.selectedGame;
        const snap = await createSaveSnapshot(game.titleId, game.title, target.dataset.slot);
        state.modal.bannerOk = `已创建本地快照：${snap.fileName}`;
        state.modal.bannerErr = null;
        await openSaveCenterModal(true);
        break;
      }
      case "save-export-slot": {
        const game = state.selectedGame;
        const slot = target.dataset.slot;
        const dest = await openSaveDialog(`${game.titleId}-${slot === "kirikae" ? "kirikae" : "win"}-save.zip`);
        if (dest) {
          const n = await exportSaveArchive(game.titleId, game.title, slot, dest);
          state.modal.bannerOk = `已导出 ${n} 个存档文件至 ${dest}`;
          state.modal.bannerErr = null;
          render();
        } else if (!IS_LIVE_TAURI) {
          state.modal.bannerOk = "示例模式：已导出跨端通用存档 .zip";
          render();
        }
        break;
      }
      case "save-migrate": {
        const game = state.selectedGame;
        const rep = await migrateSaveBetweenEngines(game.titleId, game.title, target.dataset.from, target.dataset.to);
        state.modal.bannerOk = rep.message;
        state.modal.bannerErr = null;
        await openSaveCenterModal(true);
        break;
      }
      case "save-pick-import": {
        const game = state.selectedGame;
        const picked = await openPathPicker(false);
        const p = Array.isArray(picked) ? picked[0] : picked || (!IS_LIVE_TAURI ? `${game.titleId}-mac-save.zip` : null);
        if (p) {
          state.modal.pendingPreview = await previewSaveArchive(p, game.titleId);
          state.modal.bannerErr = null;
          render();
        }
        break;
      }
      case "save-preview-path": {
        const game = state.selectedGame;
        state.modal.pendingPreview = await previewSaveArchive(target.dataset.path, game.titleId);
        state.modal.bannerErr = null;
        render();
        break;
      }
      case "save-clear-preview":
        state.modal.pendingPreview = null;
        render();
        break;
      case "save-set-target":
        state.modal.restoreTargetSlot = target.dataset.slot;
        render();
        break;
      case "save-confirm-restore": {
        const game = state.selectedGame;
        const prev = state.modal.pendingPreview;
        if (!prev) break;
        const rep = await restoreSaveArchive(game.titleId, game.title, prev.archivePath, state.modal.restoreTargetSlot);
        state.modal.pendingPreview = null;
        state.modal.bannerOk = rep.message;
        state.modal.bannerErr = null;
        await openSaveCenterModal(true);
        break;
      }
      case "save-pull-phone": {
        const game = state.selectedGame;
        const serial = state.modal.overview?.phoneSerial;
        if (!serial) break;
        const rep = await pullPhoneSaves(game.titleId, serial);
        state.modal.bannerOk = rep.message;
        state.modal.bannerErr = null;
        if (rep.latestArchivePath) {
          state.modal.pendingPreview = await previewSaveArchive(rep.latestArchivePath, game.titleId);
        }
        await openSaveCenterModal(true);
        break;
      }
      case "save-push-phone": {
        const game = state.selectedGame;
        const serial = state.modal.overview?.phoneSerial;
        if (!serial) break;
        const rep = await pushSaveToPhone(game.titleId, game.title, serial, target.dataset.slot, null);
        state.modal.bannerOk = rep.message;
        state.modal.phoneHint = rep.phoneStepsHint;
        state.modal.bannerErr = null;
        await openSaveCenterModal(true);
        break;
      }
      case "save-push-archive": {
        const game = state.selectedGame;
        const serial = state.modal.overview?.phoneSerial;
        if (!serial) break;
        const rep = await pushSaveToPhone(game.titleId, game.title, serial, null, target.dataset.path);
        state.modal.bannerOk = rep.message;
        state.modal.phoneHint = rep.phoneStepsHint;
        state.modal.bannerErr = null;
        await openSaveCenterModal(true);
        break;
      }
      case "save-launch-phone": {
        const game = state.selectedGame;
        const serial = state.modal.overview?.phoneSerial;
        if (serial) {
          const ok = await launchGameOnPhone(game.titleId, serial);
          showToast(ok ? `已在手机启动 ${game.title}` : "无法启动手机游戏，请检查锁屏状态");
        }
        break;
      }
      case "launch-win":
        if (state.selectedGame?.windowsExePath) {
          await launchWindowsGame(state.selectedGame.windowsExePath, state.selectedGame.titleId);
          showToast(`正在启动 ${state.selectedGame.title}`);
        } else {
          showToast("尚未构建 Windows .exe，请先点击「出包…」");
        }
        break;
      case "reveal-path":
        if (target.dataset.path) await revealInExplorer(target.dataset.path);
        break;
    }
  } catch (err) {
    showToast(`操作失败：${err?.message || err}`);
  }
});

document.addEventListener("input", (ev) => {
  if (ev.target?.id === "search-input") {
    state.searchQuery = ev.target.value;
    render();
  }
});

document.addEventListener("change", async (ev) => {
  if (ev.target?.id === "preview-adb-select") {
    state.previewAdbKey = ev.target.value;
    setPreviewPreset({ adbPreset: state.previewAdbKey });
    state.adb = await probeAdbDevices();
    render();
  }
});

// Keyboard navigation (←/→ switch tiles, Enter primary action, Escape back)
document.addEventListener("keydown", (ev) => {
  if (document.activeElement?.tagName === "INPUT") return;
  if (ev.key === "Escape") {
    if (state.modal) { state.modal = null; render(); return; }
    if (state.view === "export") { state.view = "home"; render(); return; }
  }
  if (state.view === "home" && !state.modal) {
    const list = state.filteredGames;
    if (list.length === 0) return;
    const idx = Math.max(0, list.findIndex((g) => g.titleId === state.selectedGame?.titleId));
    if (ev.key === "ArrowRight") {
      state.selectedTitleId = list[(idx + 1) % list.length].titleId;
      render();
    } else if (ev.key === "ArrowLeft") {
      state.selectedTitleId = list[(idx - 1 + list.length) % list.length].titleId;
      render();
    } else if (ev.key === "Enter") {
      openExportPage();
    }
  }
});

// HTML5 Gamepad API polling (XInput / Xbox / DualSense / Switch Pro)
let lastPadAt = 0;
function pollGamepad() {
  const pads = navigator.getGamepads ? navigator.getGamepads() : [];
  const now = performance.now();
  if (now - lastPadAt > 200 && state.view === "home" && !state.modal) {
    for (const pad of pads) {
      if (!pad) continue;
      const list = state.filteredGames;
      if (list.length === 0) continue;
      const idx = Math.max(0, list.findIndex((g) => g.titleId === state.selectedGame?.titleId));
      const left = pad.axes[0] < -0.55 || pad.buttons[14]?.pressed;
      const right = pad.axes[0] > 0.55 || pad.buttons[15]?.pressed;
      const confirm = pad.buttons[0]?.pressed;
      if (right) { state.selectedTitleId = list[(idx + 1) % list.length].titleId; lastPadAt = now; render(); break; }
      if (left) { state.selectedTitleId = list[(idx - 1 + list.length) % list.length].titleId; lastPadAt = now; render(); break; }
      if (confirm) { lastPadAt = now + 200; openExportPage(); break; }
    }
  }
  requestAnimationFrame(pollGamepad);
}

// Live Tauri build event stream & native OS drag-and-drop
listenBuildEvents(async (ev) => {
  if (!state.session) return;
  if (ev.event === "started") {
    state.session.activePlatform = ev.platform;
    state.session.statusByPlatform[ev.platform] = "running";
    state.session.milestones = milestonesForPlatform(ev.platform);
    state.session.headline =
      ev.platform === "windowsX64"
        ? `正在构建 ${state.session.gameTitle}（Windows 11 x64）`
        : `正在封装 ${state.session.gameTitle}（Android 独立 APK）`;
    if (ev.summary) state.session.subline = ev.summary;
  } else if (ev.event === "progress" && ev.update) {
    if (ev.update.displayLogLine) {
      state.session.logs.push(ev.update.displayLogLine);
      state.session.subline = ev.update.displayLogLine;
    }
    if (typeof ev.update.fraction === "number") {
      const donePlatforms = state.session.platforms.filter((p) => state.session.statusByPlatform[p] === "done").length;
      const share = 100 / Math.max(1, state.session.platforms.length);
      const overall = Math.round(donePlatforms * share + ev.update.fraction * share);
      state.session.percent = Math.max(state.session.percent, Math.min(99, overall));
    }
  } else if (ev.event === "completed") {
    state.session.statusByPlatform[ev.platform] = "done";
    state.session.outputs[ev.platform] = ev.outputDir;
    for (const m of state.session.milestones) m.state = "done";
    try {
      const updated = await recordExportCompletion(state.session.titleId, ev.platform, ev.outputDir);
      if (updated && state.snapshot) state.snapshot.catalog = updated;
    } catch {}
    const allDone = state.session.platforms.every((p) => state.session.statusByPlatform[p] === "done");
    if (allDone) {
      stopElapsedTimer();
      state.session.finished = true;
      state.session.percent = 100;
      state.session.headline = `${state.session.gameTitle} 全部平台出包完成`;
    }
  } else if (ev.event === "failed") {
    stopElapsedTimer();
    state.session.statusByPlatform[ev.platform] = "failed";
    state.session.failure = ev.failure;
  } else if (ev.event === "cancelled") {
    stopElapsedTimer();
  }
  render();
});

listenNativeDrop(async (paths) => {
  elDropOverlay.classList.add("hidden");
  try {
    const res = await importDroppedPaths(paths);
    state.snapshot.catalog = res.catalog;
    if (res.prodKeysResult) state.snapshot.prodKeys = res.prodKeysResult;
    showToast(`已导入 ${res.importedCount} 款游戏`);
    render();
  } catch (err) {
    showToast(`导入失败：${err}`);
  }
});

window.addEventListener("dragover", (e) => { e.preventDefault(); elDropOverlay.classList.remove("hidden"); });
window.addEventListener("dragleave", (e) => { if (e.relatedTarget === null) elDropOverlay.classList.add("hidden"); });
window.addEventListener("drop", (e) => { e.preventDefault(); elDropOverlay.classList.add("hidden"); });

hydrate().then(() => requestAnimationFrame(pollGamepad));
