// LibboxTunnelCore.swift — Libbox（sing-box 官方 iOS 内核）封装
// 职责：LibboxSetup → 校验配置 → 起 CommandServer → startOrReloadService。
// 同时实现 LibboxCommandServerHandlerProtocol，让内核能回调 serviceStop/serviceReload 等。
//
// Libbox 1.14.11 ObjC 导入规则：
// - ObjC 方法带 NSError** error 参数 → Swift 里是 throws，error 参数被吞掉，返回值保留。
// - C 全局函数带 NSError** error 参数 → Swift 里保留 error 参数（传 nil 或 &error），不 throws。
#if canImport(Libbox)
import Darwin
import Foundation
import Libbox
import NetworkExtension

final class LibboxTunnelCore: NSObject, TunnelCore, LibboxCommandServerHandlerProtocol {
    private weak var provider: PacketTunnelProvider?
    private let configContent: String
    private let platformAdapter: LibboxPlatformAdapter
    private var commandServer: LibboxCommandServer?

    init(provider: PacketTunnelProvider, configContent: String) {
        self.provider = provider
        self.configContent = configContent
        self.platformAdapter = LibboxPlatformAdapter(provider: provider)
        super.init()
    }

    func start() throws {
        guard configContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            throw TunnelProviderError.missingSingBoxConfig
        }

        let paths = try LibboxRuntimePaths.resolve()
        // C 全局函数：error 参数保留，传 nil 即可。
        LibboxSetLocale(Locale.current.identifier, nil)

        let setupOptions = LibboxSetupOptions()
        setupOptions.basePath = paths.basePath
        setupOptions.workingPath = paths.workingPath
        setupOptions.tempPath = paths.tempPath
        setupOptions.logMaxLines = 1_500
        setupOptions.debug = false

        var setupError: NSError?
        if !LibboxSetup(setupOptions, &setupError) {
            throw setupError ?? coreError("Libbox setup failed.")
        }

        var checkError: NSError?
        if !LibboxCheckConfig(configContent, &checkError) {
            throw checkError ?? coreError("sing-box config validation failed.")
        }

        var serverError: NSError?
        let server = LibboxNewCommandServer(self, platformAdapter, &serverError)
        if let serverError {
            throw serverError
        }
        guard let server else {
            throw coreError("Libbox command server was not created.")
        }

        commandServer = server
        try server.start()
        try startService()

        DebugLogger.shared.log(
            .info,
            source: "Libbox",
            "Started sing-box \(LibboxVersion()) with config size \(configContent.count) bytes"
        )
    }

    func stop() {
        DebugLogger.shared.log(.info, source: "Libbox", "Stopping sing-box service")

        if let commandServer {
            do {
                _ = try commandServer.closeService()
            } catch {
                DebugLogger.shared.log(.warning, source: "Libbox", "closeService failed: \(error.localizedDescription)")
            }
            commandServer.close()
        }

        platformAdapter.reset()
        commandServer = nil
    }

    func sleep() {
        commandServer?.pause()
    }

    func wake() {
        commandServer?.wake()
    }

    // MARK: - LibboxCommandServerHandlerProtocol

    /// 内核主动连接 SSH agent 时回调。iOS 扩展里没有 SSH agent，直接返回 false。
    func connectSSHAgent(_ ret0_: UnsafeMutablePointer<Int32>?) throws -> Bool {
        ret0_?.pointee = -1
        return false
    }

    func getSystemProxyStatus() throws -> LibboxSystemProxyStatus {
        try platformAdapter.systemProxyStatus()
    }

    func serviceReload() throws -> Bool {
        DebugLogger.shared.log(.info, source: "Libbox", "Service reload requested by command server")
        try startService()
        return true
    }

    func serviceStop() throws -> Bool {
        DebugLogger.shared.log(.info, source: "Libbox", "Service stop requested by command server")
        if let commandServer {
            _ = try commandServer.closeService()
        }
        platformAdapter.reset()
        return true
    }

    func setSystemProxyEnabled(_ enabled: Bool) throws -> Bool {
        try platformAdapter.setSystemProxyEnabled(enabled)
        return true
    }

    /// 内核要求触发原生崩溃（调试用）。直接 abort，让看门狗抓到崩溃报告。
    func triggerNativeCrash() throws -> Bool {
        DebugLogger.shared.log(.error, source: "Libbox", "Triggering native crash on request")
        abort()
    }

    func writeDebugMessage(_ message: String?) {
        guard let message, message.isEmpty == false else {
            return
        }
        DebugLogger.shared.log(.debug, source: "Libbox", message)
    }

    // MARK: - private

    private func startService() throws {
        guard let commandServer else {
            throw coreError("Libbox command server is not running.")
        }

        let overrideOptions = LibboxOverrideOptions()
        _ = try commandServer.startOrReloadService(configContent, options: overrideOptions)
    }

    private func coreError(_ message: String) -> NSError {
        NSError(
            domain: "LibboxTunnelCore",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}

/// Libbox 运行目录：放 app group 共享容器里，主 APP 和扩展都能读写。
private struct LibboxRuntimePaths {
    let basePath: String
    let workingPath: String
    let tempPath: String

    static func resolve() throws -> LibboxRuntimePaths {
        let fileManager = FileManager.default
        let baseURL = fileManager
            .containerURL(forSecurityApplicationGroupIdentifier: AppConstants.appGroupIdentifier)?
            .appendingPathComponent("Libbox", isDirectory: true)
            ?? fileManager.temporaryDirectory.appendingPathComponent("MyVPN-Libbox", isDirectory: true)

        let workingURL = baseURL.appendingPathComponent("Working", isDirectory: true)
        let tempURL = baseURL.appendingPathComponent("Temp", isDirectory: true)

        try fileManager.createDirectory(at: baseURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: workingURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: tempURL, withIntermediateDirectories: true)

        return LibboxRuntimePaths(
            basePath: baseURL.path,
            workingPath: workingURL.path,
            tempPath: tempURL.path
        )
    }
}
#endif