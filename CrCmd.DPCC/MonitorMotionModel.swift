import Foundation
import Combine
import CoreMotion

@MainActor final class MonitorMotionModel: ObservableObject {
    @Published private(set) var gravity: PhoneGravity?
    @Published private(set) var error: String?
    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "ZVE10Monitor.phone-motion"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()
    private var generation = UUID()
    private var running = false

    func start() {
        guard !running else { return }
        guard manager.isDeviceMotionAvailable else { error = "手机水平仪不可用"; return }
        generation = UUID()
        let token = generation
        running = true
        error = nil
        manager.deviceMotionUpdateInterval = 1.0 / 20.0
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, failure in
            let vector = motion.map { PhoneGravity(x: $0.gravity.x, y: $0.gravity.y, z: $0.gravity.z) }
            let message = failure?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self, self.running, self.generation == token else { return }
                if let message { self.error = message; self.gravity = nil }
                else if let vector, vector.isValid { self.gravity = vector; self.error = nil }
            }
        }
    }

    func stop() {
        generation = UUID()
        running = false
        manager.stopDeviceMotionUpdates()
        gravity = nil
    }
}
