import Foundation
import SwiftUI
import ImageIO
import UniformTypeIdentifiers

/// Visual QA of the actual shared overlay at phone portrait/landscape widths.
/// This executable does not create a camera session or touch a photo library.
@main struct CameraTelemetryRender {
    @MainActor static func main() async throws {
        func property(_ code: UInt16, _ current: Int64, type: UInt16 = 4) -> SonyPropertyRecord {
            SonyPropertyRecord(code: code, type: type, getSet: 0, enabled: 2, current: current, form: 0, choices: [])
        }
        let telemetry = CameraTelemetry(records: [
            property(0x5007, 280), property(0xD20D, 0x0001007D, type: 6),
            property(0xD21E, 0x00FFFFFF, type: 6), property(0x5010, -700, type: 3),
            property(0x5005, 0x8012), property(0xD20F, 5600, type: 6),
            property(0x500E, 1), property(0xD218, 72, type: 2),
        ])
        let folder = URL(fileURLWithPath: "build/telemetry-previews", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, width, waiting) in [("landscape", CGFloat(736), false), ("portrait", CGFloat(351), false), ("waiting", CGFloat(351), true)] {
            let content = ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(red: 0.1, green: 0.25, blue: 0.3), Color(red: 0.28, green: 0.2, blue: 0.15)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                CameraParameterPanel(telemetry: waiting ? CameraTelemetry() : telemetry,
                                     filterTitle: "经典正片", intensity: 0.85,
                                     status: waiting ? "等待读取参数" : nil, compact: name == "landscape")
                    .padding(12)
            }
            .frame(width: width, height: 160)
            .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            guard let image = renderer.cgImage,
                  let destination = CGImageDestinationCreateWithURL(folder.appendingPathComponent(name + ".png") as CFURL,
                                                                    UTType.png.identifier as CFString, 1, nil) else {
                throw PhotoPipelineError.message("Could not render camera parameter overlay")
            }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw PhotoPipelineError.message("Could not save overlay rendering") }
            print("Rendered camera parameter overlay:", name, image.width, image.height)
        }
        let tilt = 10.0 * Double.pi / 180
        let levels: [(String, PhoneGravity, MonitorScreenOrientation)] = [
            ("level-left", PhoneGravity(x: 1, y: 0, z: 0), .landscapeLeft),
            ("level-right", PhoneGravity(x: -1, y: 0, z: 0), .landscapeRight),
            ("level-portrait", PhoneGravity(x: sin(tilt), y: -cos(tilt), z: 0), .portrait),
            ("level-flat", PhoneGravity(x: 0, y: 0, z: -1), .portrait),
        ]
        for (name, gravity, orientation) in levels {
            let content = ZStack {
                Color(red: 0.1, green: 0.22, blue: 0.26)
                PhoneLevelOverlay(reading: PhoneLevelReading(gravity: gravity, orientation: orientation))
            }.frame(width: 351, height: 160).environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            guard let image = renderer.cgImage,
                  let destination = CGImageDestinationCreateWithURL(folder.appendingPathComponent(name + ".png") as CFURL,
                                                                    UTType.png.identifier as CFString, 1, nil) else {
                throw PhotoPipelineError.message("Could not render phone level")
            }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw PhotoPipelineError.message("Could not save phone level") }
            print("Rendered phone level:", name, image.width, image.height)
        }
        let combined = ZStack(alignment: .topLeading) {
            Color(red: 0.1, green: 0.22, blue: 0.26)
            HStack(alignment: .top, spacing: 8) {
                CameraParameterPanel(telemetry: telemetry, filterTitle: "经典正片", intensity: 0.85, compact: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                PhoneLevelOverlay(reading: PhoneLevelReading(gravity: PhoneGravity(x: 1, y: 0, z: 0), orientation: .landscapeLeft), compact: true)
            }.padding(10)
        }.frame(width: 640, height: 160).environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: combined)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let destination = CGImageDestinationCreateWithURL(folder.appendingPathComponent("landscape-with-level.png") as CFURL,
                                                                UTType.png.identifier as CFString, 1, nil) else {
            throw PhotoPipelineError.message("Could not render combined monitor controls")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw PhotoPipelineError.message("Could not save combined monitor controls") }
        print("Rendered phone level: combined landscape", image.width, image.height)
        try await AutoToneVisualQA.run()
        try await PortraitVisualQA.run()
    }
}
