import SwiftUI

struct GoldTrendChartView: View {
    let bars: [CandleBar]
    let prevClose: Double
    let structure: StructureAnalysis?
    let selectedPeriod: KlinePeriod
    let onSelectPeriod: (KlinePeriod) -> Void

    @State private var selectedIndex: Int?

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

    var body: some View {
        let localBars = visibleBars
        let bounds = yBounds

        VStack(alignment: .leading, spacing: 10) {
            // Timeframe selector (minimum comfortable tap height)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(KlinePeriod.allCases) { period in
                        let active = period == selectedPeriod
                        Button {
                            onSelectPeriod(period)
                        } label: {
                            Text(period.rawValue)
                                .font(.caption.bold())
                                .foregroundStyle(active ? .black : .secondary)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 34)
                                .background(
                                    Capsule().fill(active ? AppTheme.goldAccent : Color.white.opacity(0.06))
                                )
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? [.isSelected] : [])
                    }
                }
            }

            // Structure bias badge
            if let structure {
                let badgeCol = AppTheme.biasColor(structure.bias)
                HStack(alignment: .center, spacing: 8) {
                    Text(structure.bias.rawValue)
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(badgeCol)
                        .clipShape(RoundedRectangle(cornerRadius: 6))

                    VStack(alignment: .leading, spacing: 1) {
                        Text(structure.patternName)
                            .font(.caption.bold())
                            .foregroundStyle(.primary)
                        Text("\(structure.basisLabel) · \(structure.detail)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10).fill(badgeCol.opacity(0.10)))
                .accessibilityElement(children: .combine)
            }

            // Scrub readout
            HStack {
                if let idx = selectedIndex, localBars.indices.contains(idx) {
                    let b = localBars[idx]
                    if selectedPeriod.isLineChart {
                        Text(String(format: "%@  现价 %.2f", b.date, b.close))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(AppTheme.goldAccent)
                    } else {
                        Text(String(format: "%@  开:%.2f 高:%.2f 低:%.2f 收:%.2f", b.date, b.open, b.high, b.low, b.close))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(AppTheme.goldAccent)
                            .lineLimit(1)
                    }
                } else if let last = localBars.last {
                    Text("\(selectedPeriod.rawValue) · \(last.date)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if localBars.isEmpty {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white.opacity(0.04))
                    .frame(height: 210)
                    .overlay(
                        Text("暂无图表数据")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    )
            } else {
                HStack(spacing: 6) {
                    // Single Canvas pass for high-FPS rendering & zero view-tree churn during 1.5s ticks
                    Canvas { context, size in
                        let w = size.width
                        let h = size.height
                        let span = max(bounds.max - bounds.min, 0.01)
                        let count = localBars.count
                        let step = w / CGFloat(max(count, 1))
                        let yFor: (Double) -> CGFloat = { price in
                            h - CGFloat((price - bounds.min) / span) * h
                        }

                        // Grid lines
                        for i in 0..<4 {
                            let y = h * CGFloat(i) / 3.0
                            var gridPath = Path()
                            gridPath.move(to: CGPoint(x: 0, y: y))
                            gridPath.addLine(to: CGPoint(x: w, y: y))
                            context.stroke(gridPath, with: .color(.white.opacity(0.06)), style: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                        }

                        if selectedPeriod.isLineChart {
                            let isLineUp = (localBars.last?.close ?? 0) >= prevClose
                            let lineCol = isLineUp ? AppTheme.upColor : AppTheme.downColor
                            let xLine: (Int) -> CGFloat = { idx in
                                guard count > 1 else { return w / 2 }
                                return CGFloat(idx) / CGFloat(count - 1) * w
                            }

                            if prevClose > 0 && prevClose >= bounds.min && prevClose <= bounds.max {
                                let ry = yFor(prevClose)
                                var refPath = Path()
                                refPath.move(to: CGPoint(x: 0, y: ry))
                                refPath.addLine(to: CGPoint(x: w, y: ry))
                                context.stroke(refPath, with: .color(.gray.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            }

                            var areaPath = Path()
                            areaPath.move(to: CGPoint(x: xLine(0), y: h))
                            for i in 0..<count {
                                areaPath.addLine(to: CGPoint(x: xLine(i), y: yFor(localBars[i].close)))
                            }
                            areaPath.addLine(to: CGPoint(x: xLine(count - 1), y: h))
                            areaPath.closeSubpath()
                            context.fill(
                                areaPath,
                                with: .linearGradient(
                                    Gradient(colors: [lineCol.opacity(0.26), lineCol.opacity(0.01)]),
                                    startPoint: .zero,
                                    endPoint: CGPoint(x: 0, y: h)
                                )
                            )

                            var linePath = Path()
                            linePath.move(to: CGPoint(x: xLine(0), y: yFor(localBars[0].close)))
                            for i in 1..<count {
                                linePath.addLine(to: CGPoint(x: xLine(i), y: yFor(localBars[i].close)))
                            }
                            context.stroke(linePath, with: .color(lineCol), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))

                            if let idx = selectedIndex, localBars.indices.contains(idx) {
                                let cx = xLine(idx)
                                let cy = yFor(localBars[idx].close)
                                var ch = Path()
                                ch.move(to: CGPoint(x: cx, y: 0))
                                ch.addLine(to: CGPoint(x: cx, y: h))
                                context.stroke(ch, with: .color(AppTheme.goldAccent.opacity(0.6)), lineWidth: 1)
                                context.fill(Path(ellipseIn: CGRect(x: cx - 3.5, y: cy - 3.5, width: 7, height: 7)), with: .color(AppTheme.goldAccent))
                            }
                        } else {
                            if let sup = structure?.support, sup >= bounds.min, sup <= bounds.max {
                                let y = yFor(sup)
                                var p = Path()
                                p.move(to: CGPoint(x: 0, y: y))
                                p.addLine(to: CGPoint(x: w, y: y))
                                context.stroke(p, with: .color(AppTheme.downColor.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            }
                            if let res = structure?.resistance, res >= bounds.min, res <= bounds.max {
                                let y = yFor(res)
                                var p = Path()
                                p.move(to: CGPoint(x: 0, y: y))
                                p.addLine(to: CGPoint(x: w, y: y))
                                context.stroke(p, with: .color(AppTheme.upColor.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            }

                            let candleWidth = max(2.5, step * 0.62)
                            for (idx, bar) in localBars.enumerated() {
                                let cx = (CGFloat(idx) + 0.5) * step
                                let yHigh = yFor(bar.high)
                                let yLow = yFor(bar.low)
                                let yOpen = yFor(bar.open)
                                let yClose = yFor(bar.close)
                                let topY = min(yOpen, yClose)
                                let bodyH = max(1.5, abs(yClose - yOpen))
                                let col = bar.isUp ? AppTheme.upColor : AppTheme.downColor

                                var wick = Path()
                                wick.move(to: CGPoint(x: cx, y: yHigh))
                                wick.addLine(to: CGPoint(x: cx, y: yLow))
                                context.stroke(wick, with: .color(col), lineWidth: 1.1)

                                let bodyRect = CGRect(x: cx - candleWidth / 2, y: topY, width: candleWidth, height: bodyH)
                                context.fill(Path(bodyRect), with: .color(col))
                            }

                            if let idx = selectedIndex, localBars.indices.contains(idx) {
                                let cx = (CGFloat(idx) + 0.5) * step
                                var ch = Path()
                                ch.move(to: CGPoint(x: cx, y: 0))
                                ch.addLine(to: CGPoint(x: cx, y: h))
                                context.stroke(ch, with: .color(AppTheme.goldAccent.opacity(0.65)), lineWidth: 1)
                            }
                        }
                    }
                    .frame(height: 210)
                    .contentShape(Rectangle())
                    .overlay(
                        GeometryReader { geo in
                            Color.clear
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { value in
                                            let count = localBars.count
                                            guard count > 0 else { return }
                                            if selectedPeriod.isLineChart {
                                                let ratio = min(max(0, value.location.x / max(geo.size.width, 1)), 1)
                                                selectedIndex = min(max(0, Int(round(ratio * CGFloat(max(count - 1, 0))))), count - 1)
                                            } else {
                                                let step = geo.size.width / CGFloat(count)
                                                selectedIndex = min(max(0, Int(value.location.x / max(step, 0.1))), count - 1)
                                            }
                                        }
                                        .onEnded { _ in selectedIndex = nil }
                                )
                        }
                    )
                    .accessibilityLabel("\(selectedPeriod.rawValue)黄金走势图")

                    VStack(alignment: .trailing) {
                        Text(String(format: "%.2f", bounds.max))
                        Spacer()
                        Text(String(format: "%.2f", (bounds.max + bounds.min) / 2))
                        Spacer()
                        Text(String(format: "%.2f", bounds.min))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(height: 210)
                }
            }
        }
        .padding(AppTheme.cardPadding)
        .background(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius).fill(AppTheme.cardBackground))
    }
}
