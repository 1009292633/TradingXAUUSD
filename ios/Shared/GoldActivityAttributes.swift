import Foundation

#if canImport(ActivityKit)
import ActivityKit

@available(iOS 16.1, *)
struct GoldPriceAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var name: String
        var symbol: String
        var price: Double
        var changePercent: Double
        var bias: String
        var updatedAt: String
    }

    var title: String
}
#endif
