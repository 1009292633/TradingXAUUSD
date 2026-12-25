import Foundation
import SwiftUI

@MainActor
final class GoldViewModel: ObservableObject {
    @AppStorage("autoRefreshEnabled") var autoRefreshEnabled: Bool = true
    @AppStorage("showShortTermForecast") var showShortTermForecast: Bool = true
    @AppStorage("showLongTermForecast") var showLongTermForecast: Bool = true
    @AppStorage("showAIForecast") var showAIForecast: Bool = true
    @AppStorage("liveActivityEnabled") var liveActivityEnabled: Bool = false
    @AppStorage("alertsEnabled") var alertsEnabled: Bool = false
    @AppStorage("shortBullAlertEnabled") var shortBullAlertEnabled: Bool = true
    @AppStorage("longEntryAlertEnabled") var longEntryAlertEnabled: Bool = true
    @AppStorage("signalAlertEnabled") var signalAlertEnabled: Bool = true

    @Published var selectedSymbol: String = "CZB-JCJ"
    @Published var selectedPeriod: KlinePeriod = .realtime
    @Published var activeQuote: GoldQuote?
    @Published var marketList: [GoldQuote] = []
    @Published var candles: [CandleBar] = []
    @Published var dailyBars: [CandleBar] = []
    @Published var dxyQuote: GoldQuote?
    @Published var structure: StructureAnalysis?
    @Published var shortTermForecast: ShortTermForecast?
    @Published var longTermForecast: LongTermForecast?
    @Published var aiRadar: AIRiskRadarResult?
    @Published var isConnected: Bool = false
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var lastRefreshText: String = "--:--:--"

    private let service = GoldBridgeService()
    private var refreshTask: Task<Void, Never>?
    private var lastKlineRefresh: Date = .distantPast
    private var isTickInFlight: Bool = false

    func startAutoRefresh() {
        stopAutoRefresh()
        guard autoRefreshEnabled else { return }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                // Fast foreground quote polling: 1.5s interval
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if Task.isCancelled { break }
                guard let self, self.autoRefreshEnabled else { continue }
                if Date().timeIntervalSince(self.lastKlineRefresh) >= 15 {
                    await self.refreshAll(silent: true)
                } else {
                    await self.refreshQuotesFast()
                }
            }
        }
    }

    func stopAutoRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    func selectSymbol(_ symbolKey: String) {
        selectedSymbol = symbolKey
        Task { await refreshAll(silent: false) }
    }

    func selectPeriod(_ period: KlinePeriod) {
        guard selectedPeriod != period else { return }
        selectedPeriod = period
        Task { await refreshAll(silent: false) }
    }

    func toggleLiveActivity(_ enabled: Bool) {
        liveActivityEnabled = enabled
        if let quote = activeQuote {
            GoldLiveActivityManager.shared.startOrUpdate(
                quote: quote,
                bias: structure?.bias.rawValue ?? "震荡",
                enabled: enabled
            )
        } else if !enabled {
            GoldLiveActivityManager.shared.stopAll()
        }
    }

    func toggleAlerts(_ enabled: Bool) {
        alertsEnabled = enabled
        if enabled {
            AlertManager.shared.requestPermission()
        }
    }

    /// Ultra-fast quote tick (~1.5s): updates price, latest candle close/high/low, forecasts, and Dynamic Island
    private func refreshQuotesFast() async {
        guard !isTickInFlight else { return }
        isTickInFlight = true
        defer { isTickInFlight = false }

        do {
            let (list, dxyOpt) = try await service.fetchQuotesOnly()
            guard let active = list.first(where: { $0.symbolKey == selectedSymbol }) ?? list.first else { return }
            self.marketList = list
            self.activeQuote = active
            self.dxyQuote = dxyOpt

            // Patch latest candle in-place so chart moves live on every tick
            if !self.candles.isEmpty {
                var updated = self.candles
                let last = updated[updated.count - 1]
                updated[updated.count - 1] = CandleBar(
                    date: last.date,
                    open: last.open,
                    high: max(last.high, active.price),
                    low: min(last.low, active.price),
                    close: active.price,
                    volume: last.volume
                )
                self.candles = updated
            }
            if !self.dailyBars.isEmpty {
                var updatedD = self.dailyBars
                let last = updatedD[updatedD.count - 1]
                updatedD[updatedD.count - 1] = CandleBar(
                    date: last.date,
                    open: last.open,
                    high: max(last.high, active.price),
                    low: min(last.low, active.price),
                    close: active.price,
                    volume: last.volume
                )
                self.dailyBars = updatedD
            }

            recomputeSignals(active: active, dxyOpt: dxyOpt)
            self.isConnected = true
            self.errorMessage = nil
            self.lastRefreshText = Self.formatTime(Date())
        } catch {
            // Keep existing quote visible on transient tick hiccup
        }
    }

    func refreshAll(silent: Bool = false) async {
        guard !isTickInFlight else { return }
        isTickInFlight = true
        defer { isTickInFlight = false }

        if !silent { isLoading = true }
        defer { isLoading = false }

        do {
            let result = try await service.fetchAll(
                selectedSymbol: selectedSymbol,
                period: selectedPeriod
            )
            self.activeQuote = result.active
            self.marketList = result.list
            self.candles = result.candles
            self.dailyBars = result.dailyBars
            self.dxyQuote = result.dxyQuote
            self.lastKlineRefresh = Date()

            recomputeSignals(active: result.active, dxyOpt: result.dxyQuote)
            self.isConnected = true
            self.errorMessage = nil
            self.lastRefreshText = Self.formatTime(Date())
        } catch {
            self.isConnected = false
            self.errorMessage = error.localizedDescription
        }
    }

    private func recomputeSignals(active: GoldQuote, dxyOpt: GoldQuote?) {
        let structRes = ForecastEngine.analyzeStructure(bars: self.candles, currentPrice: active.price)
        let shortRes = ForecastEngine.computeShortTerm(bars: self.candles, currentPrice: active.price)
        let longRes = ForecastEngine.computeLongTerm(
            dailyBars: self.dailyBars,
            currentPrice: active.price,
            dxyQuote: dxyOpt
        )
        let aiRes = ForecastEngine.evaluateAIRiskRadar(
            currentPrice: active.price,
            dailyBars: self.dailyBars,
            dxyQuote: dxyOpt,
            atr: longRes?.atr ?? 8.0
        )

        self.structure = structRes
        self.shortTermForecast = shortRes
        self.longTermForecast = longRes
        self.aiRadar = aiRes

        if liveActivityEnabled {
            let targetQuote = self.marketList.first { $0.symbolKey == selectedSymbol } ?? active
            GoldLiveActivityManager.shared.startOrUpdate(
                quote: targetQuote,
                bias: structRes?.bias.rawValue ?? "震荡",
                enabled: true
            )
        }

        AlertManager.shared.evaluateAlerts(
            quote: active,
            structure: structRes,
            shortTerm: shortRes,
            longTerm: longRes,
            alertsEnabled: alertsEnabled,
            shortBullAlertEnabled: shortBullAlertEnabled,
            longEntryAlertEnabled: longEntryAlertEnabled,
            signalAlertEnabled: signalAlertEnabled
        )
    }

    private static func formatTime(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        return fmt.string(from: date)
    }
}
