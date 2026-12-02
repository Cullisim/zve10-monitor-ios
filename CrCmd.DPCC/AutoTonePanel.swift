import SwiftUI

/// Shared with the native visual QA renderer, without a camera dependency.
struct AutoTonePanel: View {
    @Binding var isEnabled: Bool
    @Binding var strength: Double
    let summary: String
    let status: String
    var compact = false
    var isBusy = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 8) {
            HStack(spacing: 10) {
                Button { isEnabled.toggle() } label: {
                    Label(compact ? "自动" : "自动优化", systemImage: "wand.and.stars")
                        .font(compact ? .caption.bold() : .subheadline.bold())
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(isEnabled ? Color.yellow.opacity(0.2) : Color.secondary.opacity(0.15), in: Capsule())
                        .foregroundStyle(isEnabled ? Color.yellow : Color.primary)
                        .overlay { Capsule().stroke(isEnabled ? Color.yellow : Color.clear, lineWidth: 1) }
                }
                .buttonStyle(.plain).disabled(isBusy)
                .accessibilityLabel(isEnabled ? "关闭自动优化" : "开启自动优化")
                .accessibilityIdentifier("monitor.auto-tone")
                if !compact {
                    Text(isEnabled ? summary : "默认关闭 · 一键分析当前画面")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if !compact {
                HStack {
                    Text("自动强度").font(.caption)
                    Slider(value: $strength, in: 0...1).disabled(!isEnabled || isBusy)
                        .accessibilityLabel("自动优化强度")
                    Text(strength, format: .percent.precision(.fractionLength(0)))
                        .font(.caption.monospacedDigit()).frame(width: 40, alignment: .trailing)
                }
                Text(status).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("普通 JPEG 的保守影调优化；保持相机白平衡。拍照时锁定参数，原尺寸成片沿用。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
