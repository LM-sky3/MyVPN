import SwiftUI

/// 主页：电源大按钮 + 状态 + 当前节点 + 路由模式/开关设置
struct HomeView: View {
    @EnvironmentObject private var vpn: VPNManager
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header
                powerSection
                activeNodePanel
                modePanel
                if let error = vpn.lastError {
                    errorPanel(error)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 120)
        }
        .background(AppBackground())
        .scrollIndicators(.hidden)
    }

    // MARK: - 顶部

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(AppConstants.displayName)
                    .font(.system(.title2, design: .rounded, weight: .bold))
                Text(statusSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            StatusDot(isActive: vpn.status.isActive)

            MinimalIconButton(
                systemName: "arrow.clockwise",
                accessibilityLabel: "刷新状态"
            ) {
                Task { await vpn.reload() }
            }
        }
    }

    private var statusSubtitle: String {
        switch vpn.status {
        case .connected: return "隧道已连接，流量正常走代理"
        case .connecting: return "正在启动隧道…"
        case .reasserting: return "网络变化，隧道重连中"
        case .disconnecting: return "正在断开隧道…"
        case .disconnected: return "未连接，点下面电源按钮启动"
        case .invalid: return "隧道配置无效，去节点页检查"
        case .unknown: return "状态未知，点刷新试试"
        }
    }

    // MARK: - 电源按钮区

    private var powerSection: some View {
        VStack(spacing: 14) {
            PowerControl(
                isActive: vpn.status.isActive,
                isBusy: vpn.status == .connecting || vpn.status == .disconnecting
            ) {
                if vpn.status.isActive {
                    vpn.disconnect()
                } else {
                    Task { await vpn.connect() }
                }
            }

            Text(vpn.status.title)
                .font(.system(.headline, design: .rounded, weight: .semibold))

            TrafficLine(isActive: vpn.status.isActive)
                .frame(maxWidth: 260)

            HStack(spacing: 10) {
                MetricTile(
                    title: "当前节点",
                    value: activeProfile?.name ?? "无",
                    systemName: "server.rack"
                )
                MetricTile(
                    title: "协议",
                    value: activeProfile?.proto.rawValue ?? "-",
                    systemName: protocolIcon(for: activeProfile?.proto)
                )
            }
        }
    }

    // MARK: - 当前节点面板

    @ViewBuilder
    private var activeNodePanel: some View {
        if let profile = activeProfile {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("当前节点")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    CapsuleBadge(text: profile.proto.rawValue, systemName: protocolIcon(for: profile.proto))
                }

                Text(profile.name)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Text("\(profile.server):\(profile.port)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Spacer()
                    CapsuleBadge(text: "路由：\(vpn.config.routeMode.routeModeTitle)")
                    if let sni = profile.sni, !sni.isEmpty {
                        CapsuleBadge(text: "SNI: \(sni)")
                    }
                }
            }
            .panel()
        }
    }

    // MARK: - 路由模式 + 开关

    private var modePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("路由模式")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker("路由模式", selection: Binding(
                    get: { vpn.config.routeMode },
                    set: {
                        vpn.config.routeMode = $0
                        vpn.saveConfig()
                    }
                )) {
                    ForEach(RouteMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }

            Divider()

            ToggleRow(title: "DNS 防泄漏", isOn: Binding(
                get: { vpn.config.dnsProtectionEnabled },
                set: {
                    vpn.config.dnsProtectionEnabled = $0
                    vpn.saveConfig()
                }
            ))

            ToggleRow(title: "Kill Switch（断网即停）", isOn: Binding(
                get: { vpn.config.killSwitchEnabled },
                set: {
                    vpn.config.killSwitchEnabled = $0
                    vpn.saveConfig()
                }
            ))
        }
        .panel()
    }

    // MARK: - 错误面板

    private func errorPanel(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(STColor.danger)
                Text("最近错误")
                    .font(.subheadline.weight(.semibold))
                Spacer()
            }
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .panel()
    }

    // MARK: - 辅助

    private var activeProfile: ProxyProfile? {
        if let id = vpn.config.activeProfileID,
           let match = vpn.config.profiles.first(where: { $0.id == id }) {
            return match
        }
        return vpn.config.profiles.first
    }

    private func protocolIcon(for proto: ProxyProtocol?) -> String {
        switch proto {
        case .vless: return "lock.shield"
        case .vmess: return "network"
        case .hysteria2, .tuic: return "bolt.fill"
        case .trojan: return "shield.lefthalf.filled"
        case .shadowsocks: return "circle.hexagongrid"
        case .none: return "server.rack"
        }
    }
}

private extension RouteMode {
    var routeModeTitle: String {
        switch self {
        case .auto: return "自动"
        case .global: return "全局"
        case .rule: return "分流"
        case .direct: return "直连"
        }
    }
}

/// 设置页里的开关行
private struct ToggleRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
                .font(.subheadline)
        }
        .tint(STColor.accent)
    }
}
