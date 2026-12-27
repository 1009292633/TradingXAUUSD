import Foundation

enum KlinePeriod: String, CaseIterable, Identifiable {
    case realtime = "分时"
    case m5 = "5分"
    case m15 = "15分"
    case m30 = "30分"
    case h1 = "1时"
    case h4 = "4时"
    case day = "日K"

    var id: String { rawValue }

    var isLineChart: Bool { self == .realtime }

    var binanceInterval: String {
        switch self {
        case .realtime: return "1m"
        case .m5: return "5m"
        case .m15: return "15m"
        case .m30: return "30m"
        case .h1: return "1h"
        case .h4: return "4h"
        case .day: return "1d"
        }
    }

    var okxBar: String {
        switch self {
        case .realtime: return "1m"
        case .m5: return "5m"
        case .m15: return "15m"
        case .m30: return "30m"
        case .h1: return "1H"
        case .h4: return "4H"
        case .day: return "1D"
        }
    }

    var durationMs: Double {
        switch self {
        case .realtime: return 60_000
        case .m5: return 5 * 60_000
        case .m15: return 15 * 60_000
        case .m30: return 30 * 60_000
        case .h1: return 60 * 60_000
        case .h4: return 4 * 60 * 60_000
        case .day: return 24 * 60 * 60_000
        }
    }

    var fetchLimit: Int {
        switch self {
        case .realtime: return 120
        case .m5, .m15, .m30, .h1, .h4: return 90
        case .day: return 90
        }
    }
}

struct CandleBar: Codable, Identifiable, Equatable {
    var id: String { date }
    let date: String
    let open: Double
    let high: Double
    let low: Double
    let close: Double
    let volume: Double
    var isClosed: Bool = true

    var isUp: Bool { close >= open }
}

enum StructureBias: String, Equatable {
    case bullish = "看多"
    case bearish = "看空"
    case neutral = "震荡"
}

struct StructureAnalysis: Equatable {
    let bias: StructureBias
    let patternName: String
    let detail: String
    let basisLabel: String
    let support: Double?
    let resistance: Double?
}

struct ShortTermForecast: Equatable {
    let bias: StructureBias
    let title: String
    let summary: String
    let basisTime: String
    let isAlignedWith4H: Bool
    let filterNote: String
    let support: Double
    let resistance: Double
}

struct LongTermForecast: Equatable {
    let regime: String
    let regimeDesc: String
    let leftRange: String
    let leftConfirmTrigger: Double
    let leftStop: Double
    let leftTarget: Double
    let leftStatus: String       // ACTIONABLE / WATCH_KNIFE / TREND_BLOCKED / DXY_BLOCKED / BROKEN / WAITING
    let leftStatusText: String
    let leftEntryReady: Bool
    let rightRange: String
    let rightStop: Double
    let rightTarget: Double
    let rightEntryReady: Bool
    let dxySummary: String
    let dxyIsBullishForGold: Bool?
    let dxyTrend: Int
    let atr: Double
}

struct AIRiskRadarResult: Equatable {
    let bias: StructureBias       // 看多 / 看空 / 震荡
    let criScore: Double          // 0...100 暴跌风险指数
    let strScore: Double          // 0...100 暴涨动能指数
    let metricLabel: String       // 看多->暴涨动能 / 看空->暴跌风险 / 震荡->多空状态
    let metricValueText: String
    let reasons: [String]
    let actionText: String
}

struct GoldQuote: Codable, Identifiable, Equatable {
    var id: String { symbolKey }
    let symbol: String
    let symbolKey: String
    let name: String
    let exchange: String
    let unit: String
    let price: Double
    let change: Double
    let changePercent: Double
    let open: Double
    let high: Double
    let low: Double
    let prevClose: Double
    let volume: Int
    let amount: Double
    let updatedAt: String

    var isUp: Bool { change >= 0 }
}

/// Ported ATR-normalized structure detector & Short/Long forecast engines
/// from ~/Downloads/右侧/core/pattern_ai.py, core/strategy.py, and forecast_area/predictor.py
enum ForecastEngine {
    // MARK: Structure (strictly closed bars)
    static func analyzeStructure(bars: [CandleBar], timeframeLabel: String) -> StructureAnalysis? {
        let closedBars = bars.filter(\.isClosed)
        guard closedBars.count >= 8 else { return nil }
        let window = Array(closedBars.suffix(25))
        let n = window.count
        let refPrice = window.last?.close ?? 0
        let basisDate = window.last?.date ?? ""
        let basisLabel = "\(timeframeLabel) \(basisDate) 收线"
        let highs = window.map(\.high)
        let lows = window.map(\.low)
        let closes = window.map(\.close)
        let atr = computeATR(bars: window, period: 14)
        guard atr > 0, refPrice > 0 else { return nil }

        var valleys: [Int] = []
        if n >= 5 {
            for k in 2..<(n - 2) {
                let slice = lows[(k - 2)...(k + 2)]
                if lows[k] == slice.min() {
                    valleys.append(k)
                }
            }
        }

        // 1) Converging triangle
        let slopeH = linearSlope(highs) * Double(n - 1)
        let slopeL = linearSlope(lows) * Double(n - 1)
        if slopeH <= -0.3 * atr && slopeL >= 0.1 * atr {
            let sup = lows.min() ?? refPrice
            let res = highs.max() ?? refPrice
            return StructureAnalysis(
                bias: .neutral,
                patternName: "收敛三角形整理",
                detail: String(format: "区间 %.2f - %.2f", sup, res),
                basisLabel: basisLabel,
                support: sup,
                resistance: res
            )
        }

        // 2) W-Bottom / Breakdown
        for a in valleys {
            for b in valleys where b - a >= 4 {
                let minLow = min(lows[a], lows[b])
                guard minLow > 0 else { continue }
                let diffPct = abs(lows[a] - lows[b]) / minLow
                if diffPct <= 0.009 {
                    let sup = (lows[a] + lows[b]) / 2.0
                    let neck = highs[a...b].max() ?? refPrice
                    if refPrice < sup * 0.9985 {
                        if refPrice < sup * 0.97 { continue }
                        return StructureAnalysis(
                            bias: .bearish,
                            patternName: "双底支撑破位",
                            detail: String(format: "跌破 %.2f，偏空", sup),
                            basisLabel: basisLabel,
                            support: nil,
                            resistance: sup
                        )
                    }
                    let breakout = refPrice > neck
                    return StructureAnalysis(
                        bias: breakout ? .bullish : .neutral,
                        patternName: breakout ? "W底突破颈线" : "W底构筑中",
                        detail: breakout
                            ? String(format: "站上颈线 %.2f · 支撑 %.2f", neck, sup)
                            : String(format: "待破颈线 %.2f · 支撑 %.2f", neck, sup),
                        basisLabel: basisLabel,
                        support: sup,
                        resistance: neck
                    )
                }
            }
        }

        // 3) Box consolidation
        let maxH = highs.max() ?? refPrice
        let minL = lows.min() ?? refPrice
        if (maxH - minL) <= 3.5 * atr {
            return StructureAnalysis(
                bias: .neutral,
                patternName: "箱体整理震荡",
                detail: String(format: "箱体 %.2f - %.2f", minL, maxH),
                basisLabel: basisLabel,
                support: minL,
                resistance: maxH
            )
        }

        // 4) Trend structure (HH/HL vs LH/LL + EMA20)
        let ema20 = computeEMA(values: closes, period: min(20, closes.count))
        let mid = n / 2
        let firstHalfH = highs[..<mid].max() ?? refPrice
        let secondHalfH = highs[mid...].max() ?? refPrice
        let firstHalfL = lows[..<mid].min() ?? refPrice
        let secondHalfL = lows[mid...].min() ?? refPrice

        if secondHalfH > firstHalfH && secondHalfL >= firstHalfL && refPrice >= ema20 {
            return StructureAnalysis(
                bias: .bullish,
                patternName: "多头抬高结构 (HH/HL)",
                detail: String(format: "站稳 EMA20 %.2f", ema20),
                basisLabel: basisLabel,
                support: secondHalfL,
                resistance: maxH
            )
        }
        if secondHalfH <= firstHalfH && secondHalfL < firstHalfL && refPrice < ema20 {
            return StructureAnalysis(
                bias: .bearish,
                patternName: "空头压低结构 (LH/LL)",
                detail: String(format: "承压 EMA20 %.2f", ema20),
                basisLabel: basisLabel,
                support: minL,
                resistance: secondHalfH
            )
        }

        return StructureAnalysis(
            bias: refPrice >= ema20 ? .bullish : .bearish,
            patternName: refPrice >= ema20 ? "均线上方偏多" : "均线下方偏空",
            detail: String(format: "EMA20 %.2f · 区间 %.2f - %.2f", ema20, minL, maxH),
            basisLabel: basisLabel,
            support: minL,
            resistance: maxH
        )
    }

    // MARK: Short-term Reference (30m closed + 4H closed trend/MACD filter)
    static func computeShortTerm(bars30m: [CandleBar], bars4h: [CandleBar]) -> ShortTermForecast? {
        let c30 = bars30m.filter(\.isClosed)
        let c4h = bars4h.filter(\.isClosed)
        guard c30.count >= 28, let last30 = c30.last else { return nil }

        let closes30 = c30.map(\.close)
        let lastPrice = last30.close
        let ema5_30 = computeEMA(values: closes30, period: 5)
        let ema10_30 = computeEMA(values: closes30, period: 10)
        let ema20_30 = computeEMA(values: closes30, period: 20)
        let (dif30, dea30) = computeMACD(values: closes30)

        let window = c30.suffix(20)
        let sup = window.map(\.low).min() ?? lastPrice
        let res = window.map(\.high).max() ?? lastPrice
        let basisTime = "30分 \(last30.date) 收线"

        // 4H filter (closed bars only)
        var ok4H = false
        var above4HEma20 = false
        var note4H = "4H 数据不足"
        if c4h.count >= 28, let last4h = c4h.last {
            let closes4h = c4h.map(\.close)
            let ema20_4h = computeEMA(values: closes4h, period: 20)
            let (dif4h, dea4h) = computeMACD(values: closes4h)
            above4HEma20 = last4h.close >= ema20_4h
            ok4H = above4HEma20 && dif4h >= dea4h
            note4H = ok4H
                ? "4H \(last4h.date) 收线多头共振"
                : (above4HEma20 ? "4H MACD 偏弱（仅观察）" : "4H 位于 EMA20 下方（过滤短多）")
        }

        let m30Bull = lastPrice > ema20_30 && dif30 > dea30 && ema5_30 > ema10_30
        let m30Bear = lastPrice < ema20_30 && dif30 < dea30

        if ok4H && m30Bull {
            return ShortTermForecast(
                bias: .bullish,
                title: "顺势偏多参考（仅参考）",
                summary: String(format: "30分站稳 EMA20(%.2f) 且 MACD 多头，关注压力 %.2f", ema20_30, res),
                basisTime: basisTime,
                isAlignedWith4H: true,
                filterNote: note4H,
                support: sup,
                resistance: res
            )
        } else if (!above4HEma20 && !c4h.isEmpty) || m30Bear {
            return ShortTermForecast(
                bias: .bearish,
                title: "短线偏空/防守（仅参考）",
                summary: String(format: "动能承压 EMA20(%.2f)，留意下方支撑 %.2f", ema20_30, sup),
                basisTime: basisTime,
                isAlignedWith4H: !above4HEma20,
                filterNote: note4H,
                support: sup,
                resistance: res
            )
        } else {
            return ShortTermForecast(
                bias: .neutral,
                title: "短线震荡观望（仅参考）",
                summary: String(format: "区间 %.2f - %.2f，等待 30分/4H 收线共振", sup, res),
                basisTime: basisTime,
                isAlignedWith4H: false,
                filterNote: note4H,
                support: sup,
                resistance: res
            )
        }
    }

    // MARK: Long-term Forecast (Daily ATR(18) + MA5/10/20 + DXY filter)
    static func computeLongTerm(dailyBars: [CandleBar], currentPrice: Double, dxyQuote: GoldQuote?) -> LongTermForecast? {
        guard dailyBars.count >= 22, currentPrice > 0 else { return nil }
        let closed = Array(dailyBars.dropLast())
        let atr = max(computeATR(bars: closed, period: 18), 0.5)
        let ma5 = computeMA(bars: dailyBars, period: 5)
        let ma10 = computeMA(bars: dailyBars, period: 10)
        let ma20 = computeMA(bars: dailyBars, period: 20)
        let ma20Prev5 = computeMA(bars: dailyBars, period: 20, offset: 5)
        let ma20Slope = ma20 - ma20Prev5
        let maDiffRatio = abs(ma5 - ma10) / max(atr, 0.1)

        let regime: String
        let regimeDesc: String
        if maDiffRatio < 0.4 {
            regime = "箱体震荡"
            regimeDesc = "均线粘合，适合区间低吸与突破顺势"
        } else if currentPrice > ma5 && ma5 > ma10 && ma20Slope >= 0 {
            regime = "多头推进"
            regimeDesc = "均线多头发散，趋势延续概率高"
        } else if ma20Slope >= 0 && currentPrice < ma10 {
            regime = "多头回踩"
            regimeDesc = "上升中枢技术回踩，关注左侧支撑企稳"
        } else if ma20Slope < 0 && currentPrice < ma20 {
            regime = "空头下挫"
            regimeDesc = "MA20 下行压制，控仓防守"
        } else {
            regime = "震荡分化"
            regimeDesc = "短中期分歧，以关键点位观察为主"
        }

        let hist20 = closed.suffix(20)
        let supAnchor = hist20.map(\.low).min() ?? currentPrice
        let leftLower = supAnchor - 0.25 * atr
        let leftUpper = supAnchor + 0.60 * atr
        let leftStop = supAnchor - 0.75 * atr
        let leftTarget = supAnchor + 1.20 * atr

        let rawBreak = max(ma5, ma10)
        let rightLower = rawBreak + 0.10 * atr
        let rightUpper = rawBreak + 0.65 * atr
        let rightStop = rawBreak - 0.30 * atr
        let rightTarget = rawBreak + 1.50 * atr

        let dxySummary: String
        let dxyBullishForGold: Bool?
        let dxyTrend: Int
        if let dxy = dxyQuote {
            if dxy.changePercent <= -0.15 {
                dxySummary = String(format: "美元指数走弱 (%+.2f%%)，支撑黄金多头", dxy.changePercent)
                dxyBullishForGold = true
                dxyTrend = -1
            } else if dxy.changePercent >= 0.08 {
                dxySummary = String(format: "美元指数走强 (%+.2f%%)，压制黄金上行", dxy.changePercent)
                dxyBullishForGold = false
                dxyTrend = 1
            } else {
                dxySummary = String(format: "美元指数横盘 (%+.2f%%)，中性影响", dxy.changePercent)
                dxyBullishForGold = nil
                dxyTrend = 0
            }
        } else {
            dxySummary = "美元指数中性"
            dxyBullishForGold = nil
            dxyTrend = 0
        }

        // Exact entry-timing rules ported from core/strategy.py
        let leftConfirmTrigger = supAnchor + 0.15 * atr
        let leftTrendOK = ma20Slope >= -0.5 * atr
        let leftStatus: String
        let leftStatusText: String
        if currentPrice < leftStop {
            leftStatus = "BROKEN"
            leftStatusText = "破位失效(禁买)"
        } else if currentPrice >= leftConfirmTrigger && currentPrice <= leftUpper {
            if dxyTrend == 1 {
                leftStatus = "DXY_BLOCKED"
                leftStatusText = "DXY压制(观望)"
            } else if !leftTrendOK {
                leftStatus = "TREND_BLOCKED"
                leftStatusText = "跌势未止(禁接刀)"
            } else {
                leftStatus = "ACTIONABLE"
                leftStatusText = "企稳可跟进"
            }
        } else if currentPrice >= leftLower && currentPrice < leftConfirmTrigger {
            leftStatus = "WATCH_KNIFE"
            leftStatusText = "寻底中(禁接刀)"
        } else {
            leftStatus = "WAITING"
            leftStatusText = "等待回踩"
        }

        let leftEntryReady = (leftStatus == "ACTIONABLE")
        let rightEntryReady = (currentPrice >= rightLower && currentPrice <= rightUpper && ma20Slope >= 0 && dxyTrend != 1)

        return LongTermForecast(
            regime: regime,
            regimeDesc: regimeDesc,
            leftRange: String(format: "%.2f - %.2f", leftLower, leftUpper),
            leftConfirmTrigger: leftConfirmTrigger,
            leftStop: leftStop,
            leftTarget: leftTarget,
            leftStatus: leftStatus,
            leftStatusText: leftStatusText,
            leftEntryReady: leftEntryReady,
            rightRange: String(format: "%.2f - %.2f", rightLower, rightUpper),
            rightStop: rightStop,
            rightTarget: rightTarget,
            rightEntryReady: rightEntryReady,
            dxySummary: dxySummary,
            dxyIsBullishForGold: dxyBullishForGold,
            dxyTrend: dxyTrend,
            atr: atr
        )
    }

    // MARK: AI Risk Radar (ported line-for-line from ~/Downloads/右侧/core/risk_radar.py)
    static func evaluateAIRiskRadar(
        currentPrice: Double,
        dailyBars: [CandleBar],
        dxyQuote: GoldQuote?,
        atr: Double
    ) -> AIRiskRadarResult? {
        guard currentPrice > 0 else { return nil }
        let closes = dailyBars.count >= 5 ? dailyBars.map(\.close) : Array(repeating: currentPrice, count: 20)
        let n = closes.count
        let curP = currentPrice

        let ret1 = (n >= 2 && closes[n - 2] > 0) ? (curP - closes[n - 2]) / closes[n - 2] : 0.0
        let ret3 = (n >= 4 && closes[n - 4] > 0) ? (curP - closes[n - 4]) / closes[n - 4] : ret1
        let ret5 = (n >= 6 && closes[n - 6] > 0) ? (curP - closes[n - 6]) / closes[n - 6] : ret3
        let ret20 = (n >= 20 && closes[0] > 0) ? (curP - closes[0]) / closes[0] : ret5

        let ma20Slice = closes.suffix(min(n, 20))
        let ma20 = ma20Slice.reduce(0.0, +) / Double(max(ma20Slice.count, 1))
        let bias20 = ma20 > 0 ? (curP - ma20) / ma20 : 0.0
        let atrPct = (atr > 0 ? atr : 8.0) / curP

        let dxyChg = (dxyQuote?.changePercent ?? 0.0) / 100.0
        let dxyTrend: Double
        if let dxy = dxyQuote {
            dxyTrend = dxy.changePercent <= -0.15 ? -1.0 : (dxy.changePercent >= 0.08 ? 1.0 : 0.0)
        } else {
            dxyTrend = 0.0
        }

        // Factor A: DXY suppression
        let fDxy = tanh(120.0 * dxyChg + 0.45 * dxyTrend)
        // Factor B: Overbought exhaustion
        let fOverbought = bias20 > 0.015 ? max(0.0, tanh(30.0 * (bias20 - 0.015) - 20.0 * ret3)) : 0.0
        // Factor C: ATR volatility expansion
        let fAtr = tanh((atrPct - 0.011) / 0.003)
        // Factor D: Downside breakdown inertia
        let fDown: Double
        if bias20 < -0.01 {
            let reboundRelief = max(0.0, ret1 * 25.0)
            fDown = max(0.0, tanh(18.0 * (-bias20) + 15.0 * max(0.0, -ret5) - reboundRelief))
        } else {
            fDown = 0.0
        }

        let logitCRI = -0.75 + 0.95 * fDxy + 1.10 * fOverbought + 0.55 * fAtr + 0.85 * fDown
        let criProb = 1.0 / (1.0 + exp(-logitCRI)) * 100.0
        let criScore = ((max(3.0, min(97.0, criProb))) * 10.0).rounded() / 10.0

        var reasons: [String] = []
        if fDxy > 0.25 {
            reasons.append("美元处于偏强通道，压制黄金估值中枢")
        } else if fDxy < -0.25 {
            reasons.append("美元走弱破位，形成跨市场利好支撑")
        }
        if fOverbought > 0.25 {
            reasons.append("金价高位超买乖离，动能现滞涨力竭迹象")
        }
        if fAtr > 0.35 {
            reasons.append("真实波幅 ATR 处于较高震荡区间")
        }
        if fDown > 0.25 {
            reasons.append("日线处于均线下方承压整理区间")
        }
        if reasons.isEmpty {
            reasons.append("多空因素平衡，盘面平稳震荡")
        }

        let zStr = -1.6 + 28.0 * max(0.0, bias20) + 20.0 * max(0.0, ret20) - 1.2 * max(0.0, dxyTrend)
        let strProb = 1.0 / (1.0 + exp(-zStr)) * 100.0
        let strScore = ((max(3.0, min(97.0, strProb))) * 10.0).rounded() / 10.0

        let bias: StructureBias
        let metricLabel: String
        let metricValueText: String
        let actionText: String

        if criScore >= 55.0 {
            bias = .bearish
            metricLabel = "暴跌风险"
            metricValueText = String(format: "%.1f%%", criScore)
            actionText = "下行风险偏高，严禁盲目左侧接刀，注意防守。"
        } else if strScore >= 60.0 && criScore < 42.0 {
            bias = .bullish
            metricLabel = "暴涨动能"
            metricValueText = String(format: "%.1f%%", strScore)
            actionText = "上行主升浪动能增强，可顺势持有并放宽止盈空间。"
        } else {
            bias = .neutral
            metricLabel = "市场状态"
            metricValueText = "多空平衡"
            actionText = "极端单边信号暂未触发，按关键支撑/压力位震荡观察。"
        }

        return AIRiskRadarResult(
            bias: bias,
            criScore: criScore,
            strScore: strScore,
            metricLabel: metricLabel,
            metricValueText: metricValueText,
            reasons: reasons,
            actionText: actionText
        )
    }

    // MARK: Math Helpers
    private static func linearSlope(_ vals: [Double]) -> Double {
        let n = vals.count
        guard n >= 2 else { return 0 }
        let dn = Double(n)
        let sumX = dn * (dn - 1) / 2.0
        let sumX2 = (0..<n).reduce(0.0) { $0 + Double($1 * $1) }
        let denom = dn * sumX2 - sumX * sumX
        guard denom != 0 else { return 0 }
        let sumXY = (0..<n).reduce(0.0) { $0 + Double($1) * vals[$1] }
        let sumY = vals.reduce(0.0, +)
        return (dn * sumXY - sumX * sumY) / denom
    }

    private static func computeMA(bars: [CandleBar], period: Int, offset: Int = 0) -> Double {
        let endIdx = bars.count - offset
        guard endIdx >= period, period > 0 else { return bars.last?.close ?? 0 }
        let sub = bars[(endIdx - period)..<endIdx]
        return sub.map(\.close).reduce(0.0, +) / Double(period)
    }

    private static func computeATR(bars: [CandleBar], period: Int) -> Double {
        guard bars.count >= 2 else { return bars.first.map { $0.high - $0.low } ?? 0 }
        var trs: [Double] = []
        for i in 1..<bars.count {
            let cur = bars[i]
            let prevC = bars[i - 1].close
            let tr = max(cur.high - cur.low, max(abs(cur.high - prevC), abs(cur.low - prevC)))
            trs.append(tr)
        }
        let slice = trs.suffix(period)
        return slice.reduce(0.0, +) / Double(max(slice.count, 1))
    }

    private static func computeEMA(values: [Double], period: Int) -> Double {
        guard let first = values.first else { return 0 }
        let k = 2.0 / Double(max(period, 1) + 1)
        var ema = first
        for v in values.dropFirst() {
            ema = v * k + ema * (1.0 - k)
        }
        return ema
    }

    private static func computeMACD(values: [Double], fast: Int = 12, slow: Int = 26, signal: Int = 9) -> (dif: Double, dea: Double) {
        guard !values.isEmpty else { return (0, 0) }
        let kf = 2.0 / Double(fast + 1)
        let ks = 2.0 / Double(slow + 1)
        let ksig = 2.0 / Double(signal + 1)
        var ef = values[0]
        var es = values[0]
        var difSeries: [Double] = []
        for v in values {
            ef = v * kf + ef * (1.0 - kf)
            es = v * ks + es * (1.0 - ks)
            difSeries.append(ef - es)
        }
        var dea = difSeries[0]
        for d in difSeries {
            dea = d * ksig + dea * (1.0 - ksig)
        }
        return (difSeries.last ?? 0, dea)
    }
}
