import CastNXCore
import CastNXModel
import SwiftUI

/// Floating inline preflight overlay shown when clicking "开始出包" (`docs/02-ui-ux-design-spec.md` §4.2).
public struct PreflightOverlayView: View {
    @ObservedObject private var appStore: AppStore
    @ObservedObject private var session: ExportSessionStore

    public init(appStore: AppStore, session: ExportSessionStore) {
        self.appStore = appStore
        self.session = session
    }

    public var body: some View {
        let failedItem = session.preflightItems.first { item in
            if case .failed = item.status { return true }
            return false
        }

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if session.preflightPassed {
                    Text("预检通过")
                        .foregroundStyle(CastNXTheme.stateOk)
                } else if failedItem != nil {
                    Text("预检发现 1 个问题")
                        .foregroundStyle(CastNXTheme.stateError)
                } else {
                    Text("正在预检")
                        .foregroundStyle(CastNXTheme.textPrimary)
                }
                Spacer()
                if !session.preflightRunning && !session.isFixingPreflight {
                    Button {
                        session.showPreflight = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(CastNXTheme.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.manrope(13, .heavy))

            ForEach(session.preflightItems) { item in
                preflightRow(item)
            }

            if let failedItem, case .failed(let message, let action, let allowExportOnly) = failedItem.status {
                VStack(alignment: .leading, spacing: 10) {
                    Text(message)
                        .font(.manrope(13, .bold))
                        .foregroundStyle(Color(red: 0.996, green: 0.792, blue: 0.792))
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        Button {
                            handleFix(action)
                        } label: {
                            Text(session.isFixingPreflight ? "处理中…" : action.buttonTitle)
                        }
                        .buttonStyle(CastNXPrimaryButtonStyle(size: .small))
                        .disabled(session.isFixingPreflight)

                        if allowExportOnly {
                            Button("改为只导出文件") {
                                session.switchToExportOnlyAndRecheck()
                            }
                            .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
                            .disabled(session.isFixingPreflight)
                        }

                        Button("稍后再说") {
                            session.showPreflight = false
                        }
                        .buttonStyle(CastNXSecondaryButtonStyle(size: .small))
                        .disabled(session.isFixingPreflight)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CastNXTheme.stateError.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(CastNXTheme.stateError.opacity(0.38), lineWidth: 1))
                .padding(.top, 4)
            }
        }
        .padding(16)
        .frame(width: CastNXTheme.Metrics.preflightOverlayWidth)
        .background(RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous).fill(CastNXTheme.surfacePopover))
        .overlay(RoundedRectangle(cornerRadius: CastNXTheme.Radii.card, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.6), radius: 28, y: 12)
    }

    private func preflightRow(_ item: PreflightCheckItem) -> some View {
        HStack(spacing: 10) {
            Group {
                switch item.status {
                case .pending:
                    StatusDotView(color: CastNXTheme.textTertiary, size: 6)
                case .checking:
                    ProgressView().controlSize(.mini)
                case .passed:
                    Text("✓").font(.manrope(13, .heavy)).foregroundStyle(CastNXTheme.stateOk)
                case .failed:
                    Text("✕").font(.manrope(13, .heavy)).foregroundStyle(CastNXTheme.stateError)
                }
            }
            .frame(width: 16)

            Text(item.label)
                .font(.manrope(13, .medium))
                .foregroundStyle(CastNXTheme.textPrimary)

            Spacer()

            switch item.status {
            case .pending:
                EmptyView()
            case .checking:
                Text("检查中")
                    .font(.manrope(12, .regular))
                    .foregroundStyle(CastNXTheme.textTertiary)
            case .passed(let detail):
                Text(detail)
                    .font(.manrope(12, .medium))
                    .foregroundStyle(CastNXTheme.textSecondary)
                    .lineLimit(1)
            case .failed:
                Text("未通过")
                    .font(.manrope(12, .bold))
                    .foregroundStyle(CastNXTheme.stateError)
            }
        }
        .padding(.vertical, 2)
    }

    private func handleFix(_ action: PreflightFixAction) {
        switch action {
        case .repairToolchain(let fix, _):
            Task { await session.repairPreflightToolchain(fix) }
        case .openUsbGuide:
            appStore.deviceStore.showUsbGuideSheet = true
        case .openIOSDeveloperModeGuide:
            appStore.showToast("请在 iPhone/iPad 打开：设置 → 隐私与安全性 → 开发者模式，重启后再试")
        case .retryCheck:
            if let game = session.activeGame {
                session.startPreflight(for: game)
            }
        case .importProdKeys:
            if let url = MacDesktopHelpers.pickProdKeysFile() {
                do {
                    let res = try appStore.engineStatus.importProdKeys(from: url)
                    appStore.showToast("已导入并校验 prod.keys：\(res.summary)")
                    if let game = session.activeGame {
                        session.startPreflight(for: game)
                    }
                } catch {
                    appStore.showToast(error.localizedDescription)
                }
            }
        case .switchToExportOnly:
            session.switchToExportOnlyAndRecheck()
        }
    }
}
