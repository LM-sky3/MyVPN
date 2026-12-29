// LibboxPlatformAdapter.swift — 给 Libbox 内核提供 iOS 平台能力（Libbox 1.14.11）
// 核心：openTun 从 NEPacketTunnelProvider.packetFlow 拿 TUN fd 交给 sing-box；
// NWPathMonitor 喂接口变化；NEPacketTunnelNetworkSettings 由 Libbox 的 tun options 生成。
#if canImport(Libbox)
import Foundation
import Libbox
import Network
import NetworkExtension

final class LibboxPlatformAdapter: NSObject, LibboxPlatformInterfaceProtocol {
    private weak var provider: PacketTunnelProvider?
    private var networkSettings: NEPacketTunnelNetworkSettings?
    private var pathMonitor: NWPathMonitor?

    init(provider: PacketTunnelProvider) {
        self.provider = provider
        super.init()
    }

    // MARK: - TUN

    func openTun(_ options: LibboxTunOptionsProtocol?, ret0_: UnsafeMutablePointer<Int32>?) throws -> Bool {
        guard let options else {
            throw platformError("Missing TUN options.")
        }
        guard let ret0_ else {
            throw platformError("Missing TUN return pointer.")
        }
        guard let provider else {
            throw platformError("Packet tunnel provider is gone.")
        }

        let settings = try makeNetworkSettings(options: options)
        networkSettings = settings
        try provider.applyTunnelNetworkSettings(settings)

        // NEPacketTunnelFlow 底层 socket 的 fd，Libbox 直接读写它收发流量
        if let fd = provider.packetFlow.value(forKeyPath: "socket.fileDescriptor") as? Int32 {
            ret0_.pointee = fd
            return true
        }

        let fd = LibboxGetTunnelFileDescriptor()
        guard fd != -1 else {
            throw platformError("Could not resolve tunnel file descriptor.")
        }
        ret0_.pointee = fd
        return true
    }

    // MARK: - 接口控制 / 自动探测（iOS 用不上，全部短路）

    func autoDetectInterfaceControl(_ fd: Int32) throws -> Bool {
        true
    }

    func usePlatformAutoDetectControl() -> Bool {
        false
    }

    func usePlatformBridge() -> Bool {
        false
    }

    func usePlatformShell() -> Bool {
        false
    }

    func checkPlatformShell() throws -> Bool {
        false
    }

    func findConnectionOwner(
        _ ipProtocol: Int32,
        sourceAddress: String?,
        sourcePort: Int32,
        destinationAddress: String?,
        destinationPort: Int32
    ) throws -> LibboxConnectionOwner {
        // ObjC 的 NSError** 导入后返回非可选：不可用就抛错，不能 return nil
        throw platformError("findConnectionOwner is not supported on iOS.")
    }

    func lookupUser(_ username: String?) throws -> LibboxPlatformUser {
        throw platformError("lookupUser is not supported on iOS.")
    }

    func lookupSFTPServer() throws -> String {
        ""
    }

    func readSystemSSHHostKey() throws -> String {
        ""
    }

    func tailscaleHostname() -> String {
        ""
    }

    func createBridge(_ options: LibboxBridgeOptions?) throws -> LibboxBridgeSessionProtocol {
        throw platformError("createBridge is not supported on iOS.")
    }

    func openShellSession(
        _ user: LibboxPlatformUser?,
        command: String?,
        environ: LibboxStringIteratorProtocol?,
        term: String?,
        rows: Int32,
        cols: Int32
    ) throws -> LibboxShellSessionProtocol {
        throw platformError("openShellSession is not supported on iOS.")
    }

    func localDNSTransport() -> LibboxLocalDNSTransportProtocol? {
        nil
    }

    // MARK: - 网络接口监控

    func startDefaultInterfaceMonitor(_ listener: LibboxInterfaceUpdateListenerProtocol?) throws -> Bool {
        guard let listener else {
            return true
        }

        let monitor = NWPathMonitor()
        pathMonitor = monitor

        // 等第一次 path 更新再返回，保证 sing-box 启动时能拿到初始接口状态
        let semaphore = DispatchSemaphore(value: 0)
        var didSendFirstUpdate = false

        monitor.pathUpdateHandler = { [weak self] path in
            self?.updateDefaultInterface(listener: listener, path: path)
            if !didSendFirstUpdate {
                didSendFirstUpdate = true
                semaphore.signal()
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.lge.myvpn.libbox.path-monitor", qos: .utility))
        semaphore.wait()
        return true
    }

    func closeDefaultInterfaceMonitor(_ listener: LibboxInterfaceUpdateListenerProtocol?) throws -> Bool {
        pathMonitor?.cancel()
        pathMonitor = nil
        return true
    }

    func startNeighborMonitor(_ listener: LibboxNeighborUpdateListenerProtocol?) throws -> Bool {
        true
    }

    func closeNeighborMonitor(_ listener: LibboxNeighborUpdateListenerProtocol?) throws -> Bool {
        true
    }

    func getInterfaces() throws -> LibboxNetworkInterfaceIteratorProtocol {
        guard let pathMonitor else {
            return NetworkInterfaceIterator([])
        }

        let path = pathMonitor.currentPath
        guard path.status != Network.NWPath.Status.unsatisfied else {
            return NetworkInterfaceIterator([])
        }

        let interfaces = path.availableInterfaces.map { nwInterface in
            let networkInterface = LibboxNetworkInterface()
            networkInterface.name = nwInterface.name
            networkInterface.index = Int32(nwInterface.index)
            networkInterface.mtu = 0
            networkInterface.flags = 0
            networkInterface.addresses = StringIterator([])
            networkInterface.dnsServer = StringIterator([])
            networkInterface.metered = path.isExpensive

            switch nwInterface.type {
            case .wifi:
                networkInterface.type = LibboxInterfaceTypeWIFI
            case .cellular:
                networkInterface.type = LibboxInterfaceTypeCellular
            case .wiredEthernet:
                networkInterface.type = LibboxInterfaceTypeEthernet
            default:
                networkInterface.type = LibboxInterfaceTypeOther
            }

            return networkInterface
        }

        return NetworkInterfaceIterator(interfaces)
    }

    func underNetworkExtension() -> Bool {
        true
    }

    func underAppStore() -> Bool {
        false
    }

    func includeAllNetworks() -> Bool {
        false
    }

    func readWIFIState() -> LibboxWIFIState? {
        nil
    }

    func registerMyInterface(_ name: String?) {}

    // MARK: - DNS / 通知 / 系统代理

    func clearDNSCache() {
        guard let provider, let networkSettings else {
            return
        }

        do {
            // 先清再重新下发 networkSettings，触发 iOS 重建 DNS 缓存
            try provider.applyTunnelNetworkSettings(nil)
            try provider.applyTunnelNetworkSettings(networkSettings)
        } catch {
            DebugLogger.shared.log(.warning, source: "Libbox", "DNS cache refresh failed: \(error.localizedDescription)")
        }
    }

    func sendNotification(_ notification: LibboxNotification?) throws -> Bool {
        true
    }

    func cancelNotification(_ identifier: String?, typeID: Int32) throws -> Bool {
        true
    }

    func reset() {
        networkSettings = nil
        pathMonitor?.cancel()
        pathMonitor = nil
    }

    func systemProxyStatus() throws -> LibboxSystemProxyStatus {
        let status = LibboxSystemProxyStatus()
        guard let proxySettings = networkSettings?.proxySettings else {
            return status
        }

        status.available = proxySettings.httpServer != nil
        status.enabled = proxySettings.httpEnabled
        return status
    }

    func setSystemProxyEnabled(_ enabled: Bool) throws -> Bool {
        guard let provider, let settings = networkSettings, let proxySettings = settings.proxySettings else {
            return true
        }
        guard proxySettings.httpServer != nil else {
            return true
        }

        proxySettings.httpEnabled = enabled
        proxySettings.httpsEnabled = enabled
        settings.proxySettings = proxySettings
        networkSettings = settings
        try provider.applyTunnelNetworkSettings(settings)
        return true
    }

    // MARK: - NEPacketTunnelNetworkSettings 生成

    private func makeNetworkSettings(options: LibboxTunOptionsProtocol) throws -> NEPacketTunnelNetworkSettings {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")

        guard options.getAutoRoute() else {
            return settings
        }

        settings.mtu = NSNumber(value: options.getMTU())
        settings.ipv4Settings = makeIPv4Settings(options: options)
        settings.ipv6Settings = makeIPv6Settings(options: options)
        settings.dnsSettings = try makeDNSSettings(options: options)

        if options.isHTTPProxyEnabled() {
            settings.proxySettings = makeProxySettings(options: options)
        }

        return settings
    }

    private func makeIPv4Settings(options: LibboxTunOptionsProtocol) -> NEIPv4Settings? {
        let addressPrefixes = routePrefixes(from: options.getInet4Address())
        guard addressPrefixes.isEmpty == false else {
            return nil
        }

        let settings = NEIPv4Settings(
            addresses: addressPrefixes.map(\.address),
            subnetMasks: addressPrefixes.map(\.mask)
        )

        let includedRoutes = routePrefixes(from: options.getInet4RouteAddress()).map {
            NEIPv4Route(destinationAddress: $0.address, subnetMask: $0.mask)
        }
        settings.includedRoutes = includedRoutes.isEmpty ? [NEIPv4Route.default()] : includedRoutes

        let excludedRoutes = routePrefixes(from: options.getInet4RouteExcludeAddress()).map {
            NEIPv4Route(destinationAddress: $0.address, subnetMask: $0.mask)
        }
        if excludedRoutes.isEmpty == false {
            settings.excludedRoutes = excludedRoutes
        }

        return settings
    }

    private func makeIPv6Settings(options: LibboxTunOptionsProtocol) -> NEIPv6Settings? {
        let addressPrefixes = routePrefixes(from: options.getInet6Address())
        guard addressPrefixes.isEmpty == false else {
            return nil
        }

        let settings = NEIPv6Settings(
            addresses: addressPrefixes.map(\.address),
            networkPrefixLengths: addressPrefixes.map { NSNumber(value: $0.prefix) }
        )

        let includedRoutes = routePrefixes(from: options.getInet6RouteAddress()).map {
            NEIPv6Route(destinationAddress: $0.address, networkPrefixLength: NSNumber(value: $0.prefix))
        }
        settings.includedRoutes = includedRoutes.isEmpty ? [NEIPv6Route.default()] : includedRoutes

        let excludedRoutes = routePrefixes(from: options.getInet6RouteExcludeAddress()).map {
            NEIPv6Route(destinationAddress: $0.address, networkPrefixLength: NSNumber(value: $0.prefix))
        }
        if excludedRoutes.isEmpty == false {
            settings.excludedRoutes = excludedRoutes
        }

        return settings
    }

    private func makeDNSSettings(options: LibboxTunOptionsProtocol) throws -> NEDNSSettings? {
        // getDNSServerAddress 返回迭代器（throws），逐个取出 DNS 服务器地址
        let servers = strings(from: try options.getDNSServerAddress()).filter { !$0.isEmpty }
        guard servers.isEmpty == false else {
            return nil
        }

        let settings = NEDNSSettings(servers: servers)
        settings.matchDomains = [""]
        settings.matchDomainsNoSearch = true
        return settings
    }

    private func makeProxySettings(options: LibboxTunOptionsProtocol) -> NEProxySettings {
        let proxySettings = NEProxySettings()
        let server = NEProxyServer(
            address: options.getHTTPProxyServer(),
            port: Int(options.getHTTPProxyServerPort())
        )
        proxySettings.httpServer = server
        proxySettings.httpsServer = server
        proxySettings.httpEnabled = true
        proxySettings.httpsEnabled = true

        let bypassDomains = strings(from: options.getHTTPProxyBypassDomain())
        if bypassDomains.isEmpty == false {
            proxySettings.exceptionList = bypassDomains
        }

        let matchDomains = strings(from: options.getHTTPProxyMatchDomain())
        if matchDomains.isEmpty == false {
            proxySettings.matchDomains = matchDomains
        }

        return proxySettings
    }

    // MARK: - Libbox 迭代器桥接

    private func routePrefixes(from iterator: LibboxRoutePrefixIteratorProtocol?) -> [RoutePrefix] {
        guard let iterator else {
            return []
        }

        var prefixes: [RoutePrefix] = []
        while iterator.hasNext() {
            guard let prefix = iterator.next() else {
                continue
            }
            prefixes.append(
                RoutePrefix(
                    address: prefix.address(),
                    mask: prefix.mask(),
                    prefix: prefix.prefix()
                )
            )
        }
        return prefixes
    }

    private func strings(from iterator: LibboxStringIteratorProtocol?) -> [String] {
        guard let iterator else {
            return []
        }

        var values: [String] = []
        while iterator.hasNext() {
            values.append(iterator.next())
        }
        return values
    }

    private func updateDefaultInterface(listener: LibboxInterfaceUpdateListenerProtocol, path: Network.NWPath) {
        guard path.status != Network.NWPath.Status.unsatisfied, let defaultInterface = path.availableInterfaces.first else {
            listener.updateDefaultInterface(
                "",
                interfaceIndex: -1,
                isExpensive: false,
                isConstrained: false
            )
            return
        }

        listener.updateDefaultInterface(
            defaultInterface.name,
            interfaceIndex: Int32(defaultInterface.index),
            isExpensive: path.isExpensive,
            isConstrained: path.isConstrained
        )
    }

    private func platformError(_ message: String) -> NSError {
        NSError(
            domain: "LibboxPlatformAdapter",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}

private struct RoutePrefix {
    let address: String
    let mask: String
    let prefix: Int32
}

private final class NetworkInterfaceIterator: NSObject, LibboxNetworkInterfaceIteratorProtocol {
    private let interfaces: [LibboxNetworkInterface]
    private var index = 0

    init(_ interfaces: [LibboxNetworkInterface]) {
        self.interfaces = interfaces
    }

    func hasNext() -> Bool {
        index < interfaces.count
    }

    func next() -> LibboxNetworkInterface? {
        guard index < interfaces.count else {
            return nil
        }

        let value = interfaces[index]
        index += 1
        return value
    }
}

private final class StringIterator: NSObject, LibboxStringIteratorProtocol {
    private let values: [String]
    private var index = 0

    init(_ values: [String]) {
        self.values = values
    }

    func len() -> Int32 {
        Int32(values.count)
    }

    func hasNext() -> Bool {
        index < values.count
    }

    func next() -> String {
        guard index < values.count else {
            return ""
        }

        let value = values[index]
        index += 1
        return value
    }
}
#endif