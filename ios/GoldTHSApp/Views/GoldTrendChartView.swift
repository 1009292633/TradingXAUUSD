import SwiftUI

struct GoldTrendChartView: View {
    let bars: [CandleBar]
    let prevClose: Double
    let structure: StructureAnalysis?
    let selectedPeriod: KlinePeriod
    let onSelectPeriod: (KlinePeriod) -> Void

    @State private var selectedIndex: Int?

    private let upColor = Color(red: 0.94, green: 0.30, blue: 0.28)
    private let downColor = Color(red: 0.16, green: 0.74, blue: 0.45)
    private let goldAccent = Color(red: 0.95, green: 0.78, blue: 0.32)

    private var visibleBars: [CandleBar] {
        selectedPeriod.isLineChart ? Array(bars.suffix(120)) : Array(bars.suffix(48))
    }

    private var yBounds: (min: Double, max: Double) {
        var values = selectedPeriod.isLineChart
            ? visibleBars.map(\.close)
            : visibleBars.flatMap { [$0.low, $0.high] }
        if selectedPeriod.isLineChart && prevClose > 0 {
            values.append(prevClose)
        }
        guard let minVal = values.min(), let maxVal = values.max() else {
            return (0, 1000)
        }
        let span = max(maxVal - minVal, 0.3)
        return (minVal - span * 0.10, maxVal + span * 0.10)
    }

    private func biasColor(_ bias: StructureBias) -> Color {
        switch bias {
        case .bullish: return upColor
        case .bearish: return downColor
        case .neutral: return goldAccent
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Timeframe selector (分时 / 5分 / 15分 / 1时 / 4时 / 日K)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(KlinePeriod.allCases) { period in
                        let active = period == selectedPeriod
                        Button {
                            onSelectPeriod(period)
                        } label: {
                            Text(period.rawValue)
                                .font(.caption.weight(active ? .bold : .medium))
                                .foregroundColor(active ? .black : .secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule()
                                        .fill(active ? goldAccent : Color.white.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Structure bias badge inside K-line card
            if let structure {
                let badgeCol = biasColor(structure.bias)
                HStack(alignment: .center, spacing: 8) {
                    Text(structure.bias.rawValue)
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(badgeCol)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    VStack(alignment: .leading, spacing: 1) {
                        Text(structure.patternName)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.white)
                        Text("\(structure.basisLabel) · \(structure.detail)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(badgeCol.opacity(0.10))
                )
            }

            // Scrub readout
            HStack {
                if let idx = selectedIndex, visibleBars.indices.contains(idx) {
                    let b = visibleBars[idx]
                    if selectedPeriod.isLineChart {
                        Text(String(format: "%@  现价 %.2f", b.date, b.close))
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(goldAccent)
                    } else {
                        Text(String(format: "%@  开:%.2f 高:%.2f 低:%.2f 收:%.2f", b.date, b.open, b.high, b.low, b.close))
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(goldAccent)
                            .lineLimit(1)
                    }
                } else if let last = visibleBars.last {
                    Text("\(selectedPeriod.rawValue) · \(last.date)")
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(.secondary)
                }
                Spacer()
            }

            if visibleBars.isEmpty {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white.opacity(0.04))
                    .frame(height: 210)
                    .overlay(
                        Text("暂无图表数据")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    )
            } else {
                HStack(spacing: 6) {
                    GeometryReader { geo in
                        let w = geo.size.width
                        let h = geo.size.height
                        let bounds = yBounds
                        let span = max(bounds.max - bounds.min, 0.01)
                        let count = visibleBars.count
                        let step = w / CGFloat(max(count, 1))
                        let yFor: (Double) -> CGFloat = { price in
                            let norm = (price - bounds.min) / span
                            return h - CGFloat(norm) * h
                        }

                        ZStack {
                            // Grid lines
                            ForEach(0..<4, id: \.self) { i in
                                let y = h * CGFloat(i) / 3.0
                                Path { path in
                                    path.move(to: CGPoint(x: 0, y: y))
                                    path.addLine(to: CGPoint(x: w, y: y))
                                }
                                .stroke(Color.white.opacity(0.06), style: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                            }

                            if selectedPeriod.isLineChart {
                                // Realtime area/line curve
                                let isLineUp = (visibleBars.last?.close ?? 0) >= prevClose
                                let lineCol = isLineUp ? upColor : downColor
                                let xLine: (Int) -> CGFloat = { idx in
                                    guard count > 1 else { return w / 2 }
                                    return CGFloat(idx) / CGFloat(count - 1) * w
                                }

                                if prevClose > 0 && prevClose >= bounds.min && prevClose <= bounds.max {
                                    let ry = yFor(prevClose)
                                    Path { path in
                                        path.move(to: CGPoint(x: 0, y: ry))
                                        path.addLine(to: CGPoint(x: w, y: ry))
                                    }
                                    .stroke(Color.gray.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                }

                                Path { path in
                                    path.move(to: CGPoint(x: xLine(0), y: h))
                                    for i in 0..<count {
                                        path.addLine(to: CGPoint(x: xLine(i), y: yFor(visibleBars[i].close)))
                                    }
                                    path.addLine(to: CGPoint(x: xLine(count - 1), y: h))
                                    path.closeSubpath()
                                }
                                .fill(
                                    LinearGradient(
                                        colors: [lineCol.opacity(0.26), lineCol.opacity(0.01)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )

                                Path { path in
                                    path.move(to: CGPoint(x: xLine(0), y: yFor(visibleBars[0].close)))
                                    for i in 1..<count {
                                        path.addLine(to: CGPoint(x: xLine(i), y: yFor(visibleBars[i].close)))
                                    }
                                }
                                .stroke(lineCol, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))

                                if let idx = selectedIndex, visibleBars.indices.contains(idx) {
                                    let cx = xLine(idx)
                                    let cy = yFor(visibleBars[idx].close)
                                    Path { path in
                                        path.move(to: CGPoint(x: cx, y: 0))
                                        path.addLine(to: CGPoint(x: cx, y: h))
                                    }
                                    .stroke(goldAccent.opacity(0.6), lineWidth: 1)
                                    Circle()
                                        .fill(goldAccent)
                                        .frame(width: 7, height: 7)
                                        .position(x: cx, y: cy)
                                }
                            } else {
                                // Candlesticks
                                let candleWidth = max(2.5, step * 0.62)
                                let xFor: (Int) -> CGFloat = { (CGFloat($0) + 0.5) * step }

                                if let sup = structure?.support, sup >= bounds.min, sup <= bounds.max {
                                    let y = yFor(sup)
                                    Path { path in
                                        path.move(to: CGPoint(x: 0, y: y))
                                        path.addLine(to: CGPoint(x: w, y: y))
                                    }
                                    .stroke(downColor.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                }
                                if let res = structure?.resistance, res >= bounds.min, res <= bounds.max {
                                    let y = yFor(res)
                                    Path { path in
                                        path.move(to: CGPoint(x: 0, y: y))
                                        path.addLine(to: CGPoint(x: w, y: y))
                                    }
                                    .stroke(upColor.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                }

                                ForEach(Array(visibleBars.enumerated()), id: \.offset) { idx, bar in
                                    let cx = xFor(idx)
                                    let yHigh = yFor(bar.high)
                                    let yLow = yFor(bar.low)
                                    let yOpen = yFor(bar.open)
                                    let yClose = yFor(bar.close)
                                    let topY = min(yOpen, yClose)
                                    let bodyH = max(1.5, abs(yClose - yOpen))
                                    let color = bar.isUp ? upColor : downColor

                                    Path { path in
                                        path.move(to: CGPoint(x: cx, y: yHigh))
                                        path.addLine(to: CGPoint(x: cx, y: yLow))
                                    }
                                    .stroke(color, lineWidth: 1.1)

                                    Rectangle()
                                        .fill(color)
                                        .frame(width: candleWidth, height: bodyH)
                                        .position(x: cx, y: topY + bodyH / 2)
                                }

                                if let idx = selectedIndex, visibleBars.indices.contains(idx) {
                                    let cx = xFor(idx)
                                    Path { path in
                                        path.move(to: CGPoint(x: cx, y: 0))
                                        path.addLine(to: CGPoint(x: cx, y: h))
                                    }
                                    .stroke(goldAccent.opacity(0.65), lineWidth: 1)
                                }
                            }
                        }
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    if selectedPeriod.isLineChart {
                                        let ratio = min(max(0, value.location.x / max(w, 1)), 1)
                                        selectedIndex = min(max(0, Int(round(ratio * CGFloat(max(count - 1, 0))))), count - 1)
                                    } else {
                                        let idx = Int(value.location.x / max(step, 0.1))
                                        selectedIndex = min(max(0, idx), count - 1)
                                    }
                                }
                                .onEnded { _ in
                                    selectedIndex = nil
                                }
                        )
                    }
                    .frame(height: 210)

                    VStack(alignment: .trailing) {
                        Text(String(format: "%.2f", yBounds.max))
                        Spacer()
                        Text(String(format: "%.2f", (yBounds.max + yBounds.min) / 2))
                        Spacer()
                        Text(String(format: "%.2f", yBounds.min))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundColor(.secondary)
                    .frame(height: 210)
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(white: 0.11))
        )
    }
}
