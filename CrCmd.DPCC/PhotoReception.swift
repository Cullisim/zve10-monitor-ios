import Foundation

nonisolated struct SonyRemoteDeviceInfo: Sendable {
    let version: UInt16
    let properties: [UInt16]
    let controls: [UInt16]

    init(data: Data) throws {
        var reader = PhotoByteReader(data)
        version = try reader.u16()
        func codes(_ reader: inout PhotoByteReader) throws -> [UInt16] {
            let count = Int(try reader.u32())
            guard count <= 16384, count <= reader.remaining / 2 else { throw PhotoPipelineError.message("相机能力列表不完整") }
            return try (0..<count).map { _ in try reader.u16() }
        }
        properties = try codes(&reader)
        controls = try codes(&reader)
    }
}

/// Exact JPEG sizes from the original ZV-E10 help guide. A 2M transfer is never
/// accepted just because its PTP object dimensions agree with its own JPEG.
nonisolated struct PhotoResolutionRequirement: Sendable {
    let sizes: [[Int]]
    func accepts(width: Int, height: Int) -> Bool { sizes.contains([width, height].sorted()) }
    static func zve10(imageSize: Int64? = nil, aspect: Int64? = nil) -> PhotoResolutionRequirement {
        let byAspect = [
            1: [[6000, 4000], [4240, 2832], [3008, 2000]],
            2: [[6000, 3376], [4240, 2400], [3008, 1688]],
            3: [[5328, 4000], [3776, 2832], [2656, 2000]],
            4: [[4000, 4000], [2832, 2832], [2000, 2000]],
        ]
        var sizes = aspect.flatMap { byAspect[Int($0)] } ?? byAspect.keys.sorted().flatMap { byAspect[$0]! }
        if let imageSize, (1...3).contains(imageSize), let aspect, let rows = byAspect[Int(aspect)] {
            sizes = [rows[Int(imageSize) - 1]]
        }
        return PhotoResolutionRequirement(sizes: sizes.map { $0.sorted() })
    }
}

@MainActor protocol SonyPhotoSetupTransport: AnyObject {
    var photoProtocolVersion: UInt16 { get }
    func readPhotoSetupProperties() async throws -> [SonyPropertyRecord]
    func writePhotoSetupProperty(_ property: SonyPropertyRecord, value: Int64) async throws
}

@MainActor enum SonyPhotoSetup {
    struct Report {
        let sizeConfirmed: Bool
        let diagnostics: String
    }

    static let destination: UInt16 = 0xD222
    static let transferSize: UInt16 = 0xD268
    static let transferFormat: UInt16 = 0xD269

    static func describe(_ records: [SonyPropertyRecord], version: UInt16) -> String {
        var lines = ["Sony protocol: \(version)"]
        for (code, name) in [(destination, "保存目的地"), (transferSize, "传输尺寸"),
                             (transferFormat, "RAW+J传输类型"), (0xD203, "照片尺寸"),
                             (0xD211, "宽高比"), (0xD253, "文件格式"), (0xD215, "待传照片")] {
            if let value = records.first(where: { $0.code == code }) {
                lines.append(String(format: "%04X", code) + " \(name): value=\(value.current), enabled=\(value.enabled), getSet=\(value.getSet), choices=\(value.choices)")
            } else { lines.append(String(format: "%04X", code) + " \(name): 相机未上报") }
        }
        return lines.joined(separator: "\n")
    }

    static func prepare(_ transport: any SonyPhotoSetupTransport,
                        pause: () async throws -> Void = { try await Task.sleep(for: .milliseconds(180)) }) async throws -> Report {
        var records = try await transport.readPhotoSetupProperties()
        // Destination enables the dependent size/RAW+JPEG controls. Refresh
        // after EACH write rather than waiting for a DevicePropChanged event.
        for (code, desired, title) in [(destination, Int64(0x11), "保存目的地：电脑+拍摄装置"),
                                       (transferSize, Int64(1), "电脑保存影像尺寸：原始"),
                                       (transferFormat, Int64(2), "RAW+J电脑保存影像：仅JPEG")] {
            guard let property = records.first(where: { $0.code == code }) else {
                if code != destination { continue }
                throw PhotoPipelineError.message("相机未上报保存目的地（D222），无法自动确认；可在诊断页按相机现有设置试拍")
            }
            if property.current == desired { continue }
            // Disabled RAW+J is normal for JPEG-only shooting; don't block it.
            if code == transferFormat,
               property.current == 0 || records.first(where: { $0.code == 0xD253 })?.current == 3 { continue }
            guard property.isWritable(protocolVersion: transport.photoProtocolVersion), property.allows(desired) else {
                throw PhotoPipelineError.message("无法自动设置\(title)；相机当前值=\(property.current)，可写=\(property.isWritable(protocolVersion: transport.photoProtocolVersion))（\(String(format: "%04X", code))）")
            }
            var writeError: Error?
            do { try await transport.writePhotoSetupProperty(property, value: desired) }
            catch { writeError = error }
            var matched = false
            for attempt in 0..<5 {
                if attempt > 0 { try await pause() }
                records = try await transport.readPhotoSetupProperties()
                if records.first(where: { $0.code == code })?.current == desired { matched = true; break }
                if writeError != nil { break }
            }
            guard matched else {
                let actual = records.first(where: { $0.code == code }).map { String($0.current) } ?? "未上报"
                let reason = writeError.map { "；" + $0.localizedDescription } ?? ""
                throw PhotoPipelineError.message("\(title)读回不一致：期望\(desired)，实际\(actual)（\(String(format: "%04X", code))）\(reason)")
            }
        }
        guard records.first(where: { $0.code == destination })?.current == 0x11 else {
            throw PhotoPipelineError.message("保存目的地读回未确认，未标记为自动接收就绪")
        }
        return Report(sizeConfirmed: records.first(where: { $0.code == transferSize })?.current == 1,
                      diagnostics: describe(records, version: transport.photoProtocolVersion))
    }
}
