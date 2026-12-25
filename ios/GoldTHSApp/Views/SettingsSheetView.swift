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
                    Toggle("短线预测", isOn: $viewModel.showShortTermForecast)
                    Toggle("长线预测", isOn: $viewModel.showLongTermForecast)
                    Toggle("AI预测", isOn: $viewModel.showAIForecast)
                }

                Section("跟进提醒") {
                    Toggle(
                        "开启提醒通知",
                        isOn: Binding(
                            get: { viewModel.alertsEnabled },
                            set: { viewModel.toggleAlerts($0) }
                        )
                    )

                    if viewModel.alertsEnabled {
                        Toggle("短线看多提醒", isOn: $viewModel.shortBullAlertEnabled)
                        Toggle("长线跟进提醒（符合入场时机）", isOn: $viewModel.longEntryAlertEnabled)
                        Toggle("多空结构切换提醒", isOn: $viewModel.signalAlertEnabled)
                    }
                }

                Section("后台盯盘与灵动岛") {
                    Toggle(
                        "在灵动岛显示实时金价",
                        isOn: Binding(
                            get: { viewModel.liveActivityEnabled },
                            set: { viewModel.toggleLiveActivity($0) }
                        )
                    )
                    Text("开启后，锁屏界面和灵动岛会持续显示当前品种的实时价格、涨跌幅与多空状态。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                Section("行情刷新") {
                    Toggle("极速实时刷新（约 1.5 秒）", isOn: $viewModel.autoRefreshEnabled)
                        .onChange(of: viewModel.autoRefreshEnabled) { enabled in
                            if enabled {
                                viewModel.startAutoRefresh()
                            } else {
                                viewModel.stopAutoRefresh()
                            }
                        }
                    Text("前台每 1.5 秒拉取最新实时报价并驱动 K 线末根跳动，每 15 秒同步完整 K 线结构。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                Section("远程更新") {
                    HStack {
                        Text("当前版本")
                        Spacer()
                        Text("v\(RemoteConfigService.shared.localVersion) (\(RemoteConfigService.shared.localBuild))")
                            .foregroundColor(.secondary)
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
                                    updateStatus = "请先填入你的 GitHub Raw 地址，如 https://raw.githubusercontent.com/用户名/TradingXAUUSD/main"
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
                            .foregroundColor(availableUpdate != nil ? .green : .secondary)
                    }

                    if let update = availableUpdate, let url = URL(string: update.downloadURL) {
                        Button("下载新版 IPA / 在 SideStore 中更新") {
                            openURL(url)
                        }
                        .foregroundColor(Color(red: 0.95, green: 0.78, blue: 0.32))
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
