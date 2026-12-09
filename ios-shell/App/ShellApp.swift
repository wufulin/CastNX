// Karto iOS 26+ Shared Shell UIKit/SceneDelegate entry point.
// Owns the primary UIWindow so dm_glue_present_game() can swap rootViewController to DmRootVC cleanly.
import SwiftUI
import UIKit

@main
final class ShellAppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        karto_shell_init()
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let cfg = UISceneConfiguration(name: "Default", sessionRole: connectingSceneSession.role)
        cfg.delegateClass = ShellSceneDelegate.self
        return cfg
    }
}

final class ShellSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let catalogue = ShellCatalogue()

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let win = UIWindow(windowScene: windowScene)
        let rootView = ShellLibraryView(catalogue: catalogue) { [weak win] in win }
        win.rootViewController = UIHostingController(rootView: rootView)
        win.backgroundColor = UIColor(red: 0x0B / 255.0, green: 0x0D / 255.0, blue: 0x12 / 255.0, alpha: 1.0)
        win.makeKeyAndVisible()
        self.window = win

        if let url = connectionOptions.urlContexts.first?.url {
            handleDeepLink(url)
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        if let url = URLContexts.first?.url {
            handleDeepLink(url)
        }
    }

    func sceneWillResignActive(_ scene: UIScene) {
        karto_shell_focus_event(0)
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        karto_shell_focus_event(1)
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        karto_shell_focus_event(2)
        if karto_shell_game_running() == 0 {
            Task { @MainActor in catalogue.refresh() }
        }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        karto_shell_focus_event(3)
    }

    private func handleDeepLink(_ url: URL) {
        // karto://play/<16-hex-title-id>
        guard url.scheme?.lowercased() == "karto",
              url.host?.lowercased() == "play" else { return }
        let tid = url.pathComponents.last?.uppercased() ?? ""
        guard tid.count == 16, karto_shell_game_running() == 0 else { return }
        Task { @MainActor in
            catalogue.refresh()
            if let item = catalogue.games.first(where: { $0.id == tid && $0.isPlayable }) {
                catalogue.launch(item, window: window)
            }
        }
    }
}
