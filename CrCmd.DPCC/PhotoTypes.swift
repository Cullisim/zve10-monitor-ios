import Foundation
import CoreGraphics

nonisolated enum FilterPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case original, warm, clear, film, cinema, mono, custom
    case coastal, golden, ink, sage, rose, midnight, ember, silver
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: "原色"
        case .warm: "暖阳"
        case .clear: "清透"
        case .film: "复古"
        case .cinema: "电影"
        case .mono: "黑白"
        case .custom: "自定义 LUT"
        case .coastal: "海岸清透"
        case .golden: "日落暖阳"
        case .ink: "墨影黑白"
        case .sage: "森系柔绿"
        case .rose: "玫瑰胶片"
        case .midnight: "都市夜景"
        case .ember: "暖肤人像"
        case .silver: "银雨冷调"
        }
    }

    var bundledFilename: String? {
        switch self {
        case .coastal: "coastal-mist.cube"
        case .golden: "golden-hour-glow.cube"
        case .ink: "ink-stone.cube"
        case .sage: "sage-garden.cube"
        case .rose: "rose-fade.cube"
        case .midnight: "midnight-city.cube"
        case .ember: "ember-portrait.cube"
        case .silver: "silver-rain.cube"
        default: nil
        }
    }

    var usesLUT: Bool { self == .custom || bundledFilename != nil }

    var lookDescription: String {
        switch self {
        case .coastal: "偏冷、柔和蓝调，适合海边与晴天风景"
        case .golden: "琥珀暖调，适合日落与逆光人像"
        case .ink: "高反差黑白，适合街拍与建筑"
        case .sage: "低饱和柔绿，适合树林与自然光"
        case .rose: "柔粉暗部与褪色质感，适合胶片人像"
        case .midnight: "青色暗部、暖色灯光，适合城市夜景"
        case .ember: "暖肤色与浓郁红色，适合人像"
        case .silver: "冷调、低饱和，适合阴雨与雪景"
        default: title
        }
    }
}

nonisolated enum FilterCategory: String, CaseIterable, Identifiable {
    case builtIn = "内置 LUT", portrait = "人像", landscape = "风景", filmNight = "胶片 / 夜景", basic = "基础 / 导入"
    var id: String { rawValue }
    var presets: [FilterPreset] {
        switch self {
        case .builtIn: [.original, .ember, .golden, .rose, .coastal, .sage, .midnight, .silver, .ink]
        case .portrait: [.original, .ember, .golden, .rose]
        case .landscape: [.original, .coastal, .sage, .silver, .golden]
        case .filmNight: [.original, .rose, .midnight, .ink, .film, .cinema]
        case .basic: [.original, .warm, .clear, .film, .cinema, .mono, .custom]
        }
    }
}

nonisolated struct FilterSettings: Codable, Equatable, Sendable {
    var preset: FilterPreset = .original
    var intensity: Double = 1
    var exposure: Double = 0
}

/// A value snapshot: changing the UI or importing another LUT cannot change
/// a photo that is already waiting to be received or processed.
nonisolated struct FilterRecipe: Sendable {
    let settings: FilterSettings
    let lut: CubeLUT?
}

nonisolated struct CaptureLook: Sendable {
    let id = UUID()
    let recipe: FilterRecipe
    var referenceFrame: PreviewFrame? = nil
    var capturedAt: Date? = nil
}

nonisolated struct PhotoSaveTracker: Sendable {
    private(set) var savedIdentifiers: [String]
    private var inFlight: Set<String> = []

    init(savedIdentifiers: [String] = []) { self.savedIdentifiers = Array(savedIdentifiers.suffix(512)) }
    static func identifier(for url: URL) -> String {
        url.deletingLastPathComponent().lastPathComponent + "/" + url.lastPathComponent
    }
    func isSaved(_ id: String) -> Bool { savedIdentifiers.contains(id) }
    func isSaving(_ id: String) -> Bool { inFlight.contains(id) }
    mutating func begin(_ id: String) -> Bool {
        guard !isSaved(id), !isSaving(id) else { return false }
        inFlight.insert(id)
        return true
    }
    mutating func finish(_ id: String, succeeded: Bool) {
        guard inFlight.remove(id) != nil else { return }
        if succeeded, !isSaved(id) {
            savedIdentifiers.append(id)
            savedIdentifiers = Array(savedIdentifiers.suffix(512))
        }
    }
}

nonisolated struct PhotoObjectInfo: Sendable {
    let format: UInt16
    let byteCount: Int
    let width: Int
    let height: Int
    let filename: String

    init(data: Data) throws {
        var reader = PhotoByteReader(data)
        try reader.skip(4)
        format = try reader.u16()
        try reader.skip(2)
        byteCount = Int(try reader.u32())
        try reader.skip(14)
        width = Int(try reader.u32())
        height = Int(try reader.u32())
        try reader.skip(18)
        filename = try reader.ptpString()
        guard byteCount > 0, byteCount <= 128 * 1024 * 1024 else {
            throw PhotoPipelineError.message("照片大小无效或超过 128 MB，已停止接收")
        }
    }
}

nonisolated enum PhotoPipelineError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): text }
    }
}

/// Bounded readers are shared by the object-info and Sony property decoders.
nonisolated struct PhotoByteReader {
    let data: Data
    var offset = 0
    init(_ data: Data) { self.data = data }
    var remaining: Int { data.count - offset }
    mutating func skip(_ count: Int) throws {
        guard count >= 0, count <= remaining else { throw PhotoPipelineError.message("相机返回的数据不完整") }
        offset += count
    }
    mutating func unsigned(_ bytes: Int) throws -> UInt64 {
        guard bytes > 0, bytes <= 8, bytes <= remaining else { throw PhotoPipelineError.message("相机返回的数据不完整") }
        var result: UInt64 = 0
        for index in 0..<bytes { result |= UInt64(data[offset + index]) << (index * 8) }
        offset += bytes
        return result
    }
    mutating func u8() throws -> UInt8 { UInt8(try unsigned(1)) }
    mutating func u16() throws -> UInt16 { UInt16(try unsigned(2)) }
    mutating func u32() throws -> UInt32 { UInt32(try unsigned(4)) }
    mutating func ptpString() throws -> String {
        let length = Int(try u8())
        guard length * 2 <= remaining else { throw PhotoPipelineError.message("照片文件名数据不完整") }
        var units: [UInt16] = []
        for _ in 0..<length { units.append(try u16()) }
        if units.last == 0 { units.removeLast() }
        return String(decoding: units, as: UTF16.self)
    }
    mutating func scalar(_ type: UInt16) throws -> Int64 {
        if type == 0xFFFF { _ = try ptpString(); return 0 }
        if type & 0x4000 != 0 {
            let count = Int(try u32())
            let base = type & 0x3FFF
            let size = try scalarSize(base)
            guard count <= remaining / size else { throw PhotoPipelineError.message("相机属性数组不完整") }
            try skip(count * size)
            return 0
        }
        let size = try scalarSize(type)
        if size == 16 { try skip(size); return 0 }
        let value = try unsigned(size)
        if type % 2 == 1, size < 8 {
            let shift = 64 - size * 8
            return Int64(bitPattern: value << shift) >> shift
        }
        return Int64(bitPattern: value)
    }
    private func scalarSize(_ type: UInt16) throws -> Int {
        guard (1...10).contains(type) else { throw PhotoPipelineError.message("不支持的相机属性类型") }
        return 1 << Int((type - 1) / 2)
    }
}

nonisolated struct SonyPropertyRecord: Sendable {
    let code: UInt16
    let type: UInt16
    let getSet: UInt8
    let enabled: UInt8
    let current: Int64
    let form: UInt8
    let choices: [Int64]

    static func decode(_ data: Data) throws -> [SonyPropertyRecord] {
        var reader = PhotoByteReader(data)
        try reader.skip(8)
        var records: [SonyPropertyRecord] = []
        while reader.remaining > 0 {
            guard records.count < 4096 else { throw PhotoPipelineError.message("相机属性数量异常") }
            let code = try reader.u16(), type = try reader.u16()
            let getSet = try reader.u8(), enabled = try reader.u8()
            _ = try reader.scalar(type)
            let current = try reader.scalar(type)
            let form = try reader.u8()
            var choices: [Int64] = []
            switch form {
            case 0: break
            case 1:
                for _ in 0..<3 { choices.append(try reader.scalar(type)) }
            case 2:
                // Sony's mode-300 record has both supported and settable lists.
                let supportedCount = Int(try reader.u16())
                guard supportedCount <= reader.remaining else { throw PhotoPipelineError.message("相机属性列表不完整") }
                for _ in 0..<supportedCount { _ = try reader.scalar(type) }
                let settableCount = Int(try reader.u16())
                guard settableCount <= reader.remaining else { throw PhotoPipelineError.message("相机属性列表不完整") }
                for _ in 0..<settableCount { choices.append(try reader.scalar(type)) }
            default: throw PhotoPipelineError.message("相机属性格式无法识别")
            }
            records.append(Self(code: code, type: type, getSet: getSet, enabled: enabled,
                                current: current, form: form, choices: choices))
        }
        return records
    }
}

nonisolated struct PreviewFrame: @unchecked Sendable {
    // CGImages rendered by CIContext are immutable and safe to pass to the UI.
    let image: CGImage
}

nonisolated struct ProcessedPhoto: Sendable {
    let originalURL: URL
    let filteredURL: URL
    let width: Int
    let height: Int
    let filterTitle: String
    let referencePreviewURL: URL?
    let settings: FilterSettings
}
