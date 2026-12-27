import Foundation

enum GoldServiceError: LocalizedError {
    case invalidURL
    case badServerResponse(Int, String)
    case networkError(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "请求地址无效"
        case .badServerResponse(let code, let message):
            return "行情接口异常 (\(code)): \(message)"
        case .networkError(let err):
            return "网络连接失败: \(err.localizedDescription)"
        }
    }
}

struct GoldContractMeta {
    let symbolKey: String
    let code: String
    let name: String
    let exchange: String
    let unit: String

    static let all: [GoldContractMeta] = [
        GoldContractMeta(symbolKey: "CZB-JCJ", code: "CZB-JCJ", name: "浙商积存金", exchange: "人民币现货", unit: "元/克"),
        GoldContractMeta(symbolKey: "XAUUSD", code: "XAU/USD", name: "伦敦金", exchange: "国际现货黄金", unit: "美元/盎司"),
        GoldContractMeta(symbolKey: "DXY", code: "DXY", name: "美元指数", exchange: "ICE 美元指数", unit: "点"),
    ]

    static func find(_ symbolKey: String) -> GoldContractMeta {
        all.first { $0.symbolKey.uppercased() == symbolKey.uppercased() } ?? all[0]
    }
}

final class GoldBridgeService {
    private let session: URLSession

    private static let jdRealtimeURL = "https://api.jdjygold.com/gw2/generic/jrm/h5/m/stdLatestPrice?productSku=1961543816"
    private static let jdBaseURL = "https://ms.jr.jd.com/gw2/generic/ugActs/h5/m"
    private static let binanceTickerURL = "https://data-api.binance.vision/api/v3/ticker/24hr?symbol=PAXGUSDT"
    private static let binancePAXGTemplate = "https://data-api.binance.vision/api/v3/klines?symbol=PAXGUSDT&interval=%@&limit=%d"
    private static let okxPAXGTemplate = "https://www.okx.com/api/v5/market/candles?instId=PAXG-USDT&bar=%@&limit=%d"
    private static let sinaDxyRTURL = "https://hq.sinajs.cn/list=DINIW"
    private static let emDxyRTURL = "https://push2.eastmoney.com/api/qt/stock/get?secid=100.UDI&fields=f43,f44,f45,f46,f57,f58,f60,f169,f170"
    private static let emDxyKlineURL = "https://push2his.eastmoney.com/api/qt/stock/kline/get?secid=100.UDI&klt=101&fqt=1&lmt=60&end=20500101&fields1=f1,f2,f3,f4,f5,f6&fields2=f51,f52,f53,f54,f55"

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 12
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15"
        ]
        self.session = URLSession(configuration: config)
    }

    func fetchQuotesOnly() async throws -> (list: [GoldQuote], dxyQuote: GoldQuote?) {
        async let zheshangTask = fetchJDZheshangRealtime()
        async let xauTask = fetchLondonGoldRealtime()
        async let dxyTask = fetchDxyRealtime()
        let (zheshangOpt, xauOpt, dxyOpt) = await (zheshangTask, xauTask, dxyTask)
        var list: [GoldQuote] = []
        if let q = zheshangOpt { list.append(q) }
        if let q = xauOpt { list.append(q) }
        if let q = dxyOpt { list.append(q) }
        guard !list.isEmpty else {
            throw GoldServiceError.badServerResponse(0, "无法获取实时行情，请检查网络")
        }
        return (list, dxyOpt)
    }

    func fetchAll(selectedSymbol: String, period: KlinePeriod) async throws -> (
        active: GoldQuote,
        list: [GoldQuote],
        candles: [CandleBar],
        dailyBars: [CandleBar],
        bars4h: [CandleBar],
        bars30m: [CandleBar],
        dxyQuote: GoldQuote?
    ) {
        let meta = GoldContractMeta.find(selectedSymbol)

        async let zheshangTask = fetchJDZheshangRealtime()
        async let xauTask = fetchLondonGoldRealtime()
        async let dxyTask = fetchDxyRealtime()

        let (zheshangOpt, xauOpt, dxyOpt) = await (zheshangTask, xauTask, dxyTask)

        var list: [GoldQuote] = []
        if let q = zheshangOpt { list.append(q) }
        if let q = xauOpt { list.append(q) }
        if let q = dxyOpt { list.append(q) }

        guard !list.isEmpty else {
            throw GoldServiceError.badServerResponse(0, "无法获取实时行情，请检查网络")
        }

        let active = list.first { $0.symbolKey == meta.symbolKey } ?? list[0]

        async let selectedCandlesTask = fetchKlines(
            period: period,
            symbolKey: active.symbolKey,
            anchorPrice: active.price,
            yesterdayClose: active.prevClose
        )
        async let dailyBarsTask = fetchKlines(
            period: .day,
            symbolKey: active.symbolKey,
            anchorPrice: active.price,
            yesterdayClose: active.prevClose
        )
        async let bars4hTask = fetchKlines(
            period: .h4,
            symbolKey: active.symbolKey,
            anchorPrice: active.price,
            yesterdayClose: active.prevClose
        )
        async let bars30mTask = fetchKlines(
            period: .m30,
            symbolKey: active.symbolKey,
            anchorPrice: active.price,
            yesterdayClose: active.prevClose
        )

        let (candles, dailyBars, bars4h, bars30m) = await (selectedCandlesTask, dailyBarsTask, bars4hTask, bars30mTask)
        return (active, list, candles, dailyBars, bars4h, bars30m, dxyOpt)
    }

    // MARK: - Realtime Quotes

    private func fetchJDZheshangRealtime() async -> GoldQuote? {
        guard let data = try? await getData(urlString: Self.jdRealtimeURL, timeout: 5.0),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["success"] as? Bool) == true,
              let resultData = json["resultData"] as? [String: Any],
              let datas = resultData["datas"] as? [String: Any]
        else { return nil }

        let price = Self.toDouble(datas["price"])
        guard price > 0 else { return nil }
        let prev = Self.toDouble(datas["yesterdayPrice"])
        let amt = Self.toDouble(datas["upAndDownAmt"])
        let rateStr = (datas["upAndDownRate"] as? String ?? "0").replacingOccurrences(of: "%", with: "")
        let pct = Self.toDouble(rateStr)
        let meta = GoldContractMeta.find("CZB-JCJ")

        return GoldQuote(
            symbol: meta.code,
            symbolKey: meta.symbolKey,
            name: meta.name,
            exchange: meta.exchange,
            unit: meta.unit,
            price: price,
            change: amt,
            changePercent: pct,
            open: prev > 0 ? prev : price,
            high: max(price, prev > 0 ? prev : price),
            low: min(price, prev > 0 ? prev : price),
            prevClose: prev > 0 ? prev : price,
            volume: 0,
            amount: 0,
            updatedAt: Self.isoNow()
        )
    }

    private func fetchLondonGoldRealtime() async -> GoldQuote? {
        let meta = GoldContractMeta.find("XAUUSD")
        if let data = try? await getData(urlString: Self.binanceTickerURL, timeout: 4.5),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let price = Self.toDouble(json["lastPrice"])
            if price > 0 {
                let prev = Self.toDouble(json["prevClosePrice"])
                let openP = Self.toDouble(json["openPrice"])
                let highP = Self.toDouble(json["highPrice"])
                let lowP = Self.toDouble(json["lowPrice"])
                let chg = Self.toDouble(json["priceChange"])
                let pct = Self.toDouble(json["priceChangePercent"])
                return GoldQuote(
                    symbol: meta.code,
                    symbolKey: meta.symbolKey,
                    name: meta.name,
                    exchange: meta.exchange,
                    unit: meta.unit,
                    price: price,
                    change: chg,
                    changePercent: pct,
                    open: openP > 0 ? openP : price,
                    high: highP > 0 ? highP : price,
                    low: lowP > 0 ? lowP : price,
                    prevClose: prev > 0 ? prev : price,
                    volume: Int(Self.toDouble(json["volume"])),
                    amount: 0,
                    updatedAt: Self.isoNow()
                )
            }
        }

        // OKX fallback
        if let bars = try? await fetchOKXKlines(bar: "1m", limit: 2), let last = bars.last {
            let prev = bars.first?.close ?? last.open
            let chg = last.close - prev
            let pct = prev > 0 ? (chg / prev) * 100.0 : 0.0
            return GoldQuote(
                symbol: meta.code,
                symbolKey: meta.symbolKey,
                name: meta.name,
                exchange: meta.exchange,
                unit: meta.unit,
                price: last.close,
                change: chg,
                changePercent: pct,
                open: last.open,
                high: last.high,
                low: last.low,
                prevClose: prev,
                volume: 0,
                amount: 0,
                updatedAt: Self.isoNow()
            )
        }
        return nil
    }

    private func fetchDxyRealtime() async -> GoldQuote? {
        let meta = GoldContractMeta.find("DXY")
        // 1. Sina DINIW (primary)
        if let data = try? await getData(
            urlString: Self.sinaDxyRTURL,
            timeout: 4.5,
            headers: ["Referer": "https://finance.sina.com.cn"]
        ), let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) {
            if let q1 = text.firstIndex(of: "\""), let q2 = text.lastIndex(of: "\""), q1 < q2 {
                let inner = String(text[text.index(after: q1)..<q2])
                let parts = inner.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                if parts.count >= 9 {
                    let price = Self.toDouble(parts[8]) > 0 ? Self.toDouble(parts[8]) : Self.toDouble(parts[1])
                    if price > 0 {
                        let prev = Self.toDouble(parts[3]) > 0 ? Self.toDouble(parts[3]) : price
                        let openP = Self.toDouble(parts[5]) > 0 ? Self.toDouble(parts[5]) : prev
                        let highP = Self.toDouble(parts[6]) > 0 ? Self.toDouble(parts[6]) : price
                        let lowP = Self.toDouble(parts[7]) > 0 ? Self.toDouble(parts[7]) : price
                        let chg = price - prev
                        let pct = prev > 0 ? (chg / prev) * 100.0 : 0.0
                        return GoldQuote(
                            symbol: meta.code,
                            symbolKey: meta.symbolKey,
                            name: meta.name,
                            exchange: meta.exchange,
                            unit: meta.unit,
                            price: price,
                            change: chg,
                            changePercent: pct,
                            open: openP,
                            high: highP,
                            low: lowP,
                            prevClose: prev,
                            volume: 0,
                            amount: 0,
                            updatedAt: Self.isoNow()
                        )
                    }
                }
            }
        }

        // 2. Eastmoney 100.UDI fallback
        if let data = try? await getData(
            urlString: Self.emDxyRTURL,
            timeout: 4.0,
            headers: ["Referer": "https://quote.eastmoney.com/"]
        ),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let d = json["data"] as? [String: Any] {
            let price = Self.toDouble(d["f43"]) / 100.0
            if price > 0 {
                let prev = Self.toDouble(d["f60"]) / 100.0
                let openP = Self.toDouble(d["f46"]) / 100.0
                let highP = Self.toDouble(d["f44"]) / 100.0
                let lowP = Self.toDouble(d["f45"]) / 100.0
                let chg = Self.toDouble(d["f169"]) / 100.0
                let pct = Self.toDouble(d["f170"]) / 100.0
                return GoldQuote(
                    symbol: meta.code,
                    symbolKey: meta.symbolKey,
                    name: meta.name,
                    exchange: meta.exchange,
                    unit: meta.unit,
                    price: price,
                    change: chg,
                    changePercent: pct,
                    open: openP > 0 ? openP : prev,
                    high: highP > 0 ? highP : price,
                    low: lowP > 0 ? lowP : price,
                    prevClose: prev > 0 ? prev : price,
                    volume: 0,
                    amount: 0,
                    updatedAt: Self.isoNow()
                )
            }
        }
        return nil
    }

    // MARK: - K-lines

    private func fetchKlines(
        period: KlinePeriod,
        symbolKey: String,
        anchorPrice: Double,
        yesterdayClose: Double
    ) async -> [CandleBar] {
        // DXY daily K-line
        if symbolKey == "DXY" {
            if let bars = try? await fetchDxyKlines(), !bars.isEmpty {
                return fuseRealtime(bars: bars, rtPrice: anchorPrice, yesterdayClose: yesterdayClose)
            }
            return []
        }

        // Daily K-line
        if period == .day {
            if symbolKey == "CZB-JCJ" {
                for code in ["CZB-JCJ", "WG-JDAU", "SGE-Au99.99"] {
                    if let bars = try? await fetchJDDailyKlines(stockCode: code, limit: 90), !bars.isEmpty {
                        return fuseRealtime(bars: bars, rtPrice: anchorPrice, yesterdayClose: yesterdayClose)
                    }
                }
            } else {
                if let bars = try? await fetchBinanceKlines(interval: "1d", limit: 90), !bars.isEmpty {
                    return bars
                }
            }
        }

        // Realtime (1m) / 5m / 15m / 1h / 4h
        if let rawBars = try? await fetchBinanceKlines(interval: period.binanceInterval, limit: period.fetchLimit), rawBars.count >= 5 {
            if symbolKey == "CZB-JCJ" {
                return anchorBars(rawBars, toPrice: anchorPrice)
            }
            return rawBars
        }
        if let rawBars = try? await fetchOKXKlines(bar: period.okxBar, limit: period.fetchLimit), rawBars.count >= 5 {
            if symbolKey == "CZB-JCJ" {
                return anchorBars(rawBars, toPrice: anchorPrice)
            }
            return rawBars
        }
        return []
    }

    private func fetchDxyKlines() async throws -> [CandleBar] {
        let data = try await getData(
            urlString: Self.emDxyKlineURL,
            timeout: 5.0,
            headers: ["Referer": "https://quote.eastmoney.com/"]
        )
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = json["data"] as? [String: Any],
              let rows = body["klines"] as? [String]
        else { return [] }

        return rows.compactMap { row in
            let p = row.split(separator: ",").map(String.init)
            guard p.count >= 5 else { return nil }
            return CandleBar(
                date: p[0],
                open: Self.toDouble(p[1]),
                high: Self.toDouble(p[3]),
                low: Self.toDouble(p[4]),
                close: Self.toDouble(p[2]),
                volume: 0
            )
        }
    }

    private func fetchJDDailyKlines(stockCode: String, limit: Int) async throws -> [CandleBar] {
        let body: [String: Any] = ["paramMap": ["stockCode": stockCode, "kType": "day"]]
        let data = try await postJSON(urlString: "\(Self.jdBaseURL)/queryStockKLine", body: body, timeout: 6.0)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["success"] as? Bool) == true,
              let resultData = json["resultData"] as? [String: Any],
              let d = resultData["data"] as? [String: Any],
              let raw = d["kLineDtoList"] as? [[String: Any]]
        else { return [] }

        let bars: [CandleBar] = raw.compactMap { item in
            guard let date = item["date"] as? String else { return nil }
            let o = Self.toDouble(item["open"])
            let c = Self.toDouble(item["close"])
            let h = Self.toDouble(item["high"])
            let l = Self.toDouble(item["low"])
            guard c > 0 else { return nil }
            return CandleBar(date: date, open: o, high: max(h, o, c), low: min(l, o, c), close: c, volume: Self.toDouble(item["volume"]))
        }
        return Array(bars.suffix(limit))
    }

    private func fetchBinanceKlines(interval: String, limit: Int) async throws -> [CandleBar] {
        let urlStr = String(format: Self.binancePAXGTemplate, interval, min(limit, 1000))
        let data = try await getData(urlString: urlStr, timeout: 4.5)
        guard let raw = try JSONSerialization.jsonObject(with: data) as? [[Any]] else { return [] }
        let nowMs = Date().timeIntervalSince1970 * 1000.0

        return raw.compactMap { k in
            guard k.count >= 7 else { return nil }
            let tsMs = Self.toDouble(k[0])
            let closeMs = Self.toDouble(k[6])
            let dt = Self.formatBJTime(ms: tsMs, includeDate: interval == "1d" || interval == "4h")
            let o = Self.toDouble(k[1])
            let h = Self.toDouble(k[2])
            let l = Self.toDouble(k[3])
            let c = Self.toDouble(k[4])
            let v = Self.toDouble(k[5])
            guard c > 0 else { return nil }
            return CandleBar(date: dt, open: o, high: h, low: l, close: c, volume: v, isClosed: closeMs <= nowMs)
        }
    }

    private func fetchOKXKlines(bar: String, limit: Int) async throws -> [CandleBar] {
        let urlStr = String(format: Self.okxPAXGTemplate, bar, min(limit, 300))
        let data = try await getData(urlString: urlStr, timeout: 4.5)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = json["data"] as? [[Any]]
        else { return [] }
        let nowMs = Date().timeIntervalSince1970 * 1000.0
        let barMs: Double = {
            switch bar {
            case "1m": return 60_000
            case "5m": return 5 * 60_000
            case "15m": return 15 * 60_000
            case "30m": return 30 * 60_000
            case "1H": return 60 * 60_000
            case "4H": return 4 * 60 * 60_000
            default: return 24 * 60 * 60_000
            }
        }()

        return raw.reversed().compactMap { k in
            guard k.count >= 6 else { return nil }
            let tsMs = Self.toDouble(k[0])
            let dt = Self.formatBJTime(ms: tsMs, includeDate: bar == "1D" || bar == "4H")
            let o = Self.toDouble(k[1])
            let h = Self.toDouble(k[2])
            let l = Self.toDouble(k[3])
            let c = Self.toDouble(k[4])
            let v = Self.toDouble(k[5])
            guard c > 0 else { return nil }
            return CandleBar(date: dt, open: o, high: h, low: l, close: c, volume: v, isClosed: (tsMs + barMs) <= nowMs)
        }
    }

    // MARK: - Helpers

    private func anchorBars(_ bars: [CandleBar], toPrice targetPrice: Double) -> [CandleBar] {
        guard targetPrice > 0, let lastClose = bars.last?.close, lastClose > 0 else { return bars }
        let ratio = targetPrice / lastClose
        return bars.map { b in
            CandleBar(
                date: b.date,
                open: round(b.open * ratio * 100) / 100,
                high: round(b.high * ratio * 100) / 100,
                low: round(b.low * ratio * 100) / 100,
                close: round(b.close * ratio * 100) / 100,
                volume: b.volume,
                isClosed: b.isClosed
            )
        }
    }

    private func fuseRealtime(bars: [CandleBar], rtPrice: Double, yesterdayClose: Double) -> [CandleBar] {
        guard rtPrice > 0, !bars.isEmpty else { return bars }
        var fused = bars
        let today = Self.bjDateString()
        let last = fused[fused.count - 1]
        if last.date == today {
            fused[fused.count - 1] = CandleBar(
                date: last.date,
                open: last.open,
                high: max(last.high, rtPrice),
                low: min(last.low, rtPrice),
                close: rtPrice,
                volume: last.volume,
                isClosed: false
            )
        } else {
            let openP = yesterdayClose > 0 ? yesterdayClose : last.close
            fused.append(CandleBar(
                date: today,
                open: openP,
                high: max(openP, rtPrice),
                low: min(openP, rtPrice),
                close: rtPrice,
                volume: 1,
                isClosed: false
            ))
        }
        return fused
    }

    private func getData(urlString: String, timeout: TimeInterval, headers: [String: String] = [:]) async throws -> Data {
        guard let url = URL(string: urlString) else { throw GoldServiceError.invalidURL }
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        req.cachePolicy = .reloadIgnoringLocalCacheData
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw GoldServiceError.badServerResponse(http.statusCode, HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
        }
        return data
    }

    private func postJSON(urlString: String, body: [String: Any], timeout: TimeInterval) async throws -> Data {
        guard let url = URL(string: urlString) else { throw GoldServiceError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw GoldServiceError.badServerResponse(http.statusCode, HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
        }
        return data
    }

    private static func toDouble(_ value: Any?) -> Double {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let s = value as? String { return Double(s) ?? 0 }
        if let n = value as? NSNumber { return n.doubleValue }
        return 0
    }

    private static func formatBJTime(ms: Double, includeDate: Bool) -> String {
        let date = Date(timeIntervalSince1970: ms / 1000.0)
        let fmt = DateFormatter()
        fmt.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        fmt.dateFormat = includeDate ? "MM-dd HH:mm" : "HH:mm"
        return fmt.string(from: date)
    }

    private static func bjDateString() -> String {
        let fmt = DateFormatter()
        fmt.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: Date())
    }

    private static func isoNow() -> String {
        ISO8601DateFormatter().string(from: Date())
    }
}
