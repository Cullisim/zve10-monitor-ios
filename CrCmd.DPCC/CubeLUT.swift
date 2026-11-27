import Foundation

nonisolated struct CubeLUT: Sendable {
    let title: String
    let dimension: Int
    let rgba: Data
    let domainMin: [Float]
    let domainMax: [Float]

    static func parse(_ data: Data, filename: String) throws -> CubeLUT {
        guard data.count <= 20 * 1024 * 1024,
              let text = String(data: data, encoding: .utf8) else {
            throw PhotoPipelineError.message("请选择小于 20 MB 的 UTF-8 .cube 文件")
        }
        var title = URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent
        var dimension = 0
        var minimum: [Float] = [0, 0, 0], maximum: [Float] = [1, 1, 1]
        var samples: [Float] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard let head = fields.first else { continue }
            switch head.uppercased() {
            case "TITLE":
                title = String(line.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: " \t\""))
            case "LUT_3D_SIZE":
                guard dimension == 0, fields.count == 2, let size = Int(fields[1]), (2...64).contains(size) else {
                    throw PhotoPipelineError.message("支持 2 至 64 阶的 3D .cube LUT")
                }
                dimension = size
            case "DOMAIN_MIN", "DOMAIN_MAX":
                let values = fields.dropFirst().compactMap { Float($0) }
                guard values.count == 3, values.allSatisfy(\.isFinite) else { throw PhotoPipelineError.message("LUT 输入范围无效") }
                if head.uppercased() == "DOMAIN_MIN" { minimum = values } else { maximum = values }
            case "LUT_1D_SIZE", "LUT_1D_INPUT_RANGE", "LUT_3D_INPUT_RANGE":
                throw PhotoPipelineError.message("此版本支持标准 3D .cube，暂不支持 1D 或混合 LUT")
            default:
                let values = fields.compactMap { Float($0) }
                guard dimension > 0, values.count == 3, values.allSatisfy(\.isFinite),
                      samples.count < dimension * dimension * dimension * 4 else {
                    throw PhotoPipelineError.message("LUT 数据格式或样本数量不正确")
                }
                // .cube and CIColorCube both vary red fastest, then green, blue.
                samples.append(contentsOf: values)
                samples.append(1)
            }
        }
        guard dimension > 0, samples.count == dimension * dimension * dimension * 4,
              zip(minimum, maximum).allSatisfy({ pair in pair.0 < pair.1 }) else {
            throw PhotoPipelineError.message("LUT 样本不完整或输入范围无效")
        }
        let bytes = samples.withUnsafeBufferPointer { Data(buffer: $0) }
        return CubeLUT(title: title.isEmpty ? "自定义 LUT" : title, dimension: dimension,
                       rgba: bytes, domainMin: minimum, domainMax: maximum)
    }
}
