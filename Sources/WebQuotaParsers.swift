// 7 家网页登录窗口共用的纯计算解析函数：把网页脚本回传的字典算成待存的 JSON、状态与摘要，不碰文件、钥匙串或界面。
import Foundation

struct WebQuotaResult {
    let data: [String: Any]
    let state: [String: Any]
    let summary: String
}

func webQuotaToDouble(_ v: Any?) -> Double? {
    if let d = v as? Double { return d }
    if let i = v as? Int { return Double(i) }
    if let n = v as? NSNumber { return n.doubleValue }
    if let s = v as? String { return Double(s) }
    return nil
}

func webQuotaToStr(_ v: Any?) -> String { (v as? String) ?? "" }

func webQuotaToEpoch(_ v: Any?) -> Double? {
    if let n = webQuotaToDouble(v) { return n > 1e12 ? n / 1000.0 : n }
    if let s = v as? String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d.timeIntervalSince1970 }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)?.timeIntervalSince1970
    }
    return nil
}

func parseWorkBuddyPayload(_ p: [String: Any], defaultURL: String, now: Double) -> WebQuotaResult? {
    let rem = (p["remaining"] as? NSNumber)?.doubleValue
    let tot = (p["total"] as? NSNumber)?.doubleValue
    var pct = (p["remaining_pct"] as? NSNumber)?.doubleValue
    if pct == nil, let r = rem, let t = tot, t > 0 {
        pct = max(0, min(100, r / t * 100.0))
    }
    guard rem != nil || pct != nil else { return nil }

    var obj: [String: Any] = [
        "updated": now,
        "source": "web",
        "plan": "WorkBuddy",
    ]
    if let rem { obj["remaining_credits"] = rem }
    if let tot, tot > 0 { obj["total_credits"] = tot }
    if let pct { obj["remaining_pct"] = (pct * 10).rounded() / 10 }
    let urlStr = (p["url"] as? String) ?? defaultURL
    if let rem, let tot, tot > 0 {
        obj["subtitle"] = loc("剩余 \(Int(rem)) / \(Int(tot)) 积分", "\(Int(rem)) / \(Int(tot)) credits left")
    } else if let rem {
        obj["subtitle"] = loc("剩余 \(Int(rem)) 积分", "\(Int(rem)) credits left")
    }

    let st: [String: Any] = ["logged_in": true, "usage_url": urlStr, "last_sync": now]
    let desc = (obj["subtitle"] as? String) ?? (pct.map { loc("剩 \(Int($0.rounded()))%", "\(Int($0.rounded()))% left") } ?? loc("已同步", "Synced"))
    return WebQuotaResult(data: obj, state: st, summary: desc)
}

func parseGrokBotPayload(_ p: [String: Any], defaultURL: String, now: Double) -> WebQuotaResult? {
    let usedPct = (p["used_pct"] as? NSNumber)?.doubleValue
    let remPct = (p["remaining_pct"] as? NSNumber)?.doubleValue
    let bal = (p["balance"] as? NSNumber)?.doubleValue
    let plan = (p["plan"] as? String) ?? ""
    guard usedPct != nil || remPct != nil || bal != nil else { return nil }

    var obj: [String: Any] = [
        "updated": now,
        "source": "web",
        "plan": plan.isEmpty ? "GrokBot" : plan,
    ]
    if let u = usedPct {
        obj["weekly"] = ["used_percentage": (u * 10).rounded() / 10]
        obj["remaining_pct"] = ((100.0 - u) * 10).rounded() / 10
    } else if let r = remPct {
        obj["weekly"] = ["used_percentage": ((100.0 - r) * 10).rounded() / 10]
        obj["remaining_pct"] = (r * 10).rounded() / 10
    }
    if let bal {
        obj["balance"] = (bal * 100).rounded() / 100
        obj["currency"] = "USD"
    }
    let urlStr = (p["url"] as? String) ?? defaultURL

    let st: [String: Any] = ["logged_in": true, "usage_url": urlStr, "last_sync": now]
    let desc = remPct.map { loc("周池剩 \(Int($0.rounded()))%", "weekly: \(Int($0.rounded()))% left") } ?? (bal.map { String(format: "$%.2f", $0) } ?? loc("已同步", "Synced"))
    return WebQuotaResult(data: obj, state: st, summary: desc)
}

func parseGeminiAppPayload(_ p: [String: Any], now: Double) -> WebQuotaResult? {
    func makeWindow(_ usedKey: String, _ resetKey: String) -> [String: Any]? {
        guard let u = (p[usedKey] as? NSNumber)?.doubleValue else { return nil }
        var w: [String: Any] = ["used_percentage": (u * 10).rounded() / 10]
        if let r = (p[resetKey] as? NSNumber)?.doubleValue, r > 0 { w["resets_at"] = r }
        return w
    }
    let five = makeWindow("five_used", "five_reset")
    let week = makeWindow("week_used", "week_reset")
    guard five != nil || week != nil else { return nil }
    let plan = (p["plan"] as? String) ?? ""

    var obj: [String: Any] = [
        "updated": now,
        "source": "web",
        "plan": plan.isEmpty ? "Gemini App" : plan,
    ]
    if let five { obj["five_hour"] = five }
    if let week { obj["weekly"] = week }

    let st: [String: Any] = ["logged_in": true, "last_sync": now]
    let left5 = (five?["used_percentage"] as? Double).map { Int((100 - $0).rounded()) }
    let leftW = (week?["used_percentage"] as? Double).map { Int((100 - $0).rounded()) }
    let desc = [left5.map { loc("5 小时剩 \($0)%", "5h: \($0)% left") }, leftW.map { loc("本周剩 \($0)%", "week: \($0)% left") }]
        .compactMap { $0 }.joined(separator: loc("，", ", "))
    return WebQuotaResult(data: obj, state: st, summary: desc)
}

func parseCursorPayload(type: String, payload p: [String: Any], now: Double) -> WebQuotaResult? {
    var out: [String: Any] = ["updated": now, "source": "web"]
    var desc = loc("已同步", "Synced")

    if type == "cursor_summary" {
        let mtype = ((p["membershipType"] as? String) ?? "").lowercased()
        let tierMap: [String: String] = [
            "free": "Cursor Hobby", "hobby": "Cursor Hobby", "pro": "Cursor Pro",
            "pro_plus": "Cursor Pro+", "ultra": "Cursor Ultra", "team": "Cursor Team", "enterprise": "Cursor Enterprise",
        ]
        out["plan"] = tierMap[mtype] ?? (mtype.isEmpty ? "Cursor" : "Cursor \(mtype.capitalized)")
        let isUnlim = (p["isUnlimited"] as? Bool) ?? false
        out["is_unlimited"] = isUnlim
        let reset = webQuotaToEpoch(p["billingCycleEnd"])
        if let reset { out["resets_at"] = reset }

        let ind = (p["individualUsage"] as? [String: Any]) ?? [:]
        let plan = (ind["plan"] as? [String: Any]) ?? [:]
        let od = (ind["onDemand"] as? [String: Any]) ?? [:]

        let usedC = webQuotaToDouble(plan["used"])
        let limC = webQuotaToDouble(plan["limit"])
        let remC = webQuotaToDouble(plan["remaining"])
        var pctUsed = webQuotaToDouble(plan["totalPercentUsed"])
        if pctUsed == nil, let u = usedC, let l = limC, l > 0 { pctUsed = u / l * 100.0 }
        if isUnlim && pctUsed == nil { pctUsed = 0.0 }

        if let pu = pctUsed {
            let clamped = max(0.0, min(100.0, pu))
            var mObj: [String: Any] = ["used_percentage": (clamped * 100).rounded() / 100]
            if let reset { mObj["resets_at"] = reset }
            if let u = usedC { mObj["used_usd"] = (u).rounded() / 100.0 }
            if let l = limC, l > 0 { mObj["limit_usd"] = (l).rounded() / 100.0 }
            if let r = remC { mObj["remaining_usd"] = max(0.0, r.rounded() / 100.0) }
            if let ap = webQuotaToDouble(plan["autoPercentUsed"]) { mObj["auto_pct"] = (max(0, min(100, ap)) * 10).rounded() / 10 }
            if let apiP = webQuotaToDouble(plan["apiPercentUsed"]) { mObj["api_pct"] = (max(0, min(100, apiP)) * 10).rounded() / 10 }
            out["monthly"] = mObj
            let remP = ((100.0 - clamped) * 10).rounded() / 10
            out["remaining_pct"] = remP
            desc = isUnlim ? loc("不限额", "Unlimited") : loc("套餐剩 \(Int(remP.rounded()))%", "plan: \(Int(remP.rounded()))% left")
        }

        if (od["enabled"] as? Bool) == true {
            let odUsed = webQuotaToDouble(od["used"]) ?? 0.0
            let odLim = webQuotaToDouble(od["limit"])
            let odRem = webQuotaToDouble(od["remaining"])
            if odUsed > 0 || (odLim ?? 0) > 0 {
                var odObj: [String: Any] = ["enabled": true, "used_usd": odUsed.rounded() / 100.0]
                if let l = odLim, l > 0 {
                    odObj["limit_usd"] = l.rounded() / 100.0
                    let ru = odRem != nil ? max(0, odRem! / 100.0) : max(0, (l - odUsed) / 100.0)
                    odObj["remaining_usd"] = (ru * 100).rounded() / 100.0
                    odObj["used_percentage"] = (max(0, min(100, odUsed / l * 100.0)) * 100).rounded() / 100.0
                }
                out["on_demand"] = odObj
            }
        }
        guard out["monthly"] != nil || out["on_demand"] != nil else { return nil }
    } else if type == "cursor_dom", let u = webQuotaToDouble(p["used_pct"]) {
        let clamped = max(0.0, min(100.0, u))
        out["plan"] = "Cursor"
        out["is_unlimited"] = false
        out["monthly"] = ["used_percentage": (clamped * 10).rounded() / 10]
        out["remaining_pct"] = ((100.0 - clamped) * 10).rounded() / 10
        desc = loc("套餐剩 \(Int((100.0 - clamped).rounded()))%", "plan: \(Int((100.0 - clamped).rounded()))% left")
    } else {
        return nil
    }

    let st: [String: Any] = ["logged_in": true, "session_expired": false, "last_sync": now]
    return WebQuotaResult(data: out, state: st, summary: desc)
}

func parseWindsurfPayload(_ p: [String: Any], defaultURL: String, now: Double) -> WebQuotaResult? {
    let dayU = (p["day_used"] as? NSNumber)?.doubleValue
    let weekU = (p["week_used"] as? NSNumber)?.doubleValue
    let genU = (p["gen_used"] as? NSNumber)?.doubleValue
    let bal = (p["balance"] as? NSNumber)?.doubleValue
    let plan = (p["plan"] as? String) ?? ""
    guard dayU != nil || weekU != nil || genU != nil || bal != nil else { return nil }

    var obj: [String: Any] = [
        "updated": now,
        "source": "web",
        "plan": plan.isEmpty ? "Windsurf" : plan,
    ]
    if let d = dayU { obj["daily"] = ["used_percentage": (d * 10).rounded() / 10] }
    if let w = weekU { obj["weekly"] = ["used_percentage": (w * 10).rounded() / 10] }
    let primaryUsed = dayU ?? weekU ?? genU
    if let pu = primaryUsed { obj["remaining_pct"] = ((100.0 - pu) * 10).rounded() / 10 }
    if let bal { obj["balance"] = (bal * 100).rounded() / 100 }
    let urlStr = (p["url"] as? String) ?? defaultURL

    let st: [String: Any] = ["logged_in": true, "usage_url": urlStr, "last_sync": now]
    let desc = primaryUsed.map { loc("剩 \(Int((100.0 - $0).rounded()))%", "\(Int((100.0 - $0).rounded()))% left") } ?? loc("已同步", "Synced")
    return WebQuotaResult(data: obj, state: st, summary: desc)
}

func parseTraePayload(_ p: [String: Any], isCN: Bool, defaultURL: String, now: Double) -> WebQuotaResult? {
    let usedPct = (p["used_pct"] as? NSNumber)?.doubleValue
    let remReq = (p["rem_req"] as? NSNumber)?.doubleValue
    let totReq = (p["tot_req"] as? NSNumber)?.doubleValue
    let bal = (p["balance"] as? NSNumber)?.doubleValue
    let plan = (p["plan"] as? String) ?? ""
    guard usedPct != nil || remReq != nil || bal != nil else { return nil }

    var obj: [String: Any] = [
        "updated": now,
        "source": "web",
        "plan": plan.isEmpty ? "Trae" : plan,
    ]
    if let u = usedPct {
        obj["monthly"] = ["used_percentage": (u * 10).rounded() / 10]
        obj["remaining_pct"] = ((100.0 - u) * 10).rounded() / 10
    }
    if let r = remReq { obj["remaining_requests"] = r.rounded() }
    if let t = totReq { obj["total_requests"] = t.rounded() }
    if let bal {
        obj["balance"] = (bal * 100).rounded() / 100
        obj["currency"] = isCN ? "CNY" : "USD"
    }
    let urlStr = (p["url"] as? String) ?? defaultURL

    let st: [String: Any] = ["logged_in": true, "usage_url": urlStr, "last_sync": now]
    let desc = usedPct.map { loc("月额剩 \(Int((100.0 - $0).rounded()))%", "monthly: \(Int((100.0 - $0).rounded()))% left") } ?? (remReq.map { loc("剩 \(Int($0)) 次", "\(Int($0)) requests left") } ?? loc("已同步", "Synced"))
    return WebQuotaResult(data: obj, state: st, summary: desc)
}

func parseMusePayload(_ raw: [String: Any], now: Double) -> WebQuotaResult? {
    let sub = (raw["subscription"] as? [String: Any]) ?? raw
    let tier = (sub["tier"] as? [String: Any]) ?? [:]
    let usage = (sub["usage"] as? [String: Any]) ?? [:]
    guard !usage.isEmpty else { return nil }

    let state = webQuotaToStr(usage["state"]).uppercased()
    let finalState = state.isEmpty ? "UNKNOWN" : state
    let pctUsedRaw = webQuotaToDouble(usage["percent_used"] ?? usage["percentUsed"])
    let pctUsed = pctUsedRaw.map { max(0.0, min(100.0, $0)) }
    let resetEpoch = webQuotaToEpoch(usage["resets_at"] ?? usage["resetsAt"])
    let quotaStatus = webQuotaToStr(usage["quota_status"] ?? usage["quotaStatus"]).uppercased()
    if finalState != "UNLIMITED" && pctUsed == nil && quotaStatus.isEmpty { return nil }

    var usageObj: [String: Any] = [
        "state": finalState,
        "quota_status": quotaStatus,
        "label": webQuotaToStr(sub["usage_row_label"] ?? sub["usageRowLabel"]),
        "value_label": webQuotaToStr(sub["usage_row_value_label"] ?? sub["usageRowValueLabel"]),
        "footer": webQuotaToStr(sub["usage_row_footer"] ?? sub["usageRowFooter"]),
    ]
    if let pctUsed { usageObj["used_percentage"] = pctUsed }
    if let resetEpoch { usageObj["resets_at"] = resetEpoch }

    let tierName = [webQuotaToStr(tier["name"]), webQuotaToStr(tier["tier_code"]), webQuotaToStr(tier["tierCode"]),
                    webQuotaToStr(sub["subscription_type"] ?? sub["subscriptionType"])].first { !$0.isEmpty } ?? "Muse"
    var museObj: [String: Any] = [
        "updated": now,
        "source": "web",
        "tier": tierName,
        "subscription_type": webQuotaToStr(sub["subscription_type"] ?? sub["subscriptionType"]),
        "status_subtitle": webQuotaToStr(sub["status_subtitle"] ?? sub["statusSubtitle"]),
        "usage": usageObj,
    ]
    if let bal = webQuotaToDouble(sub["topup_balance"] ?? sub["topupBalance"]),
       let tot = webQuotaToDouble(sub["topup_total"] ?? sub["topupTotal"]), tot > 0 {
        museObj["topup"] = [
            "balance": bal,
            "total": tot,
            "label": webQuotaToStr(sub["topup_row_label"] ?? sub["topupRowLabel"]),
            "value_label": webQuotaToStr(sub["topup_row_value_label"] ?? sub["topupRowValueLabel"]),
        ]
    }

    let st: [String: Any] = ["logged_in": true, "session_expired": false, "last_sync": now]
    let summary: String
    if finalState == "UNLIMITED" {
        summary = loc("不限额", "Unlimited")
    } else if let pctUsed {
        summary = loc("剩 \(Int((100.0 - pctUsed).rounded()))%", "\(Int((100.0 - pctUsed).rounded()))% left")
    } else {
        summary = quotaStatus.isEmpty ? loc("已更新", "Updated") : quotaStatus
    }
    return WebQuotaResult(data: museObj, state: st, summary: summary)
}
