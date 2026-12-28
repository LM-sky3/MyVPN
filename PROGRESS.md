# MyVPN 进度接力文件

> 新会话/压缩后先读这里，再抽查磁盘核对，严禁虚报。

## 一、项目概况

- 目录：`H:\AI_model\MyVPN`，先读 `PROGRESS.md` 和 `NOTES.md` 再动手。
- 目标：iOS/macOS 翻墙 APP，封装 sing-box 内核（绝不手写协议栈），SwiftUI 壳。
- 本机 Windows 无 Xcode，一切编译靠云端：GitHub Actions（`ios-build.yml` + `codemagic.yml` 双 workflow）和 Codemagic（`codemagic.yaml`，已 push 到 `Liu-song/MyVPN`）。
- 用户 L哥，QQ 私聊 `private:3126388658`，中文，风格：干活利落说人话。

## 二、已验证完成的文件

| 文件 | 状态 | 验证方式 |
|---|---|---|
| NOTES.md | ✅ 已写盘 | 磁盘存在 |
| project.yml | ✅ 已写盘 | XcodeGen 0.31.2 + xcodegen 2.46.1 生成通过 |
| SingBoxKit SPM 包 | ✅ 已写盘 | swift-tools 6.1，macOS 14 target |
| App/Info.plist、Tunnel/Info.plist | ✅ 已写盘 | plistlib 解析通过 |
| App/MyVPN.entitlements、Tunnel/MyVPNTunnel.entitlements | ✅ 已写盘 | plistlib 解析通过（keychain + sandbox） |
| Tunnel/Sources/ 四件（RunBlocking / LibboxTunnelCore / LibboxPlatformAdapter / PacketTunnelProvider） | ✅ 已写盘 | 磁盘存在 |
| Shared/ 六件（AppConstants / TunnelStatus / TunnelConfiguration / DebugLogger / ProxyLinkParser / SingBoxConfigurationBuilder） | ✅ 已写盘 | 磁盘存在 |
| App/Sources/ 八件（MyVPNApp / ContentView / VPNManager / SubscriptionManager / DesignSystem / HomeView / ProfilesView / DebugView） | ✅ 已写盘 | 磁盘存在 |
| .github/workflows/ios-build.yml + codemagic.yml、codemagic.yaml | ✅ 已写盘并 push | 已推到 Liu-song/MyVPN |
| local-ci.sh | ✅ 全绿 | macOS runner 实测通过 |

## 三、接口 / 数据结构约定

- **Bundle ID**：主 APP `com.myvpn.app`，Tunnel 扩展 `com.myvpn.app.tunnel`（侧载时用户可改，代码里用占位符集中管理）。
- **App Group**：`group.com.myvpn.shared`，主 APP 与 Tunnel 扩展共用，存订阅配置和 sing-box 运行目录。
- **Tunnel 扩展 principal class**：`MyVPNTunnel.PacketTunnelProvider`（NEPacketTunnelProvider 子类）。
- **内核**：Libbox（sing-box 官方 iOS 预编译 xcframework），SPM 依赖 `https://github.com/sing-box/sing-box.git`，tag 见 NOTES.md。
- **订阅格式**：通用——Clash yaml / sing-box json / ss:// 散节点都吃；Clash yaml 用 Yams 解析后转 sing-box json。
- **配置存储**：主 APP 把生成的 sing-box json 写进 App Group 容器（`config.json`），Tunnel 扩展 startTunnel 时读取；同时通过 NEPacketTunnelProvider.startTunnel(options:) 传 `configContent` 兜底。

## 四、CI 现状（2026-12-28 晚）

- GH Actions 免费额度 0/30 并发，六池 matrix（macos-15, macos-15-intel, macos-14, macos-latest, macos-26, macos-26-intel）全 queued，排队 6h+。
- 六池彩票 run `52327300783` 在排；旧 run `52326206891`/`52325370741` 会自行超时（约 15:46Z），不用管。
- `gh` CLI 未装，用 `curl` + token 轮询 REST API（token 获取方式见 PROGRESS.md 旧记录或 NOTES.md）。

## 五、Codemagic 接入（进行中）

- 已用 L哥 Chrome 弹新窗口开 https://codemagic.io/start/ ，等他点：Sign up → Continue with GitHub → Authorize → 加 MyVPN 仓库 → 建 API token 贴给我。
- Codemagic 免费套餐实测：500 build min/月、100 credits/次、macOS 1 credit/min、无并发限制。
- API token 位置：Codemagic UI → Teams → Personal Account → Integrations → Codemagic API → Show（或 Account settings → API token）。
- API 端点（header `x-auth-token: <token>`）：
  - 列应用：`GET https://api.codemagic.io/apps`
  - 触发构建：`POST https://api.codemagic.io/api/v3/apps/{app_id}/builds`（body 传 appId/workflowId/branch/environment）
  - 查构建状态：`GET https://api.codemagic.io/api/v3/builds/{build_id}`
  - 取消：`POST https://api.codemagic.io/api/v3/builds/{build_id}/cancel`
- 连上后我用 API 触发/监控构建，替代 GH Actions 排队。

## 六、下一步计划

- [ ] 等 L哥完成 Codemagic GitHub 连接（他点授权）。
- [ ] 拿 Codemagic API token，用 API 触发首次构建并轮询结果。
- [ ] 构建成功后发 TestFlight/`MyVPN.app` 给 L哥。
- [ ] 若 Codemagic 也卡，回退 GH Actions 六池彩票 run `52327300783`。
- [ ] 更新 PROGRESS.md（先核实文件存在再写）。