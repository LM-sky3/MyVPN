import Foundation
import Yams

/// 订阅/链接导入管理器：支持三种格式
/// 1. Clash YAML 订阅（机场最常见，proxies: 开头）
/// 2. sing-box JSON 订阅（outbounds 数组）
/// 3. 纯文本分享链接列表（每行一条 ss:// / vless:// / vmess:// / trojan:// / hysteria2:// / tuic://）
@MainActor
final class SubscriptionManager: ObservableObject {
    @Published var lastError: String?
    @Published var isLoading = false

    /// 从订阅链接下载并解析节点列表
    func importSubscription(url: String) async -> [ProxyProfile] {
        isLoading = true
        defer { isLoading = false }

        do {
            guard let encoded = url.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let downloadURL = URL(string: encoded) else {
                throw SubscriptionImportError.invalidURL
            }

            let (data, response) = try await URLSession.shared.data(from: downloadURL)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw SubscriptionImportError.httpError(http.statusCode)
            }

            let profiles = try Self.parse(data: data)
            DebugLogger.shared.log(.info, source: "SubscriptionManager", "订阅导入成功，共 \(profiles.count) 个节点")
            return profiles
        } catch {
            lastError = error.localizedDescription
            DebugLogger.shared.log(.error, source: "SubscriptionManager", "订阅导入失败：\(error.localizedDescription)")
            return []
        }
    }

    /// 直接导入一条分享链接
    func importLink(_ raw: String) -> ProxyProfile? {
        do {
            let profile = try ProxyLinkParser.parse(raw)
            DebugLogger.shared.log(.info, source: "SubscriptionManager", "链接导入成功：\(profile.name)")
            return profile
        } catch {
            lastError = error.localizedDescription
            DebugLogger.shared.log(.error, source: "SubscriptionManager", "链接导入失败：\(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - 内容嗅探 + 分发解析

    /// 根据内容自动判断格式并解析
    static func parse(data: Data) throws -> [ProxyProfile] {
        guard let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            throw SubscriptionImportError.emptyResponse
        }

        // JSON：以 { 或 [ 开头
        if text.hasPrefix("{") || text.hasPrefix("[") {
            return try parseSingBoxJSON(data: data)
        }

        // Clash YAML：包含 proxies: 键
        if text.contains("proxies:") || text.contains("proxies :") {
            return try parseClashYAML(data: data)
        }

        // Base64 整段编码的订阅（v2rayN / 机场常见）：解码后应是明文链接列表
        if !text.contains("://"), let decoded = decodeBase64Text(text), decoded.contains("://") {
            return try parseLinkList(text: decoded)
        }

        // 兜底：当纯文本链接列表处理
        return try parseLinkList(text: text)
    }

    /// 尝试把整段 Base64 文本解码成 UTF-8 字符串（兼容 URL-safe 与缺省 padding）
    static func decodeBase64Text(_ text: String) -> String? {
        var s = text.components(separatedBy: .whitespacesAndNewlines).joined()
        guard !s.isEmpty else { return nil }
        s = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let remainder = s.count % 4
        if remainder == 1 { return nil }
        if remainder > 0 { s += String(repeating: "=", count: 4 - remainder) }
        guard let data = Data(base64Encoded: s, options: []),
              let decoded = String(data: data, encoding: .utf8),
              !decoded.isEmpty else {
            return nil
        }
        return decoded
    }

    // MARK: - Clash YAML 解析

    static func parseClashYAML(data: Data) throws -> [ProxyProfile] {
        // Yams 5.x 只提供 load(yaml: String, ...)，没有 load(Data)
        guard let root = try Yams.load(yaml: String(decoding: data, as: UTF8.self)) as? [String: Any],
              let rawProxies = root["proxies"] as? [[String: Any]],
              !rawProxies.isEmpty else {
            throw SubscriptionImportError.noProxies
        }

        var profiles: [ProxyProfile] = []
        for raw in rawProxies {
            let profile = clashProxy(toProfile: raw)
            profiles.append(profile)
        }
        return profiles
    }

    /// 把一条 Clash YAML 节点字典转成 ProxyProfile
    private static func clashProxy(toProfile raw: [String: Any]) -> ProxyProfile {
        let name = (raw["name"] as? String) ?? "未命名节点"
        let server = (raw["server"] as? String) ?? ""
        let port = (raw["port"] as? Int) ?? 443
        let type = (raw["type"] as? String)?.lowercased() ?? "ss"

        func str(_ key: String) -> String? { raw[key] as? String }
        func num(_ key: String) -> Int? { raw[key] as? Int }

        switch type {
        case "vmess":
            return ProxyProfile(
                name: name, server: server, port: port,
                proto: .vmess,
                credential: str("uuid") ?? "",
                sni: str("sni") ?? str("servername") ?? server,
                flow: nil,
                method: str("network") ?? "tcp",
                latencyMS: nil, lastError: nil
            )
        case "vless":
            return ProxyProfile(
                name: name, server: server, port: port,
                proto: .vless,
                credential: str("uuid") ?? "",
                sni: str("sni") ?? str("servername") ?? server,
                flow: str("flow"),
                method: str("network") ?? "tcp",
                latencyMS: nil, lastError: nil
            )
        case "trojan":
            return ProxyProfile(
                name: name, server: server, port: port,
                proto: .trojan,
                credential: str("password") ?? "",
                sni: str("sni") ?? str("servername") ?? server,
                flow: nil,
                method: str("network") ?? "tcp",
                latencyMS: nil, lastError: nil
            )
        case "hysteria2", "hysteria":
            return ProxyProfile(
                name: name, server: server, port: port,
                proto: .hysteria2,
                credential: str("password") ?? "",
                sni: str("sni") ?? str("servername") ?? server,
                flow: nil,
                method: str("obfs"),
                latencyMS: nil, lastError: nil
            )
        case "tuic":
            return ProxyProfile(
                name: name, server: server, port: port,
                proto: .tuic,
                credential: str("uuid") ?? str("password") ?? "",
                sni: str("sni") ?? str("servername") ?? server,
                flow: nil,
                method: str("obfs"),
                latencyMS: nil, lastError: nil
            )
        case "ssr":
            // SSR 当 Shadowsocks 处理，cipher 塞进 method
            return ProxyProfile(
                name: name, server: server, port: port,
                proto: .shadowsocks,
                credential: str("password") ?? "",
                sni: nil,
                flow: nil,
                method: str("cipher") ?? "aes-256-gcm",
                latencyMS: nil, lastError: nil
            )
        default:
            // ss 及未知类型一律当 Shadowsocks
            return ProxyProfile(
                name: name, server: server, port: port,
                proto: .shadowsocks,
                credential: str("password") ?? "",
                sni: nil,
                flow: nil,
                method: str("cipher") ?? "aes-256-gcm",
                latencyMS: nil, lastError: nil
            )
        }
    }

    // MARK: - sing-box JSON 解析

    static func parseSingBoxJSON(data: Data) throws -> [ProxyProfile] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let outbounds = root["outbounds"] as? [[String: Any]],
              !outbounds.isEmpty else {
            throw SubscriptionImportError.noProxies
        }

        var profiles: [ProxyProfile] = []
        for raw in outbounds {
            guard let type = raw["type"] as? String else { continue }
            // 跳过 direct/block 等非代理出站
            if type == "direct" || type == "block" { continue }

            let tag = (raw["tag"] as? String) ?? "节点"
            let server = (raw["server"] as? String) ?? (raw["server_address"] as? String) ?? ""
            let port = (raw["server_port"] as? Int) ?? 443
            let credential = (raw["uuid"] as? String) ?? (raw["password"] as? String) ?? ""
            let sni = raw["tls"] as? [String: Any]
            let sniName = sni?["server_name"] as? String ?? sni?["servername"] as? String

            let proto: ProxyProtocol
            switch type.lowercased() {
            case "vless": proto = .vless
            case "vmess": proto = .vmess
            case "trojan": proto = .trojan
            case "shadowsocks": proto = .shadowsocks
            case "hysteria2": proto = .hysteria2
            case "tuic": proto = .tuic
            default: proto = .shadowsocks
            }

            profiles.append(ProxyProfile(
                name: tag, server: server, port: port,
                proto: proto,
                credential: credential,
                sni: sniName ?? server,
                flow: raw["flow"] as? String,
                method: raw["method"] as? String ?? raw["network"] as? String,
                latencyMS: nil, lastError: nil
            ))
        }

        if profiles.isEmpty {
            throw SubscriptionImportError.noProxies
        }
        return profiles
    }

    // MARK: - 纯文本链接列表

    static func parseLinkList(text: String) throws -> [ProxyProfile] {
        let lines = text.split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else {
            throw SubscriptionImportError.emptyResponse
        }

        var profiles: [ProxyProfile] = []
        var errors: [String] = []

        for line in lines {
            // 跳过注释行
            if line.hasPrefix("#") { continue }
            do {
                let profile = try ProxyLinkParser.parse(line)
                profiles.append(profile)
            } catch {
                errors.append(line.prefix(60) + " → \(error.localizedDescription)")
            }
        }

        if profiles.isEmpty {
            throw SubscriptionImportError.allLinksFailed(errors.joined(separator: "\n"))
        }
        return profiles
    }
}

// MARK: - 错误类型

enum SubscriptionImportError: LocalizedError {
    case invalidURL
    case httpError(Int)
    case emptyResponse
    case noProxies
    case allLinksFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "订阅链接格式无效"
        case .httpError(let code):
            return "服务器返回 HTTP \(code)"
        case .emptyResponse:
            return "订阅返回内容为空"
        case .noProxies:
            return "订阅内容里没有找到任何节点"
        case .allLinksFailed(let detail):
            return "所有链接都解析失败：\n\(detail)"
        }
    }
}
