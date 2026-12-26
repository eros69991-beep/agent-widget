// 设置窗口的 SwiftUI 界面与窗口代理（从 MuseLogin.swift 原样搬出，一字未改）。
import Cocoa
import SwiftUI

struct ProviderKeyRow: View {
    let title: String
    let subtitle: String
    let placeholder: String
    let consoleURL: String
    let isConnected: Bool
    @Binding var key: String
    var region: Binding<String>? = nil
    var extraLabel: String? = nil
    var extraValue: Binding<String>? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                if isConnected {
                    Text(loc("已连接", "Connected"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(red: 0.19, green: 0.85, blue: 0.45))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color(red: 0.19, green: 0.85, blue: 0.45).opacity(0.16), in: Capsule())
                }
                Spacer()
                if let region {
                    Picker("", selection: region) {
                        Text(loc("国内", "China")).tag("cn")
                        Text(loc("国际", "Global")).tag("intl")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 96)
                }
                Button(loc("获取 Key", "Get Key")) {
                    if let u = URL(string: consoleURL) { NSWorkspace.shared.open(u) }
                }
                .font(.system(size: 10.5))
                .buttonStyle(.link)
            }
            Text(subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.52))
            HStack(spacing: 8) {
                SecureField(placeholder, text: $key)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))
                if let extraLabel, let extraValue {
                    Text(extraLabel)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.6))
                    TextField("50", text: extraValue)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 56)
                }
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct ProvidersSettingsView: View {
    @ObservedObject var vm: ProvidersSettingsModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // ── 统一多账号管理区（全平台支持，互不顶号） ──
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Text(loc("多账号管理（全平台支持 · 互不顶号 · 桌面角标 ×N）", "Accounts (every service · each signs in separately · ×N badge on the desktop)"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Color(red: 0.45, green: 0.78, blue: 1.0))
                            Spacer()
                            Button(loc("刷新状态", "Refresh")) {
                                runFetcherForce { vm.refreshStatuses() }
                            }
                            .font(.system(size: 10.5))
                            .controlSize(.mini)
                        }

                        if !vm.extraAccounts.isEmpty {
                            VStack(spacing: 6) {
                                ForEach(vm.extraAccounts) { acc in
                                    HStack(spacing: 8) {
                                        Text(providerDisplayName(acc.provider))
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(Color.white.opacity(0.12), in: Capsule())
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(acc.label)
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(.white)
                                            Text(acc.statusText)
                                                .font(.system(size: 10))
                                                .foregroundStyle(.white.opacity(0.55))
                                        }
                                        Spacer()
                                        Button(acc.kind == "key" ? loc("刷新", "Refresh") : loc("登录/同步", "Sign In / Sync")) {
                                            vm.loginExtraAccount(acc)
                                        }
                                        .controlSize(.mini)
                                        Button {
                                            vm.deleteExtraAccount(acc)
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(.red.opacity(0.85))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(8)
                                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }

                        // 添加新账号一行表单
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 8) {
                                Picker("", selection: $vm.newAccProvider) {
                                    ForEach(allMultiProviders, id: \.id) { p in
                                        Text(p.name).tag(p.id)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 138)

                                TextField(loc("账号别名（如：工作号 / 小号）", "Account name (e.g. Work, Personal)"), text: $vm.newAccLabel)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5))

                                Button(loc("+ 添加账号", "+ Add Account")) { vm.addExtraAccount() }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                            }
                            if providerKind(vm.newAccProvider) == "key" {
                                HStack(spacing: 8) {
                                    SecureField(loc("粘贴该账号的 API Key…", "Paste this account's API key…"), text: $vm.newAccKey)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                    Picker("", selection: $vm.newAccRegion) {
                                        Text(loc("国内", "China")).tag("cn")
                                        Text(loc("国际", "Global")).tag("intl")
                                    }
                                    .pickerStyle(.segmented)
                                    .labelsHidden()
                                    .frame(width: 90)
                                }
                            } else if providerKind(vm.newAccProvider) == "cli" {
                                Text(loc("点「+ 添加账号」会单独登录这个号，不会影响你的主号。", "\"+ Add Account\" signs this account in separately. Your main account isn't affected."))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.52))
                            } else {
                                Text(loc("点击「+ 添加账号」会为该号创建独立浏览器沙盒（WKWebsiteDataStore），登录 2 号不会把主号顶下线。", "\"+ Add Account\" gives this account its own browser storage, so signing in won't sign out your main account."))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.52))
                            }
                        }
                        .padding(9)
                        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
                    }
                    .padding(11)
                    .background(Color(red: 0.30, green: 0.55, blue: 0.96).opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.45, green: 0.78, blue: 1.0).opacity(0.25), lineWidth: 1))

                    Text(loc("网页登录接入（免找 Key）", "Sign In with Browser"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(loc("Muse（Meta）", "Muse (Meta)"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(vm.museStatus)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer()
                        Button(loc("登录 Muse", "Sign In to Muse")) { launchSelf(args: []) }
                            .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(loc("WorkBuddy（腾讯 · CodeBuddy 积分）", "WorkBuddy (Tencent CodeBuddy credits)"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(vm.wbStatus)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer()
                        Button(loc("登录 WorkBuddy", "Sign In to WorkBuddy")) { launchSelf(args: ["--workbuddy"]) }
                            .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(loc("GrokBot（xAI · 周额度池 / 余额）", "GrokBot (xAI · weekly pool / balance)"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(vm.gbStatus)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer()
                        Button(loc("登录 GrokBot", "Sign In to GrokBot")) { launchSelf(args: ["--grokbot"]) }
                            .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(loc("Gemini App（网页 / 桌面版 · 5 小时 + 每周）", "Gemini App (web / desktop · 5-hour + weekly)"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(vm.gaStatus)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer()
                        Button(loc("登录 Gemini App", "Sign In to Gemini App")) { launchSelf(args: ["--geminiapp"]) }
                            .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(loc("Cursor（套餐月额 / On-Demand）", "Cursor (monthly plan / On-Demand)"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(vm.cursorStatus)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer()
                        Button(loc("登录 Cursor", "Sign In to Cursor")) { launchSelf(args: ["--cursor"]) }
                            .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(loc("Windsurf（日 / 周额度池）", "Windsurf (daily / weekly limits)"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(vm.wsStatus)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer()
                        Button(loc("登录 Windsurf", "Sign In to Windsurf")) { launchSelf(args: ["--windsurf"]) }
                            .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(loc("Trae（字节 · 国际版 / 国内版月额）", "Trae (ByteDance · global / China monthly quota)"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(vm.traeStatus)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer()
                        Button(loc("登录 Trae", "Sign In to Trae")) { launchSelf(args: ["--trae"]) }
                            .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Text(loc("国产大模型（贴 Key 即自动显示圆环，留空则隐藏）", "Chinese AI services (paste a key to show the ring; leave blank to hide)"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.top, 4)

                    ProviderKeyRow(
                        title: loc("Kimi（月之暗面）", "Kimi (Moonshot AI)"),
                        subtitle: loc("支持 Kimi Code 会员 Key（sk-kimi-...，显示 5h/周额度）或 Moonshot 开放平台 Key（显示 ¥ 余额）", "Kimi Code membership key (sk-kimi-…, shows 5h/weekly limits) or Moonshot platform key (shows ¥ balance)"),
                        placeholder: loc("sk-kimi-... 或 sk-...", "sk-kimi-... or sk-..."),
                        consoleURL: "https://www.kimi.com/code/console",
                        isConnected: vm.connected.contains("kimi"),
                        key: $vm.kimiKey,
                        region: $vm.kimiRegion
                    )

                    ProviderKeyRow(
                        title: loc("MiniMax（海螺 Coding Plan）", "MiniMax (Coding Plan)"),
                        subtitle: loc("支持 M Plan / Coding Plan 专属 Key（sk-cp-...），自动显示 5h 与周剩余次数", "M Plan / Coding Plan key (sk-cp-…). Shows 5h and weekly requests left"),
                        placeholder: "sk-cp-...",
                        consoleURL: "https://platform.minimaxi.com/user-center/payment/coding-plan",
                        isConnected: vm.connected.contains("minimax"),
                        key: $vm.minimaxKey,
                        region: $vm.minimaxRegion
                    )

                    ProviderKeyRow(
                        title: loc("智谱 GLM（BigModel / Z.ai）", "Zhipu GLM (BigModel / Z.ai)"),
                        subtitle: loc("支持 GLM Coding Plan API Key，自动拉取 5h Token 窗口与周期限额", "GLM Coding Plan API key. Shows the 5h token window and cycle limit"),
                        placeholder: loc("智谱 API Key", "Zhipu API key"),
                        consoleURL: "https://bigmodel.cn/usercenter/proj-mgmt/apikeys",
                        isConnected: vm.connected.contains("glm"),
                        key: $vm.glmKey,
                        region: $vm.glmRegion
                    )

                    ProviderKeyRow(
                        title: loc("DeepSeek（深度求索）", "DeepSeek"),
                        subtitle: loc("调用官方余额接口显示 ¥/$ 余额（区分充值与赠送），预算上限仅用于计算圆环满度", "Shows your ¥/$ balance from the official API (paid vs. granted). The budget only sets what a full ring means"),
                        placeholder: "sk-...",
                        consoleURL: "https://platform.deepseek.com/api_keys",
                        isConnected: vm.connected.contains("deepseek"),
                        key: $vm.deepseekKey,
                        extraLabel: loc("满环预算:", "Full-ring budget:"),
                        extraValue: $vm.deepseekBudget
                    )

                    ProviderKeyRow(
                        title: loc("硅基流动（SiliconFlow）", "SiliconFlow"),
                        subtitle: loc("调用官方 /v1/user/info 接口显示总余额（区分充值与赠送余额）", "Shows your total balance from the official /v1/user/info API (paid vs. granted)"),
                        placeholder: "sk-...",
                        consoleURL: "https://cloud.siliconflow.cn/account/ak",
                        isConnected: vm.connected.contains("siliconflow"),
                        key: $vm.sfKey,
                        region: $vm.sfRegion,
                        extraLabel: loc("满环预算:", "Full-ring budget:"),
                        extraValue: $vm.sfBudget
                    )

                    Text(loc("海外主流补齐", "More services"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.top, 4)

                    ProviderKeyRow(
                        title: "GitHub Copilot",
                        subtitle: loc("可留空自动读取本机 gh / VS Code 登录态；若未自动识别也可手动贴入 GitHub Token", "Leave blank to use your gh / VS Code sign-in, or paste a GitHub token"),
                        placeholder: loc("留空自动检测，或贴入 ghu_ / gho_ / ghp_...", "Leave blank to detect, or paste ghu_ / gho_ / ghp_..."),
                        consoleURL: "https://github.com/settings/copilot",
                        isConnected: vm.connected.contains("copilot"),
                        key: $vm.copilotKey
                    )

                    ProviderKeyRow(
                        title: "OpenRouter",
                        subtitle: loc("查询账户剩余 Credits 与已消耗占比", "Shows credits left and how much you've used"),
                        placeholder: "sk-or-v1-...",
                        consoleURL: "https://openrouter.ai/settings/keys",
                        isConnected: vm.connected.contains("openrouter"),
                        key: $vm.openrouterKey
                    )
                }
                .padding(16)
            }

            Divider().opacity(0.2)
            HStack(spacing: 10) {
                Text(vm.statusMsg.isEmpty ? loc("密钥仅保存在本机 ~/.agent-widget/providers_auth.json（0600 权限，不同步云盘）", "Keys are saved only on this Mac in ~/.agent-widget/providers_auth.json (private to your user, never synced to iCloud)") : vm.statusMsg)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(2)
                Spacer()
                Button(vm.saving ? loc("刷新中…", "Refreshing…") : loc("保存并立即刷新", "Save & Refresh")) {
                    vm.saveAndRefresh()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(vm.saving)
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(white: 0.11))
        }
        .frame(minWidth: 560, minHeight: 620)
        .background(Color(white: 0.09))
    }
}

final class SettingsAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let vm = ProvidersSettingsModel()
    var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        installStandardMenus(appTitle: loc("模型接入管理", "Accounts & API Keys"))

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 660),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false
        )
        win.title = loc("AgentWidget · 管理更多模型（国产 / 海外）", "Agent Widget · Accounts & API Keys")
        win.appearance = NSAppearance(named: .darkAqua)
        win.delegate = self
        win.contentViewController = NSHostingController(rootView: ProvidersSettingsView(vm: vm))
        win.center()
        self.window = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.terminate(nil)
    }
}
