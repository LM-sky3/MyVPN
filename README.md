# MyVPN

iOS 机场订阅客户端：导入机场订阅链接，一键建立 VPN 隧道。内核用 [sing-box](https://github.com/SagerNet/sing-box)（Libbox 预编译 xcframework），主 APP 是 SwiftUI + NetworkExtension Packet Tunnel Provider。

## 功能

- 导入机场订阅（Clash YAML / sing-box JSON / 分享链接列表都能吃）
- 手动添加 vless:// / vmess:// / ss:// / trojan:// / hysteria2:// / tuic:// 分享链接
- 多节点管理：设为活跃、删除、协议/延迟徽标
- 路由模式：自动 / 全局 / 规则 / 直连
- DNS 防泄漏、Kill Switch
- 调试日志：sing-box 配置预览 + 运行日志查看

## 系统要求

- iOS 15.0 及以上（Libbox 最低要求）
- 构建：macOS + Xcode 15+（GitHub Actions 的 macos-latest 即可）

## 构建步骤

### 方式一：GitHub Actions 云端构建（推荐，本机 Windows 也能触发）

1. 把整个 `MyVPN` 目录推到一个 GitHub 仓库：

   ```powershell
   cd H:\AI_model\MyVPN
   git init
   git add .
   git commit -m "MyVPN v1"
   git remote add origin https://github.com/<你的用户名>/MyVPN.git
   git push -u origin main
   ```

2. 仓库 Actions 页面会自动跑 `Build MyVPN IPA`（push 到 main 或手动触发均可）。
3. 跑完后在 Action 运行页面底部 **Artifacts** 下载 `MyVPN-unsigned-ipa`，解压得到 `MyVPN-unsigned.ipa`。

### 方式二：本地 Mac 构建

```bash
brew install xcodegen
cd MyVPN
xcodegen generate
xcodebuild build -project MyVPN.xcodeproj -scheme MyVPN -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=""
# 产物在 build/Release-iphoneos/MyVPN.app，自己 zip 成 Payload 目录即可
```

## 安装到 iPhone（免越狱）

未签名 IPA 不能直接装，需要重签名侧载。推荐 **AltStore**：

1. PC 装 [AltServer](https://altstore.io)（Windows 下载 AltServer-Setup.exe）。
2. iPhone 和 PC 连同一 WiFi（或 USB + iphost 也行），iPhone 装 [AltStore](https://altstore.io)（AltServer 菜单 → Install AltStore to iPhone，需要 Apple ID 登录一次）。
3. iPhone 上打开 AltStore → 我的 → 右上角 + → 选 `MyVPN-unsigned.ipa` → 安装。
4. 首次安装后去 **设置 → 通用 → VPN与设备管理 → 信任** 信任开发者证书。
5. 桌面出现 MyVPN 图标，打开后添加 VPN 配置时选 Tunnel 扩展即可。

### 免费 Apple ID 的限制

- 侧载 APP **7 天过期**，到期打不开。AltStore 保活：iPhone 和跑着 AltServer 的 PC 在同一 WiFi 时，AltStore 会自动后台重签，无感续命。
- 偶尔过期打不开时：PC 开 AltServer → iPhone 设置里把 AltStore 刷新一下，或直接用 AltStore 重装一次 IPA。
- 想彻底摆脱 7 天限制：花 $99 加入 Apple Developer Program，用付费证书重签构建即可（工程里换签名身份就行，代码不用动）。

## 工程结构

```
MyVPN/
├── project.yml              # XcodeGen 工程定义（主 APP + Tunnel 扩展）
├── App/
│   ├── Info.plist
│   ├── MyVPN.entitlements
│   └── Sources/             # SwiftUI 主 APP（8 个文件）
├── Tunnel/
│   ├── Info.plist
│   ├── MyVPNTunnel.entitlements
│   └── Sources/             # Packet Tunnel Provider + Libbox 适配（4 个文件）
├── Shared/                  # 主 APP 与 Tunnel 共享（配置/解析/日志，6 个文件）
└── .github/workflows/       # 云端构建 workflow
```

## 已知坑

- **免费账号 Packet Tunnel entitlement**：个人免费团队理论上支持 NEPacketTunnelProvider，如果云端构建报 entitlement 错误，换付费开发者账号重跑即可。
- **Libbox 版本**：锁死 1.14.11（与 sing-box 官方同步），升级改 `project.yml` 里 SPM 版本即可。
- **iOS 本地编译验证不了**：Windows 上没有 Xcode，一切以 GitHub Actions 跑通为准。