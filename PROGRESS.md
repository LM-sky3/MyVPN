# MyVPN 进度接力文件

> 新会话/压缩后先读这里，再抽查磁盘核对，严禁虚报。

## 一、已验证完成的文件

| 文件 | 状态 | 验证方式 |
|---|---|---|
| NOTES.md | ✅ 已写盘 | 磁盘存在 |
| project.yml | ✅ 已写盘（批次1） | YAML 语法校验通过；iOS 无法本地编译，以 GH Actions 跑通为准 |
| App/Info.plist | ✅ 已写盘（批次2） | plistlib 解析通过 |
| Tunnel/Info.plist | ✅ 已写盘（批次2） | plistlib 解析通过 |
| App/MyVPN.entitlements | ✅ 已写盘（批次2） | plistlib 解析通过 |
| Tunnel/MyVPNTunnel.entitlements | ✅ 已写盘（批次2） | plistlib 解析通过 |
| Tunnel/Sources/RunBlocking.swift | ✅ 已写盘（批次3） | 磁盘存在，724B |
| Tunnel/Sources/LibboxTunnelCore.swift | ✅ 已写盘（批次3） | 磁盘存在，5821B |
| Tunnel/Sources/LibboxPlatformAdapter.swift | ✅ 已写盘（批次3） | 磁盘存在，14121B |
| Tunnel/Sources/PacketTunnelProvider.swift | ✅ 已写盘（批次3） | 磁盘存在，7373B |
| Shared/AppConstants.swift | ✅ 已写盘（批次4） | 磁盘存在，708B |
| Shared/TunnelStatus.swift | ✅ 已写盘（批次4） | 磁盘存在，797B |
| Shared/TunnelConfiguration.swift | ✅ 已写盘（批次4） | 磁盘存在，3267B |
| Shared/DebugLogger.swift | ✅ 已写盘（批次4） | 磁盘存在，3432B |
| Shared/ProxyLinkParser.swift | ✅ 已写盘（批次4） | 磁盘存在，10980B |
| Shared/SingBoxConfigurationBuilder.swift | ✅ 已写盘（批次4） | 磁盘存在，7734B |
| App/Sources/MyVPNApp.swift | ✅ 已写盘（批次4） | 磁盘存在，241B |
| App/Sources/ContentView.swift | ✅ 已写盘（批次4） | 磁盘存在，3237B |
| App/Sources/VPNManager.swift | ✅ 已写盘（批次4） | 磁盘存在，4676B，140 行 |
| App/Sources/SubscriptionManager.swift | ✅ 已写盘（批次4） | 磁盘存在，10540B，283 行 |
| App/Sources/DesignSystem.swift | ✅ 已写盘（批次4） | 磁盘存在，11373B |
| App/Sources/HomeView.swift | ✅ 已写盘（批次4） | 磁盘存在，7414B，括号平衡 50/50 |
| App/Sources/ProfilesView.swift | ✅ 已写盘（批次4） | 磁盘存在，13859B，括号平衡 72/72 |
| App/Sources/DebugView.swift | ✅ 已写盘（批次4） | 磁盘存在，6347B，括号平衡 37/37 |
| .github/workflows/build-ipa.yml | ✅ 已写盘（批次5） | YAML 校验通过，7 步 |
| README.md | ✅ 已写盘（批次5） | 磁盘存在 |
| PROGRESS.md | ✅ 本文件 | — |

## 二、接口 / 数据结构约定

- **Bundle ID**：主 APP `com.lge.myvpn`，Tunnel 扩展 `com.lge.myvpn.tunnel`（侧载时用户可改，代码里用占位符集中管理）。
- **App Group**：`group.com.lge.myvpn.shared`，主 APP 与 Tunnel 扩展共用，存订阅配置和 sing-box 运行目录。
- **Tunnel 扩展 principal class**：`MyVPNTunnel.PacketTunnelProvider`（NEPacketTunnelProvider 子类）。
- **内核**：Libbox（sing-box 官方 iOS 预编译 xcframework），SPM 依赖 `https://github.com/singbox-libbox/libbox-apple.git` exact `1.14.11`，product 名 `Libbox`。
- **Libbox 关键 API**（已核实）：`LibboxSetup(options, &error)`、`LibboxCheckConfig(content, &error)`、`LibboxNewCommandServer(handler, platformAdapter, &error)`、`server.start()`、`server.startOrReloadService(configContent, options:)`、`server.closeService()`/`close()`/`pause()`/`wake()`；handler 实现 `LibboxCommandServerHandlerProtocol`（serviceStop/serviceReload/getSystemProxyStatus/setSystemProxyEnabled/writeDebugMessage/writeMessage）；平台适配器实现 `LibboxPlatformInterfaceProtocol`（openTun 等）。
- **订阅格式**：通用——Clash yaml / sing-box json / ss:// 散节点都吃；Clash yaml 用 Yams 解析后转 sing-box json。
- **配置存储**：主 APP 把生成的 sing-box json 写进 App Group 容器（`config.json`），Tunnel 扩展 startTunnel 时读取；同时通过 NEPacketTunnelProvider.startTunnel(options:) 传 `configContent` 兜底。
- **Tunnel 端已依赖的共享 API（批次4 必须按此实现，放 Shared/）**：
  - `AppConstants.appGroupIdentifier` = "group.com.lge.myvpn.shared"
  - `DebugLogger.shared.log(.info/.warning/.error/.debug, source: String, message: String)`
  - `TunnelConfiguration`：`profiles: [ProxyProfile]`、`activeProfileID: String?`、`routeMode`（enum，case `.global` / `.auto` / 其它）、`killSwitchEnabled: Bool`、`dnsProtectionEnabled: Bool`
  - `ProxyProfile`：`id: String`、`server: String`、`port: Int`、`proto`（enum，带 rawValue）
  - `TunnelConfigurationStore.load() -> TunnelConfiguration`（读 App Group）
  - `SingBoxConfigurationBuilder.build(from: TunnelConfiguration) throws -> String`
  - `TunnelConfigurationStore` 还需 `save()` 写回（主 APP 用）

## 三、下一步计划（分批，每批做完向 L哥汇报）

- [x] 批次1：PROGRESS.md + project.yml
- [x] 批次2：App/Info.plist、Tunnel/Info.plist、两个 .entitlements（project.yml 已改为引用显式文件，bundleId 显式指定 com.lge.myvpn / com.lge.myvpn.tunnel）
- [x] 批次3：Tunnel 端 Swift（RunBlocking / LibboxTunnelCore / LibboxPlatformAdapter / PacketTunnelProvider 四件已写盘）
- [x] 批次4：Shared/ 六件 + App/Sources/ 八件全部写盘并核对（App/Sources 实际 8 个文件：MyVPNApp、ContentView、VPNManager、SubscriptionManager、DesignSystem、HomeView、ProfilesView、DebugView；共享件在 Shared/）
- [x] 批次5：GitHub Actions workflow（build-ipa.yml，macos-latest + XcodeGen + 未签名 Release ipa + artifact 上传）+ README（构建/AltStore 侧载/免费账号 7 天限制说明）

## 四、最终交付状态

- 全部 5 批完成，源码 + project.yml + workflow + README 齐活，位于 `H:\AI_model\MyVPN\`。
- 下一步（L哥操作）：推 GitHub 仓库 → Actions 自动跑 → 下载未签名 ipa → AltStore 侧载。
- 唯一未验证项：iOS 编译只能靠 GitHub Actions 首跑验证；免费账号 Packet Tunnel entitlement 是已知风险点，报错就换付费账号。
