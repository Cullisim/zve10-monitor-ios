import SwiftUI
import UIKit

extension MonitorScreenOrientation {
    init?(_ native: UIInterfaceOrientation) {
        switch native {
        case .portrait: self = .portrait
        case .portraitUpsideDown: self = .portraitUpsideDown
        case .landscapeLeft: self = .landscapeLeft
        case .landscapeRight: self = .landscapeRight
        default: return nil
        }
    }
    var mask: UIInterfaceOrientationMask {
        switch self {
        case .portrait: .portrait
        case .portraitUpsideDown: .portraitUpsideDown
        case .landscapeLeft: .landscapeLeft
        case .landscapeRight: .landscapeRight
        }
    }
}

/// Each monitor owns only its own scene policy. A dismissed monitor cannot
/// remove the policy or restore geometry over a newly opened monitor.
@MainActor enum MonitorOrientationPolicy {
    private struct Registration {
        let owner: UUID
        let mask: UIInterfaceOrientationMask
    }
    private static var registrations: [ObjectIdentifier: Registration] = [:]
    static func mask(mode: MonitorRotationMode, isPad: Bool) -> UIInterfaceOrientationMask {
        mode == .landscape ? .landscape : (isPad ? .all : .allButUpsideDown)
    }
    static func register(_ mode: MonitorRotationMode, scene: UIWindowScene, owner: UUID) {
        registrations[ObjectIdentifier(scene)] = Registration(owner: owner, mask: mask(mode: mode, isPad: scene.traitCollection.userInterfaceIdiom == .pad))
    }
    static func update(_ mode: MonitorRotationMode, scene: UIWindowScene, owner: UUID) {
        guard registrations[ObjectIdentifier(scene)]?.owner == owner else { return }
        register(mode, scene: scene, owner: owner)
    }
    static func release(scene: UIWindowScene, owner: UUID) -> Bool {
        guard registrations[ObjectIdentifier(scene)]?.owner == owner else { return false }
        registrations.removeValue(forKey: ObjectIdentifier(scene))
        return true
    }
    static func hasMonitor(_ scene: UIWindowScene) -> Bool { registrations[ObjectIdentifier(scene)] != nil }
    static func owns(_ scene: UIWindowScene, owner: UUID) -> Bool { registrations[ObjectIdentifier(scene)]?.owner == owner }
    static func supportedOrientations(for window: UIWindow?) -> UIInterfaceOrientationMask {
        if let scene = window?.windowScene, let registration = registrations[ObjectIdentifier(scene)] { return registration.mask }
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
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        MonitorOrientationPolicy.supportedOrientations(for: window)
    }
}

struct MonitorOrientationDriver: UIViewControllerRepresentable {
    let isSceneActive: Bool
    let mode: MonitorRotationMode
    let gravity: PhoneGravity?
    let onOrientation: (MonitorScreenOrientation) -> Void
    let onError: (String?) -> Void

    func makeUIViewController(context: Context) -> RotationController { RotationController() }
    func updateUIViewController(_ controller: RotationController, context: Context) {
        controller.onOrientation = onOrientation
        controller.onError = onError
        controller.configure(active: isSceneActive, mode: mode, gravity: gravity)
    }
    static func dismantleUIViewController(_ controller: RotationController, coordinator: ()) { controller.restoreOrientation() }

    final class RotationController: UIViewController {
        var onOrientation: ((MonitorScreenOrientation) -> Void)?
        var onError: ((String?) -> Void)?
        private let owner = UUID()
        private weak var monitorScene: UIWindowScene?
        private var previous: MonitorScreenOrientation = .portrait
        private var mode = MonitorRotationMode.automatic
        private var gravity: PhoneGravity?
        private var active = false
        private var visible = false
        private var entered = false
        private var lastRequested: MonitorScreenOrientation?
        private var lastReported: MonitorScreenOrientation?
        private var lastError: String?
        private var debouncer = MonitorRotationDebouncer()
        private var deviceObserver: NSObjectProtocol?
        private var geometryObserver: NSKeyValueObservation?

        override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
            MonitorOrientationPolicy.mask(mode: mode, isPad: traitCollection.userInterfaceIdiom == .pad)
        }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            visible = true
            if deviceObserver == nil {
                UIDevice.current.beginGeneratingDeviceOrientationNotifications()
                deviceObserver = NotificationCenter.default.addObserver(forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in self?.updateRotation(useDeviceNotification: true) }
                }
            }
            updateRotation()
        }
        override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); visible = false }
        override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
            super.viewWillTransition(to: size, with: coordinator)
            coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.reportActualOrientation() }
        }
        func configure(active: Bool, mode: MonitorRotationMode, gravity: PhoneGravity?) {
            let changed = self.mode != mode
            let resumed = !self.active && active
            self.active = active
            self.mode = mode
            self.gravity = gravity
            if changed || resumed { lastRequested = nil; debouncer.reset(); publishError(nil) }
            if changed, entered, let scene = monitorScene {
                MonitorOrientationPolicy.update(mode, scene: scene, owner: owner)
                MonitorOrientationPolicy.invalidateControllers(in: scene)
            }
            updateRotation()
        }
        private func deviceTarget() -> MonitorScreenOrientation? {
            switch UIDevice.current.orientation {
            case .portrait: return mode == .automatic ? .portrait : nil
            case .portraitUpsideDown: return mode == .automatic && traitCollection.userInterfaceIdiom == .pad ? .portraitUpsideDown : nil
            case .landscapeLeft: return .landscapeRight
            case .landscapeRight: return .landscapeLeft
            default: return nil
            }
        }
        private func updateRotation(useDeviceNotification: Bool = false) {
            guard active, visible, let scene = view.window?.windowScene else { return }
            if !entered {
                previous = MonitorScreenOrientation(scene.effectiveGeometry.interfaceOrientation) ?? .portrait
                monitorScene = scene
                entered = true
                MonitorOrientationPolicy.register(mode, scene: scene, owner: owner)
                MonitorOrientationPolicy.invalidateControllers(in: scene)
                geometryObserver = scene.observe(\.effectiveGeometry, options: [.new]) { [weak self] _, _ in
                    Task { @MainActor [weak self] in self?.reportActualOrientation() }
                }
            }
            guard MonitorOrientationPolicy.owns(scene, owner: owner) else { return }
            reportActualOrientation()
            let current = MonitorScreenOrientation(scene.effectiveGeometry.interfaceOrientation)
            var target: MonitorScreenOrientation?
            if let gravity {
                target = debouncer.update(MonitorMotionMath.target(for: gravity, mode: mode,
                                           allowsUpsideDown: traitCollection.userInterfaceIdiom == .pad),
                                          at: ProcessInfo.processInfo.systemUptime)
            } else if useDeviceNotification || lastRequested == nil { target = deviceTarget() }
            if mode == .landscape, current?.isLandscape != true, target == nil { target = .landscapeRight }
            guard let target else { return }
            if target == current {
                // Returning to the displayed direction permits a fresh attempt
                // after a previously denied rotation, without retrying at 20 Hz.
                lastRequested = nil
                publishError(nil)
                return
            }
            guard target != lastRequested else { return }
            lastRequested = target
            MonitorOrientationPolicy.invalidateControllers(in: scene)
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: target.mask)) { [weak self] error in
                guard let self, self.entered, self.lastRequested == target else { return }
                self.publishError(error.localizedDescription)
            }
        }
        private func reportActualOrientation() {
            guard entered, let scene = monitorScene, MonitorOrientationPolicy.owns(scene, owner: owner),
                  let value = MonitorScreenOrientation(scene.effectiveGeometry.interfaceOrientation) else { return }
            if value == lastRequested { lastRequested = nil; publishError(nil) }
            guard value != lastReported else { return }
            lastReported = value
            DispatchQueue.main.async { [weak self] in
                guard let self, self.entered, self.lastReported == value else { return }
                self.onOrientation?(value)
            }
        }
        private func publishError(_ message: String?) {
            guard message != lastError else { return }
            lastError = message
            DispatchQueue.main.async { [weak self] in
                guard let self, self.entered, self.lastError == message else { return }
                self.onError?(message)
            }
        }
        func restoreOrientation() {
            if let deviceObserver {
                NotificationCenter.default.removeObserver(deviceObserver)
                self.deviceObserver = nil
                UIDevice.current.endGeneratingDeviceOrientationNotifications()
            }
            geometryObserver?.invalidate()
            geometryObserver = nil
            guard entered, let scene = monitorScene else { return }
            entered = false
            guard MonitorOrientationPolicy.release(scene: scene, owner: owner) else { return }
            DispatchQueue.main.async {
                guard !MonitorOrientationPolicy.hasMonitor(scene) else { return }
                MonitorOrientationPolicy.invalidateControllers(in: scene)
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: self.previous.mask)) { error in
                    print("Could not restore monitor orientation: \(error.localizedDescription)")
                }
            }
        }
    }
}
