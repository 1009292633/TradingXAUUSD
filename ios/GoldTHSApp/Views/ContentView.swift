import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = GoldViewModel()
    @State private var showSettings = false
    @ScaledMetric(relativeTo: .largeTitle) private var heroPriceSize: CGFloat = 40

    var body: some View {
        NavigationView {
            ScrollView {
                LazyVStack(spacing: AppTheme.sectionSpacing) {
                    StatusHeaderView(
                        isConnected: viewModel.isConnected && viewModel.errorMessage == nil,
                        lastRefreshText: viewModel.lastRefreshText
                    )

                    if let quote = viewModel.activeQuote {
                        HeroQuoteCard(quote: quote, heroPriceSize: heroPriceSize)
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
                        LongForecastCard(forecast: longF)
                    }

                    if viewModel.showAIForecast, let ai = viewModel.aiRadar {
                        AIForecastCard(result: ai)
                    }

                    if viewModel.showShortTermForecast, let shortF = viewModel.shortTermForecast {
                        ShortForecastCard(forecast: shortF)
                    }

                    if let error = viewModel.errorMessage {
                        ErrorBannerView(message: error)
                    }

                    if !viewModel.marketList.isEmpty {
                        MarketListSection(
                            items: viewModel.marketList,
                            selectedSymbol: viewModel.selectedSymbol,
                            onSelect: { viewModel.selectSymbol($0) }
                        )
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
            }
            .background(AppTheme.canvasBackground.ignoresSafeArea())
            .navigationTitle("TradingXAUUSD")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Label("设置", systemImage: "slider.horizontal.3")
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44)
                            .foregroundStyle(AppTheme.goldAccent)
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
}

private struct StatusHeaderView: View {
    let isConnected: Bool
    let lastRefreshText: String

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(isConnected ? AppTheme.downColor : Color.orange)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)

            Text(isConnected ? "实时" : "连接中")
                .font(.caption.bold())
                .foregroundStyle(.secondary)

            Spacer()

            Text(lastRefreshText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Capsule().fill(AppTheme.capsuleBackground))
        .accessibilityElement(children: .combine)
    }
}

private struct HeroQuoteCard: View {
    let quote: GoldQuote
    let heroPriceSize: CGFloat

    var body: some View {
        let trendColor = quote.isUp ? AppTheme.upColor : AppTheme.downColor
        let sign = quote.change >= 0 ? "+" : ""
        let arrow = quote.isUp ? "▲" : "▼"

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(quote.name)
                            .font(.title3.bold())
                        Text(quote.symbol)
                            .font(.caption.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(AppTheme.goldAccent.opacity(0.18))
                            .foregroundStyle(AppTheme.goldAccent)
                            .clipShape(Capsule())
                    }
                    Text(quote.exchange)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(quote.unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .lastTextBaseline, spacing: 12) {
                Text(String(format: "%.2f", quote.price))
                    .font(.system(size: heroPriceSize, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.primary)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(arrow) \(sign)\(String(format: "%.2f", quote.change))")
                        .font(.subheadline.bold().monospacedDigit())
                    Text("\(sign)\(String(format: "%.2f", quote.changePercent))%")
                        .font(.caption.bold().monospacedDigit())
                }
                .foregroundStyle(trendColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(trendColor.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            Divider().overlay(Color.white.opacity(0.08))

            HStack {
                MetricCell(title: "今开", value: String(format: "%.2f", quote.open))
                Spacer()
                MetricCell(title: "昨收", value: String(format: "%.2f", quote.prevClose))
                Spacer()
                MetricCell(title: "最高", value: String(format: "%.2f", quote.high))
                Spacer()
                MetricCell(title: "最低", value: String(format: "%.2f", quote.low))
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.heroCornerRadius)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.14), Color(white: 0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: AppTheme.heroCornerRadius)
                        .stroke(AppTheme.goldAccent.opacity(0.24), lineWidth: 1)
                )
        )
    }
}

private struct MetricCell: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(.primary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LongForecastCard: View {
    let forecast: LongTermForecast

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("长线预测", systemImage: "chart.line.uptrend.xyaxis")
                    .font(.subheadline.bold())
                Spacer()
                Text(forecast.regime)
                    .font(.caption.bold())
                    .foregroundStyle(.black)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AppTheme.goldAccent)
                    .clipShape(Capsule())
            }
            Text(forecast.regimeDesc)
                .font(.footnote)
                .foregroundStyle(.secondary)

            Divider().overlay(Color.white.opacity(0.08))

            VStack(spacing: 6) {
                HStack {
                    Text("左侧区间")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(forecast.leftRange) · \(forecast.leftStatusText)")
                        .monospacedDigit()
                        .foregroundStyle(forecast.leftEntryReady ? AppTheme.upColor : .primary)
                }
                HStack {
                    Text("右侧突破")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(forecast.rightRange)\(forecast.rightEntryReady ? " · 可跟进" : "") · 目标 \(String(format: "%.2f", forecast.rightTarget))")
                        .monospacedDigit()
                        .foregroundStyle(forecast.rightEntryReady ? AppTheme.upColor : .primary)
                }
            }
            .font(.caption)

            Text(forecast.dxySummary)
                .font(.footnote)
                .foregroundStyle(
                    forecast.dxyIsBullishForGold == true
                        ? AppTheme.upColor
                        : (forecast.dxyIsBullishForGold == false ? AppTheme.downColor : .secondary)
                )
        }
        .padding(AppTheme.cardPadding)
        .background(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius).fill(AppTheme.cardBackground))
    }
}

private struct AIForecastCard: View {
    let result: AIRiskRadarResult

    var body: some View {
        let badgeColor = AppTheme.biasColor(result.bias)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("AI预测", systemImage: "sparkles")
                    .font(.subheadline.bold())
                Spacer()
                Text(result.bias.rawValue)
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(badgeColor)
                    .clipShape(Capsule())
            }

            if result.bias != .neutral {
                HStack {
                    Text(result.metricLabel)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(result.metricValueText)
                        .font(.footnote.bold().monospacedDigit())
                        .foregroundStyle(badgeColor)
                }
            }

            Text(result.actionText)
                .font(.footnote)
                .foregroundStyle(.primary)

            ForEach(result.reasons, id: \.self) { reason in
                Text("• \(reason)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(AppTheme.cardPadding)
        .background(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius).fill(AppTheme.cardBackground))
    }
}

private struct ShortForecastCard: View {
    let forecast: ShortTermForecast

    var body: some View {
        let col = AppTheme.biasColor(forecast.bias)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("短线参考（30分/4H 收线）")
                    .font(.subheadline.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(forecast.bias.rawValue)
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(col)
                    .clipShape(Capsule())
            }
            Text(forecast.title)
                .font(.footnote.bold())
                .foregroundStyle(.primary)
            Text(forecast.summary)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text("\(forecast.basisTime) · \(forecast.filterNote)")
                .font(.caption)
                .foregroundStyle(forecast.isAlignedWith4H ? AppTheme.goldAccent : .secondary)
            HStack {
                Text(String(format: "支撑 %.2f", forecast.support))
                    .foregroundStyle(AppTheme.downColor)
                Spacer()
                Text(String(format: "压力 %.2f", forecast.resistance))
                    .foregroundStyle(AppTheme.upColor)
            }
            .font(.caption.bold().monospacedDigit())
        }
        .padding(AppTheme.cardPadding)
        .background(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius).fill(AppTheme.cardBackground))
    }
}

private struct MarketListSection: View {
    let items: [GoldQuote]
    let selectedSymbol: String
    let onSelect: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("全球金市")
                .font(.subheadline.bold())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            ForEach(items) { item in
                MarketRowButton(
                    item: item,
                    isSelected: item.symbolKey == selectedSymbol,
                    action: { onSelect(item.symbolKey) }
                )
            }
        }
    }
}

private struct MarketRowButton: View {
    let item: GoldQuote
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let color = item.isUp ? AppTheme.upColor : AppTheme.downColor
        let sign = item.change >= 0 ? "+" : ""
        let arrow = item.isUp ? "▲" : "▼"

        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)
                    Text(item.symbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(String(format: "%.2f", item.price))
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(.primary)
                    Text("\(arrow) \(sign)\(String(format: "%.2f", item.changePercent))%")
                        .font(.caption.bold().monospacedDigit())
                        .foregroundStyle(color)
                }
            }
            .padding(14)
            .frame(minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(isSelected ? AppTheme.cardElevatedBackground : AppTheme.cardBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(isSelected ? AppTheme.goldAccent.opacity(0.6) : .clear, lineWidth: 1)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

private struct ErrorBannerView: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.14)))
    }
}
