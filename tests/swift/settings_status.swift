// Sources/SettingsStatus.swift 的单元测试（L22），由 tests/test_settings_status.py 编译运行。
// 只使用内存编造数据与系统临时目录，绝不碰真实的 ~/.agent-widget、钥匙串或废纸篓。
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
        fputs("FAIL [\(name)] matched legacy stale output: \(forbidden)\n", stderr)
        failures += 1
    }
}

private func expectNil<T>(_ actual: T?, _ name: String) {
    if actual != nil {
        fputs("FAIL [\(name)]: expected nil, got \(actual!)\n", stderr)
        failures += 1
    }
}

private func expectNotNil<T>(_ actual: T?, _ name: String) {
    if actual == nil {
        fputs("FAIL [\(name)]: expected non-nil, got nil\n", stderr)
        failures += 1
    }
}

private func testLegacyStaleProblems() {
    let oldReset = NOW - 3600 // 超过 30 分钟宽限
    let oldUpdated = NOW - 7200

    AppLang.isChinese = true
    // 旧写法会直接算 100 - 40 = 60%
    let legacyMuse = "已同步（剩 \(Int((100.0 - 40.0).rounded()))%）"
    let museActual = museSettingsStatus(
        data: ["usage": ["used_percentage": 40.0, "resets_at": oldReset], "updated": oldUpdated],
        state: ["logged_in": true],
        now: NOW
    )
    expectNeq(museActual, legacyMuse, "legacy muse stale zh")
    expectEq(museActual, "已登录，等待更新", "muse stale zh")

    // 旧写法 WorkBuddy 直接显示 320/500 积分
    let wbActual = workbuddySettingsStatus(
        data: ["remaining_credits": 320.0, "total_credits": 500.0, "resets_at": oldReset, "updated": oldUpdated],
        state: ["logged_in": true],
        now: NOW
    )
    expectNeq(wbActual, "已同步（剩 320/500 积分）", "legacy wb stale zh")
    expectEq(wbActual, "已登录，等待更新", "wb stale zh")

    // 旧写法附加账号 gemini-5h 直接显示 42%
    let agExtra = extraAccountStatus(
        data: ["quota": ["gemini-5h": ["remaining_fraction": 0.42, "reset_epoch": oldReset]], "updated": oldUpdated],
        state: [:],
        kind: "cli",
        now: NOW
    )
    expectNeq(agExtra, "已同步（5h 剩 42%）", "legacy extra ag stale zh")
    expectEq(agExtra, "已登录，等待更新", "extra ag stale zh")

    AppLang.isChinese = false
    let museEn = museSettingsStatus(
        data: ["usage": ["used_percentage": 40.0, "resets_at": oldReset], "updated": oldUpdated],
        state: ["logged_in": true],
        now: NOW
    )
    expectNeq(museEn, "Synced (60% left)", "legacy muse stale en")
    expectEq(museEn, "Signed in, waiting for new data", "muse stale en")
}

private func testProvidersBothLanguages() {
    let futureReset = NOW + 7200
    let graceReset = NOW - 600        // 30 分钟宽限内
    let expiredReset = NOW - 3600     // 超过 30 分钟宽限
    let oldUpdated = NOW - 7200
    let freshUpdated = NOW - 60       // 在 graceReset / expiredReset 之后更新过

    for isZh in [true, false] {
        AppLang.isChinese = isZh
        let tag = isZh ? "zh" : "en"
        let waiting = isZh ? "已登录，等待更新" : "Signed in, waiting for new data"
        let signedIn = isZh ? "已登录" : "Signed in"
        let notSignedIn = isZh ? "未登录" : "Not signed in"

        // 1. Muse
        expectEq(
            museSettingsStatus(data: ["usage": ["used_percentage": 35.0, "resets_at": futureReset], "updated": freshUpdated], state: [:], now: NOW),
            isZh ? "已同步（剩 65%）" : "Synced (65% left)",
            "muse fresh \(tag)"
        )
        expectEq(
            museSettingsStatus(data: ["usage": ["used_percentage": 35.0, "resets_at": graceReset], "updated": oldUpdated], state: [:], now: NOW),
            isZh ? "已同步（剩 100%）" : "Synced (100% left)",
            "muse grace \(tag)"
        )
        expectEq(
            museSettingsStatus(data: ["usage": ["used_percentage": 35.0, "resets_at": expiredReset], "updated": oldUpdated], state: [:], now: NOW),
            waiting,
            "muse expired \(tag)"
        )
        expectEq(museSettingsStatus(data: [:], state: ["logged_in": true], now: NOW), signedIn, "muse signed in \(tag)")
        expectEq(museSettingsStatus(data: [:], state: [:], now: NOW), notSignedIn, "muse signed out \(tag)")

        // 2. WorkBuddy (credits)
        expectEq(
            workbuddySettingsStatus(data: ["remaining_credits": 320.0, "total_credits": 500.0, "resets_at": futureReset, "updated": freshUpdated], state: [:], now: NOW),
            isZh ? "已同步（剩 320/500 积分）" : "Synced (320/500 credits left)",
            "wb fresh with total \(tag)"
        )
        expectEq(
            workbuddySettingsStatus(data: ["remaining_credits": 320.0, "resets_at": futureReset, "updated": freshUpdated], state: [:], now: NOW),
            isZh ? "已同步（剩 320 积分）" : "Synced (320 credits left)",
            "wb fresh no total \(tag)"
        )
        expectEq(
            workbuddySettingsStatus(data: ["remaining_credits": 320.0, "total_credits": 500.0, "resets_at": graceReset, "updated": oldUpdated], state: [:], now: NOW),
            isZh ? "已同步（剩 500/500 积分）" : "Synced (500/500 credits left)",
            "wb grace with total \(tag)"
        )
        expectEq(
            workbuddySettingsStatus(data: ["remaining_credits": 320.0, "resets_at": graceReset, "updated": oldUpdated], state: [:], now: NOW),
            isZh ? "已同步（剩 100%）" : "Synced (100% left)",
            "wb grace no total \(tag)"
        )
        expectEq(
            workbuddySettingsStatus(data: ["remaining_credits": 320.0, "total_credits": 500.0, "resets_at": expiredReset, "updated": oldUpdated], state: [:], now: NOW),
            waiting,
            "wb expired \(tag)"
        )
        // 重置之后查到过：数字是真的，照原样用
        expectEq(
            workbuddySettingsStatus(data: ["remaining_credits": 410.0, "total_credits": 500.0, "resets_at": expiredReset, "updated": freshUpdated], state: [:], now: NOW),
            isZh ? "已同步（剩 410/500 积分）" : "Synced (410/500 credits left)",
            "wb updated after reset \(tag)"
        )

        // 3. GrokBot (weekly / remaining_pct / balance)
        expectEq(
            grokbotSettingsStatus(data: ["weekly": ["used_percentage": 22.0, "resets_at": futureReset], "remaining_pct": 78.0, "updated": freshUpdated], state: [:], now: NOW),
            isZh ? "已同步（周池剩 78%）" : "Synced (weekly: 78% left)",
            "gb weekly fresh \(tag)"
        )
        // weekly 过期时不能漏到 remaining_pct
        expectEq(
            grokbotSettingsStatus(data: ["weekly": ["used_percentage": 22.0, "resets_at": expiredReset], "remaining_pct": 78.0, "updated": oldUpdated], state: [:], now: NOW),
            waiting,
            "gb weekly expired does not leak remaining_pct \(tag)"
        )
        expectEq(
            grokbotSettingsStatus(data: ["remaining_pct": 64.0, "resets_at": futureReset, "updated": freshUpdated], state: [:], now: NOW),
            isZh ? "已同步（剩 64%）" : "Synced (64% left)",
            "gb pct fresh \(tag)"
        )
        expectEq(
            grokbotSettingsStatus(data: ["remaining_pct": 64.0, "resets_at": expiredReset, "updated": oldUpdated], state: [:], now: NOW),
            waiting,
            "gb pct expired \(tag)"
        )
        // 余额不会到点重置
        expectEq(
            grokbotSettingsStatus(data: ["balance": 14.5, "resets_at": expiredReset, "updated": oldUpdated], state: [:], now: NOW),
            isZh ? "已同步（$14.50）" : "Synced ($14.50)",
            "gb balance never expires \(tag)"
        )

        // 4. Gemini App (five_hour + weekly)
        expectEq(
            geminiAppSettingsStatus(
                data: [
                    "five_hour": ["used_percentage": 25.0, "resets_at": futureReset],
                    "weekly": ["used_percentage": 40.0, "resets_at": futureReset],
                    "updated": freshUpdated,
                ],
                state: [:],
                now: NOW
            ),
            isZh ? "已同步（5 小时剩 75%，本周剩 60%）" : "Synced (5h: 75% left, week: 60% left)",
            "ga both fresh \(tag)"
        )
        // 5h 过期、周未过期 -> 只显示有效的周窗口
        expectEq(
            geminiAppSettingsStatus(
                data: [
                    "five_hour": ["used_percentage": 25.0, "resets_at": expiredReset],
                    "weekly": ["used_percentage": 40.0, "resets_at": futureReset],
                    "updated": oldUpdated,
                ],
                state: [:],
                now: NOW
            ),
            isZh ? "已同步（本周剩 60%）" : "Synced (week: 60% left)",
            "ga 5h expired week valid \(tag)"
        )
        // 两窗都过期 -> 等待更新
        expectEq(
            geminiAppSettingsStatus(
                data: [
                    "five_hour": ["used_percentage": 25.0, "resets_at": expiredReset],
                    "weekly": ["used_percentage": 40.0, "resets_at": expiredReset],
                    "updated": oldUpdated,
                ],
                state: [:],
                now: NOW
            ),
            waiting,
            "ga both expired \(tag)"
        )

        // 5. Cursor (is_unlimited / monthly with inner or outer resets_at / remaining_pct)
        expectEq(
            cursorSettingsStatus(data: ["is_unlimited": true, "resets_at": expiredReset, "updated": oldUpdated], state: [:], now: NOW),
            isZh ? "已同步（不限额）" : "Synced (unlimited)",
            "cursor unlimited \(tag)"
        )
        expectEq(
            cursorSettingsStatus(data: ["monthly": ["used_percentage": 30.0], "resets_at": futureReset, "updated": freshUpdated], state: [:], now: NOW),
            isZh ? "已同步（套餐剩 70%）" : "Synced (plan: 70% left)",
            "cursor monthly outer reset fresh \(tag)"
        )
        expectEq(
            cursorSettingsStatus(data: ["monthly": ["used_percentage": 30.0], "resets_at": expiredReset, "remaining_pct": 70.0, "updated": oldUpdated], state: [:], now: NOW),
            waiting,
            "cursor monthly outer reset expired \(tag)"
        )
        expectEq(
            cursorSettingsStatus(data: ["remaining_pct": 55.0, "resets_at": expiredReset, "updated": oldUpdated], state: [:], now: NOW),
            waiting,
            "cursor pct expired \(tag)"
        )

        // 6. Windsurf (daily / weekly / remaining_pct)
        expectEq(
            windsurfSettingsStatus(data: ["daily": ["used_percentage": 15.0, "resets_at": futureReset], "updated": freshUpdated], state: [:], now: NOW),
            isZh ? "已同步（日额剩 85%）" : "Synced (daily: 85% left)",
            "ws daily fresh \(tag)"
        )
        // daily 过期但 weekly 有效 -> 显示 weekly
        expectEq(
            windsurfSettingsStatus(
                data: [
                    "daily": ["used_percentage": 15.0, "resets_at": expiredReset],
                    "weekly": ["used_percentage": 45.0, "resets_at": futureReset],
                    "remaining_pct": 85.0,
                    "updated": oldUpdated,
                ],
                state: [:],
                now: NOW
            ),
            isZh ? "已同步（周额剩 55%）" : "Synced (weekly: 55% left)",
            "ws daily expired weekly valid \(tag)"
        )
        // daily & weekly 都过期 -> 不漏到 remaining_pct
        expectEq(
            windsurfSettingsStatus(
                data: [
                    "daily": ["used_percentage": 15.0, "resets_at": expiredReset],
                    "weekly": ["used_percentage": 45.0, "resets_at": expiredReset],
                    "remaining_pct": 85.0,
                    "updated": oldUpdated,
                ],
                state: [:],
                now: NOW
            ),
            waiting,
            "ws both expired \(tag)"
        )
        expectEq(
            windsurfSettingsStatus(data: ["remaining_pct": 40.0, "resets_at": expiredReset, "updated": oldUpdated], state: [:], now: NOW),
            waiting,
            "ws pct expired \(tag)"
        )

        // 7. Trae (remaining_requests / monthly / remaining_pct / balance)
        expectEq(
            traeSettingsStatus(data: ["remaining_requests": 180.0, "total_requests": 600.0, "resets_at": futureReset, "updated": freshUpdated], state: [:], now: NOW),
            isZh ? "已同步（剩 180/600 次）" : "Synced (180/600 requests left)",
            "trae req fresh \(tag)"
        )
        expectEq(
            traeSettingsStatus(data: ["remaining_requests": 180.0, "total_requests": 600.0, "resets_at": graceReset, "updated": oldUpdated], state: [:], now: NOW),
            isZh ? "已同步（剩 600/600 次）" : "Synced (600/600 requests left)",
            "trae req grace \(tag)"
        )
        expectEq(
            traeSettingsStatus(data: ["remaining_requests": 180.0, "total_requests": 600.0, "resets_at": expiredReset, "updated": oldUpdated], state: [:], now: NOW),
            waiting,
            "trae req expired \(tag)"
        )
        expectEq(
            traeSettingsStatus(data: ["monthly": ["used_percentage": 20.0, "resets_at": futureReset], "updated": freshUpdated], state: [:], now: NOW),
            isZh ? "已同步（月额剩 80%）" : "Synced (monthly: 80% left)",
            "trae monthly fresh \(tag)"
        )
        expectEq(
            traeSettingsStatus(data: ["monthly": ["used_percentage": 20.0, "resets_at": expiredReset], "remaining_pct": 80.0, "updated": oldUpdated], state: [:], now: NOW),
            waiting,
            "trae monthly expired \(tag)"
        )
        expectEq(
            traeSettingsStatus(data: ["balance": 9.25, "resets_at": expiredReset, "updated": oldUpdated], state: [:], now: NOW),
            isZh ? "已同步（$9.25）" : "Synced ($9.25)",
            "trae balance never expires \(tag)"
        )

        // 8. 附加账号（覆盖全部 8 个分支）
        expectEq(
            extraAccountStatus(data: ["five_hour": ["used_percentage": 25.0, "resets_at": futureReset], "updated": freshUpdated], state: [:], kind: "cli", now: NOW),
            isZh ? "已同步（5h 剩 75%）" : "Synced (5h: 75% left)",
            "extra 5h fresh \(tag)"
        )
        expectEq(
            extraAccountStatus(data: ["five_hour": ["used_percentage": 25.0, "resets_at": expiredReset], "updated": oldUpdated], state: [:], kind: "cli", now: NOW),
            waiting,
            "extra 5h expired \(tag)"
        )
        // Antigravity gemini-5h: reset_time ISO8601 与 reset_in_seconds
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let expiredISO = iso.string(from: Date(timeIntervalSince1970: expiredReset))
        expectEq(
            extraAccountStatus(data: ["quota": ["gemini-5h": ["remaining_fraction": 0.72, "reset_time": expiredISO]], "updated": oldUpdated], state: [:], kind: "cli", now: NOW),
            waiting,
            "extra ag reset_time expired \(tag)"
        )
        expectEq(
            extraAccountStatus(data: ["quota": ["gemini-5h": ["remaining_fraction": 0.72, "reset_in_seconds": 600.0]], "updated": oldUpdated], state: [:], kind: "cli", now: NOW),
            waiting,
            "extra ag reset_in_seconds expired \(tag)"
        )
        expectEq(
            extraAccountStatus(data: ["quota": ["gemini-5h": ["remaining_fraction": 0.72, "reset_epoch": futureReset]], "updated": freshUpdated], state: [:], kind: "cli", now: NOW),
            isZh ? "已同步（5h 剩 72%）" : "Synced (5h: 72% left)",
            "extra ag fresh \(tag)"
        )
        expectEq(
            extraAccountStatus(data: ["monthly": ["used_percentage": 10.0], "resets_at": expiredReset, "updated": oldUpdated], state: [:], kind: "web", now: NOW),
            waiting,
            "extra monthly outer reset expired \(tag)"
        )
        expectEq(
            extraAccountStatus(data: ["weekly": ["used_percentage": 30.0, "resets_at": expiredReset], "updated": oldUpdated], state: [:], kind: "web", now: NOW),
            waiting,
            "extra weekly expired \(tag)"
        )
        expectEq(
            extraAccountStatus(data: ["usage": ["used_percentage": 50.0, "resets_at": expiredReset], "updated": oldUpdated], state: [:], kind: "web", now: NOW),
            waiting,
            "extra usage expired \(tag)"
        )
        // 余额不过期
        expectEq(
            extraAccountStatus(data: ["balance": 48.5, "currency": "CNY", "resets_at": expiredReset, "updated": oldUpdated], state: [:], kind: "key", now: NOW),
            isZh ? "已同步（¥48.50）" : "Synced (¥48.50)",
            "extra balance CNY never expires \(tag)"
        )
        expectEq(
            extraAccountStatus(data: ["remaining_pct": 66.0, "resets_at": expiredReset, "updated": oldUpdated], state: [:], kind: "web", now: NOW),
            waiting,
            "extra pct expired \(tag)"
        )
        expectEq(
            extraAccountStatus(data: [:], state: ["logged_in": true], kind: "web", now: NOW),
            signedIn,
            "extra web signed in \(tag)"
        )
        expectEq(
            extraAccountStatus(data: [:], state: [:], kind: "cli", now: NOW),
            isZh ? "待登录 / 待同步" : "Not signed in / not synced",
            "extra default \(tag)"
        )
    }
}

private func testCleanupSafetyChecks() throws {
    // 1. storeUUID 校验
    expectNotNil(validWebStoreUUID("550E8400-E29B-41D4-A716-446655440000"), "valid UUID uppercase")
    expectNotNil(validWebStoreUUID("550e8400-e29b-41d4-a716-446655440000"), "valid UUID lowercase")
    expectNil(validWebStoreUUID(""), "empty storeUUID")
    expectNil(validWebStoreUUID("   "), "whitespace storeUUID")
    expectNil(validWebStoreUUID("default"), "invalid storeUUID 'default'")
    expectNil(validWebStoreUUID("not-a-valid-uuid"), "invalid storeUUID text")

    // 2. CLI 目录安全校验（全在临时目录里构造真实目录与符号链接）
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("agent_widget_l22_test_\(UUID().uuidString)")
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    let fakeHome = root.appendingPathComponent("fake_home")
    let fakeDataDir = fakeHome.appendingPathComponent(".agent-widget")
    let accountsDir = fakeDataDir.appendingPathComponent("accounts")
    let fakeClaudeDir = fakeHome.appendingPathComponent(".claude")
    let outsideDir = root.appendingPathComponent("outside_secret")
    let acc1Dir = accountsDir.appendingPathComponent("claude_1111aaaa")
    let acc2Dir = accountsDir.appendingPathComponent("claude_2222bbbb")

    for dir in [fakeClaudeDir, outsideDir, acc1Dir, acc2Dir] {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    // 合法目录
    let ok = safeCLIAccountDir(configDir: acc1Dir.path, accountId: "claude_1111aaaa", dataDir: fakeDataDir)
    expectNotNil(ok, "valid cli dir")
    let okTrailing = safeCLIAccountDir(configDir: acc1Dir.path + "/", accountId: "claude_1111aaaa", dataDir: fakeDataDir)
    expectNotNil(okTrailing, "valid cli dir trailing slash")

    // 所有危险路径必须返回 nil
    expectNil(safeCLIAccountDir(configDir: "", accountId: "claude_1111aaaa", dataDir: fakeDataDir), "empty configDir")
    expectNil(safeCLIAccountDir(configDir: "accounts/claude_1111aaaa", accountId: "claude_1111aaaa", dataDir: fakeDataDir), "relative configDir")
    expectNil(safeCLIAccountDir(configDir: accountsDir.path + "/..", accountId: "claude_1111aaaa", dataDir: fakeDataDir), "parent dotdot")
    expectNil(safeCLIAccountDir(configDir: acc1Dir.path + "/../claude_2222bbbb", accountId: "claude_1111aaaa", dataDir: fakeDataDir), "dotdot into sibling account")
    expectNil(safeCLIAccountDir(configDir: acc1Dir.path + "/../..", accountId: "claude_1111aaaa", dataDir: fakeDataDir), "dotdot up to dataDir")
    expectNil(safeCLIAccountDir(configDir: "/", accountId: "claude_1111aaaa", dataDir: fakeDataDir), "root dir /")
    expectNil(safeCLIAccountDir(configDir: fakeHome.path, accountId: "claude_1111aaaa", dataDir: fakeDataDir), "home dir")
    expectNil(safeCLIAccountDir(configDir: fakeClaudeDir.path, accountId: "claude_1111aaaa", dataDir: fakeDataDir), "~/.claude")
    expectNil(safeCLIAccountDir(configDir: fakeDataDir.path, accountId: "claude_1111aaaa", dataDir: fakeDataDir), "dataDir itself")
    expectNil(safeCLIAccountDir(configDir: accountsDir.path, accountId: "claude_1111aaaa", dataDir: fakeDataDir), "accounts dir itself")
    expectNil(safeCLIAccountDir(configDir: acc2Dir.path, accountId: "claude_1111aaaa", dataDir: fakeDataDir), "other account dir")
    expectNil(safeCLIAccountDir(configDir: acc1Dir.appendingPathComponent("sub").path, accountId: "claude_1111aaaa", dataDir: fakeDataDir), "subdir inside account")

    // 危险 accountId
    expectNil(safeCLIAccountDir(configDir: acc1Dir.path, accountId: "", dataDir: fakeDataDir), "empty accountId")
    expectNil(safeCLIAccountDir(configDir: accountsDir.path + "/..", accountId: "..", dataDir: fakeDataDir), "dotdot accountId")
    expectNil(safeCLIAccountDir(configDir: accountsDir.path + "/.", accountId: ".", dataDir: fakeDataDir), "dot accountId")
    expectNil(safeCLIAccountDir(configDir: fakeClaudeDir.path, accountId: "../../.claude", dataDir: fakeDataDir), "slash traversal accountId")
    expectNil(safeCLIAccountDir(configDir: accountsDir.path + "/a/b", accountId: "a/b", dataDir: fakeDataDir), "slash accountId")

    // 符号链接指出去（目标存在）
    let symAcc = accountsDir.appendingPathComponent("claude_symlink1")
    try fm.createSymbolicLink(at: symAcc, withDestinationURL: outsideDir)
    expectNil(safeCLIAccountDir(configDir: symAcc.path, accountId: "claude_symlink1", dataDir: fakeDataDir), "symlink pointing outside")

    // 悬空符号链接（目标不存在）
    let danglingSym = accountsDir.appendingPathComponent("claude_dangling")
    try fm.createSymbolicLink(at: danglingSym, withDestinationURL: outsideDir.appendingPathComponent("nonexistent"))
    expectNil(safeCLIAccountDir(configDir: danglingSym.path, accountId: "claude_dangling", dataDir: fakeDataDir), "dangling symlink")

    // accounts 本身是符号链接指出去
    let fakeDataDir2 = root.appendingPathComponent("data_with_sym_accounts")
    try fm.createDirectory(at: fakeDataDir2, withIntermediateDirectories: true)
    let symAccounts = fakeDataDir2.appendingPathComponent("accounts")
    try fm.createSymbolicLink(at: symAccounts, withDestinationURL: outsideDir)
    let insideOutside = outsideDir.appendingPathComponent("claude_3333cccc")
    try fm.createDirectory(at: insideOutside, withIntermediateDirectories: true)
    expectNil(
        safeCLIAccountDir(configDir: symAccounts.appendingPathComponent("claude_3333cccc").path, accountId: "claude_3333cccc", dataDir: fakeDataDir2),
        "accounts itself is symlink"
    )
}

@main
enum SettingsStatusTestMain {
    static func main() {
        do {
            testLegacyStaleProblems()
            testProvidersBothLanguages()
            try testCleanupSafetyChecks()
        } catch {
            fputs("ERROR: \(error)\n", stderr)
            exit(1)
        }
        if failures > 0 {
            fputs("Total failures: \(failures)\n", stderr)
            exit(1)
        }
        print("PASS: all SettingsStatus and cleanup safety assertions passed.")
    }
}
