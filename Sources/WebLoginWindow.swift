// 7 家网页登录共用的 WKWebView 窗口控制器；特殊流程通过 WebLoginHook 钩子接入，其余 4 家只用配置表。
import Cocoa
import WebKit

protocol WebLoginHook: AnyObject {
    func handleSyncClicked(in app: WebLoginApp) -> Bool
    func handleDidFinish(in app: WebLoginApp, webView: WKWebView) -> Bool
    func handleMessage(in app: WebLoginApp, type: String, payload: [String: Any]) -> Bool
    func beforeClearLogin(in app: WebLoginApp)
    func handleJSAlert(in app: WebLoginApp, message: String, completionHandler: @escaping () -> Void)
    func handleProvisionalNavigationFailure(in app: WebLoginApp, error: Error)
}

extension WebLoginHook {
    func handleSyncClicked(in app: WebLoginApp) -> Bool { false }
    func handleDidFinish(in app: WebLoginApp, webView: WKWebView) -> Bool { false }
    func handleMessage(in app: WebLoginApp, type: String, payload: [String: Any]) -> Bool { false }
    func beforeClearLogin(in app: WebLoginApp) {}
    func handleJSAlert(in app: WebLoginApp, message: String, completionHandler: @escaping () -> Void) { completionHandler() }
    func handleProvisionalNavigationFailure(in app: WebLoginApp, error: Error) {}
}

func makeWebLoginHook(for provider: WebLoginProvider) -> WebLoginHook? {
    switch provider {
    case .geminiapp: return GeminiAppLoginHook()
    case .cursor: return CursorLoginHook()
    case .muse: return MuseLoginHook()
    case .workbuddy, .grokbot, .windsurf, .trae: return nil
    }
}

final class WebLoginApp: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, NSWindowDelegate {
    let spec: WebLoginSpec
    let headless: Bool
    let hook: WebLoginHook?

    var window: NSWindow?
    var webView: WKWebView!
    var popupWindow: NSWindow?
    var popupWebView: WKWebView?
    var statusLabel: NSTextField?
    var switchBtn: NSButton?
    var captured = false
    var isSecondaryRegion = false

    init(provider: WebLoginProvider, headless: Bool) {
        self.spec = webLoginSpec(for: provider)
        self.headless = headless
        self.hook = makeWebLoginHook(for: provider)
    }

    /// 每次用时现取当前账号对应的数据与状态路径，避免 --account 附加账号写坏或删错主账号文件。
    func currentFiles() -> (data: URL, state: URL) {
        webLoginFiles(for: spec.provider, dataDir: dataDir, accDataDir: accDataDir, accountId: activeAccountId)
    }

    func setStatus(_ text: String) {
        statusLabel?.stringValue = text
    }

    func writeJSONAtomic(_ obj: [String: Any], to url: URL, ensureDir: Bool = true) -> Bool {
        let logName = (activeAccountId != nil || url.deletingLastPathComponent().lastPathComponent == "acc_data")
            ? "acc_data"
            : url.lastPathComponent
        guard JSONSerialization.isValidJSONObject(obj) else {
            logProblem("save", "\(logName) invalid_json", in: dataDir)
            return false
        }
        _ = saveJSON(obj, to: url, name: logName, options: [.sortedKeys], logIn: dataDir)
        return true
    }

    func writeMergedState(_ patch: [String: Any]) {
        let stateURL = currentFiles().state
        var cur = readJSONFile(stateURL)
        for (k, v) in patch { cur[k] = v }
        _ = writeJSONAtomic(cur, to: stateURL, ensureDir: true)
    }

    func saveParsedAndFinish(_ parsed: WebQuotaResult) {
        let files = currentFiles()
        _ = writeJSONAtomic(parsed.data, to: files.data, ensureDir: true)
        _ = writeJSONAtomic(parsed.state, to: files.state, ensureDir: false)
        finishCapture(summary: parsed.summary)
    }

    func finishCapture(summary: String) {
        captured = true
        rebuildInsights()
        if headless {
            DispatchQueue.main.asyncAfter(deadline: .now() + spec.headlessCloseDelay) { NSApp.terminate(nil) }
            return
        }
        setStatus(webLoginFormatTemplate(spec.successTemplate(), key: "summary", value: summary))
        DispatchQueue.main.asyncAfter(deadline: .now() + spec.foregroundCloseDelay) { NSApp.terminate(nil) }
    }

    private func makeWebView(frame: NSRect) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = activeWebDataStore()
        cfg.applicationNameForUserAgent = "Version/18.6 Safari/605.1.15"
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        let ucc = WKUserContentController()
        ucc.add(self, name: spec.messageHandler)
        cfg.userContentController = ucc
        let wv = WKWebView(frame: frame, configuration: cfg)
        if #available(macOS 13.3, *) { wv.isInspectable = true }
        wv.navigationDelegate = self
        wv.uiDelegate = self
        return wv
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let savedUrlStr = spec.remembersUsageURL ? (readJSONFile(currentFiles().state)["usage_url"] as? String) : nil
        let resolved = webLoginResolveStartURL(spec: spec, savedUsageURL: savedUrlStr)
        isSecondaryRegion = resolved.isSecondaryRegion
        let startURL = URL(string: resolved.url) ?? URL(string: spec.defaultURL)!

        if headless {
            NSApp.setActivationPolicy(.prohibited)
            webView = makeWebView(frame: NSRect(x: 0, y: 0, width: spec.headlessSize.width, height: spec.headlessSize.height))
            webView.load(URLRequest(url: startURL))
            let logTimeout = spec.headlessTimeoutLog
            DispatchQueue.main.asyncAfter(deadline: .now() + spec.headlessTimeout) {
                if logTimeout { debugLog("headless timeout") }
                NSApp.terminate(nil)
            }
            return
        }

        NSApp.setActivationPolicy(.regular)
        installStandardMenus(appTitle: spec.menuTitle())

        let winW = CGFloat(spec.windowSize.width)
        let winH = CGFloat(spec.windowSize.height)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: winW, height: winH),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false
        )
        win.title = spec.windowTitle()
        win.appearance = NSAppearance(named: .darkAqua)
        win.delegate = self
        win.center()

        let root = NSView(frame: NSRect(x: 0, y: 0, width: winW, height: winH))
        root.autoresizingMask = [.width, .height]

        let barH: CGFloat = 44
        let bar = NSView(frame: NSRect(x: 0, y: root.bounds.height - barH, width: root.bounds.width, height: barH))
        bar.autoresizingMask = [.width, .minYMargin]
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(white: 0.14, alpha: 1).cgColor

        let lbl = NSTextField(labelWithString: spec.initialStatus())
        lbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        lbl.textColor = .white
        lbl.lineBreakMode = .byTruncatingTail
        lbl.frame = NSRect(x: 12, y: 13, width: CGFloat(spec.statusLabelWidth), height: 18)
        lbl.autoresizingMask = [.width]
        bar.addSubview(lbl)
        self.statusLabel = lbl

        if let r = spec.region {
            let title = isSecondaryRegion ? r.switchToPrimaryTitle() : r.switchToSecondaryTitle()
            let btn = NSButton(title: title, target: self, action: #selector(switchRegionClicked))
            btn.bezelStyle = .rounded
            btn.controlSize = .small
            btn.frame = NSRect(x: root.bounds.width - CGFloat(r.buttonRightOffset), y: 10, width: CGFloat(r.buttonWidth), height: 24)
            btn.autoresizingMask = [.minXMargin]
            bar.addSubview(btn)
            self.switchBtn = btn
        }

        let syncBtn = NSButton(title: spec.syncButton.title(), target: self, action: #selector(syncClicked))
        syncBtn.bezelStyle = .rounded
        syncBtn.controlSize = .small
        syncBtn.frame = NSRect(x: root.bounds.width - CGFloat(spec.syncButton.rightOffset), y: 10, width: CGFloat(spec.syncButton.width), height: 24)
        syncBtn.autoresizingMask = [.minXMargin]
        bar.addSubview(syncBtn)

        let clearBtn = NSButton(title: spec.clearButton.title(), target: self, action: #selector(clearClicked))
        clearBtn.bezelStyle = .rounded
        clearBtn.controlSize = .small
        clearBtn.frame = NSRect(x: root.bounds.width - CGFloat(spec.clearButton.rightOffset), y: 10, width: CGFloat(spec.clearButton.width), height: 24)
        clearBtn.autoresizingMask = [.minXMargin]
        bar.addSubview(clearBtn)

        webView = makeWebView(frame: NSRect(x: 0, y: 0, width: root.bounds.width, height: root.bounds.height - barH))
        webView.autoresizingMask = [.width, .height]
        root.addSubview(webView)
        root.addSubview(bar)
        win.contentView = root
        self.window = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(webView)
        webView.load(URLRequest(url: startURL))
    }

    @objc private func switchRegionClicked() {
        guard let r = spec.region else { return }
        isSecondaryRegion.toggle()
        switchBtn?.title = isSecondaryRegion ? r.switchToPrimaryTitle() : r.switchToSecondaryTitle()
        if let st = isSecondaryRegion ? r.switchedToSecondaryStatus?() : r.switchedToPrimaryStatus?() {
            setStatus(st)
        }
        let targetStr = isSecondaryRegion ? r.secondaryURL : r.primaryURL
        if let u = URL(string: targetStr) {
            webView.load(URLRequest(url: u))
        }
    }

    @objc private func syncClicked() {
        if hook?.handleSyncClicked(in: self) == true { return }
        setStatus(spec.syncingStatus())
        if let js = standardScanJS() {
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    @objc private func clearClicked() {
        captured = false
        hook?.beforeClearLogin(in: self)
        let files = currentFiles()
        try? FileManager.default.removeItem(at: files.state)
        try? FileManager.default.removeItem(at: files.data)
        let store = activeWebDataStore()
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { [weak self] records in
            guard let self else { return }
            let matchedNames = Set(webLoginFilterClearDomains(records.map { $0.displayName }, keywords: self.spec.clearDomains))
            let targets = records.filter { matchedNames.contains($0.displayName) }
            let action = webLoginClearAction(spec: self.spec, matchedCount: targets.count, isSecondaryRegion: self.isSecondaryRegion)
            switch action {
            case .removeDataAndReload(let urlStr):
                store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: targets) { [weak self] in
                    guard let self else { return }
                    self.setStatus(self.spec.clearedStatus())
                    if let u = URL(string: urlStr) { self.webView.load(URLRequest(url: u)) }
                }
            case .reloadWithoutRemoveData(let urlStr):
                self.setStatus(self.spec.clearedStatus())
                if let u = URL(string: urlStr) { self.webView.load(URLRequest(url: u)) }
            case .doNothing:
                break
            }
        }
        rebuildInsights()
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === popupWindow {
            popupWebView?.stopLoading(); popupWebView = nil; popupWindow = nil; return
        }
        NSApp.terminate(nil)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if headless { return nil }
        popupWindow?.close()
        let popWin = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        popWin.title = spec.popupTitle()
        popWin.appearance = NSAppearance(named: .darkAqua)
        popWin.delegate = self
        popWin.center()
        let popWV = WKWebView(frame: popWin.contentView!.bounds, configuration: configuration)
        popWV.autoresizingMask = [.width, .height]
        popWV.navigationDelegate = self
        popWV.uiDelegate = self
        popWin.contentView?.addSubview(popWV)
        popWin.makeKeyAndOrderFront(nil)
        popupWindow = popWin; popupWebView = popWV
        return popWV
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView === popupWebView { popupWindow?.close(); popupWindow = nil; popupWebView = nil }
    }

    // 弹窗提示与加载失败两个系统回调由共用窗口统一接收，再转发给钩子，避免写在非 delegate 子类里系统收不到。
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        if let hook {
            hook.handleJSAlert(in: self, message: message, completionHandler: completionHandler)
        } else {
            completionHandler()
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        hook?.handleProvisionalNavigationFailure(in: self, error: error)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if hook?.handleDidFinish(in: self, webView: webView) == true { return }
        let host = webView.url?.host ?? ""
        guard webLoginMatchesScanHost(host, rule: spec.scanHostRule) else { return }
        guard let js = standardScanJS(), let delay = spec.didFinishDelays.first else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == spec.messageHandler,
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        let origin = message.frameInfo.securityOrigin
        guard webLoginAcceptsMessage(scheme: origin.protocol, host: origin.host, isMainFrame: message.frameInfo.isMainFrame, spec: spec) else {
            // 还在登录页就点了"同步额度"，提醒先登录
            if !headless && !captured { setStatus(spec.initialStatus()) }
            return
        }
        let payload = (body["payload"] as? [String: Any]) ?? [:]
        if hook?.handleMessage(in: self, type: type, payload: payload) == true { return }

        guard let parsed = parseStandardMessage(type: type, payload: payload) else { return }
        saveParsedAndFinish(parsed)
    }

    private func standardScanJS() -> String? {
        switch spec.provider {
        case .workbuddy: return WebQuotaScripts.workBuddyScanJS
        case .grokbot: return WebQuotaScripts.grokBotScanJS
        case .windsurf: return WebQuotaScripts.windsurfScanJS
        case .trae: return WebQuotaScripts.traeScanJS
        case .geminiapp, .cursor, .muse: return nil
        }
    }

    private func parseStandardMessage(type: String, payload p: [String: Any]) -> WebQuotaResult? {
        let now = Date().timeIntervalSince1970
        switch spec.provider {
        case .workbuddy:
            guard type == "credits" else { return nil }
            return parseWorkBuddyPayload(p, defaultURL: spec.defaultURL, now: now)
        case .grokbot:
            guard type == "grok_usage" else { return nil }
            return parseGrokBotPayload(p, defaultURL: spec.defaultURL, now: now)
        case .windsurf:
            guard type == "ws_usage" else { return nil }
            return parseWindsurfPayload(p, defaultURL: spec.defaultURL, now: now)
        case .trae:
            guard type == "trae_usage" else { return nil }
            let defURL = webLoginReloadURLAfterClear(spec: spec, isSecondaryRegion: isSecondaryRegion)
            return parseTraePayload(p, isCN: isSecondaryRegion, defaultURL: defURL, now: now)
        case .geminiapp, .cursor, .muse:
            return nil
        }
    }
}
