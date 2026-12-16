import Cocoa
import SwiftUI
import WebKit

// ───────── 界面语言：系统首选语言是中文就显示中文，否则显示英文 ─────────
enum AppLang {
    static let isChinese: Bool = (Locale.preferredLanguages.first ?? "").hasPrefix("zh")
}
func loc(_ zh: String, _ en: String) -> String { AppLang.isChinese ? zh : en }

let dataDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agent-widget")
let accDataDir = dataDir.appendingPathComponent("acc_data")
let accountsFile = dataDir.appendingPathComponent("accounts.json")
var museFile = dataDir.appendingPathComponent("muse.json")
var stateFile = dataDir.appendingPathComponent("muse_web_state.json")
var wbFile = dataDir.appendingPathComponent("workbuddy.json")
var wbStateFile = dataDir.appendingPathComponent("workbuddy_web_state.json")
var gbFile = dataDir.appendingPathComponent("grokbot.json")
var gbStateFile = dataDir.appendingPathComponent("grokbot_web_state.json")
var gaFile = dataDir.appendingPathComponent("geminiapp.json")
var gaStateFile = dataDir.appendingPathComponent("geminiapp_web_state.json")
var cursorFile = dataDir.appendingPathComponent("cursor.json")
var cursorStateFile = dataDir.appendingPathComponent("cursor_web_state.json")
var wsFile = dataDir.appendingPathComponent("windsurf.json")
var wsStateFile = dataDir.appendingPathComponent("windsurf_web_state.json")
var traeFile = dataDir.appendingPathComponent("trae.json")
var traeStateFile = dataDir.appendingPathComponent("trae_web_state.json")
let providersAuthFile = dataDir.appendingPathComponent("providers_auth.json")
let debugFile = dataDir.appendingPathComponent("muse_login_debug.log")

var activeAccountId: String? = nil
var activeStoreUUID: UUID? = nil

func activeWebDataStore() -> WKWebsiteDataStore {
    if #available(macOS 14.0, *), let u = activeStoreUUID {
        return WKWebsiteDataStore(forIdentifier: u)
    }
    return WKWebsiteDataStore.default()
}

func museKeychainService() -> String {
    if let aid = activeAccountId, !aid.isEmpty { return "AgentWidget-Muse-\(aid)" }
    return "AgentWidget-Muse"
}

func cursorKeychainService() -> String {
    if let aid = activeAccountId, !aid.isEmpty { return "AgentWidget-Cursor-\(aid)" }
    return "AgentWidget-Cursor"
}

func debugLog(_ msg: String) {
    let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(msg)\n"
    try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
    if let fh = try? FileHandle(forWritingTo: debugFile) {
        fh.seekToEndOfFile()
        if let d = line.data(using: .utf8) { fh.write(d) }
        try? fh.close()
    } else {
        try? line.data(using: .utf8)?.write(to: debugFile, options: .atomic)
    }
}

func saveKeychainToken(_ token: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    p.arguments = ["add-generic-password", "-U", "-s", museKeychainService(), "-a", "access_token", "-w", token]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try? p.run()
    p.waitUntilExit()
}

func deleteKeychainToken() {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    p.arguments = ["delete-generic-password", "-s", museKeychainService(), "-a", "access_token"]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try? p.run()
    p.waitUntilExit()
}

func saveCursorCookie(_ token: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    p.arguments = ["add-generic-password", "-U", "-s", cursorKeychainService(), "-a", "session_token", "-w", token]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try? p.run()
    p.waitUntilExit()
}

func deleteCursorCookie() {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    p.arguments = ["delete-generic-password", "-s", cursorKeychainService(), "-a", "session_token"]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try? p.run()
    p.waitUntilExit()
}

func rebuildInsights() {
    let script = dataDir.appendingPathComponent("analyzer.py").path
    guard FileManager.default.fileExists(atPath: script) else { return }
    let code = "import sys; sys.path.insert(0, '\(dataDir.path)'); import analyzer, common; analyzer.build_insights(); common.sync_icloud()"
    DispatchQueue.global(qos: .utility).async {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        p.environment = ProcessInfo.processInfo.environment.merging(["AGENT_WIDGET_LANG": AppLang.isChinese ? "zh" : "en"]) { $1 }
        p.arguments = ["-c", code]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }
}

func runFetcherForce(completion: @escaping () -> Void) {
    let script = dataDir.appendingPathComponent("fetcher.py").path
    DispatchQueue.global(qos: .userInitiated).async {
        if FileManager.default.fileExists(atPath: script) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            p.environment = ProcessInfo.processInfo.environment.merging(["AGENT_WIDGET_LANG": AppLang.isChinese ? "zh" : "en"]) { $1 }
            p.arguments = [script, "--force"]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
            p.waitUntilExit()
        }
        DispatchQueue.main.async { completion() }
    }
}

func launchSelf(args: [String]) {
    let url = Bundle.main.bundleURL
    let cfg = NSWorkspace.OpenConfiguration()
    cfg.activates = true
    cfg.arguments = args
    cfg.createsNewApplicationInstance = true
    NSWorkspace.shared.openApplication(at: url, configuration: cfg, completionHandler: nil)
}

func installStandardMenus(appTitle: String) {
    let mainMenu = NSMenu()

    let appItem = NSMenuItem()
    let appMenu = NSMenu(title: appTitle)
    appMenu.addItem(withTitle: loc("退出", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    mainMenu.addItem(appItem)

    let editItem = NSMenuItem()
    let editMenu = NSMenu(title: loc("编辑", "Edit"))
    editMenu.addItem(withTitle: loc("撤销", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
    editMenu.addItem(withTitle: loc("重做", "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
    editMenu.addItem(.separator())
    editMenu.addItem(withTitle: loc("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    editMenu.addItem(withTitle: loc("拷贝", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    editMenu.addItem(withTitle: loc("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    editMenu.addItem(withTitle: loc("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editItem.submenu = editMenu
    mainMenu.addItem(editItem)

    NSApp.mainMenu = mainMenu
}

func readJSONFile(_ url: URL) -> [String: Any] {
    guard let d = try? Data(contentsOf: url),
          let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
    return o
}

// ───────── 模式 1：原生图形化「管理更多模型（国产 / 海外）」 ─────────

struct ExtraAccountItem: Identifiable {
    let id: String
    let provider: String
    let label: String
    let kind: String      // "cli" | "web" | "key"
    let configDir: String
    let storeUUID: String
    let apiKey: String
    let region: String
    let budget: Double
    var statusText: String = loc("待同步", "Syncing")
}

let allMultiProviders: [(id: String, name: String, kind: String)] = [
    ("claude", "Claude Code", "cli"),
    ("gemini", "Antigravity (agy)", "cli"),
    ("codex", "Codex CLI", "cli"),
    ("cursor", "Cursor", "web"),
    ("windsurf", "Windsurf", "web"),
    ("trae", "Trae", "web"),
    ("muse", "Muse", "web"),
    ("grokbot", "GrokBot", "web"),
    ("workbuddy", "WorkBuddy", "web"),
    ("kimi", "Kimi", "key"),
    ("minimax", "MiniMax", "key"),
    ("glm", loc("智谱 GLM", "Zhipu GLM"), "key"),
    ("deepseek", "DeepSeek", "key"),
    ("siliconflow", loc("硅基流动", "SiliconFlow"), "key"),
    ("copilot", "GitHub Copilot", "key"),
    ("openrouter", "OpenRouter", "key"),
]

func providerDisplayName(_ pid: String) -> String {
    allMultiProviders.first(where: { $0.id == pid })?.name ?? pid
}

func providerKind(_ pid: String) -> String {
    allMultiProviders.first(where: { $0.id == pid })?.kind ?? "key"
}

final class ProvidersSettingsModel: ObservableObject {
    @Published var extraAccounts: [ExtraAccountItem] = []
    @Published var newAccProvider = "claude"
    @Published var newAccLabel = ""
    @Published var newAccKey = ""
    @Published var newAccRegion = "cn"
    @Published var newAccBudget = "50"

    @Published var kimiKey = ""
    @Published var kimiRegion = "cn"
    @Published var minimaxKey = ""
    @Published var minimaxRegion = "cn"
    @Published var glmKey = ""
    @Published var glmRegion = "cn"
    @Published var deepseekKey = ""
    @Published var deepseekBudget = "50"
    @Published var sfKey = ""
    @Published var sfRegion = "cn"
    @Published var sfBudget = "50"
    @Published var copilotKey = ""
    @Published var openrouterKey = ""
    @Published var saving = false
    @Published var statusMsg = ""

    @Published var museStatus = ""
    @Published var wbStatus = ""
    @Published var gbStatus = ""
    @Published var gaStatus = ""
    @Published var cursorStatus = ""
    @Published var wsStatus = ""
    @Published var traeStatus = ""
    @Published var connected: Set<String> = []

    init() { loadAll() }

    func loadAll() {
        let cfg = readJSONFile(providersAuthFile)
        func str(_ p: String, _ k: String, def: String = "") -> String {
            ((cfg[p] as? [String: Any])?[k] as? String) ?? def
        }
        kimiKey = str("kimi", "api_key")
        kimiRegion = str("kimi", "region", def: "cn")
        minimaxKey = str("minimax", "api_key")
        minimaxRegion = str("minimax", "region", def: "cn")
        glmKey = str("glm", "api_key")
        glmRegion = str("glm", "region", def: "cn")
        deepseekKey = str("deepseek", "api_key")
        if let b = (cfg["deepseek"] as? [String: Any])?["budget"] as? NSNumber {
            deepseekBudget = "\(Int(b.doubleValue.rounded()))"
        }
        sfKey = str("siliconflow", "api_key")
        sfRegion = str("siliconflow", "region", def: "cn")
        if let b = (cfg["siliconflow"] as? [String: Any])?["budget"] as? NSNumber {
            sfBudget = "\(Int(b.doubleValue.rounded()))"
        }
        copilotKey = str("copilot", "api_key")
        openrouterKey = str("openrouter", "api_key")
        refreshStatuses()
    }

    func refreshStatuses() {
        let m = readJSONFile(museFile)
        if let u = m["usage"] as? [String: Any], let used = (u["used_percentage"] as? NSNumber)?.doubleValue {
            museStatus = loc("已同步（剩 \(Int((100 - used).rounded()))%）", "Synced (\(Int((100 - used).rounded()))% left)")
        } else if (readJSONFile(stateFile)["logged_in"] as? Bool) == true {
            museStatus = loc("已登录", "Signed in")
        } else {
            museStatus = loc("未登录", "Not signed in")
        }

        let wb = readJSONFile(wbFile)
        if let rem = (wb["remaining_credits"] as? NSNumber)?.doubleValue {
            if let tot = (wb["total_credits"] as? NSNumber)?.doubleValue, tot > 0 {
                wbStatus = loc("已同步（剩 \(Int(rem))/\(Int(tot)) 积分）", "Synced (\(Int(rem))/\(Int(tot)) credits left)")
            } else {
                wbStatus = loc("已同步（剩 \(Int(rem)) 积分）", "Synced (\(Int(rem)) credits left)")
            }
        } else if (readJSONFile(wbStateFile)["logged_in"] as? Bool) == true {
            wbStatus = loc("已登录", "Signed in")
        } else {
            wbStatus = loc("未登录", "Not signed in")
        }

        let gb = readJSONFile(gbFile)
        if let w = gb["weekly"] as? [String: Any], let used = (w["used_percentage"] as? NSNumber)?.doubleValue {
            gbStatus = loc("已同步（周池剩 \(Int((100 - used).rounded()))%）", "Synced (weekly: \(Int((100 - used).rounded()))% left)")
        } else if let pct = (gb["remaining_pct"] as? NSNumber)?.doubleValue {
            gbStatus = loc("已同步（剩 \(Int(pct.rounded()))%）", "Synced (\(Int(pct.rounded()))% left)")
        } else if let bal = (gb["balance"] as? NSNumber)?.doubleValue {
            gbStatus = String(format: loc("已同步（$%.2f）", "Synced ($%.2f)"), bal)
        } else if (readJSONFile(gbStateFile)["logged_in"] as? Bool) == true {
            gbStatus = loc("已登录", "Signed in")
        } else {
            gbStatus = loc("未登录", "Not signed in")
        }

        let ga = readJSONFile(gaFile)
        let gaLeft5 = ((ga["five_hour"] as? [String: Any])?["used_percentage"] as? NSNumber).map { Int((100 - $0.doubleValue).rounded()) }
        let gaLeftW = ((ga["weekly"] as? [String: Any])?["used_percentage"] as? NSNumber).map { Int((100 - $0.doubleValue).rounded()) }
        if gaLeft5 != nil || gaLeftW != nil {
            let parts = [gaLeft5.map { loc("5 小时剩 \($0)%", "5h: \($0)% left") }, gaLeftW.map { loc("本周剩 \($0)%", "week: \($0)% left") }].compactMap { $0 }
            gaStatus = loc("已同步（", "Synced (") + parts.joined(separator: loc("，", ", ")) + loc("）", ")")
        } else if (readJSONFile(gaStateFile)["logged_in"] as? Bool) == true {
            gaStatus = loc("已登录", "Signed in")
        } else {
            gaStatus = loc("未登录", "Not signed in")
        }

        let cur = readJSONFile(cursorFile)
        if (cur["is_unlimited"] as? Bool) == true {
            cursorStatus = loc("已同步（不限额）", "Synced (unlimited)")
        } else if let m = cur["monthly"] as? [String: Any], let used = (m["used_percentage"] as? NSNumber)?.doubleValue {
            cursorStatus = loc("已同步（套餐剩 \(Int((100 - used).rounded()))%）", "Synced (plan: \(Int((100 - used).rounded()))% left)")
        } else if let pct = (cur["remaining_pct"] as? NSNumber)?.doubleValue {
            cursorStatus = loc("已同步（剩 \(Int(pct.rounded()))%）", "Synced (\(Int(pct.rounded()))% left)")
        } else if (readJSONFile(cursorStateFile)["logged_in"] as? Bool) == true {
            cursorStatus = loc("已登录", "Signed in")
        } else {
            cursorStatus = loc("未登录", "Not signed in")
        }

        let ws = readJSONFile(wsFile)
        if let day = ws["daily"] as? [String: Any], let u = (day["used_percentage"] as? NSNumber)?.doubleValue {
            wsStatus = loc("已同步（日额剩 \(Int((100 - u).rounded()))%）", "Synced (daily: \(Int((100 - u).rounded()))% left)")
        } else if let wk = ws["weekly"] as? [String: Any], let u = (wk["used_percentage"] as? NSNumber)?.doubleValue {
            wsStatus = loc("已同步（周额剩 \(Int((100 - u).rounded()))%）", "Synced (weekly: \(Int((100 - u).rounded()))% left)")
        } else if let pct = (ws["remaining_pct"] as? NSNumber)?.doubleValue {
            wsStatus = loc("已同步（剩 \(Int(pct.rounded()))%）", "Synced (\(Int(pct.rounded()))% left)")
        } else if (readJSONFile(wsStateFile)["logged_in"] as? Bool) == true {
            wsStatus = loc("已登录", "Signed in")
        } else {
            wsStatus = loc("未登录", "Not signed in")
        }

        let tr = readJSONFile(traeFile)
        if let rem = (tr["remaining_requests"] as? NSNumber)?.doubleValue {
            if let tot = (tr["total_requests"] as? NSNumber)?.doubleValue, tot > 0 {
                traeStatus = loc("已同步（剩 \(Int(rem))/\(Int(tot)) 次）", "Synced (\(Int(rem))/\(Int(tot)) requests left)")
            } else {
                traeStatus = loc("已同步（剩 \(Int(rem)) 次）", "Synced (\(Int(rem)) requests left)")
            }
        } else if let m = tr["monthly"] as? [String: Any], let u = (m["used_percentage"] as? NSNumber)?.doubleValue {
            traeStatus = loc("已同步（月额剩 \(Int((100 - u).rounded()))%）", "Synced (monthly: \(Int((100 - u).rounded()))% left)")
        } else if let pct = (tr["remaining_pct"] as? NSNumber)?.doubleValue {
            traeStatus = loc("已同步（剩 \(Int(pct.rounded()))%）", "Synced (\(Int(pct.rounded()))% left)")
        } else if let bal = (tr["balance"] as? NSNumber)?.doubleValue {
            traeStatus = String(format: loc("已同步（$%.2f）", "Synced ($%.2f)"), bal)
        } else if (readJSONFile(traeStateFile)["logged_in"] as? Bool) == true {
            traeStatus = loc("已登录", "Signed in")
        } else {
            traeStatus = loc("未登录", "Not signed in")
        }

        var c: Set<String> = []
        for id in ["kimi", "minimax", "glm", "deepseek", "siliconflow", "copilot", "openrouter"] {
            if !readJSONFile(dataDir.appendingPathComponent("\(id).json")).isEmpty {
                c.insert(id)
            }
        }
        connected = c
        loadExtraAccounts()
    }

    func loadExtraAccounts() {
        let root = readJSONFile(accountsFile)
        let raw = (root["accounts"] as? [[String: Any]]) ?? []
        extraAccounts = raw.compactMap { d in
            guard let id = d["id"] as? String, let prov = d["provider"] as? String else { return nil }
            let lbl = (d["label"] as? String) ?? id
            let kind = (d["kind"] as? String) ?? providerKind(prov)
            let cdir = (d["config_dir"] as? String) ?? ""
            let su = (d["store_uuid"] as? String) ?? ""
            let ak = (d["api_key"] as? String) ?? ""
            let reg = (d["region"] as? String) ?? "cn"
            let bud = (d["budget"] as? NSNumber)?.doubleValue ?? 50.0
            let dataObj = readJSONFile(accDataDir.appendingPathComponent("\(id).json"))
            var st = loc("待登录 / 待同步", "Not signed in / not synced")
            if let fh = dataObj["five_hour"] as? [String: Any], let u = (fh["used_percentage"] as? NSNumber)?.doubleValue {
                st = loc("已同步（5h 剩 \(Int((100 - u).rounded()))%）", "Synced (5h: \(Int((100 - u).rounded()))% left)")
            } else if let q = dataObj["quota"] as? [String: Any],
                      let g5 = q["gemini-5h"] as? [String: Any],
                      let rf = (g5["remaining_fraction"] as? NSNumber)?.doubleValue {
                st = loc("已同步（5h 剩 \(Int((rf * 100).rounded()))%）", "Synced (5h: \(Int((rf * 100).rounded()))% left)")
            } else if let m = dataObj["monthly"] as? [String: Any], let u = (m["used_percentage"] as? NSNumber)?.doubleValue {
                st = loc("已同步（月额剩 \(Int((100 - u).rounded()))%）", "Synced (monthly: \(Int((100 - u).rounded()))% left)")
            } else if let w = dataObj["weekly"] as? [String: Any], let u = (w["used_percentage"] as? NSNumber)?.doubleValue {
                st = loc("已同步（周额剩 \(Int((100 - u).rounded()))%）", "Synced (weekly: \(Int((100 - u).rounded()))% left)")
            } else if let uo = dataObj["usage"] as? [String: Any], let u = (uo["used_percentage"] as? NSNumber)?.doubleValue {
                st = loc("已同步（剩 \(Int((100 - u).rounded()))%）", "Synced (\(Int((100 - u).rounded()))% left)")
            } else if let bal = (dataObj["balance"] as? NSNumber)?.doubleValue {
                let cur = ((dataObj["currency"] as? String) ?? "CNY") == "CNY" ? "¥" : "$"
                st = String(format: loc("已同步（%@%.2f）", "Synced (%@%.2f)"), cur, bal)
            } else if let pct = (dataObj["remaining_pct"] as? NSNumber)?.doubleValue {
                st = loc("已同步（剩 \(Int(pct.rounded()))%）", "Synced (\(Int(pct.rounded()))% left)")
            } else if kind == "web" && (readJSONFile(accDataDir.appendingPathComponent("\(id)_web_state.json"))["logged_in"] as? Bool) == true {
                st = loc("已登录", "Signed in")
            }
            return ExtraAccountItem(id: id, provider: prov, label: lbl, kind: kind,
                                    configDir: cdir, storeUUID: su, apiKey: ak,
                                    region: reg, budget: bud, statusText: st)
        }
    }

    private func writeExtraAccounts(_ list: [ExtraAccountItem]) {
        let arr: [[String: Any]] = list.map { a in
            var d: [String: Any] = ["id": a.id, "provider": a.provider, "label": a.label, "kind": a.kind]
            if !a.configDir.isEmpty { d["config_dir"] = a.configDir }
            if !a.storeUUID.isEmpty { d["store_uuid"] = a.storeUUID }
            if !a.apiKey.isEmpty { d["api_key"] = a.apiKey; d["region"] = a.region; d["budget"] = a.budget }
            return d
        }
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: ["accounts": arr], options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: accountsFile, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: accountsFile.path)
        }
    }

    func addExtraAccount() {
        let prov = newAccProvider
        let kind = providerKind(prov)
        let lbl = newAccLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalLabel = lbl.isEmpty ? loc("备用号 \(extraAccounts.filter { $0.provider == prov }.count + 2)", "Backup \(extraAccounts.filter { $0.provider == prov }.count + 2)") : lbl
        if kind == "key" && newAccKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            statusMsg = loc("请先填入该账号的 API Key", "Enter this account's API key first")
            return
        }
        let shortId = String(UUID().uuidString.prefix(8)).lowercased()
        let aid = "\(prov)_\(shortId)"
        let cdir = kind == "cli" ? dataDir.appendingPathComponent("accounts/\(aid)").path : ""
        let su = kind == "web" ? UUID().uuidString : ""
        if !cdir.isEmpty {
            try? FileManager.default.createDirectory(atPath: cdir, withIntermediateDirectories: true)
        }
        let item = ExtraAccountItem(
            id: aid, provider: prov, label: finalLabel, kind: kind,
            configDir: cdir, storeUUID: su,
            apiKey: kind == "key" ? newAccKey.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            region: newAccRegion,
            budget: max(1.0, Double(newAccBudget.trimmingCharacters(in: .whitespaces)) ?? 50.0)
        )
        var list = extraAccounts
        list.append(item)
        writeExtraAccounts(list)
        extraAccounts = list
        newAccLabel = ""
        newAccKey = ""

        if kind == "cli" {
            loginExtraAccount(item)
            statusMsg = loc("已创建「\(providerDisplayName(prov)) · \(finalLabel)」，请在弹出的终端完成登录，完成后点右下角刷新", "Created \"\(providerDisplayName(prov)) · \(finalLabel)\". Finish signing in in the Terminal window that opened, then click Refresh at the bottom right.")
        } else if kind == "web" {
            loginExtraAccount(item)
            statusMsg = loc("已为「\(providerDisplayName(prov)) · \(finalLabel)」打开独立沙盒登录窗口（不会顶掉主号）", "Opened a separate sign-in window for \"\(providerDisplayName(prov)) · \(finalLabel)\" (your main account stays signed in)")
        } else {
            statusMsg = loc("已添加「\(providerDisplayName(prov)) · \(finalLabel)」，正在测试拉取余额…", "Added \"\(providerDisplayName(prov)) · \(finalLabel)\". Checking the balance…")
            runFetcherForce { [weak self] in
                self?.refreshStatuses()
                self?.statusMsg = loc("✓ 已添加并刷新「\(providerDisplayName(prov)) · \(finalLabel)」", "✓ Added and refreshed \"\(providerDisplayName(prov)) · \(finalLabel)\"")
            }
        }
    }

    func loginExtraAccount(_ acc: ExtraAccountItem) {
        if acc.kind == "cli" {
            try? FileManager.default.createDirectory(atPath: acc.configDir, withIntermediateDirectories: true)
            let cmd: String
            if acc.provider == "claude" {
                cmd = "CLAUDE_CONFIG_DIR='\(acc.configDir)' claude auth login"
            } else if acc.provider == "gemini" || acc.provider == "agy" {
                cmd = "HOME='\(acc.configDir)' agy login"
            } else {
                cmd = "CODEX_HOME='\(acc.configDir)' codex login"
            }
            let script = "tell application \"Terminal\"\nactivate\ndo script \"\(cmd.replacingOccurrences(of: "\"", with: "\\\""))\"\nend tell"
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script]
            try? p.run()
        } else if acc.kind == "web" {
            let flagMap: [String: String] = [
                "cursor": "--cursor", "windsurf": "--windsurf", "trae": "--trae",
                "grokbot": "--grokbot", "workbuddy": "--workbuddy",
            ]
            var args: [String] = []
            if let f = flagMap[acc.provider] { args.append(f) }
            args += ["--account", acc.id]
            if !acc.storeUUID.isEmpty { args += ["--store-uuid", acc.storeUUID] }
            launchSelf(args: args)
        } else {
            runFetcherForce { [weak self] in self?.refreshStatuses() }
        }
    }

    func deleteExtraAccount(_ acc: ExtraAccountItem) {
        let list = extraAccounts.filter { $0.id != acc.id }
        writeExtraAccounts(list)
        extraAccounts = list
        try? FileManager.default.removeItem(at: accDataDir.appendingPathComponent("\(acc.id).json"))
        try? FileManager.default.removeItem(at: accDataDir.appendingPathComponent("\(acc.id)_web_state.json"))
        if acc.provider == "muse" || acc.provider == "cursor" {
            let svc = acc.provider == "muse" ? "AgentWidget-Muse-\(acc.id)" : "AgentWidget-Cursor-\(acc.id)"
            let keyA = acc.provider == "muse" ? "access_token" : "session_token"
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
            p.arguments = ["delete-generic-password", "-s", svc, "-a", keyA]
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try? p.run()
        }
        rebuildInsights()
        statusMsg = loc("已移除账号「\(acc.label)」", "Removed account \"\(acc.label)\"")
    }

    func saveAndRefresh() {
        saving = true
        statusMsg = loc("正在保存配置并测试拉取额度…", "Saving and checking your quota…")
        var out = readJSONFile(providersAuthFile)

        func put(_ id: String, key: String, extra: [String: Any] = [:]) {
            let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
            if !k.isEmpty {
                var d = extra
                d["api_key"] = k
                out[id] = d
            } else {
                out.removeValue(forKey: id)
                // 清空 Key 时移除旧缓存文件（Copilot 保留自动检测结果）
                if id != "copilot" {
                    try? FileManager.default.removeItem(at: dataDir.appendingPathComponent("\(id).json"))
                }
            }
        }

        put("kimi", key: kimiKey, extra: ["region": kimiRegion])
        put("minimax", key: minimaxKey, extra: ["region": minimaxRegion])
        put("glm", key: glmKey, extra: ["region": glmRegion])
        let dsBudget = Double(deepseekBudget.trimmingCharacters(in: .whitespaces)) ?? 50.0
        put("deepseek", key: deepseekKey, extra: ["budget": max(1.0, dsBudget)])
        let sfB = Double(sfBudget.trimmingCharacters(in: .whitespaces)) ?? 50.0
        put("siliconflow", key: sfKey, extra: ["region": sfRegion, "budget": max(1.0, sfB)])
        put("copilot", key: copilotKey)
        put("openrouter", key: openrouterKey)

        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: providersAuthFile, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: providersAuthFile.path)
        }

        runFetcherForce { [weak self] in
            guard let self else { return }
            self.saving = false
            self.refreshStatuses()
            let cnt = self.connected.count
            self.statusMsg = cnt > 0
                ? loc("✓ 已刷新，当前已连上 \(cnt) 家扩展模型（小组件 5 秒内自动更新）", "✓ Refreshed. \(cnt) services connected (the widget updates within 5 seconds)")
                : loc("已保存。若某家未显示圆环，请确认 API Key 是否有效或有余额。", "Saved. If a ring doesn't show up, check that the API key is valid and has a balance.")
        }
    }
}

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

// ───────── 模式 2：WorkBuddy（腾讯 · CodeBuddy）前台网页登录 ─────────

final class WorkBuddyLoginApp: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, NSWindowDelegate {
    static let cnURL = URL(string: "https://www.codebuddy.cn/")!
    static let intlURL = URL(string: "https://www.codebuddy.ai/")!

    let headless: Bool
    var window: NSWindow?
    var webView: WKWebView!
    var popupWindow: NSWindow?
    var popupWebView: WKWebView?
    var statusLabel: NSTextField?
    var captured = false
    var useIntl = false

    init(headless: Bool) { self.headless = headless }

    private static let scanJS = #"""
    (function() {
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetWB.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      var txt = (document.body && document.body.innerText) || '';
      if (!txt || txt.length < 20) return;

      // 匹配「剩余积分 1234 / 5000」「1,234 / 5,000 Credits」「已用 120 / 1000 积分」等页面展示
      var rem = null, tot = null, pct = null;
      var m1 = txt.match(/(?:剩余|可用|Remaining)[^\d\n]{0,12}([\d,]+(?:\.\d+)?)\s*[/／]\s*([\d,]+(?:\.\d+)?)/i);
      if (m1) {
        rem = parseFloat(m1[1].replace(/,/g, ''));
        tot = parseFloat(m1[2].replace(/,/g, ''));
      }
      if (rem === null) {
        var m2 = txt.match(/(?:已使用|已用|Used)[^\d\n]{0,12}([\d,]+(?:\.\d+)?)\s*[/／]\s*([\d,]+(?:\.\d+)?)/i);
        if (m2) {
          var u = parseFloat(m2[1].replace(/,/g, ''));
          tot = parseFloat(m2[2].replace(/,/g, ''));
          if (!isNaN(u) && !isNaN(tot) && tot > 0) rem = Math.max(0, tot - u);
        }
      }
      if (rem === null) {
        var m3 = txt.match(/(?:剩余积分|可用积分|Credits?\s*remaining|剩余\s*Credits?)[^\d\n]{0,10}([\d,]+(?:\.\d+)?)/i);
        if (m3) rem = parseFloat(m3[1].replace(/,/g, ''));
      }
      if (rem === null) {
        var m4 = txt.match(/([\d,]+(?:\.\d+)?)\s*(?:积分|Credits?)\s*[/／]\s*([\d,]+(?:\.\d+)?)/i);
        if (m4) {
          rem = parseFloat(m4[1].replace(/,/g, ''));
          tot = parseFloat(m4[2].replace(/,/g, ''));
        }
      }
      var mp = txt.match(/(?:已用|已使用)\s*(\d{1,3})\s*%/i) || txt.match(/(\d{1,3})\s*%\s*(?:used|已用)/i);
      if (mp) {
        var up = parseInt(mp[1], 10);
        if (!isNaN(up) && up >= 0 && up <= 100) pct = 100 - up;
      }
      if (rem !== null || pct !== null) {
        post('credits', { remaining: rem, total: tot, remaining_pct: pct, url: location.href });
      }
    })();
    """#

    private func makeWebView(frame: NSRect) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = activeWebDataStore()
        cfg.applicationNameForUserAgent = "Version/18.6 Safari/605.1.15"
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        let ucc = WKUserContentController()
        ucc.add(self, name: "agentWidgetWB")
        cfg.userContentController = ucc
        let wv = WKWebView(frame: frame, configuration: cfg)
        if #available(macOS 13.3, *) { wv.isInspectable = true }
        wv.navigationDelegate = self
        wv.uiDelegate = self
        return wv
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let savedUrlStr = readJSONFile(wbStateFile)["usage_url"] as? String
        let startURL = savedUrlStr.flatMap { URL(string: $0) } ?? Self.cnURL

        if headless {
            NSApp.setActivationPolicy(.prohibited)
            webView = makeWebView(frame: NSRect(x: 0, y: 0, width: 960, height: 700))
            webView.load(URLRequest(url: startURL))
            DispatchQueue.main.asyncAfter(deadline: .now() + 18) { NSApp.terminate(nil) }
            return
        }

        NSApp.setActivationPolicy(.regular)
        installStandardMenus(appTitle: loc("WorkBuddy 登录", "WorkBuddy Sign-in"))

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 720),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false
        )
        win.title = loc("登录 WorkBuddy（腾讯 · CodeBuddy 积分同步）", "Sign In to WorkBuddy (syncs CodeBuddy credits)")
        win.appearance = NSAppearance(named: .darkAqua)
        win.delegate = self
        win.center()

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 920, height: 720))
        root.autoresizingMask = [.width, .height]

        let barH: CGFloat = 44
        let bar = NSView(frame: NSRect(x: 0, y: root.bounds.height - barH, width: root.bounds.width, height: barH))
        bar.autoresizingMask = [.width, .minYMargin]
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(white: 0.14, alpha: 1).cgColor

        let lbl = NSTextField(labelWithString: loc("登录并点右上角头像进入「用量管理」页面后，点右侧「同步积分」即可自动记录", "Sign in, click your avatar at the top right and open the usage page, then click \"Sync Credits\" on the right."))
        lbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        lbl.textColor = .white
        lbl.lineBreakMode = .byTruncatingTail
        lbl.frame = NSRect(x: 12, y: 13, width: 580, height: 18)
        lbl.autoresizingMask = [.width]
        bar.addSubview(lbl)
        self.statusLabel = lbl

        let switchBtn = NSButton(title: loc("切国际版", "Switch to Global"), target: self, action: #selector(toggleRegion))
        switchBtn.bezelStyle = .rounded
        switchBtn.controlSize = .small
        switchBtn.frame = NSRect(x: root.bounds.width - 266, y: 10, width: 82, height: 24)
        switchBtn.autoresizingMask = [.minXMargin]
        bar.addSubview(switchBtn)

        let syncBtn = NSButton(title: loc("同步积分", "Sync Credits"), target: self, action: #selector(syncClicked))
        syncBtn.bezelStyle = .rounded
        syncBtn.controlSize = .small
        syncBtn.frame = NSRect(x: root.bounds.width - 178, y: 10, width: 82, height: 24)
        syncBtn.autoresizingMask = [.minXMargin]
        bar.addSubview(syncBtn)

        let clearBtn = NSButton(title: loc("清除登录", "Sign Out"), target: self, action: #selector(clearClicked))
        clearBtn.bezelStyle = .rounded
        clearBtn.controlSize = .small
        clearBtn.frame = NSRect(x: root.bounds.width - 90, y: 10, width: 78, height: 24)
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

    @objc private func toggleRegion(_ sender: NSButton) {
        useIntl.toggle()
        sender.title = useIntl ? loc("切国内版", "Switch to China") : loc("切国际版", "Switch to Global")
        webView.load(URLRequest(url: useIntl ? Self.intlURL : Self.cnURL))
    }

    @objc private func syncClicked() {
        statusLabel?.stringValue = loc("正在扫描当前页面的积分信息…", "Reading credits from this page…")
        webView.evaluateJavaScript(Self.scanJS, completionHandler: nil)
    }

    @objc private func clearClicked() {
        captured = false
        try? FileManager.default.removeItem(at: wbStateFile)
        try? FileManager.default.removeItem(at: wbFile)
        let store = activeWebDataStore()
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            let targets = records.filter { r in
                let n = r.displayName.lowercased()
                return n.contains("codebuddy") || n.contains("workbuddy") || n.contains("tencent")
            }
            if !targets.isEmpty {
                store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: targets) { [weak self] in
                    self?.statusLabel?.stringValue = loc("已清除登录态", "Signed out")
                    self?.webView.load(URLRequest(url: Self.cnURL))
                }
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
        popWin.title = loc("WorkBuddy 授权登录", "WorkBuddy Sign-in")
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

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            self?.webView.evaluateJavaScript(Self.scanJS, completionHandler: nil)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "agentWidgetWB",
              let body = message.body as? [String: Any],
              (body["type"] as? String) == "credits",
              let p = body["payload"] as? [String: Any] else { return }

        let rem = (p["remaining"] as? NSNumber)?.doubleValue
        let tot = (p["total"] as? NSNumber)?.doubleValue
        var pct = (p["remaining_pct"] as? NSNumber)?.doubleValue
        if pct == nil, let r = rem, let t = tot, t > 0 {
            pct = max(0, min(100, r / t * 100.0))
        }
        guard rem != nil || pct != nil else { return }

        var obj: [String: Any] = [
            "updated": Date().timeIntervalSince1970,
            "source": "web",
            "plan": "WorkBuddy",
        ]
        if let rem { obj["remaining_credits"] = rem }
        if let tot, tot > 0 { obj["total_credits"] = tot }
        if let pct { obj["remaining_pct"] = (pct * 10).rounded() / 10 }
        let urlStr = (p["url"] as? String) ?? Self.cnURL.absoluteString
        if let rem, let tot, tot > 0 {
            obj["subtitle"] = loc("剩余 \(Int(rem)) / \(Int(tot)) 积分", "\(Int(rem)) / \(Int(tot)) credits left")
        } else if let rem {
            obj["subtitle"] = loc("剩余 \(Int(rem)) 积分", "\(Int(rem)) credits left")
        }

        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) {
            try? d.write(to: wbFile, options: .atomic)
        }
        let st: [String: Any] = ["logged_in": true, "usage_url": urlStr, "last_sync": Date().timeIntervalSince1970]
        if let d2 = try? JSONSerialization.data(withJSONObject: st, options: [.sortedKeys]) {
            try? d2.write(to: wbStateFile, options: .atomic)
        }
        captured = true
        rebuildInsights()

        if headless {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
            return
        }
        let desc = (obj["subtitle"] as? String) ?? (pct.map { loc("剩 \(Int($0.rounded()))%", "\(Int($0.rounded()))% left") } ?? loc("已同步", "Synced"))
        statusLabel?.stringValue = loc("✓ 已同步 WorkBuddy 积分（\(desc)），后续将自动后台刷新", "✓ WorkBuddy credits synced (\(desc)). It will keep updating in the background.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { NSApp.terminate(nil) }
    }
}

// ───────── 模式 2.5：GrokBot（xAI · grok.com/dashboard）前台网页登录 ─────────

final class GrokBotLoginApp: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, NSWindowDelegate {
    static let dashURL = URL(string: "https://grok.com/dashboard")!

    let headless: Bool
    var window: NSWindow?
    var webView: WKWebView!
    var popupWindow: NSWindow?
    var popupWebView: WKWebView?
    var statusLabel: NSTextField?
    var captured = false

    init(headless: Bool) { self.headless = headless }

    private static let scanJS = #"""
    (function() {
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetGB.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      var txt = (document.body && document.body.innerText) || '';
      if (!txt || txt.length < 20) return;

      var usedPct = null, remPct = null, bal = null, plan = '';
      var mUsed = txt.match(/(\d{1,3}(?:\.\d+)?)\s*%\s*(?:used|of\s+weekly|已用|已使用)/i)
        || txt.match(/(?:已用|已使用|Weekly\s+usage[^\d\n]{0,16})\s*(\d{1,3}(?:\.\d+)?)\s*%/i);
      if (mUsed) {
        var u = parseFloat(mUsed[1]);
        if (!isNaN(u) && u >= 0 && u <= 100) { usedPct = u; remPct = Math.max(0, 100 - u); }
      }
      var mRem = txt.match(/(\d{1,3}(?:\.\d+)?)\s*%\s*(?:remaining|left|剩余)/i)
        || txt.match(/(?:剩余|Remaining)[^\d\n]{0,10}(\d{1,3}(?:\.\d+)?)\s*%/i);
      if (mRem && remPct === null) {
        var r = parseFloat(mRem[1]);
        if (!isNaN(r) && r >= 0 && r <= 100) { remPct = r; usedPct = Math.max(0, 100 - r); }
      }
      var mBal = txt.match(/(?:Additional\s+Usage|Credits?|Balance|余额)[^\$\d\n]{0,20}\$\s*([\d,]+(?:\.\d+)?)/i);
      if (mBal) {
        var b = parseFloat(mBal[1].replace(/,/g, ''));
        if (!isNaN(b)) bal = b;
      }
      var mTier = txt.match(/\b(Ultra|Super|Premium|Plus)\b/i);
      if (mTier) plan = 'Grok ' + mTier[1];

      if (usedPct !== null || remPct !== null || bal !== null) {
        post('grok_usage', { used_pct: usedPct, remaining_pct: remPct, balance: bal, plan: plan, url: location.href });
      }
    })();
    """#

    private func makeWebView(frame: NSRect) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = activeWebDataStore()
        cfg.applicationNameForUserAgent = "Version/18.6 Safari/605.1.15"
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        let ucc = WKUserContentController()
        ucc.add(self, name: "agentWidgetGB")
        cfg.userContentController = ucc
        let wv = WKWebView(frame: frame, configuration: cfg)
        if #available(macOS 13.3, *) { wv.isInspectable = true }
        wv.navigationDelegate = self
        wv.uiDelegate = self
        return wv
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let savedUrlStr = readJSONFile(gbStateFile)["usage_url"] as? String
        let startURL = savedUrlStr.flatMap { URL(string: $0) } ?? Self.dashURL

        if headless {
            NSApp.setActivationPolicy(.prohibited)
            webView = makeWebView(frame: NSRect(x: 0, y: 0, width: 960, height: 700))
            webView.load(URLRequest(url: startURL))
            DispatchQueue.main.asyncAfter(deadline: .now() + 18) { NSApp.terminate(nil) }
            return
        }

        NSApp.setActivationPolicy(.regular)
        installStandardMenus(appTitle: loc("GrokBot 登录", "GrokBot Sign-in"))

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 720),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false
        )
        win.title = loc("登录 GrokBot（xAI · grok.com/dashboard）", "Sign In to GrokBot (xAI · grok.com/dashboard)")
        win.appearance = NSAppearance(named: .darkAqua)
        win.delegate = self
        win.center()

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 920, height: 720))
        root.autoresizingMask = [.width, .height]

        let barH: CGFloat = 44
        let bar = NSView(frame: NSRect(x: 0, y: root.bounds.height - barH, width: root.bounds.width, height: barH))
        bar.autoresizingMask = [.width, .minYMargin]
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(white: 0.14, alpha: 1).cgColor

        let lbl = NSTextField(labelWithString: loc("登录 grok.com 并打开 Usage 标签页后，自动同步 GrokBot 周额度池与余额", "Sign in to grok.com and open the Usage tab to sync your GrokBot weekly pool and balance."))
        lbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        lbl.textColor = .white
        lbl.lineBreakMode = .byTruncatingTail
        lbl.frame = NSRect(x: 12, y: 13, width: 620, height: 18)
        lbl.autoresizingMask = [.width]
        bar.addSubview(lbl)
        self.statusLabel = lbl

        let syncBtn = NSButton(title: loc("同步额度", "Sync Quota"), target: self, action: #selector(syncClicked))
        syncBtn.bezelStyle = .rounded
        syncBtn.controlSize = .small
        syncBtn.frame = NSRect(x: root.bounds.width - 178, y: 10, width: 82, height: 24)
        syncBtn.autoresizingMask = [.minXMargin]
        bar.addSubview(syncBtn)

        let clearBtn = NSButton(title: loc("清除登录", "Sign Out"), target: self, action: #selector(clearClicked))
        clearBtn.bezelStyle = .rounded
        clearBtn.controlSize = .small
        clearBtn.frame = NSRect(x: root.bounds.width - 90, y: 10, width: 78, height: 24)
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

    @objc private func syncClicked() {
        statusLabel?.stringValue = loc("正在扫描当前页面的 GrokBot 额度…", "Reading GrokBot quota from this page…")
        webView.evaluateJavaScript(Self.scanJS, completionHandler: nil)
    }

    @objc private func clearClicked() {
        captured = false
        try? FileManager.default.removeItem(at: gbStateFile)
        try? FileManager.default.removeItem(at: gbFile)
        let store = activeWebDataStore()
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            let targets = records.filter { r in
                let n = r.displayName.lowercased()
                return n.contains("grok.com") || n.contains("x.ai") || n.contains("x.com") || n.contains("twitter.com")
            }
            if !targets.isEmpty {
                store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: targets) { [weak self] in
                    self?.statusLabel?.stringValue = loc("已清除登录态", "Signed out")
                    self?.webView.load(URLRequest(url: Self.dashURL))
                }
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
        popWin.title = loc("GrokBot 授权登录", "GrokBot Sign-in")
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

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let host = webView.url?.host?.lowercased(), host.contains("grok.com") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                self?.webView.evaluateJavaScript(Self.scanJS, completionHandler: nil)
            }
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "agentWidgetGB",
              let body = message.body as? [String: Any],
              (body["type"] as? String) == "grok_usage",
              let p = body["payload"] as? [String: Any] else { return }

        let usedPct = (p["used_pct"] as? NSNumber)?.doubleValue
        let remPct = (p["remaining_pct"] as? NSNumber)?.doubleValue
        let bal = (p["balance"] as? NSNumber)?.doubleValue
        let plan = (p["plan"] as? String) ?? ""
        guard usedPct != nil || remPct != nil || bal != nil else { return }

        var obj: [String: Any] = [
            "updated": Date().timeIntervalSince1970,
            "source": "web",
            "plan": plan.isEmpty ? "GrokBot" : plan,
        ]
        if let u = usedPct {
            obj["weekly"] = ["used_percentage": (u * 10).rounded() / 10]
            obj["remaining_pct"] = ((100.0 - u) * 10).rounded() / 10
        } else if let r = remPct {
            obj["weekly"] = ["used_percentage": ((100.0 - r) * 10).rounded() / 10]
            obj["remaining_pct"] = (r * 10).rounded() / 10
        }
        if let bal {
            obj["balance"] = (bal * 100).rounded() / 100
            obj["currency"] = "USD"
        }
        let urlStr = (p["url"] as? String) ?? Self.dashURL.absoluteString

        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) {
            try? d.write(to: gbFile, options: .atomic)
        }
        let st: [String: Any] = ["logged_in": true, "usage_url": urlStr, "last_sync": Date().timeIntervalSince1970]
        if let d2 = try? JSONSerialization.data(withJSONObject: st, options: [.sortedKeys]) {
            try? d2.write(to: gbStateFile, options: .atomic)
        }
        captured = true
        rebuildInsights()

        if headless {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
            return
        }
        let desc = remPct.map { loc("周池剩 \(Int($0.rounded()))%", "weekly: \(Int($0.rounded()))% left") } ?? (bal.map { String(format: "$%.2f", $0) } ?? loc("已同步", "Synced"))
        statusLabel?.stringValue = loc("✓ 已同步 GrokBot 额度（\(desc)），后续将自动后台刷新", "✓ GrokBot quota synced (\(desc)). It will keep updating in the background.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { NSApp.terminate(nil) }
    }
}

// ───────── 模式 2.6：Gemini App（gemini.google.com/usage · 5 小时 + 每周额度）前台网页登录 ─────────

final class GeminiAppLoginApp: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, NSWindowDelegate {
    static let usageURL = URL(string: "https://gemini.google.com/usage?hl=en")!

    let headless: Bool
    var window: NSWindow?
    var webView: WKWebView!
    var popupWindow: NSWindow?
    var popupWebView: WKWebView?
    var statusLabel: NSTextField?
    var captured = false

    init(headless: Bool) { self.headless = headless }

    // 读 gemini.google.com/usage 页面上的「Current usage / Weekly limit」两块：x% used + Resets …
    private static let scanJS = #"""
    (function() {
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetGA.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      if (location.host.indexOf('accounts.google.') >= 0) { post('ga_signed_out', {}); return; }
      var txt = (document.body && document.body.innerText) || '';
      var cur = txt.search(/Current usage|当前用量|目前用量/i);
      var wk = txt.search(/Weekly limit|每周限额|每周上限/i);
      if (cur < 0 && wk < 0) return;
      var s5 = cur >= 0 ? txt.slice(cur, (wk > cur) ? wk : cur + 240) : '';
      var sw = wk >= 0 ? txt.slice(wk, (cur > wk) ? cur : wk + 240) : '';
      function pct(s) {
        var m = s.match(/(\d{1,3}(?:\.\d+)?)\s*%\s*(?:used|已使用|已用)/i) || s.match(/(?:已使用|已用)\s*(\d{1,3}(?:\.\d+)?)\s*%/);
        if (!m) return null;
        var v = parseFloat(m[1]);
        return (isNaN(v) || v < 0 || v > 100) ? null : v;
      }
      var MONTHS = ['jan','feb','mar','apr','may','jun','jul','aug','sep','oct','nov','dec'];
      var DAYS = ['sun','mon','tue','wed','thu','fri','sat'];
      function when(t) {
        var now = new Date();
        var mIn = t.match(/^in\s+(\d+)\s*(minute|min|hour|hr|day)s?/i);
        if (mIn) {
          var u = mIn[2].toLowerCase();
          var ms = u.charAt(0) === 'm' ? 60000 : (u.charAt(0) === 'h' ? 3600000 : 86400000);
          return Math.round((now.getTime() + parseInt(mIn[1], 10) * ms) / 1000);
        }
        var mt = t.match(/(\d{1,2})(?::(\d{2}))?\s*([AP]\.?M\.?)/i) || t.match(/(\d{1,2}):(\d{2})/);
        if (!mt) return null;
        var h = parseInt(mt[1], 10), mi = mt[2] ? parseInt(mt[2], 10) : 0;
        var ap = (mt[3] || '').replace(/\./g, '').toUpperCase();
        if (ap === 'PM' && h < 12) h += 12;
        if (ap === 'AM' && h === 12) h = 0;
        var d = new Date(now.getFullYear(), now.getMonth(), now.getDate(), h, mi, 0);
        var md = t.match(/\b([A-Za-z]{3,9})\.?\s+(\d{1,2})\b/);
        var mo = md ? MONTHS.indexOf(md[1].slice(0, 3).toLowerCase()) : -1;
        var wd = t.match(/\b(Sun|Mon|Tue|Wed|Thu|Fri|Sat)[a-z]*\b/i);
        if (mo >= 0) {
          d = new Date(now.getFullYear(), mo, parseInt(md[2], 10), h, mi, 0);
          if (d.getTime() < now.getTime() - 86400000) d.setFullYear(d.getFullYear() + 1);
        } else if (/tomorrow/i.test(t)) {
          d.setDate(d.getDate() + 1);
        } else if (wd) {
          var target = DAYS.indexOf(wd[1].slice(0, 3).toLowerCase());
          var add = (target - now.getDay() + 7) % 7;
          d.setDate(d.getDate() + add);
          if (d.getTime() < now.getTime()) d.setDate(d.getDate() + 7);
        } else if (d.getTime() < now.getTime()) {
          d.setDate(d.getDate() + 1);
        }
        return Math.round(d.getTime() / 1000);
      }
      function reset(s) {
        var m = s.match(/Resets\s+([^\n]+)/i);
        return m ? when(m[1].trim()) : null;
      }
      var p5 = pct(s5), pw = pct(sw);
      if (p5 === null && pw === null) return;
      var plan = '';
      var mPlan = txt.match(/Google AI (Ultra|Pro|Plus)\b/);
      if (/Get \d+x more usage with AI Plus/i.test(txt)) plan = 'Gemini · Free';
      else if (mPlan && !/Upgrade|Get \d+x/i.test(txt.slice(Math.max(0, mPlan.index - 40), mPlan.index + 40))) plan = 'Gemini · AI ' + mPlan[1];
      post('ga_usage', { five_used: p5, five_reset: reset(s5), week_used: pw, week_reset: reset(sw), plan: plan });
    })();
    """#

    private func makeWebView(frame: NSRect) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = activeWebDataStore()
        cfg.applicationNameForUserAgent = "Version/18.6 Safari/605.1.15"
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        let ucc = WKUserContentController()
        ucc.add(self, name: "agentWidgetGA")
        cfg.userContentController = ucc
        let wv = WKWebView(frame: frame, configuration: cfg)
        if #available(macOS 13.3, *) { wv.isInspectable = true }
        wv.navigationDelegate = self
        wv.uiDelegate = self
        return wv
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if headless {
            NSApp.setActivationPolicy(.prohibited)
            webView = makeWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 760))
            webView.load(URLRequest(url: Self.usageURL))
            DispatchQueue.main.asyncAfter(deadline: .now() + 22) { NSApp.terminate(nil) }
            return
        }

        NSApp.setActivationPolicy(.regular)
        installStandardMenus(appTitle: loc("Gemini App 登录", "Gemini App Sign-in"))

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 740),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false
        )
        win.title = loc("登录 Gemini App（gemini.google.com）", "Sign In to Gemini App (gemini.google.com)")
        win.appearance = NSAppearance(named: .darkAqua)
        win.delegate = self
        win.center()

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 960, height: 740))
        root.autoresizingMask = [.width, .height]

        let barH: CGFloat = 44
        let bar = NSView(frame: NSRect(x: 0, y: root.bounds.height - barH, width: root.bounds.width, height: barH))
        bar.autoresizingMask = [.width, .minYMargin]
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(white: 0.14, alpha: 1).cgColor

        let lbl = NSTextField(labelWithString: loc("用你平时用 Gemini 的 Google 账号登录，看到「Usage limits」页面就会自动同步。", "Sign in with the Google account you use for Gemini. It syncs automatically once the Usage limits page shows."))
        lbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        lbl.textColor = .white
        lbl.lineBreakMode = .byTruncatingTail
        lbl.frame = NSRect(x: 12, y: 13, width: 660, height: 18)
        lbl.autoresizingMask = [.width]
        bar.addSubview(lbl)
        self.statusLabel = lbl

        let syncBtn = NSButton(title: loc("同步额度", "Sync Quota"), target: self, action: #selector(syncClicked))
        syncBtn.bezelStyle = .rounded
        syncBtn.controlSize = .small
        syncBtn.frame = NSRect(x: root.bounds.width - 178, y: 10, width: 82, height: 24)
        syncBtn.autoresizingMask = [.minXMargin]
        bar.addSubview(syncBtn)

        let clearBtn = NSButton(title: loc("清除登录", "Sign Out"), target: self, action: #selector(clearClicked))
        clearBtn.bezelStyle = .rounded
        clearBtn.controlSize = .small
        clearBtn.frame = NSRect(x: root.bounds.width - 90, y: 10, width: 78, height: 24)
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
        webView.load(URLRequest(url: Self.usageURL))
    }

    @objc private func syncClicked() {
        statusLabel?.stringValue = loc("正在读取 Gemini App 额度…", "Reading Gemini App quota…")
        if let host = webView.url?.host?.lowercased(), host.contains("gemini.google.com"), webView.url?.path == "/usage" {
            webView.evaluateJavaScript(Self.scanJS, completionHandler: nil)
        } else {
            webView.load(URLRequest(url: Self.usageURL))
        }
    }

    @objc private func clearClicked() {
        captured = false
        try? FileManager.default.removeItem(at: gaStateFile)
        try? FileManager.default.removeItem(at: gaFile)
        let store = activeWebDataStore()
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            let targets = records.filter { $0.displayName.lowercased().contains("google") }
            store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: targets) { [weak self] in
                self?.statusLabel?.stringValue = loc("已清除登录态", "Signed out")
                self?.webView.load(URLRequest(url: Self.usageURL))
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
        popWin.title = loc("Google 登录", "Google Sign-in")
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

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView, let url = webView.url, let host = url.host?.lowercased() else { return }
        if host.contains("accounts.google.") {
            if headless { markSignedOut() }
            return
        }
        guard host.contains("gemini.google.com") else { return }
        if url.path != "/usage" {
            // 登录完会跳回 /app，再带回用量页
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, !self.captured else { return }
                self.webView.load(URLRequest(url: Self.usageURL))
            }
            return
        }
        for delay in [2.5, 5.0, 8.0, 12.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, !self.captured else { return }
                self.webView.evaluateJavaScript(Self.scanJS, completionHandler: nil)
            }
        }
    }

    private func markSignedOut() {
        let st: [String: Any] = ["logged_in": false, "last_sync": Date().timeIntervalSince1970]
        if let d = try? JSONSerialization.data(withJSONObject: st, options: [.sortedKeys]) {
            try? d.write(to: gaStateFile, options: .atomic)
        }
        rebuildInsights()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "agentWidgetGA", let body = message.body as? [String: Any] else { return }
        let type = (body["type"] as? String) ?? ""
        if type == "ga_signed_out" {
            if headless { markSignedOut() }
            return
        }
        guard type == "ga_usage", !captured, let p = body["payload"] as? [String: Any] else { return }

        func makeWindow(_ usedKey: String, _ resetKey: String) -> [String: Any]? {
            guard let u = (p[usedKey] as? NSNumber)?.doubleValue else { return nil }
            var w: [String: Any] = ["used_percentage": (u * 10).rounded() / 10]
            if let r = (p[resetKey] as? NSNumber)?.doubleValue, r > 0 { w["resets_at"] = r }
            return w
        }
        let five = makeWindow("five_used", "five_reset")
        let week = makeWindow("week_used", "week_reset")
        guard five != nil || week != nil else { return }
        let plan = (p["plan"] as? String) ?? ""

        var obj: [String: Any] = [
            "updated": Date().timeIntervalSince1970,
            "source": "web",
            "plan": plan.isEmpty ? "Gemini App" : plan,
        ]
        if let five { obj["five_hour"] = five }
        if let week { obj["weekly"] = week }

        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) {
            try? d.write(to: gaFile, options: .atomic)
        }
        let st: [String: Any] = ["logged_in": true, "last_sync": Date().timeIntervalSince1970]
        if let d2 = try? JSONSerialization.data(withJSONObject: st, options: [.sortedKeys]) {
            try? d2.write(to: gaStateFile, options: .atomic)
        }
        captured = true
        rebuildInsights()

        if headless {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
            return
        }
        let left5 = (five?["used_percentage"] as? Double).map { Int((100 - $0).rounded()) }
        let leftW = (week?["used_percentage"] as? Double).map { Int((100 - $0).rounded()) }
        let desc = [left5.map { loc("5 小时剩 \($0)%", "5h: \($0)% left") }, leftW.map { loc("本周剩 \($0)%", "week: \($0)% left") }]
            .compactMap { $0 }.joined(separator: loc("，", ", "))
        statusLabel?.stringValue = loc("✓ 已同步 Gemini App 额度（\(desc)），之后会在后台自动刷新", "✓ Gemini App quota synced (\(desc)). It will keep updating in the background.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { NSApp.terminate(nil) }
    }
}

// ───────── 模式 2c：Cursor（cursor.com/dashboard + /api/usage-summary）前台网页登录 ─────────

final class CursorLoginApp: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, NSWindowDelegate {
    static let dashURL = URL(string: "https://cursor.com/dashboard?tab=billing")!

    let headless: Bool
    var window: NSWindow?
    var webView: WKWebView!
    var popupWindow: NSWindow?
    var popupWebView: WKWebView?
    var statusLabel: NSTextField?
    var captured = false

    init(headless: Bool) { self.headless = headless }

    private static let fetchSummaryJS = #"""
    (function() {
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetCursor.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      fetch('/api/usage-summary', { method: 'GET', credentials: 'include', cache: 'no-store', headers: { 'Accept': 'application/json' } })
        .then(function(r) {
          if (!r.ok) { post('unauth', { status: r.status }); return null; }
          return r.json();
        })
        .then(function(d) {
          if (d && typeof d === 'object' && (d.individualUsage || d.membershipType || d.billingCycleEnd)) {
            post('cursor_summary', d);
          } else {
            // 兜底：从 Dashboard 文本扫描百分比
            var txt = (document.body && document.body.innerText) ? document.body.innerText : '';
            var mUsed = txt.match(/(\d+(?:\.\d+)?)\s*%\s*(?:used|of\s+included|已用)/i) ||
                        txt.match(/(?:Included\s+Usage|Plan\s+Usage|已用)[^\d\n]{0,20}(\d+(?:\.\d+)?)\s*%/i);
            if (mUsed) {
              var u = parseFloat(mUsed[1]);
              if (!isNaN(u) && u >= 0 && u <= 100) {
                post('cursor_dom', { used_pct: u });
              }
            }
          }
        })
        .catch(function() {});
    })();
    """#

    private func makeWebView(frame: NSRect) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = activeWebDataStore()
        cfg.applicationNameForUserAgent = "Version/18.6 Safari/605.1.15"
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        let ucc = WKUserContentController()
        ucc.add(self, name: "agentWidgetCursor")
        cfg.userContentController = ucc
        let wv = WKWebView(frame: frame, configuration: cfg)
        if #available(macOS 13.3, *) { wv.isInspectable = true }
        wv.navigationDelegate = self
        wv.uiDelegate = self
        return wv
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if headless {
            NSApp.setActivationPolicy(.prohibited)
            webView = makeWebView(frame: NSRect(x: 0, y: 0, width: 960, height: 700))
            webView.load(URLRequest(url: Self.dashURL))
            DispatchQueue.main.asyncAfter(deadline: .now() + 18) { NSApp.terminate(nil) }
            return
        }

        NSApp.setActivationPolicy(.regular)
        installStandardMenus(appTitle: loc("Cursor 登录", "Cursor Sign-in"))

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 940, height: 720),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false
        )
        win.title = loc("登录 Cursor · 自动同步月度额度与 On-Demand", "Sign In to Cursor · syncs monthly plan and On-Demand")
        win.appearance = NSAppearance(named: .darkAqua)
        win.delegate = self
        win.center()

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 940, height: 720))
        root.autoresizingMask = [.width, .height]

        let barH: CGFloat = 44
        let bar = NSView(frame: NSRect(x: 0, y: root.bounds.height - barH, width: root.bounds.width, height: barH))
        bar.autoresizingMask = [.width, .minYMargin]
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(white: 0.14, alpha: 1).cgColor

        let lbl = NSTextField(labelWithString: loc("在下方登录 cursor.com 后将自动读取套餐月额与 On-Demand 用量", "Sign in to cursor.com below to read your monthly plan and On-Demand usage."))
        lbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        lbl.textColor = .white
        lbl.lineBreakMode = .byTruncatingTail
        lbl.frame = NSRect(x: 12, y: 13, width: 640, height: 18)
        lbl.autoresizingMask = [.width]
        bar.addSubview(lbl)
        self.statusLabel = lbl

        let syncBtn = NSButton(title: loc("同步额度", "Sync Quota"), target: self, action: #selector(syncClicked))
        syncBtn.bezelStyle = .rounded
        syncBtn.controlSize = .small
        syncBtn.frame = NSRect(x: root.bounds.width - 178, y: 10, width: 82, height: 24)
        syncBtn.autoresizingMask = [.minXMargin]
        bar.addSubview(syncBtn)

        let clearBtn = NSButton(title: loc("清除登录", "Sign Out"), target: self, action: #selector(clearClicked))
        clearBtn.bezelStyle = .rounded
        clearBtn.controlSize = .small
        clearBtn.frame = NSRect(x: root.bounds.width - 90, y: 10, width: 78, height: 24)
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
        webView.load(URLRequest(url: Self.dashURL))
    }

    @objc private func syncClicked() {
        statusLabel?.stringValue = loc("正在读取 Cursor 额度…", "Reading Cursor quota…")
        captureSessionCookie()
        webView.evaluateJavaScript(Self.fetchSummaryJS, completionHandler: nil)
    }

    @objc private func clearClicked() {
        captured = false
        deleteCursorCookie()
        try? FileManager.default.removeItem(at: cursorStateFile)
        try? FileManager.default.removeItem(at: cursorFile)
        let store = activeWebDataStore()
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            let targets = records.filter { r in
                let n = r.displayName.lowercased()
                return n.contains("cursor.com") || n.contains("cursor.sh") || n.contains("workos")
            }
            if !targets.isEmpty {
                store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: targets) { [weak self] in
                    self?.statusLabel?.stringValue = loc("已清除 Cursor 登录态，请重新登录", "Signed out of Cursor. Please sign in again.")
                    self?.webView.load(URLRequest(url: Self.dashURL))
                }
            } else {
                self.statusLabel?.stringValue = loc("已清除 Cursor 登录态，请重新登录", "Signed out of Cursor. Please sign in again.")
                self.webView.load(URLRequest(url: Self.dashURL))
            }
        }
        rebuildInsights()
    }

    private func captureSessionCookie() {
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            for c in cookies {
                if c.name == "WorkosCursorSessionToken" && !c.value.isEmpty {
                    saveCursorCookie(c.value)
                    break
                }
            }
        }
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
        popWin.title = loc("Cursor 授权登录", "Cursor Sign-in")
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

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let host = webView.url?.host?.lowercased(), !captured else { return }
        if host == "cursor.com" || host == "www.cursor.com" {
            captureSessionCookie()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.webView.evaluateJavaScript(Self.fetchSummaryJS, completionHandler: nil)
            }
        } else if !headless {
            statusLabel?.stringValue = loc("正在完成登录（\(host)）…", "Finishing sign-in (\(host))…")
        }
    }

    private func toDouble(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    private func toEpoch(_ v: Any?) -> Double? {
        if let n = toDouble(v) { return n > 1e12 ? n / 1000.0 : n }
        if let s = v as? String {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = f.date(from: s) { return d.timeIntervalSince1970 }
            f.formatOptions = [.withInternetDateTime]
            return f.date(from: s)?.timeIntervalSince1970
        }
        return nil
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "agentWidgetCursor",
              let body = message.body as? [String: Any],
              let type = body["type"] as? String,
              let p = body["payload"] as? [String: Any] else { return }

        if type == "unauth" {
            if headless {
                let st: [String: Any] = ["logged_in": false, "session_expired": true]
                if let d = try? JSONSerialization.data(withJSONObject: st, options: [.sortedKeys]) {
                    try? d.write(to: cursorStateFile, options: .atomic)
                }
                NSApp.terminate(nil)
            } else {
                statusLabel?.stringValue = loc("请在下方登录 Cursor 账号（支持邮箱 / GitHub / Google）", "Sign in to Cursor below (email, GitHub or Google)")
            }
            return
        }

        captureSessionCookie()
        var out: [String: Any] = ["updated": Date().timeIntervalSince1970, "source": "web"]
        var desc = loc("已同步", "Synced")

        if type == "cursor_summary" {
            let mtype = ((p["membershipType"] as? String) ?? "").lowercased()
            let tierMap: [String: String] = [
                "free": "Cursor Hobby", "hobby": "Cursor Hobby", "pro": "Cursor Pro",
                "pro_plus": "Cursor Pro+", "ultra": "Cursor Ultra", "team": "Cursor Team", "enterprise": "Cursor Enterprise",
            ]
            out["plan"] = tierMap[mtype] ?? (mtype.isEmpty ? "Cursor" : "Cursor \(mtype.capitalized)")
            let isUnlim = (p["isUnlimited"] as? Bool) ?? false
            out["is_unlimited"] = isUnlim
            let reset = toEpoch(p["billingCycleEnd"])
            if let reset { out["resets_at"] = reset }

            let ind = (p["individualUsage"] as? [String: Any]) ?? [:]
            let plan = (ind["plan"] as? [String: Any]) ?? [:]
            let od = (ind["onDemand"] as? [String: Any]) ?? [:]

            let usedC = toDouble(plan["used"])
            let limC = toDouble(plan["limit"])
            let remC = toDouble(plan["remaining"])
            var pctUsed = toDouble(plan["totalPercentUsed"])
            if pctUsed == nil, let u = usedC, let l = limC, l > 0 { pctUsed = u / l * 100.0 }
            if isUnlim && pctUsed == nil { pctUsed = 0.0 }

            if let pu = pctUsed {
                let clamped = max(0.0, min(100.0, pu))
                var mObj: [String: Any] = ["used_percentage": (clamped * 100).rounded() / 100]
                if let reset { mObj["resets_at"] = reset }
                if let u = usedC { mObj["used_usd"] = (u).rounded() / 100.0 }
                if let l = limC, l > 0 { mObj["limit_usd"] = (l).rounded() / 100.0 }
                if let r = remC { mObj["remaining_usd"] = max(0.0, r.rounded() / 100.0) }
                if let ap = toDouble(plan["autoPercentUsed"]) { mObj["auto_pct"] = (max(0, min(100, ap)) * 10).rounded() / 10 }
                if let apiP = toDouble(plan["apiPercentUsed"]) { mObj["api_pct"] = (max(0, min(100, apiP)) * 10).rounded() / 10 }
                out["monthly"] = mObj
                let remP = ((100.0 - clamped) * 10).rounded() / 10
                out["remaining_pct"] = remP
                desc = isUnlim ? loc("不限额", "Unlimited") : loc("套餐剩 \(Int(remP.rounded()))%", "plan: \(Int(remP.rounded()))% left")
            }

            if (od["enabled"] as? Bool) == true {
                let odUsed = toDouble(od["used"]) ?? 0.0
                let odLim = toDouble(od["limit"])
                let odRem = toDouble(od["remaining"])
                if odUsed > 0 || (odLim ?? 0) > 0 {
                    var odObj: [String: Any] = ["enabled": true, "used_usd": odUsed.rounded() / 100.0]
                    if let l = odLim, l > 0 {
                        odObj["limit_usd"] = l.rounded() / 100.0
                        let ru = odRem != nil ? max(0, odRem! / 100.0) : max(0, (l - odUsed) / 100.0)
                        odObj["remaining_usd"] = (ru * 100).rounded() / 100.0
                        odObj["used_percentage"] = (max(0, min(100, odUsed / l * 100.0)) * 100).rounded() / 100.0
                    }
                    out["on_demand"] = odObj
                }
            }
            guard out["monthly"] != nil || out["on_demand"] != nil else { return }
        } else if type == "cursor_dom", let u = toDouble(p["used_pct"]) {
            let clamped = max(0.0, min(100.0, u))
            out["plan"] = "Cursor"
            out["is_unlimited"] = false
            out["monthly"] = ["used_percentage": (clamped * 10).rounded() / 10]
            out["remaining_pct"] = ((100.0 - clamped) * 10).rounded() / 10
            desc = loc("套餐剩 \(Int((100.0 - clamped).rounded()))%", "plan: \(Int((100.0 - clamped).rounded()))% left")
        } else {
            return
        }

        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]) {
            try? d.write(to: cursorFile, options: .atomic)
        }
        let st: [String: Any] = ["logged_in": true, "session_expired": false, "last_sync": Date().timeIntervalSince1970]
        if let d2 = try? JSONSerialization.data(withJSONObject: st, options: [.sortedKeys]) {
            try? d2.write(to: cursorStateFile, options: .atomic)
        }
        captured = true
        rebuildInsights()

        if headless {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
            return
        }
        statusLabel?.stringValue = loc("✓ 已同步 Cursor 额度（\(desc)），后续将自动后台刷新", "✓ Cursor quota synced (\(desc)). It will keep updating in the background.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { NSApp.terminate(nil) }
    }
}

// ───────── 模式 2d：Windsurf（windsurf.com/subscription/usage 日/周额度）前台网页登录 ─────────

final class WindsurfLoginApp: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, NSWindowDelegate {
    static let usageURL = URL(string: "https://windsurf.com/subscription/usage")!

    let headless: Bool
    var window: NSWindow?
    var webView: WKWebView!
    var popupWindow: NSWindow?
    var popupWebView: WKWebView?
    var statusLabel: NSTextField?
    var captured = false

    init(headless: Bool) { self.headless = headless }

    private static let scanJS = #"""
    (function() {
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetWS.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      var txt = (document.body && document.body.innerText) ? document.body.innerText : '';
      if (!txt || txt.length < 20) return;

      var dayUsed = null, weekUsed = null, genUsed = null, bal = null, plan = '';
      var mDay = txt.match(/Daily(?:\s+Quota|\s+Usage|\s+Limit)?[^\d%\n]{0,30}(\d+(?:\.\d+)?)\s*%\s*(used|left|remaining)?/i);
      if (mDay) {
        var v = parseFloat(mDay[1]);
        if (!isNaN(v) && v >= 0 && v <= 100) {
          var isRem = mDay[2] && /left|remaining/i.test(mDay[2]);
          dayUsed = isRem ? (100 - v) : v;
        }
      }
      var mWk = txt.match(/Weekly(?:\s+Quota|\s+Usage|\s+Limit)?[^\d%\n]{0,30}(\d+(?:\.\d+)?)\s*%\s*(used|left|remaining)?/i);
      if (mWk) {
        var w = parseFloat(mWk[1]);
        if (!isNaN(w) && w >= 0 && w <= 100) {
          var isRemW = mWk[2] && /left|remaining/i.test(mWk[2]);
          weekUsed = isRemW ? (100 - w) : w;
        }
      }
      if (dayUsed === null && weekUsed === null) {
        var mPct = txt.match(/(\d+(?:\.\d+)?)\s*%\s*(used|left|remaining)/i);
        if (mPct) {
          var g = parseFloat(mPct[1]);
          if (!isNaN(g) && g >= 0 && g <= 100) {
            genUsed = /left|remaining/i.test(mPct[2]) ? (100 - g) : g;
          }
        }
        var mCr = txt.match(/(\d[\d,]*)\s*\/\s*(\d[\d,]*)\s*(?:prompt|flow|user)?\s*credits?/i);
        if (mCr && genUsed === null) {
          var a = parseFloat(mCr[1].replace(/,/g, '')), b = parseFloat(mCr[2].replace(/,/g, ''));
          if (b > 0 && a <= b) genUsed = Math.max(0, Math.min(100, a / b * 100));
        }
      }
      var mBal = txt.match(/(?:Extra\s+Usage|Add-on|Balance|Flex\s+Credits)[^\$\d\n]{0,20}\$\s*([\d,]+(?:\.\d+)?)/i);
      if (mBal) {
        var bv = parseFloat(mBal[1].replace(/,/g, ''));
        if (!isNaN(bv)) bal = bv;
      }
      var mPlan = txt.match(/\b(Max|Teams|Enterprise|Pro|Free)\b(?:\s+Plan)?/i);
      if (mPlan) plan = 'Windsurf ' + mPlan[1];

      if (dayUsed !== null || weekUsed !== null || genUsed !== null || bal !== null) {
        post('ws_usage', { day_used: dayUsed, week_used: weekUsed, gen_used: genUsed, balance: bal, plan: plan, url: location.href });
      }
    })();
    """#

    private func makeWebView(frame: NSRect) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = activeWebDataStore()
        cfg.applicationNameForUserAgent = "Version/18.6 Safari/605.1.15"
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        let ucc = WKUserContentController()
        ucc.add(self, name: "agentWidgetWS")
        cfg.userContentController = ucc
        let wv = WKWebView(frame: frame, configuration: cfg)
        if #available(macOS 13.3, *) { wv.isInspectable = true }
        wv.navigationDelegate = self
        wv.uiDelegate = self
        return wv
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let savedUrl = (readJSONFile(wsStateFile)["usage_url"] as? String).flatMap { URL(string: $0) } ?? Self.usageURL
        if headless {
            NSApp.setActivationPolicy(.prohibited)
            webView = makeWebView(frame: NSRect(x: 0, y: 0, width: 960, height: 700))
            webView.load(URLRequest(url: savedUrl))
            DispatchQueue.main.asyncAfter(deadline: .now() + 18) { NSApp.terminate(nil) }
            return
        }

        NSApp.setActivationPolicy(.regular)
        installStandardMenus(appTitle: loc("Windsurf 登录", "Windsurf Sign-in"))

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 940, height: 720),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false
        )
        win.title = loc("登录 Windsurf · 自动同步日/周额度", "Sign In to Windsurf · syncs daily/weekly limits")
        win.appearance = NSAppearance(named: .darkAqua)
        win.delegate = self
        win.center()

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 940, height: 720))
        root.autoresizingMask = [.width, .height]

        let barH: CGFloat = 44
        let bar = NSView(frame: NSRect(x: 0, y: root.bounds.height - barH, width: root.bounds.width, height: barH))
        bar.autoresizingMask = [.width, .minYMargin]
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(white: 0.14, alpha: 1).cgColor

        let lbl = NSTextField(labelWithString: loc("在下方登录 windsurf.com 并进入 Usage 页面后，自动同步日/周额度", "Sign in to windsurf.com below and open the Usage page to sync your daily/weekly limits."))
        lbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        lbl.textColor = .white
        lbl.lineBreakMode = .byTruncatingTail
        lbl.frame = NSRect(x: 12, y: 13, width: 640, height: 18)
        lbl.autoresizingMask = [.width]
        bar.addSubview(lbl)
        self.statusLabel = lbl

        let syncBtn = NSButton(title: loc("同步额度", "Sync Quota"), target: self, action: #selector(syncClicked))
        syncBtn.bezelStyle = .rounded
        syncBtn.controlSize = .small
        syncBtn.frame = NSRect(x: root.bounds.width - 178, y: 10, width: 82, height: 24)
        syncBtn.autoresizingMask = [.minXMargin]
        bar.addSubview(syncBtn)

        let clearBtn = NSButton(title: loc("清除登录", "Sign Out"), target: self, action: #selector(clearClicked))
        clearBtn.bezelStyle = .rounded
        clearBtn.controlSize = .small
        clearBtn.frame = NSRect(x: root.bounds.width - 90, y: 10, width: 78, height: 24)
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
        webView.load(URLRequest(url: savedUrl))
    }

    @objc private func syncClicked() {
        statusLabel?.stringValue = loc("正在扫描当前页面的 Windsurf 额度…", "Reading Windsurf quota from this page…")
        webView.evaluateJavaScript(Self.scanJS, completionHandler: nil)
    }

    @objc private func clearClicked() {
        captured = false
        try? FileManager.default.removeItem(at: wsStateFile)
        try? FileManager.default.removeItem(at: wsFile)
        let store = activeWebDataStore()
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            let targets = records.filter { r in
                let n = r.displayName.lowercased()
                return n.contains("windsurf.com") || n.contains("codeium.com")
            }
            if !targets.isEmpty {
                store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: targets) { [weak self] in
                    self?.statusLabel?.stringValue = loc("已清除登录态", "Signed out")
                    self?.webView.load(URLRequest(url: Self.usageURL))
                }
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
        popWin.title = loc("Windsurf 授权登录", "Windsurf Sign-in")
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

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let host = webView.url?.host?.lowercased(), host.contains("windsurf.com") || host.contains("codeium.com") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
                self?.webView.evaluateJavaScript(Self.scanJS, completionHandler: nil)
            }
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "agentWidgetWS",
              let body = message.body as? [String: Any],
              (body["type"] as? String) == "ws_usage",
              let p = body["payload"] as? [String: Any] else { return }

        let dayU = (p["day_used"] as? NSNumber)?.doubleValue
        let weekU = (p["week_used"] as? NSNumber)?.doubleValue
        let genU = (p["gen_used"] as? NSNumber)?.doubleValue
        let bal = (p["balance"] as? NSNumber)?.doubleValue
        let plan = (p["plan"] as? String) ?? ""
        guard dayU != nil || weekU != nil || genU != nil || bal != nil else { return }

        var obj: [String: Any] = [
            "updated": Date().timeIntervalSince1970,
            "source": "web",
            "plan": plan.isEmpty ? "Windsurf" : plan,
        ]
        if let d = dayU { obj["daily"] = ["used_percentage": (d * 10).rounded() / 10] }
        if let w = weekU { obj["weekly"] = ["used_percentage": (w * 10).rounded() / 10] }
        let primaryUsed = dayU ?? weekU ?? genU
        if let pu = primaryUsed { obj["remaining_pct"] = ((100.0 - pu) * 10).rounded() / 10 }
        if let bal { obj["balance"] = (bal * 100).rounded() / 100 }
        let urlStr = (p["url"] as? String) ?? Self.usageURL.absoluteString

        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) {
            try? d.write(to: wsFile, options: .atomic)
        }
        let st: [String: Any] = ["logged_in": true, "usage_url": urlStr, "last_sync": Date().timeIntervalSince1970]
        if let d2 = try? JSONSerialization.data(withJSONObject: st, options: [.sortedKeys]) {
            try? d2.write(to: wsStateFile, options: .atomic)
        }
        captured = true
        rebuildInsights()

        if headless {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
            return
        }
        let desc = primaryUsed.map { loc("剩 \(Int((100.0 - $0).rounded()))%", "\(Int((100.0 - $0).rounded()))% left") } ?? loc("已同步", "Synced")
        statusLabel?.stringValue = loc("✓ 已同步 Windsurf 额度（\(desc)），后续将自动后台刷新", "✓ Windsurf quota synced (\(desc)). It will keep updating in the background.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { NSApp.terminate(nil) }
    }
}

// ───────── 模式 2e：Trae（字节跳动 trae.ai / trae.cn 月额与快请）前台网页登录 ─────────

final class TraeLoginApp: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, NSWindowDelegate {
    static let intlURL = URL(string: "https://www.trae.ai/account-setting#usage")!
    static let cnURL = URL(string: "https://www.trae.cn/account-setting#usage")!

    let headless: Bool
    var window: NSWindow?
    var webView: WKWebView!
    var popupWindow: NSWindow?
    var popupWebView: WKWebView?
    var statusLabel: NSTextField?
    var switchBtn: NSButton?
    var isCN = false
    var captured = false

    init(headless: Bool) { self.headless = headless }

    private static let scanJS = #"""
    (function() {
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetTrae.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      var txt = (document.body && document.body.innerText) ? document.body.innerText : '';
      if (!txt || txt.length < 20) return;

      var usedPct = null, remReq = null, totReq = null, bal = null, plan = '';
      // 1. 美元额度（如 $12.50 / $20 或 $7.50 remaining）
      var mUsdPair = txt.match(/\$\s*([\d,]+(?:\.\d+)?)\s*\/\s*\$\s*([\d,]+(?:\.\d+)?)/);
      if (mUsdPair) {
        var u = parseFloat(mUsdPair[1].replace(/,/g, '')), l = parseFloat(mUsdPair[2].replace(/,/g, ''));
        if (l > 0 && u <= l * 1.5) {
          usedPct = Math.max(0, Math.min(100, u / l * 100));
          bal = Math.max(0, l - u);
        }
      }
      // 2. Fast Requests（如 120 / 600 Fast Requests 或 剩余 480 次）
      var mReqPair = txt.match(/(?:Fast\s+Requests?|快速请求|月度请求)[^\d\n]{0,24}(\d[\d,]*)\s*\/\s*(\d[\d,]*)/i) ||
                     txt.match(/(\d[\d,]*)\s*\/\s*(\d[\d,]*)\s*(?:Fast\s+Requests?|快速请求)/i);
      if (mReqPair) {
        var a = parseFloat(mReqPair[1].replace(/,/g, '')), b = parseFloat(mReqPair[2].replace(/,/g, ''));
        if (b > 0 && a <= b) {
          totReq = b;
          remReq = /剩余|remaining|left/i.test(mReqPair[0]) ? a : (b - a);
          if (usedPct === null) usedPct = Math.max(0, Math.min(100, (b - remReq) / b * 100));
        }
      }
      // 3. 通用百分比
      if (usedPct === null) {
        var mPct = txt.match(/(\d+(?:\.\d+)?)\s*%\s*(used|left|remaining|已用|剩余)/i) ||
                   txt.match(/(?:已用|已消耗|剩余)[^\d\n]{0,12}(\d+(?:\.\d+)?)\s*%/i);
        if (mPct) {
          var pv = parseFloat(mPct[1]);
          if (!isNaN(pv) && pv >= 0 && pv <= 100) {
            var isRem = /left|remaining|剩余/i.test(mPct[0]);
            usedPct = isRem ? (100 - pv) : pv;
          }
        }
      }
      var mPlan = txt.match(/\b(Ultra|Pro\+|Pro|Free)\b/i);
      if (mPlan) plan = 'Trae ' + mPlan[1];

      if (usedPct !== null || remReq !== null || bal !== null) {
        post('trae_usage', { used_pct: usedPct, rem_req: remReq, tot_req: totReq, balance: bal, plan: plan, url: location.href });
      }
    })();
    """#

    private func makeWebView(frame: NSRect) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = activeWebDataStore()
        cfg.applicationNameForUserAgent = "Version/18.6 Safari/605.1.15"
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        let ucc = WKUserContentController()
        ucc.add(self, name: "agentWidgetTrae")
        cfg.userContentController = ucc
        let wv = WKWebView(frame: frame, configuration: cfg)
        if #available(macOS 13.3, *) { wv.isInspectable = true }
        wv.navigationDelegate = self
        wv.uiDelegate = self
        return wv
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let savedUrlStr = readJSONFile(traeStateFile)["usage_url"] as? String
        if let s = savedUrlStr, s.contains("trae.cn") { isCN = true }
        let startURL = savedUrlStr.flatMap { URL(string: $0) } ?? (isCN ? Self.cnURL : Self.intlURL)

        if headless {
            NSApp.setActivationPolicy(.prohibited)
            webView = makeWebView(frame: NSRect(x: 0, y: 0, width: 960, height: 700))
            webView.load(URLRequest(url: startURL))
            DispatchQueue.main.asyncAfter(deadline: .now() + 18) { NSApp.terminate(nil) }
            return
        }

        NSApp.setActivationPolicy(.regular)
        installStandardMenus(appTitle: loc("Trae 登录", "Trae Sign-in"))

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 720),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false
        )
        win.title = loc("登录 Trae（字节跳动 · 自动同步月度额度）", "Sign In to Trae (ByteDance · syncs monthly quota)")
        win.appearance = NSAppearance(named: .darkAqua)
        win.delegate = self
        win.center()

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 960, height: 720))
        root.autoresizingMask = [.width, .height]

        let barH: CGFloat = 44
        let bar = NSView(frame: NSRect(x: 0, y: root.bounds.height - barH, width: root.bounds.width, height: barH))
        bar.autoresizingMask = [.width, .minYMargin]
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(white: 0.14, alpha: 1).cgColor

        let lbl = NSTextField(labelWithString: loc("登录 Trae 并打开 Usage 页面后自动同步（右上角可切换国际版 / 国内版）", "Sign in to Trae and open the Usage page to sync (switch between global and China at the top right)."))
        lbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        lbl.textColor = .white
        lbl.lineBreakMode = .byTruncatingTail
        lbl.frame = NSRect(x: 12, y: 13, width: 540, height: 18)
        lbl.autoresizingMask = [.width]
        bar.addSubview(lbl)
        self.statusLabel = lbl

        let swBtn = NSButton(title: isCN ? loc("切国际版(.ai)", "Switch to Global (.ai)") : loc("切国内版(.cn)", "Switch to China (.cn)"), target: self, action: #selector(switchRegionClicked))
        swBtn.bezelStyle = .rounded
        swBtn.controlSize = .small
        swBtn.frame = NSRect(x: root.bounds.width - 286, y: 10, width: 102, height: 24)
        swBtn.autoresizingMask = [.minXMargin]
        bar.addSubview(swBtn)
        self.switchBtn = swBtn

        let syncBtn = NSButton(title: loc("同步额度", "Sync Quota"), target: self, action: #selector(syncClicked))
        syncBtn.bezelStyle = .rounded
        syncBtn.controlSize = .small
        syncBtn.frame = NSRect(x: root.bounds.width - 178, y: 10, width: 82, height: 24)
        syncBtn.autoresizingMask = [.minXMargin]
        bar.addSubview(syncBtn)

        let clearBtn = NSButton(title: loc("清除登录", "Sign Out"), target: self, action: #selector(clearClicked))
        clearBtn.bezelStyle = .rounded
        clearBtn.controlSize = .small
        clearBtn.frame = NSRect(x: root.bounds.width - 90, y: 10, width: 78, height: 24)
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
        isCN.toggle()
        switchBtn?.title = isCN ? loc("切国际版(.ai)", "Switch to Global (.ai)") : loc("切国内版(.cn)", "Switch to China (.cn)")
        statusLabel?.stringValue = isCN ? loc("已切换到 Trae 国内版（trae.cn）…", "Switched to Trae China (trae.cn)…") : loc("已切换到 Trae 国际版（trae.ai）…", "Switched to Trae Global (trae.ai)…")
        webView.load(URLRequest(url: isCN ? Self.cnURL : Self.intlURL))
    }

    @objc private func syncClicked() {
        statusLabel?.stringValue = loc("正在扫描当前页面的 Trae 额度…", "Reading Trae quota from this page…")
        webView.evaluateJavaScript(Self.scanJS, completionHandler: nil)
    }

    @objc private func clearClicked() {
        captured = false
        try? FileManager.default.removeItem(at: traeStateFile)
        try? FileManager.default.removeItem(at: traeFile)
        let store = activeWebDataStore()
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            let targets = records.filter { r in
                let n = r.displayName.lowercased()
                return n.contains("trae.ai") || n.contains("trae.cn") || n.contains("bytedance") || n.contains("byteoversea")
            }
            if !targets.isEmpty {
                store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: targets) { [weak self] in
                    guard let self else { return }
                    self.statusLabel?.stringValue = loc("已清除登录态", "Signed out")
                    self.webView.load(URLRequest(url: self.isCN ? Self.cnURL : Self.intlURL))
                }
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
        popWin.title = loc("Trae 授权登录", "Trae Sign-in")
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

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let host = webView.url?.host?.lowercased(), host.contains("trae.ai") || host.contains("trae.cn") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
                self?.webView.evaluateJavaScript(Self.scanJS, completionHandler: nil)
            }
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "agentWidgetTrae",
              let body = message.body as? [String: Any],
              (body["type"] as? String) == "trae_usage",
              let p = body["payload"] as? [String: Any] else { return }

        let usedPct = (p["used_pct"] as? NSNumber)?.doubleValue
        let remReq = (p["rem_req"] as? NSNumber)?.doubleValue
        let totReq = (p["tot_req"] as? NSNumber)?.doubleValue
        let bal = (p["balance"] as? NSNumber)?.doubleValue
        let plan = (p["plan"] as? String) ?? ""
        guard usedPct != nil || remReq != nil || bal != nil else { return }

        var obj: [String: Any] = [
            "updated": Date().timeIntervalSince1970,
            "source": "web",
            "plan": plan.isEmpty ? "Trae" : plan,
        ]
        if let u = usedPct {
            obj["monthly"] = ["used_percentage": (u * 10).rounded() / 10]
            obj["remaining_pct"] = ((100.0 - u) * 10).rounded() / 10
        }
        if let r = remReq { obj["remaining_requests"] = r.rounded() }
        if let t = totReq { obj["total_requests"] = t.rounded() }
        if let bal {
            obj["balance"] = (bal * 100).rounded() / 100
            obj["currency"] = isCN ? "CNY" : "USD"
        }
        let urlStr = (p["url"] as? String) ?? (isCN ? Self.cnURL.absoluteString : Self.intlURL.absoluteString)

        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) {
            try? d.write(to: traeFile, options: .atomic)
        }
        let st: [String: Any] = ["logged_in": true, "usage_url": urlStr, "last_sync": Date().timeIntervalSince1970]
        if let d2 = try? JSONSerialization.data(withJSONObject: st, options: [.sortedKeys]) {
            try? d2.write(to: traeStateFile, options: .atomic)
        }
        captured = true
        rebuildInsights()

        if headless {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
            return
        }
        let desc = usedPct.map { loc("月额剩 \(Int((100.0 - $0).rounded()))%", "monthly: \(Int((100.0 - $0).rounded()))% left") } ?? (remReq.map { loc("剩 \(Int($0)) 次", "\(Int($0)) requests left") } ?? loc("已同步", "Synced"))
        statusLabel?.stringValue = loc("✓ 已同步 Trae 额度（\(desc)），后续将自动后台刷新", "✓ Trae quota synced (\(desc)). It will keep updating in the background.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { NSApp.terminate(nil) }
    }
}

// ───────── 模式 3：Muse（Meta Endo）前台网页登录 ─────────

final class MuseLoginApp: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, NSWindowDelegate {
    static let homeURL = URL(string: "https://muse.ai/?aymh_complete=1")!
    static let subURL = URL(string: "https://muse.ai/subscriptions")!
    static let subAPIURL = URL(string: "https://hatch-api.meta.ai/hatch/subscription")!

    let headless: Bool
    var window: NSWindow?
    var webView: WKWebView!
    var popupWindow: NSWindow?
    var popupWebView: WKWebView?
    var statusLabel: NSTextField?
    var captured = false
    var apiFetching = false
    var triedSubFallback = false

    init(headless: Bool) {
        self.headless = headless
    }

    private static let checkAuthJS = #"""
    (function() {
      if (location.hostname !== 'muse.ai') return;
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetMuse.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      fetch('/api/auth/check', { method: 'POST', credentials: 'include', cache: 'no-store' })
        .then(function(r) {
          if (!r.ok) { post('auth_state', { authenticated: false, status: r.status }); return null; }
          return r.text().then(function(txt) { return { status: r.status, txt: txt }; });
        })
        .then(function(res) {
          if (!res) return;
          var d = null;
          try { d = JSON.parse(res.txt); } catch (e) {}
          if (d && typeof d.access_token === 'string' && d.access_token.length > 16) {
            post('token', { access_token: d.access_token, src: '/api/auth/check' });
          } else {
            post('auth_state', { authenticated: true, status: res.status });
          }
        })
        .catch(function(e) { post('js_err', { msg: String(e) }); });
    })();
    """#

    private static let scanSubPageJS = #"""
    (function() {
      if (location.hostname !== 'muse.ai') return;
      function post(type, payload) {
        try { window.webkit.messageHandlers.agentWidgetMuse.postMessage({ type: type, payload: payload }); } catch (e) {}
      }
      function hasUsageFields(u) {
        return !!u && typeof u === 'object' && !Array.isArray(u) &&
          ('percent_used' in u || 'percentUsed' in u || 'quota_status' in u || 'quotaStatus' in u ||
           u.state === 'METERED' || u.state === 'UNLIMITED');
      }
      function findSub(obj, depth) {
        if (!obj || typeof obj !== 'object' || depth > 9) return null;
        if (obj.usage && hasUsageFields(obj.usage)) return obj;
        if (hasUsageFields(obj) && ('resets_at' in obj || 'resetsAt' in obj || 'quota_status' in obj || 'quotaStatus' in obj)) return { usage: obj };
        if (Array.isArray(obj)) {
          for (var i = 0; i < obj.length; i++) { var r = findSub(obj[i], depth + 1); if (r) return r; }
        } else {
          var ks = Object.keys(obj);
          for (var j = 0; j < ks.length; j++) { var r2 = findSub(obj[ks[j]], depth + 1); if (r2) return r2; }
        }
        return null;
      }
      function extractText(text, src) {
        if (!text || typeof text !== 'string' || text.length > 400000) return false;
        if (text.indexOf('percent_used') === -1 && text.indexOf('percentUsed') === -1 &&
            text.indexOf('quota_status') === -1 && text.indexOf('quotaStatus') === -1) return false;
        var arr = [text];
        if (text.indexOf('\\"') !== -1) arr.push(text.replace(/\\"/g, '"'));
        for (var c = 0; c < arr.length; c++) {
          var lines = arr[c].split('\n');
          for (var i = 0; i < lines.length; i++) {
            var ln = lines[i];
            if (ln.indexOf('percent_used') === -1 && ln.indexOf('percentUsed') === -1 &&
                ln.indexOf('quota_status') === -1 && ln.indexOf('quotaStatus') === -1) continue;
            var col = ln.indexOf(':');
            var body = (col > 0 && col < 12) ? ln.slice(col + 1) : ln;
            try {
              var hit = findSub(JSON.parse(body), 0);
              if (hit) { post('subscription', { sub: hit, src: src }); return true; }
            } catch (e) {}
            var m = ln.match(/\{[^{}]*"(?:percent_used|percentUsed|quota_status|quotaStatus)"[^{}]*\}/);
            if (m) {
              try {
                var u = JSON.parse(m[0]);
                if (hasUsageFields(u)) { post('subscription', { sub: { usage: u }, src: src }); return true; }
              } catch (e) {}
            }
          }
        }
        return false;
      }
      if (Array.isArray(window.__next_f)) {
        for (var i = 0; i < window.__next_f.length; i++) {
          var item = window.__next_f[i];
          if (Array.isArray(item) && typeof item[1] === 'string' && extractText(item[1], 'next_f')) return;
        }
      }
      var scripts = document.querySelectorAll('script');
      for (var j = 0; j < scripts.length; j++) {
        if (extractText(scripts[j].textContent || '', 'script')) return;
      }
      if (location.pathname.indexOf('/subscriptions') === 0) {
        var txt = (document.body && document.body.innerText) || '';
        var m = txt.match(/(\d{1,3})\s*%\s*(?:used|已用|已使用)/i) || txt.match(/(?:已用|已使用)\s*(\d{1,3})\s*%/i);
        if (m) {
          var n = parseInt(m[1], 10);
          if (!isNaN(n) && n >= 0 && n <= 100) {
            post('subscription', { sub: { usage: { state: 'METERED', percent_used: n } }, src: 'dom' });
          }
        }
      }
    })();
    """#

    private func makeWebView(frame: NSRect) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = activeWebDataStore()
        cfg.applicationNameForUserAgent = "Version/18.6 Safari/605.1.15"
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        let ucc = WKUserContentController()
        ucc.add(self, name: "agentWidgetMuse")
        cfg.userContentController = ucc
        let wv = WKWebView(frame: frame, configuration: cfg)
        if #available(macOS 13.3, *) { wv.isInspectable = true }
        wv.navigationDelegate = self
        wv.uiDelegate = self
        return wv
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if headless {
            NSApp.setActivationPolicy(.prohibited)
            webView = makeWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
            webView.load(URLRequest(url: Self.homeURL))
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
                debugLog("headless timeout")
                NSApp.terminate(nil)
            }
            return
        }

        NSApp.setActivationPolicy(.regular)
        installStandardMenus(appTitle: loc("Muse 登录", "Muse Sign-in"))

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 700),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false
        )
        win.title = loc("登录 Muse · 自动同步额度", "Sign In to Muse · syncs your quota")
        win.appearance = NSAppearance(named: .darkAqua)
        win.delegate = self
        win.center()

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 520, height: 700))
        root.autoresizingMask = [.width, .height]

        let barH: CGFloat = 44
        let bar = NSView(frame: NSRect(x: 0, y: root.bounds.height - barH, width: root.bounds.width, height: barH))
        bar.autoresizingMask = [.width, .minYMargin]
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(white: 0.14, alpha: 1).cgColor

        let lbl = NSTextField(labelWithString: loc("请在下方输入手机号或邮箱登录 Muse（登录后自动同步）", "Sign in to Muse below with your phone number or email (syncs automatically after)"))
        lbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        lbl.textColor = .white
        lbl.lineBreakMode = .byTruncatingTail
        lbl.frame = NSRect(x: 12, y: 13, width: 320, height: 18)
        lbl.autoresizingMask = [.width]
        bar.addSubview(lbl)
        self.statusLabel = lbl

        let syncBtn = NSButton(title: loc("同步额度", "Sync Quota"), target: self, action: #selector(syncNowClicked))
        syncBtn.bezelStyle = .rounded
        syncBtn.controlSize = .small
        syncBtn.frame = NSRect(x: root.bounds.width - 172, y: 10, width: 80, height: 24)
        syncBtn.autoresizingMask = [.minXMargin]
        bar.addSubview(syncBtn)

        let clearBtn = NSButton(title: loc("清除登录", "Sign Out"), target: self, action: #selector(clearLoginClicked))
        clearBtn.bezelStyle = .rounded
        clearBtn.controlSize = .small
        clearBtn.frame = NSRect(x: root.bounds.width - 86, y: 10, width: 74, height: 24)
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
        webView.load(URLRequest(url: Self.homeURL))
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === popupWindow {
            popupWebView?.stopLoading(); popupWebView = nil; popupWindow = nil; return
        }
        NSApp.terminate(nil)
    }

    @objc private func syncNowClicked() {
        triedSubFallback = false
        statusLabel?.stringValue = loc("正在检测登录态并读取额度…", "Checking sign-in and reading quota…")
        webView.evaluateJavaScript(Self.checkAuthJS, completionHandler: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, !self.captured, !self.apiFetching else { return }
            self.webView.evaluateJavaScript(Self.scanSubPageJS, completionHandler: nil)
        }
    }

    @objc private func clearLoginClicked() {
        captured = false
        triedSubFallback = false
        deleteKeychainToken()
        try? FileManager.default.removeItem(at: stateFile)
        try? FileManager.default.removeItem(at: museFile)
        let store = activeWebDataStore()
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            let targets = records.filter { r in
                let n = r.displayName.lowercased()
                return n.contains("muse.ai") || n.contains("meta.ai") || n.contains("meta.com") || n.contains("facebook.com")
            }
            if !targets.isEmpty {
                store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: targets) { [weak self] in
                    self?.statusLabel?.stringValue = loc("已清除登录态，请重新登录", "Signed out. Please sign in again.")
                    self?.webView.load(URLRequest(url: Self.homeURL))
                }
            } else {
                self.statusLabel?.stringValue = loc("已清除登录态，请重新登录", "Signed out. Please sign in again.")
                self.webView.load(URLRequest(url: Self.homeURL))
            }
        }
        rebuildInsights()
    }

    private func writeWebState(_ patch: [String: Any]) {
        var cur = readJSONFile(stateFile)
        for (k, v) in patch { cur[k] = v }
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: cur, options: [.sortedKeys]) {
            try? d.write(to: stateFile, options: .atomic)
        }
    }

    private func fetchSubscriptionWithToken(_ token: String) {
        guard !apiFetching else { return }
        apiFetching = true
        saveKeychainToken(token)
        statusLabel?.stringValue = loc("登录成功，正在拉取 Muse 实时额度…", "Signed in. Getting your Muse quota…")

        var req = URLRequest(url: Self.subAPIURL)
        req.timeoutInterval = 12
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("EndoForMacOS/16.1", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.apiFetching = false
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if code == 200, let data,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let summary = self.saveMusePayload(json) {
                    self.handleCaptured(summary: summary)
                    return
                }
                if !self.triedSubFallback {
                    self.triedSubFallback = true
                    self.statusLabel?.stringValue = loc("正在打开订阅页读取额度…", "Opening the subscription page to read your quota…")
                    self.webView.load(URLRequest(url: Self.subURL))
                } else if self.headless {
                    NSApp.terminate(nil)
                }
            }
        }.resume()
    }

    private func handleCaptured(summary: String) {
        captured = true
        rebuildInsights()
        if headless {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
            return
        }
        statusLabel?.stringValue = loc("✓ 已同步 Muse 额度（\(summary)），后续将自动后台刷新", "✓ Muse quota synced (\(summary)). It will keep updating in the background.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { NSApp.terminate(nil) }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if headless { return nil }
        popupWindow?.close()
        let popWin = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        popWin.title = loc("Muse 授权登录", "Muse Sign-in")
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

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
        completionHandler()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled { return }
        statusLabel?.stringValue = loc("页面加载失败（\(nsErr.localizedDescription)）", "Page failed to load (\(nsErr.localizedDescription))")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let url = webView.url else { return }
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        if host == "muse.ai" && !captured {
            webView.evaluateJavaScript(Self.checkAuthJS, completionHandler: nil)
            if path.hasPrefix("/subscriptions") {
                statusLabel?.stringValue = loc("已进入订阅页，正在读取额度…", "On the subscription page. Reading your quota…")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                    self?.webView.evaluateJavaScript(Self.scanSubPageJS, completionHandler: nil)
                }
            }
        } else if !headless && !captured {
            statusLabel?.stringValue = loc("正在登录（\(host)）…", "Signing in (\(host))…")
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "agentWidgetMuse",
              let body = message.body as? [String: Any],
              let type = body["type"] as? String,
              let payload = body["payload"] as? [String: Any] else { return }

        if type == "token", let tok = payload["access_token"] as? String, !tok.isEmpty {
            fetchSubscriptionWithToken(tok)
            return
        }
        if type == "auth_state" {
            let authed = (payload["authenticated"] as? Bool) ?? false
            if !authed {
                if headless {
                    writeWebState(["logged_in": false, "session_expired": true])
                    rebuildInsights()
                    NSApp.terminate(nil)
                } else {
                    statusLabel?.stringValue = loc("请在下方输入手机号或邮箱登录 Muse（登录后自动同步）", "Sign in to Muse below with your phone number or email (syncs automatically after)")
                }
            } else if !captured && !apiFetching && !triedSubFallback {
                triedSubFallback = true
                statusLabel?.stringValue = loc("登录成功，正在读取订阅额度…", "Signed in. Reading your subscription quota…")
                webView.load(URLRequest(url: Self.subURL))
            }
            return
        }
        if type == "subscription", let sub = payload["sub"] as? [String: Any],
           let summary = saveMusePayload(sub) {
            handleCaptured(summary: summary)
        }
    }

    private func toDouble(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    private func toStr(_ v: Any?) -> String { (v as? String) ?? "" }

    private func toEpoch(_ v: Any?) -> Double? {
        if let n = toDouble(v) { return n > 1e12 ? n / 1000.0 : n }
        if let s = v as? String {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = f.date(from: s) { return d.timeIntervalSince1970 }
            f.formatOptions = [.withInternetDateTime]
            return f.date(from: s)?.timeIntervalSince1970
        }
        return nil
    }

    private func saveMusePayload(_ raw: [String: Any]) -> String? {
        let sub = (raw["subscription"] as? [String: Any]) ?? raw
        let tier = (sub["tier"] as? [String: Any]) ?? [:]
        let usage = (sub["usage"] as? [String: Any]) ?? [:]
        guard !usage.isEmpty else { return nil }

        let state = toStr(usage["state"]).uppercased()
        let finalState = state.isEmpty ? "UNKNOWN" : state
        let pctUsedRaw = toDouble(usage["percent_used"] ?? usage["percentUsed"])
        let pctUsed = pctUsedRaw.map { max(0.0, min(100.0, $0)) }
        let resetEpoch = toEpoch(usage["resets_at"] ?? usage["resetsAt"])
        let quotaStatus = toStr(usage["quota_status"] ?? usage["quotaStatus"]).uppercased()
        if finalState != "UNLIMITED" && pctUsed == nil && quotaStatus.isEmpty { return nil }

        var usageObj: [String: Any] = [
            "state": finalState,
            "quota_status": quotaStatus,
            "label": toStr(sub["usage_row_label"] ?? sub["usageRowLabel"]),
            "value_label": toStr(sub["usage_row_value_label"] ?? sub["usageRowValueLabel"]),
            "footer": toStr(sub["usage_row_footer"] ?? sub["usageRowFooter"]),
        ]
        if let pctUsed { usageObj["used_percentage"] = pctUsed }
        if let resetEpoch { usageObj["resets_at"] = resetEpoch }

        let tierName = [toStr(tier["name"]), toStr(tier["tier_code"]), toStr(tier["tierCode"]),
                        toStr(sub["subscription_type"] ?? sub["subscriptionType"])].first { !$0.isEmpty } ?? "Muse"
        var museObj: [String: Any] = [
            "updated": Date().timeIntervalSince1970,
            "source": "web",
            "tier": tierName,
            "subscription_type": toStr(sub["subscription_type"] ?? sub["subscriptionType"]),
            "status_subtitle": toStr(sub["status_subtitle"] ?? sub["statusSubtitle"]),
            "usage": usageObj,
        ]
        if let bal = toDouble(sub["topup_balance"] ?? sub["topupBalance"]),
           let tot = toDouble(sub["topup_total"] ?? sub["topupTotal"]), tot > 0 {
            museObj["topup"] = [
                "balance": bal,
                "total": tot,
                "label": toStr(sub["topup_row_label"] ?? sub["topupRowLabel"]),
                "value_label": toStr(sub["topup_row_value_label"] ?? sub["topupRowValueLabel"]),
            ]
        }

        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        guard let data = try? JSONSerialization.data(withJSONObject: museObj, options: [.sortedKeys]) else { return nil }
        try? data.write(to: museFile, options: .atomic)
        writeWebState(["logged_in": true, "session_expired": false, "last_sync": Date().timeIntervalSince1970])

        if finalState == "UNLIMITED" { return loc("不限额", "Unlimited") }
        if let pctUsed { return loc("剩 \(Int((100.0 - pctUsed).rounded()))%", "\(Int((100.0 - pctUsed).rounded()))% left") }
        return quotaStatus.isEmpty ? loc("已更新", "Updated") : quotaStatus
    }
}

@main
enum HelperEntry {
    static func main() {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--account"), idx + 1 < args.count {
            let aid = args[idx + 1]
            activeAccountId = aid
            try? FileManager.default.createDirectory(at: accDataDir, withIntermediateDirectories: true)
            let dFile = accDataDir.appendingPathComponent("\(aid).json")
            let sFile = accDataDir.appendingPathComponent("\(aid)_web_state.json")
            museFile = dFile; stateFile = sFile
            wbFile = dFile; wbStateFile = sFile
            gbFile = dFile; gbStateFile = sFile
            gaFile = dFile; gaStateFile = sFile
            cursorFile = dFile; cursorStateFile = sFile
            wsFile = dFile; wsStateFile = sFile
            traeFile = dFile; traeStateFile = sFile
        }
        if let idx = args.firstIndex(of: "--store-uuid"), idx + 1 < args.count {
            activeStoreUUID = UUID(uuidString: args[idx + 1])
        }
        let app = NSApplication.shared
        let delegate: NSApplicationDelegate
        if args.contains("--orchestrator") {
            delegate = OrchestratorAppDelegate()
        } else if args.contains("--settings") {
            delegate = SettingsAppDelegate()
        } else if args.contains("--workbuddy") {
            delegate = WorkBuddyLoginApp(headless: args.contains("--refresh"))
        } else if args.contains("--grokbot") {
            delegate = GrokBotLoginApp(headless: args.contains("--refresh"))
        } else if args.contains("--geminiapp") {
            delegate = GeminiAppLoginApp(headless: args.contains("--refresh"))
        } else if args.contains("--cursor") {
            delegate = CursorLoginApp(headless: args.contains("--refresh"))
        } else if args.contains("--windsurf") {
            delegate = WindsurfLoginApp(headless: args.contains("--refresh"))
        } else if args.contains("--trae") {
            delegate = TraeLoginApp(headless: args.contains("--refresh"))
        } else {
            delegate = MuseLoginApp(headless: args.contains("--refresh"))
        }
        app.delegate = delegate
        app.run()
    }
}
