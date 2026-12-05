// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 S2Arm contributors
//
// Modified for CastNX (2026):
//   - Adapted S2Arm's `UnifiedTitlebar` pattern for CastNX so macOS 26 Tahoe natively applies
//     its 26pt continuous Liquid Glass concentric window corner radius and 52pt centered traffic-light
//     midline via an `.unified` `NSToolbar`, while hosting CastNX's right-side top-bar controls
//     directly inside the titlebar bar for unobstructed hit-testing and zero double-glass capsules.

import AppKit
import SwiftUI

/// Configures the hosting `NSWindow` with macOS 26 Tahoe's native unified toolbar chrome (giving all four
/// window corners the official 26pt continuous concentric corner radius and centered traffic lights)
/// and mounts trailing SwiftUI controls inside the titlebar superview so mouse events are never swallowed.
public struct UnifiedTitlebarChrome<Trailing: View>: NSViewRepresentable {
    private let trailing: Trailing
    @Binding private var trailingWidth: CGFloat

    public init(trailingWidth: Binding<CGFloat>, @ViewBuilder trailing: () -> Trailing) {
        self._trailingWidth = trailingWidth
        self.trailing = trailing()
    }

    @MainActor
    public final class Coordinator: NSObject, NSToolbarDelegate {
        let host: NSHostingView<AnyView>
        let updateWidth: @MainActor (CGFloat) -> Void
        private var lastMeasuredWidth: CGFloat = 0

        init(_ view: Trailing, updateWidth: @escaping @MainActor (CGFloat) -> Void) {
            self.updateWidth = updateWidth
            self.host = NSHostingView(rootView: AnyView(view.preferredColorScheme(.dark)))
            super.init()
            host.translatesAutoresizingMaskIntoConstraints = false
            host.wantsLayer = true
            host.layer?.backgroundColor = NSColor.clear.cgColor
        }

        func update(_ view: Trailing) {
            host.rootView = AnyView(view.preferredColorScheme(.dark))
            let measured = host.fittingSize.width
            if abs(measured - lastMeasuredWidth) > 1 {
                lastMeasuredWidth = measured
                let cb = updateWidth
                Task { @MainActor in
                    cb(measured)
                }
            }
        }

        public func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [] }
        public func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [] }
    }

    public final class AnchorView: NSView {
        var coordinator: Coordinator?
        private var installedInWindow = false

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            installIfNeeded()
        }

        private func installIfNeeded() {
            guard let window, !installedInWindow else { return }
            installedInWindow = true

            window.styleMask.insert(.fullSizeContentView)
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.backgroundColor = NSColor(srgbRed: 0.043, green: 0.051, blue: 0.071, alpha: 1.0)

            if window.toolbar == nil {
                let toolbar = NSToolbar(identifier: "io.github.wufulin.castnx.titlebar")
                toolbar.delegate = coordinator
                toolbar.displayMode = .iconOnly
                toolbar.allowsUserCustomization = false
                window.toolbar = toolbar
            }
            window.toolbarStyle = .unified
            window.titlebarSeparatorStyle = .none

            // Mount interactive trailing controls directly in the titlebar superview aligned to the traffic lights.
            guard let closeBtn = window.standardWindowButton(.closeButton),
                  let titlebarView = closeBtn.superview,
                  let host = coordinator?.host else {
                return
            }
            if host.superview !== titlebarView {
                host.removeFromSuperview()
                titlebarView.addSubview(host)
                NSLayoutConstraint.activate([
                    host.trailingAnchor.constraint(equalTo: titlebarView.trailingAnchor, constant: -10),
                    host.centerYAnchor.constraint(equalTo: closeBtn.centerYAnchor),
                ])
            }
            // Measure right after layout so the brand area reserves trailing width cleanly.
            DispatchQueue.main.async { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, let coord = self.coordinator else { return }
                    let width = coord.host.fittingSize.width
                    if width > 0 {
                        coord.updateWidth(width)
                    }
                }
            }
        }
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(trailing) { width in
            trailingWidth = width
        }
    }

    public func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.coordinator = context.coordinator
        return view
    }

    public func updateNSView(_ nsView: AnchorView, context: Context) {
        context.coordinator.update(trailing)
    }
}
