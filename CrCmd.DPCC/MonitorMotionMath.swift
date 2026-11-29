import Foundation

nonisolated enum MonitorRotationMode: String, CaseIterable, Identifiable {
    case automatic, landscape
    var id: String { rawValue }
    var title: String { self == .automatic ? "跟随手机" : "保持横屏" }
}

nonisolated enum MonitorScreenOrientation: Equatable, Sendable {
    case portrait, portraitUpsideDown, landscapeLeft, landscapeRight
    var isLandscape: Bool { self == .landscapeLeft || self == .landscapeRight }
    var referenceRoll: Double {
        switch self {
        case .portrait: 0
        case .portraitUpsideDown: 180
        case .landscapeLeft: 90
        case .landscapeRight: -90
        }
    }
}

nonisolated struct PhoneGravity: Equatable, Sendable {
    let x: Double
    let y: Double
    let z: Double
    var isValid: Bool { x.isFinite && y.isFinite && z.isFinite && (0.5...1.5).contains(sqrt(x*x + y*y + z*z)) }
    var screenProjection: Double { hypot(x, y) }
}

nonisolated enum MonitorMotionMath {
    static func target(for gravity: PhoneGravity, mode: MonitorRotationMode, allowsUpsideDown: Bool) -> MonitorScreenOrientation? {
        guard gravity.isValid, gravity.screenProjection >= 0.55 else { return nil }
        // Dead zones around the diagonals prevent orientation chatter. Ignore
        // face-up/down poses rather than spinning based on tiny noisy X/Y values.
        if abs(gravity.x) >= 0.65, abs(gravity.x) > abs(gravity.y) * 1.25 {
            // Interface landscape names are opposite UIDevice landscape names.
            return gravity.x > 0 ? .landscapeLeft : .landscapeRight
        }
        guard mode == .automatic, abs(gravity.y) >= 0.65, abs(gravity.y) > abs(gravity.x) * 1.25 else { return nil }
        if gravity.y < 0 { return .portrait }
        return allowsUpsideDown ? .portraitUpsideDown : nil
    }

    static func normalizedDegrees(_ value: Double) -> Double {
        var result = value.truncatingRemainder(dividingBy: 360)
        if result > 180 { result -= 360 }
        if result <= -180 { result += 360 }
        return result
    }
}

nonisolated struct MonitorRotationDebouncer {
    private var candidate: MonitorScreenOrientation?
    private var beganAt: TimeInterval = 0
    mutating func reset() { candidate = nil; beganAt = 0 }
    mutating func update(_ next: MonitorScreenOrientation?, at time: TimeInterval) -> MonitorScreenOrientation? {
        guard let next else { reset(); return nil }
        if next != candidate { candidate = next; beganAt = time; return nil }
        return time - beganAt >= 0.28 ? next : nil
    }
}

nonisolated struct PhoneLevelReading: Equatable, Sendable {
    let rollDegrees: Double?
    let pitchDegrees: Double
    var isLevel: Bool { rollDegrees.map { abs($0) <= 1 } ?? false }

    init?(gravity: PhoneGravity, orientation: MonitorScreenOrientation) {
        guard gravity.isValid else { return nil }
        pitchDegrees = atan2(-gravity.z, gravity.screenProjection) * 180 / .pi
        if gravity.screenProjection < 0.25 { rollDegrees = nil }
        else {
            let naturalRoll = atan2(gravity.x, -gravity.y) * 180 / .pi
            rollDegrees = MonitorMotionMath.normalizedDegrees(naturalRoll - orientation.referenceRoll)
        }
    }
}
