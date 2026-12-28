# MyVPN 项目笔记（sing-box iOS 封装）

## 内核选型（2026-12-28 查证）
- 候选 1：`singbox-libbox/libbox-apple` — SPM 分发的预编译 Libbox.xcframework，iOS 15.0+，跟踪 SagerNet/sing-box 正式版（查证时 v1.14.10），每日自动构建。
  - SPM: `.package(url: "https://github.com/singbox-libbox/libbox-apple.git", exact: "1.14.10")`，product 名 `Libbox`（待核实 Package.swift 确认 binaryTarget 与 checksum）。
- 候选 2：`proother/sing-box-lib` — 提供 Libbox-ios.xcframework.zip（打了 fd 泄漏补丁，防 iOS 上本地规则集 "too many open files"），也有 SPM 集成方式。
- 参考实现：`lucudar/swift-tunnel-ios` — PacketTunnelProvider + LibboxTunnelCore + LibboxPlatformAdapter 三件套，直接抄结构。
- 官方 gomobile 绑定：`github.com/sagernet/sing-box/experimental/libbox` + `./mobile` 目录，ObjC 绑定（gomobile bind -libname=box）。

## 架构决定
- iOS APP = SwiftUI 主 App（订阅管理/节点列表/VPN 开关）+ NetworkExtension Packet Tunnel Provider（内嵌 sing-box libbox 内核）。
- 订阅：粘贴机场订阅 URL；Clash yaml 格式在 APP 内转换成 sing-box json（用 Yams 解析）；sing-box json 直接用。
- 构建：GitHub Actions macos-latest + XcodeGen（project.yml）出未签名/自签 ipa，AltStore 侧载。
- 兼容 iOS 15+。

## 待核实
- [ ] libbox-apple 的 Package.swift：binaryTarget url + checksum + product 名
- [ ] libbox Swift API 表面（NewInstance/Start/Stop 签名）——看 swift-tunnel-ios 源码
- [ ] 免费账号 Packet Tunnel  entitlement：com.apple.developer.networking.vpn 个人团队可用（待云端构建验证）