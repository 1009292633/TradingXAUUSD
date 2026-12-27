import SwiftUI

struct SettingsSheetView: View {
    @ObservedObject var viewModel: GoldViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @AppStorage("remoteRepoRawURL") private var remoteRepoRawURL: String = "https://raw.githubusercontent.com/1009292633/TradingXAUUSD/main"
    @State private var updateStatus: String?
    @State private var isCheckingUpdate: Bool = false
    @State private var availableUpdate: RemoteVersionInfo?

    var body: some View {
        NavigationView {
            Form {
                Section("预测模块") {
                    Toggle("短线参考", isOn: $viewModel.showShortTermForecast)
                    Toggle("长线预测", isOn: $viewModel.showLongTermForecast)
                    Toggle("AI预测", isOn: $viewModel.showAIForecast)
                }

                Section("跟进提醒") {
                    Toggle("开启提醒通知", isOn: $viewModel.alertsEnabled)
                        .onChange(of: viewModel.alertsEnabled) { enabled in
                            viewModel.toggleAlerts(enabled)
                        }

                    if viewModel.alertsEnabled {
                        Toggle("短线看多提醒（30分收线且顺4H）", isOn: $viewModel.shortBullAlertEnabled)
                        Toggle("长线跟进提醒（符合入场时机）", isOn: $viewModel.longEntryAlertEnabled)
                        Toggle("4H 收线结构切换提醒", isOn: $viewModel.signalAlertEnabled)
                    }
                }

                Section("后台盯盘与灵动岛") {
                    Toggle("在灵动岛显示实时金价", isOn: $viewModel.liveActivityEnabled)
                        .onChange(of: viewModel.liveActivityEnabled) { enabled in
                            viewModel.toggleLiveActivity(enabled)
                        }
                    Text("开启后，锁屏界面和灵动岛会持续显示当前品种的实时价格、涨跌幅与多空状态。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("远程更新") {
                    HStack {
                        Text("当前版本")
                        Spacer()
                        Text("v\(RemoteConfigService.shared.localVersion) (\(RemoteConfigService.shared.localBuild))")
                            .foregroundStyle(.secondary)
                    }

                    TextField("GitHub Raw 仓库地址", text: $remoteRepoRawURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.footnote)

                    Button {
                        Task {
                            isCheckingUpdate = true
                            updateStatus = nil
                            availableUpdate = nil
                            let cfgOK = await RemoteConfigService.shared.fetchLatestConfig(baseRawURL: remoteRepoRawURL)
                            do {
                                let info = try await RemoteConfigService.shared.checkForUpdate(baseRawURL: remoteRepoRawURL)
                                if info.build > RemoteConfigService.shared.localBuild {
                                    availableUpdate = info
                                    updateStatus = "发现新版本 v\(info.version)：\(info.notes)"
                                } else {
                                    updateStatus = cfgOK ? "已是最新版本，远程参数已同步" : "已是最新版本"
                                }
                            } catch {
                                if remoteRepoRawURL.trimmingCharacters(in: .whitespaces).isEmpty {
                                    updateStatus = "请先填入 GitHub Raw 地址"
                                } else {
                                    updateStatus = "检查失败: \(error.localizedDescription)"
                                }
                            }
                            isCheckingUpdate = false
                        }
                    } label: {
                        HStack {
                            Text("检查更新 / 同步参数")
                            Spacer()
                            if isCheckingUpdate {
                                ProgressView()
                            }
                        }
                    }

                    if let updateStatus {
                        Text(updateStatus)
                            .font(.footnote)
                            .foregroundStyle(availableUpdate != nil ? AppTheme.downColor : .secondary)
                    }

                    if let update = availableUpdate {
                        Button("立即通过 SideStore 更新") {
                            let encoded = update.downloadURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? update.downloadURL
                            if let deepLink = URL(string: "sidestore://install?url=\(encoded)") {
                                openURL(deepLink) { accepted in
                                    if !accepted, let fallback = URL(string: update.downloadURL) {
                                        openURL(fallback)
                                    }
                                }
                            } else if let fallback = URL(string: update.downloadURL) {
                                openURL(fallback)
                            }
                        }
                        .foregroundStyle(AppTheme.goldAccent)
                    }
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
