import Foundation

extension PhotoPipelineTests {
    static func testMonitorMotion() throws {
        let portrait = PhoneGravity(x: 0, y: -1, z: 0)
        let left = PhoneGravity(x: 1, y: 0, z: 0)
        let right = PhoneGravity(x: -1, y: 0, z: 0)
        let upside = PhoneGravity(x: 0, y: 1, z: 0)
        try check(MonitorMotionMath.target(for: portrait, mode: .automatic, allowsUpsideDown: false) == .portrait,
                  "automatic mode permits portrait")
        try check(MonitorMotionMath.target(for: left, mode: .automatic, allowsUpsideDown: false) == .landscapeLeft
                  && MonitorMotionMath.target(for: right, mode: .automatic, allowsUpsideDown: false) == .landscapeRight,
                  "opposite landscape poses request different exact interface orientations")
        try check(MonitorMotionMath.target(for: portrait, mode: .landscape, allowsUpsideDown: false) == nil,
                  "landscape preference does not request portrait")
        try check(MonitorMotionMath.target(for: right, mode: .landscape, allowsUpsideDown: false) == .landscapeRight,
                  "landscape preference still permits left/right flipping")
        try check(MonitorMotionMath.target(for: upside, mode: .automatic, allowsUpsideDown: false) == nil
                  && MonitorMotionMath.target(for: upside, mode: .automatic, allowsUpsideDown: true) == .portraitUpsideDown,
                  "upside-down portrait is requested only on devices whose policy allows it")
        let diagonal = PhoneGravity(x: sqrt(0.5), y: -sqrt(0.5), z: 0)
        let flat = PhoneGravity(x: 0.01, y: -0.02, z: -sqrt(1 - 0.0005))
        try check(MonitorMotionMath.target(for: diagonal, mode: .automatic, allowsUpsideDown: false) == nil
                  && MonitorMotionMath.target(for: flat, mode: .automatic, allowsUpsideDown: false) == nil,
                  "diagonal dead zone and near-flat poses do not issue unstable requests")
        try check(MonitorMotionMath.target(for: PhoneGravity(x: .nan, y: 0, z: 1), mode: .automatic, allowsUpsideDown: false) == nil,
                  "invalid sensor values are ignored")

        var debounce = MonitorRotationDebouncer()
        try check(debounce.update(.landscapeLeft, at: 10) == nil
                  && debounce.update(.landscapeLeft, at: 10.1) == nil
                  && debounce.update(.landscapeLeft, at: 10.4) == .landscapeLeft,
                  "a sensor direction must remain stable before requesting geometry")
        _ = debounce.update(nil, at: 10.5)
        try check(debounce.update(.landscapeRight, at: 10.6) == nil
                  && debounce.update(.landscapeRight, at: 10.95) == .landscapeRight,
                  "opposite orientation is independently debounced after a neutral pose")

        for (gravity, orientation) in [(portrait, MonitorScreenOrientation.portrait), (left, .landscapeLeft),
                                       (right, .landscapeRight), (upside, .portraitUpsideDown)] {
            let reading = PhoneLevelReading(gravity: gravity, orientation: orientation)!
            try check(reading.isLevel && abs(reading.rollDegrees!) < 0.001, "level is expressed in the ACTUAL interface orientation")
        }
        let radians = 10.0 * Double.pi / 180
        let tilted = PhoneLevelReading(gravity: PhoneGravity(x: sin(radians), y: -cos(radians), z: 0), orientation: .portrait)!
        try check(abs(tilted.rollDegrees! - 10) < 0.001 && !tilted.isLevel, "tilted phone roll is measured in degrees")
        let pitched = PhoneLevelReading(gravity: PhoneGravity(x: 0, y: -cos(radians), z: -sin(radians)), orientation: .portrait)!
        try check(abs(pitched.pitchDegrees - 10) < 0.001 && pitched.isLevel, "pitch is distinct from horizontal roll")
        try check(PhoneLevelReading(gravity: flat, orientation: .landscapeLeft)?.rollDegrees == nil,
                  "a flat phone is not falsely reported as level to the camera image")
        try check(PhoneLevelReading(gravity: PhoneGravity(x: 0, y: 0, z: 0), orientation: .portrait) == nil,
                  "missing gravity is not treated as a level reading")
        print("PASS: portrait/landscape gravity mapping, 180-degree flip, orientation debounce, flat-pose rejection and interface-relative phone level")
    }
}
