import AppKit
import CastNXCore
import CastNXLauncher
import CastNXModel
import SwiftUI

final class CastNXAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ensure `swift run CastNXApp` launches as a foreground desktop app with Dock icon & keyboard focus.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            for window in NSApp.windows {
                window.styleMask.insert(.fullSizeContentView)
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.isMovableByWindowBackground = true
                window.backgroundColor = NSColor(srgbRed: 0.043, green: 0.051, blue: 0.071, alpha: 1.0)
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct CastNXApp: App {
    @NSApplicationDelegateAdaptor(CastNXAppDelegate.self) private var appDelegate
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup(BrandConfig.appName) {
            CastNXRootView(store: store)
                .frame(
                    minWidth: CastNXTheme.Metrics.minWindowWidth,
                    minHeight: CastNXTheme.Metrics.minWindowHeight
                )
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(
            width: CastNXTheme.Metrics.defaultWindowWidth,
            height: CastNXTheme.Metrics.defaultWindowHeight
        )
    }
}
