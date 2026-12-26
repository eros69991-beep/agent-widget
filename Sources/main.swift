import SwiftUI
import AppKit
import Combine
import IOKit.ps

// ───────── 界面语言：系统首选语言是中文就显示中文，否则显示英文 ─────────
enum AppLang {
    static let isChinese: Bool = (Locale.preferredLanguages.first ?? "").hasPrefix("zh")
}
func loc(_ zh: String, _ en: String) -> String { AppLang.isChinese ? zh : en }

// 数据目录：采集脚本把 Claude / Gemini / Codex / insights 写到这里
let dataDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agent-widget")

struct Ring: Identifiable, Equatable {
    let id: String
    let label: String      // 短标签：5h / 7天 / 周 / 电量 / 充电中
    let fullLabel: String  // 完整名称：Claude 5h 等
    let symbol: String
    let pct: Double?       // 剩余百分比，nil = 还没有数据
    let color: Color
    let sub: String        // 相对倒计时：4时22分后 / 充电中
    let resetAt: Double?   // 精确重置 Unix 时间戳（点击详情显示具体时刻）
    var valueText: String? = nil // 可选主数值文本（如 ¥48.5 / $12.3 / 800分），为空则显示百分比
}

extension Ring: QuotaRing {}

struct ProviderGroup: Identifiable, Equatable {
    let id: String         // mac / claude / gemini / ag3p / codex
    let name: String       // Mac / Claude / AG Gemini / AG Claude/GPT / Codex
    let color: Color
    let symbol: String
    let rings: [Ring]
    let isDevice: Bool
    var accountCount: Int = 1
}

struct AccountSummary: Identifiable, Equatable {
    let id: String
    let label: String
    let primaryPct: Double?
    let secondaryPct: Double?
    let primaryLabel: String
    let secondaryLabel: String
    let valueText: String
    let resetAt: Double?
    let plan: String
    let isBest: Bool
}

struct BreakdownItem: Identifiable, Equatable {
    var id: String { label }
    let label: String
    let pct: Int
    let detail: String
}

struct DuetInsight: Equatable {
    let installed: Bool
    let state: String
    let headline: String
    let turns7d: Int
    let turns24h: Int
    let threads7d: Int
}

struct ProviderInsight: Equatable {
    let activeModel: String
    let drop1h: Double
    let drop24h: Double
    let turns7d: Int
    let turns24h: Int
    let userMsgs7d: Int
    let breakdown: [BreakdownItem]
    let models: [BreakdownItem]
    let projects: [BreakdownItem]
    let surfaces: [BreakdownItem]
    let duet: DuetInsight?
    let installed: Bool
    let authConfigured: Bool
    let usageState: String
    let quotaStatus: String
    let usageFooter: String
    let tips: [String]
    let accounts: [AccountSummary]
    let accountCount: Int
    let bestAccount: AccountSummary?
}

let clay = Color(red: 0.85, green: 0.47, blue: 0.34)          // Claude 陶土橙
let geminiBlue = Color(red: 0.30, green: 0.55, blue: 0.96)    // Gemini 蓝
let ag3pPurple = Color(red: 0.62, green: 0.45, blue: 0.98)    // Antigravity 3P（第三方模型独立桶）星云紫
let codexSilver = Color(red: 0.86, green: 0.88, blue: 0.92)   // Codex 浅银灰
let museTeal = Color(red: 0.22, green: 0.78, blue: 0.75)      // Muse 青绿
let kimiCyan = Color(red: 0.25, green: 0.72, blue: 1.00)      // Kimi 天青
let minimaxCoral = Color(red: 0.98, green: 0.42, blue: 0.52)  // MiniMax 珊瑚红
let glmIndigo = Color(red: 0.36, green: 0.50, blue: 0.98)     // 智谱 GLM 靛蓝
let deepseekBlue = Color(red: 0.30, green: 0.62, blue: 0.98)  // DeepSeek 深海蓝
let workbuddyGreen = Color(red: 0.12, green: 0.78, blue: 0.56)// WorkBuddy 腾讯翠绿
let grokGold = Color(red: 0.95, green: 0.62, blue: 0.25)      // GrokBot 熔岩琥珀
let geminiAppOrchid = Color(red: 0.86, green: 0.50, blue: 0.86) // Gemini App（网页 / 桌面）兰紫
let cursorTint = Color(red: 0.56, green: 0.72, blue: 1.00)    // Cursor 冰川蓝紫
let windsurfAqua = Color(red: 0.08, green: 0.80, blue: 0.72)  // Windsurf 海蓝青
let traeCoral = Color(red: 0.99, green: 0.34, blue: 0.44)     // Trae 跃动珊瑚红
let siliconPurple = Color(red: 0.58, green: 0.44, blue: 0.98) // 硅基流动 科技紫
let copilotMint = Color(red: 0.45, green: 0.86, blue: 0.68)   // GitHub Copilot 薄荷绿
let openrouterAmber = Color(red: 0.96, green: 0.68, blue: 0.24)// OpenRouter 琥珀金
let codeSymbol = "chevron.left.forwardslash.chevron.right"
let museSymbol = "wand.and.stars"
let appleGreen = Color(red: 0.19, green: 0.82, blue: 0.35)
let lowRed = Color(red: 1.0, green: 0.27, blue: 0.23)

func openMuseLoginWindow() {
    controller()?.openHelper(args: [])
}

func openWorkBuddyLoginWindow() {
    controller()?.openHelper(args: ["--workbuddy"])
}

func openGrokBotLoginWindow() {
    controller()?.openHelper(args: ["--grokbot"])
}

func openGeminiAppLoginWindow() {
    controller()?.openHelper(args: ["--geminiapp"])
}

func openCursorLoginWindow() {
    controller()?.openHelper(args: ["--cursor"])
}

func openWindsurfLoginWindow() {
    controller()?.openHelper(args: ["--windsurf"])
}

func openTraeLoginWindow() {
    controller()?.openHelper(args: ["--trae"])
}

func openProvidersManager() {
    controller()?.openHelper(args: ["--settings"])
}

func openOrchestratorWindow() {
    controller()?.popover.performClose(nil)
    controller()?.openHelper(args: ["--orchestrator"])
}

func formatMoney(_ amount: Double, currency: String) -> String {
    let sym = currency.uppercased() == "CNY" ? "¥" : "$"
    if amount >= 100 { return "\(sym)\(Int(amount.rounded()))" }
    return String(format: "%@%.1f", sym, amount)
}

enum Mode: String { case desktop, island, menubar }
enum LayoutStyle: String { case grouped, compact }

func formatExactReset(_ epoch: Double?) -> String {
    guard let epoch else { return loc("暂无重置时间", "No reset time yet") }
    let date = Date(timeIntervalSince1970: epoch)
    if date.timeIntervalSinceNow <= 0 { return loc("已重置", "Reset") }
    let cal = Calendar.current
    let tf = DateFormatter()
    tf.locale = Locale(identifier: AppLang.isChinese ? "zh_CN" : "en_US")
    if cal.isDateInToday(date) {
        tf.dateFormat = loc("今天 HH:mm", "'Today' h:mm a")
    } else if cal.isDateInTomorrow(date) {
        tf.dateFormat = loc("明天 HH:mm", "'Tomorrow' h:mm a")
    } else {
        tf.dateFormat = loc("M月d日 HH:mm", "MMM d, h:mm a")
    }
    return tf.string(from: date)
}

/// 详情里的重置时间，括号里是倒计时；数字太旧时，括号里是多久前更新的
func resetLine(_ r: Ring) -> String {
    let time = formatExactReset(r.resetAt)
    if r.sub.isEmpty { return time }
    if AppLang.isChinese { return "\(time)（\(r.sub)）" }
    let isAhead = (r.resetAt ?? 0) > Date().timeIntervalSince1970
    return isAhead ? "\(time) (in \(r.sub))" : "\(time) (\(r.sub))"
}

final class WidgetModel: ObservableObject {
    @Published var groups: [ProviderGroup] = []
    @Published var rings: [Ring] = []
    @Published var insights: [String: ProviderInsight] = [:]
    @Published var mode: Mode = .desktop
    @Published var layout: LayoutStyle = .grouped
    private var uiTimer: Timer?
    private var fetchTimer: Timer?
    private var fetching = false
    private var openedWhileFetching = false

    // 菜单栏和灵动岛显示的那一个
    var primary: Ring? { ringInMenuBar(rings) }

    // ── 长按圆环拖动调整顺序（灵动岛 / 菜单栏弹窗共用） ──
    @Published var reorderingId: String? = nil
    var suppressTap = false
    private var reorderRectsAtSwap: [String: CGRect]? = nil

    func beginReorder(_ id: String) {
        guard reorderingId == nil, let g = groups.first(where: { $0.id == id }), !g.isDevice else { return }
        suppressTap = true
        reorderRectsAtSwap = nil
        withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { reorderingId = id }
    }

    /// p 和 rects 都是 "board" 坐标系；指针进入另一家的圆环区域就和它换位
    func reorderDrag(at p: CGPoint, rects: [String: CGRect]) {
        guard let id = reorderingId else { return }
        if let snap = reorderRectsAtSwap {
            if snap == rects { return }      // 上一次换位后的布局还没刷新，先不动，避免来回抖
            reorderRectsAtSwap = nil
        }
        guard let tid = rects.first(where: { $0.key != id && $0.value.insetBy(dx: 4, dy: 4).contains(p) })?.key,
              let from = groups.firstIndex(where: { $0.id == id }),
              let to = groups.firstIndex(where: { $0.id == tid }),
              !groups[to].isDevice else { return }
        var g = groups
        let item = g.remove(at: from)
        g.insert(item, at: to)
        reorderRectsAtSwap = rects
        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
            groups = g
            rings = g.flatMap { $0.rings }
        }
    }

    func endReorder() {
        guard reorderingId != nil else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { reorderingId = nil }
        reorderRectsAtSwap = nil
        saveOrder()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.suppressTap = false }
    }

    /// 把当前顺序写进 config.json 的 order（只管先后，不影响显示哪些平台；show 列表不动）
    func saveOrder() {
        var cfg = readJSON("config.json") ?? [:]
        let prev = ((cfg["order"] as? [String]) ?? []).map { $0.lowercased() }
        var order = groups.filter { !$0.isDevice }.map { $0.id }
        for k in prev where !order.contains(k) { order.append(k) }   // 暂时没显示的平台保留原来的相对位置
        cfg["order"] = order
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: cfg, options: [.prettyPrinted]) {
            try? d.write(to: dataDir.appendingPathComponent("config.json"), options: .atomic)
        }
    }

    init() {
        reload()
        runFetcher()
        uiTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.reload() }
        fetchTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.runFetcher() }
    }

    /// opened：用户刚点开灵动岛或菜单栏。Claude 平时很少查，靠这个在用户要看的时候马上查
    func runFetcher(force: Bool = false, opened: Bool = false) {
        let script = dataDir.appendingPathComponent("fetcher.py").path
        if fetching, opened { openedWhileFetching = true }   // 正在查就排队，不然这次点开等于没查
        guard !fetching, FileManager.default.fileExists(atPath: script) else { return }
        fetching = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            p.environment = ProcessInfo.processInfo.environment.merging(["AGENT_WIDGET_LANG": AppLang.isChinese ? "zh" : "en"]) { $1 }
            p.arguments = [script] + (force ? ["--force"] : opened ? ["--opened"] : [])
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
            p.waitUntilExit()
            DispatchQueue.main.async {
                guard let self else { return }
                self.fetching = false
                self.reload()
                if self.openedWhileFetching {
                    self.openedWhileFetching = false
                    self.runFetcher(opened: true)
                }
            }
        }
    }

    private func readJSON(_ name: String) -> [String: Any]? {
        let url = dataDir.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private func battery() -> (Double?, Bool) {
        guard let snap = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snap)?.takeRetainedValue() as? [CFTypeRef] else { return (nil, false) }
        for ps in list {
            guard let info = IOPSGetPowerSourceDescription(snap, ps)?.takeUnretainedValue() as? [String: Any],
                  let cur = info[kIOPSCurrentCapacityKey] as? Double,
                  let max = info[kIOPSMaxCapacityKey] as? Double, max > 0 else { continue }
            let charging = (info[kIOPSIsChargingKey] as? Bool) ?? false
            let ac = (info[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            return (cur / max * 100, charging || ac)
        }
        return (nil, false)
    }

    private func countdown(_ t: Double?) -> String {
        guard let t else { return "" }
        let s = Int(t - Date().timeIntervalSince1970)
        if s <= 0 { return loc("已重置", "Reset") }
        let h = s / 3600, m = (s % 3600) / 60
        if h >= 24 { return loc("\(h / 24)天\(h % 24)时后", "\(h / 24)d \(h % 24)h") }
        if h > 0 { return loc("\(h)时\(m)分后", "\(h)h \(m)m") }
        return loc("\(m)分后", "\(m)m")
    }

    private func updatedAgo(_ t: Double?) -> String {
        guard let t else { return "" }
        let m = max(0, Int(Date().timeIntervalSince1970 - t)) / 60
        if m >= 48 * 60 { return loc("\(m / 1440)天前更新", "\(m / 1440)d ago") }
        if m >= 60 { return loc("\(m / 60)小时前更新", "\(m / 60)h ago") }
        return loc("\(m)分钟前更新", "\(m)m ago")
    }

    /// 一个窗口的圆环显示什么：剩余百分比和下面的小字。太久没查到新数字时，百分比是 nil，小字写多久前更新的
    private func windowDisplay(used: Double, reset: Double?, updated: Double?) -> (pct: Double?, sub: String) {
        let pct = remainingPercent(used: used, resetAt: reset, updated: updated, now: Date().timeIntervalSince1970)
        return (pct, pct == nil ? updatedAgo(updated) : countdown(reset))
    }

    private func num(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let s = v as? String { return Double(s) }
        return nil
    }

    private func parseDate(_ s: String) -> Double? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d.timeIntervalSince1970 }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)?.timeIntervalSince1970
    }

    private func claudeRing(_ key: String, label: String) -> Ring {
        let full = "Claude \(label)"
        guard let d = readJSON("claude.json"),
              let w = d[key] as? [String: Any],
              let used = num(w["used_percentage"]) else {
            return Ring(id: "c-\(key)", label: label, fullLabel: full, symbol: "asterisk", pct: nil, color: clay, sub: "", resetAt: nil)
        }
        let reset = num(w["resets_at"])
        let shown = windowDisplay(used: used, reset: reset, updated: num(d["updated"]))
        return Ring(id: "c-\(key)", label: label, fullLabel: full, symbol: "asterisk", pct: shown.pct, color: clay, sub: shown.sub, resetAt: reset)
    }

    /// Antigravity 本地配额拆成两组：prefix = "gemini" (Gemini 独立桶) 与 prefix = "3p" (Antigravity 第三方模型独立桶)
    private func agBucketRing(prefix: String, match: [String], label: String, fullPrefix: String, id: String, symbol: String, color: Color) -> Ring? {
        guard let d = readJSON("gemini.json"),
              let quota = d["quota"] as? [String: [String: Any]] else { return nil }
        let keys = quota.keys.sorted()
        guard let key = keys.first(where: { k in
            let l = k.lowercased()
            return l.contains(prefix) && match.contains { l.contains($0) }
        }), let b = quota[key] else { return nil }

        let pct = num(b["remaining_fraction"]).map { $0 * 100 }
        var reset: Double? = num(b["reset_epoch"])
        if reset == nil, let s = b["reset_time"] as? String { reset = parseDate(s) }
        if reset == nil, let sec = num(b["reset_in_seconds"]), let upd = num(d["updated"]) { reset = upd + sec }
        if let r = reset, Date().timeIntervalSince1970 > r { reset = nil }
        return Ring(id: id, label: label, fullLabel: "\(fullPrefix) \(label)", symbol: symbol, pct: pct, color: color, sub: countdown(reset), resetAt: reset)
    }

    private func codexRing(_ key: String, label: String) -> Ring? {
        guard let d = readJSON("codex.json"),
              let w = d[key] as? [String: Any],
              let used = num(w["used_percentage"]) else { return nil }
        let reset = num(w["resets_at"])
        let shown = windowDisplay(used: used, reset: reset, updated: num(d["updated"]))
        return Ring(id: "x-\(key)", label: label, fullLabel: "Codex \(label)", symbol: codeSymbol, pct: shown.pct, color: codexSilver, sub: shown.sub, resetAt: reset)
    }

    private func museRings(insight: ProviderInsight?) -> ([Ring], Bool) {
        var list: [Ring] = []
        if let d = readJSON("muse.json"), let u = d["usage"] as? [String: Any] {
            let state = ((u["state"] as? String) ?? "").uppercased()
            let reset = num(u["resets_at"])
            if state == "UNLIMITED" {
                list.append(Ring(id: "m-main", label: loc("无限", "Unlimited"), fullLabel: loc("Muse 额度", "Muse Quota"), symbol: museSymbol,
                                 pct: 100.0, color: museTeal, sub: loc("不限额", "Unlimited"), resetAt: reset))
            } else if let used = num(u["used_percentage"]) {
                let shown = windowDisplay(used: used, reset: reset, updated: num(d["updated"]))
                list.append(Ring(id: "m-main", label: loc("额度", "Quota"), fullLabel: loc("Muse 额度", "Muse Quota"), symbol: museSymbol,
                                 pct: shown.pct, color: museTeal, sub: shown.sub, resetAt: reset))
            }
            if let top = d["topup"] as? [String: Any],
               let tot = num(top["total"]), tot > 0,
               let bal = num(top["balance"]) {
                let pct = max(0, min(100, bal / tot * 100))
                let sub = (top["value_label"] as? String) ?? ""
                list.append(Ring(id: "m-topup", label: loc("加量", "Top-up"), fullLabel: loc("Muse 加量包", "Muse Top-up"), symbol: "bolt.circle",
                                 pct: pct, color: museTeal, sub: sub, resetAt: nil))
            }
        }
        if !list.isEmpty {
            return (list, true)
        }
        let turns = insight?.turns7d ?? 0
        let label = (insight?.authConfigured == true) ? loc("待同步", "Syncing") : loc("未登录", "Not signed in")
        let sub = turns > 0 ? loc("\(turns)条/7天", "\(turns) msgs/7d") : loc("点此登录", "Sign in")
        return ([Ring(id: "m-main", label: label, fullLabel: "Muse", symbol: museSymbol,
                      pct: nil, color: museTeal, sub: sub, resetAt: nil)], false)
    }

    private func windowRing(file: String, key: String, id: String, label: String, full: String, symbol: String, color: Color) -> Ring? {
        guard let d = readJSON(file), let w = d[key] as? [String: Any], let used = num(w["used_percentage"]) else { return nil }
        let reset = num(w["resets_at"])
        let shown = windowDisplay(used: used, reset: reset, updated: num(d["updated"]))
        var sub = shown.sub
        if sub.isEmpty, let rem = num(w["remaining_count"]), let tot = num(w["total_count"]), tot > 0 {
            sub = loc("剩\(Int(rem))/\(Int(tot))", "\(Int(rem))/\(Int(tot)) left")
        }
        return Ring(id: id, label: label, fullLabel: full, symbol: symbol, pct: shown.pct, color: color, sub: sub, resetAt: reset)
    }

    private func kimiRings() -> [Ring] {
        guard let d = readJSON("kimi.json") else { return [] }
        if (d["mode"] as? String) == "balance", let bal = num(d["balance"]) {
            let cur = (d["currency"] as? String) ?? "CNY"
            let pct = num(d["remaining_pct"]) ?? 100.0
            return [Ring(id: "k-bal", label: loc("余额", "Balance"), fullLabel: loc("Kimi 余额", "Kimi Balance"), symbol: "moon.stars.fill",
                         pct: pct, color: kimiCyan, sub: "Moonshot", resetAt: nil, valueText: formatMoney(bal, currency: cur))]
        }
        return [
            windowRing(file: "kimi.json", key: "five_hour", id: "k-5h", label: "5h", full: "Kimi 5h", symbol: "moon.stars.fill", color: kimiCyan),
            windowRing(file: "kimi.json", key: "weekly", id: "k-w", label: loc("周", "Week"), full: loc("Kimi 周", "Kimi Weekly"), symbol: "moon.stars.fill", color: kimiCyan),
        ].compactMap { $0 }
    }

    private func minimaxRings() -> [Ring] {
        [
            windowRing(file: "minimax.json", key: "five_hour", id: "mm-5h", label: "5h", full: "MiniMax 5h", symbol: "waveform.circle.fill", color: minimaxCoral),
            windowRing(file: "minimax.json", key: "weekly", id: "mm-w", label: loc("周", "Week"), full: loc("MiniMax 周", "MiniMax Weekly"), symbol: "waveform.circle.fill", color: minimaxCoral),
        ].compactMap { $0 }
    }

    private func glmRings() -> [Ring] {
        var list: [Ring] = []
        if let r5 = windowRing(file: "glm.json", key: "five_hour", id: "glm-5h", label: "5h", full: loc("智谱 GLM 5h", "Zhipu GLM 5h"), symbol: "cube.fill", color: glmIndigo) {
            list.append(r5)
        }
        if let d = readJSON("glm.json"), let sec = d["secondary"] as? [String: Any],
           let lbl = (sec["label"] as? String) ?? loc("周期", "Cycle") as String?,
           let r2 = windowRing(file: "glm.json", key: "secondary", id: "glm-sec", label: lbl, full: loc("智谱 GLM \(lbl)", "Zhipu GLM \(lbl)"), symbol: "cube.fill", color: glmIndigo) {
            list.append(r2)
        }
        return list
    }

    private func deepseekRings() -> [Ring] {
        guard let d = readJSON("deepseek.json"), let bal = num(d["balance"]) else { return [] }
        let cur = (d["currency"] as? String) ?? "CNY"
        let pct = num(d["remaining_pct"]) ?? (bal > 0 ? 100.0 : 0.0)
        return [Ring(id: "ds-bal", label: loc("余额", "Balance"), fullLabel: loc("DeepSeek 余额", "DeepSeek Balance"), symbol: "magnifyingglass.circle.fill",
                     pct: pct, color: deepseekBlue, sub: loc("API 余额", "API Balance"), resetAt: nil, valueText: formatMoney(bal, currency: cur))]
    }

    private func workbuddyRings() -> [Ring] {
        guard let d = readJSON("workbuddy.json") else { return [] }
        let rem = num(d["remaining_credits"])
        let tot = num(d["total_credits"])
        let pct = num(d["remaining_pct"])
        let reset = num(d["resets_at"])
        guard rem != nil || pct != nil else { return [] }
        let finalPct = pct ?? ((rem != nil && tot != nil && tot! > 0) ? max(0, min(100, rem! / tot! * 100.0)) : nil)
        let vt: String? = (finalPct == nil && rem != nil) ? loc("\(Int(rem!.rounded()))分", "\(Int(rem!.rounded())) cr") : nil
        var sub = countdown(reset)
        if sub.isEmpty, let r = rem {
            if let t = tot, t > 0 { sub = loc("剩\(Int(r))/\(Int(t))", "\(Int(r))/\(Int(t)) left") } else { sub = loc("剩\(Int(r))分", "\(Int(r)) cr left") }
        }
        return [Ring(id: "wb-main", label: loc("积分", "Credits"), fullLabel: loc("WorkBuddy 积分", "WorkBuddy Credits"), symbol: "briefcase.fill",
                     pct: finalPct ?? 100.0, color: workbuddyGreen, sub: sub, resetAt: reset, valueText: vt)]
    }

    private func geminiAppRings() -> [Ring] {
        [
            windowRing(file: "geminiapp.json", key: "five_hour", id: "ga-5h", label: "5h", full: "Gemini App 5h", symbol: "text.bubble.fill", color: geminiAppOrchid),
            windowRing(file: "geminiapp.json", key: "weekly", id: "ga-week", label: loc("周", "Week"), full: loc("Gemini App 周", "Gemini App Weekly"), symbol: "text.bubble.fill", color: geminiAppOrchid),
        ].compactMap { $0 }
    }

    private func grokbotRings() -> [Ring] {
        guard let d = readJSON("grokbot.json") else { return [] }
        var list: [Ring] = []
        if let w = windowRing(file: "grokbot.json", key: "weekly", id: "gb-week", label: loc("周池", "Weekly"), full: loc("GrokBot 周额度池", "GrokBot Weekly Pool"), symbol: "atom", color: grokGold) {
            list.append(w)
        } else if let pct = num(d["remaining_pct"]), num(d["balance"]) == nil {
            let reset = num(d["resets_at"])
            list.append(Ring(id: "gb-week", label: loc("周池", "Weekly"), fullLabel: loc("GrokBot 周额度池", "GrokBot Weekly Pool"), symbol: "atom",
                             pct: pct, color: grokGold, sub: countdown(reset), resetAt: reset))
        }
        if let bal = num(d["balance"]) {
            let cur = (d["currency"] as? String) ?? "USD"
            let pct = num(d["remaining_pct"]) ?? (bal > 0 ? 100.0 : 0.0)
            list.append(Ring(id: "gb-bal", label: list.isEmpty ? loc("余额", "Balance") : loc("加量", "Top-up"), fullLabel: loc("GrokBot 余额", "GrokBot Balance"), symbol: "atom",
                             pct: pct, color: grokGold, sub: "Additional", resetAt: nil, valueText: formatMoney(bal, currency: cur)))
        }
        return list
    }

    private func cursorRings() -> [Ring] {
        guard let d = readJSON("cursor.json") else { return [] }
        var list: [Ring] = []
        let isUnlim = (d["is_unlimited"] as? Bool) == true
        if let m = d["monthly"] as? [String: Any] {
            let reset = num(m["resets_at"]) ?? num(d["resets_at"])
            if isUnlim {
                list.append(Ring(id: "cur-plan", label: loc("套餐", "Plan"), fullLabel: loc("Cursor 套餐额度", "Cursor Plan"), symbol: "cursorarrow.rays",
                                 pct: 100.0, color: cursorTint, sub: countdown(reset), resetAt: reset, valueText: loc("不限", "∞")))
            } else if let used = num(m["used_percentage"]) {
                let shown = windowDisplay(used: used, reset: reset, updated: num(d["updated"]))
                list.append(Ring(id: "cur-plan", label: loc("月额", "Monthly"), fullLabel: loc("Cursor 套餐额度", "Cursor Plan"), symbol: "cursorarrow.rays",
                                 pct: shown.pct, color: cursorTint, sub: shown.sub, resetAt: reset))
            }
        } else if let pct = num(d["remaining_pct"]) {
            let reset = num(d["resets_at"])
            list.append(Ring(id: "cur-plan", label: loc("月额", "Monthly"), fullLabel: loc("Cursor 套餐额度", "Cursor Plan"), symbol: "cursorarrow.rays",
                             pct: pct, color: cursorTint, sub: countdown(reset), resetAt: reset))
        }
        if let od = d["on_demand"] as? [String: Any], (od["enabled"] as? Bool) == true,
           let usedU = num(od["used_usd"]) {
            if let limU = num(od["limit_usd"]), limU > 0 {
                let remU = num(od["remaining_usd"]) ?? max(0, limU - usedU)
                let pct = max(0, min(100, (1.0 - usedU / limU) * 100.0))
                list.append(Ring(id: "cur-od", label: loc("按量", "On-Demand"), fullLabel: "Cursor On-Demand", symbol: "cursorarrow.rays",
                                 pct: pct, color: cursorTint, sub: String(format: loc("已用$%.0f", "$%.0f used"), usedU), resetAt: nil,
                                 valueText: formatMoney(remU, currency: "USD")))
            } else if usedU > 0 {
                list.append(Ring(id: "cur-od", label: loc("按量", "On-Demand"), fullLabel: "Cursor On-Demand", symbol: "cursorarrow.rays",
                                 pct: 100.0, color: cursorTint, sub: loc("已用", "Used"), resetAt: nil,
                                 valueText: formatMoney(usedU, currency: "USD")))
            }
        }
        return list
    }

    private func windsurfRings() -> [Ring] {
        guard let d = readJSON("windsurf.json") else { return [] }
        var list: [Ring] = []
        if let day = windowRing(file: "windsurf.json", key: "daily", id: "ws-day", label: loc("日额", "Daily"), full: loc("Windsurf 日额度", "Windsurf Daily"), symbol: "wind", color: windsurfAqua) {
            list.append(day)
        }
        if let wk = windowRing(file: "windsurf.json", key: "weekly", id: "ws-week", label: loc("周额", "Weekly"), full: loc("Windsurf 周额度", "Windsurf Weekly"), symbol: "wind", color: windsurfAqua) {
            list.append(wk)
        }
        if list.isEmpty, let pct = num(d["remaining_pct"]) {
            let reset = num(d["resets_at"])
            list.append(Ring(id: "ws-main", label: loc("额度", "Quota"), fullLabel: loc("Windsurf 额度", "Windsurf Quota"), symbol: "wind",
                             pct: pct, color: windsurfAqua, sub: countdown(reset), resetAt: reset))
        }
        if let bal = num(d["balance"]), bal > 0 {
            list.append(Ring(id: "ws-bal", label: loc("加量", "Top-up"), fullLabel: loc("Windsurf 余额", "Windsurf Balance"), symbol: "wind",
                             pct: 100.0, color: windsurfAqua, sub: "Extra", resetAt: nil,
                             valueText: formatMoney(bal, currency: "USD")))
        }
        return list
    }

    private func traeRings() -> [Ring] {
        guard let d = readJSON("trae.json") else { return [] }
        var list: [Ring] = []
        if let m = windowRing(file: "trae.json", key: "monthly", id: "tr-month", label: loc("月额", "Monthly"), full: loc("Trae 月度额度", "Trae Monthly"), symbol: "bolt.horizontal.fill", color: traeCoral) {
            list.append(m)
        } else if let rem = num(d["remaining_requests"]) {
            let tot = num(d["total_requests"])
            let pct = num(d["remaining_pct"]) ?? ((tot != nil && tot! > 0) ? max(0, min(100, rem / tot! * 100)) : 100)
            let reset = num(d["resets_at"])
            let sub = reset != nil ? countdown(reset) : (tot != nil ? "/\(Int(tot!))" : loc("快请", "Fast"))
            list.append(Ring(id: "tr-req", label: loc("快请", "Fast"), fullLabel: "Trae Fast Requests", symbol: "bolt.horizontal.fill",
                             pct: pct, color: traeCoral, sub: sub, resetAt: reset, valueText: "\(Int(rem.rounded()))"))
        } else if let pct = num(d["remaining_pct"]) {
            let reset = num(d["resets_at"])
            list.append(Ring(id: "tr-main", label: loc("月额", "Monthly"), fullLabel: loc("Trae 月度额度", "Trae Monthly"), symbol: "bolt.horizontal.fill",
                             pct: pct, color: traeCoral, sub: countdown(reset), resetAt: reset))
        }
        if let bal = num(d["balance"]) {
            let cur = (d["currency"] as? String) ?? "USD"
            let pct = num(d["remaining_pct"]) ?? (bal > 0 ? 100.0 : 0.0)
            list.append(Ring(id: "tr-bal", label: list.isEmpty ? loc("余额", "Balance") : loc("额度", "Quota"), fullLabel: loc("Trae 余额", "Trae Balance"), symbol: "bolt.horizontal.fill",
                             pct: pct, color: traeCoral, sub: loc("月余额", "Monthly balance"), resetAt: num(d["resets_at"]),
                             valueText: formatMoney(bal, currency: cur)))
        }
        return list
    }

    private func siliconflowRings() -> [Ring] {
        guard let d = readJSON("siliconflow.json"), let bal = num(d["balance"]) else { return [] }
        let cur = (d["currency"] as? String) ?? "CNY"
        let pct = num(d["remaining_pct"]) ?? (bal > 0 ? 100.0 : 0.0)
        return [Ring(id: "sf-bal", label: loc("余额", "Balance"), fullLabel: loc("硅基流动余额", "SiliconFlow Balance"), symbol: "cpu.fill",
                     pct: pct, color: siliconPurple, sub: loc("余额", "Balance"), resetAt: nil,
                     valueText: formatMoney(bal, currency: cur))]
    }

    private func copilotRings() -> [Ring] {
        [
            windowRing(file: "copilot.json", key: "premium", id: "cp-prem", label: loc("高级", "Premium"), full: loc("Copilot 高级请求", "Copilot Premium Requests"), symbol: "cpu", color: copilotMint),
            windowRing(file: "copilot.json", key: "chat", id: "cp-chat", label: loc("对话", "Chat"), full: loc("Copilot 对话", "Copilot Chat"), symbol: "cpu", color: copilotMint),
        ].compactMap { $0 }
    }

    private func openrouterRings() -> [Ring] {
        guard let d = readJSON("openrouter.json"), let bal = num(d["balance"]) else { return [] }
        let pct = num(d["remaining_pct"]) ?? 100.0
        return [Ring(id: "or-bal", label: loc("余额", "Balance"), fullLabel: loc("OpenRouter 余额", "OpenRouter Balance"), symbol: "arrow.triangle.branch",
                     pct: pct, color: openrouterAmber, sub: "Credits", resetAt: nil, valueText: formatMoney(bal, currency: "USD"))]
    }

    private func loadInsights() -> [String: ProviderInsight] {
        guard let root = readJSON("insights.json"),
              let provs = root["providers"] as? [String: [String: Any]] else { return [:] }
        func parseItems(_ arr: Any?) -> [BreakdownItem] {
            guard let list = arr as? [[String: Any]] else { return [] }
            return list.compactMap { o in
                guard let label = o["label"] as? String else { return nil }
                let pct = Int((num(o["pct"]) ?? 0).rounded())
                let detail = (o["detail"] as? String) ?? ""
                return BreakdownItem(label: label, pct: pct, detail: detail)
            }
        }
        var out: [String: ProviderInsight] = [:]
        for (k, v) in provs {
            var duetObj: DuetInsight? = nil
            if let dm = v["duet"] as? [String: Any] {
                duetObj = DuetInsight(
                    installed: (dm["installed"] as? Bool) ?? false,
                    state: (dm["state"] as? String) ?? "off",
                    headline: (dm["headline"] as? String) ?? "",
                    turns7d: Int(num(dm["turns_7d"]) ?? 0),
                    turns24h: Int(num(dm["turns_24h"]) ?? 0),
                    threads7d: Int(num(dm["threads_7d"]) ?? 0)
                )
            }
            func parseAcc(_ obj: [String: Any]) -> AccountSummary? {
                guard let aid = obj["id"] as? String else { return nil }
                return AccountSummary(
                    id: aid,
                    label: (obj["label"] as? String) ?? aid,
                    primaryPct: num(obj["primary_pct"]),
                    secondaryPct: num(obj["secondary_pct"]),
                    primaryLabel: (obj["primary_label"] as? String) ?? loc("额度", "Quota"),
                    secondaryLabel: (obj["secondary_label"] as? String) ?? "",
                    valueText: (obj["value_text"] as? String) ?? "",
                    resetAt: num(obj["reset_at"]),
                    plan: (obj["plan"] as? String) ?? "",
                    isBest: (obj["is_best"] as? Bool) ?? false
                )
            }
            let accList = ((v["accounts"] as? [[String: Any]]) ?? []).compactMap(parseAcc)
            let bestAcc = (v["best_account"] as? [String: Any]).flatMap(parseAcc)
            let accCnt = Int(num(v["account_count"]) ?? Double(max(1, accList.filter { $0.primaryPct != nil || $0.secondaryPct != nil }.count)))
            out[k] = ProviderInsight(
                activeModel: (v["active_model"] as? String) ?? "",
                drop1h: num(v["drop_1h"]) ?? 0,
                drop24h: num(v["drop_24h"]) ?? 0,
                turns7d: Int(num(v["turns_7d"]) ?? 0),
                turns24h: Int(num(v["turns_24h"]) ?? 0),
                userMsgs7d: Int(num(v["user_msgs_7d"]) ?? 0),
                breakdown: parseItems(v["breakdown"]),
                models: parseItems(v["models"]),
                projects: parseItems(v["projects"]),
                surfaces: parseItems(v["surfaces"]),
                duet: duetObj,
                installed: (v["installed"] as? Bool) ?? false,
                authConfigured: (v["auth_configured"] as? Bool) ?? false,
                usageState: (v["usage_state"] as? String) ?? "",
                quotaStatus: (v["quota_status"] as? String) ?? "",
                usageFooter: (v["usage_footer"] as? String) ?? "",
                tips: (v["tips"] as? [String]) ?? [],
                accounts: accList,
                accountCount: accCnt,
                bestAccount: bestAcc
            )
        }
        return out
    }

    func reload() {
        let loadedInsights = loadInsights()
        let (bat, onAC) = battery()
        let macRing = Ring(id: "mac", label: onAC ? loc("充电中", "Charging") : loc("电量", "Battery"), fullLabel: loc("Mac 电量", "Mac Battery"),
                           symbol: onAC ? "bolt.fill" : "laptopcomputer", pct: bat, color: appleGreen, sub: "", resetAt: nil)
        let macGroup = ProviderGroup(id: "mac", name: "Mac", color: appleGreen,
                                     symbol: macRing.symbol, rings: [macRing], isDevice: true)

        let claudeRings = ringsToDraw([claudeRing("five_hour", label: "5h"), claudeRing("seven_day", label: loc("7天", "7d"))])

        let gem5 = agBucketRing(prefix: "gemini", match: ["5h", "five"], label: "5h", fullPrefix: "AG Gemini", id: "g-5h", symbol: "sparkle", color: geminiBlue)
            ?? Ring(id: "g-5h", label: "5h", fullLabel: "AG Gemini 5h", symbol: "sparkle", pct: nil, color: geminiBlue, sub: "", resetAt: nil)
        let gemW = agBucketRing(prefix: "gemini", match: ["week", "7d"], label: loc("周", "Week"), fullPrefix: "AG Gemini", id: "g-week", symbol: "sparkle", color: geminiBlue)
            ?? Ring(id: "g-week", label: loc("周", "Week"), fullLabel: loc("AG Gemini 周", "AG Gemini Weekly"), symbol: "sparkle", pct: nil, color: geminiBlue, sub: "", resetAt: nil)
        let geminiRings = [gem5, gemW]

        let ag3pReal = [
            agBucketRing(prefix: "3p", match: ["5h", "five"], label: "5h", fullPrefix: "AG Claude/GPT", id: "a3-5h", symbol: "sparkles", color: ag3pPurple),
            agBucketRing(prefix: "3p", match: ["week", "7d"], label: loc("周", "Week"), fullPrefix: "AG Claude/GPT", id: "a3-week", symbol: "sparkles", color: ag3pPurple),
        ].compactMap { $0 }
        let ag3pRings = ag3pReal.isEmpty
            ? [Ring(id: "a3-5h", label: "5h", fullLabel: "AG Claude/GPT 5h", symbol: "sparkles", pct: nil, color: ag3pPurple, sub: "", resetAt: nil),
               Ring(id: "a3-week", label: loc("周", "Week"), fullLabel: loc("AG Claude/GPT 周", "AG Claude/GPT Weekly"), symbol: "sparkles", pct: nil, color: ag3pPurple, sub: "", resetAt: nil)]
            : ag3pReal

        let codexReal = [codexRing("five_hour", label: "5h"), codexRing("weekly", label: loc("周", "Week"))].compactMap { $0 }
        let codexRings = codexReal.isEmpty
            ? [Ring(id: "x-five_hour", label: "5h", fullLabel: "Codex 5h", symbol: codeSymbol, pct: nil, color: codexSilver, sub: "", resetAt: nil),
               Ring(id: "x-weekly", label: loc("周", "Week"), fullLabel: loc("Codex 周", "Codex Weekly"), symbol: codeSymbol, pct: nil, color: codexSilver, sub: "", resetAt: nil)]
            : codexReal

        let museIns = loadedInsights["muse"]
        let (museRingList, museHasQuota) = museRings(insight: museIns)

        let kimiList = kimiRings()
        let minimaxList = minimaxRings()
        let glmList = glmRings()
        let deepseekList = deepseekRings()
        let workbuddyList = workbuddyRings()
        let grokbotList = grokbotRings()
        let geminiAppList = geminiAppRings()
        let cursorList = cursorRings()
        let windsurfList = windsurfRings()
        let traeList = traeRings()
        let siliconflowList = siliconflowRings()
        let copilotList = copilotRings()
        let openrouterList = openrouterRings()

        var providerGroups: [String: ProviderGroup] = [
            "claude":     ProviderGroup(id: "claude",     name: "Claude",     color: clay,            symbol: "asterisk",                   rings: claudeRings,   isDevice: false),
            "gemini":     ProviderGroup(id: "gemini",     name: "AG Gemini",     color: geminiBlue,      symbol: "sparkle",                    rings: geminiRings,   isDevice: false),
            "geminiapp":  ProviderGroup(id: "geminiapp",  name: "Gemini App", color: geminiAppOrchid, symbol: "text.bubble.fill",           rings: geminiAppList, isDevice: false),
            "ag3p":       ProviderGroup(id: "ag3p",       name: "AG Claude/GPT",      color: ag3pPurple,      symbol: "sparkles",                   rings: ag3pRings,     isDevice: false),
            "codex":      ProviderGroup(id: "codex",      name: "Codex",      color: codexSilver,     symbol: codeSymbol,                   rings: codexRings,    isDevice: false),
            "muse":       ProviderGroup(id: "muse",       name: "Muse",       color: museTeal,        symbol: museSymbol,                   rings: museRingList,  isDevice: false),
            "cursor":      ProviderGroup(id: "cursor",      name: "Cursor",     color: cursorTint,      symbol: "cursorarrow.rays",           rings: cursorList,      isDevice: false),
            "windsurf":    ProviderGroup(id: "windsurf",    name: "Windsurf",   color: windsurfAqua,    symbol: "wind",                       rings: windsurfList,    isDevice: false),
            "trae":        ProviderGroup(id: "trae",        name: "Trae",       color: traeCoral,       symbol: "bolt.horizontal.fill",       rings: traeList,        isDevice: false),
            "grokbot":     ProviderGroup(id: "grokbot",     name: "GrokBot",    color: grokGold,        symbol: "atom",                       rings: grokbotList,     isDevice: false),
            "kimi":        ProviderGroup(id: "kimi",        name: "Kimi",       color: kimiCyan,        symbol: "moon.stars.fill",            rings: kimiList,        isDevice: false),
            "minimax":     ProviderGroup(id: "minimax",     name: "MiniMax",    color: minimaxCoral,    symbol: "waveform.circle.fill",       rings: minimaxList,     isDevice: false),
            "glm":         ProviderGroup(id: "glm",         name: loc("智谱GLM", "Zhipu GLM"),    color: glmIndigo,       symbol: "cube.fill",                  rings: glmList,         isDevice: false),
            "deepseek":    ProviderGroup(id: "deepseek",    name: "DeepSeek",   color: deepseekBlue,    symbol: "magnifyingglass.circle.fill", rings: deepseekList,   isDevice: false),
            "siliconflow": ProviderGroup(id: "siliconflow", name: loc("硅基流动", "SiliconFlow"),   color: siliconPurple,   symbol: "cpu.fill",                   rings: siliconflowList, isDevice: false),
            "workbuddy":   ProviderGroup(id: "workbuddy",   name: "WorkBuddy",  color: workbuddyGreen,  symbol: "briefcase.fill",             rings: workbuddyList,   isDevice: false),
            "copilot":    ProviderGroup(id: "copilot",    name: "Copilot",    color: copilotMint,     symbol: "cpu",                        rings: copilotList,   isDevice: false),
            "openrouter": ProviderGroup(id: "openrouter", name: "OpenRouter", color: openrouterAmber, symbol: "arrow.triangle.branch",      rings: openrouterList, isDevice: false),
        ]
        var has: [String: Bool] = [
            "claude":     claudeRings.contains { $0.hasQuota },
            "gemini":     geminiRings.contains { $0.pct != nil },
            "ag3p":       !ag3pReal.isEmpty,
            "codex":      !codexReal.isEmpty,
            "muse":       museHasQuota || (museIns?.installed == true) || ((museIns?.turns7d ?? 0) > 0),
            "cursor":      !cursorList.isEmpty,
            "windsurf":    !windsurfList.isEmpty,
            "trae":        !traeList.isEmpty,
            "grokbot":     !grokbotList.isEmpty,
            "geminiapp":   !geminiAppList.isEmpty,
            "kimi":        !kimiList.isEmpty,
            "minimax":     !minimaxList.isEmpty,
            "glm":         !glmList.isEmpty,
            "deepseek":    !deepseekList.isEmpty,
            "siliconflow": !siliconflowList.isEmpty,
            "workbuddy":   !workbuddyList.isEmpty,
            "copilot":    !copilotList.isEmpty,
            "openrouter": !openrouterList.isEmpty,
        ]
        // 多账号汇总：角标显示 ×N，桌面主环自动展示「余量最足」的那个账号
        for (pid, ins) in loadedInsights {
            guard var g = providerGroups[pid], !ins.accounts.isEmpty else { continue }
            let cnt = max(1, ins.accountCount)
            g.accountCount = cnt
            if let best = ins.bestAccount {
                has[pid] = true
                if best.id != "default" || g.rings.isEmpty || g.rings.allSatisfy({ $0.pct == nil }) {
                    var promoted: [Ring] = []
                    promoted.append(Ring(
                        id: "\(pid)-best-1",
                        label: best.primaryLabel,
                        fullLabel: loc("\(g.name)（\(best.label)）", "\(g.name) (\(best.label))"),
                        symbol: g.symbol,
                        pct: best.primaryPct,
                        color: g.color,
                        sub: best.resetAt != nil ? countdown(best.resetAt) : best.label,
                        resetAt: best.resetAt,
                        valueText: best.valueText.isEmpty ? nil : best.valueText
                    ))
                    if let sp = best.secondaryPct, !best.secondaryLabel.isEmpty {
                        promoted.append(Ring(
                            id: "\(pid)-best-2",
                            label: best.secondaryLabel,
                            fullLabel: loc("\(g.name) \(best.secondaryLabel)（\(best.label)）", "\(g.name) \(best.secondaryLabel) (\(best.label))"),
                            symbol: g.symbol,
                            pct: sp,
                            color: g.color,
                            sub: best.label,
                            resetAt: best.resetAt
                        ))
                    }
                    g = ProviderGroup(id: g.id, name: g.name, color: g.color, symbol: g.symbol,
                                      rings: promoted, isDevice: g.isDevice, accountCount: cnt)
                }
            }
            providerGroups[pid] = g
        }
        let all = ["claude", "geminiapp", "gemini", "ag3p", "codex", "muse", "cursor", "windsurf", "trae", "grokbot", "kimi", "minimax", "glm", "deepseek", "siliconflow", "workbuddy", "copilot", "openrouter"]
        let rawWant = ((readJSON("config.json")?["show"] as? [String]) ?? []).map { $0.lowercased() }
        // 兼容把 "3p" 写成 "ag3p"
        let want = rawWant.map { $0 == "3p" ? "ag3p" : $0 }
        var order = want.filter { providerGroups[$0] != nil }
        var showMac = want.contains("mac")
        if order.isEmpty && !showMac {
            showMac = true
            order = all.filter { has[$0] == true }
            if order.isEmpty { order = ["claude", "gemini", "codex"] }
        }
        if bat == nil { showMac = false }

        // 用户拖动排过的顺序（config.json 的 order）；没排过的平台按原顺序排在后面
        if let saved = (readJSON("config.json")?["order"] as? [String])?.map({ $0.lowercased() }), !saved.isEmpty {
            let rank = Dictionary(saved.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { a, _ in a })
            order = order.enumerated()
                .sorted { (rank[$0.element] ?? saved.count + $0.offset) < (rank[$1.element] ?? saved.count + $1.offset) }
                .map { $0.element }
        }

        if reorderingId != nil { return }   // 正在拖动排序，等松手保存后再刷新

        var built: [ProviderGroup] = []
        if showMac { built.append(macGroup) }
        for k in order {
            if let g = providerGroups[k] { built.append(g) }
        }
        groups = built
        rings = built.flatMap { $0.rings }
        insights = loadedInsights
    }
}

// ───────── 精准点击命中框收集（桌面/灵动岛共用） ─────────

struct GroupFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, n in n })
    }
}

// ───────── 排版视图（双模式：展开分组自动折行 / 紧凑嵌套双环） ─────────

func splitIntoRows(_ groups: [ProviderGroup], maxUnitsPerRow: Int, countOf: (ProviderGroup) -> Int) -> [[ProviderGroup]] {
    let total = groups.reduce(0) { $0 + countOf($1) }
    guard total > maxUnitsPerRow, groups.count > 1 else { return [groups] }
    let half = (total + 1) / 2
    var bestIdx = 1
    var bestDiff = Int.max
    var acc = 0
    for i in 0..<(groups.count - 1) {
        acc += countOf(groups[i])
        let diff = abs(acc - half)
        if diff < bestDiff {
            bestDiff = diff
            bestIdx = i + 1
        }
    }
    return [Array(groups[..<bestIdx]), Array(groups[bestIdx...])]
}

struct RingView: View {
    let r: Ring
    var tint: Color {
        guard let p = r.pct else { return .clear }
        return p <= 20 ? lowRed : r.color
    }
    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.13), lineWidth: 5.5)
                Circle()
                    .trim(from: 0, to: CGFloat((r.pct ?? 0) / 100))
                    .stroke(tint, style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.6), value: r.pct)
                Image(systemName: r.symbol)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(width: 50, height: 50)
            Text(r.valueText ?? (r.pct.map { "\(Int($0.rounded()))%" } ?? "—"))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(r.label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.60))
                .lineLimit(1)
            Text(r.sub.isEmpty ? " " : r.sub)
                .font(.system(size: 8.5))
                .foregroundStyle(.white.opacity(0.42))
                .lineLimit(1)
                .frame(height: 11)
        }
        .frame(width: 60)
    }
}

struct GroupBlockView: View {
    let g: ProviderGroup
    let selected: Bool
    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                Text(g.name)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(g.color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if g.accountCount > 1 {
                    Text("×\(g.accountCount)")
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 0.5)
                        .background(g.color.opacity(0.85), in: Capsule())
                }
            }
            HStack(spacing: 5) {
                ForEach(g.rings) { r in RingView(r: r) }
            }
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? Color.white.opacity(0.08) : Color.clear)
        )
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: GroupFramesKey.self, value: [g.id: geo.frame(in: .named("board"))])
            }
        )
    }
}

struct CompactRingView: View {
    let g: ProviderGroup
    let selected: Bool

    var primary: Ring? { g.rings.first }
    var secondary: Ring? { g.rings.count >= 2 ? g.rings[1] : nil }

    func ringTint(_ r: Ring?, inner: Bool) -> Color {
        guard let r, let p = r.pct else { return .clear }
        if p <= 20 { return lowRed }
        return inner ? r.color.opacity(0.68) : r.color
    }

    var shortSub: String {
        if g.isDevice { return primary?.label ?? loc("电量", "Battery") }
        if let s = secondary {
            let gap = AppLang.isChinese ? "" : " "
            return s.pct.map { "\(s.label)\(gap)\(Int($0.rounded()))%" } ?? "\(s.label)\(gap)—"
        }
        return primary?.sub ?? ""
    }

    var subIsLow: Bool {
        guard let p = secondary?.pct else { return false }
        return p <= 20
    }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                if let sec = secondary {
                    Circle().stroke(Color.white.opacity(0.12), lineWidth: 5.2)
                        .frame(width: 52, height: 52)
                    Circle()
                        .trim(from: 0, to: CGFloat((primary?.pct ?? 0) / 100))
                        .stroke(ringTint(primary, inner: false), style: StrokeStyle(lineWidth: 5.2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 52, height: 52)
                        .animation(.easeOut(duration: 0.6), value: primary?.pct)

                    Circle().stroke(Color.white.opacity(0.10), lineWidth: 4.0)
                        .frame(width: 37, height: 37)
                    Circle()
                        .trim(from: 0, to: CGFloat((sec.pct ?? 0) / 100))
                        .stroke(ringTint(sec, inner: true), style: StrokeStyle(lineWidth: 4.0, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 37, height: 37)
                        .animation(.easeOut(duration: 0.6), value: sec.pct)

                    Image(systemName: g.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                } else {
                    Circle().stroke(Color.white.opacity(0.13), lineWidth: 5.5)
                        .frame(width: 52, height: 52)
                    Circle()
                        .trim(from: 0, to: CGFloat((primary?.pct ?? 0) / 100))
                        .stroke(ringTint(primary, inner: false), style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 52, height: 52)
                        .animation(.easeOut(duration: 0.6), value: primary?.pct)
                    Image(systemName: g.symbol)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 54, height: 54)
            .overlay(alignment: .topTrailing) {
                if g.accountCount > 1 {
                    Text("×\(g.accountCount)")
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(g.color.opacity(0.95), in: Capsule())
                        .overlay(Capsule().stroke(Color.black.opacity(0.6), lineWidth: 1))
                        .offset(x: 5, y: -2)
                }
            }

            Text(primary?.valueText ?? (primary?.pct.map { "\(Int($0.rounded()))%" } ?? "—"))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(g.name)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(g.color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(shortSub.isEmpty ? " " : shortSub)
                .font(.system(size: 8.5, weight: subIsLow ? .semibold : .regular))
                .foregroundStyle(subIsLow ? lowRed.opacity(0.92) : Color.white.opacity(0.48))
                .lineLimit(1)
                .frame(height: 11)
        }
        .frame(width: 64)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? Color.white.opacity(0.08) : Color.clear)
        )
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: GroupFramesKey.self, value: [g.id: geo.frame(in: .named("board"))])
            }
        )
    }
}

struct ReorderLift: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(active ? 0.12 : 0))
            )
            .scaleEffect(active ? 1.12 : 1)
            .shadow(color: .black.opacity(active ? 0.45 : 0), radius: active ? 10 : 0, y: active ? 4 : 0)
            .zIndex(active ? 1 : 0)
    }
}

struct RingsRow: View {
    @ObservedObject var model: WidgetModel
    var selectedId: String? = nil
    var allowReorder: Bool = false
    var onTapGroup: ((ProviderGroup) -> Void)? = nil
    @State var frames: [String: CGRect] = [:]

    func tap(_ g: ProviderGroup) {
        if model.suppressTap { return }
        onTapGroup?(g)
    }

    func reorderGesture(_ g: ProviderGroup) -> some Gesture {
        LongPressGesture(minimumDuration: 0.4)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("board")))
            .onChanged { value in
                guard case .second(true, let drag) = value, !g.isDevice else { return }
                if model.reorderingId == nil { model.beginReorder(g.id) }
                if let drag { model.reorderDrag(at: drag.location, rects: frames) }
            }
            .onEnded { _ in model.endReorder() }
    }

    var body: some View {
        Group {
            if model.layout == .compact {
                let rows = splitIntoRows(model.groups, maxUnitsPerRow: 7) { _ in 1 }
                VStack(spacing: 10) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, rowGroups in
                        if rIdx > 0 {
                            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
                        }
                        HStack(alignment: .top, spacing: 8) {
                            ForEach(Array(rowGroups.enumerated()), id: \.element.id) { gIdx, g in
                                CompactRingView(g: g, selected: selectedId == g.id)
                                    .modifier(ReorderLift(active: model.reorderingId == g.id))
                                    .contentShape(Rectangle())
                                    .onTapGesture { tap(g) }
                                    .simultaneousGesture(reorderGesture(g), including: allowReorder ? .all : .subviews)
                                if g.isDevice && gIdx < rowGroups.count - 1 {
                                    Rectangle().fill(Color.white.opacity(0.11)).frame(width: 0.5, height: 74)
                                        .padding(.top, 4)
                                }
                            }
                        }
                    }
                }
            } else {
                let rows = splitIntoRows(model.groups, maxUnitsPerRow: 7) { $0.rings.count }
                VStack(spacing: 12) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, rowGroups in
                        if rIdx > 0 {
                            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
                        }
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(Array(rowGroups.enumerated()), id: \.element.id) { gIdx, g in
                                if gIdx > 0 {
                                    Rectangle().fill(Color.white.opacity(0.10)).frame(width: 0.5, height: 76)
                                        .padding(.top, 14)
                                }
                                GroupBlockView(g: g, selected: selectedId == g.id)
                                    .modifier(ReorderLift(active: model.reorderingId == g.id))
                                    .contentShape(Rectangle())
                                    .onTapGesture { tap(g) }
                                    .simultaneousGesture(reorderGesture(g), including: allowReorder ? .all : .subviews)
                            }
                        }
                    }
                }
            }
        }
        .onPreferenceChange(GroupFramesKey.self) { frames = $0 }
    }
}

// ───────── 点击对应图标后的详情面板：精确刷新时间 + 消耗构成 + 省额度建议 ─────────

struct ProviderDetailView: View {
    let group: ProviderGroup
    let insight: ProviderInsight?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 标题栏
            HStack(spacing: 8) {
                Image(systemName: group.symbol)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(group.color)
                    .frame(width: 26, height: 26)
                    .background(group.color.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(group.name)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                        if let m = insight?.activeModel, !m.isEmpty {
                            Text(m)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.75))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.white.opacity(0.10), in: Capsule())
                        }
                    }
                    if group.id == "ag3p" {
                        Text(loc("Antigravity 第三方模型独立额度（Claude 等）", "Antigravity's separate limit for third-party models (like Claude)"))
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.48))
                    } else if group.id == "gemini" {
                        Text(loc("Antigravity Gemini 独立额度", "Antigravity's Gemini limit"))
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.48))
                    } else if group.id == "claude" {
                        let hasDuet = (insight?.duet?.installed == true) || !(insight?.surfaces.isEmpty ?? true)
                        let codeNote = (insight?.turns7d ?? 0) > 0 ? loc(" · Code \(insight!.turns7d) 轮", " · \(insight!.turns7d) Code turns") : ""
                        Text(hasDuet ? loc("与 Claude Duet 共享 5h / 7天 额度\(codeNote)", "Shares the 5h / 7d limits with Claude Duet\(codeNote)") : loc("近 7 天本地记录 \(insight?.turns7d ?? 0) 次推理请求", "\(insight?.turns7d ?? 0) requests on this Mac in the last 7 days"))
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.48))
                    } else if group.id == "muse" {
                        if let f = insight?.usageFooter, !f.isEmpty {
                            Text(f)
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.48))
                        } else if let turns = insight?.turns7d, turns > 0 {
                            Text(loc("Meta Muse · 近 7 天本机缓存 \(turns) 条回复（24h \(insight?.turns24h ?? 0) 条）", "Meta Muse · \(turns) replies on this Mac in 7 days (\(insight?.turns24h ?? 0) in 24h)"))
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.48))
                        } else {
                            Text(loc("Meta Muse（点击下方登录自动同步额度）", "Meta Muse (sign in below to sync automatically)"))
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.48))
                        }
                    } else if let turns = insight?.turns7d, turns > 0 {
                        Text(loc("近 7 天本地记录 \(turns) 次推理请求", "\(turns) requests on this Mac in the last 7 days"))
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.48))
                    }
                }
                Spacer()
            }

            // 1. 详细刷新时间
            VStack(alignment: .leading, spacing: 8) {
                Text(group.id == "muse" && group.rings.allSatisfy({ $0.pct == nil }) ? loc("额度与登录状态", "Quota & Sign-in") : loc("详细刷新时间", "Reset Times"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                ForEach(group.rings) { r in
                    let pctVal = r.pct ?? 0
                    let barCol = (r.pct != nil && pctVal <= 20) ? lowRed : r.color
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(group.isDevice ? r.label : (group.id == "muse" ? "Muse \(r.label)" : loc("\(r.label) 窗口", "\(r.label) window")))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                            Spacer()
                            if group.id == "muse" && r.pct == nil {
                                Text(insight?.authConfigured == true ? loc("登录已过期或等待同步", "Sign-in expired or waiting to sync") : loc("未登录 Muse", "Not signed in to Muse"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.65))
                            } else {
                                Text(r.valueText ?? (r.pct.map { loc("剩 \(Int($0.rounded()))%", "\(Int($0.rounded()))% left") } ?? loc("暂无数据", "No data yet")))
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(barCol)
                            }
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.10))
                                Capsule().fill(barCol)
                                    .frame(width: max(0, geo.size.width * CGFloat(pctVal / 100.0)))
                            }
                        }
                        .frame(height: 5)
                        if group.id == "muse" && r.pct == nil {
                            HStack(spacing: 8) {
                                Text(loc("登录一次 muse.ai 即可自动同步", "Sign in to muse.ai once to sync automatically"))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.white.opacity(0.55))
                                    .lineLimit(1)
                                Spacer()
                                Button(loc("登录 Muse", "Sign In to Muse")) { openMuseLoginWindow() }
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3)
                                    .background(museTeal, in: Capsule())
                                    .buttonStyle(.plain)
                            }
                        } else if !group.isDevice {
                            HStack {
                                Image(systemName: "clock")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.white.opacity(0.45))
                                Text(resetLine(r))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.62))
                                if group.id == "muse" {
                                    Spacer()
                                    Button(loc("重新登录", "Sign In Again")) { openMuseLoginWindow() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(museTeal.opacity(0.9))
                                        .buttonStyle(.plain)
                                } else if group.id == "workbuddy" {
                                    Spacer()
                                    Button(loc("重新登录", "Sign In Again")) { openWorkBuddyLoginWindow() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(workbuddyGreen.opacity(0.9))
                                        .buttonStyle(.plain)
                                } else if group.id == "grokbot" {
                                    Spacer()
                                    Button(loc("重新登录", "Sign In Again")) { openGrokBotLoginWindow() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(grokGold.opacity(0.9))
                                        .buttonStyle(.plain)
                                } else if group.id == "geminiapp" {
                                    Spacer()
                                    Button(loc("重新登录", "Sign In Again")) { openGeminiAppLoginWindow() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(geminiAppOrchid.opacity(0.9))
                                        .buttonStyle(.plain)
                                } else if group.id == "cursor" {
                                    Spacer()
                                    Button(loc("重新登录", "Sign In Again")) { openCursorLoginWindow() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(cursorTint.opacity(0.9))
                                        .buttonStyle(.plain)
                                } else if group.id == "windsurf" {
                                    Spacer()
                                    Button(loc("重新登录", "Sign In Again")) { openWindsurfLoginWindow() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(windsurfAqua.opacity(0.9))
                                        .buttonStyle(.plain)
                                } else if group.id == "trae" {
                                    Spacer()
                                    Button(loc("重新登录", "Sign In Again")) { openTraeLoginWindow() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(traeCoral.opacity(0.9))
                                        .buttonStyle(.plain)
                                } else if ["kimi", "minimax", "glm", "deepseek", "siliconflow", "copilot", "openrouter"].contains(group.id) {
                                    Spacer()
                                    Button(loc("管理接入", "Manage")) { openProvidersManager() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(group.color.opacity(0.9))
                                        .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(8)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            // 1.4. 多账号明细（点开看各号）
            if let ins = insight, ins.accounts.count >= 2 {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(loc("多账号明细（共 \(ins.accounts.count) 个号）", "Accounts (\(ins.accounts.count))"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                        Spacer()
                        Button(loc("+ 管理账号", "+ Manage Accounts")) { openProvidersManager() }
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(group.color)
                            .buttonStyle(.plain)
                    }
                    ForEach(ins.accounts) { acc in
                        let pct = acc.primaryPct ?? acc.secondaryPct ?? 0
                        let barCol: Color = (acc.primaryPct == nil && acc.secondaryPct == nil) ? .white.opacity(0.25) : (pct <= 20 ? lowRed : group.color)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(acc.label)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                if acc.isBest {
                                    Text(loc("最优", "Best"))
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(appleGreen, in: Capsule())
                                }
                                Spacer()
                                if !acc.valueText.isEmpty {
                                    Text(acc.valueText)
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(barCol)
                                } else if let p = acc.primaryPct {
                                    let secStr = acc.secondaryPct.map { " · \(acc.secondaryLabel)\(Int($0.rounded()))%" } ?? ""
                                    Text(loc("\(acc.primaryLabel) 剩 \(Int(p.rounded()))%\(secStr)", "\(acc.primaryLabel) \(Int(p.rounded()))% left\(secStr)"))
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(barCol)
                                } else {
                                    Text(loc("待登录", "Not signed in"))
                                        .font(.system(size: 10))
                                        .foregroundStyle(.white.opacity(0.45))
                                }
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.10))
                                    Capsule().fill(barCol)
                                        .frame(width: max(0, geo.size.width * CGFloat(max(0, min(100, pct)) / 100.0)))
                                }
                            }
                            .frame(height: 4)
                        }
                        .padding(7)
                        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            // 1.5. Claude 官方端别占比（含 Claude Duet）与 Duet 本机活跃统计
            if group.id == "claude", let ins = insight, (!ins.surfaces.isEmpty || ins.duet?.installed == true) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(loc("各端消耗占比 · 含 Claude Duet（官方 7 天）", "Usage by app · incl. Claude Duet (official, 7 days)"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))

                    ForEach(ins.surfaces) { s in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(s.label)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.88))
                                Spacer()
                                Text(s.detail.isEmpty ? "\(s.pct)%" : "\(s.pct)% · \(s.detail)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.65))
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.08))
                                    Capsule().fill(clay.opacity(0.85))
                                        .frame(width: max(4, geo.size.width * CGFloat(s.pct) / 100.0))
                                }
                            }
                            .frame(height: 4)
                        }
                    }

                    if let duet = ins.duet, duet.installed || duet.turns7d > 0 {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Image(systemName: "bubble.left.and.bubble.right.fill")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(clay)
                                Text(loc("Claude Duet 本机：近 7 天 \(duet.turns7d) 条回复（24h \(duet.turns24h) 条）", "Claude Duet on this Mac: \(duet.turns7d) replies in 7 days (\(duet.turns24h) in 24h)"))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.82))
                            }
                            let duetDesc = !duet.headline.isEmpty
                                ? duet.headline
                                : (duet.state == "off" ? loc("独立计量暂未开启（与 Claude Code 共用总池）", "Not metered separately yet (shares the pool with Claude Code)") : loc("独立计量状态：\(duet.state)", "Separate metering: \(duet.state)"))
                            Text(duetDesc)
                                .font(.system(size: 9.5))
                                .foregroundStyle(.white.opacity(0.52))
                        }
                        .padding(7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            // 2. 额度耗在哪些部分了
            if let ins = insight, (!ins.breakdown.isEmpty || !ins.models.isEmpty || !ins.projects.isEmpty) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(group.id == "claude" ? loc("Claude Code 本机 Token 构成（近 7 天）", "Claude Code tokens on this Mac (7 days)")
                             : (group.id == "muse" ? loc("Muse 本机活跃分布（近 7 天）", "Muse activity on this Mac (7 days)") : loc("额度耗在哪些部分（近 7 天）", "Where your quota went (7 days)")))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                        Spacer()
                        if ins.drop1h > 0 {
                            Text(loc("近1h -\(Int(ins.drop1h.rounded()))%", "Last 1h -\(Int(ins.drop1h.rounded()))%"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(lowRed.opacity(0.9))
                        }
                    }

                    ForEach(ins.breakdown) { b in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(b.label)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.86))
                                Spacer()
                                Text(b.detail.isEmpty ? "\(b.pct)%" : "\(b.pct)% · \(b.detail)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.62))
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.08))
                                    Capsule().fill(group.color.opacity(0.85))
                                        .frame(width: max(4, geo.size.width * CGFloat(b.pct) / 100.0))
                                }
                            }
                            .frame(height: 4)
                        }
                    }

                    if !ins.models.isEmpty {
                        HStack(spacing: 5) {
                            Text(loc("模型:", "Models:"))
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.45))
                            ForEach(ins.models.prefix(2)) { m in
                                Text("\(m.label) \(m.pct)%")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .lineLimit(1)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(group.color.opacity(0.20), in: Capsule())
                            }
                        }
                        .padding(.top, 2)
                    }

                    if !ins.projects.isEmpty {
                        HStack(spacing: 5) {
                            Text(loc("去向:", "Projects:"))
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.45))
                            ForEach(ins.projects.prefix(2)) { p in
                                Text("\(p.label) \(p.pct)%")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.white.opacity(0.76))
                                    .lineLimit(1)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.white.opacity(0.08), in: Capsule())
                            }
                        }
                    }
                }
            }

            // 3. 省额度建议
            if let ins = insight, !ins.tips.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(loc("省额度建议", "Tips to Save Quota"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                    ForEach(Array(ins.tips.enumerated()), id: \.offset) { _, tip in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "lightbulb.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(Color.yellow.opacity(0.88))
                                .padding(.top, 2)
                            Text(tip)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.86))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(14)
        .frame(width: 316)
    }
}

func controller() -> AppDelegate? { NSApp.delegate as? AppDelegate }

struct ModeMenuItems: View {
    @ObservedObject var model: WidgetModel
    var body: some View {
        Button(loc("✨ 智能任务编排（省额路由）…", "✨ Task Assistant…")) { openOrchestratorWindow() }
        Divider()
        Button(loc("立即刷新", "Refresh Now")) { model.runFetcher(force: true) }
        Button(loc("管理更多模型（国产 / 海外）…", "Accounts & API Keys…")) { openProvidersManager() }
        Menu(loc("网页登录接入（免找 Key）", "Sign In with Browser")) {
            Button(loc("登录 Gemini App…", "Sign In to Gemini App…")) { openGeminiAppLoginWindow() }
            Button(loc("登录 Muse…", "Sign In to Muse…")) { openMuseLoginWindow() }
            Button(loc("登录 Cursor…", "Sign In to Cursor…")) { openCursorLoginWindow() }
            Button(loc("登录 Windsurf…", "Sign In to Windsurf…")) { openWindsurfLoginWindow() }
            Button(loc("登录 Trae…", "Sign In to Trae…")) { openTraeLoginWindow() }
            Button(loc("登录 GrokBot…", "Sign In to GrokBot…")) { openGrokBotLoginWindow() }
            Button(loc("登录 WorkBuddy…", "Sign In to WorkBuddy…")) { openWorkBuddyLoginWindow() }
        }
        Divider()
        Button(model.layout == .grouped ? loc("✓ 展开分组排版", "✓ Grouped Layout") : loc("展开分组排版", "Grouped Layout")) { controller()?.setLayout(.grouped) }
        Button(model.layout == .compact ? loc("✓ 紧凑嵌套双环（每家 1 环）", "✓ Compact Layout (one ring per service)") : loc("紧凑嵌套双环（每家 1 环）", "Compact Layout (one ring per service)")) { controller()?.setLayout(.compact) }
        Divider()
        if model.mode != .desktop { Button(loc("显示桌面小组件", "Show Desktop Widget")) { controller()?.setMode(.desktop) } }
        if model.mode != .island { Button(loc("灵动岛模式", "Dynamic Island Mode")) { controller()?.setMode(.island) } }
        if model.mode != .menubar { Button(loc("只用菜单栏（隐藏桌面小组件）", "Menu Bar Only (hide desktop widget)")) { controller()?.setMode(.menubar) } }
        Divider()
        Button(loc("退出小组件", "Quit Agent Widget")) { NSApp.terminate(nil) }
    }
}

struct WidgetView: View {
    @ObservedObject var model: WidgetModel
    var onFrames: (([String: CGRect]) -> Void)? = nil

    var body: some View {
        RingsRow(model: model)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .coordinateSpace(name: "board")
            .onPreferenceChange(GroupFramesKey.self) { onFrames?($0) }
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(white: 0.11).opacity(0.94))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
            )
            .contextMenu { ModeMenuItems(model: model) }
    }
}

// ───────── 灵动岛 ─────────

struct TopGeo {
    var notchWidth: CGFloat
    var barHeight: CGFloat
    var centerX: CGFloat
    var top: CGFloat
}

func topGeo(_ s: NSScreen) -> TopGeo {
    let f = s.frame
    if s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
        let notch = max(0, f.width - l.width - r.width)
        return TopGeo(notchWidth: notch, barHeight: s.safeAreaInsets.top,
                      centerX: f.minX + l.width + notch / 2, top: f.maxY)
    }
    var bar = f.maxY - s.visibleFrame.maxY
    if bar < 20 || bar > 44 { bar = max(24, NSStatusBar.system.thickness) }
    return TopGeo(notchWidth: 0, barHeight: bar, centerX: f.midX, top: f.maxY)
}

func displayID(_ s: NSScreen) -> UInt32? {
    (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
}

final class IslandState: ObservableObject {
    @Published var expanded = false
    @Published var notchWidth: CGFloat = 0
    @Published var barHeight: CGFloat = 30
    @Published var rowSize: CGSize = .zero

    var collapsedSize: CGSize {
        notchWidth > 0 ? CGSize(width: notchWidth + 2 * 62, height: barHeight)
                       : CGSize(width: 116, height: barHeight)
    }
    var expandedSize: CGSize {
        CGSize(width: max(rowSize.width + 36, collapsedSize.width),
               height: barHeight + rowSize.height + 20)
    }
}

struct MiniRing: View {
    let r: Ring?
    var body: some View {
        let p = r?.pct ?? 0
        let tint: Color = (r?.pct ?? 100) <= 20 ? lowRed : (r?.color ?? .white)
        ZStack {
            Circle().stroke(Color.white.opacity(0.2), lineWidth: 2.5)
            Circle().trim(from: 0, to: CGFloat(p / 100))
                .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: r?.symbol ?? "circle").font(.system(size: 7, weight: .bold)).foregroundStyle(.white)
        }
        .frame(width: 16, height: 16)
    }
}

struct IslandView: View {
    @ObservedObject var model: WidgetModel
    @ObservedObject var st: IslandState
    var onFrames: (([String: CGRect]) -> Void)? = nil

    var pctText: String { model.primary?.pct.map { "\(Int($0.rounded()))%" } ?? "—" }

    var body: some View {
        let size = st.expanded ? st.expandedSize : st.collapsedSize
        let radius: CGFloat = st.expanded ? 26 : min(14, st.barHeight / 2)
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius, style: .continuous)
        ZStack(alignment: .top) {
            shape.fill(Color.black)
            if st.expanded {
                VStack(spacing: 0) {
                    Color.clear.frame(height: st.barHeight)
                    RingsRow(model: model).padding(.top, 6)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .top)))
            } else {
                collapsed.transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .coordinateSpace(name: "board")
        .onPreferenceChange(GroupFramesKey.self) { onFrames?($0) }
        .contextMenu { ModeMenuItems(model: model) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.38, dampingFraction: 0.72), value: st.expanded)
    }

    @ViewBuilder var collapsed: some View {
        let text = Text(pctText)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
        if st.notchWidth > 0 {
            HStack(spacing: 0) {
                MiniRing(r: model.primary).frame(width: 62)
                Spacer(minLength: st.notchWidth)
                text.frame(width: 62)
            }
            .frame(height: st.barHeight)
        } else {
            HStack(spacing: 7) { MiniRing(r: model.primary); text }
                .frame(height: st.barHeight)
        }
    }
}

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

// ───────── 记住模式、排版和位置 ─────────

struct Prefs {
    var mode: Mode = .desktop
    var layout: LayoutStyle = .grouped
    var x: Double? = nil
    var y: Double? = nil
    var screen: UInt32? = nil

    static let url = dataDir.appendingPathComponent("mac_position.json")
    static func load() -> Prefs? {
        guard let d = try? Data(contentsOf: url),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        var p = Prefs()
        p.mode = Mode(rawValue: (o["mode"] as? String) ?? "") ?? .desktop
        p.layout = LayoutStyle(rawValue: (o["layout"] as? String) ?? "") ?? .grouped
        p.x = (o["x"] as? NSNumber)?.doubleValue
        p.y = (o["y"] as? NSNumber)?.doubleValue
        p.screen = (o["screen"] as? NSNumber)?.uint32Value
        return p
    }
    func save() {
        var o: [String: Any] = ["mode": mode.rawValue, "layout": layout.rawValue]
        if let x, let y { o["x"] = (x * 10).rounded() / 10; o["y"] = (y * 10).rounded() / 10 }
        if let screen { o["screen"] = screen }
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: Prefs.url, options: .atomic)
        }
    }
}

// ───────── 菜单栏弹窗（支持直接点图标就地展开详情） ─────────

struct PopoverView: View {
    @ObservedObject var model: WidgetModel
    @State private var selectedGroupId: String? = nil

    var selectedGroup: ProviderGroup? {
        model.groups.first { $0.id == selectedGroupId }
    }

    var body: some View {
        VStack(spacing: 12) {
            RingsRow(model: model, selectedId: selectedGroupId, allowReorder: true) { g in
                selectedGroupId = (selectedGroupId == g.id) ? nil : g.id
                controller()?.resizeMenuPopover()
            }
            .coordinateSpace(name: "board")

            if let g = selectedGroup {
                Divider().opacity(0.25)
                ProviderDetailView(group: g, insight: model.insights[g.id])
                    .padding(.vertical, -8)
            } else {
                HStack(spacing: 8) {
                    Text(loc("点击图标看详情 · 长按拖动调整顺序", "Click for details · long-press & drag to reorder"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.white.opacity(0.38))
                    Spacer()
                    Button { openOrchestratorWindow() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10))
                            Text(loc("智能任务编排 · 省额派单", "Task Assistant"))
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color(red: 0.30, green: 0.55, blue: 0.96).opacity(0.35), in: Capsule())
                        .overlay(Capsule().stroke(Color(red: 0.45, green: 0.78, blue: 1.0).opacity(0.45), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                Picker("", selection: Binding(get: { model.mode }, set: { controller()?.setMode($0) })) {
                    Text(loc("桌面", "Desktop")).tag(Mode.desktop)
                    Text(loc("灵动岛", "Island")).tag(Mode.island)
                    Text(loc("菜单栏", "Menu Bar")).tag(Mode.menubar)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                Picker("", selection: Binding(get: { model.layout }, set: { controller()?.setLayout($0) })) {
                    Text(loc("展开", "Grouped")).tag(LayoutStyle.grouped)
                    Text(loc("嵌套", "Compact")).tag(LayoutStyle.compact)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                Spacer(minLength: 4)
                Button { openProvidersManager() } label: { Image(systemName: "plus.circle") }
                    .help(loc("管理更多模型（国产 / 海外）", "Accounts & API Keys"))
                Button { model.runFetcher(force: true) } label: { Image(systemName: "arrow.clockwise") }
                    .help(loc("立即刷新", "Refresh Now"))
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .help(loc("退出小组件", "Quit Agent Widget"))
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
    }
}

// ───────── 应用 ─────────

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var host: NSHostingView<WidgetView>!
    var island: IslandPanel!
    var islandHost: NSHostingView<IslandView>!
    let islandState = IslandState()
    var islandHover = IslandHover()
    var islandScreenID: UInt32?
    var islandHiddenForFullscreen = false
    var collapseWork: DispatchWorkItem?
    var shrinkGen = 0
    var trackingArea: NSTrackingArea?
    var statusItem: NSStatusItem!
    let popover = NSPopover()
    let detailPopover = NSPopover()
    var detailGroupId: String? = nil
    var deskHitRects: [String: CGRect] = [:]
    var islandHitRects: [String: CGRect] = [:]
    var subs = Set<AnyCancellable>()
    var dragMonitor: Any?
    var islandTimer: Timer?
    var dragging = false
    let model = WidgetModel()

    func openHelper(args: [String]) {
        popover.performClose(nil)
        detailPopover.performClose(nil)
        let helperURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/MuseLogin.app")
        let fallbackURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications/AgentWidget.app/Contents/Helpers/MuseLogin.app")
        let target = FileManager.default.fileExists(atPath: helperURL.path) ? helperURL : fallbackURL
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        cfg.arguments = args
        cfg.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: target, configuration: cfg, completionHandler: nil)
    }

    func fitWindow() {
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        var f = window.frame
        guard abs(f.width - size.width) > 0.5 || abs(f.height - size.height) > 0.5 else { return }
        f.origin.x = f.maxX - size.width
        f.origin.y = f.maxY - size.height
        f.size = size
        window.setFrame(f, display: true)
    }

    func resizeMenuPopover() {
        DispatchQueue.main.async {
            if self.popover.isShown, let v = self.popover.contentViewController?.view {
                v.layoutSubtreeIfNeeded()
                self.popover.contentSize = v.fittingSize
            }
        }
    }

    func showDetail(for group: ProviderGroup, anchorSwiftUIRect: CGRect, in view: NSView) {
        if detailPopover.isShown && detailGroupId == group.id {
            detailPopover.performClose(nil)
            detailGroupId = nil
            return
        }
        detailGroupId = group.id
        let detail = ProviderDetailView(group: group, insight: model.insights[group.id])
        let vc = NSHostingController(rootView: detail)
        detailPopover.contentViewController = vc
        vc.view.layoutSubtreeIfNeeded()
        detailPopover.contentSize = vc.view.fittingSize

        // SwiftUI 坐标原点在左上角，AppKit NSView 默认原点在左下角
        let h = view.bounds.height
        let nsRect = NSRect(
            x: anchorSwiftUIRect.minX,
            y: max(0, h - anchorSwiftUIRect.maxY),
            width: max(20, anchorSwiftUIRect.width),
            height: max(20, anchorSwiftUIRect.height)
        )
        NSApp.activate(ignoringOtherApps: true)
        detailPopover.show(relativeTo: nsRect, of: view, preferredEdge: .minY)
    }

    func hitTestAndOpenDetail(at windowPoint: NSPoint, in view: NSView, rects: [String: CGRect]) {
        // 将 AppKit 左下角坐标转为 SwiftUI 左上角坐标
        let pt = CGPoint(x: windowPoint.x, y: view.bounds.height - windowPoint.y)
        for (gid, rect) in rects {
            if rect.insetBy(dx: -4, dy: -4).contains(pt),
               let group = model.groups.first(where: { $0.id == gid }) {
                showDetail(for: group, anchorSwiftUIRect: rect, in: view)
                return
            }
        }
        if detailPopover.isShown {
            detailPopover.performClose(nil)
            detailGroupId = nil
        }
    }

    func savePrefs() {
        var p = Prefs()
        p.mode = model.mode
        p.layout = model.layout
        p.x = Double(window.frame.minX)
        p.y = Double(window.frame.maxY)
        p.screen = islandScreenID
        p.save()
    }

    func clampDesk(_ f: NSRect) -> NSRect {
        let center = NSPoint(x: f.midX, y: f.midY)
        let s = NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) }
            ?? NSScreen.screens.max { $0.frame.intersection(f).width * $0.frame.intersection(f).height
                                      < $1.frame.intersection(f).width * $1.frame.intersection(f).height }
            ?? NSScreen.main
        guard let v = s?.visibleFrame else { return f }
        var r = f
        r.origin.x = min(max(r.minX, v.minX), v.maxX - r.width)
        r.origin.y = min(max(r.minY, v.minY), v.maxY - r.height)
        return r
    }

    // ── 灵动岛 ──

    func islandScreen() -> NSScreen? {
        NSScreen.screens.first { displayID($0) == islandScreenID } ?? NSScreen.main ?? NSScreen.screens.first
    }

    func measureRow() -> CGSize {
        let h = NSHostingView(rootView: RingsRow(model: model))
        return h.fittingSize
    }

    func islandRect(expanded: Bool) -> NSRect? {
        guard let s = islandScreen() else { return nil }
        let g = topGeo(s)
        let size = expanded ? islandState.expandedSize : islandState.collapsedSize
        return NSRect(x: (g.centerX - size.width / 2).rounded(), y: g.top - size.height,
                      width: size.width.rounded(), height: size.height)
    }

    func layoutIsland() {
        guard let s = islandScreen() else { return }
        let g = topGeo(s)
        islandState.notchWidth = g.notchWidth
        islandState.barHeight = g.barHeight
        islandState.rowSize = measureRow()
        if let r = islandRect(expanded: islandState.expanded) { island.setFrame(r, display: true) }
    }

    func mouseOnIsland() -> Bool {
        isTouchingIsland(mouse: NSEvent.mouseLocation, window: island.frame,
                         collapsed: islandRect(expanded: false) ?? island.frame, isExpanded: islandState.expanded)
    }

    func expandIsland() {
        collapseWork?.cancel(); collapseWork = nil
        guard !islandState.expanded, !dragging else { return }
        shrinkGen += 1
        if let r = islandRect(expanded: true) { island.setFrame(r, display: true) }
        DispatchQueue.main.async { self.islandState.expanded = true }
        model.runFetcher(opened: true)
    }

    /// 鼠标进来时、停够时间后和每次定时检查都走这里，停够了才展开
    func checkHover() {
        guard model.mode == .island, !islandState.expanded, !dragging else { islandHover = IslandHover(); return }
        let wasWaiting = islandHover.isWaiting
        if islandHover.shouldExpand(isTouching: mouseOnIsland(), now: ProcessInfo.processInfo.systemUptime) {
            expandIsland()
        } else if !wasWaiting, islandHover.isWaiting {
            // 刚开始等：到时间马上再看一次，不用等下一次定时检查
            DispatchQueue.main.asyncAfter(deadline: .now() + islandHoverSeconds) { [weak self] in self?.checkHover() }
        }
    }

    func scheduleCollapse() {
        guard islandState.expanded, collapseWork == nil, !dragging, !detailPopover.isShown else { return }
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.collapseWork = nil
            if NSMouseInRect(NSEvent.mouseLocation, self.island.frame, false) || self.dragging || self.detailPopover.isShown { return }
            self.islandState.expanded = false
            self.shrinkGen += 1
            let gen = self.shrinkGen
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                guard gen == self.shrinkGen, !self.islandState.expanded, self.model.mode == .island,
                      let r = self.islandRect(expanded: false) else { return }
                self.island.setFrame(r, display: true)
            }
        }
        collapseWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }

    func installTracking() {
        if let t = trackingArea { islandHost.removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        islandHost.addTrackingArea(t)
        trackingArea = t
    }
    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) { checkHover() }
    @objc(mouseExited:) func mouseExited(with event: NSEvent) {
        islandHover = IslandHover()
        if model.mode == .island { scheduleCollapse() }
    }

    func screenHasFullscreenApp(_ s: NSScreen) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]],
              let primaryH = NSScreen.screens.first?.frame.height else { return false }
        let f = s.frame
        let cg = CGRect(x: f.minX, y: primaryH - f.maxY, width: f.width, height: f.height)
        let me = ProcessInfo.processInfo.processIdentifier
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowOwnerPID as String] as? Int32) != me,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
            if abs(r.minX - cg.minX) < 1, abs(r.minY - cg.minY) < 1,
               abs(r.width - cg.width) < 1, abs(r.height - cg.height) < 1 { return true }
        }
        return false
    }

    func islandTick() {
        guard model.mode == .island, let s = islandScreen() else { return }
        let full = screenHasFullscreenApp(s)
        if full != islandHiddenForFullscreen {
            islandHiddenForFullscreen = full
            if full { island.orderOut(nil) } else { layoutIsland(); island.orderFrontRegardless() }
        }
        guard !full, !dragging else { islandHover = IslandHover(); return }
        let inside = mouseOnIsland()
        checkHover()
        if !inside && islandState.expanded && !detailPopover.isShown { scheduleCollapse() }
        if inside { collapseWork?.cancel(); collapseWork = nil }
    }

    func showIsland() {
        islandHiddenForFullscreen = false
        islandState.expanded = false
        islandHover = IslandHover()
        layoutIsland()
        island.alphaValue = 0
        island.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; island.animator().alphaValue = 1 }
        islandTimer?.invalidate()
        islandTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in self?.islandTick() }
        islandTick()
    }

    func hideIsland() {
        detailPopover.performClose(nil)
        islandTimer?.invalidate(); islandTimer = nil
        collapseWork?.cancel(); collapseWork = nil
        island.orderOut(nil)
        islandState.expanded = false
    }

    func enterIsland(on s: NSScreen, animated: Bool, restore: NSRect? = nil) {
        let deskFrame = restore ?? window.frame
        islandScreenID = displayID(s)
        model.mode = .island
        detailPopover.performClose(nil)
        if animated && window.isVisible {
            let g = topGeo(s)
            let small = NSRect(x: g.centerX - 60, y: g.top - g.barHeight, width: 120, height: g.barHeight)
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                window.animator().setFrame(small, display: true)
                window.animator().alphaValue = 0
            }, completionHandler: {
                self.window.orderOut(nil)
                self.window.setFrame(deskFrame, display: false)
                self.window.alphaValue = 1
                if self.model.mode == .island { self.showIsland() }
            })
        } else {
            window.orderOut(nil)
            window.setFrame(deskFrame, display: false)
            showIsland()
        }
        var p = Prefs()
        p.mode = .island
        p.layout = model.layout
        p.x = Double(deskFrame.minX); p.y = Double(deskFrame.maxY)
        p.screen = islandScreenID
        p.save()
    }

    func setMode(_ m: Mode) {
        popover.performClose(nil)
        detailPopover.performClose(nil)
        switch m {
        case .island:
            guard model.mode != .island else { return }
            let s = window.isVisible ? (window.screen ?? NSScreen.main) : (islandScreen() ?? NSScreen.main)
            if let s { enterIsland(on: s, animated: window.isVisible) }
            return
        case .desktop:
            hideIsland()
            window.setFrame(clampDesk(window.frame), display: false)
            window.alphaValue = 1
            window.orderFront(nil)
        case .menubar:
            hideIsland()
            window.orderOut(nil)
        }
        model.mode = m
        savePrefs()
    }

    func setLayout(_ style: LayoutStyle) {
        guard model.layout != style else { return }
        detailPopover.performClose(nil)
        model.layout = style
        savePrefs()
        DispatchQueue.main.async {
            self.fitWindow()
            if self.model.mode == .island { self.layoutIsland() }
            self.resizeMenuPopover()
        }
    }

    // ── 拖动 & 点图标看详情 ──

    func whenMouseUp(_ f: @escaping () -> Void) {
        if NSEvent.pressedMouseButtons & 1 == 0 { f(); return }
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { t in
            if NSEvent.pressedMouseButtons & 1 == 0 { t.invalidate(); f() }
        }
    }

    func snapScreen(for f: NSRect) -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        guard let s = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? window.screen
        else { return nil }
        let g = topGeo(s)
        let dx = abs(f.midX - g.centerX)
        let dy = s.visibleFrame.maxY - f.maxY
        return (dx <= 100 && dy <= 80) ? s : nil
    }

    func dragDesk(_ e: NSEvent) {
        let start = window.frame
        let clickPt = e.locationInWindow
        if let gid = groupId(at: clickPt, in: host, rects: deskHitRects),
           model.groups.first(where: { $0.id == gid })?.isDevice == false,
           trackLongPress(e, gid: gid, win: window, view: host, rects: { [unowned self] in self.deskHitRects }) { return }
        window.performDrag(with: e)
        whenMouseUp { [weak self] in
            guard let self else { return }
            let f = self.window.frame
            if hypot(f.minX - start.minX, f.minY - start.minY) <= 3 {
                // 单击：弹出被点图标对应的详情卡片
                self.hitTestAndOpenDetail(at: clickPt, in: self.host, rects: self.deskHitRects)
                return
            }
            self.detailPopover.performClose(nil)
            if let s = self.snapScreen(for: f) {
                self.enterIsland(on: s, animated: true, restore: start)
            } else {
                self.savePrefs()
            }
        }
    }

    func groupId(at windowPoint: NSPoint, in view: NSView, rects: [String: CGRect]) -> String? {
        let pt = CGPoint(x: windowPoint.x, y: view.bounds.height - windowPoint.y)
        return rects.first(where: { $0.value.insetBy(dx: -4, dy: -4).contains(pt) })?.key
    }

    /// 按住某家的圆环（桌面小组件 / 灵动岛共用）：0.4 秒内松手 = 单击看详情；移动超过 4 像素 = 原来的拖动；
    /// 按满 0.4 秒 = 拖动排序。返回 true 表示已经处理完（单击或排序），false 表示交回原来的拖动逻辑。
    func trackLongPress(_ down: NSEvent, gid: String, win: NSWindow, view: NSView, rects: @escaping () -> [String: CGRect]) -> Bool {
        let start = down.locationInWindow
        let deadline = Date().addingTimeInterval(0.4)
        while let ev = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: deadline,
                                       inMode: .eventTracking, dequeue: true) {
            if ev.type == .leftMouseUp {
                hitTestAndOpenDetail(at: start, in: view, rects: rects())
                return true
            }
            let p = ev.locationInWindow
            if hypot(p.x - start.x, p.y - start.y) > 4 { return false }
        }
        dragging = true
        collapseWork?.cancel(); collapseWork = nil
        detailPopover.performClose(nil)
        // 排序期间锁住窗口：桌面小组件开着「拖背景移动窗口」，那是窗口服务器直接处理的，不锁的话整个小组件会跟着走
        let wasMovable = win.isMovable
        let wasMovableByBg = win.isMovableByWindowBackground
        win.isMovable = false
        win.isMovableByWindowBackground = false
        model.beginReorder(gid)
        while let ev = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture,
                                       inMode: .eventTracking, dequeue: true) {
            if ev.type == .leftMouseUp { break }
            let wp = win.convertPoint(fromScreen: NSEvent.mouseLocation)
            let pt = CGPoint(x: wp.x, y: view.bounds.height - wp.y)
            model.reorderDrag(at: pt, rects: rects())
        }
        model.endReorder()
        win.isMovable = wasMovable
        win.isMovableByWindowBackground = wasMovableByBg
        dragging = false
        return true
    }

    func dragIsland(_ e: NSEvent) {
        guard let home = islandRect(expanded: islandState.expanded) else { return }
        let clickPt = e.locationInWindow
        if islandState.expanded,
           let gid = groupId(at: clickPt, in: islandHost, rects: islandHitRects),
           model.groups.first(where: { $0.id == gid })?.isDevice == false,
           trackLongPress(e, gid: gid, win: island, view: islandHost, rects: { [unowned self] in self.islandHitRects }) { return }
        dragging = true
        collapseWork?.cancel(); collapseWork = nil
        island.performDrag(with: e)
        whenMouseUp { [weak self] in
            guard let self else { return }
            self.dragging = false
            let f = self.island.frame
            if hypot(f.minX - home.minX, f.minY - home.minY) <= 3 {
                if self.islandState.expanded {
                    self.hitTestAndOpenDetail(at: clickPt, in: self.islandHost, rects: self.islandHitRects)
                } else if self.mouseOnIsland() {
                    self.expandIsland()   // 不想等的话，点一下就展开
                }
                return
            }
            self.detailPopover.performClose(nil)
            if home.maxY - f.maxY > 50 {
                self.hideIsland()
                var d = self.window.frame
                d.origin.x = f.midX - d.width / 2
                d.origin.y = f.maxY - d.height
                self.window.setFrame(self.clampDesk(d), display: false)
                self.window.alphaValue = 1
                self.window.orderFront(nil)
                self.model.mode = .desktop
                self.savePrefs()
            } else if f.origin != home.origin {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.25
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    self.island.animator().setFrame(home, display: true)
                }
            }
        }
    }

    // ── 菜单栏图标 ──

    func updateStatus() {
        guard let b = statusItem.button else { return }
        let r = model.primary
        let img = NSImage(systemSymbolName: r?.symbol ?? "circle.dashed", accessibilityDescription: loc("Agent 额度", "Agent Widget"))?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))
        img?.isTemplate = true
        b.image = img
        b.imagePosition = .imageLeading
        let t = r?.pct.map { " \(Int($0.rounded()))%" } ?? " —"
        b.attributedTitle = NSAttributedString(string: t, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)])
        b.toolTip = r.map { loc("\($0.fullLabel) 剩余", "\($0.fullLabel) left") + ($0.sub.isEmpty ? "" : loc("，\($0.sub)重置", ", resets in \($0.sub)")) }
    }

    func statusMenu() -> NSMenu {
        let m = NSMenu()
        func item(_ title: String, _ sel: Selector, _ on: Bool = false) {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            i.target = self
            i.state = on ? .on : .off
            m.addItem(i)
        }
        item(loc("展开分组排版", "Grouped Layout"), #selector(menuGrouped), model.layout == .grouped)
        item(loc("紧凑嵌套双环（每家 1 环）", "Compact Layout (one ring per service)"), #selector(menuCompact), model.layout == .compact)
        m.addItem(.separator())
        item(loc("显示桌面小组件", "Show Desktop Widget"), #selector(menuDesktop), model.mode == .desktop)
        item(loc("灵动岛模式", "Dynamic Island Mode"), #selector(menuIsland), model.mode == .island)
        item(loc("只用菜单栏（隐藏桌面小组件）", "Menu Bar Only (hide desktop widget)"), #selector(menuBarOnly), model.mode == .menubar)
        m.addItem(.separator())
        item(loc("✨ 智能任务编排（省额路由）…", "✨ Task Assistant…"), #selector(menuOrchestrator))
        item(loc("立即刷新", "Refresh Now"), #selector(menuRefresh))
        item(loc("管理更多模型（国产 / 海外）…", "Accounts & API Keys…"), #selector(menuProviders))
        let webRoot = NSMenuItem(title: loc("网页登录接入（免找 Key）", "Sign In with Browser"), action: nil, keyEquivalent: "")
        let webSub = NSMenu(title: loc("网页登录接入", "Sign In with Browser"))
        for (title, sel) in [
            (loc("登录 Gemini App…", "Sign In to Gemini App…"), #selector(menuGeminiAppLogin)),
            (loc("登录 Muse…", "Sign In to Muse…"), #selector(menuMuseLogin)),
            (loc("登录 Cursor…", "Sign In to Cursor…"), #selector(menuCursorLogin)),
            (loc("登录 Windsurf…", "Sign In to Windsurf…"), #selector(menuWindsurfLogin)),
            (loc("登录 Trae…", "Sign In to Trae…"), #selector(menuTraeLogin)),
            (loc("登录 GrokBot…", "Sign In to GrokBot…"), #selector(menuGrokBotLogin)),
            (loc("登录 WorkBuddy…", "Sign In to WorkBuddy…"), #selector(menuWorkBuddyLogin)),
        ] {
            let mi = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            mi.target = self
            webSub.addItem(mi)
        }
        webRoot.submenu = webSub
        m.addItem(webRoot)
        item(loc("退出小组件", "Quit Agent Widget"), #selector(menuQuit))
        return m
    }
    @objc func menuGrouped() { setLayout(.grouped) }
    @objc func menuCompact() { setLayout(.compact) }
    @objc func menuDesktop() { setMode(.desktop) }
    @objc func menuIsland() { setMode(.island) }
    @objc func menuBarOnly() { setMode(.menubar) }
    @objc func menuRefresh() { model.runFetcher(force: true) }
    @objc func menuOrchestrator() { openOrchestratorWindow() }
    @objc func menuProviders() { openHelper(args: ["--settings"]) }
    @objc func menuMuseLogin() { openHelper(args: []) }
    @objc func menuCursorLogin() { openHelper(args: ["--cursor"]) }
    @objc func menuWindsurfLogin() { openHelper(args: ["--windsurf"]) }
    @objc func menuTraeLogin() { openHelper(args: ["--trae"]) }
    @objc func menuGrokBotLogin() { openHelper(args: ["--grokbot"]) }
    @objc func menuGeminiAppLogin() { openHelper(args: ["--geminiapp"]) }
    @objc func menuWorkBuddyLogin() { openHelper(args: ["--workbuddy"]) }
    @objc func menuQuit() { NSApp.terminate(nil) }

    @objc func statusClicked(_ sender: NSStatusBarButton) {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            statusItem.menu = statusMenu()
            sender.performClick(nil)
            statusItem.menu = nil
            return
        }
        if popover.isShown { popover.performClose(nil); return }
        if let v = popover.contentViewController?.view {
            v.layoutSubtreeIfNeeded()
            popover.contentSize = v.fittingSize
        }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        model.runFetcher(opened: true)
    }

    // ── 启动 ──

    func applicationDidFinishLaunching(_ notification: Notification) {
        let prefs = Prefs.load()
        if let l = prefs?.layout { model.layout = l }

        host = NSHostingView(rootView: WidgetView(model: model, onFrames: { [weak self] r in self?.deskHitRects = r }))
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        // 拖动由 dragDesk 里的 performDrag 负责；这里关掉窗口服务器自带的「拖背景移动」，否则长按排序时整个小组件会跟着走
        window.isMovableByWindowBackground = false

        islandHost = NSHostingView(rootView: IslandView(model: model, st: islandState, onFrames: { [weak self] r in self?.islandHitRects = r }))
        island = IslandPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 32),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        island.contentView = islandHost
        island.isOpaque = false
        island.backgroundColor = .clear
        island.hasShadow = false
        island.isFloatingPanel = true
        island.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        island.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        island.hidesOnDeactivate = false
        island.becomesKeyOnlyIfNeeded = true
        installTracking()

        detailPopover.behavior = .transient
        detailPopover.animates = true
        detailPopover.appearance = NSAppearance(named: .darkAqua)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "AgentWidgetStatus"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked(_:))
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        popover.behavior = .transient
        popover.animates = true
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.contentViewController = NSHostingController(rootView: PopoverView(model: model))
        updateStatus()

        islandScreenID = prefs?.screen
        if let p = prefs, let x = p.x, let y = p.y {
            window.setFrameTopLeftPoint(NSPoint(x: x, y: y))
        } else if !window.setFrameUsingName("AgentWidget"), let s = NSScreen.main?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: s.maxX - size.width - 24, y: s.maxY - size.height - 24))
        }
        fitWindow()
        window.setFrame(clampDesk(window.frame), display: false)
        switch prefs?.mode ?? .desktop {
        case .desktop: model.mode = .desktop; window.orderFront(nil)
        case .island: enterIsland(on: islandScreen() ?? NSScreen.main!, animated: false)
        case .menubar: model.mode = .menubar
        }

        dragMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self else { return event }
            if event.window === self.window { self.dragDesk(event); return nil }
            if event.window === self.island { self.dragIsland(event); return nil }
            return event
        }

        model.$groups.receive(on: RunLoop.main).sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.updateStatus()
                self.fitWindow()
                if self.model.mode == .island {
                    let row = self.measureRow()
                    if row != self.islandState.rowSize { self.layoutIsland() }
                }
            }
        }.store(in: &subs)

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            if self.model.mode == .island { self.layoutIsland() }
            if self.model.mode == .desktop { self.window.setFrame(self.clampDesk(self.window.frame), display: true) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.islandTick()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if model.mode == .menubar { setMode(.desktop) }
        return false
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
