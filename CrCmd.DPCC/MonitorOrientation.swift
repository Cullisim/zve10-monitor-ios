import SwiftUI
import UIKit

/// Restrict only the scene displaying the monitor. Other windows keep their
/// normal rotation behavior, and the restriction is removed on dismissal.
@MainActor
enum MonitorOrientationPolicy {
    private static var landscapeScenes: Set<ObjectIdentifier> = []

    static func setLandscape(_ enabled: Bool, for scene: UIWindowScene) {
        let identifier = ObjectIdentifier(scene)
        if enabled {
            landscapeScenes.insert(identifier)
        } else {
            landscapeScenes.remove(identifier)
        }
    }

    static func isLandscape(for scene: UIWindowScene) -> Bool {
        landscapeScenes.contains(ObjectIdentifier(scene))
    }

    static func supportedOrientations(for window: UIWindow?) -> UIInterfaceOrientationMask {
        if let scene = window?.windowScene, isLandscape(for: scene) {
            return .landscape
        }
        return window?.traitCollection.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }

    static func invalidateControllers(in scene: UIWindowScene) {
        for window in scene.windows {
            var controller = window.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = current.presentedViewController
            }
        }
    }
}

final class MonitorAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        MonitorOrientationPolicy.supportedOrientations(for: window)
    }
}

/// Resolve the actual window from this view instead of choosing a potentially
/// unrelated scene from UIApplication.shared.connectedScenes.
struct MonitorLandscapeOrientation: UIViewControllerRepresentable {
    let isSceneActive: Bool
    let onError: (String) -> Void

    func makeUIViewController(context: Context) -> RotationController {
        RotationController()
    }

    func updateUIViewController(_ controller: RotationController, context: Context) {
        controller.onError = onError
        controller.setSceneActive(isSceneActive)
    }

    static func dismantleUIViewController(_ controller: RotationController, coordinator: ()) {
        controller.restoreOrientation()
    }

    final class RotationController: UIViewController {
        var onError: ((String) -> Void)?
        private weak var monitorScene: UIWindowScene?
        private var previousOrientation: UIInterfaceOrientation = .portrait
        private var hasEnteredMonitor = false
        private var hasRequestedRotation = false
        private var isSceneActive = false
        private var isVisible = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            isVisible = true
            requestLandscapeIfNeeded()
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            isVisible = false
        }

        func setSceneActive(_ active: Bool) {
            isSceneActive = active
            if !active {
                hasRequestedRotation = false
            }
            requestLandscapeIfNeeded()
        }

        private func requestLandscapeIfNeeded() {
            guard isSceneActive, isVisible, !hasRequestedRotation,
                  let scene = view.window?.windowScene else { return }
            if !hasEnteredMonitor {
                previousOrientation = scene.interfaceOrientation
                monitorScene = scene
                hasEnteredMonitor = true
            }
            hasRequestedRotation = true
            MonitorOrientationPolicy.setLandscape(true, for: scene)
            MonitorOrientationPolicy.invalidateControllers(in: scene)
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { [weak self] error in
                self?.onError?(error.localizedDescription)
            }
        }

        func restoreOrientation() {
            guard hasEnteredMonitor, let scene = monitorScene else { return }
            hasEnteredMonitor = false
            MonitorOrientationPolicy.setLandscape(false, for: scene)

            let restoredMask: UIInterfaceOrientationMask
            switch previousOrientation {
            case .landscapeLeft: restoredMask = .landscapeLeft
            case .landscapeRight: restoredMask = .landscapeRight
            case .portraitUpsideDown where scene.traitCollection.userInterfaceIdiom == .pad:
                restoredMask = .portraitUpsideDown
            default: restoredMask = .portrait
            }
            // Let SwiftUI remove its full-screen presentation before restoring
            // the previous geometry. A newly opened monitor takes precedence.
            DispatchQueue.main.async {
                guard !MonitorOrientationPolicy.isLandscape(for: scene) else { return }
                MonitorOrientationPolicy.invalidateControllers(in: scene)
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: restoredMask)) { error in
                    print("Could not restore monitor orientation: \(error.localizedDescription)")
                }
            }
        }
    }
}
