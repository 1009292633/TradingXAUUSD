import ActivityKit
import SwiftUI
import WidgetKit

@main
struct GoldLiveWidgetBundle: WidgetBundle {
    var body: some Widget {
        GoldPriceLiveActivity()
    }
}

struct GoldPriceLiveActivity: Widget {
    private let goldColor = Color(red: 0.95, green: 0.78, blue: 0.32)
    private let upColor = Color(red: 0.94, green: 0.30, blue: 0.28)
    private let downColor = Color(red: 0.16, green: 0.74, blue: 0.45)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GoldPriceAttributes.self) { context in
            // Lock screen / banner UI
            let isUp = context.state.changePercent >= 0
            let pctColor = isUp ? upColor : downColor
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Circle().fill(goldColor).frame(width: 7, height: 7)
                        Text(context.state.name)
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.white)
                        Text(context.state.bias)
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(context.state.bias == "看多" ? upColor : (context.state.bias == "看空" ? downColor : goldColor))
                            .clipShape(Capsule())
                    }
                    Text("更新 \(context.state.updatedAt)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(String(format: "%.2f", context.state.price))
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundColor(.white)
                    Text(String(format: "%+.2f%%", context.state.changePercent))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundColor(pctColor)
                }
            }
            .padding(14)
            .activityBackgroundTint(Color(red: 0.07, green: 0.08, blue: 0.11))
            .activitySystemActionForegroundColor(goldColor)
        } dynamicIsland: { context in
            let isUp = context.state.changePercent >= 0
            let pctColor = isUp ? upColor : downColor
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 5) {
                        Circle().fill(goldColor).frame(width: 7, height: 7)
                        Text(context.state.name)
                            .font(.caption.weight(.bold))
                            .foregroundColor(.white)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.bias)
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(context.state.bias == "看多" ? upColor : (context.state.bias == "看空" ? downColor : goldColor))
                        .clipShape(Capsule())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(alignment: .lastTextBaseline) {
                        Text(String(format: "%.2f", context.state.price))
                            .font(.title2.weight(.bold).monospacedDigit())
                            .foregroundColor(.white)
                        Text(String(format: "%+.2f%%", context.state.changePercent))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundColor(pctColor)
                        Spacer()
                        Text(context.state.updatedAt)
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Circle().fill(goldColor).frame(width: 6, height: 6)
                    Text("金")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(goldColor)
                }
            } compactTrailing: {
                Text(String(format: "%.2f", context.state.price))
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundColor(pctColor)
            } minimal: {
                Circle().fill(goldColor).frame(width: 10, height: 10)
            }
        }
    }
}
