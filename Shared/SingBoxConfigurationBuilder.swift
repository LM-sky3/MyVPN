import Foundation

enum SingBoxConfigurationError: LocalizedError {
    case missingProfile
    case unsupportedProtocol(ProxyProtocol)

    var errorDescription: String? {
        switch self {
        case .missingProfile:
            return "没有可用的节点，请先导入订阅或添加节点"
        case let .unsupportedProtocol(proto):
            return "暂不支持的协议：\(proto.rawValue)"
        }
    }
}

/// 把 TunnelConfiguration 翻译成 sing-box 完整 JSON 配置，交给 Libbox 直接加载
enum SingBoxConfigurationBuilder {
    static func build(from config: TunnelConfiguration) throws -> String {
        guard let activeProfile = config.profiles.first(where: { profile in
            profile.id == config.activeProfileID
        }) ?? config.profiles.first else {
            throw SingBoxConfigurationError.missingProfile
        }

        var outbounds: [[String: Any]] = [
            outbound(for: activeProfile),
            [
                "type": "direct",
                "tag": "direct"
            ],
            [
                "type": "block",
                "tag": "block"
            ]
        ]

        let finalSelector: String
        switch config.routeMode {
        case .direct:
            finalSelector = "direct"
        case .auto, .global, .rule:
            finalSelector = "proxy"
        }

        var dnsFinal = "proxy"
        if config.dnsProtectionEnabled == false {
            dnsFinal = "local"
        }

        var routeRules: [[String: Any]] = [
            [
                "protocol": "dns",
                "action": "hijack-dns"
            ],
            [
                "ip_is_private": true,
                "action": config.routeMode == .direct ? "direct" : "proxy"
            ]
        ]

        // direct 模式：全走直连，只留 sniff 分流规则兜底
        if config.routeMode == .direct {
            routeRules.append([
                "network": "udp",
                "port": [443],
                "action": "direct"
            ])
        }

        // auto 模式加 geo 规则：国内直连、国外走代理
        if config.routeMode == .auto {
            routeRules.insert([
                "rule_set": "geosite-cn",
                "action": "direct"
            ], at: 0)
            routeRules.insert([
                "rule_set": "geoip-cn",
                "action": "direct"
            ], at: 1)
        }

        let configuration: [String: Any] = [
            "log": [
                "level": "warn",
                "timestamp": true
            ],
            "dns": [
                [
                    "server": "https://1.1.1.1/dns-query",
                    "detour": "proxy",
                    "tag": "remote"
                ],
                [
                    "type": "local",
                    "detour": "direct",
                    "tag": "local"
                ]
            ],
            "inbounds": [
                [
                    "type": "tun",
                    "tag": "tun-in",
                    "address": [
                        "172.19.0.1/30",
                        "fdfe:dcba:9876::1/126"
                    ],
                    "mtu": 1280,
                    "auto_route": true,
                    "strict_route": config.killSwitchEnabled,
                    "stack": "gvisor"
                ]
            ],
            "outbounds": outbounds,
            "route": [
                "rules": routeRules,
                "rule_set": [
                    [
                        "tag": "geosite-cn",
                        "type": "remote",
                        "format": "source",
                        "url": "https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-cn.srs",
                        "download_detour": "proxy"
                    ],
                    [
                        "tag": "geoip-cn",
                        "type": "remote",
                        "format": "source",
                        "url": "https://raw.githubusercontent.com/SagerNet/sing-geoip/rule-set/geoip-cn.srs",
                        "download_detour": "proxy"
                    ]
                ],
                "auto_detect_interface": true,
                "default_domain_resolver": "local",
                "final": finalSelector
            ]
        ]

        let data = try JSONSerialization.data(withJSONObject: configuration, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Outbound 生成

    private static func outbound(for profile: ProxyProfile) -> [String: Any] {
        switch profile.proto {
        case .vless:
            var outbound: [String: Any] = [
                "type": "vless",
                "tag": "proxy",
                "server": profile.server,
                "server_port": profile.port,
                "uuid": profile.credential,
                "packet_encoding": "xudp",
                "tls": tlsBlock(for: profile),
                "transport": [
                    "type": profile.method ?? "tcp"
                ]
            ]

            if let flow = profile.flow, flow.isEmpty == false {
                outbound["flow"] = flow
            }

            return outbound

        case .vmess:
            var outbound: [String: Any] = [
                "type": "vmess",
                "tag": "proxy",
                "server": profile.server,
                "server_port": profile.port,
                "uuid": profile.credential,
                "security": profile.method ?? "auto",
                "tls": tlsBlock(for: profile),
                "transport": [
                    "type": "tcp"
                ]
            ]

            return outbound

        case .trojan:
            return [
                "type": "trojan",
                "tag": "proxy",
                "server": profile.server,
                "server_port": profile.port,
                "password": profile.credential,
                "tls": tlsBlock(for: profile),
                "transport": [
                    "type": "tcp"
                ]
            ]

        case .shadowsocks:
            return [
                "type": "shadowsocks",
                "tag": "proxy",
                "server": profile.server,
                "server_port": profile.port,
                "method": profile.method ?? "2022-blake3-aes-128-gcm",
                "password": profile.credential
            ]

        case .hysteria2:
            var outbound: [String: Any] = [
                "type": "hysteria2",
                "tag": "proxy",
                "server": profile.server,
                "server_port": profile.port,
                "password": profile.credential,
                "tls": tlsBlock(for: profile)
            ]

            return outbound

        case .tuic:
            return [
                "type": "tuic",
                "tag": "proxy",
                "server": profile.server,
                "server_port": profile.port,
                "uuid": profile.credential,
                "password": profile.credential,
                "congestion_control": "bbr",
                "tls": tlsBlock(for: profile)
            ]
        }
    }

    private static func tlsBlock(for profile: ProxyProfile) -> [String: Any] {
        var tls: [String: Any] = [
            "enabled": true,
            "server_name": profile.sni ?? profile.server,
            "insecure": profile.sni == nil,
            "utls": [
                "enabled": true,
                "fingerprint": "chrome"
            ]
        ]

        return tls
    }
}
