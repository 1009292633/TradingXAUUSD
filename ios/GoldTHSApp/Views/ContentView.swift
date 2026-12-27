import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = GoldViewModel()
    @State private var showSettings = false

    private let goldAccent = Color(red: 0.95, green: 0.78, blue: 0.32)
    private let upColor = Color(red: 0.94, green: 0.30, blue: 0.28)
    private let downColor = Color(red: 0.16, green: 0.74, blue: 0.45)

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    statusHeader

                    if let quote = viewModel.activeQuote {
                        heroCard(quote)
                        GoldTrendChartView(
                            bars: viewModel.candles,
                            prevClose: quote.prevClose,
                            structure: viewModel.structure,
                            selectedPeriod: viewModel.selectedPeriod,
                            onSelectPeriod: { viewModel.selectPeriod($0) }
                        )
                    } else if viewModel.isLoading {
                        ProgressView("加载中...")
                            .frame(maxWidth: .infinity, minHeight: 220)
                    }

                    if viewModel.showLongTermForecast, let longF = viewModel.longTermForecast {
                        longForecastCard(longF)
                    }

                    if viewModel.showAIForecast, let ai = viewModel.aiRadar {
                        aiForecastCard(ai)
                    }

                    if viewModel.showShortTermForecast, let shortF = viewModel.shortTermForecast {
                        shortForecastCard(shortF)
                    }

                    if let error = viewModel.errorMessage {
                        errorBanner(error)
                    }

                    if !viewModel.marketList.isEmpty {
                        marketListSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(white: 0.06).ignoresSafeArea())
            .navigationTitle("TradingXAUUSD")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .foregroundColor(goldAccent)
                    }
                }
            }
            .refreshable {
                await viewModel.refreshAll()
            }
            .sheet(isPresented: $showSettings) {
                SettingsSheetView(viewModel: viewModel)
            }
            .task {
                await viewModel.refreshAll()
                viewModel.startAutoRefresh()
            }
            .onDisappear {
                viewModel.stopAutoRefresh()
            }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
    }

    private var statusHeader: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(viewModel.isConnected && viewModel.errorMessage == nil ? Color.green : Color.orange)
                .frame(width: 8, height: 8)

            Text(viewModel.isConnected ? "实时" : "连接中")
                .font(.caption.weight(.medium))
                .foregroundColor(.secondary)

            Spacer()

            Text(viewModel.lastRefreshText)
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Capsule().fill(Color(white: 0.12))
        )
    }

    private func heroCard(_ quote: GoldQuote) -> some View {
        let trendColor: Color = quote.isUp ? upColor : downColor
        let sign = quote.change >= 0 ? "+" : ""

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(quote.name)
                            .font(.title3.weight(.bold))
                        Text(quote.symbol)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(goldAccent.opacity(0.18))
                            .foregroundColor(goldAccent)
                            .clipShape(Capsule())
                    }
                    Text(quote.exchange)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Text(quote.unit)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            HStack(alignment: .lastTextBaseline, spacing: 12) {
                Text(String(format: "%.2f", quote.price))
                    .font(.system(size: 42, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundColor(.white)

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(sign)\(String(format: "%.2f", quote.change))")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                    Text("\(sign)\(String(format: "%.2f", quote.changePercent))%")
                        .font(.caption.weight(.semibold).monospacedDigit())
                }
                .foregroundColor(trendColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(trendColor.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            Divider().overlay(Color.white.opacity(0.08))

            HStack {
                metricItem(title: "今开", value: String(format: "%.2f", quote.open))
                Spacer()
                metricItem(title: "昨收", value: String(format: "%.2f", quote.prevClose))
                Spacer()
                metricItem(title: "最高", value: String(format: "%.2f", quote.high))
                Spacer()
                metricItem(title: "最低", value: String(format: "%.2f", quote.low))
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.14), Color(white: 0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(goldAccent.opacity(0.25), lineWidth: 1)
                )
        )
    }

    private func metricItem(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundColor(.white)
        }
    }

    private func shortForecastCard(_ f: ShortTermForecast) -> some View {
        let col: Color = f.bias == .bullish ? upColor : (f.bias == .bearish ? downColor : goldAccent)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("短线参考（30分/4H 收线）")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.secondary)
                Spacer()
                Text(f.bias.rawValue)
                    .font(.caption.weight(.bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(col)
                    .clipShape(Capsule())
            }
            Text(f.title)
                .font(.caption.weight(.semibold))
                .foregroundColor(.white)
            Text(f.summary)
                .font(.caption)
                .foregroundColor(.secondary)
            Text("\(f.basisTime) · \(f.filterNote)")
                .font(.caption2)
                .foregroundColor(f.isAlignedWith4H ? goldAccent : .secondary)
            HStack {
                Text(String(format: "支撑 %.2f", f.support))
                    .foregroundColor(downColor)
                Spacer()
                Text(String(format: "压力 %.2f", f.resistance))
                    .foregroundColor(upColor)
            }
            .font(.caption.monospacedDigit().weight(.medium))
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(white: 0.11))
        )
    }

    private func longForecastCard(_ f: LongTermForecast) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("长线预测")
                    .font(.subheadline.weight(.bold))
                Spacer()
                Text(f.regime)
                    .font(.caption.weight(.bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(goldAccent)
                    .clipShape(Capsule())
            }
            Text(f.regimeDesc)
                .font(.caption)
                .foregroundColor(.secondary)

            Divider().overlay(Color.white.opacity(0.08))

            VStack(spacing: 6) {
                HStack {
                    Text("左侧区间")
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("\(f.leftRange) · \(f.leftStatusText)")
                        .monospacedDigit()
                        .foregroundColor(f.leftEntryReady ? upColor : .white)
                }
                HStack {
                    Text("右侧突破")
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("\(f.rightRange)\(f.rightEntryReady ? " · 可跟进" : "") · 目标 \(String(format: "%.2f", f.rightTarget))")
                        .monospacedDigit()
                        .foregroundColor(f.rightEntryReady ? upColor : .white)
                }
            }
            .font(.caption)

            Text(f.dxySummary)
                .font(.caption2)
                .foregroundColor(f.dxyIsBullishForGold == true ? upColor : (f.dxyIsBullishForGold == false ? downColor : .secondary))
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(white: 0.11))
        )
    }

    private func aiForecastCard(_ ai: AIRiskRadarResult) -> some View {
        let badgeColor: Color = ai.bias == .bullish ? upColor : (ai.bias == .bearish ? downColor : goldAccent)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("AI预测")
                    .font(.subheadline.weight(.bold))
                Spacer()
                Text(ai.bias.rawValue)
                    .font(.caption.weight(.bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(badgeColor)
                    .clipShape(Capsule())
            }

            if ai.bias != .neutral {
                HStack {
                    Text(ai.metricLabel)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(ai.metricValueText)
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundColor(badgeColor)
                }
            }

            Text(ai.actionText)
                .font(.caption)
                .foregroundColor(.white.opacity(0.9))

            ForEach(ai.reasons, id: \.self) { reason in
                Text("• \(reason)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(white: 0.11))
        )
    }

    private var marketListSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("全球金市")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.secondary)
                .padding(.horizontal, 4)

            ForEach(viewModel.marketList) { item in
                let selected = item.symbolKey == viewModel.selectedSymbol
                let color: Color = item.isUp ? upColor : downColor
                let sign = item.change >= 0 ? "+" : ""

                Button {
                    viewModel.selectSymbol(item.symbolKey)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                            Text(item.symbol)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(String(format: "%.2f", item.price))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundColor(.white)
                            Text("\(sign)\(String(format: "%.2f", item.changePercent))%")
                                .font(.caption.weight(.medium).monospacedDigit())
                                .foregroundColor(color)
                        }
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(white: selected ? 0.16 : 0.11))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(selected ? goldAccent.opacity(0.6) : Color.clear, lineWidth: 1)
                            )
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            Text(message)
                .font(.caption)
                .foregroundColor(.primary)
            Spacer()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.14))
        )
    }
}
