import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Library.shared.installBundledSamplesIfNeeded()
        Library.shared.reload()
        return true
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.overrideUserInterfaceStyle = .dark
        window.backgroundColor = .black
        window.rootViewController = LauncherController()
        window.makeKeyAndVisible()
        self.window = window

        // Cold start from a launch link or a shared file: wait until the launcher is on screen.
        let contexts = connectionOptions.urlContexts
        if !contexts.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.handle(contexts) }
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        handle(URLContexts)
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        // Picks up folders dropped into Files › On My iPhone › Kite while we were away.
        Library.shared.reload()
    }

    private func handle(_ contexts: Set<UIOpenURLContext>) {
        for context in contexts {
            let url = context.url
            if url.scheme?.lowercased() == "kitelauncher" {
                // kitelauncher://open/<app id>
                LauncherController.current?.launch(id: url.lastPathComponent)
            } else if url.isFileURL {
                Library.shared.importAndReport(url)
            }
        }
    }
}
