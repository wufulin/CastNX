// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 S2Arm contributors
//
// Ported from S2Arm's `FreeSpaceView.swift` & `StorageOverview.swift` (`launchers/macos/frontend/Sources/NX2Apple/`).
// Modified for CastNX (2026):
//   - Adapted to CastNX's four-layer SwiftPM architecture (`CastNXCore.StorageManager` + `CastNXModel.StorageStore`),
//     supporting CastNX's five per-game deletable categories (`buildWork`, `buildSeed`, `macApp`, `androidExport`, `coverCache`).
//   - Hard-locked Save Data row (`已加锁 · 不可删除`) with lock badge and NO checkbox, matching Phase P2.2 acceptance rules.
//   - Integrated connected Android device `/data` free space into Storage Overview and wired direct jump to Save Center.

import CastNXCore
import CastNXModel
import SwiftUI

public struct FreeSpaceView: View {
    public let initialGameID: String?
    public let startsInOverview: Bool
    @ObservedObject private var appStore: AppStore
    @ObservedObject private var storage: StorageStore
    @ObservedObject private var deviceStore: AndroidDeviceStore
    @State private var overviewMode: Bool
    @State private var confirmingDelete = false

    public init(appStore: AppStore, gameID: String? = nil, startsInOverview: Bool = false) {
        self.appStore = appStore
        self.storage = appStore.storageStore
        self.deviceStore = appStore.deviceStore
        self.initialGameID = gameID
        self.startsInOverview = startsInOverview
        self._overviewMode = State(initialValue: startsInOverview || gameID == nil)
    }

    private var exportBusy: Bool {
        appStore.exportSession.phase == .running
    }

    private var canFree: Bool {
        !overviewMode
            && !storage.selectedParts.isEmpty
            && storage.selectedTotalBytes > 0
            && !exportBusy
            && !storage.isFreeing
            && !storage.isLoading
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection

            if let err = storage.lastError {
                Text(err)
                    .font(.manrope(12.5, .semibold))
                    .foregroundStyle(CastNXTheme.stateError)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 10)
            }

            if let freed = storage.lastFreedBytes {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(CastNXTheme.stateOk)
                    Text("已释放 \(ByteFormatter.format(freed)) 磁盘空间")
                        .font(.manrope(12.5, .bold).monospacedDigit())
                        .foregroundStyle(CastNXTheme.stateOk)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 10)
            }

            Divider().overlay(CastNXTheme.border)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if overviewMode {
                        storageOverviewBody
                    } else if let survey = storage.gameSurvey {
                        perGameCleanupBody(survey)
                    } else {
                        Text("未选择游戏，请切换到「存储总览」查看全局磁盘占用。")
                            .font(.manrope(13, .medium))
                            .foregroundStyle(CastNXTheme.textSecondary)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
            }

            Divider().overlay(CastNXTheme.border)
            footerBar
        }
        .frame(width: 700, height: 680)
        .background(CastNXTheme.surfaceModal)
        .preferredColorScheme(.dark)
        .onAppear {
            if let gid = initialGameID, gid != "__overview__" {
                if storage.activeGameID != gid || storage.gameSurvey == nil {
                    storage.loadGameSurvey(for: gid)
                }
            }
            if overviewMode && storage.overview == nil {
                storage.loadOverview()
            }
        }
        .onChange(of: overviewMode) { _, isOverview in
            if isOverview {
                storage.loadOverview()
            } else if let gid = storage.activeGameID ?? initialGameID, gid != "__overview__" {
                storage.loadGameSurvey(for: gid)
            }
        }
        .alert("确认永久删除所选的 \(ByteFormatter.format(storage.selectedTotalBytes))？", isPresented: $confirmingDelete) {
            Button("永久删除", role: .destructive) {
                if let res = storage.freeSelectedParts(isExportBusy: exportBusy) {
                    appStore.showToast("已释放 \(ByteFormatter.format(res.freedBytes))")
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(confirmDeleteMessage)
        }
    }

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(overviewMode ? "存储总览" : "释放空间")
                        .font(.manrope(19, .heavy))
                        .foregroundStyle(CastNXTheme.textPrimary)
                    if !overviewMode, let survey = storage.gameSurvey {
                        Text(survey.gameTitle)
                            .font(.manrope(13.5, .semibold))
                            .foregroundStyle(CastNXTheme.textSecondary)
                            .lineLimit(1)
                    }
                }
                Text(overviewMode
                     ? "按磁盘真实占用统计 CastNX 各目录与游戏体积"
                     : "勾选可重建的缓存、种子或导出副本以回收空间；游戏存档始终加锁受保护")
                    .font(.manrope(12, .regular))
                    .foregroundStyle(CastNXTheme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if storage.isLoading || storage.isFreeing {
                ProgressView().controlSize(.small)
            }
            HStack(spacing: 4) {
                segmentPill("释放空间", active: !overviewMode, enabled: storage.activeGameID != nil || (initialGameID != nil && initialGameID != "__overview__")) {
                    overviewMode = false
                }
                segmentPill("存储总览", active: overviewMode, enabled: true) {
                    overviewMode = true
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    private func perGameCleanupBody(_ survey: GameStorageSurvey) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // 1. Selectable deletable categories
            cardGroup(title: "可释放项目", footnote: "统计值为磁盘真实占用（APFS 零拷贝克隆不重复占盘）。勾选后点击右下角「释放空间」将直接删除。") {
                ForEach(Array(survey.deletableParts.enumerated()), id: \.element.id) { idx, part in
                    HStack(alignment: .center, spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(part.title)
                                .font(.manrope(13.5, .bold))
                                .foregroundStyle(part.bytes > 0 ? CastNXTheme.textPrimary : CastNXTheme.textSecondary)
                            Text(part.rebuildNote)
                                .font(.manrope(11.5, .regular))
                                .foregroundStyle(CastNXTheme.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 12)
                        Text(Self.formatBytes(part.bytes))
                            .font(.manrope(13.5, .bold).monospacedDigit())
                            .foregroundStyle(part.bytes > 0 ? CastNXTheme.textPrimary : CastNXTheme.textTertiary)

                        Toggle(isOn: Binding(
                            get: { storage.selectedParts.contains(part.id) },
                            set: { on in
                                if on { storage.selectedParts.insert(part.id) }
                                else { storage.selectedParts.remove(part.id) }
                            }
                        )) {
                            EmptyView()
                        }
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        .disabled(part.bytes == 0 || storage.isFreeing || exportBusy)
                        .accessibilityLabel(part.title)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)

                    if idx < survey.deletableParts.count - 1 {
                        Divider().overlay(CastNXTheme.border)
                    }
                }
            }

            // 2. Unconditionally locked protected items (Save Data has lock icon + NO checkbox!)
            cardGroup(
                title: "受保护内容（已加锁 · 不可在此删除）",
                footnote: "存档、日志与原始游戏文件绝不会出现在可清理勾选项中。如需导出或互推存档，请打开「存档中心」。"
            ) {
                ForEach(Array(survey.protectedItems.enumerated()), id: \.element.id) { idx, item in
                    HStack(alignment: .center, spacing: 12) {
                        Image(systemName: item.kind == .saves ? "lock.fill" : "shield.lefthalf.filled")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(item.kind == .saves ? CastNXTheme.stateOk : CastNXTheme.textTertiary)
                            .frame(width: 22)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(item.title)
                                    .font(.manrope(13.5, .bold))
                                    .foregroundStyle(CastNXTheme.textPrimary)
                                if item.kind == .saves {
                                    Text("已加锁")
                                        .font(.manrope(10.5, .heavy))
                                        .foregroundStyle(CastNXTheme.stateOk)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(CastNXTheme.stateOk.opacity(0.14)))
                                        .overlay(Capsule().stroke(CastNXTheme.stateOk.opacity(0.36), lineWidth: 1))
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                            }
                            Text(item.detail)
                                .font(.manrope(11.5, .regular))
                                .foregroundStyle(CastNXTheme.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 10)

                        if item.kind == .saves,
                           let entry = appStore.library.entries.first(where: { $0.titleID == survey.titleID }) {
                            Button("存档中心") {
                                appStore.closeFreeSpace()
                                appStore.openSaveCenter(for: entry)
                            }
                            .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
                        }

                        Text(Self.formatBytes(item.bytes))
                            .font(.manrope(13.5, .bold).monospacedDigit())
                            .foregroundStyle(CastNXTheme.textSecondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)

                    if idx < survey.protectedItems.count - 1 {
                        Divider().overlay(CastNXTheme.border)
                    }
                }
            }
        }
    }

    private var storageOverviewBody: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let ov = storage.overview {
                cardGroup(title: "存放位置与磁盘容量", footnote: nil) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            StatusDotView(color: CastNXTheme.stateOk)
                            Text(ov.dataRootPath.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                                .font(.castMono(12, .semibold))
                                .foregroundStyle(CastNXTheme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            Text("CastNX 已占 \(Self.formatBytes(ov.castnxTotalBytes))")
                                .font(.manrope(12.5, .bold).monospacedDigit())
                                .foregroundStyle(CastNXTheme.platformMac)
                        }
                        if let avail = ov.volumeAvailableBytes, let total = ov.volumeTotalBytes {
                            let usedRatio = total > 0 ? Double(total - min(avail, total)) / Double(total) : 0
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.08))
                                    Capsule().fill(CastNXTheme.platformMac.opacity(0.75))
                                        .frame(width: max(8, geo.size.width * CGFloat(usedRatio)))
                                }
                            }
                            .frame(height: 6)
                            Text("当前磁盘剩余 \(ByteFormatter.format(avail)) / 总计 \(ByteFormatter.format(total))")
                                .font(.manrope(11.5, .medium).monospacedDigit())
                                .foregroundStyle(CastNXTheme.textTertiary)
                        }
                    }
                    .padding(14)

                    if let dev = deviceStore.activeDevice, let free = dev.freeDataBytes {
                        Divider().overlay(CastNXTheme.border)
                        HStack {
                            StatusDotView(color: CastNXTheme.platformAndroid)
                            Text("\(dev.displayName)（/data）")
                                .font(.manrope(13, .bold))
                                .foregroundStyle(CastNXTheme.textPrimary)
                            Spacer()
                            let totalSuffix = dev.totalDataBytes.map { " / \(ByteFormatter.format($0))" } ?? ""
                            Text("剩余 \(ByteFormatter.format(free))\(totalSuffix)")
                                .font(.manrope(12.5, .bold).monospacedDigit())
                                .foregroundStyle(CastNXTheme.platformAndroid)
                        }
                        .padding(14)
                    }
                }

                cardGroup(title: "公共文件与工具链", footnote: nil) {
                    ForEach(Array(ov.sharedParts.enumerated()), id: \.element.id) { idx, part in
                        HStack(spacing: 10) {
                            if part.isLocked {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(CastNXTheme.stateOk)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(part.title)
                                    .font(.manrope(13, .bold))
                                    .foregroundStyle(CastNXTheme.textPrimary)
                                Text(part.detail)
                                    .font(.manrope(11.5, .regular))
                                    .foregroundStyle(CastNXTheme.textTertiary)
                            }
                            Spacer()
                            Text(Self.formatBytes(part.bytes))
                                .font(.manrope(13, .bold).monospacedDigit())
                                .foregroundStyle(CastNXTheme.textSecondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                        if idx < ov.sharedParts.count - 1 {
                            Divider().overlay(CastNXTheme.border)
                        }
                    }
                }

                cardGroup(title: "各款游戏占用明细（\(ov.gameRows.count)）", footnote: "点击右侧「清理…」可进入该游戏的分项释放页（存档始终加锁）。") {
                    if ov.gameRows.isEmpty {
                        Text("游戏库中暂无游戏")
                            .font(.manrope(12.5, .regular))
                            .foregroundStyle(CastNXTheme.textTertiary)
                            .padding(14)
                    } else {
                        ForEach(Array(ov.gameRows.enumerated()), id: \.element.id) { idx, row in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(row.gameTitle)
                                        .font(.manrope(13.5, .heavy))
                                        .foregroundStyle(CastNXTheme.textPrimary)
                                    Spacer()
                                    Button("清理…") {
                                        storage.loadGameSurvey(for: row.titleID)
                                        overviewMode = false
                                    }
                                    .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
                                }
                                HStack(spacing: 14) {
                                    metricMini("Mac 应用", row.macAppBytes)
                                    metricMini("Android 导出", row.androidExportBytes)
                                    metricMini("种子/缓存", row.cacheAndSeedBytes)
                                    metricMini("存档 🔒", row.savesBytes)
                                    metricMini("源文件", row.sourceBytes)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)

                            if idx < ov.gameRows.count - 1 {
                                Divider().overlay(CastNXTheme.border)
                            }
                        }
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("正在统计磁盘占用…")
                        .font(.manrope(13, .medium))
                        .foregroundStyle(CastNXTheme.textSecondary)
                }
            }
        }
    }

    private var footerBar: some View {
        HStack(spacing: 12) {
            if !overviewMode {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已勾选：\(Self.formatBytes(storage.selectedTotalBytes))")
                        .font(.manrope(14, .heavy).monospacedDigit())
                        .foregroundStyle(CastNXTheme.textPrimary)
                    Text(exportBusy ? "出包进行中，暂不可清理空间" : "直接永久删除，不进废纸篓，无法撤销（存档始终保留）")
                        .font(.manrope(11.5, .medium))
                        .foregroundStyle(exportBusy ? CastNXTheme.stateWarn : CastNXTheme.stateError)
                }
            }
            Spacer(minLength: 8)
            if overviewMode {
                Button("刷新") { storage.loadOverview() }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                    .disabled(storage.isLoading)
            }
            Button("完成") {
                appStore.closeFreeSpace()
            }
            .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
            .keyboardShortcut(.cancelAction)

            if !overviewMode {
                Button(storage.isFreeing ? "正在释放…" : "释放空间") {
                    confirmingDelete = true
                }
                .buttonStyle(CastNXPrimaryButtonStyle(size: .medium))
                .disabled(!canFree)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }

    private var confirmDeleteMessage: String {
        let names = (storage.gameSurvey?.deletableParts ?? [])
            .filter { storage.selectedParts.contains($0.id) }
            .map(\.title)
            .joined(separator: "、")
        return "将直接永久删除：\(names)。此操作不进废纸篓且不可撤销；你的游戏存档、签名密钥和原始游戏文件不会被删除。"
    }

    private func cardGroup<Content: View>(
        title: String,
        footnote: String?,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.manrope(12.5, .heavy))
                .foregroundStyle(CastNXTheme.textSecondary)

            VStack(spacing: 0) {
                content()
            }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(CastNXTheme.surface))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(CastNXTheme.border, lineWidth: 1))

            if let footnote, !footnote.isEmpty {
                Text(footnote)
                    .font(.manrope(11.5, .regular))
                    .foregroundStyle(CastNXTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func segmentPill(_ title: String, active: Bool, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.manrope(12.5, .bold))
                .foregroundStyle(active ? Color.white : (enabled ? CastNXTheme.textSecondary : CastNXTheme.textTertiary))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Capsule().fill(active ? CastNXTheme.surfaceSelected : Color.white.opacity(0.04)))
                .overlay(Capsule().stroke(active ? Color.white.opacity(0.18) : Color.white.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func metricMini(_ label: String, _ bytes: UInt64) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.manrope(10.5, .medium))
                .foregroundStyle(CastNXTheme.textTertiary)
            Text(Self.formatBytes(bytes))
                .font(.manrope(11.5, .bold).monospacedDigit())
                .foregroundStyle(bytes > 0 ? CastNXTheme.textSecondary : CastNXTheme.textTertiary)
        }
    }

    private static func formatBytes(_ bytes: UInt64) -> String {
        bytes == 0 ? "0 KB" : ByteFormatter.format(bytes)
    }
}
