// 额度数据加载、各家圆环构建、拖动排序与定时拉取模型。
import Combine
import IOKit.ps
import SwiftUI

final class WidgetModel: ObservableObject {
    @Published var groups: [ProviderGroup] = []
    @Published var rings: [Ring] = []
    @Published var insights: [String: ProviderInsight] = [:]
    @Published var mode: Mode = .desktop
    @Published var layout: LayoutStyle = .grouped
    private let storageDir: URL
    private let nowProvider: () -> Double
    private let batteryProvider: (() -> (Double?, Bool))?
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
        saveJSON(cfg, to: storageDir.appendingPathComponent("config.json"), name: "config.json", options: [.prettyPrinted], logIn: storageDir)
    }

    init(
        storageDir: URL = dataDir,
        nowProvider: @escaping () -> Double = { Date().timeIntervalSince1970 },
        batteryProvider: (() -> (Double?, Bool))? = nil,
        startTimers: Bool = true
    ) {
        self.storageDir = storageDir
        self.nowProvider = nowProvider
        self.batteryProvider = batteryProvider
        if startTimers {
            reload()
            runFetcher()
            uiTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.reload() }
            fetchTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.runFetcher() }
        }
    }

    /// opened：用户刚点开灵动岛或菜单栏。Claude 平时很少查，靠这个在用户要看的时候马上查
    func runFetcher(force: Bool = false, opened: Bool = false) {
        let script = storageDir.appendingPathComponent("fetcher.py").path
        if fetching, opened { openedWhileFetching = true }   // 正在查就排队，不然这次点开等于没查
        guard !fetching, FileManager.default.fileExists(atPath: script) else { return }
        let logDir = storageDir
        fetching = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            p.environment = ProcessInfo.processInfo.environment.merging(["AGENT_WIDGET_LANG": AppLang.isChinese ? "zh" : "en"]) { $1 }
            p.arguments = [script] + (force ? ["--force"] : opened ? ["--opened"] : [])
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            runAndWait(p, name: "fetcher.py", logIn: logDir)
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
        let url = storageDir.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        // 这个文件是用户手写的，写错了要能查到；其他文件坏了，scripts/common.py 的 load 会记
        if object == nil, name == "config.json" { logProblem(name, "unreadable file", in: storageDir) }
        return object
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
        let s = Int(t - nowProvider())
        if s <= 0 { return loc("已重置", "Reset") }
        let h = s / 3600, m = (s % 3600) / 60
        if h >= 24 { return loc("\(h / 24)天\(h % 24)时后", "\(h / 24)d \(h % 24)h") }
        if h > 0 { return loc("\(h)时\(m)分后", "\(h)h \(m)m") }
        return loc("\(m)分后", "\(m)m")
    }

    private func updatedAgo(_ t: Double?) -> String {
        guard let t else { return "" }
        let m = max(0, Int(nowProvider() - t)) / 60
        if m >= 48 * 60 { return loc("\(m / 1440)天前更新", "\(m / 1440)d ago") }
        if m >= 60 { return loc("\(m / 60)小时前更新", "\(m / 60)h ago") }
        return loc("\(m)分钟前更新", "\(m)m ago")
    }

    /// 一个窗口的圆环显示什么：剩余百分比和下面的小字。太久没查到新数字时，百分比是 nil，小字写多久前更新的
    private func windowDisplay(used: Double, reset: Double?, updated: Double?) -> (pct: Double?, sub: String) {
        let pct = remainingPercent(used: used, resetAt: reset, updated: updated, now: nowProvider())
        return (pct, pct == nil ? updatedAgo(updated) : countdown(reset))
    }

    /// 有的服务直接给"还剩多少"。重置之前的旧数字不能用，text（积分、次数）也一样
    private func leftDisplay(_ left: Double, reset: Double?, updated: Double?, text: String? = nil) -> (pct: Double?, sub: String, text: String?) {
        let now = nowProvider()
        let pct = remainingPercent(left: left, resetAt: reset, updated: updated, now: now)
        let isOld = isFromBeforeReset(resetAt: reset, updated: updated, now: now)
        return (pct, pct == nil ? updatedAgo(updated) : countdown(reset), isOld ? nil : text)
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
        let updated = num(d["updated"])
        if reset == nil, let sec = num(b["reset_in_seconds"]), let updated { reset = updated + sec }
        // 重置之后查到过：数字是真的，只是没给新的重置时间
        if let r = reset, nowProvider() > r, pct == nil || !isFromBeforeReset(resetAt: r, updated: updated, now: nowProvider()) { reset = nil }
        let shown = pct.map { leftDisplay($0, reset: reset, updated: updated) }
        return Ring(id: id, label: label, fullLabel: "\(fullPrefix) \(label)", symbol: symbol, pct: shown?.pct, color: color,
                    sub: shown?.sub ?? countdown(reset), resetAt: reset)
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
        let shown = leftDisplay(finalPct ?? 100.0, reset: reset, updated: num(d["updated"]), text: vt)
        var sub = shown.sub
        if reset == nil, let r = rem {
            if let t = tot, t > 0 { sub = loc("剩\(Int(r))/\(Int(t))", "\(Int(r))/\(Int(t)) left") } else { sub = loc("剩\(Int(r))分", "\(Int(r)) cr left") }
        }
        return [Ring(id: "wb-main", label: loc("积分", "Credits"), fullLabel: loc("WorkBuddy 积分", "WorkBuddy Credits"), symbol: "briefcase.fill",
                     pct: shown.pct, color: workbuddyGreen, sub: sub, resetAt: reset, valueText: shown.text)]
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
            let shown = leftDisplay(pct, reset: reset, updated: num(d["updated"]))
            list.append(Ring(id: "gb-week", label: loc("周池", "Weekly"), fullLabel: loc("GrokBot 周额度池", "GrokBot Weekly Pool"), symbol: "atom",
                             pct: shown.pct, color: grokGold, sub: shown.sub, resetAt: reset))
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
            let shown = leftDisplay(pct, reset: reset, updated: num(d["updated"]))
            list.append(Ring(id: "cur-plan", label: loc("月额", "Monthly"), fullLabel: loc("Cursor 套餐额度", "Cursor Plan"), symbol: "cursorarrow.rays",
                             pct: shown.pct, color: cursorTint, sub: shown.sub, resetAt: reset))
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
            let shown = leftDisplay(pct, reset: reset, updated: num(d["updated"]))
            list.append(Ring(id: "ws-main", label: loc("额度", "Quota"), fullLabel: loc("Windsurf 额度", "Windsurf Quota"), symbol: "wind",
                             pct: shown.pct, color: windsurfAqua, sub: shown.sub, resetAt: reset))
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
            let shown = leftDisplay(pct, reset: reset, updated: num(d["updated"]), text: "\(Int(rem.rounded()))")
            let sub = reset != nil ? shown.sub : (tot != nil ? "/\(Int(tot!))" : loc("快请", "Fast"))
            list.append(Ring(id: "tr-req", label: loc("快请", "Fast"), fullLabel: "Trae Fast Requests", symbol: "bolt.horizontal.fill",
                             pct: shown.pct, color: traeCoral, sub: sub, resetAt: reset, valueText: shown.text))
        } else if let pct = num(d["remaining_pct"]) {
            let reset = num(d["resets_at"])
            let shown = leftDisplay(pct, reset: reset, updated: num(d["updated"]))
            list.append(Ring(id: "tr-main", label: loc("月额", "Monthly"), fullLabel: loc("Trae 月度额度", "Trae Monthly"), symbol: "bolt.horizontal.fill",
                             pct: shown.pct, color: traeCoral, sub: shown.sub, resetAt: reset))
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

    private struct ProviderRow {
        let id: String
        let name: String
        let color: Color
        let symbol: String
        let rings: [Ring]
        let hasData: Bool
    }

    private static let fallbackProviderIds = ["claude", "gemini", "codex"]

    private func row(_ id: String, _ name: String, _ color: Color, _ symbol: String,
                     _ rings: [Ring], hasData: Bool? = nil) -> ProviderRow {
        ProviderRow(id: id, name: name, color: color, symbol: symbol,
                    rings: rings, hasData: hasData ?? !rings.isEmpty)
    }

    func reload() {
        let loadedInsights = loadInsights()
        let (bat, onAC) = batteryProvider?() ?? battery()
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

        // 18 家服务统一收在一张表里（顺序即默认展示顺序；以后加一家只加一行）
        let rows: [ProviderRow] = [
            row("claude",      "Claude",                       clay,            "asterisk",                    claudeRings,       hasData: claudeRings.contains { $0.hasQuota }),
            row("geminiapp",   "Gemini App",                   geminiAppOrchid, "text.bubble.fill",            geminiAppRings()),
            row("gemini",      "AG Gemini",                    geminiBlue,      "sparkle",                     geminiRings,       hasData: geminiRings.contains { $0.hasQuota }),
            row("ag3p",        "AG Claude/GPT",                ag3pPurple,      "sparkles",                    ag3pRings,         hasData: !ag3pReal.isEmpty),
            row("codex",       "Codex",                        codexSilver,     codeSymbol,                    codexRings,        hasData: !codexReal.isEmpty),
            row("muse",        "Muse",                         museTeal,        museSymbol,                    museRingList,      hasData: museHasQuota || (museIns?.installed == true) || ((museIns?.turns7d ?? 0) > 0)),
            row("cursor",      "Cursor",                       cursorTint,      "cursorarrow.rays",            cursorRings()),
            row("windsurf",    "Windsurf",                     windsurfAqua,    "wind",                        windsurfRings()),
            row("trae",        "Trae",                         traeCoral,       "bolt.horizontal.fill",        traeRings()),
            row("grokbot",     "GrokBot",                      grokGold,        "atom",                        grokbotRings()),
            row("kimi",        "Kimi",                         kimiCyan,        "moon.stars.fill",             kimiRings()),
            row("minimax",     "MiniMax",                      minimaxCoral,    "waveform.circle.fill",        minimaxRings()),
            row("glm",         loc("智谱GLM", "Zhipu GLM"),    glmIndigo,       "cube.fill",                   glmRings()),
            row("deepseek",    "DeepSeek",                     deepseekBlue,    "magnifyingglass.circle.fill", deepseekRings()),
            row("siliconflow", loc("硅基流动", "SiliconFlow"), siliconPurple,   "cpu.fill",                    siliconflowRings()),
            row("workbuddy",   "WorkBuddy",                    workbuddyGreen,  "briefcase.fill",              workbuddyRings()),
            row("copilot",     "Copilot",                      copilotMint,     "cpu",                         copilotRings()),
            row("openrouter",  "OpenRouter",                   openrouterAmber, "arrow.triangle.branch",       openrouterRings()),
        ]
        var providerGroups: [String: ProviderGroup] = [:]
        var has: [String: Bool] = [:]
        for item in rows {
            providerGroups[item.id] = ProviderGroup(id: item.id, name: item.name, color: item.color,
                                                    symbol: item.symbol, rings: item.rings, isDevice: false)
            has[item.id] = item.hasData
        }
        // 多账号汇总：角标显示 ×N，桌面主环自动展示「余量最足」的那个账号
        let insightsUpdated = num(readJSON("insights.json")?["updated"])
        for (pid, ins) in loadedInsights {
            guard var g = providerGroups[pid], !ins.accounts.isEmpty else { continue }
            let cnt = max(1, ins.accountCount)
            g.accountCount = cnt
            if let best = ins.bestAccount {
                has[pid] = true
                if best.id != "default" || g.rings.isEmpty || g.rings.allSatisfy({ $0.pct == nil }) {
                    var bestPct = best.primaryPct
                    var bestSub = best.resetAt != nil ? countdown(best.resetAt) : best.label
                    // 有文字的（钱、不限、积分）照旧显示：汇总里分不出哪些会重置
                    if best.valueText.isEmpty, best.resetAt != nil, let left = bestPct {
                        let shown = leftDisplay(left, reset: best.resetAt, updated: insightsUpdated)
                        bestPct = shown.pct
                        bestSub = shown.sub
                    }
                    var promoted: [Ring] = []
                    promoted.append(Ring(
                        id: "\(pid)-best-1",
                        label: best.primaryLabel,
                        fullLabel: loc("\(g.name)（\(best.label)）", "\(g.name) (\(best.label))"),
                        symbol: g.symbol,
                        pct: bestPct,
                        color: g.color,
                        sub: bestSub,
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
        let all = rows.map { $0.id }
        let rawWant = ((readJSON("config.json")?["show"] as? [String]) ?? []).map { $0.lowercased() }
        // 兼容把 "3p" 写成 "ag3p"
        let want = rawWant.map { $0 == "3p" ? "ag3p" : $0 }
        var order = want.filter { providerGroups[$0] != nil }
        var showMac = want.contains("mac")
        if order.isEmpty && !showMac {
            showMac = true
            order = all.filter { has[$0] == true }
            if order.isEmpty { order = Self.fallbackProviderIds }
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
