import Foundation

#if canImport(ActivityKit)
import ActivityKit
#endif

@MainActor
final class GoldLiveActivityManager {
    static let shared = GoldLiveActivityManager()

    var isSupported: Bool {
        if #available(iOS 16.1, *) {
            #if canImport(ActivityKit)
            return ActivityAuthorizationInfo().areActivitiesEnabled
            #else
            return false
            #endif
        }
        return false
    }

    func startOrUpdate(quote: GoldQuote, bias: String, enabled: Bool) {
        guard enabled else {
            stopAll()
            return
        }
        if #available(iOS 16.1, *) {
            #if canImport(ActivityKit)
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            let fmt = DateFormatter()
            fmt.dateFormat = "HH:mm:ss"
            let state = GoldPriceAttributes.ContentState(
                name: quote.name,
                symbol: quote.symbol,
                price: quote.price,
                changePercent: quote.changePercent,
                bias: bias,
                updatedAt: fmt.string(from: Date())
            )
            if let existing = Activity<GoldPriceAttributes>.activities.first {
                Task {
                    await existing.update(using: state)
                }
            } else {
                let attrs = GoldPriceAttributes(title: "TradingXAUUSD")
                _ = try? Activity.request(attributes: attrs, contentState: state, pushType: nil)
            }
            #endif
        }
    }

    func stopAll() {
        if #available(iOS 16.1, *) {
            #if canImport(ActivityKit)
            for activity in Activity<GoldPriceAttributes>.activities {
                Task {
                    await activity.end(dismissalPolicy: .immediate)
                }
            }
            #endif
        }
    }
}
