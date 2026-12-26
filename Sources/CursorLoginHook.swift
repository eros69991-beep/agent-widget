// Cursor 网页登录专有钩子：
// - 存取/删钥匙串会话 Cookie；收到除 unauth 以外的消息都先抓一次 Cookie 再算额度；
// - 后台未登录写状态并立即退出；didFinish 在主 webView 上跑脚本。
import Cocoa
import WebKit

final class CursorLoginHook: WebLoginHook {
    func beforeClearLogin(in app: WebLoginApp) {
        deleteCursorCookie()
    }

    func handleSyncClicked(in app: WebLoginApp) -> Bool {
        app.setStatus(app.spec.syncingStatus())
        captureSessionCookie(in: app)
        app.webView.evaluateJavaScript(WebQuotaScripts.cursorFetchSummaryJS, completionHandler: nil)
        return true
    }

    func handleDidFinish(in app: WebLoginApp, webView: WKWebView) -> Bool {
        guard let host = webView.url?.host?.lowercased(), !app.captured else { return true }
        if webLoginMatchesScanHost(host, rule: app.spec.scanHostRule) {
            captureSessionCookie(in: app)
            let delay = app.spec.didFinishDelays.first ?? 1.5
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak app] in
                app?.webView.evaluateJavaScript(WebQuotaScripts.cursorFetchSummaryJS, completionHandler: nil)
            }
        } else if !app.headless, let tpl = app.spec.otherHostTemplate?() {
            app.setStatus(webLoginFormatTemplate(tpl, key: "host", value: host))
        }
        return true
    }

    func handleMessage(in app: WebLoginApp, type: String, payload: [String: Any]) -> Bool {
        if type == "unauth" {
            if app.headless {
                let st: [String: Any] = ["logged_in": false, "session_expired": true]
                _ = app.writeJSONAtomic(st, to: app.currentFiles().state, ensureDir: false)
                NSApp.terminate(nil)
            } else if let text = app.spec.unauthStatus?() {
                app.setStatus(text)
            }
            return true
        }

        captureSessionCookie(in: app)
        guard let parsed = parseCursorPayload(type: type, payload: payload, now: Date().timeIntervalSince1970) else { return true }
        app.saveParsedAndFinish(parsed)
        return true
    }

    private func captureSessionCookie(in app: WebLoginApp) {
        app.webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            for c in cookies {
                if c.name == "WorkosCursorSessionToken" && !c.value.isEmpty {
                    saveCursorCookie(c.value)
                    break
                }
            }
        }
    }
}
