import UIKit

enum SCShortcut: String {
    case shoot = "dzw.SparkCamera.shoot"
    case edit = "dzw.SparkCamera.edit"
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let home = SCHomeVC()
    private var cover: UIView?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.backgroundColor = SCHomeVC.paper
        window.rootViewController = home
        self.window = window
        if let type = options.shortcutItem?.type { home.shortcut = SCShortcut(rawValue: type) }
        window.makeKeyAndVisible()
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        guard let action = SCShortcut(rawValue: shortcutItem.type) else { completionHandler(false); return }
        completionHandler(home.perform(action))
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        cover?.removeFromSuperview()
        cover = nil
        home.resumePending()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        // Wait for background so a system permission panel never hides the content it explains.
        guard let window, cover == nil, SCCameraSettingsManager.shared.maskAppSwitcher else { return }
        let screen = UIView(frame: window.bounds)
        screen.backgroundColor = SCHomeVC.paper
        screen.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let mark = UIImageView(image: UIImage(named: "Brand"))
        mark.bounds.size = CGSize(width: 96, height: 96)
        mark.center = CGPoint(x: screen.bounds.midX, y: screen.bounds.midY)
        mark.layer.cornerRadius = 22
        mark.clipsToBounds = true
        mark.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
        screen.addSubview(mark)
        window.addSubview(screen)
        cover = screen
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        cover?.removeFromSuperview()
        cover = nil
    }
}
