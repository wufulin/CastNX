// SPDX-License-Identifier: MIT
// Copyright (c) 2026 CastNX Contributors

import AppKit
import SwiftUI

/// Configures the hosting macOS `NSWindow` with an empty `.unified` `NSToolbar` (so macOS 26 Tahoe
/// applies its native 26pt concentric corner radius and 52pt traffic-light midline) and mounts
/// CastNX's trailing top-bar controls via Apple's official `NSTitlebarAccessoryViewController`.
public struct UnifiedTitlebarChrome<Trailing: View>: NSViewRepresentable {
    private let trailing: Trailing
    @Binding private var trailingWidth: CGFloat

    public init(trailingWidth: Binding<CGFloat>, @ViewBuilder trailing: () -> Trailing) {
        self._trailingWidth = trailingWidth
        self.trailing = trailing()
    }

    @MainActor
    public final class Coordinator: NSObject, NSToolbarDelegate {
        let accessoryController: NSTitlebarAccessoryViewController
        let hostingView: NSHostingView<AnyView>
        private let onWidthChange: @MainActor (CGFloat) -> Void
        private var lastReportedWidth: CGFloat = 0
        weak var attachedWindow: NSWindow?

        init(content: Trailing, onWidthChange: @escaping @MainActor (CGFloat) -> Void) {
            self.onWidthChange = onWidthChange
            let wrapped = AnyView(
                content
                    .padding(.trailing, 10)
                    .frame(height: CastNXTheme.Metrics.topBarHeight, alignment: .trailing)
                    .preferredColorScheme(.dark)
            )
            let host = NSHostingView(rootView: wrapped)
            host.wantsLayer = true
            host.layer?.backgroundColor = NSColor.clear.cgColor
            self.hostingView = host

            let vc = NSTitlebarAccessoryViewController()
            vc.layoutAttribute = .right
            vc.view = host
            self.accessoryController = vc
            super.init()
        }

        func attach(to window: NSWindow) {
            guard attachedWindow !== window else { return }
            attachedWindow = window

            window.styleMask.insert(.fullSizeContentView)
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.backgroundColor = NSColor(srgbRed: 0.043, green: 0.051, blue: 0.071, alpha: 1.0)

            if window.toolbar == nil {
                let toolbar = NSToolbar(identifier: "io.github.wufulin.castnx.unifiedTitlebar")
                toolbar.delegate = self
                toolbar.displayMode = .iconOnly
                toolbar.allowsUserCustomization = false
                toolbar.showsBaselineSeparator = false
                window.toolbar = toolbar
            }
            window.toolbarStyle = .unified
            window.titlebarSeparatorStyle = .none

            if !window.titlebarAccessoryViewControllers.contains(where: { $0 === accessoryController }) {
                window.addTitlebarAccessoryViewController(accessoryController)
            }
            syncWidth()
        }

        func update(content: Trailing) {
            hostingView.rootView = AnyView(
                content
                    .padding(.trailing, 10)
                    .frame(height: CastNXTheme.Metrics.topBarHeight, alignment: .trailing)
                    .preferredColorScheme(.dark)
            )
            syncWidth()
        }

        private func syncWidth() {
            let fitting = hostingView.fittingSize
            let measured = max(0, fitting.width)
            hostingView.setFrameSize(NSSize(width: measured, height: CastNXTheme.Metrics.topBarHeight))
            if abs(measured - lastReportedWidth) > 1 {
                lastReportedWidth = measured
                let callback = onWidthChange
                Task { @MainActor in
                    callback(measured)
                }
            }
        }

        public func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [] }
        public func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [] }
    }

    public final class WindowProbeView: NSView {
        var onWindowAttach: ((NSWindow) -> Void)?

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window {
                onWindowAttach?(window)
            }
        }
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(content: trailing) { width in
            trailingWidth = width
        }
    }

    public func makeNSView(context: Context) -> WindowProbeView {
        let probe = WindowProbeView()
        let coordinator = context.coordinator
        probe.onWindowAttach = { window in
            Task { @MainActor in
                coordinator.attach(to: window)
            }
        }
        return probe
    }

    public func updateNSView(_ nsView: WindowProbeView, context: Context) {
        context.coordinator.update(content: trailing)
        if let window = nsView.window {
            context.coordinator.attach(to: window)
        }
    }
}
