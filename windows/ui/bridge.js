// Dual-mode bridge: uses live Tauri 2 IPC (castnx-core) inside the desktop shell,
// and falls back to offline interactive preview mode when opened directly in a browser.

const hasTauri = typeof window !== "undefined" && Boolean(window.__TAURI__?.core?.invoke);
const urlParams = typeof window !== "undefined" ? new URLSearchParams(window.location.search) : new URLSearchParams();
const forcePreview = urlParams.get("demo") === "1" || urlParams.get("preview") === "1";

export const IS_LIVE_TAURI = hasTauri && !forcePreview;

async function tauriInvoke(cmd, args = {}) {
  return window.__TAURI__.core.invoke(cmd, args);
}

// Offline prototype sample library (clearly marked as preview fixtures; never mixes with live data)
const PREVIEW_CATALOG = [
  {
    titleId: "0100F2C0115B6000",
    title: "塞尔达传说：王国之泪",
    englishTitle: "The Legend of Zelda: Tears of the Kingdom",
    switchGeneration: "switch1",
    baseVersion: "v1.0.0",
    updateVersion: "v1.2.1",
    sourcePaths: ["D:\\SwitchDumps\\TotK\\base.nsp", "D:\\SwitchDumps\\TotK\\upd_121.nsp"],
    requiresProdKeys: true,
    hasBase: true,
    hasUpdate: true,
    dlcCount: 0,
    totalSizeBytes: 17_600_000_000,
    containsCompressedContainer: false,
    hasKirikaeDirectInput: false,
    warnings: [],
    exportedPlatforms: ["windowsX64", "android"],
    windowsExePath: "C:\\Users\\Demo\\AppData\\Local\\CastNX\\exports\\windows\\TotK\\totk.exe",
    windowsEngine: "totkPcRecomp",
    androidApkPath: "C:\\Users\\Demo\\AppData\\Local\\CastNX\\exports\\android\\0100F2C0115B6000\\TotK.apk",
    androidRomfsPath: "C:\\Users\\Demo\\AppData\\Local\\CastNX\\exports\\android\\0100F2C0115B6000\\TotK.romfs",
    androidCompat: { tier: "playable", label: "droidplay 可玩", detail: "示例状态" },
    windowsCompat: { tier: "unverified", label: "待 RTX 4060 W0 实测", detail: "支持 TotK Recomp 单作特调" },
    accent: "linear-gradient(135deg, #1b4332 0%, #0d1f2d 55%, #2b3a4a 100%)",
  },
  {
    titleId: "0100A3501946E000",
    title: "歧路旅人 II",
    englishTitle: "OCTOPATH TRAVELER II",
    switchGeneration: "switch1",
    baseVersion: "v1.0.0",
    updateVersion: "v1.1.1",
    sourcePaths: ["D:\\SwitchDumps\\OT2\\exefs_dump"],
    requiresProdKeys: false,
    hasBase: true,
    hasUpdate: true,
    dlcCount: 0,
    totalSizeBytes: 6_300_000_000,
    containsCompressedContainer: false,
    hasKirikaeDirectInput: true,
    warnings: [],
    exportedPlatforms: ["android"],
    windowsExePath: null,
    windowsEngine: "kirikae",
    androidApkPath: "C:\\Users\\Demo\\AppData\\Local\\CastNX\\exports\\android\\0100A3501946E000\\OT2.apk",
    androidRomfsPath: "C:\\Users\\Demo\\AppData\\Local\\CastNX\\exports\\android\\0100A3501946E000\\OT2.romfs",
    androidCompat: { tier: "verifiedOnDevice", label: "已在 Find X10 进局", detail: "Phase S 实测 · 26–29 fps" },
    windowsCompat: { tier: "unverified", label: "待 RTX 4060 W0 实测", detail: "Kirikae 通用 AOT 候选" },
    accent: "linear-gradient(135deg, #3c2a1e 0%, #16202e 58%, #473222 100%)",
  },
  {
    titleId: "0400C3F00006E000",
    title: "马力欧卡丁车：世界",
    englishTitle: "Mario Kart World",
    switchGeneration: "switch2",
    baseVersion: "v1.8.0",
    updateVersion: null,
    sourcePaths: ["D:\\Switch2Dumps\\MKW_180.nup"],
    requiresProdKeys: false,
    hasBase: true,
    hasUpdate: false,
    dlcCount: 0,
    totalSizeBytes: 23_500_000_000,
    containsCompressedContainer: false,
    hasKirikaeDirectInput: false,
    warnings: [],
    exportedPlatforms: [],
    windowsExePath: null,
    windowsEngine: "mkwRecomp",
    androidApkPath: null,
    androidRomfsPath: null,
    androidCompat: { tier: "unverified", label: "未验证", detail: null },
    windowsCompat: { tier: "unverified", label: "待 RTX 4060 W0 实测", detail: "支持 MKW Recomp 单作特调（免密钥）" },
    accent: "linear-gradient(135deg, #6b1d2f 0%, #1b2a4a 55%, #12344d 100%)",
  },
  {
    titleId: "0100ABF008968000",
    title: "宝可梦 剑",
    englishTitle: "Pokemon Sword",
    switchGeneration: "switch1",
    baseVersion: "v1.0.0",
    updateVersion: "v1.3.2",
    sourcePaths: ["D:\\SwitchDumps\\Sword\\base.xci"],
    requiresProdKeys: true,
    hasBase: true,
    hasUpdate: true,
    dlcCount: 2,
    totalSizeBytes: 13_400_000_000,
    containsCompressedContainer: false,
    hasKirikaeDirectInput: false,
    warnings: [],
    exportedPlatforms: ["android"],
    windowsExePath: null,
    windowsEngine: "kirikae",
    androidApkPath: "C:\\Users\\Demo\\AppData\\Local\\CastNX\\exports\\android\\0100ABF008968000\\Sword.apk",
    androidRomfsPath: "C:\\Users\\Demo\\AppData\\Local\\CastNX\\exports\\android\\0100ABF008968000\\Sword.romfs",
    androidCompat: { tier: "verifiedOnDevice", label: "已在 Find X10 进局", detail: "Phase S 实测 · 稳跑 30 fps" },
    windowsCompat: { tier: "unverified", label: "待 RTX 4060 W0 实测", detail: null },
    accent: "linear-gradient(135deg, #17375e 0%, #261b47 60%, #102a43 100%)",
  },
];

const PREVIEW_ENGINES = {
  totkPcRecomp: {
    id: "totkPcRecomp",
    displayName: "TotK Recomp 单作特调（王国之泪）",
    shortName: "TotK 特调",
    repositorySlug: "valentderah/totk-pc-recomp",
    spdxLicense: "MIT",
    isTuned: true,
    availability: "readyForW0W1",
    acceptedInputs: "本体 + 1.1.0 / 1.2.1 / 1.4.3 更新（NSP/XCI/NSZ/XCZ）+ prod.keys",
    saveBadge: "独立存档 · 存档中心支持双向迁移",
    sharesSaveWithAndroid: false,
    peakDiskGib: 36,
    notes: "支持 60–144 fps、超宽屏、HDR 与按需下载 DLSS/FSR 4（NSP 峰值约 36 GiB，NSZ 实测峰值约 49.5 GiB）",
  },
  mkwRecomp: {
    id: "mkwRecomp",
    displayName: "MKW Recomp 单作特调（马力欧卡丁车：世界）",
    shortName: "MKW 特调",
    repositorySlug: "adriadam10/mkw-recomp",
    spdxLicense: "MIT",
    isTuned: true,
    availability: "readyForW0W1",
    acceptedInputs: "Switch 2 1.0.0 / 1.8.0 / 1.9.0 已解密目录、.nup 或 .nx（免密钥）",
    saveBadge: "独立存档 · 存档中心支持双向迁移",
    sharesSaveWithAndroid: false,
    peakDiskGib: 30,
    notes: "首次构建按 NVIDIA 许可在用户机下载 nvdisasm/ptxas（约 126 MB）",
  },
  kirikae: {
    id: "kirikae",
    displayName: "Kirikae 通用 AOT（Rust + Cranelift）",
    shortName: "Kirikae 通用",
    repositorySlug: "Cor3Duo/kirikae",
    spdxLicense: "MIT OR Apache-2.0",
    isTuned: false,
    availability: "readyForW0W1",
    acceptedInputs: "已解密 exefs/+romfs/ 目录或 .dnsp（暂仅本体，不支持更新/DLC）",
    saveBadge: "独立存档 · 存档中心支持双向迁移",
    sharesSaveWithAndroid: false,
    peakDiskGib: 12,
    notes: "需要 Rust + MSVC 链接器 + Vulkan 1.3；支持运行后基于 .profile 二次补编",
  },
  droidplayX64: {
    id: "droidplayX64",
    displayName: "droidplay-core x64 宿主（dynarmic JIT · 四端同源）",
    shortName: "droidplay x64（四端同源）",
    repositorySlug: "enjoyerofslop/droidplay-core",
    spdxLicense: "MIT + 0BSD",
    isTuned: false,
    availability: "readyForW2",
    acceptedInputs: "NSP / XCI / NSZ / XCZ / .nup 或共享 build-seeds（支持本体 + 更新 + DLC）",
    saveBadge: "四端同源 · 与 Mac / iOS / Android 存档互通",
    sharesSaveWithAndroid: true,
    peakDiskGib: 16,
    notes: "复用 dm/host HLE、167+ 游戏 Profile、Vulkan 渲染、WASAPI 音频与 XInput 手柄；DM_SAVE 四端互通",
  },
};

export const PREVIEW_ADB_PRESETS = {
  ready: {
    kind: "ready",
    pillText: "Find X10 · 已连接",
    message: "OPPO Find X10 · MT6993 · Android 17 · 剩余 152.4 GB · GPU Mali-G1-Ultra MC12",
    device: {
      serial: "FINDX10-DEMO",
      displayName: "OPPO Find X10",
      shortName: "Find X10",
      soc: "MT6993",
      androidVersion: "17",
      gpuModel: "Mali-G1-Ultra MC12",
      gpuVendor: "mali",
      supportsTurnip: false,
      freeDataBytes: 163_638_255_616,
      inlineSummary: "OPPO Find X10 · MT6993 · Android 17 · 剩余 152.4 GB · GPU Mali-G1-Ultra MC12",
    },
  },
  noAdb: { kind: "noAdb", pillText: "需要连接工具", message: "需要安装 Android 连接工具（adb）" },
  noDevice: { kind: "noDevice", pillText: "没有设备", message: "用数据线连接手机，或使用无线调试" },
  unauthorized: { kind: "unauthorized", serial: "USB-1", pillText: "等待授权", message: "请在手机上点「允许 USB 调试」" },
  offline: { kind: "offline", serial: "USB-1", pillText: "连接不稳定", message: "连接不稳定，请重新插拔" },
  wirelessPairing: { kind: "wirelessPairing", pillText: "无线调试", message: "输入手机无线调试的六位配对码与 IP:端口" },
};

let previewState = {
  keystoreConfirmed: false,
  prodKeysValid: true,
  catalog: structuredClone(PREVIEW_CATALOG),
  adbPreset: "ready",
};

export function setPreviewPreset(patch) {
  previewState = { ...previewState, ...patch };
}

export async function getAppSnapshot() {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("get_app_snapshot");
  }
  return {
    brand: {
      appName: "CastNX",
      reverseDomain: "io.github.wufulin.castnx",
      windowsLauncherAppId: "io.github.wufulin.castnx.win",
      androidGamePackagePrefix: "io.github.wufulin.castnx.game.t",
      keystoreFilename: "castnx-user.p12",
    },
    dataRoot: "C:\\Users\\Demo\\AppData\\Local\\CastNX",
    exportsRoot: "C:\\Users\\Demo\\AppData\\Local\\CastNX\\exports",
    repoRoot: "D:\\Code\\CastNX",
    host: {
      os: "windows",
      arch: "x86_64",
      isWindowsOnArm: false,
      isSupportedWindowsX64: true,
      message: "Windows 11 x64（示例：NVIDIA GeForce RTX 4060 Laptop GPU · Vulkan 1.3）",
    },
    keystoreStatus: {
      keystoreExists: previewState.keystoreConfirmed,
      fingerprintSha256: previewState.keystoreConfirmed ? "1aa1373ab9bdfeac90814c51" : null,
      backupConfirmedAt: previewState.keystoreConfirmed ? "2026-12-07T08:30:00Z" : null,
      backupLocationHint: previewState.keystoreConfirmed ? "OneDrive\\CastNX-KeyBackup" : null,
      canProceedWithAndroidExport: previewState.keystoreConfirmed,
    },
    prodKeysExists: previewState.prodKeysValid,
    prodKeys: previewState.prodKeysValid
      ? { isValid: true, keyCount: 184, highestMasterKeyRevision: 18, summary: "已校验（示例 184 项 · master_key_12）" }
      : null,
    engineSync: { kind: "upToDate", pin: "f9c4792d9a86", key: "53e2453f0bf0", patchCount: 9, summary: "引擎已同步（f9c4792d9a86 + 9 个补丁）" },
    catalog: previewState.catalog,
    usbGuides: [
      {
        brand: "OPPO / 一加（ColorOS · 优先）",
        steps: [
          "打开「设置 → 关于本机 → 版本信息」，连点 7 次「版本号」开启开发者模式",
          "进入「开发者选项」，开启「USB 调试」与「禁止权限监控」",
          "用数据线连接 Windows 电脑并允许 USB 调试；装包时在手机确认 ColorOS 安装页",
        ],
      },
      {
        brand: "无线调试（Android 11+ 免驱动）",
        steps: ["手机与电脑连同一 Wi-Fi", "开启「无线调试」→「使用配对码配对设备」", "在顶栏浮层填入 6 位配对码与 IP:端口"],
      },
    ],
    suggestedBackups: [
      ["OneDrive 云盘", "C:\\Users\\Demo\\OneDrive\\CastNX-KeyBackup"],
      ["文稿目录 (Documents)", "C:\\Users\\Demo\\Documents\\CastNX-KeyBackup"],
    ],
  };
}

export async function probeAdbDevices() {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("probe_adb_devices");
  }
  return PREVIEW_ADB_PRESETS[previewState.adbPreset] || PREVIEW_ADB_PRESETS.ready;
}

export async function probeHostAndToolchains(forWindows, forAndroid, windowsEngine) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("probe_host_and_toolchains", { forWindows, forAndroid, windowsEngine });
  }
  const components = [];
  if (forWindows) {
    components.push(
      { id: "host-arch", name: "宿主架构（仅 Windows 11 x64）", isReady: true, detail: "Windows 11 x64（示例）" },
      { id: "vulkan", name: "Vulkan 1.3 显卡驱动", isReady: true, detail: "NVIDIA GeForce RTX 4060 Laptop GPU · Vulkan 1.3（示例）" },
    );
    if (windowsEngine === "kirikae") {
      components.push(
        { id: "rust", name: "Rust 工具链 (cargo)", isReady: true, detail: "已就绪（供 Kirikae Cranelift 编译）" },
        { id: "msvc", name: "Visual Studio Build Tools (MSVC)", isReady: true, detail: "link.exe 已就绪" },
      );
    }
  }
  if (forAndroid) {
    components.push(
      { id: "dex", name: "免 JDK 精简打包（DEX 模板 + mkapk）", isReady: true, detail: "预编译 DEX 模板已就绪（无需 JDK 与 build-tools）" },
      { id: "dotnet", name: "Python 3.12+ / .NET SDK 10 / NDK / OpenSSL", isReady: true, detail: "Android 构建组件已就绪" },
    );
  }
  return { allReady: true, components, readySummary: "构建组件已全部就绪" };
}

export async function availableEnginesForGame(titleId, generation) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("available_engines_for_game", { titleId, generation });
  }
  const list = [];
  if (titleId === "0100F2C0115B6000") list.push(PREVIEW_ENGINES.totkPcRecomp);
  if (titleId === "0400C3F00006E000") list.push(PREVIEW_ENGINES.mkwRecomp);
  if (generation === "switch1") list.push(PREVIEW_ENGINES.kirikae);
  list.push(PREVIEW_ENGINES.droidplayX64);
  return list;
}

export async function importDroppedPaths(paths) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("import_dropped_paths", { paths });
  }
  return { catalog: previewState.catalog, importedCount: paths.length, prodKeysResult: null };
}

export async function generateAndBackupKeystore(backupDir, locationLabel) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("generate_and_backup_keystore", { backupDir, locationLabel });
  }
  previewState.keystoreConfirmed = true;
  return {
    keystoreExists: true,
    fingerprintSha256: "1aa1373ab9bdfeac90814c51",
    backupConfirmedAt: new Date().toISOString(),
    backupLocationHint: locationLabel || backupDir,
    canProceedWithAndroidExport: true,
  };
}

export async function importKeystore(sourceFile, acknowledgedBackup) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("import_keystore", { sourceFile, acknowledgedBackup });
  }
  if (!acknowledgedBackup) throw new Error("请先勾选确认你已在安全位置保留了该密钥的备份");
  previewState.keystoreConfirmed = true;
  return {
    keystoreExists: true,
    fingerprintSha256: "1aa1373ab9bdfeac90814c51",
    backupConfirmedAt: new Date().toISOString(),
    backupLocationHint: `已导入：${sourceFile}`,
    canProceedWithAndroidExport: true,
  };
}

export async function startExportSession(request) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("start_export_session", { request });
  }
  return request.platforms.map((p) => ({
    platform: p,
    summary: p === "windowsX64" ? "示例：Windows x64 重编译计划" : "示例：Android 免 JDK APK 打包计划",
    outputDir: p === "windowsX64" ? "exports\\windows\\Game" : `exports\\android\\${request.titleId}`,
  }));
}

export async function cancelExportSession() {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("cancel_export_session");
  }
  return true;
}

export async function surveyGameStorage(game) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("survey_game_storage", {
      titleId: game.titleId,
      gameTitle: game.title,
      windowsExportPath: game.windowsExePath || null,
      sourcePaths: game.sourcePaths || [],
    });
  }
  return {
    titleId: game.titleId,
    gameTitle: game.title,
    deletableParts: [
      { id: "buildWork", title: "构建中间产物与编译缓存", rebuildNote: "下次出包时自动重新编译，不影响已生成的程序与存档", bytes: 1_840_000_000 },
      { id: "buildSeed", title: "共享解包种子 (build-seeds)", rebuildNote: "若仍保留原始游戏文件，下次出包会重新解包", bytes: 4_200_000_000 },
      { id: "androidExport", title: "Android 导出文件 (APK / .romfs)", rebuildNote: "删除电脑上的导出副本，不影响手机上已安装的游戏与存档", bytes: 5_900_000_000 },
    ],
    protectedItems: [
      { kind: "saves", title: "游戏存档与备份快照（始终保留）", detail: "清理空间绝不会触碰 Windows / Android 存档与回滚快照", bytes: 24_500_000, isLocked: true },
      { kind: "sources", title: "外部原始游戏文件（不在清理范围内）", detail: "位于 CastNX 外部的原始 NSP / XCI / 解密目录始终保持只读", bytes: game.totalSizeBytes || 0, isLocked: true },
    ],
    totalDeletableBytes: 11_940_000_000,
  };
}

export async function freeStorageParts(game, partIds) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("free_storage_parts", {
      titleId: game.titleId,
      gameTitle: game.title,
      windowsExportPath: game.windowsExePath || null,
      sourcePaths: game.sourcePaths || [],
      partIds,
    });
  }
  return { titleId: game.titleId, freedBytes: 1_840_000_000 * partIds.length, removedParts: partIds };
}

export async function inspectGameSaves(titleId) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("inspect_game_saves", { titleId });
  }
  const adb = PREVIEW_ADB_PRESETS[previewState.adbPreset] || PREVIEW_ADB_PRESETS.ready;
  const connected = adb.kind === "ready";
  return {
    titleId,
    droidplaySlot: {
      slot: "droidplayShared",
      accountDir: `C:\\Users\\Demo\\AppData\\Local\\CastNX\\saves\\${titleId}\\save`,
      deviceDir: `C:\\Users\\Demo\\AppData\\Local\\CastNX\\saves\\${titleId}\\save_device`,
      fileCount: 2,
      totalBytes: 1_572_864,
      hasDeviceSave: false,
      sampleFiles: ["main", "backup"],
    },
    kirikaeSlot: {
      slot: "kirikae",
      accountDir: `C:\\Users\\Demo\\AppData\\Local\\CastNX\\saves\\${titleId}\\kirikae\\${titleId.toLowerCase()}\\account-0000000070736e65`,
      deviceDir: "",
      fileCount: 0,
      totalBytes: 0,
      hasDeviceSave: false,
      sampleFiles: [],
    },
    phoneConnected: connected,
    phoneDeviceName: connected ? adb.device.displayName : null,
    phoneSerial: connected ? adb.device.serial : null,
    phonePackageName: `io.github.wufulin.castnx.game.t${titleId.toLowerCase()}`,
    phonePackageInstalled: connected,
    phoneExportedArchives: connected
      ? [{ fileName: `${titleId}-20261208.zip`, remotePath: `/sdcard/Android/media/pkg/export/${titleId}-20261208.zip`, sizeBytes: 420_000 }]
      : [],
    phoneStagedImports: [],
    snapshots: await listSaveSnapshots(titleId),
    interoperabilityNote: `Windows droidplay-x64 与 Mac / iOS / Android 共用 saves/${titleId}/save/（四端同源）；Kirikae 与特调引擎支持本中心一键双向转换。`,
  };
}

export async function listSaveSnapshots(titleId) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("list_save_snapshots", { titleId });
  }
  return [
    { filePath: `saves\\${titleId}\\phone-backups\\${titleId}-20261207.zip`, fileName: `${titleId}-20261207.zip`, origin: "phone", sizeBytes: 420_000 },
    { filePath: `saves\\${titleId}\\win-snapshots\\pre-restore-${titleId}-20261206.zip`, fileName: `pre-restore-${titleId}-20261206.zip`, origin: "preRestore", sizeBytes: 410_000 },
  ];
}

export async function createSaveSnapshot(titleId, gameTitle, slot) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("create_save_snapshot", { titleId, gameTitle, slot });
  }
  return { filePath: `saves\\${titleId}\\win-snapshots\\win-${slot}-${titleId}.zip`, fileName: `win-${slot}-${titleId}.zip`, origin: "windows", sizeBytes: 420_000 };
}

export async function exportSaveArchive(titleId, gameTitle, slot, destPath) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("export_save_archive", { titleId, gameTitle, slot, destPath });
  }
  return 2;
}

export async function previewSaveArchive(archivePath, titleId) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("preview_save_archive", { archivePath, titleId });
  }
  return {
    archivePath,
    fileName: archivePath.split(/[\\/]/).pop() || "save.zip",
    archiveBytes: 420_000,
    detectedTitleId: titleId,
    titleIdMatchesTarget: true,
    detectedLayout: "CastNX / Android / Mac 标准存档包",
    saveFileCount: 2,
    uncompressedBytes: 1_572_864,
    hasDeviceSave: false,
    sampleEntries: [`saves/${titleId}/main`, `saves/${titleId}/backup`],
  };
}

export async function restoreSaveArchive(titleId, gameTitle, archivePath, targetSlot) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("restore_save_archive", { titleId, gameTitle, archivePath, targetSlot });
  }
  return { targetSlot, restoredFileCount: 2, preRestoreBackupPath: `pre-restore-${titleId}.zip`, destinationDir: "saves", message: "示例模式：已恢复 2 个存档文件（含 pre-restore 备份）" };
}

export async function migrateSaveBetweenEngines(titleId, gameTitle, fromSlot, toSlot) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("migrate_save_between_engines", { titleId, gameTitle, fromSlot, toSlot });
  }
  return { fromSlot, toSlot, migratedFileCount: 2, transferArchivePath: "migrate.zip", preRestoreBackupPath: null, destinationDir: "saves", message: `示例模式：已从 ${fromSlot} 迁移至 ${toSlot}` };
}

export async function pullPhoneSaves(titleId, serial) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("pull_phone_saves", { titleId, serial });
  }
  return { pulledFiles: [`saves\\${titleId}\\phone-backups\\${titleId}-20261208.zip`], latestArchivePath: `saves\\${titleId}\\phone-backups\\${titleId}-20261208.zip`, destinationDir: "phone-backups", message: "示例模式：已拉取手机最新导出存档" };
}

export async function pushSaveToPhone(titleId, gameTitle, serial, slot = null, archivePath = null) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("push_save_to_phone", { titleId, gameTitle, serial, slot, archivePath });
  }
  return { localArchivePath: archivePath || "win.zip", remotePath: "/sdcard/Android/media/pkg/import/castnx-import.zip", sizeBytes: 420_000, sha256Hex: "a".repeat(64), message: "示例模式：已校验推送存档至手机", phoneStepsHint: "请在手机游戏内点「≡ → Export or import the save… → Import」" };
}

export async function launchGameOnPhone(titleId, serial) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("launch_game_on_phone", { titleId, serial });
  }
  return true;
}

export async function openSaveDialog(defaultPath) {
  if (IS_LIVE_TAURI && window.__TAURI__?.dialog?.save) {
    return window.__TAURI__.dialog.save({ defaultPath, filters: [{ name: "CastNX Save ZIP", extensions: ["zip"] }] });
  }
  return null;
}

export async function launchWindowsGame(exePath, titleId) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("launch_windows_game", { exePath, titleId });
  }
  return null;
}

export async function revealInExplorer(path) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("reveal_in_explorer", { path });
  }
  return null;
}

export async function recordExportCompletion(titleId, platform, outputDir) {
  if (IS_LIVE_TAURI) {
    return tauriInvoke("record_export_completion", { titleId, platform, outputDir });
  }
  return null;
}

export async function openPathPicker(directory = false) {
  if (IS_LIVE_TAURI && window.__TAURI__?.dialog?.open) {
    return window.__TAURI__.dialog.open({ multiple: !directory, directory });
  }
  return null;
}

export function listenBuildEvents(handler) {
  if (IS_LIVE_TAURI && window.__TAURI__?.event?.listen) {
    window.__TAURI__.event.listen("castnx://build-event", (ev) => handler(ev.payload));
  }
}

export function listenNativeDrop(handler) {
  if (IS_LIVE_TAURI && window.__TAURI__?.webview?.getCurrentWebview) {
    window.__TAURI__.webview.getCurrentWebview().onDragDropEvent((ev) => {
      if (ev.payload?.type === "drop" && Array.isArray(ev.payload.paths)) {
        handler(ev.payload.paths);
      }
    });
  }
}
