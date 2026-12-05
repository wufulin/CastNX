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
                .frame(minWidth: 960, minHeight: 620)
        }
    }
}
