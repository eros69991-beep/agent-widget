// 设置窗口的数据模型与配置/多账号读写逻辑（从 MuseLogin.swift 原样搬出，一字未改）。
import Combine
import Foundation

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
