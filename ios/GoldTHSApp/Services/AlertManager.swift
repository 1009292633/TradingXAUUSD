import Foundation
import UserNotifications

final class AlertManager {
    static let shared = AlertManager()

    private var lastStructureBias: String?
    private var lastShortBias: String?
    private var lastLongEntryKey: String?
    private var lastAlertTime: Date = .distantPast

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func evaluateAlerts(
        quote: GoldQuote,
        structure: StructureAnalysis?,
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
        guard now.timeIntervalSince(lastAlertTime) > 120 else { return }

        // 1. 短线看多提醒
        if shortBullAlertEnabled, let shortTerm {
            let key = "\(quote.symbolKey)-\(shortTerm.bias.rawValue)"
            if shortTerm.bias == .bullish, let prev = lastShortBias, prev != key {
                lastShortBias = key
                lastAlertTime = now
                sendNotification(
                    title: "\(quote.name) 短线看多信号",
                    body: "\(shortTerm.title) · \(shortTerm.summary)"
                )
                return
            }
            lastShortBias = key
        }

        // 2. 长线跟进提醒（严格符合入场时机：左侧企稳可跟进 / 右侧有效突破且无强美元压制）
        if longEntryAlertEnabled, let longTerm {
            if longTerm.leftEntryReady || longTerm.rightEntryReady {
                let entryType = longTerm.leftEntryReady ? "LEFT_ACTIONABLE" : "RIGHT_BREAKOUT"
                let key = "\(quote.symbolKey)-\(entryType)"
                if lastLongEntryKey != key {
                    lastLongEntryKey = key
                    lastAlertTime = now
                    let desc = longTerm.leftEntryReady
                        ? String(format: "左侧企稳确认，突破确认线 %.2f，止损 %.2f", longTerm.leftConfirmTrigger, longTerm.leftStop)
                        : String(format: "右侧放量突破 %@，目标 %.2f", longTerm.rightRange, longTerm.rightTarget)
                    sendNotification(
                        title: "\(quote.name) 符合长线入场时机",
                        body: desc
                    )
                    return
                }
            } else {
                lastLongEntryKey = nil
            }
        }

        // 3. 多空结构切换提醒
        if signalAlertEnabled, let structure {
            let biasStr = "\(quote.symbolKey)-\(structure.bias.rawValue)"
            if let prev = lastStructureBias, prev != biasStr {
                lastStructureBias = biasStr
                lastAlertTime = now
                sendNotification(
                    title: "\(quote.name) 结构切换为：\(structure.bias.rawValue)",
                    body: "\(structure.patternName) · \(structure.detail)"
                )
            } else {
                lastStructureBias = biasStr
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
