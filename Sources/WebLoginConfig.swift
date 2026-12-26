// 7 家网页登录窗口的差异配置表与纯判断函数（不碰界面、文件或钥匙串，便于直接编译测试）。
import Foundation

enum WebLoginProvider: String, CaseIterable {
    case workbuddy
    case grokbot
    case geminiapp
    case cursor
    case windsurf
    case trae
    case muse
}

struct WebLoginSize: Equatable {
    let width: Int
    let height: Int
}

struct WebLoginButtonSpec {
    let title: () -> String
    let rightOffset: Int
    let width: Int
}

enum WebLoginScanHostRule: Equatable {
    /// 这几个域名和它们下面的子域名
    case domains([String])
    case exact([String])

    var kindName: String {
        switch self {
        case .domains: return "domains"
        case .exact: return "exact"
        }
    }

    var hosts: [String] {
        switch self {
        case .domains(let list), .exact(let list): return list
        }
    }
}

enum WebLoginClearEmptyBehavior: String, Equatable {
    case ignore
    case callRemoveData
    case updateAndReloadDirectly
}

struct WebLoginRegionSpec {
    let primaryURL: String
    let secondaryURL: String
    let detectSecondarySubstring: String
    let buttonRightOffset: Int
    let buttonWidth: Int
    let switchToPrimaryTitle: () -> String
    let switchToSecondaryTitle: () -> String
    let switchedToPrimaryStatus: (() -> String)?
    let switchedToSecondaryStatus: (() -> String)?
    let reloadUsesCurrentRegion: Bool
}

struct WebLoginMuseStatuses {
    let fetchingAPI: () -> String
    let openingSubPage: () -> String
    let onSubPage: () -> String
    let otherHostTemplate: () -> String
    let authedReadingSub: () -> String
    let loadFailedTemplate: () -> String
}

struct WebLoginSpec {
    let provider: WebLoginProvider
    let launchFlag: String
    let messageHandler: String
    let windowSize: WebLoginSize
    let headlessSize: WebLoginSize
    let menuTitle: () -> String
    let windowTitle: () -> String
    let popupTitle: () -> String
    let statusLabelWidth: Int
    let initialStatus: () -> String
    let syncButton: WebLoginButtonSpec
    let clearButton: WebLoginButtonSpec
    let syncingStatus: () -> String
    let clearedStatus: () -> String
    let successTemplate: () -> String
    let headlessTimeout: Double
    let headlessTimeoutLog: Bool
    let headlessCloseDelay: Double
    let foregroundCloseDelay: Double
    let defaultURL: String
    let remembersUsageURL: Bool
    let scanHostRule: WebLoginScanHostRule
    let didFinishDelays: [Double]
    let clearDomains: [String]
    let clearEmptyBehavior: WebLoginClearEmptyBehavior
    let defaultDataFileName: String
    let defaultStateFileName: String
    let region: WebLoginRegionSpec?
    // 以下为各家专有参数（仅对应钩子使用）
    let redirectDelay: Double?
    let signedOutCloseDelay: Double?
    let otherHostTemplate: (() -> String)?
    let unauthStatus: (() -> String)?
    let subURL: String?
    let subAPIURL: String?
    let museStatuses: WebLoginMuseStatuses?
}

func webLoginSpec(for provider: WebLoginProvider) -> WebLoginSpec {
    switch provider {
    case .workbuddy:
        return WebLoginSpec(
            provider: .workbuddy,
            launchFlag: "--workbuddy",
            messageHandler: "agentWidgetWB",
            windowSize: WebLoginSize(width: 920, height: 720),
            headlessSize: WebLoginSize(width: 960, height: 700),
            menuTitle: { loc("WorkBuddy 登录", "WorkBuddy Sign-in") },
            windowTitle: { loc("登录 WorkBuddy（腾讯 · CodeBuddy 积分同步）", "Sign In to WorkBuddy (syncs CodeBuddy credits)") },
            popupTitle: { loc("WorkBuddy 授权登录", "WorkBuddy Sign-in") },
            statusLabelWidth: 580,
            initialStatus: { loc("登录并点右上角头像进入「用量管理」页面后，点右侧「同步积分」即可自动记录", "Sign in, click your avatar at the top right and open the usage page, then click \"Sync Credits\" on the right.") },
            syncButton: WebLoginButtonSpec(title: { loc("同步积分", "Sync Credits") }, rightOffset: 178, width: 82),
            clearButton: WebLoginButtonSpec(title: { loc("清除登录", "Sign Out") }, rightOffset: 90, width: 78),
            syncingStatus: { loc("正在扫描当前页面的积分信息…", "Reading credits from this page…") },
            clearedStatus: { loc("已清除登录态", "Signed out") },
            successTemplate: { loc("✓ 已同步 WorkBuddy 积分（{summary}），后续将自动后台刷新", "✓ WorkBuddy credits synced ({summary}). It will keep updating in the background.") },
            headlessTimeout: 18,
            headlessTimeoutLog: false,
            headlessCloseDelay: 0.4,
            foregroundCloseDelay: 1.5,
            defaultURL: "https://www.codebuddy.cn/",
            remembersUsageURL: true,
            scanHostRule: .domains(["codebuddy.cn", "codebuddy.ai"]),
            didFinishDelays: [2.5],
            clearDomains: ["codebuddy", "workbuddy", "tencent"],
            clearEmptyBehavior: .ignore,
            defaultDataFileName: "workbuddy.json",
            defaultStateFileName: "workbuddy_web_state.json",
            region: WebLoginRegionSpec(
                primaryURL: "https://www.codebuddy.cn/",
                secondaryURL: "https://www.codebuddy.ai/",
                detectSecondarySubstring: "",
                buttonRightOffset: 266,
                buttonWidth: 82,
                switchToPrimaryTitle: { loc("切国内版", "Switch to China") },
                switchToSecondaryTitle: { loc("切国际版", "Switch to Global") },
                switchedToPrimaryStatus: nil,
                switchedToSecondaryStatus: nil,
                reloadUsesCurrentRegion: false
            ),
            redirectDelay: nil,
            signedOutCloseDelay: nil,
            otherHostTemplate: nil,
            unauthStatus: nil,
            subURL: nil,
            subAPIURL: nil,
            museStatuses: nil
        )
    case .grokbot:
        return WebLoginSpec(
            provider: .grokbot,
            launchFlag: "--grokbot",
            messageHandler: "agentWidgetGB",
            windowSize: WebLoginSize(width: 920, height: 720),
            headlessSize: WebLoginSize(width: 960, height: 700),
            menuTitle: { loc("GrokBot 登录", "GrokBot Sign-in") },
            windowTitle: { loc("登录 GrokBot（xAI · grok.com/dashboard）", "Sign In to GrokBot (xAI · grok.com/dashboard)") },
            popupTitle: { loc("GrokBot 授权登录", "GrokBot Sign-in") },
            statusLabelWidth: 620,
            initialStatus: { loc("登录 grok.com 并打开 Usage 标签页后，自动同步 GrokBot 周额度池与余额", "Sign in to grok.com and open the Usage tab to sync your GrokBot weekly pool and balance.") },
            syncButton: WebLoginButtonSpec(title: { loc("同步额度", "Sync Quota") }, rightOffset: 178, width: 82),
            clearButton: WebLoginButtonSpec(title: { loc("清除登录", "Sign Out") }, rightOffset: 90, width: 78),
            syncingStatus: { loc("正在扫描当前页面的 GrokBot 额度…", "Reading GrokBot quota from this page…") },
            clearedStatus: { loc("已清除登录态", "Signed out") },
            successTemplate: { loc("✓ 已同步 GrokBot 额度（{summary}），后续将自动后台刷新", "✓ GrokBot quota synced ({summary}). It will keep updating in the background.") },
            headlessTimeout: 18,
            headlessTimeoutLog: false,
            headlessCloseDelay: 0.4,
            foregroundCloseDelay: 1.5,
            defaultURL: "https://grok.com/dashboard",
            remembersUsageURL: true,
            scanHostRule: .domains(["grok.com"]),
            didFinishDelays: [2.5],
            clearDomains: ["grok.com", "x.ai", "x.com", "twitter.com"],
            clearEmptyBehavior: .ignore,
            defaultDataFileName: "grokbot.json",
            defaultStateFileName: "grokbot_web_state.json",
            region: nil,
            redirectDelay: nil,
            signedOutCloseDelay: nil,
            otherHostTemplate: nil,
            unauthStatus: nil,
            subURL: nil,
            subAPIURL: nil,
            museStatuses: nil
        )
    case .geminiapp:
        return WebLoginSpec(
            provider: .geminiapp,
            launchFlag: "--geminiapp",
            messageHandler: "agentWidgetGA",
            windowSize: WebLoginSize(width: 960, height: 740),
            headlessSize: WebLoginSize(width: 1000, height: 760),
            menuTitle: { loc("Gemini App 登录", "Gemini App Sign-in") },
            windowTitle: { loc("登录 Gemini App（gemini.google.com）", "Sign In to Gemini App (gemini.google.com)") },
            popupTitle: { loc("Google 登录", "Google Sign-in") },
            statusLabelWidth: 660,
            initialStatus: { loc("用你平时用 Gemini 的 Google 账号登录，看到「Usage limits」页面就会自动同步。", "Sign in with the Google account you use for Gemini. It syncs automatically once the Usage limits page shows.") },
            syncButton: WebLoginButtonSpec(title: { loc("同步额度", "Sync Quota") }, rightOffset: 178, width: 82),
            clearButton: WebLoginButtonSpec(title: { loc("清除登录", "Sign Out") }, rightOffset: 90, width: 78),
            syncingStatus: { loc("正在读取 Gemini App 额度…", "Reading Gemini App quota…") },
            clearedStatus: { loc("已清除登录态", "Signed out") },
            successTemplate: { loc("✓ 已同步 Gemini App 额度（{summary}），之后会在后台自动刷新", "✓ Gemini App quota synced ({summary}). It will keep updating in the background.") },
            headlessTimeout: 22,
            headlessTimeoutLog: false,
            headlessCloseDelay: 0.4,
            foregroundCloseDelay: 1.8,
            defaultURL: "https://gemini.google.com/usage?hl=en",
            remembersUsageURL: false,
            scanHostRule: .domains(["gemini.google.com"]),
            didFinishDelays: [2.5, 5.0, 8.0, 12.0],
            clearDomains: ["google"],
            clearEmptyBehavior: .callRemoveData,
            defaultDataFileName: "geminiapp.json",
            defaultStateFileName: "geminiapp_web_state.json",
            region: nil,
            redirectDelay: 1.5,
            signedOutCloseDelay: 0.3,
            otherHostTemplate: nil,
            unauthStatus: nil,
            subURL: nil,
            subAPIURL: nil,
            museStatuses: nil
        )
    case .cursor:
        return WebLoginSpec(
            provider: .cursor,
            launchFlag: "--cursor",
            messageHandler: "agentWidgetCursor",
            windowSize: WebLoginSize(width: 940, height: 720),
            headlessSize: WebLoginSize(width: 960, height: 700),
            menuTitle: { loc("Cursor 登录", "Cursor Sign-in") },
            windowTitle: { loc("登录 Cursor · 自动同步月度额度与 On-Demand", "Sign In to Cursor · syncs monthly plan and On-Demand") },
            popupTitle: { loc("Cursor 授权登录", "Cursor Sign-in") },
            statusLabelWidth: 640,
            initialStatus: { loc("在下方登录 cursor.com 后将自动读取套餐月额与 On-Demand 用量", "Sign in to cursor.com below to read your monthly plan and On-Demand usage.") },
            syncButton: WebLoginButtonSpec(title: { loc("同步额度", "Sync Quota") }, rightOffset: 178, width: 82),
            clearButton: WebLoginButtonSpec(title: { loc("清除登录", "Sign Out") }, rightOffset: 90, width: 78),
            syncingStatus: { loc("正在读取 Cursor 额度…", "Reading Cursor quota…") },
            clearedStatus: { loc("已清除 Cursor 登录态，请重新登录", "Signed out of Cursor. Please sign in again.") },
            successTemplate: { loc("✓ 已同步 Cursor 额度（{summary}），后续将自动后台刷新", "✓ Cursor quota synced ({summary}). It will keep updating in the background.") },
            headlessTimeout: 18,
            headlessTimeoutLog: false,
            headlessCloseDelay: 0.4,
            foregroundCloseDelay: 1.5,
            defaultURL: "https://cursor.com/dashboard?tab=billing",
            remembersUsageURL: false,
            scanHostRule: .exact(["cursor.com", "www.cursor.com"]),
            didFinishDelays: [1.5],
            clearDomains: ["cursor.com", "cursor.sh", "workos"],
            clearEmptyBehavior: .updateAndReloadDirectly,
            defaultDataFileName: "cursor.json",
            defaultStateFileName: "cursor_web_state.json",
            region: nil,
            redirectDelay: nil,
            signedOutCloseDelay: nil,
            otherHostTemplate: { loc("正在完成登录（{host}）…", "Finishing sign-in ({host})…") },
            unauthStatus: { loc("请在下方登录 Cursor 账号（支持邮箱 / GitHub / Google）", "Sign in to Cursor below (email, GitHub or Google)") },
            subURL: nil,
            subAPIURL: nil,
            museStatuses: nil
        )
    case .windsurf:
        return WebLoginSpec(
            provider: .windsurf,
            launchFlag: "--windsurf",
            messageHandler: "agentWidgetWS",
            windowSize: WebLoginSize(width: 940, height: 720),
            headlessSize: WebLoginSize(width: 960, height: 700),
            menuTitle: { loc("Windsurf 登录", "Windsurf Sign-in") },
            windowTitle: { loc("登录 Windsurf · 自动同步日/周额度", "Sign In to Windsurf · syncs daily/weekly limits") },
            popupTitle: { loc("Windsurf 授权登录", "Windsurf Sign-in") },
            statusLabelWidth: 640,
            initialStatus: { loc("在下方登录 windsurf.com 并进入 Usage 页面后，自动同步日/周额度", "Sign in to windsurf.com below and open the Usage page to sync your daily/weekly limits.") },
            syncButton: WebLoginButtonSpec(title: { loc("同步额度", "Sync Quota") }, rightOffset: 178, width: 82),
            clearButton: WebLoginButtonSpec(title: { loc("清除登录", "Sign Out") }, rightOffset: 90, width: 78),
            syncingStatus: { loc("正在扫描当前页面的 Windsurf 额度…", "Reading Windsurf quota from this page…") },
            clearedStatus: { loc("已清除登录态", "Signed out") },
            successTemplate: { loc("✓ 已同步 Windsurf 额度（{summary}），后续将自动后台刷新", "✓ Windsurf quota synced ({summary}). It will keep updating in the background.") },
            headlessTimeout: 18,
            headlessTimeoutLog: false,
            headlessCloseDelay: 0.4,
            foregroundCloseDelay: 1.5,
            defaultURL: "https://windsurf.com/subscription/usage",
            remembersUsageURL: true,
            scanHostRule: .domains(["windsurf.com", "codeium.com"]),
            didFinishDelays: [2.2],
            clearDomains: ["windsurf.com", "codeium.com"],
            clearEmptyBehavior: .ignore,
            defaultDataFileName: "windsurf.json",
            defaultStateFileName: "windsurf_web_state.json",
            region: nil,
            redirectDelay: nil,
            signedOutCloseDelay: nil,
            otherHostTemplate: nil,
            unauthStatus: nil,
            subURL: nil,
            subAPIURL: nil,
            museStatuses: nil
        )
    case .trae:
        return WebLoginSpec(
            provider: .trae,
            launchFlag: "--trae",
            messageHandler: "agentWidgetTrae",
            windowSize: WebLoginSize(width: 960, height: 720),
            headlessSize: WebLoginSize(width: 960, height: 700),
            menuTitle: { loc("Trae 登录", "Trae Sign-in") },
            windowTitle: { loc("登录 Trae（字节跳动 · 自动同步月度额度）", "Sign In to Trae (ByteDance · syncs monthly quota)") },
            popupTitle: { loc("Trae 授权登录", "Trae Sign-in") },
            statusLabelWidth: 540,
            initialStatus: { loc("登录 Trae 并打开 Usage 页面后自动同步（右上角可切换国际版 / 国内版）", "Sign in to Trae and open the Usage page to sync (switch between global and China at the top right).") },
            syncButton: WebLoginButtonSpec(title: { loc("同步额度", "Sync Quota") }, rightOffset: 178, width: 82),
            clearButton: WebLoginButtonSpec(title: { loc("清除登录", "Sign Out") }, rightOffset: 90, width: 78),
            syncingStatus: { loc("正在扫描当前页面的 Trae 额度…", "Reading Trae quota from this page…") },
            clearedStatus: { loc("已清除登录态", "Signed out") },
            successTemplate: { loc("✓ 已同步 Trae 额度（{summary}），后续将自动后台刷新", "✓ Trae quota synced ({summary}). It will keep updating in the background.") },
            headlessTimeout: 18,
            headlessTimeoutLog: false,
            headlessCloseDelay: 0.4,
            foregroundCloseDelay: 1.5,
            defaultURL: "https://www.trae.ai/account-setting#usage",
            remembersUsageURL: true,
            scanHostRule: .domains(["trae.ai", "trae.cn"]),
            didFinishDelays: [2.2],
            clearDomains: ["trae.ai", "trae.cn", "bytedance", "byteoversea"],
            clearEmptyBehavior: .ignore,
            defaultDataFileName: "trae.json",
            defaultStateFileName: "trae_web_state.json",
            region: WebLoginRegionSpec(
                primaryURL: "https://www.trae.ai/account-setting#usage",
                secondaryURL: "https://www.trae.cn/account-setting#usage",
                detectSecondarySubstring: "trae.cn",
                buttonRightOffset: 286,
                buttonWidth: 102,
                switchToPrimaryTitle: { loc("切国际版(.ai)", "Switch to Global (.ai)") },
                switchToSecondaryTitle: { loc("切国内版(.cn)", "Switch to China (.cn)") },
                switchedToPrimaryStatus: { loc("已切换到 Trae 国际版（trae.ai）…", "Switched to Trae Global (trae.ai)…") },
                switchedToSecondaryStatus: { loc("已切换到 Trae 国内版（trae.cn）…", "Switched to Trae China (trae.cn)…") },
                reloadUsesCurrentRegion: true
            ),
            redirectDelay: nil,
            signedOutCloseDelay: nil,
            otherHostTemplate: nil,
            unauthStatus: nil,
            subURL: nil,
            subAPIURL: nil,
            museStatuses: nil
        )
    case .muse:
        return WebLoginSpec(
            provider: .muse,
            launchFlag: "",
            messageHandler: "agentWidgetMuse",
            windowSize: WebLoginSize(width: 520, height: 700),
            headlessSize: WebLoginSize(width: 800, height: 600),
            menuTitle: { loc("Muse 登录", "Muse Sign-in") },
            windowTitle: { loc("登录 Muse · 自动同步额度", "Sign In to Muse · syncs your quota") },
            popupTitle: { loc("Muse 授权登录", "Muse Sign-in") },
            statusLabelWidth: 320,
            initialStatus: { loc("请在下方输入手机号或邮箱登录 Muse（登录后自动同步）", "Sign in to Muse below with your phone number or email (syncs automatically after)") },
            syncButton: WebLoginButtonSpec(title: { loc("同步额度", "Sync Quota") }, rightOffset: 172, width: 80),
            clearButton: WebLoginButtonSpec(title: { loc("清除登录", "Sign Out") }, rightOffset: 86, width: 74),
            syncingStatus: { loc("正在检测登录态并读取额度…", "Checking sign-in and reading quota…") },
            clearedStatus: { loc("已清除登录态，请重新登录", "Signed out. Please sign in again.") },
            successTemplate: { loc("✓ 已同步 Muse 额度（{summary}），后续将自动后台刷新", "✓ Muse quota synced ({summary}). It will keep updating in the background.") },
            headlessTimeout: 20,
            headlessTimeoutLog: true,
            headlessCloseDelay: 0.5,
            foregroundCloseDelay: 1.5,
            defaultURL: "https://muse.ai/?aymh_complete=1",
            remembersUsageURL: false,
            scanHostRule: .exact(["muse.ai"]),
            didFinishDelays: [0.0, 2.0],
            clearDomains: ["muse.ai", "meta.ai", "meta.com", "facebook.com"],
            clearEmptyBehavior: .updateAndReloadDirectly,
            defaultDataFileName: "muse.json",
            defaultStateFileName: "muse_web_state.json",
            region: nil,
            redirectDelay: nil,
            signedOutCloseDelay: nil,
            otherHostTemplate: nil,
            unauthStatus: nil,
            subURL: "https://muse.ai/subscriptions",
            subAPIURL: "https://hatch-api.meta.ai/hatch/subscription",
            museStatuses: WebLoginMuseStatuses(
                fetchingAPI: { loc("登录成功，正在拉取 Muse 实时额度…", "Signed in. Getting your Muse quota…") },
                openingSubPage: { loc("正在打开订阅页读取额度…", "Opening the subscription page to read your quota…") },
                onSubPage: { loc("已进入订阅页，正在读取额度…", "On the subscription page. Reading your quota…") },
                otherHostTemplate: { loc("正在登录（{host}）…", "Signing in ({host})…") },
                authedReadingSub: { loc("登录成功，正在读取订阅额度…", "Signed in. Reading your subscription quota…") },
                loadFailedTemplate: { loc("页面加载失败（{error}）", "Page failed to load ({error})") }
            )
        )
    }
}

/// 按 HelperEntry 原有判断先后确定登录哪一家（多个参数同时出现时按此顺序优先，不按 args 出现顺序）。
func webLoginProvider(forArgs args: [String]) -> WebLoginProvider {
    let order: [WebLoginProvider] = [.workbuddy, .grokbot, .geminiapp, .cursor, .windsurf, .trae]
    for p in order {
        let flag = webLoginSpec(for: p).launchFlag
        if !flag.isEmpty && args.contains(flag) { return p }
    }
    return .muse
}

/// 每次读写或删除数据/状态文件时动态解析路径，避免 --account 附加账号写坏或删错主账号文件。
func webLoginFiles(for provider: WebLoginProvider, dataDir: URL, accDataDir: URL, accountId: String?) -> (data: URL, state: URL) {
    if let aid = accountId, !aid.isEmpty {
        return (
            accDataDir.appendingPathComponent("\(aid).json"),
            accDataDir.appendingPathComponent("\(aid)_web_state.json")
        )
    }
    let spec = webLoginSpec(for: provider)
    return (
        dataDir.appendingPathComponent(spec.defaultDataFileName),
        dataDir.appendingPathComponent(spec.defaultStateFileName)
    )
}

/// 上次记住的网址会在后台自动打开，所以不是这一家的就不用，当成没记过
private func webLoginTrusted(_ savedURL: String?, spec: WebLoginSpec) -> String? {
    guard let savedURL, let url = URL(string: savedURL), url.scheme?.lowercased() == "https", url.user == nil,
          let host = url.host, webLoginMatchesScanHost(host, rule: spec.scanHostRule) else { return nil }
    return savedURL
}

/// 登录时会经过别的网站，它们也能给小组件发消息，只收这一家自己页面发来的
func webLoginAcceptsMessage(scheme: String, host: String, isMainFrame: Bool, spec: WebLoginSpec) -> Bool {
    isMainFrame && scheme.lowercased() == "https" && webLoginMatchesScanHost(host, rule: spec.scanHostRule)
}

func webLoginResolveStartURL(spec: WebLoginSpec, savedUsageURL: String?) -> (url: String, isSecondaryRegion: Bool) {
    let savedUsageURL = webLoginTrusted(savedUsageURL, spec: spec)
    var isSecondary = false
    if let r = spec.region, !r.detectSecondarySubstring.isEmpty,
       let saved = savedUsageURL, saved.contains(r.detectSecondarySubstring) {
        isSecondary = true
    }
    let fallback: String
    if let r = spec.region {
        fallback = isSecondary ? r.secondaryURL : r.primaryURL
    } else {
        fallback = spec.defaultURL
    }
    if spec.remembersUsageURL, let saved = savedUsageURL {
        return (saved, isSecondary)
    }
    return (fallback, isSecondary)
}

func webLoginReloadURLAfterClear(spec: WebLoginSpec, isSecondaryRegion: Bool) -> String {
    if let r = spec.region, r.reloadUsesCurrentRegion {
        return isSecondaryRegion ? r.secondaryURL : r.primaryURL
    }
    return spec.defaultURL
}

func webLoginMatchesScanHost(_ host: String, rule: WebLoginScanHostRule) -> Bool {
    let h = host.lowercased()
    switch rule {
    case .domains(let list):
        return list.contains { h == $0 || h.hasSuffix("." + $0) }
    case .exact(let list):
        return list.contains(h)
    }
}

func webLoginFilterClearDomains(_ displayNames: [String], keywords: [String]) -> [String] {
    displayNames.filter { name in
        let n = name.lowercased()
        return keywords.contains { n.contains($0) }
    }
}

enum WebLoginClearAction: Equatable {
    case removeDataAndReload(URLString: String)
    case reloadWithoutRemoveData(URLString: String)
    case doNothing
}

func webLoginClearAction(spec: WebLoginSpec, matchedCount: Int, isSecondaryRegion: Bool) -> WebLoginClearAction {
    let reloadURL = webLoginReloadURLAfterClear(spec: spec, isSecondaryRegion: isSecondaryRegion)
    if matchedCount > 0 {
        return .removeDataAndReload(URLString: reloadURL)
    }
    switch spec.clearEmptyBehavior {
    case .ignore:
        return .doNothing
    case .callRemoveData:
        return .removeDataAndReload(URLString: reloadURL)
    case .updateAndReloadDirectly:
        return .reloadWithoutRemoveData(URLString: reloadURL)
    }
}

func webLoginFormatTemplate(_ template: String, key: String, value: String) -> String {
    template.replacingOccurrences(of: "{\(key)}", with: value)
}
