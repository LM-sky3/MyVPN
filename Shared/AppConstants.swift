import Foundation

enum AppConstants {
    // App Group：主 APP 与 Tunnel 扩展共用，存配置和 sing-box 运行目录
    static let appGroupIdentifier = "group.com.lge.myvpn.shared"
    // Tunnel 扩展 bundle id（project.yml 里显式指定，侧载改 bundle id 时这里同步改）
    static let tunnelBundleIdentifier = "com.lge.myvpn.tunnel"
    static let displayName = "MyVPN"
    static let configFileName = "active-config.json"
    static let debugLogFileName = "debug.log"
    // sing-box 运行目录（Libbox 工作目录用，见 LibboxTunnelCore 里的 LibboxRuntimePaths）
    static let libboxWorkingDirName = "Libbox/Working"
    static let libboxTempDirName = "Libbox/Temp"
}
