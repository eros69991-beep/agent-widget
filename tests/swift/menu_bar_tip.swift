// Sources/MenuBarTip.swift 的单元测试，由 tests/test_menu_bar_tip.py 编译运行。
// 先列出旧写法会拼出的错句并确认新写法不会再出现，再覆盖 5 类小字及边界情况（中英文）。
import Foundation

private let NOW: Double = 1_766_750_400.0
private var failures = 0

private func expectEq(_ actual: String, _ expected: String, _ name: String) {
    if actual != expected {
        fputs("FAIL [\(name)]\n  expected: \(expected)\n  actual:   \(actual)\n", stderr)
        failures += 1
    }
}

private func expectNeq(_ actual: String, _ forbidden: String, _ name: String) {
    if actual == forbidden {
        fputs("FAIL [\(name)] produced forbidden legacy string: \(forbidden)\n", stderr)
        failures += 1
    }
}

/// 还原修复前 main.swift L478 的旧拼接公式，仅用于对照证明旧写法会拼出这些错句。
private func legacyBrokenTip(fullLabel: String, sub: String, isChinese: Bool) -> String {
    let prefix = isChinese ? "\(fullLabel) 剩余" : "\(fullLabel) left"
    if sub.isEmpty { return prefix }
    return prefix + (isChinese ? "，\(sub)重置" : ", resets in \(sub)")
}

@main
enum MenuBarTipTestMain {
    static func main() {
        // ── 第一部分：先列出旧写法会拼出的错句，确认新写法不会再拼错 ──
        do {
            // 1. L16 过期后的“多久前更新”
            let oldZhStale = legacyBrokenTip(fullLabel: "Claude 5h", sub: "2小时前更新", isChinese: true)
            expectEq(oldZhStale, "Claude 5h 剩余，2小时前更新重置", "legacy zh stale repro")
            let newZhStale = menuBarToolTip(fullLabel: "Claude 5h", pct: nil, sub: "2小时前更新", resetAt: NOW - 3600, now: NOW, isChinese: true)
            expectNeq(newZhStale, oldZhStale, "no legacy zh stale")
            expectEq(newZhStale, "Claude 5h，2小时前更新", "new zh stale")

            let oldEnStale = legacyBrokenTip(fullLabel: "Claude 5h", sub: "2h ago", isChinese: false)
            expectEq(oldEnStale, "Claude 5h left, resets in 2h ago", "legacy en stale repro")
            let newEnStale = menuBarToolTip(fullLabel: "Claude 5h", pct: nil, sub: "2h ago", resetAt: NOW - 3600, now: NOW, isChinese: false)
            expectNeq(newEnStale, oldEnStale, "no legacy en stale")
            expectEq(newEnStale, "Claude 5h, updated 2h ago", "new en stale")

            // 2. 已重置
            let oldZhReset = legacyBrokenTip(fullLabel: "Claude 5h", sub: "已重置", isChinese: true)
            expectEq(oldZhReset, "Claude 5h 剩余，已重置重置", "legacy zh reset repro")
            let newZhReset = menuBarToolTip(fullLabel: "Claude 5h", pct: 100, sub: "已重置", resetAt: NOW - 60, now: NOW, isChinese: true)
            expectNeq(newZhReset, oldZhReset, "no legacy zh reset")
            expectEq(newZhReset, "Claude 5h 剩余，已重置", "new zh reset")

            let oldEnReset = legacyBrokenTip(fullLabel: "Claude 5h", sub: "Reset", isChinese: false)
            expectEq(oldEnReset, "Claude 5h left, resets in Reset", "legacy en reset repro")
            let newEnReset = menuBarToolTip(fullLabel: "Claude 5h", pct: 100, sub: "Reset", resetAt: NOW - 60, now: NOW, isChinese: false)
            expectNeq(newEnReset, oldEnReset, "no legacy en reset")
            expectEq(newEnReset, "Claude 5h left, just reset", "new en reset")

            // 3. 账号名（已包含在 fullLabel 中）
            let oldZhAcc = legacyBrokenTip(fullLabel: "DeepSeek（工作号）", sub: "工作号", isChinese: true)
            expectEq(oldZhAcc, "DeepSeek（工作号） 剩余，工作号重置", "legacy zh account repro")
            let newZhAcc = menuBarToolTip(fullLabel: "DeepSeek（工作号）", pct: 70, sub: "工作号", resetAt: nil, now: NOW, isChinese: true)
            expectNeq(newZhAcc, oldZhAcc, "no legacy zh account")
            expectEq(newZhAcc, "DeepSeek（工作号） 剩余", "new zh account dedup")

            let oldEnAcc = legacyBrokenTip(fullLabel: "DeepSeek (Work)", sub: "Work", isChinese: false)
            expectEq(oldEnAcc, "DeepSeek (Work) left, resets in Work", "legacy en account repro")
            let newEnAcc = menuBarToolTip(fullLabel: "DeepSeek (Work)", pct: 70, sub: "Work", resetAt: nil, now: NOW, isChinese: false)
            expectNeq(newEnAcc, oldEnAcc, "no legacy en account")
            expectEq(newEnAcc, "DeepSeek (Work) left", "new en account dedup")

            // 4. Muse 不限额 / Trae 月余额（带未来 resetAt，但小字不是倒计时）
            let oldZhUnlim = legacyBrokenTip(fullLabel: "Muse 额度", sub: "不限额", isChinese: true)
            expectEq(oldZhUnlim, "Muse 额度 剩余，不限额重置", "legacy zh unlimited repro")
            let newZhUnlim = menuBarToolTip(fullLabel: "Muse 额度", pct: 100, sub: "不限额", resetAt: NOW + 86400, now: NOW, isChinese: true)
            expectNeq(newZhUnlim, oldZhUnlim, "no legacy zh unlimited")
            expectEq(newZhUnlim, "Muse 额度 剩余，不限额", "new zh unlimited")

            let oldEnUnlim = legacyBrokenTip(fullLabel: "Muse Quota", sub: "Unlimited", isChinese: false)
            expectEq(oldEnUnlim, "Muse Quota left, resets in Unlimited", "legacy en unlimited repro")
            let newEnUnlim = menuBarToolTip(fullLabel: "Muse Quota", pct: 100, sub: "Unlimited", resetAt: NOW + 86400, now: NOW, isChinese: false)
            expectNeq(newEnUnlim, oldEnUnlim, "no legacy en unlimited")
            expectEq(newEnUnlim, "Muse Quota left, Unlimited", "new en unlimited")
        }

        // ── 第二部分：5 类小字的完整中英文与边界情况 ──

        // 1. 倒计时（天时 / 时分 / 分）
        expectEq(menuBarToolTip(fullLabel: "Claude 5h", pct: 68, sub: "4时22分后", resetAt: NOW + 15720, now: NOW, isChinese: true),
                 "Claude 5h 剩余，4时22分后重置", "zh countdown h+m")
        expectEq(menuBarToolTip(fullLabel: "Claude 7天", pct: 52, sub: "2天3时后", resetAt: NOW + 183600, now: NOW, isChinese: true),
                 "Claude 7天 剩余，2天3时后重置", "zh countdown d+h")
        expectEq(menuBarToolTip(fullLabel: "Codex 5h", pct: 90, sub: "15分后", resetAt: NOW + 900, now: NOW, isChinese: true),
                 "Codex 5h 剩余，15分后重置", "zh countdown m")

        expectEq(menuBarToolTip(fullLabel: "Claude 5h", pct: 68, sub: "4h 22m", resetAt: NOW + 15720, now: NOW, isChinese: false),
                 "Claude 5h left, resets in 4h 22m", "en countdown h+m")
        expectEq(menuBarToolTip(fullLabel: "Claude 7d", pct: 52, sub: "2d 3h", resetAt: NOW + 183600, now: NOW, isChinese: false),
                 "Claude 7d left, resets in 2d 3h", "en countdown d+h")
        expectEq(menuBarToolTip(fullLabel: "Codex 5h", pct: 90, sub: "15m", resetAt: NOW + 900, now: NOW, isChinese: false),
                 "Codex 5h left, resets in 15m", "en countdown m")

        // 倒计时边界：resetAt <= now 或 nil 时不当成未来倒计时
        expectEq(menuBarToolTip(fullLabel: "Claude 5h", pct: 68, sub: "15分后", resetAt: NOW, now: NOW, isChinese: true),
                 "Claude 5h 剩余，15分后", "zh countdown boundary resetAt == now")
        expectEq(menuBarToolTip(fullLabel: "Claude 5h", pct: 68, sub: "15m", resetAt: nil, now: NOW, isChinese: false),
                 "Claude 5h left, 15m", "en countdown boundary resetAt == nil")

        // 2. 多久前更新（分钟 / 小时 / 天）
        expectEq(menuBarToolTip(fullLabel: "Claude 5h", pct: nil, sub: "45分钟前更新", resetAt: NOW - 2700, now: NOW, isChinese: true),
                 "Claude 5h，45分钟前更新", "zh stale minutes")
        expectEq(menuBarToolTip(fullLabel: "Codex 5h", pct: nil, sub: "3天前更新", resetAt: NOW - 259200, now: NOW, isChinese: true),
                 "Codex 5h，3天前更新", "zh stale days")
        expectEq(menuBarToolTip(fullLabel: "Claude 5h", pct: nil, sub: "45m ago", resetAt: NOW - 2700, now: NOW, isChinese: false),
                 "Claude 5h, updated 45m ago", "en stale minutes")
        expectEq(menuBarToolTip(fullLabel: "Codex 5h", pct: nil, sub: "3d ago", resetAt: NOW - 259200, now: NOW, isChinese: false),
                 "Codex 5h, updated 3d ago", "en stale days")

        // 3. 空小字（有百分比 / 无百分比 / 纯空白）
        expectEq(menuBarToolTip(fullLabel: "Mac 电量", pct: 82, sub: "", resetAt: nil, now: NOW, isChinese: true),
                 "Mac 电量 剩余", "zh empty sub with pct")
        expectEq(menuBarToolTip(fullLabel: "Mac Battery", pct: 82, sub: "", resetAt: nil, now: NOW, isChinese: false),
                 "Mac Battery left", "en empty sub with pct")
        expectEq(menuBarToolTip(fullLabel: "Claude 5h", pct: nil, sub: "", resetAt: nil, now: NOW, isChinese: true),
                 "Claude 5h，暂无数据", "zh empty sub nil pct")
        expectEq(menuBarToolTip(fullLabel: "Claude 5h", pct: nil, sub: "   ", resetAt: nil, now: NOW, isChinese: false),
                 "Claude 5h, no data yet", "en whitespace sub nil pct")

        // 4. 账号名与其他说明（不含在 fullLabel 时保留但不加“重置”；含在 fullLabel 时不重复）
        expectEq(menuBarToolTip(fullLabel: "DeepSeek 余额", pct: 70, sub: "工作号", resetAt: nil, now: NOW, isChinese: true),
                 "DeepSeek 余额 剩余，工作号", "zh account not in fullLabel")
        expectEq(menuBarToolTip(fullLabel: "DeepSeek Balance", pct: 70, sub: "Work", resetAt: nil, now: NOW, isChinese: false),
                 "DeepSeek Balance left, Work", "en account not in fullLabel")
        expectEq(menuBarToolTip(fullLabel: "硅基流动余额", pct: 84, sub: "余额", resetAt: nil, now: NOW, isChinese: true),
                 "硅基流动余额 剩余", "zh duplicate word in fullLabel")
        expectEq(menuBarToolTip(fullLabel: "SiliconFlow Balance", pct: 84, sub: "Balance", resetAt: nil, now: NOW, isChinese: false),
                 "SiliconFlow Balance left", "en duplicate word in fullLabel")
        expectEq(menuBarToolTip(fullLabel: "Kimi 余额", pct: 71, sub: "Moonshot", resetAt: nil, now: NOW, isChinese: true),
                 "Kimi 余额 剩余，Moonshot", "zh other note Moonshot")
        expectEq(menuBarToolTip(fullLabel: "Trae 余额", pct: 80, sub: "月余额", resetAt: NOW + 86400, now: NOW, isChinese: true),
                 "Trae 余额 剩余，月余额", "zh Trae monthly balance with future resetAt")
        expectEq(menuBarToolTip(fullLabel: "Trae Balance", pct: 80, sub: "Monthly balance", resetAt: NOW + 86400, now: NOW, isChinese: false),
                 "Trae Balance left, Monthly balance", "en Trae monthly balance with future resetAt")
        expectEq(menuBarToolTip(fullLabel: "Muse", pct: nil, sub: "点此登录", resetAt: nil, now: NOW, isChinese: true),
                 "Muse，点此登录", "zh nil pct sign in prompt")
        expectEq(menuBarToolTip(fullLabel: "Muse", pct: nil, sub: "Sign in", resetAt: nil, now: NOW, isChinese: false),
                 "Muse, Sign in", "en nil pct sign in prompt")

        if failures > 0 {
            fputs("Total failures: \(failures)\n", stderr)
            exit(1)
        }
        print("PASS: all MenuBarTip assertions passed.")
    }
}
