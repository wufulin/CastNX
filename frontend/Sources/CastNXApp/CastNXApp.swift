import CastNXCore
import CastNXLauncher
import CastNXModel
import SwiftUI

@main
struct CastNXApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup(BrandConfig.appName) {
            CastNXRootView(store: store)
                .frame(
                    minWidth: CastNXTheme.Metrics.minWindowWidth,
                    minHeight: CastNXTheme.Metrics.minWindowHeight
                )
        }
        .defaultSize(
            width: CastNXTheme.Metrics.defaultWindowWidth,
            height: CastNXTheme.Metrics.defaultWindowHeight
        )
    }
}
