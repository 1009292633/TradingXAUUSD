import Foundation
import UserNotifications

final class AlertManager {
    static let shared = AlertManager()

    // Independent state & cooldowns so short-term never swallows long-term
    private var lastLongEntryKey: String?
    private var lastLongAlertTime: Date = .distantPast

    private var lastStructureKey: String?
    private var lastStructureBasis: String?
    private var lastStructureAlertTime: Date = .distantPast

    private var lastShortBiasKey: String?
    private var lastShortBasis: String?
    private var lastShortAlertTime: Date = .distantPast

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func evaluateAlerts(
        quote: GoldQuote,
        structure4h: StructureAnalysis?,
        shortTerm: ShortTermForecast?,
        longTerm: LongTermForecast?,
        alertsEnabled: Bool,
        shortBullAlertEnabled: Bool,
        longEntryAlertEnabled: Bool,
        signalAlertEnabled: Bool
    ) {
        guard alertsEnabled else { return }
        guard quote.symbolKey == "CZB-JCJ" || quote.symbolKey == "XAUUSD" else { return }

        let now = Date()
        var triggeredLongThisRound = false

        // 1. 最高优先级：长线跟进提醒（符合入场时机，独立冷却期）
        if longEntryAlertEnabled, let longTerm {
            if longTerm.leftEntryReady || longTerm.rightEntryReady {
                triggeredLongThisRound = true
                let entryType = longTerm.leftEntryReady ? "LEFT_ACTIONABLE" : "RIGHT_BREAKOUT"
                let key = "\(quote.symbolKey)-\(entryType)"
                if lastLongEntryKey != key && now.timeIntervalSince(lastLongAlertTime) > 180 {
                    lastLongEntryKey = key
                    lastLongAlertTime = now
                    let desc = longTerm.leftEntryReady
                        ? String(format: "左侧企稳确认，突破确认线 %.2f，止损 %.2f", longTerm.leftConfirmTrigger, longTerm.leftStop)
                        : String(format: "右侧突破 %@，目标 %.2f", longTerm.rightRange, longTerm.rightTarget)
                    sendNotification(
                        title: "【长线优先】\(quote.name) 符合入场时机",
                        body: desc
                    )
                }
            } else {
                lastLongEntryKey = nil
            }
        }

        // 2. 次优先级：4H 收线结构切换提醒（仅新收线确认时触发）
        if signalAlertEnabled, let structure4h, !triggeredLongThisRound {
            let biasKey = "\(quote.symbolKey)-\(structure4h.bias.rawValue)"
            if lastStructureBasis != structure4h.basisLabel {
                lastStructureBasis = structure4h.basisLabel
                if let prev = lastStructureKey, prev != biasKey, now.timeIntervalSince(lastStructureAlertTime) > 180 {
                    lastStructureAlertTime = now
                    sendNotification(
                        title: "\(quote.name) 4H收线结构切换：\(structure4h.bias.rawValue)",
                        body: "\(structure4h.patternName) · \(structure4h.basisLabel)"
                    )
                }
                lastStructureKey = biasKey
            }
        }

        // 3. 最低优先级：短线看多提醒（仅 30m 收线确认且顺 4H 方向；同轮有长线跟进时跳过）
        if shortBullAlertEnabled, let shortTerm, !triggeredLongThisRound {
            if lastShortBasis != shortTerm.basisTime {
                lastShortBasis = shortTerm.basisTime
                let key = "\(quote.symbolKey)-\(shortTerm.bias.rawValue)"
                if shortTerm.bias == .bullish,
                   shortTerm.isAlignedWith4H,
                   let prev = lastShortBiasKey,
                   prev != key,
                   now.timeIntervalSince(lastShortAlertTime) > 300 {
                    lastShortAlertTime = now
                    sendNotification(
                        title: "\(quote.name) 短线参考看多（已收线）",
                        body: "\(shortTerm.basisTime) · \(shortTerm.filterNote)"
                    )
                }
                lastShortBiasKey = key
            }
        }
    }

    func sendNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let req = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req)
    }
}
