// 主程序的数据结构、主题色、时间/金额格式化与位置偏好持久化。
import Foundation
import SwiftUI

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
