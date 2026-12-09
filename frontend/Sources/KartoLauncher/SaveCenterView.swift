import KartoCore
import KartoModel
import SwiftUI

/// Cross-Platform Save Transfer & Backup Center (`P2.2`).
///
/// Orchestrates Mac ↔ Android bidirectional save transfers (`saves/<TID>/` ↔ `Android/media/<pkg>/{export,import}`),
/// archive preview before overwrite with automatic `pre-restore-*.zip` safety backup, and snapshot history.
public struct SaveCenterView: View {
    public let game: GameCatalogEntry
    @ObservedObject private var appStore: AppStore
    @ObservedObject private var saveCenter: SaveCenterStore
    @ObservedObject private var deviceStore: AndroidDeviceStore
    @State private var confirmRestoreAlert = false

    public init(game: GameCatalogEntry, appStore: AppStore) {
        self.game = game
        self.appStore = appStore
        self.saveCenter = appStore.saveCenter
        self.deviceStore = appStore.deviceStore
    }

    public var body: some View {
        let art = appStore.artworkStore.artwork(for: game.titleID)
        VStack(alignment: .leading, spacing: 0) {
            header(art: art)

            Divider().overlay(KartoTheme.border)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let err = saveCenter.lastError {
                        noticeBanner(err, color: KartoTheme.stateError, icon: "exclamationmark.triangle.fill")
                    }
                    if let msg = saveCenter.lastBannerMessage {
                        noticeBanner(msg, color: KartoTheme.stateOk, icon: "checkmark.circle.fill")
                    }
                    if let hint = saveCenter.lastPhoneStepsHint {
                        phoneNextStepBanner(hint)
                    }

                    statusSummaryCards

                    if let preview = saveCenter.pendingPreview {
                        archivePreviewCard(preview)
                    }

                    bidirectionalActionSection
                    snapshotsSection
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
            }

            Divider().overlay(KartoTheme.border)
            footerBar
        }
        .frame(width: 720, height: 610)
        .background(KartoTheme.surfaceModal)
        .preferredColorScheme(.dark)
        .onAppear {
            if saveCenter.activeGame?.titleID != game.titleID {
                saveCenter.open(for: game)
            } else {
                Task { await saveCenter.refresh() }
            }
        }
        .alert("确认用所选存档覆盖 Mac 存档？", isPresented: $confirmRestoreAlert) {
            Button("覆盖并恢复", role: .destructive) {
                Task {
                    if let msg = await saveCenter.confirmRestorePendingPreviewToMac() {
                        appStore.showToast(msg)
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("恢复前 Karto 会先自动把当前的 Mac 存档备份到 mac-snapshots/pre-restore-*.zip，避免进度丢失。")
        }
    }

    private func header(art: GameArtworkFiles) -> some View {
        HStack(spacing: 14) {
            GameCoverArtView(
                titleID: game.titleID,
                coverURL: art.coverURL,
                bannerURL: art.bannerURL,
                cornerRadius: 12
            )
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("跨端存档中心")
                        .font(.manrope(19, .heavy))
                        .foregroundStyle(KartoTheme.textPrimary)
                    Text(game.title)
                        .font(.manrope(14, .semibold))
                        .foregroundStyle(KartoTheme.textSecondary)
                        .lineLimit(1)
                }
                Text(saveCenter.overview?.interoperabilityNote ?? "Mac ↔ Android 同源存档互通（saves/\(game.titleID)/）")
                    .font(.manrope(12, .medium))
                    .foregroundStyle(KartoTheme.textTertiary)
                    .lineLimit(2)
            }

            Spacer(minLength: 10)

            if saveCenter.isBusy {
                ProgressView().controlSize(.small)
            }

            Button {
                Task {
                    await deviceStore.refresh()
                    await saveCenter.refresh()
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(KartoSecondaryButtonStyle(size: .small))
            .disabled(saveCenter.isBusy)
            .help("刷新 Mac 与手机存档状态")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
    }

    private var statusSummaryCards: some View {
        let ov = saveCenter.overview
        return HStack(alignment: .top, spacing: 14) {
            // Mac Save Card
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: "desktopcomputer")
                        .foregroundStyle(KartoTheme.platformMac)
                    Text("这台 Mac 存档")
                        .font(.manrope(14, .heavy))
                        .foregroundStyle(KartoTheme.textPrimary)
                    Spacer()
                    statusPill(
                        ov?.hasMacSave == true ? "已有存档" : "暂无存档",
                        color: ov?.hasMacSave == true ? KartoTheme.stateOk : KartoTheme.textTertiary
                    )
                }

                if let ov, ov.hasMacSave {
                    Text("\(ov.macFileCount) 个文件 · \(ByteFormatter.format(ov.macTotalBytes))")
                        .font(.manrope(13, .bold).monospacedDigit())
                        .foregroundStyle(KartoTheme.textPrimary)
                    if let mod = ov.macLastModified {
                        Text("最近修改：\(Self.formatDate(mod))")
                            .font(.manrope(11.5, .regular).monospacedDigit())
                            .foregroundStyle(KartoTheme.textTertiary)
                    }
                } else {
                    Text("在 Mac 端游玩并存一次档后，存档会隔离保存在 Karto/saves/\(game.titleID)/save/")
                        .font(.manrope(12, .regular))
                        .foregroundStyle(KartoTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                HStack(spacing: 8) {
                    Button("备份到…") {
                        let name = "\(game.titleID)-mac-save.zip"
                        if let dest = MacDesktopHelpers.pickSaveBackupDestination(defaultFileName: name) {
                            Task {
                                if let msg = await saveCenter.backupMacSave(to: dest) {
                                    appStore.showToast(msg)
                                }
                            }
                        }
                    }
                    .buttonStyle(KartoSecondaryButtonStyle(size: .small))
                    .disabled(saveCenter.isBusy || ov?.hasMacSave != true)

                    Button("访达显示") {
                        if let dir = ov?.macSaveDirectory {
                            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                            MacDesktopHelpers.revealInFinder(dir)
                        }
                    }
                    .buttonStyle(KartoSecondaryButtonStyle(size: .small))
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 146, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KartoTheme.surface))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(KartoTheme.border, lineWidth: 1))

            // Android Phone Save Card
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: "iphone.gen3")
                        .foregroundStyle(KartoTheme.platformAndroid)
                    Text(ov?.phoneDeviceName ?? "Android 手机存档")
                        .font(.manrope(14, .heavy))
                        .foregroundStyle(KartoTheme.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    statusPill(
                        ov?.phoneConnected == true
                            ? (ov?.phonePackageInstalled == true ? "已装独立包" : "已连接")
                            : "未连接",
                        color: ov?.phoneConnected == true ? KartoTheme.stateOk : KartoTheme.textTertiary
                    )
                }

                if let ov, ov.phoneConnected {
                    if ov.hasPhoneExport {
                        Text("手机 export/ 发现 \(ov.phoneExportedArchives.count) 份已导出存档")
                            .font(.manrope(13, .bold))
                            .foregroundStyle(KartoTheme.textPrimary)
                        if let first = ov.phoneExportedArchives.first {
                            let sz = first.sizeBytes.map { " · \(ByteFormatter.format($0))" } ?? ""
                            Text("最新：\(first.fileName)\(sz)")
                                .font(.castMono(11.5, .regular))
                                .foregroundStyle(KartoTheme.textTertiary)
                                .lineLimit(1)
                        }
                    } else {
                        Text("手机 export/ 暂无导出存档。请先在手机游戏顶部点「≡ → Export or import the save… → Export」。")
                            .font(.manrope(12, .regular))
                            .foregroundStyle(KartoTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !ov.phoneStagedImports.isEmpty {
                        Text("待手机导入队列：\(ov.phoneStagedImports.joined(separator: ", "))")
                            .font(.manrope(11.5, .semibold))
                            .foregroundStyle(KartoTheme.platformAndroid)
                            .lineLimit(1)
                    }
                } else {
                    Text("请通过 USB 或无线调试连接 Android 手机，即可双向互推存档（含 SHA-256 完整性校验）。")
                        .font(.manrope(12, .regular))
                        .foregroundStyle(KartoTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                HStack(spacing: 8) {
                    Button("从手机拉取备份") {
                        Task {
                            if let msg = await saveCenter.pullPhoneSaves(previewLatestForRestore: false) {
                                appStore.showToast(msg)
                            }
                        }
                    }
                    .buttonStyle(KartoSecondaryButtonStyle(size: .small))
                    .disabled(saveCenter.isBusy || ov?.phoneConnected != true)

                    if ov?.phonePackageInstalled == true {
                        Button("在手机打开") {
                            Task {
                                let ok = await saveCenter.launchGameOnPhone()
                                appStore.showToast(ok ? "已在手机启动 \(game.title)" : "无法启动手机游戏，请检查锁屏状态")
                            }
                        }
                        .buttonStyle(KartoSecondaryButtonStyle(size: .small))
                        .disabled(saveCenter.isBusy)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 146, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KartoTheme.surface))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(KartoTheme.border, lineWidth: 1))
        }
    }

    private var bidirectionalActionSection: some View {
        let ov = saveCenter.overview
        return VStack(alignment: .leading, spacing: 10) {
            Text("双向互推与恢复")
                .font(.manrope(13, .heavy))
                .foregroundStyle(KartoTheme.textSecondary)

            HStack(spacing: 10) {
                Button {
                    Task {
                        if let msg = await saveCenter.pushMacSaveToPhone() {
                            appStore.showToast(msg)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.right.circle.fill")
                        Text("Mac 存档 → 推到手机")
                    }
                }
                .buttonStyle(KartoPrimaryButtonStyle(size: .medium))
                .disabled(saveCenter.isBusy || ov?.hasMacSave != true || ov?.phoneConnected != true)

                Button {
                    Task {
                        if let msg = await saveCenter.pullPhoneSaves(previewLatestForRestore: true) {
                            appStore.showToast(msg)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.left.circle.fill")
                        Text("手机导出存档 → 恢复到 Mac")
                    }
                }
                .buttonStyle(KartoSecondaryButtonStyle(size: .medium))
                .disabled(saveCenter.isBusy || ov?.phoneConnected != true || ov?.hasPhoneExport != true)

                Spacer()

                Button("导入外部 .zip 存档…") {
                    if let url = MacDesktopHelpers.pickSaveArchiveForImport() {
                        Task { await saveCenter.inspectArchiveForRestore(url) }
                    }
                }
                .buttonStyle(KartoSecondaryButtonStyle(size: .medium))
                .disabled(saveCenter.isBusy)
            }
        }
    }

    private func archivePreviewCard(_ preview: SaveArchivePreview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "doc.zipper")
                    .foregroundStyle(KartoTheme.platformMac)
                Text("待恢复存档预览：\(preview.fileName)")
                    .font(.manrope(14, .heavy))
                    .foregroundStyle(KartoTheme.textPrimary)
                Spacer()
                Button("取消预览") { saveCenter.clearPreview() }
                    .buttonStyle(.plain)
                    .font(.manrope(12, .semibold))
                    .foregroundStyle(KartoTheme.textTertiary)
            }

            HStack(spacing: 14) {
                Text("包含 \(preview.saveFileCount) 个存档文件（解压约 \(ByteFormatter.format(preview.uncompressedBytes))）")
                    .font(.manrope(12.5, .semibold).monospacedDigit())
                    .foregroundStyle(KartoTheme.textSecondary)
                if let detected = preview.detectedTitleID {
                    statusPill(
                        preview.titleIDMatchesTarget ? "TitleID 匹配 \(detected)" : "警告：包内为 \(detected)",
                        color: preview.titleIDMatchesTarget ? KartoTheme.stateOk : KartoTheme.stateWarn
                    )
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                ForEach(preview.sampleEntries.prefix(6), id: \.self) { entry in
                    Text("• \(entry)")
                        .font(.castMono(11.5, .regular))
                        .foregroundStyle(KartoTheme.textTertiary)
                        .lineLimit(1)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.28)))

            HStack(spacing: 10) {
                Text("恢复前将自动备份当前 Mac 存档，确保随时可回滚")
                    .font(.manrope(12, .medium))
                    .foregroundStyle(KartoTheme.textSecondary)
                Spacer()
                Button("确认恢复到 Mac") {
                    confirmRestoreAlert = true
                }
                .buttonStyle(KartoPrimaryButtonStyle(size: .small))
                .disabled(saveCenter.isBusy)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KartoTheme.platformMac.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(KartoTheme.platformMac.opacity(0.35), lineWidth: 1))
    }

    private var snapshotsSection: some View {
        let snapshots = saveCenter.overview?.snapshots ?? []
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("历史快照（\(snapshots.count)）")
                    .font(.manrope(13, .heavy))
                    .foregroundStyle(KartoTheme.textSecondary)
                Spacer()
                Button("创建当前 Mac 快照") {
                    Task {
                        if let msg = await saveCenter.createLocalMacSnapshot() {
                            appStore.showToast(msg)
                        }
                    }
                }
                .buttonStyle(KartoSecondaryButtonStyle(size: .small))
                .disabled(saveCenter.isBusy || saveCenter.overview?.hasMacSave != true)
            }

            if snapshots.isEmpty {
                Text("暂无历史快照。每次从手机备份、推送到手机或恢复前自动备份的 .zip 都会保留在这里，且在空间清理中始终加锁受保护。")
                    .font(.manrope(12.5, .regular))
                    .foregroundStyle(KartoTheme.textTertiary)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KartoTheme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(KartoTheme.border, lineWidth: 1))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(snapshots.enumerated()), id: \.element.id) { idx, snap in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 7) {
                                    Text(snap.fileName)
                                        .font(.castMono(12, .semibold))
                                        .foregroundStyle(KartoTheme.textPrimary)
                                        .lineLimit(1)
                                    statusPill(
                                        snap.origin.displayLabel,
                                        color: snap.origin == .phone ? KartoTheme.platformAndroid : KartoTheme.platformMac
                                    )
                                }
                                Text("\(ByteFormatter.format(snap.sizeBytes)) · \(Self.formatDate(snap.modifiedAt))")
                                    .font(.manrope(11.5, .regular).monospacedDigit())
                                    .foregroundStyle(KartoTheme.textTertiary)
                            }
                            Spacer(minLength: 8)
                            Button("恢复到 Mac") {
                                Task { await saveCenter.inspectArchiveForRestore(snap.fileURL) }
                            }
                            .buttonStyle(KartoSecondaryButtonStyle(size: .small))
                            .disabled(saveCenter.isBusy)

                            if saveCenter.overview?.phoneConnected == true {
                                Button("推到手机") {
                                    Task {
                                        if let msg = await saveCenter.pushSnapshotToPhone(snap) {
                                            appStore.showToast(msg)
                                        }
                                    }
                                }
                                .buttonStyle(KartoSecondaryButtonStyle(size: .small))
                                .disabled(saveCenter.isBusy)
                            }

                            Button {
                                MacDesktopHelpers.revealInFinder(snap.fileURL)
                            } label: {
                                Image(systemName: "folder")
                            }
                            .buttonStyle(KartoSecondaryButtonStyle(size: .small))
                            .help("在访达中显示")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                        if idx < snapshots.count - 1 {
                            Divider().overlay(KartoTheme.border)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KartoTheme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(KartoTheme.border, lineWidth: 1))
            }
        }
    }

    private var footerBar: some View {
        HStack {
            Image(systemName: "lock.fill")
                .font(.system(size: 11))
                .foregroundStyle(KartoTheme.stateOk)
            Text("卸载 Android 独立包会删除手机内部存档，建议换机或重装前先导出备份")
                .font(.manrope(12, .medium))
                .foregroundStyle(KartoTheme.textTertiary)
            Spacer()
            Button("完成") {
                appStore.closeSaveCenter()
            }
            .buttonStyle(KartoPrimaryButtonStyle(size: .medium))
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }

    private func noticeBanner(_ text: String, color: Color, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text)
                .font(.manrope(12.5, .semibold))
                .foregroundStyle(KartoTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(color.opacity(0.35), lineWidth: 1))
    }

    private func phoneNextStepBanner(_ hint: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "hand.tap.fill")
                .foregroundStyle(KartoTheme.platformAndroid)
            Text(hint)
                .font(.manrope(12, .medium))
                .foregroundStyle(KartoTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            if saveCenter.overview?.phonePackageInstalled == true {
                Button("在手机上打开游戏") {
                    Task {
                        let ok = await saveCenter.launchGameOnPhone()
                        appStore.showToast(ok ? "已在手机启动 \(game.title)" : "启动失败，请解锁手机后重试")
                    }
                }
                .buttonStyle(KartoSecondaryButtonStyle(size: .small))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KartoTheme.platformAndroid.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(KartoTheme.platformAndroid.opacity(0.32), lineWidth: 1))
    }

    private func statusPill(_ title: String, color: Color) -> some View {
        Text(title)
            .font(.manrope(11, .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.13)))
            .overlay(Capsule().stroke(color.opacity(0.32), lineWidth: 1))
            .fixedSize(horizontal: true, vertical: false)
    }

    private static func formatDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "yyyy-MM-dd HH:mm"
        return fmt.string(from: date)
    }
}
