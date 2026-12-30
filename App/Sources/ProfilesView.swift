import SwiftUI

/// 节点管理页：节点列表 + 链接/订阅导入 + 删除/设为活跃
struct ProfilesView: View {
    @EnvironmentObject private var vpn: VPNManager
    @StateObject private var subscriptionManager = SubscriptionManager()

    @State private var isImporting = false
    @State private var importText = ""
    @State private var importError: String?
    @State private var subscriptionURL = ""

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        nodeList
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 116)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $isImporting) {
                ImportProfileSheet(
                    text: $importText,
                    subscriptionURL: $subscriptionURL,
                    error: importError,
                    onCancel: {
                        isImporting = false
                        importError = nil
                    },
                    onImportLink: importLink,
                    onImportSubscription: importSubscription
                )
            }
        }
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("节点")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                Text("已配置 \(vpn.config.profiles.count) 个节点")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            MinimalIconButton(systemName: "link.badge.plus", accessibilityLabel: "导入节点") {
                isImporting = true
            }

            MinimalIconButton(systemName: "plus", accessibilityLabel: "添加演示节点") {
                addDemoProfile()
            }
        }
    }

    // MARK: - 节点列表

    private var nodeList: some View {
        VStack(spacing: 10) {
            if vpn.config.profiles.isEmpty {
                EmptyNodeState()
                    .panel()
            } else {
                ForEach(vpn.config.profiles) { profile in
                    ProfileRow(
                        profile: profile,
                        isSelected: selectedID == profile.id,
                        isConnected: vpn.status.isActive && selectedID == profile.id
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        vpn.config.activeProfileID = profile.id
                        vpn.saveConfig()
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            deleteProfile(profile)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }

                        Button {
                            vpn.config.activeProfileID = profile.id
                            vpn.saveConfig()
                        } label: {
                            Label("设为活跃", systemImage: "checkmark.circle")
                        }
                        .tint(STColor.accent)
                    }
                }
            }
        }
    }

    private var selectedID: UUID? {
        vpn.config.activeProfileID ?? vpn.config.profiles.first?.id
    }

    // MARK: - 操作

    private func addDemoProfile() {
        let profile = ProxyProfile(
            name: "新节点",
            server: "server.example.com",
            port: 443,
            proto: .vless,
            credential: "00000000-0000-0000-0000-000000000000"
        )
        vpn.config.profiles.append(profile)
        vpn.config.activeProfileID = profile.id
        vpn.saveConfig()
    }

    private func deleteProfile(_ profile: ProxyProfile) {
        vpn.config.profiles.removeAll { $0.id == profile.id }
        if vpn.config.activeProfileID == profile.id {
            vpn.config.activeProfileID = vpn.config.profiles.first?.id
        }
        vpn.saveConfig()
        DebugLogger.shared.log(.info, source: "Profiles", "删除节点：\(profile.name)")
    }

    /// 导入链接文本：单条分享链接，或多条（每行一条 / 整段 Base64 均可）
    private func importLink() {
        let raw = importText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }

        do {
            let profiles: [ProxyProfile]
            if raw.contains("://") && !raw.contains("\n") && !raw.contains("\r") {
                profiles = [try ProxyLinkParser.parse(raw)]
            } else {
                profiles = try SubscriptionManager.parse(data: Data(raw.utf8))
            }
            guard let first = profiles.first else {
                throw SubscriptionImportError.emptyResponse
            }
            vpn.config.profiles.append(contentsOf: profiles)
            vpn.config.activeProfileID = first.id
            vpn.saveConfig()
            DebugLogger.shared.log(.info, source: "Profiles", "导入 \(profiles.count) 个节点，首个 \(first.proto.rawValue)：\(first.name)")
            importText = ""
            importError = nil
            isImporting = false
        } catch {
            importError = error.localizedDescription
            DebugLogger.shared.log(.error, source: "Profiles", "导入失败：\(error.localizedDescription)")
        }
    }

    /// 导入机场订阅（Clash YAML / sing-box JSON / 分享链接列表）
    private func importSubscription() {
        let url = subscriptionURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }

        Task {
            let profiles = await subscriptionManager.importSubscription(url: url)
            await MainActor.run {
                if profiles.isEmpty {
                    importError = subscriptionManager.lastError ?? "订阅拉取失败"
                    DebugLogger.shared.log(.error, source: "Profiles", "订阅导入失败：\(subscriptionManager.lastError ?? "空")")
                } else {
                    vpn.config.profiles.append(contentsOf: profiles)
                    vpn.config.activeProfileID = profiles.first?.id
                    vpn.saveConfig()
                    DebugLogger.shared.log(.info, source: "Profiles", "订阅导入成功：\(profiles.count) 个节点")
                    subscriptionURL = ""
                    importError = nil
                    isImporting = false
                }
            }
        }
    }
}

// MARK: - 空状态

private struct EmptyNodeState: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "server.rack")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("还没有节点")
                .font(.headline)
            Text("点右上角链接图标导入机场订阅或分享链接")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 导入弹窗

private struct ImportProfileSheet: View {
    @Binding var text: String
    @Binding var subscriptionURL: String
    let error: String?
    let onCancel: () -> Void
    let onImportLink: () -> Void
    let onImportSubscription: () -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()

                VStack(alignment: .leading, spacing: 14) {
                    // 订阅地址
                    VStack(alignment: .leading, spacing: 6) {
                        Text("机场订阅地址")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextField("https://机场地址/sub?token=...", text: $subscriptionURL)
                            .font(.system(.footnote, design: .monospaced))
                            .padding(12)
                            .background(Color.primary.opacity(0.055))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)

                        Button {
                            onImportSubscription()
                        } label: {
                            Label("导入订阅", systemImage: "square.and.arrow.down")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(STColor.accent)
                        .disabled(subscriptionURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    Divider()

                    // 单条分享链接
                    VStack(alignment: .leading, spacing: 6) {
                        Text("分享链接 / 节点文本")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextEditor(text: $text)
                            .font(.system(.footnote, design: .monospaced))
                            .frame(minHeight: 150)
                            .padding(12)
                            .scrollContentBackground(.hidden)
                            .background(Color.primary.opacity(0.055))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        Button {
                            onImportLink()
                        } label: {
                            Label("导入链接", systemImage: "link")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if let error {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(STColor.warning)
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle("导入节点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                }
            }
        }
    }
}

// MARK: - 节点行

private struct ProfileRow: View {
    let profile: ProxyProfile
    let isSelected: Bool
    let isConnected: Bool

    var body: some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(iconBackground)
                    .frame(width: 44, height: 44)
                Image(systemName: protocolIcon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.black : Color.secondary)
            }

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Text(profile.name)
                        .font(.system(.headline, design: .rounded, weight: .semibold))
                        .lineLimit(1)
                    if isConnected {
                        StatusDot(isActive: true)
                    }
                }

                Text("\(profile.server):\(profile.port)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                HStack(spacing: 7) {
                    CapsuleBadge(text: profile.proto.rawValue, systemName: "network")
                    CapsuleBadge(text: latencyText, systemName: "timer")
                    if let sni = profile.sni, !sni.isEmpty {
                        CapsuleBadge(text: sni, systemName: "globe")
                    }
                }
            }

            Spacer(minLength: 8)

            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(isSelected ? STColor.accent : Color.secondary.opacity(0.45))
        }
        .panel()
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? STColor.accent : Color.clear)
                .frame(width: 3)
        }
    }

    private var iconBackground: Color {
        isSelected ? STColor.accent : Color.primary.opacity(0.065)
    }

    private var latencyText: String {
        guard let latency = profile.latencyMS else { return "--" }
        return "\(latency) ms"
    }

    private var protocolIcon: String {
        switch profile.proto {
        case .vless: return "lock.shield"
        case .vmess: return "network"
        case .hysteria2, .tuic: return "bolt"
        case .trojan: return "shield.lefthalf.filled"
        case .shadowsocks: return "circle.hexagongrid"
        }
    }
}