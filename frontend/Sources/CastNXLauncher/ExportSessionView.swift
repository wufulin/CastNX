// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 S2Arm contributors
//
// Modified for CastNX (2026):
//   - Adapted from S2Arm's `ExportSessionView` to CastNX's multi-platform build session spec
//     (`docs/02-ui-ux-design-spec.md` §4.5, `P1.6` & `I1`): platform queue pills (Mac / Android / iOS),
//     real elapsed/ETA/speed, structured failure recovery cards, sanitized diagnostic summary copy, and notices.

import CastNXCore
import CastNXModel
import SwiftUI

public struct ExportSessionView: View {
    @ObservedObject private var appStore: AppStore
    @ObservedObject private var session: ExportSessionStore
    @ObservedObject private var artworkStore: ArtworkStore

    public init(appStore: AppStore) {
        self.appStore = appStore
        self.session = appStore.exportSession
        self.artworkStore = appStore.artworkStore
    }

    public var body: some View {
        let game = session.activeGame ?? appStore.selectedGame
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let game {
                        sessionHeader(game: game)
                    }
                    overallMetricsRow
                    CastNXProgressBar(
                        value: session.phase == .running && session.overallProgressFraction < 0.03
                            ? nil
                            : session.overallProgressFraction,
                        height: 6,
                        isFailed: isFailed
                    )

                    if case .failed(let failure) = session.phase {
                        failureRecoveryCard(failure)
                    }

                    if let game {
                        platformCardsSection(game: game)
                    }

                    if session.phase == .completed && (session.platformQueue.contains(.android) || session.platformQueue.contains(.iOS)) {
                        mobileCompletionNotices
                    }

                    logDrawer
                }
                .padding(.horizontal, 40)
                .padding(.top, 20)
                .padding(.bottom, 24)
            }
            .scrollContentBackground(.hidden)

            bottomBar
        }
    }

    private var isFailed: Bool {
        if case .failed = session.phase { return true }
        return false
    }

    private func sessionHeader(game: GameCatalogEntry) -> some View {
        let art = artworkStore.artwork(for: game.titleID)
        let title: String
        switch session.phase {
        case .running: title = "正在出包"
        case .failed: title = "出包失败"
        case .completed: title = "出包完成"
        case .idle: title = "出包队列"
        }

        return HStack(spacing: 14) {
            GameCoverArtView(
                titleID: game.titleID,
                coverURL: art.coverURL,
                bannerURL: art.bannerURL,
                cornerRadius: 12
            )
            .frame(width: 52, height: 52)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.18), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 6, y: 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.manrope(20, .heavy))
                    .foregroundStyle(CastNXTheme.textPrimary)
                Text("\(game.title) · \(session.platformQueue.count) 个平台")
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(CastNXTheme.textSecondary)
            }

            Spacer()

            HStack(spacing: 8) {
                ForEach(Array(session.platformQueue.enumerated()), id: \.element.id) { idx, plat in
                    if idx > 0 {
                        Text("→")
                            .font(.manrope(12, .bold))
                            .foregroundStyle(CastNXTheme.textTertiary)
                    }
                    queuePill(for: plat)
                }
            }
        }
    }

    private func queuePill(for plat: PlatformTarget) -> some View {
        let (icon, text, color, border): (String, String, Color, Color)
        if case .failed(let info) = session.phase, info.platform == plat {
            (icon, text, color, border) = ("✕", "失败", CastNXTheme.stateError, CastNXTheme.stateError.opacity(0.4))
        } else if session.artifactsByPlatform[plat] != nil {
            (icon, text, color, border) = ("✓", "已完成", CastNXTheme.stateOk, CastNXTheme.border)
        } else if session.phase == .running && session.currentPlatform == plat {
            (icon, text, color, border) = ("●", "进行中", CastNXTheme.textPrimary, CastNXTheme.focusBorder)
        } else {
            let waitLabel = (plat == .android && session.reusedSeedForAndroid) ? "等待（将复用解包结果）" : "等待"
            (icon, text, color, border) = ("○", waitLabel, CastNXTheme.textSecondary, CastNXTheme.border)
        }

        let platName: String
        switch plat {
        case .macOS: platName = "这台 Mac"
        case .android: platName = "Android"
        case .iOS: platName = "iOS 共享壳"
        case .windowsX64: platName = "Windows"
        }
        return Text("\(icon) \(platName) · \(text)")
            .font(.manrope(12.5, .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(Capsule().fill(CastNXTheme.surface))
            .overlay(Capsule().stroke(border, lineWidth: 1))
    }

    private var overallMetricsRow: some View {
        let pct = Int((session.overallProgressFraction * 100).rounded())
        return HStack(alignment: .bottom, spacing: 36) {
            Text("\(pct)%")
                .font(.manrope(CGFloat(DesignTokens.Typography.progressBig), .heavy).monospacedDigit())
                .foregroundStyle(CastNXTheme.textPrimary)

            metricColumn(label: "已用时间", value: session.formattedElapsed)
            metricColumn(label: "预计剩余", value: session.formattedETA)
            metricColumn(label: "推送速度", value: session.formattedTransferSpeed)

            Spacer()
        }
    }

    private func metricColumn(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.manrope(12, .medium))
                .foregroundStyle(CastNXTheme.textTertiary)
            Text(value)
                .font(.manrope(15, .bold).monospacedDigit())
                .foregroundStyle(CastNXTheme.textPrimary)
        }
    }

    private func failureRecoveryCard(_ failure: ExportFailureInfo) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("✕ \(failure.headline)")
                    .font(.manrope(14, .heavy))
                    .foregroundStyle(Color(red: 0.996, green: 0.792, blue: 0.792))
                Text(failure.detail)
                    .font(.manrope(12.5, .regular))
                    .foregroundStyle(CastNXTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                Button(failure.kind.primaryActionTitle) {
                    if failure.kind == .buildOrLinkFailed {
                        let summary = session.sanitizedDiagnosticSummary()
                        let tid = session.activeGame?.titleID ?? "castnx"
                        if MacDesktopHelpers.saveDiagnosticReport(
                            contents: summary,
                            suggestedFilename: "castnx-report-\(tid).txt"
                        ) != nil {
                            appStore.showToast("已保存完整诊断报告")
                        }
                    } else {
                        session.retryFromFailure()
                    }
                }
                .buttonStyle(CastNXPrimaryButtonStyle(size: .medium))

                if failure.kind.showsSecondaryRetry {
                    Button("重试") {
                        session.retryFromFailure()
                    }
                    .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous).fill(CastNXTheme.stateError.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous).stroke(CastNXTheme.stateError.opacity(0.45), lineWidth: 1))
    }

    private func platformCardsSection(game: GameCatalogEntry) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(session.platformQueue) { plat in
                SessionPlatformCardView(platform: plat, game: game, appStore: appStore)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var mobileCompletionNotices: some View {
        VStack(alignment: .leading, spacing: 6) {
            if session.platformQueue.contains(.android) {
                Text("卸载游戏会删除内部存档（可在游戏暂停菜单 ≡ 导出存档备份）· 产物包含游戏内容，仅限自用，请勿分享")
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(Color(red: 0.992, green: 0.902, blue: 0.541))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(CastNXTheme.stateWarn.opacity(0.07)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(CastNXTheme.stateWarn.opacity(0.24), lineWidth: 1))
            }
            if session.platformQueue.contains(.iOS) {
                Text("iOS 共享壳存档位于「文件」App → CastNX → games/<TitleID>/save · 个人免费签名需每 7 天续签（付费开发者账号有效期 1 年）· 产物仅限自用，请勿分享")
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(Color(red: 0.992, green: 0.902, blue: 0.541))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(CastNXTheme.stateWarn.opacity(0.07)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(CastNXTheme.stateWarn.opacity(0.24), lineWidth: 1))
            }

            Text("第一次在移动设备上打开游戏会编译管线缓存，需要等待一会儿")
                .font(.manrope(12.5, .medium))
                .foregroundStyle(Color(red: 0.749, green: 0.890, blue: 0.992))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(CastNXTheme.platformMac.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(CastNXTheme.platformMac.opacity(0.24), lineWidth: 1))
        }
    }

    private var logDrawer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("日志")
                    .font(.manrope(12.5, .semibold))
                    .foregroundStyle(CastNXTheme.textSecondary)
                Spacer()
                Button(session.logExpanded ? "收起日志" : "展开日志") {
                    withAnimation(.easeOut(duration: 0.16)) {
                        session.logExpanded.toggle()
                    }
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .small))

                Button("复制诊断摘要") {
                    MacDesktopHelpers.copyToClipboard(session.sanitizedDiagnosticSummary())
                    appStore.showToast("已复制诊断摘要（已去掉用户目录、序列号和密钥）")
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if session.logExpanded {
                Divider().overlay(CastNXTheme.border)
                ScrollView {
                    Text(session.logs.suffix(120).joined(separator: "\n"))
                        .font(.castMono(11.5, .regular))
                        .foregroundStyle(CastNXTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(12)
                }
                .frame(maxHeight: 160)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CastNXTheme.surface))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(CastNXTheme.border, lineWidth: 1))
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            switch session.phase {
            case .running:
                Text("出包在后台进行，可以返回游戏库")
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(CastNXTheme.textSecondary)
                Spacer()
                Button("取消出包") {
                    session.cancelSession()
                    appStore.openHome()
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))

                Button("返回游戏库") {
                    appStore.openHome()
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))

            case .completed, .failed, .idle:
                Text(session.phase == .completed ? "产物已写入导出目录" : "已完成的步骤会保留")
                    .font(.manrope(12.5, .medium))
                    .foregroundStyle(CastNXTheme.textSecondary)
                Spacer()
                Button("回到出包页") {
                    appStore.openExport(for: session.activeGame)
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))

                Button("返回游戏库") {
                    appStore.openHome()
                }
                .buttonStyle(CastNXSecondaryButtonStyle(size: .medium))
            }
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 14)
        .background(CastNXTheme.canvas.opacity(0.75))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
        }
    }
}
