// Sources/WidgetModel.swift 的 reload() 基准测试与多场景核对，由 tests/test_widget_reload.py 编译运行。
// 默认只比对已有基准文件；仅在显式传入 --record 时才写入基准，平时测试绝不自动重录。
import AppKit
import Foundation
import SwiftUI

private let FIXED_NOW: Double = 1_766_750_400.0 // 2025-12-26 12:00:00 UTC

private func round4(_ v: Double) -> Double {
    (v * 10000.0).rounded() / 10000.0
}

private func colorRGBA(_ color: Color) -> [Double] {
    let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    ns.getRed(&r, green: &g, blue: &b, alpha: &a)
    return [round4(Double(r)), round4(Double(g)), round4(Double(b)), round4(Double(a))]
}

private func serializeRing(_ r: Ring) -> [String: Any] {
    var d: [String: Any] = [
        "id": r.id,
        "label": r.label,
        "fullLabel": r.fullLabel,
        "symbol": r.symbol,
        "color": colorRGBA(r.color),
        "sub": r.sub,
    ]
    d["pct"] = r.pct.map(round4) ?? NSNull()
    d["resetAt"] = r.resetAt.map(round4) ?? NSNull()
    d["valueText"] = r.valueText ?? NSNull()
    return d
}

private func serializeGroup(_ g: ProviderGroup) -> [String: Any] {
    [
        "id": g.id,
        "name": g.name,
        "color": colorRGBA(g.color),
        "symbol": g.symbol,
        "isDevice": g.isDevice,
        "accountCount": g.accountCount,
        "rings": g.rings.map(serializeRing),
    ]
}

private func writeJSON(_ obj: [String: Any], to dir: URL, name: String) throws {
    let data = try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
    try data.write(to: dir.appendingPathComponent(name), options: .atomic)
}

private func withTempDir(_ body: (URL) throws -> [String: Any]) throws -> [String: Any] {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("agent_widget_reload_test_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    return try body(dir)
}

private func snapshotModel(_ model: WidgetModel) -> [String: Any] {
    [
        "groups": model.groups.map(serializeGroup),
        "ringIds": model.rings.map { $0.id },
    ]
}

private func populateAllPresent(in dir: URL) throws {
    try writeJSON([
        "five_hour": ["used_percentage": 32.5, "resets_at": FIXED_NOW + 7200],
        "seven_day": ["used_percentage": 48.25, "resets_at": FIXED_NOW + 259200],
        "updated": FIXED_NOW - 120,
    ], to: dir, name: "claude.json")

    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime]
    let gemWeekISO = iso.string(from: Date(timeIntervalSince1970: FIXED_NOW + 345600))
    try writeJSON([
        "quota": [
            "gemini-5h": ["remaining_fraction": 0.72, "reset_epoch": FIXED_NOW + 5400],
            "gemini-week": ["remaining_fraction": 0.85, "reset_time": gemWeekISO],
            "3p-5h": ["remaining_fraction": 0.60, "reset_in_seconds": 9000],
            "3p-week": ["remaining_fraction": 0.90, "reset_epoch": FIXED_NOW + 432000],
        ],
        "updated": FIXED_NOW - 180,
    ], to: dir, name: "gemini.json")

    try writeJSON([
        "five_hour": ["used_percentage": 20.0, "resets_at": FIXED_NOW + 10800],
        "weekly": ["used_percentage": 55.0, "resets_at": FIXED_NOW + 345600],
        "updated": FIXED_NOW - 60,
    ], to: dir, name: "codex.json")

    try writeJSON([
        "usage": ["used_percentage": 40.0, "resets_at": FIXED_NOW + 14400],
        "topup": ["total": 100.0, "balance": 75.0, "value_label": "75/100"],
        "updated": FIXED_NOW - 300,
    ], to: dir, name: "muse.json")

    try writeJSON([
        "five_hour": ["used_percentage": 15.0, "resets_at": FIXED_NOW + 9000],
        "weekly": ["used_percentage": 35.0, "resets_at": FIXED_NOW + 172800],
        "updated": FIXED_NOW - 90,
    ], to: dir, name: "geminiapp.json")

    try writeJSON([
        "monthly": ["used_percentage": 25.0, "resets_at": FIXED_NOW + 864000],
        "on_demand": ["enabled": true, "used_usd": 12.0, "limit_usd": 50.0, "remaining_usd": 38.0],
        "updated": FIXED_NOW - 240,
    ], to: dir, name: "cursor.json")

    try writeJSON([
        "daily": ["used_percentage": 10.0, "resets_at": FIXED_NOW + 28800],
        "weekly": ["used_percentage": 45.0, "resets_at": FIXED_NOW + 432000],
        "balance": 18.5,
        "updated": FIXED_NOW - 120,
    ], to: dir, name: "windsurf.json")

    try writeJSON([
        "monthly": ["used_percentage": 30.0, "resets_at": FIXED_NOW + 604800],
        "balance": 9.5,
        "currency": "USD",
        "updated": FIXED_NOW - 120,
    ], to: dir, name: "trae.json")

    try writeJSON([
        "weekly": ["used_percentage": 22.0, "resets_at": FIXED_NOW + 259200],
        "balance": 14.0,
        "currency": "USD",
        "updated": FIXED_NOW - 120,
    ], to: dir, name: "grokbot.json")

    try writeJSON([
        "five_hour": ["used_percentage": 18.0, "resets_at": FIXED_NOW + 12600],
        "weekly": ["used_percentage": 33.0, "resets_at": FIXED_NOW + 345600],
        "updated": FIXED_NOW - 60,
    ], to: dir, name: "kimi.json")

    try writeJSON([
        "five_hour": ["used_percentage": 40.0, "remaining_count": 60, "total_count": 100],
        "weekly": ["used_percentage": 50.0, "resets_at": FIXED_NOW + 432000],
        "updated": FIXED_NOW - 60,
    ], to: dir, name: "minimax.json")

    try writeJSON([
        "five_hour": ["used_percentage": 28.0, "resets_at": FIXED_NOW + 7200],
        "secondary": ["label": "月", "used_percentage": 62.0, "resets_at": FIXED_NOW + 1296000],
        "updated": FIXED_NOW - 60,
    ], to: dir, name: "glm.json")

    try writeJSON([
        "balance": 128.4,
        "currency": "CNY",
        "remaining_pct": 80.5,
    ], to: dir, name: "deepseek.json")

    try writeJSON([
        "balance": 42.3,
        "currency": "CNY",
        "remaining_pct": 84.6,
    ], to: dir, name: "siliconflow.json")

    try writeJSON([
        "remaining_credits": 320,
        "total_credits": 500,
        "resets_at": FIXED_NOW + 86400,
    ], to: dir, name: "workbuddy.json")

    try writeJSON([
        "premium": ["used_percentage": 36.0, "resets_at": FIXED_NOW + 1728000],
        "chat": ["used_percentage": 12.0, "resets_at": FIXED_NOW + 1728000],
        "updated": FIXED_NOW - 60,
    ], to: dir, name: "copilot.json")

    try writeJSON([
        "balance": 23.75,
        "remaining_pct": 79.2,
    ], to: dir, name: "openrouter.json")
}

private func runAllScenariosForCurrentLang() throws -> [String: Any] {
    var out: [String: Any] = [:]

    // 1. 全空（有电池）
    out["all_empty"] = try withTempDir { dir in
        let m = WidgetModel(storageDir: dir, nowProvider: { FIXED_NOW }, batteryProvider: { (82.0, false) }, startTimers: false)
        m.reload()
        return snapshotModel(m)
    }

    // 2. 全空（无电池）
    out["all_empty_no_battery"] = try withTempDir { dir in
        let m = WidgetModel(storageDir: dir, nowProvider: { FIXED_NOW }, batteryProvider: { (nil, false) }, startTimers: false)
        m.reload()
        return snapshotModel(m)
    }

    // 3. 18 家全有 + 充电中电池
    out["all_present"] = try withTempDir { dir in
        try populateAllPresent(in: dir)
        let m = WidgetModel(storageDir: dir, nowProvider: { FIXED_NOW }, batteryProvider: { (65.0, true) }, startTimers: false)
        m.reload()
        return snapshotModel(m)
    }

    // 4. 只有部分 + 特殊分支（Claude 仅 7d、Gemini 仅 5h 无 3p、Muse 仅 installed/turns7d、Kimi 余额、Cursor 不限额、Trae 快请、WorkBuddy 无上限）
    out["partial_and_specials"] = try withTempDir { dir in
        try writeJSON([
            "seven_day": ["used_percentage": 22.5, "resets_at": FIXED_NOW + 172800],
            "updated": FIXED_NOW - 60,
        ], to: dir, name: "claude.json")

        try writeJSON([
            "quota": [
                "gemini-5h": ["remaining_fraction": 0.66, "reset_epoch": FIXED_NOW + 3600],
            ],
            "updated": FIXED_NOW - 60,
        ], to: dir, name: "gemini.json")

        try writeJSON([
            "providers": [
                "muse": [
                    "installed": true,
                    "auth_configured": true,
                    "turns_7d": 0,
                ],
            ],
        ], to: dir, name: "insights.json")

        try writeJSON([
            "mode": "balance",
            "balance": 35.5,
            "currency": "CNY",
            "remaining_pct": 71.0,
        ], to: dir, name: "kimi.json")

        try writeJSON([
            "is_unlimited": true,
            "monthly": ["resets_at": FIXED_NOW + 86400],
        ], to: dir, name: "cursor.json")

        try writeJSON([
            "remaining_requests": 180,
            "total_requests": 600,
        ], to: dir, name: "trae.json")

        try writeJSON([
            "remaining_credits": 450,
        ], to: dir, name: "workbuddy.json")

        let m = WidgetModel(storageDir: dir, nowProvider: { FIXED_NOW }, batteryProvider: { (80.0, false) }, startTimers: false)
        m.reload()
        return snapshotModel(m)
    }

    // 5. 多账号（best != default 提升；无主文件仅靠 best 展示；best == default 且主环有数据时保留主环）
    out["multi_account"] = try withTempDir { dir in
        try writeJSON([
            "five_hour": ["used_percentage": 60.0, "resets_at": FIXED_NOW + 3600],
            "updated": FIXED_NOW - 60,
        ], to: dir, name: "claude.json")

        try writeJSON([
            "five_hour": ["used_percentage": 15.0, "resets_at": FIXED_NOW + 7200],
            "updated": FIXED_NOW - 60,
        ], to: dir, name: "codex.json")

        try writeJSON([
            "providers": [
                "claude": [
                    "account_count": 2,
                    "accounts": [
                        ["id": "default", "label": "主号", "primary_pct": 40.0, "is_best": false],
                        ["id": "claude_b2", "label": "备用2", "primary_pct": 92.34567, "secondary_pct": 88.12344, "primary_label": "5h", "secondary_label": "7d", "reset_at": FIXED_NOW + 10800, "is_best": true],
                    ],
                    "best_account": [
                        "id": "claude_b2", "label": "备用2", "primary_pct": 92.34567, "secondary_pct": 88.12344, "primary_label": "5h", "secondary_label": "7d", "reset_at": FIXED_NOW + 10800, "is_best": true,
                    ],
                ],
                "deepseek": [
                    "account_count": 2,
                    "accounts": [
                        ["id": "ds_b2", "label": "工作号", "primary_pct": 70.0, "primary_label": "余额", "value_text": "¥35.0", "is_best": true],
                    ],
                    "best_account": [
                        "id": "ds_b2", "label": "工作号", "primary_pct": 70.0, "primary_label": "余额", "value_text": "¥35.0", "is_best": true,
                    ],
                ],
                "codex": [
                    "account_count": 3,
                    "accounts": [
                        ["id": "default", "label": "主号", "primary_pct": 85.0, "is_best": true],
                        ["id": "codex_b2", "label": "备用2", "primary_pct": 40.0, "is_best": false],
                    ],
                    "best_account": [
                        "id": "default", "label": "主号", "primary_pct": 85.0, "primary_label": "5h", "is_best": true,
                    ],
                ],
                "muse": [
                    "installed": false,
                    "auth_configured": false,
                    "turns_7d": 5,
                ],
            ],
        ], to: dir, name: "insights.json")

        let m = WidgetModel(storageDir: dir, nowProvider: { FIXED_NOW }, batteryProvider: { (90.0, false) }, startTimers: false)
        m.reload()
        return snapshotModel(m)
    }

    // 6. best_account.id == "default" 且主环全是 nil，要换成 best_account 的圆环
    out["multi_account_default_nil_primary"] = try withTempDir { dir in
        try writeJSON([
            "providers": [
                "claude": [
                    "account_count": 2,
                    "accounts": [
                        ["id": "default", "label": "主号", "primary_pct": 84.5, "secondary_pct": 76.25, "primary_label": "5h", "secondary_label": "7d", "reset_at": FIXED_NOW + 7200, "is_best": true],
                    ],
                    "best_account": [
                        "id": "default", "label": "主号", "primary_pct": 84.5, "secondary_pct": 76.25, "primary_label": "5h", "secondary_label": "7d", "reset_at": FIXED_NOW + 7200, "is_best": true,
                    ],
                ],
            ],
        ], to: dir, name: "insights.json")

        let m = WidgetModel(storageDir: dir, nowProvider: { FIXED_NOW }, batteryProvider: { (75.0, false) }, startTimers: false)
        m.reload()
        return snapshotModel(m)
    }

    // 7. config.json 的 show、order 与 "3p" 旧名
    out["config_show_order_and_3p"] = try withTempDir { dir in
        try writeJSON([
            "quota": ["3p-5h": ["remaining_fraction": 0.55, "reset_epoch": FIXED_NOW + 7200]],
            "updated": FIXED_NOW - 60,
        ], to: dir, name: "gemini.json")
        try writeJSON([
            "five_hour": ["used_percentage": 12.0, "resets_at": FIXED_NOW + 7200],
            "updated": FIXED_NOW - 60,
        ], to: dir, name: "codex.json")
        try writeJSON([
            "five_hour": ["used_percentage": 24.0, "resets_at": FIXED_NOW + 7200],
            "updated": FIXED_NOW - 60,
        ], to: dir, name: "kimi.json")
        try writeJSON([
            "monthly": ["used_percentage": 10.0, "resets_at": FIXED_NOW + 86400],
            "updated": FIXED_NOW - 60,
        ], to: dir, name: "cursor.json")
        try writeJSON([
            "show": ["3P", "codex", "mac", "kimi", "unknown_xyz"],
            "order": ["kimi", "ag3p"],
        ], to: dir, name: "config.json")

        let m = WidgetModel(storageDir: dir, nowProvider: { FIXED_NOW }, batteryProvider: { (88.0, false) }, startTimers: false)
        m.reload()
        return snapshotModel(m)
    }

    // 8. config.json 的 show 只写 mac，不触发 AI 兜底
    out["config_show_mac_only"] = try withTempDir { dir in
        try writeJSON(["show": ["mac"]], to: dir, name: "config.json")
        let m = WidgetModel(storageDir: dir, nowProvider: { FIXED_NOW }, batteryProvider: { (70.0, false) }, startTimers: false)
        m.reload()
        return snapshotModel(m)
    }

    // 9. config.json 的 show 写了 kimi 和 codex 但都没有数据（两家结果不同：kimi 空环，codex 2 个占位环）
    out["config_show_missing_data"] = try withTempDir { dir in
        try writeJSON(["show": ["kimi", "codex"]], to: dir, name: "config.json")
        let m = WidgetModel(storageDir: dir, nowProvider: { FIXED_NOW }, batteryProvider: { (70.0, false) }, startTimers: false)
        m.reload()
        return snapshotModel(m)
    }

    // 10. 数字过期（L16：Claude 两窗都超过 30 分钟宽限变 nil 且因 hasQuota 仍保留；Codex 5h 过期、weekly 宽限内 100%；Muse 过期）
    out["expired_stale"] = try withTempDir { dir in
        try writeJSON([
            "five_hour": ["used_percentage": 40.0, "resets_at": FIXED_NOW - 3600],
            "seven_day": ["used_percentage": 20.0, "resets_at": FIXED_NOW - 5400],
            "updated": FIXED_NOW - 7200,
        ], to: dir, name: "claude.json")

        try writeJSON([
            "five_hour": ["used_percentage": 50.0, "resets_at": FIXED_NOW - 5400],
            "weekly": ["used_percentage": 20.0, "resets_at": FIXED_NOW - 600],
            "updated": FIXED_NOW - 10800,
        ], to: dir, name: "codex.json")

        try writeJSON([
            "usage": ["used_percentage": 60.0, "resets_at": FIXED_NOW - 3600],
            "updated": FIXED_NOW - 9000,
        ], to: dir, name: "muse.json")

        let m = WidgetModel(storageDir: dir, nowProvider: { FIXED_NOW }, batteryProvider: { (85.0, false) }, startTimers: false)
        m.reload()
        return snapshotModel(m)
    }

    // 11. beginReorder 之后换掉数据文件再 reload()，groups 和 rings 不能变
    out["reordering_blocks_reload"] = try withTempDir { dir in
        try writeJSON([
            "five_hour": ["used_percentage": 30.0, "resets_at": FIXED_NOW + 7200],
            "updated": FIXED_NOW - 60,
        ], to: dir, name: "claude.json")
        try writeJSON([
            "five_hour": ["used_percentage": 10.0, "resets_at": FIXED_NOW + 7200],
            "updated": FIXED_NOW - 60,
        ], to: dir, name: "kimi.json")

        let m = WidgetModel(storageDir: dir, nowProvider: { FIXED_NOW }, batteryProvider: { (81.0, false) }, startTimers: false)
        m.reload()
        let beforeGroups = m.groups
        let beforeRings = m.rings

        m.beginReorder("claude")
        guard m.reorderingId == "claude" else {
            throw NSError(domain: "WidgetReloadTest", code: 1, userInfo: [NSLocalizedDescriptionKey: "beginReorder did not set reorderingId"])
        }

        // 换掉磁盘上的数据文件
        try writeJSON([
            "five_hour": ["used_percentage": 95.0, "resets_at": FIXED_NOW + 300],
            "updated": FIXED_NOW - 10,
        ], to: dir, name: "claude.json")
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("kimi.json"))
        try writeJSON([
            "balance": 50.0, "currency": "CNY", "remaining_pct": 100.0,
        ], to: dir, name: "deepseek.json")

        m.reload()
        guard m.groups == beforeGroups && m.rings == beforeRings else {
            throw NSError(domain: "WidgetReloadTest", code: 2, userInfo: [NSLocalizedDescriptionKey: "reload() mutated groups or rings during reorder"])
        }
        return snapshotModel(m)
    }

    return out
}

/// config.json 写错时，圆环照常显示，errors.log 里留一行；写对了什么都不记
private func checkBrokenConfig() throws {
    _ = try withTempDir { dir in
        let log = dir.appendingPathComponent("errors.log")
        let m = WidgetModel(storageDir: dir, nowProvider: { FIXED_NOW }, batteryProvider: { (nil, false) }, startTimers: false)
        try writeJSON(["show": ["mac"]], to: dir, name: "config.json")
        try Data("{".utf8).write(to: dir.appendingPathComponent("kimi.json"))
        m.reload()
        let before = FileManager.default.fileExists(atPath: log.path)
        try Data("{\"show\": [\"mac\"".utf8).write(to: dir.appendingPathComponent("config.json"))
        m.reload()
        m.reload()
        let lines = try String(contentsOf: log, encoding: .utf8).split(separator: "\n")
        guard !before, lines.count == 1, lines[0].hasSuffix(" config.json unreadable file"), !m.groups.isEmpty else {
            throw NSError(domain: "WidgetReloadTest", code: 3, userInfo: [NSLocalizedDescriptionKey: "broken config.json: \(before) \(lines)"])
        }
        return [:]
    }
}

@main
enum WidgetReloadTestMain {
    static func main() {
        let args = CommandLine.arguments
        guard args.count >= 2 else {
            fputs("Usage: widget_reload <baseline.json> [--record]\n", stderr)
            exit(2)
        }
        let baselineURL = URL(fileURLWithPath: args[1])
        let recordMode = args.contains("--record")

        do {
            AppLang.isChinese = true
            let zh = try runAllScenariosForCurrentLang()
            AppLang.isChinese = false
            let en = try runAllScenariosForCurrentLang()

            let actual: [String: Any] = ["zh": zh, "en": en]
            let actualData = try JSONSerialization.data(withJSONObject: actual, options: [.prettyPrinted, .sortedKeys])
            guard let actualStr = String(data: actualData, encoding: .utf8) else {
                fputs("Failed to encode actual JSON as UTF-8\n", stderr)
                exit(1)
            }

            if recordMode {
                try FileManager.default.createDirectory(at: baselineURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try (actualStr + "\n").write(to: baselineURL, atomically: true, encoding: .utf8)
                print("Recorded baseline -> \(baselineURL.path)")
                exit(0)
            }

            guard FileManager.default.fileExists(atPath: baselineURL.path) else {
                fputs("FAIL: baseline file missing: \(baselineURL.path)\n", stderr)
                exit(1)
            }
            let expectedStr = try String(contentsOf: baselineURL, encoding: .utf8)
                .trimmingCharacters(in: .newlines)
            if actualStr != expectedStr {
                let aLines = actualStr.components(separatedBy: "\n")
                let eLines = expectedStr.components(separatedBy: "\n")
                let maxLines = max(aLines.count, eLines.count)
                for i in 0..<maxLines {
                    let a = i < aLines.count ? aLines[i] : "<EOF>"
                    let e = i < eLines.count ? eLines[i] : "<EOF>"
                    if a != e {
                        fputs("FAIL: baseline mismatch at line \(i + 1)\n  expected: \(e)\n  actual:   \(a)\n", stderr)
                        break
                    }
                }
                exit(1)
            }
            try checkBrokenConfig()
            print("PASS: all 11 reload() scenarios (zh + en) matched baseline byte-for-byte.")
        } catch {
            fputs("ERROR: \(error)\n", stderr)
            exit(1)
        }
    }
}
