import Foundation

enum ProxyLinkParserError: LocalizedError {
    case unsupportedScheme(String)
    case invalidURL
    case missingHost
    case missingCredential
    case invalidPort
    case invalidShadowsocksPayload
    case invalidVmessPayload

    var errorDescription: String? {
        switch self {
        case let .unsupportedScheme(scheme):
            return "不支持的链接协议：\(scheme)"
        case .invalidURL:
            return "链接不是有效的 URL"
        case .missingHost:
            return "链接缺少服务器地址"
        case .missingCredential:
            return "链接缺少凭证（密码/UUID）"
        case .invalidPort:
            return "链接端口无效"
        case .invalidShadowsocksPayload:
            return "ss:// 链接内容无效"
        case .invalidVmessPayload:
            return "vmess:// 链接内容无效"
        }
    }
}

/// 解析机场分享链接：ss:// vmess:// vless:// trojan:// hysteria2:// tuic://
enum ProxyLinkParser {
    static func parse(_ rawValue: String) throws -> ProxyProfile {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed), let scheme = components.scheme?.lowercased() else {
            throw ProxyLinkParserError.invalidURL
        }

        switch scheme {
        case "vless":
            return try parseVLESS(components, raw: trimmed)
        case "trojan":
            return try parseTrojan(components)
        case "ss", "shadowsocks":
            return try parseShadowsocks(trimmed)
        case "vmess":
            return try parseVmess(trimmed)
        case "hysteria2", "hysteria":
            return try parseHysteria2(components, scheme: scheme)
        case "tuic":
            return try parseTuic(components)
        default:
            throw ProxyLinkParserError.unsupportedScheme(scheme)
        }
    }

    // MARK: - VLESS

    private static func parseVLESS(_ components: URLComponents, raw: String) throws -> ProxyProfile {
        guard let host = components.host, host.isEmpty == false else {
            throw ProxyLinkParserError.missingHost
        }
        guard let port = components.port else {
            throw ProxyLinkParserError.invalidPort
        }

        let credential = username(from: raw, scheme: "vless")
        guard credential.isEmpty == false else {
            throw ProxyLinkParserError.missingCredential
        }

        let query = queryItems(components)
        return ProxyProfile(
            name: displayName(components, fallback: host),
            server: host,
            port: port,
            proto: .vless,
            credential: credential,
            sni: query["sni"] ?? query["peer"] ?? query["host"],
            flow: query["flow"]
        )
    }

    // MARK: - Trojan

    private static func parseTrojan(_ components: URLComponents) throws -> ProxyProfile {
        guard let host = components.host, host.isEmpty == false else {
            throw ProxyLinkParserError.missingHost
        }
        guard let port = components.port else {
            throw ProxyLinkParserError.invalidPort
        }
        guard let credential = components.user, credential.isEmpty == false else {
            throw ProxyLinkParserError.missingCredential
        }

        let query = queryItems(components)
        return ProxyProfile(
            name: displayName(components, fallback: host),
            server: host,
            port: port,
            proto: .trojan,
            credential: credential,
            sni: query["sni"] ?? query["peer"] ?? query["host"]
        )
    }

    // MARK: - Shadowsocks

    private static func parseShadowsocks(_ raw: String) throws -> ProxyProfile {
        guard let schemeEnd = raw.range(of: "://") else {
            throw ProxyLinkParserError.invalidURL
        }
        let withoutScheme = String(raw[schemeEnd.upperBound...])
        let splitFragment = withoutScheme.split(separator: "#", maxSplits: 1).map(String.init)
        let main = splitFragment[0]
        let name = splitFragment.count > 1 ? percentDecoded(splitFragment[1]) : nil

        let splitQuery = main.split(separator: "?", maxSplits: 1).map(String.init)
        let authority = splitQuery[0]

        let decodedAuthority: String
        if authority.contains("@") {
            decodedAuthority = authority
        } else if let decoded = base64URLDecode(authority) {
            decodedAuthority = decoded
        } else {
            throw ProxyLinkParserError.invalidShadowsocksPayload
        }

        let credentialAndServer = decodedAuthority.split(separator: "@", maxSplits: 1).map(String.init)
        guard credentialAndServer.count == 2 else {
            throw ProxyLinkParserError.invalidShadowsocksPayload
        }

        let methodAndPassword = credentialAndServer[0].split(separator: ":", maxSplits: 1).map(String.init)
        guard methodAndPassword.count == 2 else {
            throw ProxyLinkParserError.missingCredential
        }

        let serverAndPort = credentialAndServer[1].split(separator: ":", maxSplits: 1).map(String.init)
        guard serverAndPort.count == 2 else {
            throw ProxyLinkParserError.missingHost
        }
        guard let port = Int(serverAndPort[1]) else {
            throw ProxyLinkParserError.invalidPort
        }

        return ProxyProfile(
            name: name?.isEmpty == false ? name! : serverAndPort[0],
            server: serverAndPort[0],
            port: port,
            proto: .shadowsocks,
            credential: methodAndPassword[1],
            method: methodAndPassword[0]
        )
    }

    // MARK: - VMess（base64 JSON）

    private static func parseVmess(_ raw: String) throws -> ProxyProfile {
        let prefix = "vmess://"
        guard raw.lowercased().hasPrefix(prefix) else {
            throw ProxyLinkParserError.invalidURL
        }

        let encoded = String(raw.dropFirst(prefix.count))
        // vmess 链接的 payload 有两种：base64 JSON，或 base64 的 user@host:port
        guard let data = base64URLDecode(encoded).flatMap({ $0.data(using: .utf8) }),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let address = json["add"] as? String,
              let portNumber = (json["port"] as? String).flatMap(Int.init(_:)) ?? (json["port"] as? Int)
        else {
            // 尝试 user@host:port 形式
            let decoded = base64URLDecode(encoded) ?? ""
            let parts = decoded.split(separator: "@", maxSplits: 1).map(String.init)
            guard parts.count == 2 else {
                throw ProxyLinkParserError.invalidVmessPayload
            }
            let serverParts = parts[1].split(separator: ":", maxSplits: 1).map(String.init)
            guard serverParts.count == 2, let portNumber = Int(serverParts[1]) else {
                throw ProxyLinkParserError.invalidPort
            }
            return ProxyProfile(
                name: serverParts[0],
                server: serverParts[0],
                port: portNumber,
                proto: .vmess,
                credential: parts[0],
                sni: nil
            )
        }

        let tls = (json["tls"] as? String) ?? ""
        return ProxyProfile(
            name: (json["ps"] as? String) ?? address,
            server: address,
            port: portNumber,
            proto: .vmess,
            credential: (json["id"] as? String) ?? "",
            sni: (json["sni"] as? String) ?? (json["host"] as? String),
            method: tls.isEmpty ? nil : "tls"
        )
    }

    // MARK: - Hysteria2

    private static func parseHysteria2(_ components: URLComponents, scheme: String) throws -> ProxyProfile {
        guard let host = components.host, host.isEmpty == false else {
            throw ProxyLinkParserError.missingHost
        }
        guard let port = components.port else {
            throw ProxyLinkParserError.invalidPort
        }
        guard let credential = components.user, credential.isEmpty == false else {
            throw ProxyLinkParserError.missingCredential
        }

        let query = queryItems(components)
        return ProxyProfile(
            name: displayName(components, fallback: host),
            server: host,
            port: port,
            proto: .hysteria2,
            credential: credential,
            sni: query["sni"] ?? query["peer"]
        )
    }

    // MARK: - TUIC

    private static func parseTuic(_ components: URLComponents) throws -> ProxyProfile {
        guard let host = components.host, host.isEmpty == false else {
            throw ProxyLinkParserError.missingHost
        }
        guard let port = components.port else {
            throw ProxyLinkParserError.invalidPort
        }
        guard let credential = components.user, credential.isEmpty == false else {
            throw ProxyLinkParserError.missingCredential
        }

        let query = queryItems(components)
        return ProxyProfile(
            name: displayName(components, fallback: host),
            server: host,
            port: port,
            proto: .tuic,
            credential: credential,
            sni: query["sni"] ?? query["peer"],
            method: query["obfs"]
        )
    }

    // MARK: - 公共辅助

    private static func queryItems(_ components: URLComponents) -> [String: String] {
        Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).compactMap { item in
            guard let value = item.value else {
                return nil
            }
            return (item.name.lowercased(), value)
        })
    }

    private static func displayName(_ components: URLComponents, fallback: String) -> String {
        guard let fragment = components.fragment?.removingPercentEncoding, fragment.isEmpty == false else {
            return fallback
        }

        return fragment
    }

    private static func username(from raw: String, scheme: String) -> String {
        let prefix = "\(scheme)://"
        guard raw.lowercased().hasPrefix(prefix) else {
            return ""
        }

        let rest = raw.dropFirst(prefix.count)
        guard let atIndex = rest.firstIndex(of: "@") else {
            return ""
        }

        return String(rest[..<atIndex]).removingPercentEncoding ?? String(rest[..<atIndex])
    }

    private static func percentDecoded(_ value: String) -> String {
        value.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? value
    }

    private static func base64URLDecode(_ value: String) -> String? {
        var normalized = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")

        while normalized.count % 4 != 0 {
            normalized.append("=")
        }

        guard let data = Data(base64Encoded: normalized) else {
            return nil
        }

        return String(data: data, encoding: .utf8)
    }
}
