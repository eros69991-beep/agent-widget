// Muse 网页登录专有钩子：
// - 先拿令牌查接口，失败再退回订阅页；didFinish 中 checkAuthJS 在刚加载完的 webView 上跑（可能是弹窗），scanSubPageJS 在主 webView 上跑；
// - 状态文件采用合并写入（writeMergedState，不走共用覆盖写）；独有 JS 弹窗与加载失败提示。
import Cocoa
import WebKit

final class MuseLoginHook: WebLoginHook {
    private var apiFetching = false
    private var triedSubFallback = false

    func beforeClearLogin(in app: WebLoginApp) {
        triedSubFallback = false
        deleteKeychainToken()
    }

    func handleSyncClicked(in app: WebLoginApp) -> Bool {
        triedSubFallback = false
        app.setStatus(app.spec.syncingStatus())
        app.webView.evaluateJavaScript(WebQuotaScripts.museCheckAuthJS, completionHandler: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self, weak app] in
            guard let self, let app, !app.captured, !self.apiFetching else { return }
            app.webView.evaluateJavaScript(WebQuotaScripts.museScanSubPageJS, completionHandler: nil)
        }
        return true
    }

    func handleDidFinish(in app: WebLoginApp, webView: WKWebView) -> Bool {
        guard let url = webView.url else { return true }
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        let msgs = app.spec.museStatuses
        if webLoginMatchesScanHost(host, rule: app.spec.scanHostRule) && !app.captured {
            // 保持原行为：checkAuthJS 在刚加载完的 webView 上跑，scanSubPageJS 在主 webView 上跑
            webView.evaluateJavaScript(WebQuotaScripts.museCheckAuthJS, completionHandler: nil)
            if path.hasPrefix("/subscriptions") {
                if let text = msgs?.onSubPage() { app.setStatus(text) }
                let delay = app.spec.didFinishDelays.count > 1 ? app.spec.didFinishDelays[1] : 2.0
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak app] in
                    app?.webView.evaluateJavaScript(WebQuotaScripts.museScanSubPageJS, completionHandler: nil)
                }
            }
        } else if !app.headless && !app.captured, let tpl = msgs?.otherHostTemplate() {
            app.setStatus(webLoginFormatTemplate(tpl, key: "host", value: host))
        }
        return true
    }

    func handleMessage(in app: WebLoginApp, type: String, payload: [String: Any]) -> Bool {
        if type == "token", let tok = payload["access_token"] as? String, !tok.isEmpty {
            fetchSubscriptionWithToken(tok, in: app)
            return true
        }
        if type == "auth_state" {
            let authed = (payload["authenticated"] as? Bool) ?? false
            if !authed {
                if app.headless {
                    app.writeMergedState(["logged_in": false, "session_expired": true])
                    rebuildInsights()
                    NSApp.terminate(nil)
                } else {
                    app.setStatus(app.spec.initialStatus())
                }
            } else if !app.captured && !apiFetching && !triedSubFallback {
                triedSubFallback = true
                if let text = app.spec.museStatuses?.authedReadingSub() { app.setStatus(text) }
                if let subStr = app.spec.subURL, let u = URL(string: subStr) {
                    app.webView.load(URLRequest(url: u))
                }
            }
            return true
        }
        if type == "subscription", let sub = payload["sub"] as? [String: Any],
           let parsed = parseMusePayload(sub, now: Date().timeIntervalSince1970) {
            saveMuseParsed(parsed, in: app)
        }
        return true
    }

    func handleJSAlert(in app: WebLoginApp, message: String, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
        completionHandler()
    }

    func handleProvisionalNavigationFailure(in app: WebLoginApp, error: Error) {
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled { return }
        if let tpl = app.spec.museStatuses?.loadFailedTemplate() {
            app.setStatus(webLoginFormatTemplate(tpl, key: "error", value: nsErr.localizedDescription))
        }
    }

    private func fetchSubscriptionWithToken(_ token: String, in app: WebLoginApp) {
        guard !apiFetching else { return }
        apiFetching = true
        saveKeychainToken(token)
        if let text = app.spec.museStatuses?.fetchingAPI() { app.setStatus(text) }

        guard let apiStr = app.spec.subAPIURL, let apiURL = URL(string: apiStr) else {
            apiFetching = false
            return
        }
        var req = URLRequest(url: apiURL)
        req.timeoutInterval = 12
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("EndoForMacOS/16.1", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self, weak app] data, resp, _ in
            DispatchQueue.main.async {
                guard let self, let app else { return }
                self.apiFetching = false
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if code == 200, let data,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let parsed = parseMusePayload(json, now: Date().timeIntervalSince1970) {
                    self.saveMuseParsed(parsed, in: app)
                    return
                }
                if !self.triedSubFallback {
                    self.triedSubFallback = true
                    if let text = app.spec.museStatuses?.openingSubPage() { app.setStatus(text) }
                    if let subStr = app.spec.subURL, let u = URL(string: subStr) {
                        app.webView.load(URLRequest(url: u))
                    }
                } else if app.headless {
                    NSApp.terminate(nil)
                }
            }
        }.resume()
    }

    private func saveMuseParsed(_ parsed: WebQuotaResult, in app: WebLoginApp) {
        let files = app.currentFiles()
        guard app.writeJSONAtomic(parsed.data, to: files.data, ensureDir: true) else { return }
        app.writeMergedState(parsed.state)
        app.finishCapture(summary: parsed.summary)
    }
}
