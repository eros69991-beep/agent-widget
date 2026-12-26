// Sources/WebLoginConfig.swift 的差异表基线与纯逻辑测试，由 tests/test_web_login_config.py 编译运行。
import Foundation

private func serializeSpec(_ s: WebLoginSpec) -> [String: Any] {
    var d: [String: Any] = [
        "launch_flag": s.launchFlag,
        "message_handler": s.messageHandler,
        "window_size": [s.windowSize.width, s.windowSize.height],
        "headless_size": [s.headlessSize.width, s.headlessSize.height],
        "menu_title": s.menuTitle(),
        "window_title": s.windowTitle(),
        "popup_title": s.popupTitle(),
        "status_label_width": s.statusLabelWidth,
        "initial_status": s.initialStatus(),
        "sync_button": [
            "title": s.syncButton.title(),
            "right_offset": s.syncButton.rightOffset,
            "width": s.syncButton.width,
        ],
        "clear_button": [
            "title": s.clearButton.title(),
            "right_offset": s.clearButton.rightOffset,
            "width": s.clearButton.width,
        ],
        "syncing_status": s.syncingStatus(),
        "cleared_status": s.clearedStatus(),
        "success_template": s.successTemplate(),
        "headless_timeout": s.headlessTimeout,
        "headless_timeout_log": s.headlessTimeoutLog,
        "headless_close_delay": s.headlessCloseDelay,
        "foreground_close_delay": s.foregroundCloseDelay,
        "default_url": s.defaultURL,
        "remembers_usage_url": s.remembersUsageURL,
        "scan_host_rule": [
            "kind": s.scanHostRule.kindName,
            "hosts": s.scanHostRule.hosts,
        ],
        "did_finish_delays": s.didFinishDelays,
        "clear_domains": s.clearDomains,
        "clear_empty_behavior": s.clearEmptyBehavior.rawValue,
        "default_data_file": s.defaultDataFileName,
        "default_state_file": s.defaultStateFileName,
    ]
    if let r = s.region {
        d["region"] = [
            "primary_url": r.primaryURL,
            "secondary_url": r.secondaryURL,
            "detect_secondary_substring": r.detectSecondarySubstring,
            "button_right_offset": r.buttonRightOffset,
            "button_width": r.buttonWidth,
            "switch_to_primary_title": r.switchToPrimaryTitle(),
            "switch_to_secondary_title": r.switchToSecondaryTitle(),
            "switched_to_primary_status": r.switchedToPrimaryStatus?() ?? "",
            "switched_to_secondary_status": r.switchedToSecondaryStatus?() ?? "",
            "reload_uses_current_region": r.reloadUsesCurrentRegion,
        ]
    }
    if let v = s.redirectDelay { d["redirect_delay"] = v }
    if let v = s.signedOutCloseDelay { d["signed_out_close_delay"] = v }
    if let f = s.otherHostTemplate { d["other_host_template"] = f() }
    if let f = s.unauthStatus { d["unauth_status"] = f() }
    if let v = s.subURL { d["sub_url"] = v }
    if let v = s.subAPIURL { d["sub_api_url"] = v }
    if let m = s.museStatuses {
        d["muse_statuses"] = [
            "fetching_api": m.fetchingAPI(),
            "opening_sub_page": m.openingSubPage(),
            "on_sub_page": m.onSubPage(),
            "other_host_template": m.otherHostTemplate(),
            "authed_reading_sub": m.authedReadingSub(),
            "load_failed_template": m.loadFailedTemplate(),
        ]
    }
    return d
}

private func buildAllSpecs(isChinese: Bool) -> [String: Any] {
    AppLang.isChinese = isChinese
    var out: [String: Any] = [:]
    for p in WebLoginProvider.allCases {
        out[p.rawValue] = serializeSpec(webLoginSpec(for: p))
    }
    return out
}

private var failures = 0

private func check(_ cond: Bool, _ msg: String) {
    if !cond {
        failures += 1
        print("失败：\(msg)")
    }
}

private func verifyEqualJSON(_ actual: Any, _ expected: Any, path: String = "root") {
    if let aDict = actual as? [String: Any], let eDict = expected as? [String: Any] {
        let aKeys = Set(aDict.keys), eKeys = Set(eDict.keys)
        check(aKeys == eKeys, "\(path) 键不一致: 缺 \(eKeys.subtracting(aKeys)), 多 \(aKeys.subtracting(eKeys))")
        for k in eKeys.sorted() where aDict[k] != nil {
            verifyEqualJSON(aDict[k]!, eDict[k]!, path: "\(path).\(k)")
        }
        return
    }
    if let aArr = actual as? [Any], let eArr = expected as? [Any] {
        check(aArr.count == eArr.count, "\(path) 长度不一致: 实际 \(aArr.count) vs 期望 \(eArr.count)")
        for i in 0..<min(aArr.count, eArr.count) {
            verifyEqualJSON(aArr[i], eArr[i], path: "\(path)[\(i)]")
        }
        return
    }
    // Bool 必须在 NSNumber 之前判断，否则会被桥接成 0/1
    if let aBool = actual as? Bool, let eBool = expected as? Bool,
       CFGetTypeID(actual as CFTypeRef) == CFBooleanGetTypeID(),
       CFGetTypeID(expected as CFTypeRef) == CFBooleanGetTypeID() {
        check(aBool == eBool, "\(path) 布尔不一致: 实际 \(aBool) vs 期望 \(eBool)")
        return
    }
    if let aNum = actual as? NSNumber, let eNum = expected as? NSNumber,
       CFGetTypeID(actual as CFTypeRef) != CFBooleanGetTypeID(),
       CFGetTypeID(expected as CFTypeRef) != CFBooleanGetTypeID() {
        check(abs(aNum.doubleValue - eNum.doubleValue) < 1e-9, "\(path) 数值不一致: 实际 \(aNum) vs 期望 \(eNum)")
        return
    }
    if let aStr = actual as? String, let eStr = expected as? String {
        check(aStr == eStr, "\(path) 文字不一致:\n  期望: \(eStr)\n  实际: \(aStr)")
        return
    }
    check(false, "\(path) 类型不一致: 实际 \(type(of: actual))(\(actual)) vs 期望 \(type(of: expected))(\(expected))")
}

private func testDynamicAccountFiles() {
    let base = URL(fileURLWithPath: "/fake-home/.agent-widget")
    let accDir = base.appendingPathComponent("acc_data")

    // 1. 主账号路径（accountId 为 nil 或空字符串）
    for p in WebLoginProvider.allCases {
        let spec = webLoginSpec(for: p)
        let main1 = webLoginFiles(for: p, dataDir: base, accDataDir: accDir, accountId: nil)
        let main2 = webLoginFiles(for: p, dataDir: base, accDataDir: accDir, accountId: "")
        check(main1.data.path == base.appendingPathComponent(spec.defaultDataFileName).path, "\(p) 主数据路径错误")
        check(main1.state.path == base.appendingPathComponent(spec.defaultStateFileName).path, "\(p) 主状态路径错误")
        check(main2 == main1, "\(p) 空 accountId 应返回主路径")

        // 2. 切到 --account 附加账号后，现取路径必须落到 acc_data，绝不碰主账号文件
        let extra = webLoginFiles(for: p, dataDir: base, accDataDir: accDir, accountId: "fake_acc_2")
        check(extra.data.path == accDir.appendingPathComponent("fake_acc_2.json").path, "\(p) 附加账号数据路径错误")
        check(extra.state.path == accDir.appendingPathComponent("fake_acc_2_web_state.json").path, "\(p) 附加账号状态路径错误")
        check(extra.data != main1.data && extra.state != main1.state, "\(p) 附加账号不能指向主账号文件")
    }
}

private func testLaunchArgPrecedence() {
    check(webLoginProvider(forArgs: ["MuseLogin"]) == .muse, "无参数应默认 muse")
    check(webLoginProvider(forArgs: ["MuseLogin", "--workbuddy"]) == .workbuddy, "--workbuddy 路由失败")
    check(webLoginProvider(forArgs: ["MuseLogin", "--grokbot"]) == .grokbot, "--grokbot 路由失败")
    check(webLoginProvider(forArgs: ["MuseLogin", "--geminiapp"]) == .geminiapp, "--geminiapp 路由失败")
    check(webLoginProvider(forArgs: ["MuseLogin", "--cursor"]) == .cursor, "--cursor 路由失败")
    check(webLoginProvider(forArgs: ["MuseLogin", "--windsurf"]) == .windsurf, "--windsurf 路由失败")
    check(webLoginProvider(forArgs: ["MuseLogin", "--trae"]) == .trae, "--trae 路由失败")

    // 同时传多个参数时，必须按 HelperEntry 原有判断先后优先，而非参数顺序
    check(webLoginProvider(forArgs: ["--trae", "--workbuddy"]) == .workbuddy, "workbuddy 应优先于 trae")
    check(webLoginProvider(forArgs: ["--geminiapp", "--grokbot"]) == .grokbot, "grokbot 应优先于 geminiapp")
    check(webLoginProvider(forArgs: ["--cursor", "--geminiapp"]) == .geminiapp, "geminiapp 应优先于 cursor")
    check(webLoginProvider(forArgs: ["--windsurf", "--cursor"]) == .cursor, "cursor 应优先于 windsurf")
    check(webLoginProvider(forArgs: ["--trae", "--windsurf"]) == .windsurf, "windsurf 应优先于 trae")
}

private func testStartURLAndRegions() {
    // WorkBuddy: 记住 usage_url，但不把 isSecondaryRegion 改成 true
    let wb = webLoginSpec(for: .workbuddy)
    let wbSaved = webLoginResolveStartURL(spec: wb, savedUsageURL: "https://www.codebuddy.ai/usage")
    check(wbSaved.url == "https://www.codebuddy.ai/usage" && wbSaved.isSecondaryRegion == false, "WorkBuddy 记住网址逻辑错误")
    let wbEmpty = webLoginResolveStartURL(spec: wb, savedUsageURL: nil)
    check(wbEmpty.url == "https://www.codebuddy.cn/" && wbEmpty.isSecondaryRegion == false, "WorkBuddy 默认网址错误")

    // Trae: 记住 usage_url 且含 trae.cn 时初始化 isSecondaryRegion = true
    let tr = webLoginSpec(for: .trae)
    let trCN = webLoginResolveStartURL(spec: tr, savedUsageURL: "https://www.trae.cn/account-setting#usage")
    check(trCN.url == "https://www.trae.cn/account-setting#usage" && trCN.isSecondaryRegion == true, "Trae 国内版初始化错误")
    let trIntl = webLoginResolveStartURL(spec: tr, savedUsageURL: nil)
    check(trIntl.url == "https://www.trae.ai/account-setting#usage" && trIntl.isSecondaryRegion == false, "Trae 默认国际版错误")

    // Gemini App / Cursor / Muse: 不记 usage_url
    for p in [WebLoginProvider.geminiapp, .cursor, .muse] {
        let s = webLoginSpec(for: p)
        let r = webLoginResolveStartURL(spec: s, savedUsageURL: "https://evil.example.com/other")
        check(r.url == s.defaultURL, "\(p) 不应采用 savedUsageURL")
    }
}

/// 每一家：自己的网址要认，长得像的不能认。
private let ownSites: [(WebLoginProvider, yes: [String], no: [String])] = [
    (.workbuddy, ["www.codebuddy.cn", "codebuddy.cn", "www.codebuddy.ai", "WWW.CodeBuddy.CN"],
     ["codebuddy.cn.evil.com", "evil-codebuddy.cn", "anything.example.com", "codebuddy.com", ""]),
    (.grokbot, ["grok.com", "www.grok.com"], ["grok.com.evil.com", "notgrok.com", "grok.com.", "evil.com", ""]),
    (.geminiapp, ["gemini.google.com"], ["gemini.google.com.evil.com", "accounts.google.com", "google.com", "xgemini.google.com"]),
    (.cursor, ["cursor.com", "www.cursor.com"], ["cursor.com.evil.com", "cursor.sh"]),
    (.windsurf, ["windsurf.com", "www.windsurf.com", "codeium.com"], ["windsurf.com.evil.com", "mywindsurf.com"]),
    (.trae, ["www.trae.ai", "www.trae.cn"], ["trae.ai.evil.com", "trae.cn.evil.com", "xtrae.ai"]),
    (.muse, ["muse.ai"], ["muse.ai.evil.com", "evilmuse.ai"]),
]

private func testOnlyOwnSites() {
    check(Set(ownSites.map { $0.0 }) == Set(WebLoginProvider.allCases), "有一家没写进 ownSites")
    for (p, yes, no) in ownSites {
        let s = webLoginSpec(for: p)
        for host in yes {
            check(webLoginAcceptsMessage(scheme: "https", host: host, isMainFrame: true, spec: s), "\(p) 应该收 \(host) 的消息")
            check(!webLoginAcceptsMessage(scheme: "http", host: host, isMainFrame: true, spec: s), "\(p) 不能收 http 页面的消息")
            check(!webLoginAcceptsMessage(scheme: "https", host: host, isMainFrame: false, spec: s), "\(p) 不能收内嵌页面的消息")
        }
        for host in no {
            check(!webLoginAcceptsMessage(scheme: "https", host: host, isMainFrame: true, spec: s), "\(p) 不能收 \(host) 的消息")
        }
        // 默认打开的网址自己得能通过
        check(webLoginMatchesScanHost(URL(string: s.defaultURL)?.host ?? "", rule: s.scanHostRule), "\(p) 不认自己的默认网址")
        if let r = s.region {
            check(webLoginMatchesScanHost(URL(string: r.secondaryURL)?.host ?? "", rule: s.scanHostRule), "\(p) 不认另一个地区的网址")
        }
        // 以前记住的坏网址，打开时要换回默认的
        for saved in ["https://\(no[0])/usage", "http://\(yes[0])/usage", "https://\(yes[0])@evil.com/", "https://evil.com/?\(yes[0])",
                      "javascript:alert(1)", "file:///etc/passwd", "//\(yes[0])/usage", "", "不是网址"] {
            let r = webLoginResolveStartURL(spec: s, savedUsageURL: saved)
            check(r.url == (s.region?.primaryURL ?? s.defaultURL) && !r.isSecondaryRegion, "\(p) 不能打开记住的 \(saved)，实际 \(r.url)")
        }
        if s.remembersUsageURL {
            let good = "https://\(yes[0])/some/usage?tab=1#x"
            check(webLoginResolveStartURL(spec: s, savedUsageURL: good).url == good, "\(p) 应该照旧打开记住的 \(good)")
        }
    }
}

private func testHostRulesAndClearActions() {
    // 扫描域名规则
    check(webLoginMatchesScanHost("sub.grok.com", rule: webLoginSpec(for: .grokbot).scanHostRule), "GrokBot 应匹配 grok.com 的子域名")
    check(!webLoginMatchesScanHost("example.com", rule: webLoginSpec(for: .grokbot).scanHostRule), "GrokBot 不应匹配无关域名")
    check(webLoginMatchesScanHost("www.cursor.com", rule: webLoginSpec(for: .cursor).scanHostRule), "Cursor 应精确匹配 www.cursor.com")
    check(!webLoginMatchesScanHost("auth.cursor.com", rule: webLoginSpec(for: .cursor).scanHostRule), "Cursor 不应匹配子域名 auth.cursor.com")
    check(webLoginMatchesScanHost("muse.ai", rule: webLoginSpec(for: .muse).scanHostRule), "Muse 应精确匹配 muse.ai")
    check(!webLoginMatchesScanHost("app.muse.ai", rule: webLoginSpec(for: .muse).scanHostRule), "Muse 不应匹配子域名")

    testOnlyOwnSites()

    // 清除登录域名筛选
    let sampleRecords = ["CodeBuddy.cn", "accounts.google.com", "cursor.sh", "WorkOS.com", "codeium.com", "byteoversea.com", "facebook.com", "unrelated.org"]
    check(webLoginFilterClearDomains(sampleRecords, keywords: webLoginSpec(for: .workbuddy).clearDomains) == ["CodeBuddy.cn"], "WorkBuddy 清域名错误")
    check(webLoginFilterClearDomains(sampleRecords, keywords: webLoginSpec(for: .geminiapp).clearDomains) == ["accounts.google.com"], "Gemini 清域名错误")
    check(webLoginFilterClearDomains(sampleRecords, keywords: webLoginSpec(for: .cursor).clearDomains) == ["cursor.sh", "WorkOS.com"], "Cursor 清域名错误")
    check(webLoginFilterClearDomains(sampleRecords, keywords: webLoginSpec(for: .windsurf).clearDomains) == ["codeium.com"], "Windsurf 清域名错误")
    check(webLoginFilterClearDomains(sampleRecords, keywords: webLoginSpec(for: .trae).clearDomains) == ["byteoversea.com"], "Trae 清域名错误")
    check(webLoginFilterClearDomains(sampleRecords, keywords: webLoginSpec(for: .muse).clearDomains) == ["facebook.com"], "Muse 清域名错误")

    // 4 种清除后的做法：
    // (1) 未找到目标网站时什么都不做（WB/GB/WS/Trae）
    for p in [WebLoginProvider.workbuddy, .grokbot, .windsurf, .trae] {
        check(webLoginClearAction(spec: webLoginSpec(for: p), matchedCount: 0, isSecondaryRegion: false) == .doNothing, "\(p) 未找到网站时应什么都不做")
    }
    // (2) 未找到目标网站时仍走 removeData 再重载（Gemini App）
    check(
        webLoginClearAction(spec: webLoginSpec(for: .geminiapp), matchedCount: 0, isSecondaryRegion: false)
            == .removeDataAndReload(URLString: "https://gemini.google.com/usage?hl=en"),
        "Gemini App 空列表应仍走 removeData 回调并重载"
    )
    // (3) 未找到目标网站时直接改状态并重载（Cursor / Muse）
    check(
        webLoginClearAction(spec: webLoginSpec(for: .cursor), matchedCount: 0, isSecondaryRegion: false)
            == .reloadWithoutRemoveData(URLString: "https://cursor.com/dashboard?tab=billing"),
        "Cursor 空列表应直接更新并重载"
    )
    check(
        webLoginClearAction(spec: webLoginSpec(for: .muse), matchedCount: 0, isSecondaryRegion: false)
            == .reloadWithoutRemoveData(URLString: "https://muse.ai/?aymh_complete=1"),
        "Muse 空列表应直接更新并重载"
    )
    // (4) 清除后重载网址是否跟当前地区走：Trae 跟 isCN 走，WorkBuddy 固定回国内版
    check(
        webLoginClearAction(spec: webLoginSpec(for: .trae), matchedCount: 1, isSecondaryRegion: true)
            == .removeDataAndReload(URLString: "https://www.trae.cn/account-setting#usage"),
        "Trae 国内版清除后应重载 trae.cn"
    )
    check(
        webLoginClearAction(spec: webLoginSpec(for: .workbuddy), matchedCount: 1, isSecondaryRegion: true)
            == .removeDataAndReload(URLString: "https://www.codebuddy.cn/"),
        "WorkBuddy 清除后应固定重载 codebuddy.cn"
    )
}

@main
enum WebLoginConfigTest {
    static func main() throws {
        guard CommandLine.arguments.count >= 2 else {
            print("用法: test <baseline.json>")
            exit(2)
        }
        let baselineData = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let expected = try JSONSerialization.jsonObject(with: baselineData)
        let actual: [String: Any] = [
            "zh": buildAllSpecs(isChinese: true),
            "en": buildAllSpecs(isChinese: false),
        ]
        verifyEqualJSON(actual, expected)
        testDynamicAccountFiles()
        testLaunchArgPrecedence()
        testStartURLAndRegions()
        testHostRulesAndClearActions()
        exit(failures == 0 ? 0 : 1)
    }
}
