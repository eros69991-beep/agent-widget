import Cocoa
import SwiftUI
import WebKit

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

// ───────── 模式 2 & 3：7 家网页登录（共用 WebLoginApp + WebLoginConfig + 3 个专有钩子） ─────────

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
        } else {
            let provider = webLoginProvider(forArgs: args)
            delegate = WebLoginApp(provider: provider, headless: args.contains("--refresh"))
        }
        app.delegate = delegate
        app.run()
    }
}
