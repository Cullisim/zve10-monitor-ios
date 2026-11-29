import SwiftUI

struct PhoneLevelOverlay: View {
    let reading: PhoneLevelReading?
    var status: String? = nil
    var compact = false

    private var color: Color { reading?.isLevel == true ? .green : .white }
    var body: some View {
        VStack(spacing: compact ? 3 : 5) {
            ZStack {
                HStack(spacing: 12) {
                    Capsule().fill(.white.opacity(0.45)).frame(width: compact ? 12 : 20, height: 2)
                    Color.clear.frame(width: compact ? 74 : 110, height: 2)
                    Capsule().fill(.white.opacity(0.45)).frame(width: compact ? 12 : 20, height: 2)
                }
                if let roll = reading?.rollDegrees {
                    HStack(spacing: 7) {
                        Capsule().fill(color).frame(width: compact ? 31 : 49, height: 2)
                        Circle().stroke(color, lineWidth: 2).frame(width: 8, height: 8)
                        Capsule().fill(color).frame(width: compact ? 31 : 49, height: 2)
                    }
                    // Keep the graphic legible at extreme angles; the number
                    // below continues to report the actual, unclamped angle.
                    .rotationEffect(.degrees(-min(compact ? 20 : 30, max(compact ? -20 : -30, roll))))
                }
            }.frame(width: compact ? 126 : 180, height: compact ? 32 : 42)
            Text(displayLabel).font(.caption2.monospacedDigit()).lineLimit(1)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.black.opacity(0.6), in: Capsule())
        }
        .foregroundStyle(color)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityIdentifier("monitor.phone-level")
    }

    private var displayLabel: String {
        guard compact else { return label }
        if status != nil { return "手机水平仪不可用" }
        guard let reading else { return "手机水平仪 · 等待" }
        guard let roll = reading.rollDegrees else { return "手机平放" }
        return String(format: "手机横倾 %+.1f°", roll)
    }

    private var label: String {
        if let status { return "手机水平仪 · " + status }
        guard let reading else { return "手机水平仪 · 等待传感器" }
        guard let roll = reading.rollDegrees else { return "手机平放 · 无法判断画面水平" }
        return String(format: "手机横倾 %+.1f° · 俯仰 %+.1f°", roll, reading.pitchDegrees)
    }
}
