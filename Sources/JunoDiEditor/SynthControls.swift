import SwiftUI
import JunoCore

// MARK: - Roland JUNO-Di Modern Dark Theme

enum SynthTheme {
    static let chassisBg = Color(red: 0.09, green: 0.10, blue: 0.12)
    static let panelBg = Color(red: 0.13, green: 0.14, blue: 0.17)
    static let cardBg = Color(red: 0.16, green: 0.17, blue: 0.21)
    static let lcdBg = Color(red: 0.06, green: 0.12, blue: 0.16)
    static let lcdBorder = Color(red: 0.18, green: 0.42, blue: 0.55)
    static let accentAmber = Color(red: 1.0, green: 0.58, blue: 0.16)
    static let accentCyan = Color(red: 0.28, green: 0.82, blue: 0.96)
    static let ledRed = Color(red: 0.96, green: 0.26, blue: 0.24)
    static let ledGreen = Color(red: 0.22, green: 0.86, blue: 0.46)

    static func toneColor(_ index: Int) -> Color {
        switch index {
        case 0: return Color(red: 0.30, green: 0.78, blue: 0.98)
        case 1: return Color(red: 1.00, green: 0.62, blue: 0.20)
        case 2: return Color(red: 0.45, green: 0.88, blue: 0.48)
        default: return Color(red: 0.88, green: 0.48, blue: 0.96)
        }
    }
}

// MARK: - Section Card Container

struct SynthCard<Content: View>: View {
    let title: String
    let icon: String
    var accent: Color = SynthTheme.accentCyan
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(accent)
                    .font(.system(size: 12, weight: .bold))
                Text(title.uppercased())
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            Divider().overlay(Color.white.opacity(0.08))
            content()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(SynthTheme.cardBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
                )
        )
    }
}

// MARK: - Precision Parameter Slider Row

struct SynthSliderRow: View {
    let label: String
    let value: Int
    let range: ClosedRange<Int>
    var defaultValue: Int? = nil
    var valueFormatter: ((Int) -> String)? = nil
    var accent: Color = SynthTheme.accentCyan
    let onChange: (Int) -> Void

    private var formattedText: String {
        if let valueFormatter {
            return valueFormatter(value)
        }
        if range.lowerBound < 0 && value > 0 {
            return "+\(value)"
        }
        return "\(value)"
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary.opacity(0.9))
                .frame(width: 140, alignment: .leading)
                .lineLimit(1)

            Slider(
                value: Binding(
                    get: { Double(max(range.lowerBound, min(range.upperBound, value))) },
                    set: { onChange(Int($0.rounded())) }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound)
            )
            .tint(accent)
            .onTapGesture(count: 2) {
                if let defaultValue {
                    onChange(defaultValue)
                } else if range.contains(0) {
                    onChange(0)
                }
            }

            HStack(spacing: 2) {
                Button {
                    if value > range.lowerBound { onChange(value - 1) }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 16, height: 18)
                }
                .buttonStyle(.borderless)

                Text(formattedText)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(accent)
                    .frame(width: 58, alignment: .trailing)

                Button {
                    if value < range.upperBound { onChange(value + 1) }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 16, height: 18)
                }
                .buttonStyle(.borderless)
            }
        }
        .frame(height: 22)
    }
}

// MARK: - Enum Picker Row

struct SynthPickerRow: View {
    let label: String
    let selection: Int
    let options: [String]
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary.opacity(0.9))
                .frame(width: 140, alignment: .leading)
                .lineLimit(1)

            Picker("", selection: Binding(
                get: { max(0, min(options.count - 1, selection)) },
                set: { onChange($0) }
            )) {
                ForEach(0..<options.count, id: \.self) { idx in
                    Text(options[idx]).tag(idx)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
        .frame(height: 24)
    }
}

// MARK: - Toggle Switch Row

struct SynthToggleRow: View {
    let label: String
    let isOn: Bool
    var accent: Color = SynthTheme.accentAmber
    let onChange: (Bool) -> Void

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary.opacity(0.9))
            Spacer()
            Toggle("", isOn: Binding(get: { isOn }, set: { onChange($0) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(accent)
                .controlSize(.small)
        }
        .frame(height: 22)
    }
}

// MARK: - Roland 5-Stage Envelope Graph Visualizer (Pitch, TVF, TVA)

struct EnvelopeGraphView: View {
    let times: [Int]       // T1, T2, T3, T4 (0...127)
    let levels: [Double]   // Normalized 0.0...1.0 for [Start/L0, L1, L2, L3(Sustain), End/L4]
    var isBipolar: Bool = false
    var accent: Color = SynthTheme.accentCyan

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let pad: CGFloat = 10

            // Grid lines
            var grid = Path()
            for row in 0...4 {
                let y = pad + (h - 2 * pad) * CGFloat(row) / 4.0
                grid.move(to: CGPoint(x: pad, y: y))
                grid.addLine(to: CGPoint(x: w - pad, y: y))
            }
            context.stroke(grid, with: .color(.white.opacity(0.08)), lineWidth: 1)

            if isBipolar {
                var zeroLine = Path()
                let midY = h / 2.0
                zeroLine.move(to: CGPoint(x: pad, y: midY))
                zeroLine.addLine(to: CGPoint(x: w - pad, y: midY))
                context.stroke(zeroLine, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }

            guard times.count >= 4, levels.count >= 5 else { return }

            let usableW = w - 2 * pad
            let usableH = h - 2 * pad

            // Reserve 22% width for sustain plateau between L3 and Release (T4)
            let sustainWidth = usableW * 0.20
            let dynamicW = usableW - sustainWidth
            let weights = times.map { max(6.0, Double($0)) }
            let totalWeight = max(1.0, weights.reduce(0, +))

            let dx1 = CGFloat(weights[0] / totalWeight) * dynamicW
            let dx2 = CGFloat(weights[1] / totalWeight) * dynamicW
            let dx3 = CGFloat(weights[2] / totalWeight) * dynamicW
            let dx4 = CGFloat(weights[3] / totalWeight) * dynamicW

            func yPos(_ norm: Double) -> CGFloat {
                let c = max(0.0, min(1.0, norm))
                return pad + usableH * CGFloat(1.0 - c)
            }

            let p0 = CGPoint(x: pad, y: yPos(levels[0]))
            let p1 = CGPoint(x: p0.x + dx1, y: yPos(levels[1]))
            let p2 = CGPoint(x: p1.x + dx2, y: yPos(levels[2]))
            let p3 = CGPoint(x: p2.x + dx3, y: yPos(levels[3]))
            let pSus = CGPoint(x: p3.x + sustainWidth, y: yPos(levels[3]))
            let p4 = CGPoint(x: pSus.x + dx4, y: yPos(levels[4]))

            let pts = [p0, p1, p2, p3, pSus, p4]

            // Shaded fill
            let baseY = isBipolar ? (h / 2.0) : (h - pad)
            var fillPath = Path()
            fillPath.move(to: CGPoint(x: p0.x, y: baseY))
            for pt in pts { fillPath.addLine(to: pt) }
            fillPath.addLine(to: CGPoint(x: p4.x, y: baseY))
            fillPath.closeSubpath()
            context.fill(fillPath, with: .color(accent.opacity(0.16)))

            // Curve stroke
            var strokePath = Path()
            strokePath.move(to: p0)
            for pt in pts.dropFirst() { strokePath.addLine(to: pt) }
            context.stroke(strokePath, with: .color(accent), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

            // Node handles
            for pt in [p0, p1, p2, p3, p4] {
                let rect = CGRect(x: pt.x - 3.5, y: pt.y - 3.5, width: 7, height: 7)
                context.fill(Path(ellipseIn: rect), with: .color(accent))
            }
        }
        .frame(height: 115)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.black.opacity(0.32))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(accent.opacity(0.25), lineWidth: 1))
        )
    }
}

// MARK: - Keyboard / Velocity Zone Range Visualizer (TMT)

struct ZoneRangeBarView: View {
    let lower: Int
    let upper: Int
    let fadeLower: Int
    let fadeUpper: Int
    let maxDomain: Int
    let isActive: Bool
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let denom = CGFloat(max(1, maxDomain))
            let xLow = w * CGFloat(max(0, min(maxDomain, lower))) / denom
            let xHigh = w * CGFloat(max(0, min(maxDomain, max(lower, upper)))) / denom
            let barW = max(4, xHigh - xLow)

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.black.opacity(0.35))

                if isActive {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(
                            LinearGradient(
                                colors: [
                                    color.opacity(fadeLower > 0 ? 0.25 : 0.85),
                                    color.opacity(0.88),
                                    color.opacity(fadeUpper > 0 ? 0.25 : 0.85)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: barW, height: h - 4)
                        .offset(x: xLow)
                }
            }
        }
        .frame(height: 18)
    }
}

// MARK: - Interactive 16-Step LFO Bar Sequencer

struct StepLFOEditorView: View {
    let steps: [Int] // 16 values in -36...+36
    let accent: Color
    let onStepChanged: (Int, Int) -> Void

    var body: some View {
        GeometryReader { geo in
            let totalW = geo.size.width
            let totalH = geo.size.height
            let stepW = totalW / 16.0
            let midY = totalH / 2.0

            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.black.opacity(0.35))

                // Zero line
                Path { path in
                    path.move(to: CGPoint(x: 0, y: midY))
                    path.addLine(to: CGPoint(x: totalW, y: midY))
                }
                .stroke(Color.white.opacity(0.22), lineWidth: 1)

                HStack(spacing: 3) {
                    ForEach(0..<16, id: \.self) { idx in
                        let val = idx < steps.count ? steps[idx] : 0
                        let norm = CGFloat(val) / 36.0 // -1...+1
                        let barHeight = abs(norm) * (midY - 12)

                        VStack(spacing: 2) {
                            ZStack {
                                Color.clear
                                Rectangle()
                                    .fill(val >= 0 ? accent : SynthTheme.accentAmber)
                                    .frame(height: max(2, barHeight))
                                    .cornerRadius(2)
                                    .offset(y: val >= 0 ? -barHeight / 2.0 : barHeight / 2.0)
                            }
                            Text("\(idx + 1)")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let stepIdx = max(0, min(15, Int(drag.location.x / max(1, stepW))))
                        let usableHalf = max(10.0, midY - 14.0)
                        let rawNorm = Double((midY - drag.location.y) / usableHalf)
                        let newValue = max(-36, min(36, Int((rawNorm * 36.0).rounded())))
                        onStepChanged(stepIdx, newValue)
                    }
            )
        }
        .frame(height: 150)
    }
}
