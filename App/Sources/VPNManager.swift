import Combine
import Foundation
import NetworkExtension

/// 主 APP 侧的 VPN 管理器：负责创建/加载 NETunnelProviderManager、启停隧道、同步状态
@MainActor
final class VPNManager: ObservableObject {
    @Published private(set) var status: TunnelStatus = .unknown
    @Published private(set) var lastError: String?
    @Published var config: TunnelConfiguration = TunnelConfigurationStore.load()

    private var manager: NETunnelProviderManager?

    init() {
        Task {
            await reload()
        }

        NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshStatus()
            }
        }
    }

    /// 从系统加载已存在的 VPN 配置；没有就新建一份并保存
    func reload() async {
        do {
            let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            if let existing = managers.first {
                manager = existing
                DebugLogger.shared.log(.info, source: "VPNManager", "加载了已有的隧道配置")
            } else {
                manager = makeManager()
                try await manager?.saveToPreferences()
                DebugLogger.shared.log(.info, source: "VPNManager", "创建了新的隧道配置")
            }

            refreshStatus()
        } catch {
            lastError = error.localizedDescription
            DebugLogger.shared.log(.error, source: "VPNManager", "加载失败：\(error.localizedDescription)")
        }
    }

    /// 保存配置并启动隧道
    func connect() async {
        do {
            try TunnelConfigurationStore.save(config)
            let singBoxConfig = try SingBoxConfigurationBuilder.build(from: config)
            let manager = try await loadedManager()
            manager.isEnabled = true
            try await manager.saveToPreferences()
            try await manager.loadFromPreferences()
            try manager.connection.startVPNTunnel(options: [
                "configContent": singBoxConfig as NSString
            ])
            DebugLogger.shared.log(.info, source: "VPNManager", "已请求启动 VPN")
            refreshStatus()
        } catch {
            lastError = error.localizedDescription
            DebugLogger.shared.log(.error, source: "VPNManager", "连接失败：\(error.localizedDescription)")
        }
    }

    /// 停止隧道
    func disconnect() {
        manager?.connection.stopVPNTunnel()
        DebugLogger.shared.log(.info, source: "VPNManager", "已请求停止 VPN")
        refreshStatus()
    }

    /// 把当前 config 写回共享存储（改节点、切路由模式后调用）
    func saveConfig() {
        do {
            try TunnelConfigurationStore.save(config)
            DebugLogger.shared.log(.info, source: "VPNManager", "已保存隧道配置")
        } catch {
            lastError = error.localizedDescription
            DebugLogger.shared.log(.error, source: "VPNManager", "保存配置失败：\(error.localizedDescription)")
        }
    }

    private func loadedManager() async throws -> NETunnelProviderManager {
        if let manager {
            return manager
        }

        await reload()

        if let manager {
            return manager
        }

        throw CocoaError(.userCancelled)
    }

    private func makeManager() -> NETunnelProviderManager {
        let manager = NETunnelProviderManager()
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = AppConstants.tunnelBundleIdentifier
        proto.serverAddress = AppConstants.displayName
        proto.providerConfiguration = [
            "configFileName": AppConstants.configFileName
        ]

        manager.localizedDescription = AppConstants.displayName
        manager.protocolConfiguration = proto
        manager.isEnabled = true
        return manager
    }

    private func refreshStatus() {
        guard let status = manager?.connection.status else {
            self.status = .unknown
            return
        }

        switch status {
        case .invalid:
            self.status = .invalid
        case .disconnected:
            self.status = .disconnected
        case .connecting:
            self.status = .connecting
        case .connected:
            self.status = .connected
        case .reasserting:
            self.status = .reasserting
        case .disconnecting:
            self.status = .disconnecting
        @unknown default:
            self.status = .unknown
        }
    }
}
