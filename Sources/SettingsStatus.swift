// 设置窗口的状态文字计算（结合 QuotaWindow 过期规则）与删除附加账号时的路径/UUID 安全校验（纯逻辑，不碰界面与真实目录）。
import Foundation

private func settingsNum(_ v: Any?) -> Double? {
    if let d = v as? Double { return d }
    if let i = v as? Int { return Double(i) }
    if let n = v as? NSNumber { return n.doubleValue }
    if let s = v as? String { return Double(s) }
    return nil
}

private func settingsParseDate(_ s: String) -> Double? {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: s) { return d.timeIntervalSince1970 }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)?.timeIntervalSince1970
}

private func waitingForNewDataStatus() -> String {
    loc("已登录，等待更新", "Signed in, waiting for new data")
}

private func signedInOrNotStatus(_ state: [String: Any]) -> String {
    if (state["logged_in"] as? Bool) == true {
        return loc("已登录", "Signed in")
    }
    return loc("未登录", "Not signed in")
}

private func countRemainingStatus(
    rem: Double,
    tot: Double?,
    resetAt: Double?,
    updated: Double?,
    now: Double,
    zhUnit: String,
    enUnit: String
) -> String {
    if isFromBeforeReset(resetAt: resetAt, updated: updated, now: now) {
        guard remainingPercent(left: 0, resetAt: resetAt, updated: updated, now: now) != nil else {
            return waitingForNewDataStatus()
        }
        if let tot, tot > 0 {
            return loc("已同步（剩 \(Int(tot))/\(Int(tot)) \(zhUnit)）", "Synced (\(Int(tot))/\(Int(tot)) \(enUnit) left)")
        }
        return loc("已同步（剩 100%）", "Synced (100% left)")
    }
    if let tot, tot > 0 {
        return loc("已同步（剩 \(Int(rem))/\(Int(tot)) \(zhUnit)）", "Synced (\(Int(rem))/\(Int(tot)) \(enUnit) left)")
    }
    return loc("已同步（剩 \(Int(rem)) \(zhUnit)）", "Synced (\(Int(rem)) \(enUnit) left)")
}

func museSettingsStatus(data: [String: Any], state: [String: Any], now: Double) -> String {
    let updated = settingsNum(data["updated"])
    if let u = data["usage"] as? [String: Any], let used = settingsNum(u["used_percentage"]) {
        guard let pct = remainingPercent(used: used, resetAt: settingsNum(u["resets_at"]), updated: updated, now: now) else {
            return waitingForNewDataStatus()
        }
        return loc("已同步（剩 \(Int(pct.rounded()))%）", "Synced (\(Int(pct.rounded()))% left)")
    }
    return signedInOrNotStatus(state)
}

func workbuddySettingsStatus(data: [String: Any], state: [String: Any], now: Double) -> String {
    let updated = settingsNum(data["updated"])
    if let rem = settingsNum(data["remaining_credits"]) {
        return countRemainingStatus(
            rem: rem,
            tot: settingsNum(data["total_credits"]),
            resetAt: settingsNum(data["resets_at"]),
            updated: updated,
            now: now,
            zhUnit: "积分",
            enUnit: "credits"
        )
    }
    return signedInOrNotStatus(state)
}

func grokbotSettingsStatus(data: [String: Any], state: [String: Any], now: Double) -> String {
    let updated = settingsNum(data["updated"])
    if let w = data["weekly"] as? [String: Any], let used = settingsNum(w["used_percentage"]) {
        guard let pct = remainingPercent(used: used, resetAt: settingsNum(w["resets_at"]), updated: updated, now: now) else {
            return waitingForNewDataStatus()
        }
        return loc("已同步（周池剩 \(Int(pct.rounded()))%）", "Synced (weekly: \(Int(pct.rounded()))% left)")
    }
    if let pct = settingsNum(data["remaining_pct"]) {
        guard let shown = remainingPercent(left: pct, resetAt: settingsNum(data["resets_at"]), updated: updated, now: now) else {
            return waitingForNewDataStatus()
        }
        return loc("已同步（剩 \(Int(shown.rounded()))%）", "Synced (\(Int(shown.rounded()))% left)")
    }
    if let bal = settingsNum(data["balance"]) {
        return String(format: loc("已同步（$%.2f）", "Synced ($%.2f)"), bal)
    }
    return signedInOrNotStatus(state)
}

func geminiAppSettingsStatus(data: [String: Any], state: [String: Any], now: Double) -> String {
    let updated = settingsNum(data["updated"])
    let fh = data["five_hour"] as? [String: Any]
    let wk = data["weekly"] as? [String: Any]
    let used5 = settingsNum(fh?["used_percentage"])
    let usedW = settingsNum(wk?["used_percentage"])
    if used5 != nil || usedW != nil {
        let left5 = used5.flatMap { remainingPercent(used: $0, resetAt: settingsNum(fh?["resets_at"]), updated: updated, now: now) }
            .map { Int($0.rounded()) }
        let leftW = usedW.flatMap { remainingPercent(used: $0, resetAt: settingsNum(wk?["resets_at"]), updated: updated, now: now) }
            .map { Int($0.rounded()) }
        if left5 != nil || leftW != nil {
            let parts = [
                left5.map { loc("5 小时剩 \($0)%", "5h: \($0)% left") },
                leftW.map { loc("本周剩 \($0)%", "week: \($0)% left") },
            ].compactMap { $0 }
            return loc("已同步（", "Synced (") + parts.joined(separator: loc("，", ", ")) + loc("）", ")")
        }
        return waitingForNewDataStatus()
    }
    return signedInOrNotStatus(state)
}

func cursorSettingsStatus(data: [String: Any], state: [String: Any], now: Double) -> String {
    let updated = settingsNum(data["updated"])
    if (data["is_unlimited"] as? Bool) == true {
        return loc("已同步（不限额）", "Synced (unlimited)")
    }
    if let m = data["monthly"] as? [String: Any], let used = settingsNum(m["used_percentage"]) {
        let reset = settingsNum(m["resets_at"]) ?? settingsNum(data["resets_at"])
        guard let pct = remainingPercent(used: used, resetAt: reset, updated: updated, now: now) else {
            return waitingForNewDataStatus()
        }
        return loc("已同步（套餐剩 \(Int(pct.rounded()))%）", "Synced (plan: \(Int(pct.rounded()))% left)")
    }
    if let pct = settingsNum(data["remaining_pct"]) {
        guard let shown = remainingPercent(left: pct, resetAt: settingsNum(data["resets_at"]), updated: updated, now: now) else {
            return waitingForNewDataStatus()
        }
        return loc("已同步（剩 \(Int(shown.rounded()))%）", "Synced (\(Int(shown.rounded()))% left)")
    }
    return signedInOrNotStatus(state)
}

func windsurfSettingsStatus(data: [String: Any], state: [String: Any], now: Double) -> String {
    let updated = settingsNum(data["updated"])
    let day = data["daily"] as? [String: Any]
    let wk = data["weekly"] as? [String: Any]
    let dayU = settingsNum(day?["used_percentage"])
    let wkU = settingsNum(wk?["used_percentage"])
    if dayU != nil || wkU != nil {
        if let u = dayU, let pct = remainingPercent(used: u, resetAt: settingsNum(day?["resets_at"]), updated: updated, now: now) {
            return loc("已同步（日额剩 \(Int(pct.rounded()))%）", "Synced (daily: \(Int(pct.rounded()))% left)")
        }
        if let u = wkU, let pct = remainingPercent(used: u, resetAt: settingsNum(wk?["resets_at"]), updated: updated, now: now) {
            return loc("已同步（周额剩 \(Int(pct.rounded()))%）", "Synced (weekly: \(Int(pct.rounded()))% left)")
        }
        return waitingForNewDataStatus()
    }
    if let pct = settingsNum(data["remaining_pct"]) {
        guard let shown = remainingPercent(left: pct, resetAt: settingsNum(data["resets_at"]), updated: updated, now: now) else {
            return waitingForNewDataStatus()
        }
        return loc("已同步（剩 \(Int(shown.rounded()))%）", "Synced (\(Int(shown.rounded()))% left)")
    }
    return signedInOrNotStatus(state)
}

func traeSettingsStatus(data: [String: Any], state: [String: Any], now: Double) -> String {
    let updated = settingsNum(data["updated"])
    if let rem = settingsNum(data["remaining_requests"]) {
        return countRemainingStatus(
            rem: rem,
            tot: settingsNum(data["total_requests"]),
            resetAt: settingsNum(data["resets_at"]),
            updated: updated,
            now: now,
            zhUnit: "次",
            enUnit: "requests"
        )
    }
    if let m = data["monthly"] as? [String: Any], let used = settingsNum(m["used_percentage"]) {
        guard let pct = remainingPercent(used: used, resetAt: settingsNum(m["resets_at"]), updated: updated, now: now) else {
            return waitingForNewDataStatus()
        }
        return loc("已同步（月额剩 \(Int(pct.rounded()))%）", "Synced (monthly: \(Int(pct.rounded()))% left)")
    }
    if let pct = settingsNum(data["remaining_pct"]) {
        guard let shown = remainingPercent(left: pct, resetAt: settingsNum(data["resets_at"]), updated: updated, now: now) else {
            return waitingForNewDataStatus()
        }
        return loc("已同步（剩 \(Int(shown.rounded()))%）", "Synced (\(Int(shown.rounded()))% left)")
    }
    if let bal = settingsNum(data["balance"]) {
        return String(format: loc("已同步（$%.2f）", "Synced ($%.2f)"), bal)
    }
    return signedInOrNotStatus(state)
}

func extraAccountStatus(data: [String: Any], state: [String: Any], kind: String, now: Double) -> String {
    let updated = settingsNum(data["updated"])
    if let fh = data["five_hour"] as? [String: Any], let u = settingsNum(fh["used_percentage"]) {
        guard let pct = remainingPercent(used: u, resetAt: settingsNum(fh["resets_at"]), updated: updated, now: now) else {
            return waitingForNewDataStatus()
        }
        return loc("已同步（5h 剩 \(Int(pct.rounded()))%）", "Synced (5h: \(Int(pct.rounded()))% left)")
    }
    if let q = data["quota"] as? [String: Any],
       let g5 = q["gemini-5h"] as? [String: Any],
       let rf = settingsNum(g5["remaining_fraction"]) {
        var reset = settingsNum(g5["reset_epoch"])
        if reset == nil, let s = g5["reset_time"] as? String { reset = settingsParseDate(s) }
        if reset == nil, let sec = settingsNum(g5["reset_in_seconds"]), let updated { reset = updated + sec }
        guard let pct = remainingPercent(left: rf * 100.0, resetAt: reset, updated: updated, now: now) else {
            return waitingForNewDataStatus()
        }
        return loc("已同步（5h 剩 \(Int(pct.rounded()))%）", "Synced (5h: \(Int(pct.rounded()))% left)")
    }
    if let m = data["monthly"] as? [String: Any], let u = settingsNum(m["used_percentage"]) {
        let reset = settingsNum(m["resets_at"]) ?? settingsNum(data["resets_at"])
        guard let pct = remainingPercent(used: u, resetAt: reset, updated: updated, now: now) else {
            return waitingForNewDataStatus()
        }
        return loc("已同步（月额剩 \(Int(pct.rounded()))%）", "Synced (monthly: \(Int(pct.rounded()))% left)")
    }
    if let w = data["weekly"] as? [String: Any], let u = settingsNum(w["used_percentage"]) {
        guard let pct = remainingPercent(used: u, resetAt: settingsNum(w["resets_at"]), updated: updated, now: now) else {
            return waitingForNewDataStatus()
        }
        return loc("已同步（周额剩 \(Int(pct.rounded()))%）", "Synced (weekly: \(Int(pct.rounded()))% left)")
    }
    if let uo = data["usage"] as? [String: Any], let u = settingsNum(uo["used_percentage"]) {
        guard let pct = remainingPercent(used: u, resetAt: settingsNum(uo["resets_at"]), updated: updated, now: now) else {
            return waitingForNewDataStatus()
        }
        return loc("已同步（剩 \(Int(pct.rounded()))%）", "Synced (\(Int(pct.rounded()))% left)")
    }
    if let bal = settingsNum(data["balance"]) {
        let cur = ((data["currency"] as? String) ?? "CNY") == "CNY" ? "¥" : "$"
        return String(format: loc("已同步（%@%.2f）", "Synced (%@%.2f)"), cur, bal)
    }
    if let pct = settingsNum(data["remaining_pct"]) {
        guard let shown = remainingPercent(left: pct, resetAt: settingsNum(data["resets_at"]), updated: updated, now: now) else {
            return waitingForNewDataStatus()
        }
        return loc("已同步（剩 \(Int(shown.rounded()))%）", "Synced (\(Int(shown.rounded()))% left)")
    }
    if kind == "web" && (state["logged_in"] as? Bool) == true {
        return loc("已登录", "Signed in")
    }
    return loc("待登录 / 待同步", "Not signed in / not synced")
}

/// 校验网页附加账号的 storeUUID：空字符串或非法 UUID 一律返回 nil，避免误删默认数据存储。
func validWebStoreUUID(_ raw: String) -> UUID? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    return UUID(uuidString: trimmed)
}

/// 校验 CLI 附加账号目录：规范化并解析符号链接后，必须正好是 `<dataDir>/accounts/<accountId>` 这一层，
/// 且本身和 `accounts` 都不是符号链接指出去；不符合一律返回 nil，绝不动手。
func safeCLIAccountDir(configDir: String, accountId: String, dataDir: URL) -> URL? {
    guard !configDir.isEmpty, configDir.hasPrefix("/") else { return nil }
    guard !accountId.isEmpty,
          accountId != ".",
          accountId != "..",
          accountId.trimmingCharacters(in: .whitespacesAndNewlines) == accountId,
          !accountId.contains("/"),
          !accountId.contains("\\"),
          !accountId.contains("\0") else {
        return nil
    }

    let accountsStd = dataDir.appendingPathComponent("accounts", isDirectory: true).standardizedFileURL
    let expectedStd = accountsStd.appendingPathComponent(accountId, isDirectory: true).standardizedFileURL
    let actualStd = URL(fileURLWithPath: configDir).standardizedFileURL

    guard actualStd.path == expectedStd.path,
          actualStd.deletingLastPathComponent().path == accountsStd.path,
          actualStd.lastPathComponent == accountId else {
        return nil
    }

    let fm = FileManager.default
    if let attrs = try? fm.attributesOfItem(atPath: accountsStd.path),
       (attrs[.type] as? FileAttributeType) == .typeSymbolicLink {
        return nil
    }
    if let attrs = try? fm.attributesOfItem(atPath: actualStd.path),
       (attrs[.type] as? FileAttributeType) == .typeSymbolicLink {
        return nil
    }

    let dataReal = dataDir.resolvingSymlinksInPath().standardizedFileURL
    let accountsReal = accountsStd.resolvingSymlinksInPath().standardizedFileURL
    let expectedAccountsReal = dataReal.appendingPathComponent("accounts", isDirectory: true).standardizedFileURL
    guard accountsReal.path == expectedAccountsReal.path else { return nil }

    let expectedReal = accountsReal.appendingPathComponent(accountId, isDirectory: true).standardizedFileURL
    let actualReal = actualStd.resolvingSymlinksInPath().standardizedFileURL
    guard actualReal.path == expectedReal.path else { return nil }

    return actualReal
}
