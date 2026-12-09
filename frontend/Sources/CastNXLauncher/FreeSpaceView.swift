// SPDX-License-Identifier: MIT
// Copyright (c) 2026 CastNX Contributors

import CastNXCore
import CastNXModel
import SwiftUI

/// CastNX storage visualization & safe cleanup sheet (`P2.2`).
///
/// Reclaimable build artifacts, seeds, exports, and artwork caches can be selectively freed,
/// while save data, signing keys, and original game sources remain unconditionally locked
/// with no selection checkboxes.
public struct FreeSpaceView: View {
    public let initialGameID: String?
    public let startsInOverview: Bool
    @ObservedObject private var appStore: AppStore
    @ObservedObject private var storage: StorageStore
    @ObservedObject private var deviceStore: AndroidDeviceStore
    @State private var overviewMode: Bool
    @State private var confirmDeleteAlert = false

    public init(appStore: AppStore, gameID: String? = nil, startsInOverview: Bool = false) {
        self.appStore = appStore
        self.storage = appStore.storageStore
        self.deviceStore = appStore.deviceStore
        self.initialGameID = gameID
        self.startsInOverview = startsInOverview
        self._overviewMode = State(initialValue: startsInOverview || gameID == nil)
    }

    public var body: some View {
        VStack(spacing: 0) {
            sheetHeader
                .padding(.horizontal, 24)
                .padding(.vertical, 18)

            Divider().overlay(CastNXTheme.border)

            if let freed = storage.lastFreedBytes {
                statusBanner(
                    icon: "checkmark.circle.fill",
                    text: "已安全释放 \(CastNXFormat.bytes(freed)) 磁盘空间，游戏存档与签名密钥完好未动",
                    accent: CastNXTheme.stateOk
                )
                .padding(.horizontal, 24)
                .padding(.top, 14)
            } else if let err = storage.lastError {
                statusBanner(
                    icon: "exclamationmark.triangle.fill",
                    text: err,
                    accent: CastNXTheme.stateError
                )
                .padding(.horizontal, 24)
                .padding(.top, 14)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if overviewMode {
                        overviewContent
                    } else {
                        perGameContent
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
            }

            Divider().overlay(CastNXTheme.border)

            sheetFooter
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
        }
        .frame(minWidth: 660, idealWidth: 700, minHeight: 620, idealHeight: 680)
        .background(CastNXTheme.surfaceModal)
        .foregroundStyle(CastNXTheme.textPrimary)
        .preferredColorScheme(.dark)
        .onAppear {
            if overviewMode {
                if storage.overview == nil {
                    storage.loadOverview()
                }
            } else if let gid = initialGameID ?? storage.activeGameID ?? appStore.selectedGame?.titleID {
                if storage.gameSurvey?.titleID != gid {
                    storage.loadGameSurvey(for: gid)
                }
            } else {
                overviewMode = true
                if storage.overview == nil {
                    storage.loadOverview()
                }
            }
        }
        .alert("确认清理所选重建缓存与产物？", isPresented: $confirmDeleteAlert) {
            Button("取消", role: .cancel) {}
            Button("永久清理", role: .destructive) {
                _ = storage.freeSelectedParts(isExportBusy: appStore.exportSession.phase == .running)
            }
        } message: {
            Text("将释放约 \(CastNXFormat.bytes(storage.selectedTotalBytes))。所有游戏存档、签名密钥和原始游戏文件均已加锁，绝不会被删除。")
        }
    }

    // MARK: - Header & Mode Switcher

    private var sheetHeader: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(overviewMode ? "存储空间总览" : "清理游戏空间")
                    .font(.manrope(19, .heavy))
                    .foregroundStyle(CastNXTheme.textPrimary)
                Text(overviewMode ? "基于真实磁盘占用的空间分布，存档与密钥始终锁定保护" : (storage.gameSurvey?.gameTitle ?? "选择可重建产物释放磁盘空间"))
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(CastNXTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 10)

            HStack(spacing: 2) {
                modeTab("单款游戏", active: !overviewMode, disabled: activeGameCandidate == nil) {
                    if let gid = activeGameCandidate {
                        overviewMode = false
                        storage.loadGameSurvey(for: gid)
                    }
                }
                modeTab("全部总览", active: overviewMode, disabled: false) {
                    overviewMode = true
                    storage.loadOverview()
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.06)))
        }
    }

    private var activeGameCandidate: String? {
        storage.activeGameID ?? initialGameID ?? appStore.selectedGame?.titleID
    }

    private func modeTab(_ title: String, active: Bool, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.manrope(12, .bold))
                .foregroundStyle(active ? CastNXTheme.textPrimary : CastNXTheme.textSecondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 5.5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(active ? CastNXTheme.surfaceSelected : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1.0)
    }

    private func statusBanner(icon: String, text: String, accent: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(accent)
            Text(text)
                .font(.manrope(12.5, .semibold))
                .foregroundStyle(CastNXTheme.textPrimary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(accent.opacity(0.11)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent.opacity(0.35), lineWidth: 1))
    }

    // MARK: - Per-Game Cleanup View

    @ViewBuilder
    private var perGameContent: some View {
        if let survey = storage.gameSurvey {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("可清理重建项")
                        .font(.manrope(13.5, .heavy))
                        .foregroundStyle(CastNXTheme.textPrimary)
                    Text("共 \(CastNXFormat.bytes(survey.totalDeletableBytes)) 可安全释放 · TitleID \(survey.titleID)")
                        .font(.manrope(12, .medium).monospacedDigit())
                        .foregroundStyle(CastNXTheme.textTertiary)
                }

                Spacer()

                let nonEmptyIDs = Set(survey.deletableParts.filter { $0.bytes > 0 }.map(\.id))
                if !nonEmptyIDs.isEmpty {
                    let allSelected = nonEmptyIDs.isSubset(of: storage.selectedParts)
                    Button(allSelected ? "取消全选" : "全选可清理项") {
                        storage.selectedParts = allSelected ? [] : nonEmptyIDs
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
                }
            }

            VStack(spacing: 0) {
                ForEach(Array(survey.deletableParts.enumerated()), id: \.element.id) { index, part in
                    deletableRow(part: part)
                    if index < survey.deletableParts.count - 1 {
                        Divider().overlay(CastNXTheme.border)
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(CastNXTheme.surface))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(CastNXTheme.border, lineWidth: 1))

            HStack(spacing: 6) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(CastNXTheme.stateOk)
                Text("已加锁 · 受保护数据（绝不在此删除）")
                    .font(.manrope(13.5, .heavy))
                    .foregroundStyle(CastNXTheme.textPrimary)
            }
            .padding(.top, 4)

            VStack(spacing: 0) {
                ForEach(Array(survey.protectedItems.enumerated()), id: \.element.id) { index, item in
                    protectedRow(item: item, titleID: survey.titleID)
                    if index < survey.protectedItems.count - 1 {
                        Divider().overlay(CastNXTheme.border)
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(CastNXTheme.stateOk.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(CastNXTheme.stateOk.opacity(0.24), lineWidth: 1))
        } else {
            VStack(spacing: 10) {
                Text("当前未选中游戏")
                    .font(.manrope(14, .bold))
                    .foregroundStyle(CastNXTheme.textSecondary)
                Button("查看全部存储总览") {
                    overviewMode = true
                    storage.loadOverview()
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
            }
            .frame(maxWidth: .infinity, minHeight: 200)
        }
    }

    private func deletableRow(part: StorageDeletablePart) -> some View {
        let isSelected = storage.selectedParts.contains(part.id)
        let isEmpty = part.bytes == 0

        return Button {
            guard !isEmpty else { return }
            storage.toggleSelection(part.id)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(
                        isEmpty
                            ? CastNXTheme.textTertiary.opacity(0.35)
                            : (isSelected ? CastNXTheme.primary : CastNXTheme.textTertiary)
                    )
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 3) {
                    Text(part.title)
                        .font(.manrope(13, .bold))
                        .foregroundStyle(isEmpty ? CastNXTheme.textTertiary : CastNXTheme.textPrimary)
                    Text(part.rebuildNote)
                        .font(.manrope(11.5, .regular))
                        .foregroundStyle(CastNXTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 12)

                Text(CastNXFormat.bytes(part.bytes))
                    .font(.manrope(12.5, .bold).monospacedDigit())
                    .foregroundStyle(isEmpty ? CastNXTheme.textTertiary : CastNXTheme.textPrimary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(isSelected ? CastNXTheme.surfaceSelected.opacity(0.6) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isEmpty)
    }

    /// Locked read-only row — intentionally renders a lock emblem and NO checkbox.
    private func protectedRow(item: StorageProtectedItem, titleID: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lock.fill")
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(CastNXTheme.stateOk)
                .frame(width: 18)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(item.title)
                        .font(.manrope(13, .bold))
                        .foregroundStyle(CastNXTheme.textPrimary)
                    Text("已加锁 · 不可删除")
                        .font(.manrope(10.5, .heavy))
                        .foregroundStyle(CastNXTheme.stateOk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(CastNXTheme.stateOk.opacity(0.14)))
                }
                Text(item.detail)
                    .font(.manrope(11.5, .regular))
                    .foregroundStyle(CastNXTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if item.kind == .saves,
                   let game = appStore.library.entries.first(where: { $0.titleID == titleID }) {
                    Button("前往存档中心管理备份…") {
                        appStore.closeFreeSpace()
                        appStore.openSaveCenter(for: game)
                    }
                    .buttonStyle(.plain)
                    .font(.manrope(11.5, .bold))
                    .foregroundStyle(CastNXTheme.platformMac)
                    .padding(.top, 2)
                }
            }

            Spacer(minLength: 12)

            Text(CastNXFormat.bytes(item.bytes))
                .font(.manrope(12.5, .bold).monospacedDigit())
                .foregroundStyle(CastNXTheme.textSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - Global Storage Overview

    @ViewBuilder
    private var overviewContent: some View {
        if let report = storage.overview {
            macVolumeCard(report: report)

            if let phone = deviceStore.activeDevice {
                connectedPhoneSpaceCard(phone: phone)
            }

            Text("CastNX 共享目录占用")
                .font(.manrope(13.5, .heavy))
                .foregroundStyle(CastNXTheme.textPrimary)
                .padding(.top, 2)

            VStack(spacing: 0) {
                ForEach(Array(report.sharedParts.enumerated()), id: \.element.id) { idx, part in
                    HStack(spacing: 10) {
                        Image(systemName: part.isLocked ? "lock.fill" : "folder.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(part.isLocked ? CastNXTheme.stateOk : CastNXTheme.textTertiary)
                            .frame(width: 18)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 7) {
                                Text(part.title)
                                    .font(.manrope(12.5, .bold))
                                    .foregroundStyle(CastNXTheme.textPrimary)
                                if part.isLocked {
                                    Text("已加锁")
                                        .font(.manrope(10, .heavy))
                                        .foregroundStyle(CastNXTheme.stateOk)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(Capsule().fill(CastNXTheme.stateOk.opacity(0.14)))
                                }
                            }
                            Text(part.detail)
                                .font(.manrope(11.5, .regular))
                                .foregroundStyle(CastNXTheme.textSecondary)
                        }

                        Spacer()

                        Text(CastNXFormat.bytes(part.bytes))
                            .font(.manrope(12.5, .bold).monospacedDigit())
                            .foregroundStyle(CastNXTheme.textPrimary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    if idx < report.sharedParts.count - 1 {
                        Divider().overlay(CastNXTheme.border)
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(CastNXTheme.surface))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(CastNXTheme.border, lineWidth: 1))

            if !report.gameRows.isEmpty {
                Text("按游戏统计（点击进入单款清理）")
                    .font(.manrope(13.5, .heavy))
                    .foregroundStyle(CastNXTheme.textPrimary)
                    .padding(.top, 2)

                VStack(spacing: 0) {
                    ForEach(Array(report.gameRows.enumerated()), id: \.element.id) { idx, row in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.gameTitle)
                                    .font(.manrope(13, .bold))
                                    .foregroundStyle(CastNXTheme.textPrimary)
                                    .lineLimit(1)
                                HStack(spacing: 8) {
                                    miniMetric("Mac", row.macAppBytes, CastNXTheme.platformMac)
                                    miniMetric("Android", row.androidExportBytes, CastNXTheme.platformAndroid)
                                    miniMetric("缓存/种子", row.cacheAndSeedBytes, CastNXTheme.textSecondary)
                                    miniMetric("存档(锁)", row.savesBytes, CastNXTheme.stateOk)
                                }
                            }

                            Spacer(minLength: 8)

                            Text(CastNXFormat.bytes(row.managedCastNXBytes))
                                .font(.manrope(12.5, .bold).monospacedDigit())
                                .foregroundStyle(CastNXTheme.textPrimary)

                            Button("清理…") {
                                overviewMode = false
                                storage.loadGameSurvey(for: row.titleID)
                            }
                            .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)

                        if idx < report.gameRows.count - 1 {
                            Divider().overlay(CastNXTheme.border)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(CastNXTheme.surface))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(CastNXTheme.border, lineWidth: 1))
            }
        } else {
            ProgressView("正在统计真实磁盘占用…")
                .frame(maxWidth: .infinity, minHeight: 160)
        }
    }

    private func macVolumeCard(report: StorageOverviewReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("CastNX 本机托管总占用")
                        .font(.manrope(12, .semibold))
                        .foregroundStyle(CastNXTheme.textTertiary)
                    Text(CastNXFormat.bytes(report.castnxTotalBytes))
                        .font(.manrope(24, .heavy).monospacedDigit())
                        .foregroundStyle(CastNXTheme.textPrimary)
                }

                Spacer()

                if let avail = report.volumeAvailableBytes {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Mac 卷剩余空间")
                            .font(.manrope(12, .semibold))
                            .foregroundStyle(CastNXTheme.textTertiary)
                        Text(CastNXFormat.bytes(avail))
                            .font(.manrope(17, .heavy).monospacedDigit())
                            .foregroundStyle(CastNXTheme.platformMac)
                    }
                }
            }

            if let avail = report.volumeAvailableBytes, let total = report.volumeTotalBytes, total > 0 {
                let usedFraction = min(max(Double(total - min(avail, total)) / Double(total), 0), 1)
                CastNXProgressBar(value: usedFraction, height: 6)
            }

            HStack {
                Text(CastNXFormat.abbreviatedPath(report.dataRootPath))
                    .font(.castMono(11.5, .regular))
                    .foregroundStyle(CastNXTheme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("在访达中打开") {
                    MacDesktopHelpers.revealInFinder(URL(fileURLWithPath: report.dataRootPath))
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(CastNXTheme.surface))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(CastNXTheme.border, lineWidth: 1))
    }

    private func connectedPhoneSpaceCard(phone: AndroidDeviceInfo) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "iphone.gen3")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(CastNXTheme.platformAndroid)

            VStack(alignment: .leading, spacing: 2) {
                Text("已连接 Android 设备：\(phone.displayName)")
                    .font(.manrope(13, .bold))
                    .foregroundStyle(CastNXTheme.textPrimary)
                Text("\(phone.soc) · Android \(phone.androidVersion) · \(phone.gpuModel)")
                    .font(.manrope(11.5, .regular))
                    .foregroundStyle(CastNXTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer()

            Text("手机 /data 剩余 \(phone.freeSpaceText)")
                .font(.manrope(12.5, .heavy).monospacedDigit())
                .foregroundStyle(CastNXTheme.platformAndroid)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CastNXTheme.platformAndroid.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(CastNXTheme.platformAndroid.opacity(0.28), lineWidth: 1))
    }

    private func miniMetric(_ label: String, _ bytes: UInt64, _ color: Color) -> some View {
        Text("\(label) \(CastNXFormat.bytes(bytes))")
            .font(.manrope(11, .semibold).monospacedDigit())
            .foregroundStyle(bytes > 0 ? color : CastNXTheme.textTertiary)
    }

    // MARK: - Footer

    private var sheetFooter: some View {
        HStack(spacing: 12) {
            if !overviewMode {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(CastNXTheme.stateOk)
                    Text(
                        storage.selectedParts.isEmpty
                            ? "勾选上方可重建项即可释放空间；存档始终锁定"
                            : "已选 \(storage.selectedParts.count) 项，预计释放 \(CastNXFormat.bytes(storage.selectedTotalBytes))"
                    )
                    .font(.manrope(12, .medium).monospacedDigit())
                    .foregroundStyle(CastNXTheme.textSecondary)
                }

                Spacer()

                Button("关闭") {
                    appStore.closeFreeSpace()
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))

                Button(storage.isFreeing ? "清理中…" : "清理所选内容") {
                    confirmDeleteAlert = true
                }
                .buttonStyle(CastNXPrimaryButtonStyle(size: .medium))
                .disabled(storage.selectedParts.isEmpty || storage.isFreeing)
            } else {
                Text("仅统计真实磁盘占用，不编造估算值")
                    .font(.manrope(12, .medium))
                    .foregroundStyle(CastNXTheme.textTertiary)
                Spacer()
                Button("刷新统计") {
                    storage.loadOverview()
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                Button("完成") {
                    appStore.closeFreeSpace()
                }
                .buttonStyle(CastNXPrimaryButtonStyle(size: .medium))
            }
        }
    }
}
