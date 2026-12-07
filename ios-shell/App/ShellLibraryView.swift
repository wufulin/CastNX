// CastNX iOS 26+ Shared Shell SwiftUI library screen (dark console aesthetic).
import SwiftUI
import UIKit

private enum ShellPalette {
    static let bg = Color(red: 0x0B / 255.0, green: 0x0D / 255.0, blue: 0x12 / 255.0)
    static let surface = Color(red: 0x14 / 255.0, green: 0x18 / 255.0, blue: 0x21 / 255.0)
    static let surfaceRaised = Color(red: 0x1A / 255.0, green: 0x20 / 255.0, blue: 0x2C / 255.0)
    static let textPrimary = Color(red: 0xF3 / 255.0, green: 0xEF / 255.0, blue: 0xE6 / 255.0)
    static let textSecondary = Color(red: 0x9B / 255.0, green: 0xA3 / 255.0, blue: 0xB4 / 255.0)
    static let accentIOS = Color(red: 0xFF / 255.0, green: 0x9E / 255.0, blue: 0x64 / 255.0)
    static let emerald = Color(red: 0x34 / 255.0, green: 0xD3 / 255.0, blue: 0x99 / 255.0)
    static let border = Color.white.opacity(0.08)
}

struct ShellLibraryView: View {
    @ObservedObject var catalogue: ShellCatalogue
    let hostWindow: () -> UIWindow?

    @State private var selectedForSettings: ShellGameItem?
    @State private var showErrorAlert = false

    private let columns = [
        GridItem(.adaptive(minimum: 168, maximum: 260), spacing: 16)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                ShellPalette.bg.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        headerBar
                        if catalogue.games.isEmpty {
                            emptyStateCard
                        } else {
                            LazyVGrid(columns: columns, spacing: 16) {
                                ForEach(catalogue.games) { item in
                                    gameCard(item)
                                }
                            }
                        }
                        footerNote
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
                .refreshable {
                    catalogue.refresh()
                }
            }
            .navigationBarHidden(true)
        }
        .preferredColorScheme(.dark)
        .sheet(item: $selectedForSettings) { item in
            ShellGameSettingsSheet(item: item, catalogue: catalogue)
        }
        .onChange(of: catalogue.errorMessage) { _, newValue in
            showErrorAlert = (newValue != nil)
        }
        .alert("无法启动游戏", isPresented: $showErrorAlert) {
            Button("好", role: .cancel) { catalogue.errorMessage = nil }
        } message: {
            Text(catalogue.errorMessage ?? "")
        }
        .task {
            catalogue.refresh()
            for item in catalogue.games {
                if case .joiningParts = item.dataState {
                    await catalogue.stitchPendingPartsIfNeeded(for: item.id)
                }
            }
            if let autoTid = castnx_shell_auto_play_title_id().map({ String(cString: $0).uppercased() }),
               let target = catalogue.games.first(where: { $0.id == autoTid && $0.isPlayable }) {
                catalogue.launch(target, window: hostWindow())
            }
        }
    }

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("CastNX")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(ShellPalette.textPrimary)
                    Text("iOS")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(ShellPalette.accentIOS.opacity(0.18), in: Capsule())
                        .foregroundStyle(ShellPalette.accentIOS)
                }
                Text("\(catalogue.games.count) 款已嵌入游戏 · 可用空间 \(formatBytes(catalogue.freeDiskBytes))")
                    .font(.system(size: 13))
                    .foregroundStyle(ShellPalette.textSecondary)
            }
            Spacer()
            Button {
                catalogue.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellPalette.textPrimary)
                    .frame(width: 36, height: 36)
                    .background(ShellPalette.surface, in: Circle())
                    .overlay(Circle().stroke(ShellPalette.border, lineWidth: 1))
            }
            .accessibilityLabel("刷新游戏库")
        }
    }

    private var emptyStateCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("还没有嵌入任何游戏", systemImage: "iphone.and.arrow.right.inward")
                .font(.headline)
                .foregroundStyle(ShellPalette.textPrimary)
            Text("在 Mac 端打开 CastNX，选择已导入的游戏并勾选「iPhone / iPad 共享壳」即可自动编译、签名并把游戏数据同步到此设备。")
                .font(.subheadline)
                .foregroundStyle(ShellPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(ShellPalette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(ShellPalette.border, lineWidth: 1))
    }

    private func gameCard(_ item: ShellGameItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                if let image = item.artwork {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(1, contentMode: .fill)
                        .clipped()
                } else {
                    ZStack {
                        ShellPalette.surfaceRaised
                        Image(systemName: "gamecontroller.fill")
                            .font(.system(size: 36))
                            .foregroundStyle(ShellPalette.textSecondary.opacity(0.5))
                    }
                    .aspectRatio(1, contentMode: .fit)
                }
                Button {
                    selectedForSettings = item
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(.black.opacity(0.55), in: Circle())
                }
                .padding(8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.manifest.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellPalette.textPrimary)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text("v\(item.manifest.displayVersion)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(ShellPalette.textSecondary)
                    if item.isSwitch2 {
                        Text("SW2")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.purple.opacity(0.22), in: Capsule())
                            .foregroundStyle(Color.purple)
                    }
                }
                statusBadge(item.dataState)
            }

            Button {
                if case .joiningParts = item.dataState {
                    Task { await catalogue.stitchPendingPartsIfNeeded(for: item.id) }
                } else {
                    catalogue.launch(item, window: hostWindow())
                }
            } label: {
                HStack {
                    Image(systemName: item.isPlayable ? "play.fill" : "arrow.triangle.2.circlepath")
                    Text(buttonLabel(for: item.dataState))
                        .fontWeight(.semibold)
                }
                .font(.system(size: 13))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(item.isPlayable ? ShellPalette.accentIOS : ShellPalette.surfaceRaised,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(item.isPlayable ? Color.black : ShellPalette.textSecondary)
            }
            .disabled(!item.isPlayable && !isJoining(item.dataState))
        }
        .padding(12)
        .background(ShellPalette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ShellPalette.border, lineWidth: 1))
    }

    @ViewBuilder
    private func statusBadge(_ state: ShellGameDataState) -> some View {
        switch state {
        case .ready(let total, _, true):
            Label("已就绪 · \(formatBytes(total))", systemImage: "checkmark.circle.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ShellPalette.emerald)
        case .ready(_, _, false):
            Label("着色器版本不匹配，请从 Mac 重传", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.orange)
        case .missingData:
            Label("等待从 Mac 传输游戏数据", systemImage: "arrow.down.circle")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ShellPalette.textSecondary)
        case .missingShaderTrailer:
            Label("缺少着色器尾部，请从 Mac 同步", systemImage: "exclamationmark.circle")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.orange)
        case .joiningParts(let count):
            Label("待合并 \(count) 个数据分片", systemImage: "square.stack.3d.up")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ShellPalette.accentIOS)
        case .invalidImage:
            Label("游戏镜像损坏，请重新同步", systemImage: "xmark.octagon.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.red)
        }
    }

    private func buttonLabel(for state: ShellGameDataState) -> String {
        switch state {
        case .ready(_, _, true): return "开始游戏"
        case .joiningParts: return "合并分片"
        default: return "等待同步"
        }
    }

    private func isJoining(_ state: ShellGameDataState) -> Bool {
        if case .joiningParts = state { return true }
        return false
    }

    private var footerNote: some View {
        Text("个人自用 · 仅运行你本人合法转储的游戏备份。存档位于「文件」App → CastNX → games/<TitleID>/save。")
            .font(.footnote)
            .foregroundStyle(ShellPalette.textSecondary.opacity(0.75))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(min(bytes, UInt64(Int64.max))), countStyle: .file)
    }
}

private struct ShellGameSettingsSheet: View {
    let item: ShellGameItem
    @ObservedObject var catalogue: ShellCatalogue
    @Environment(\.dismiss) private var dismiss

    @State private var prefs: ShellGamePreferences
    @State private var showLog = false

    init(item: ShellGameItem, catalogue: ShellCatalogue) {
        self.item = item
        self.catalogue = catalogue
        _prefs = State(initialValue: ShellGamePreferences.load(titleID: item.id, defaultLanguage: item.defaultLanguage))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("运行设置") {
                    Picker("游戏语言", selection: $prefs.language) {
                        ForEach(item.languages, id: \.code) { opt in
                            Text(opt.label).tag(opt.code)
                        }
                    }
                    Picker("画面模式", selection: $prefs.opMode) {
                        Text("掌机模式 (720p · 省电)").tag("0")
                        Text("主机模式 (1080p)").tag("1")
                    }
                    Toggle("显示帧率 (FPS)", isOn: $prefs.showFPS)
                    Toggle("Metal 性能 HUD", isOn: $prefs.metalHUD)
                }

                Section("诊断与存储") {
                    LabeledContent("Title ID", value: item.id)
                    LabeledContent("存档占用", value: ByteCountFormatter.string(fromByteCount: Int64(item.saveBytes), countStyle: .file))
                    Button("查看最近运行日志") {
                        showLog = true
                    }
                    Button("清理 RomFS 镜像（保留存档）", role: .destructive) {
                        catalogue.deleteGameData(for: item)
                        dismiss()
                    }
                }
            }
            .navigationTitle(item.manifest.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        prefs.save(titleID: item.id)
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showLog) {
                NavigationStack {
                    ScrollView {
                        Text(catalogue.readRecentLog(for: item.id))
                            .font(.system(size: 11, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .navigationTitle("运行日志")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("关闭") { showLog = false }
                        }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onDisappear {
            prefs.save(titleID: item.id)
        }
    }
}
