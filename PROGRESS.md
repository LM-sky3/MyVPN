# MyVPN (sing-box iOS) 进度

## 一、已验证完成的文件

| 文件 | 状态 | 备注 |
|---|---|---|
| codemagic.yaml | ✅ 已写盘并 push | 56 行，triggering 用 `branch_patterns` 列表格式（校验通过） |
| Tunnel/Sources/ 四件（RunBlocking / LibboxTunnelCore / LibboxPlatformAdapter / PacketTunnelProvider） | ✅ 已写盘 | LibboxTunnelCore 已按 1.14.11 handler 协议重写（26 方法）；LibboxPlatformAdapter 已按 1.14.11 platform interface 重写（27 方法） |
| Shared/ 六件（AppConstants / TunnelStatus / TunnelConfiguration / DebugLogger / ProxyLinkParser / SingBoxConfigurationBuilder） | ✅ 已写盘 | 云端构建编译通过（仅 outbound never-mutated 警告） |
| project.yml | ✅ | iOS deployment target 16.0 |

## 二、接口/数据结构约定

- Libbox 版本：**1.14.11**（SPM 包在 `H:\AI_model\libbox-src\`，源码同目录可查）
- `LibboxPlatformInterfaceProtocol` 27 个方法全签名见 `H:\AI_model\libbox-src\libbox\platform_apple.go`
- `LibboxCommandServerHandlerProtocol` 26 个方法，TunnelCore 已对齐
- openTun 拿 fd：`provider.packetFlow.value(forKeyPath: "socket.fileDescriptor") as? Int32`（官方 singbox-for-apple 同款写法）
- Libbox 1.14.11 关键类型：`LibboxNetworkInterface`(name/addresses/type/mtu/metered)、`LibboxInterfaceTypeWIFI/Wired/Other` 是全局 Int32 常量、`LibboxWIFIState(wifiSSID:wifiBSSID:)` nullable init、`LibboxSystemProxyStatus` 非空 init

## 三、构建历史

1. `b1d6c33`：codemagic.yaml 校验失败（`branch_pattern` 拼写）→ 改 `branch_patterns` 列表后 push 成功。
2. Build `6b3287702ec2fb6a1d46aa85`（commit b1d6c33）：失败，1m41s。报错 = NavigationStack + scrollContentBackground 需 iOS 16。
3. commit `8d9e46d`：deployment target 提到 16.0。
4. commit `b5233fd`（2026-12-29 01:18 push）：重写 LibboxTunnelCore + LibboxPlatformAdapter 对齐 1.14.11 协议。**Codemagic 构建已触发，截至 01:29 状态 pending**（免费 tier 排队慢）。

## 四、下一步

1. 查 commit `b5233fd` 的 Codemagic 构建结果：
   - GitHub commit status：`GET https://api.github.com/repos/LM-sky3/MyVPN/commits/b5233fd/status`（token 在 git remote URL 里）
   - 或 Codemagic API（需要 CM token，本机没存）
2. 若失败，拉日志看报错：Codemagic 网页端或 API。
3. 若成功，下载 IPA 装 TestFlight / 侧载。
4. 待办：`LibboxTunnelCore.swift` 的 26 方法 handler 虽已对齐，但云端编译可能还有签名细节错，按日志逐个修。

## 五、仓库信息

- GitHub: `https://github.com/LM-sky3/MyVPN`，token 嵌在 remote URL（ghp_ 开头）
- Codemagic 团队：lingshi20252025-cmyk，免费额 250 min/月，mac_mini_m2
- push 命令：`git -c http.extraHeader="Authorization: token <token>" push origin main`（token 从 remote URL 提取）

## 六、审计修复记录（2026-07-29，本地已改，未推远端）

全仓审计后修了 3 处，均已备份 `.bak`：

1. `App/Sources/HomeView.swift`：`routeModeTitle` 原来对 `ProxyProfile.proto`（ProxyProtocol）做 switch 且写了不存在的 `case .auto`，编译必挂。改为对 `RouteMode`（`vpn.config.routeMode`）做 switch，四 case 全覆盖（自动/全局/分流/直连）；L123 徽章改用 `vpn.config.routeMode.routeModeTitle`。
2. `App/Info.plist`：`MinimumOSVersion` 15.0 → 16.0，与 project.yml deploymentTarget 对齐。
3. `Shared/ProxyLinkParser.swift` L112：`raw.range(of: "://")!` 强解包改为 `guard let ... else { throw ProxyLinkParserError.invalidURL }`。

待办/遗留：

- 未签名 IPA 的 TUN entitlement（packet-tunnel-provider）能否被免费 Apple ID 重签激活，等 L哥实际签一次才知道（NOTES.md 挂着）。
- CI 连挂 11 次是 GitHub runner 池拥堵（macOS arm64 容量紧张，run 52537807659 排队 15 分钟后被 cancel），非代码问题；等池子缓过来或换 Codemagic。
