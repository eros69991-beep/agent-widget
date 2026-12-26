// 设置窗口的数据模型与配置/多账号读写逻辑。
import Combine
import Foundation
import WebKit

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
        let now = Date().timeIntervalSince1970
        museStatus = museSettingsStatus(data: readJSONFile(museFile), state: readJSONFile(stateFile), now: now)
        wbStatus = workbuddySettingsStatus(data: readJSONFile(wbFile), state: readJSONFile(wbStateFile), now: now)
        gbStatus = grokbotSettingsStatus(data: readJSONFile(gbFile), state: readJSONFile(gbStateFile), now: now)
        gaStatus = geminiAppSettingsStatus(data: readJSONFile(gaFile), state: readJSONFile(gaStateFile), now: now)
        cursorStatus = cursorSettingsStatus(data: readJSONFile(cursorFile), state: readJSONFile(cursorStateFile), now: now)
        wsStatus = windsurfSettingsStatus(data: readJSONFile(wsFile), state: readJSONFile(wsStateFile), now: now)
        traeStatus = traeSettingsStatus(data: readJSONFile(traeFile), state: readJSONFile(traeStateFile), now: now)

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
        let now = Date().timeIntervalSince1970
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
            let stateObj = kind == "web" ? readJSONFile(accDataDir.appendingPathComponent("\(id)_web_state.json")) : [:]
            let st = extraAccountStatus(data: dataObj, state: stateObj, kind: kind, now: now)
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
        saveJSON(["accounts": arr], to: accountsFile, name: "accounts.json", options: [.prettyPrinted, .sortedKeys], ownerOnly: true, logIn: dataDir)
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
            do {
                try FileManager.default.createDirectory(atPath: cdir, withIntermediateDirectories: true)
            } catch {
                let ns = error as NSError
                logProblem("save", "accounts_dir \(ns.domain) \(ns.code)", in: dataDir)
            }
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
            do {
                try FileManager.default.createDirectory(atPath: acc.configDir, withIntermediateDirectories: true)
            } catch {
                let ns = error as NSError
                logProblem("save", "accounts_dir \(ns.domain) \(ns.code)", in: dataDir)
            }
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
            do {
                try p.run()
            } catch {
                let ns = error as NSError
                logProblem("run", "osascript \(ns.domain) \(ns.code)", in: dataDir)
            }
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

        let fm = FileManager.default
        let dataURL = accDataDir.appendingPathComponent("\(acc.id).json")
        if fm.fileExists(atPath: dataURL.path) {
            do {
                try fm.removeItem(at: dataURL)
            } catch {
                debugLog("deleteExtraAccount removeData failed: \(type(of: error))")
            }
        }
        let stateURL = accDataDir.appendingPathComponent("\(acc.id)_web_state.json")
        if fm.fileExists(atPath: stateURL.path) {
            do {
                try fm.removeItem(at: stateURL)
            } catch {
                debugLog("deleteExtraAccount removeWebState failed: \(type(of: error))")
            }
        }

        if acc.kind == "web", let uuid = validWebStoreUUID(acc.storeUUID) {
            if #available(macOS 14.0, *) {
                WKWebsiteDataStore.remove(forIdentifier: uuid) { error in
                    if let error {
                        debugLog("deleteExtraAccount removeWebDataStore failed: \(type(of: error))")
                    }
                }
            }
        }

        if acc.kind == "cli" {
            if let dirURL = safeCLIAccountDir(configDir: acc.configDir, accountId: acc.id, dataDir: dataDir) {
                if fm.fileExists(atPath: dirURL.path) {
                    do {
                        try fm.trashItem(at: dirURL, resultingItemURL: nil)
                    } catch {
                        debugLog("deleteExtraAccount trashCLIDir failed: \(type(of: error))")
                    }
                }
            } else if !acc.configDir.isEmpty {
                debugLog("deleteExtraAccount skipped unsafe cliDir")
            }
        }

        if acc.provider == "muse" || acc.provider == "cursor" {
            let svc = acc.provider == "muse" ? "AgentWidget-Muse-\(acc.id)" : "AgentWidget-Cursor-\(acc.id)"
            let keyA = acc.provider == "muse" ? "access_token" : "session_token"
            deleteFromKeychain(service: svc, account: keyA)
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

        saveJSON(out, to: providersAuthFile, name: "providers_auth.json", options: [.prettyPrinted, .sortedKeys], ownerOnly: true, logIn: dataDir)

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
