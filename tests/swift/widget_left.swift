// 直接给"还剩多少"的几家（Antigravity、WorkBuddy 等）的测试，由 tests/test_quota_window.py 编译运行。
// 数据全是编的，写在临时文件夹里，不读真实的 ~/.agent-widget。参数是 quota_left_cases.tsv 的路径。
import Foundation

let now: Double = 1_800_000_000
let totals = ["cursor", "windsurf", "trae", "grokbot", "workbuddy"]
var failures = 0

func check(_ ok: Bool, _ what: String) {
    if !ok { failures += 1; print("失败：\(what)") }
}

/// 把这些文件写进空文件夹，跑一次 reload()，返回每一家的圆环
func rings(_ files: [String: [String: Any]]) throws -> [String: [Ring]] {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("widget_left_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    for (name, content) in files {
        try JSONSerialization.data(withJSONObject: content).write(to: dir.appendingPathComponent(name + ".json"))
    }
    let model = WidgetModel(storageDir: dir, nowProvider: { now }, batteryProvider: { (nil, false) }, startTimers: false)
    model.reload()
    return Dictionary(uniqueKeysWithValues: model.groups.map { ($0.id, $0.rings) })
}

func isSame(_ a: Double?, _ b: Double?) -> Bool {
    guard let a, let b else { return a == nil && b == nil }
    return abs(a - b) < 0.0001
}

func checkTable(_ path: String) throws {
    let lines = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").filter { !$0.hasPrefix("#") }
    check(!lines.isEmpty, "情况表是空的")
    for line in lines {
        let c = line.split(separator: "\t").map(String.init)
        let left = Double(c[1]) ?? .nan
        let resetAt = Double(c[2]).map { now + $0 }   // "-" 转不成数字，就是 nil
        let updated = Double(c[3]).map { now + $0 }
        let expected = Double(c[4])

        var total: [String: Any] = ["remaining_pct": left]
        var bucket: [String: Any] = ["remaining_fraction": left / 100]
        var best: [String: Any] = ["id": "alt", "label": "Alt", "primary_label": "5h", "primary_pct": left]
        if let resetAt { total["resets_at"] = resetAt; bucket["reset_epoch"] = resetAt; best["reset_at"] = resetAt }
        var gemini: [String: Any] = ["quota": ["gemini-5h": bucket, "3p-5h": bucket]]
        var insights: [String: Any] = ["providers": ["kimi": ["accounts": [best], "best_account": best] as [String: Any]]]
        if let updated { total["updated"] = updated; gemini["updated"] = updated; insights["updated"] = updated }

        var files = Dictionary(uniqueKeysWithValues: totals.map { ($0, total) })
        files["gemini"] = gemini
        files["insights"] = insights
        let all = try rings(files)
        for id in totals + ["gemini", "ag3p", "kimi"] {
            guard let ring = all[id]?.first else { check(false, "\(id) 的圆环不见了：\(c[0])"); continue }
            check(isSame(ring.pct, expected), "\(id)，\(c[0])，应该是 \(String(describing: expected))，实际是 \(String(describing: ring.pct))")
            if updated != nil { check(ring.sub.hasSuffix("前更新") == (expected == nil), "\(id) 的小字不对：\(c[0])，\(ring.sub)") }
        }
    }
}

/// 积分和次数是重置之前的就不显示，钱照旧
func checkTexts() throws {
    let old: [String: Any] = ["remaining_pct": 41.0, "resets_at": now - 7200, "updated": now - 9000]
    let onlyCredits = try rings(["workbuddy": ["remaining_credits": 123.0, "resets_at": now - 7200, "updated": now - 9000]])
    check(onlyCredits["workbuddy"]?.first?.pct == nil && onlyCredits["workbuddy"]?.first?.valueText == nil, "只有积分，过期了还显示")
    let known = try rings(["workbuddy": ["remaining_credits": 123.0, "resets_at": now + 7200, "updated": now - 9000]])
    check(known["workbuddy"]?.first?.valueText == "123分", "只有积分，没过期却不显示")

    let requests = old.merging(["remaining_requests": 45.0, "balance": 12.5]) { $1 }
    let trae = try rings(["trae": requests])["trae"] ?? []
    check(trae.count == 2 && trae[0].valueText == nil && trae[0].pct == nil, "次数过期了还显示")
    check(trae.last?.valueText == "$12.5", "钱不该变：\(trae.last?.valueText ?? "没有")")
    let fresh = try rings(["trae": requests.merging(["updated": now - 60]) { $1 }])["trae"] ?? []
    check(fresh.first?.valueText == "45", "重置后查到过的次数应该照原样显示")

    let best: [String: Any] = ["id": "alt", "label": "Alt", "primary_label": "余额", "primary_pct": 41.0, "reset_at": now - 7200, "value_text": "¥12"]
    let money = try rings(["insights": ["updated": now - 9000, "providers": ["kimi": ["accounts": [best], "best_account": best] as [String: Any]]]])
    check(money["kimi"]?.first?.pct == 41 && money["kimi"]?.first?.valueText == "¥12", "多账号里的钱不该变")
}

@main
enum WidgetLeftTest {
    static func main() throws {
        AppLang.isChinese = true
        try checkTable(CommandLine.arguments[1])
        try checkTexts()
        exit(failures == 0 ? 0 : 1)
    }
}
