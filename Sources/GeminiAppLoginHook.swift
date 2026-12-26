// Gemini App 网页登录专有钩子：
// - didFinish 仅处理主 webView（忽略弹窗页面），非 /usage 自动跳回，/usage 按 4 次延迟读取；
// - 收到 ga_usage 时检查 !captured（仅 Gemini App 会忽略第二次数据），未登录时后台写状态并退出。
import Cocoa
import WebKit

final class GeminiAppLoginHook: WebLoginHook {
    func handleSyncClicked(in app: WebLoginApp) -> Bool {
        app.setStatus(app.spec.syncingStatus())
        if let host = app.webView.url?.host?.lowercased(), webLoginMatchesScanHost(host, rule: app.spec.scanHostRule), app.webView.url?.path == "/usage" {
            app.webView.evaluateJavaScript(WebQuotaScripts.geminiAppScanJS, completionHandler: nil)
        } else if let u = URL(string: app.spec.defaultURL) {
            app.webView.load(URLRequest(url: u))
        }
        return true
    }

    func handleDidFinish(in app: WebLoginApp, webView: WKWebView) -> Bool {
        guard webView === app.webView, let url = webView.url, let host = url.host?.lowercased() else { return true }
        if host.contains("accounts.google.") {
            if app.headless { markSignedOut(in: app) }
            return true
        }
        guard webLoginMatchesScanHost(host, rule: app.spec.scanHostRule) else { return true }
        if url.path != "/usage" {
            // 登录完会跳回 /app，再带回用量页
            let delay = app.spec.redirectDelay ?? 1.5
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak app] in
                guard let app, !app.captured, let u = URL(string: app.spec.defaultURL) else { return }
                app.webView.load(URLRequest(url: u))
            }
            return true
        }
        for delay in app.spec.didFinishDelays {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak app] in
                guard let app, !app.captured else { return }
                app.webView.evaluateJavaScript(WebQuotaScripts.geminiAppScanJS, completionHandler: nil)
            }
        }
        return true
    }

    func handleMessage(in app: WebLoginApp, type: String, payload: [String: Any]) -> Bool {
        if type == "ga_signed_out" {
            if app.headless { markSignedOut(in: app) }
            return true
        }
        guard type == "ga_usage", !app.captured else { return true }
        guard let parsed = parseGeminiAppPayload(payload, now: Date().timeIntervalSince1970) else { return true }
        app.saveParsedAndFinish(parsed)
        return true
    }

    private func markSignedOut(in app: WebLoginApp) {
        let st: [String: Any] = ["logged_in": false, "last_sync": Date().timeIntervalSince1970]
        _ = app.writeJSONAtomic(st, to: app.currentFiles().state, ensureDir: false)
        rebuildInsights()
        let delay = app.spec.signedOutCloseDelay ?? 0.3
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { NSApp.terminate(nil) }
    }
}
