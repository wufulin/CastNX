// CastNX Phase W3 Cross-Platform Save Center Modal (Windows droidplay-x64 / Kirikae ↔ Mac / iOS / Android)

export function renderSaveCenterModal(state, esc, formatBytes) {
  const game = state.selectedGame;
  const modal = state.modal || {};
  const ov = modal.overview;
  const preview = modal.pendingPreview;
  const targetSlot = modal.restoreTargetSlot || "droidplayShared";
  const snaps = ov?.snapshots || modal.snapshots || [];

  const dmSlot = ov?.droidplaySlot || { fileCount: 0, totalBytes: 0, accountDir: "", hasDeviceSave: false };
  const kSlot = ov?.kirikaeSlot || { fileCount: 0, totalBytes: 0, accountDir: "", hasDeviceSave: false };
  const phoneConnected = Boolean(ov?.phoneConnected);
  const phoneExports = ov?.phoneExportedArchives || [];
  const phoneStaged = ov?.phoneStagedImports || [];

  return `
    <div class="modal-card wide" style="max-width:780px">
      <div style="display:flex;align-items:flex-start;justify-content:space-between;gap:12px">
        <div>
          <h3>跨端存档中心 · ${esc(game?.title || "")}</h3>
          <p class="modal-sub" style="margin-top:4px">
            ${esc(ov?.interoperabilityNote || "Windows droidplay-x64 与 Mac / iOS / Android 共用四端同源存档；Kirikae / 特调引擎支持一键双向转换，覆盖前自动写入 pre-restore-*.zip 回滚备份。")}
          </p>
        </div>
        <button class="btn sm" data-action="save-refresh">↻ 刷新</button>
      </div>

      ${modal.bannerOk ? `<div class="chip ok" style="align-self:flex-start;padding:6px 10px">✓ ${esc(modal.bannerOk)}</div>` : ""}
      ${modal.phoneHint ? `<div class="banner-warn">📱 ${esc(modal.phoneHint)}</div>` : ""}
      ${modal.bannerErr ? `<div class="banner-err">✕ ${esc(modal.bannerErr)}</div>` : ""}

      <div style="display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:10px">
        <div class="step-box" style="gap:6px">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:6px">
            <h3 style="font-size:13px">🪟 droidplay-x64</h3>
            <span class="chip ${dmSlot.fileCount > 0 ? "ok" : ""}">${dmSlot.fileCount > 0 ? "四端同源" : "暂无存档"}</span>
          </div>
          <div style="font-size:12px;color:var(--castnx-color-text-secondary)">
            ${dmSlot.fileCount > 0
              ? `<b>${dmSlot.fileCount}</b> 个文件 · <span class="mono">${formatBytes(dmSlot.totalBytes)}</span>${dmSlot.hasDeviceSave ? "（含设备存档）" : ""}`
              : "DM_SAVE 目录为空（saves/&lt;TID&gt;/save/）"}
          </div>
          <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:auto">
            <button class="btn sm" data-action="save-export-slot" data-slot="droidplayShared" ${dmSlot.fileCount === 0 ? "disabled" : ""}>导出 .zip…</button>
            <button class="btn sm" data-action="save-snapshot" data-slot="droidplayShared" ${dmSlot.fileCount === 0 ? "disabled" : ""}>建快照</button>
            ${dmSlot.accountDir ? `<button class="btn sm" data-action="reveal-path" data-path="${esc(dmSlot.accountDir)}">目录</button>` : ""}
          </div>
        </div>

        <div class="step-box" style="gap:6px">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:6px">
            <h3 style="font-size:13px">⚙ Kirikae AOT</h3>
            <span class="chip ${kSlot.fileCount > 0 ? "win" : ""}">${kSlot.fileCount > 0 ? "已有存档" : "暂无存档"}</span>
          </div>
          <div style="font-size:12px;color:var(--castnx-color-text-secondary)">
            ${kSlot.fileCount > 0
              ? `<b>${kSlot.fileCount}</b> 个文件 · <span class="mono">${formatBytes(kSlot.totalBytes)}</span>`
              : "KIRIKAE_SAVES 独立目录（account-*）"}
          </div>
          <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:auto">
            <button class="btn sm" data-action="save-export-slot" data-slot="kirikae" ${kSlot.fileCount === 0 ? "disabled" : ""}>导出 .zip…</button>
            ${kSlot.accountDir ? `<button class="btn sm" data-action="reveal-path" data-path="${esc(kSlot.accountDir)}">目录</button>` : ""}
          </div>
        </div>

        <div class="step-box" style="gap:6px">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:6px">
            <h3 style="font-size:13px">🤖 ${esc(ov?.phoneDeviceName || "Android 手机")}</h3>
            <span class="chip ${phoneConnected ? "ok" : ""}">${phoneConnected ? (ov?.phonePackageInstalled ? "已装独立包" : "已连接") : "未连接"}</span>
          </div>
          <div style="font-size:12px;color:var(--castnx-color-text-secondary)">
            ${phoneConnected
              ? (phoneExports.length > 0
                ? `export/ 发现 <b>${phoneExports.length}</b> 份存档（最新 ${esc(phoneExports[0].fileName)}）`
                : "export/ 暂无导出存档（请在手机游戏 ≡ 导出）")
              : "通过 USB 或无线调试连接手机即可双向互推"}
          </div>
          ${phoneStaged.length > 0 ? `<div style="font-size:11px;color:var(--castnx-color-state-ok)">待导入：${esc(phoneStaged.join(", "))}</div>` : ""}
          <div style="display:flex;gap:6px;flex-wrap:wrap;margin-top:auto">
            <button class="btn sm" data-action="save-pull-phone" ${!phoneConnected || phoneExports.length === 0 ? "disabled" : ""}>拉取并预览</button>
            ${ov?.phonePackageInstalled ? `<button class="btn sm" data-action="save-launch-phone">在手机打开</button>` : ""}
          </div>
        </div>
      </div>

      <div class="section-label" style="margin-top:4px">跨端互推与引擎转换</div>
      <div style="display:flex;gap:8px;flex-wrap:wrap">
        <button class="btn sm primary" data-action="save-push-phone" data-slot="droidplayShared" ${!phoneConnected || dmSlot.fileCount === 0 ? "disabled" : ""}>🪟 droidplay → 推到手机 (SHA-256)</button>
        <button class="btn sm" data-action="save-migrate" data-from="droidplayShared" data-to="kirikae" ${dmSlot.fileCount === 0 ? "disabled" : ""}>droidplay → 转为 Kirikae</button>
        <button class="btn sm" data-action="save-migrate" data-from="kirikae" data-to="droidplayShared" ${kSlot.fileCount === 0 ? "disabled" : ""}>Kirikae → 转为 droidplay</button>
        <button class="btn sm" data-action="save-pick-import">📂 导入外部 .zip（Mac / iOS / Android / 特调）…</button>
      </div>

      ${preview ? `
        <div class="step-box" style="border-color:rgba(96,165,250,0.45);background:rgba(96,165,250,0.08)">
          <div style="display:flex;justify-content:space-between;align-items:center">
            <div style="font-weight:800;font-size:13.5px">📦 待恢复存档预览：${esc(preview.fileName)}</div>
            <button class="btn sm" data-action="save-clear-preview">取消预览</button>
          </div>
          <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center;font-size:12px;color:var(--castnx-color-text-secondary)">
            <span><b>${preview.saveFileCount}</b> 个文件（解压 ${formatBytes(preview.uncompressedBytes)}）</span>
            <span class="chip">${esc(preview.detectedLayout || "标准格式")}</span>
            ${preview.detectedTitleId
              ? `<span class="chip ${preview.titleIdMatchesTarget ? "ok" : "warn"}">${preview.titleIdMatchesTarget ? `TitleID 匹配 ${esc(preview.detectedTitleId)}` : `注意：包内为 ${esc(preview.detectedTitleId)}`}</span>`
              : ""}
          </div>
          <div class="mono" style="font-size:11px;color:var(--castnx-color-text-tertiary);background:rgba(0,0,0,0.28);padding:8px 10px;border-radius:8px;max-height:92px;overflow:auto">
            ${(preview.sampleEntries || []).slice(0, 8).map((e) => `• ${esc(e)}`).join("<br>")}
          </div>
          <div style="display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap">
            <div style="display:flex;align-items:center;gap:8px;font-size:12px">
              <span>恢复目标：</span>
              <button class="btn sm ${targetSlot === "droidplayShared" ? "primary" : ""}" data-action="save-set-target" data-slot="droidplayShared">droidplay-x64 (四端同源)</button>
              <button class="btn sm ${targetSlot === "kirikae" ? "primary" : ""}" data-action="save-set-target" data-slot="kirikae">Kirikae AOT</button>
            </div>
            <button class="btn sm primary" data-action="save-confirm-restore">确认覆盖并恢复（自动写 pre-restore 备份）</button>
          </div>
        </div>
      ` : ""}

      <div class="section-label">历史快照（${snaps.length} · 空间清理永久加锁保护）</div>
      <div style="display:flex;flex-direction:column;gap:7px;max-height:190px;overflow:auto">
        ${snaps.length === 0
          ? `<div class="space-row"><span style="color:var(--castnx-color-text-secondary)">暂无备份快照。每次从手机拉取、跨引擎迁移或恢复前自动备份的 .zip 都会保留在此。</span></div>`
          : snaps.map((sn) => `
            <div class="space-row">
              <span class="chip ${sn.origin === "preRestore" ? "warn" : sn.origin === "phone" ? "ok" : "win"}">${originLabel(sn.origin)}</span>
              <div style="flex:1;min-width:0">
                <div class="mono" style="font-size:12px;font-weight:700;overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${esc(sn.fileName)}</div>
              </div>
              <b class="mono" style="font-size:11.5px">${formatBytes(sn.sizeBytes)}</b>
              <button class="btn sm" data-action="save-preview-path" data-path="${esc(sn.filePath)}">预览恢复</button>
              ${phoneConnected ? `<button class="btn sm" data-action="save-push-archive" data-path="${esc(sn.filePath)}">推到手机</button>` : ""}
              <button class="btn sm" data-action="reveal-path" data-path="${esc(sn.filePath)}">定位</button>
            </div>
          `).join("")}
      </div>

      <div class="modal-footer">
        <span style="font-size:11.5px;color:var(--castnx-color-text-tertiary);margin-right:auto">🔒 存档与快照在「释放空间」中永久加锁不可删除；卸载手机 APK 前请先在游戏暂停菜单导出存档</span>
        <button class="btn md primary" data-action="close-modal">完成</button>
      </div>
    </div>
  `;
}

function originLabel(origin) {
  switch (origin) {
    case "preRestore": return "恢复前备份";
    case "phone": return "手机导出";
    case "mac": return "Mac 导出";
    case "migration": return "引擎迁移";
    case "windows": return "Windows";
    default: return "手动快照";
  }
}
