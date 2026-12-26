// Sources/WebQuotaParsers.swift 与 Sources/WebQuotaScripts.swift 的测试，由 tests/test_web_quota_parsers.py 编译运行。
import Foundation

private let FIXED_NOW: Double = 1_800_000_000.0

private func pack(_ res: WebQuotaResult?) -> Any {
    guard let res else { return NSNull() }
    return [
        "data": res.data,
        "state": res.state,
        "summary": res.summary,
    ]
}

private func runAllCases(isChinese: Bool) -> [String: Any] {
    AppLang.isChinese = isChinese
    var out: [String: Any] = [:]

    // 1. WorkBuddy
    let wbDef = "https://www.codebuddy.cn/"
    out["wb_rem_tot"] = pack(parseWorkBuddyPayload(
        ["remaining": 1250.0, "total": 5000.0, "url": "https://www.codebuddy.cn/usage"],
        defaultURL: wbDef, now: FIXED_NOW
    ))
    out["wb_rem_and_pct"] = pack(parseWorkBuddyPayload(
        ["remaining": 300.0, "remaining_pct": 60.24],
        defaultURL: wbDef, now: FIXED_NOW
    ))
    out["wb_pct_only"] = pack(parseWorkBuddyPayload(
        ["remaining_pct": 42.6],
        defaultURL: wbDef, now: FIXED_NOW
    ))
    out["wb_no_quota"] = pack(parseWorkBuddyPayload([:], defaultURL: wbDef, now: FIXED_NOW))
    out["wb_abnormal_over"] = pack(parseWorkBuddyPayload(
        ["remaining": 6000.0, "total": 5000.0],
        defaultURL: wbDef, now: FIXED_NOW
    ))
    out["wb_abnormal_neg"] = pack(parseWorkBuddyPayload(
        ["remaining": -10.0, "total": 100.0],
        defaultURL: wbDef, now: FIXED_NOW
    ))
    out["wb_abnormal_zero_tot"] = pack(parseWorkBuddyPayload(
        ["remaining": 100.0, "total": 0.0],
        defaultURL: wbDef, now: FIXED_NOW
    ))
    out["wb_abnormal_raw_pct"] = pack(parseWorkBuddyPayload(
        ["remaining_pct": 150.0],
        defaultURL: wbDef, now: FIXED_NOW
    ))

    // 2. GrokBot
    let gbDef = "https://grok.com/dashboard"
    out["gb_used_and_bal"] = pack(parseGrokBotPayload(
        ["used_pct": 35.56, "remaining_pct": 64.44, "balance": 12.556, "plan": "Grok Super",
         "url": "https://grok.com/dashboard?tab=usage"],
        defaultURL: gbDef, now: FIXED_NOW
    ))
    out["gb_rem_only"] = pack(parseGrokBotPayload(
        ["remaining_pct": 72.3],
        defaultURL: gbDef, now: FIXED_NOW
    ))
    out["gb_bal_only"] = pack(parseGrokBotPayload(
        ["balance": 9.5],
        defaultURL: gbDef, now: FIXED_NOW
    ))
    out["gb_no_quota"] = pack(parseGrokBotPayload(
        ["plan": "Grok"],
        defaultURL: gbDef, now: FIXED_NOW
    ))
    out["gb_abnormal_over"] = pack(parseGrokBotPayload(
        ["used_pct": 125.0],
        defaultURL: gbDef, now: FIXED_NOW
    ))

    // 3. Gemini App
    out["ga_both"] = pack(parseGeminiAppPayload(
        ["five_used": 28.44, "five_reset": 1_800_007_200.0, "week_used": 14.26, "week_reset": 1_800_432_000.0,
         "plan": "Gemini · AI Pro"],
        now: FIXED_NOW
    ))
    out["ga_five_only"] = pack(parseGeminiAppPayload(
        ["five_used": 40.0, "five_reset": 0.0],
        now: FIXED_NOW
    ))
    out["ga_no_quota"] = pack(parseGeminiAppPayload(
        ["plan": "Gemini · Free"],
        now: FIXED_NOW
    ))
    out["ga_abnormal"] = pack(parseGeminiAppPayload(
        ["five_used": -5.0, "week_used": 120.0],
        now: FIXED_NOW
    ))

    // 4. Cursor
    out["cur_summary_pro_od"] = pack(parseCursorPayload(
        type: "cursor_summary",
        payload: [
            "membershipType": "pro_plus",
            "isUnlimited": false,
            "billingCycleEnd": "2027-02-01T00:00:00Z",
            "individualUsage": [
                "plan": [
                    "used": 800.0, "limit": 2000.0, "remaining": 1200.0,
                    "totalPercentUsed": 40.0, "autoPercentUsed": 25.56, "apiPercentUsed": 14.44,
                ],
                "onDemand": ["enabled": true, "used": 425.0, "limit": 2000.0],
            ],
        ],
        now: FIXED_NOW
    ))
    out["cur_summary_unlimited"] = pack(parseCursorPayload(
        type: "cursor_summary",
        payload: ["membershipType": "enterprise", "isUnlimited": true],
        now: FIXED_NOW
    ))
    out["cur_summary_computed_ms"] = pack(parseCursorPayload(
        type: "cursor_summary",
        payload: [
            "membershipType": "custom",
            "billingCycleEnd": 1_801_000_000_000.0,
            "individualUsage": ["plan": ["used": 500.0, "limit": 2000.0]],
        ],
        now: FIXED_NOW
    ))
    out["cur_dom"] = pack(parseCursorPayload(
        type: "cursor_dom",
        payload: ["used_pct": 45.56],
        now: FIXED_NOW
    ))
    out["cur_no_quota"] = pack(parseCursorPayload(type: "cursor_summary", payload: [:], now: FIXED_NOW))
    out["cur_unknown_type"] = pack(parseCursorPayload(type: "other", payload: ["used_pct": 10.0], now: FIXED_NOW))
    out["cur_abnormal_dom"] = pack(parseCursorPayload(
        type: "cursor_dom",
        payload: ["used_pct": 150.0],
        now: FIXED_NOW
    ))
    out["cur_abnormal_summary"] = pack(parseCursorPayload(
        type: "cursor_summary",
        payload: ["individualUsage": ["plan": ["used": -50.0, "limit": 0.0, "totalPercentUsed": -20.0]]],
        now: FIXED_NOW
    ))

    // 5. Windsurf
    let wsDef = "https://windsurf.com/subscription/usage"
    out["ws_daily_weekly_bal"] = pack(parseWindsurfPayload(
        ["day_used": 30.44, "week_used": 40.56, "balance": 14.556, "plan": "Windsurf Pro",
         "url": "https://windsurf.com/subscription/usage"],
        defaultURL: wsDef, now: FIXED_NOW
    ))
    out["ws_gen_only"] = pack(parseWindsurfPayload(
        ["gen_used": 25.0],
        defaultURL: wsDef, now: FIXED_NOW
    ))
    out["ws_bal_only"] = pack(parseWindsurfPayload(
        ["balance": 20.0],
        defaultURL: wsDef, now: FIXED_NOW
    ))
    out["ws_no_quota"] = pack(parseWindsurfPayload([:], defaultURL: wsDef, now: FIXED_NOW))
    out["ws_abnormal"] = pack(parseWindsurfPayload(
        ["day_used": 130.0],
        defaultURL: wsDef, now: FIXED_NOW
    ))

    // 6. Trae
    let trCN = "https://www.trae.cn/account-setting#usage"
    let trIntl = "https://www.trae.ai/account-setting#usage"
    out["tr_cn_all"] = pack(parseTraePayload(
        ["used_pct": 20.44, "rem_req": 480.4, "tot_req": 600.0, "balance": 12.556, "plan": "Trae Pro",
         "url": trCN],
        isCN: true, defaultURL: trCN, now: FIXED_NOW
    ))
    out["tr_intl_req"] = pack(parseTraePayload(
        ["rem_req": 150.0, "balance": 7.5],
        isCN: false, defaultURL: trIntl, now: FIXED_NOW
    ))
    out["tr_no_quota"] = pack(parseTraePayload([:], isCN: false, defaultURL: trIntl, now: FIXED_NOW))
    out["tr_abnormal"] = pack(parseTraePayload(
        ["used_pct": -15.0],
        isCN: false, defaultURL: trIntl, now: FIXED_NOW
    ))

    // 7. Muse
    out["muse_wrapped_topup"] = pack(parseMusePayload(
        [
            "subscription": [
                "tier": ["name": "Muse Pro"],
                "subscription_type": "PRO",
                "status_subtitle": "Active",
                "usage_row_label": "Quota",
                "usage_row_value_label": "34% used",
                "usage_row_footer": "Monthly",
                "topup_balance": 50.0,
                "topup_total": 100.0,
                "topup_row_label": "Topup",
                "topup_row_value_label": "50/100",
                "usage": [
                    "state": "metered",
                    "percent_used": 34.4,
                    "resets_at": "2027-01-20T08:00:00.000Z",
                    "quota_status": "normal",
                ],
            ]
        ],
        now: FIXED_NOW
    ))
    out["muse_camel_unlimited"] = pack(parseMusePayload(
        ["tier": ["tierCode": "ENT"], "usage": ["state": "UNLIMITED"]],
        now: FIXED_NOW
    ))
    out["muse_status_only"] = pack(parseMusePayload(
        ["usage": ["quotaStatus": "ok"]],
        now: FIXED_NOW
    ))
    out["muse_no_quota_empty"] = pack(parseMusePayload([:], now: FIXED_NOW))
    out["muse_no_quota_metered"] = pack(parseMusePayload(
        ["usage": ["state": "METERED"]],
        now: FIXED_NOW
    ))
    out["muse_abnormal"] = pack(parseMusePayload(
        [
            "usage": ["state": "METERED", "percentUsed": 180.0, "resetsAt": 1_800_086_400_000.0],
            "topupBalance": 10.0,
            "topupTotal": 0.0,
        ],
        now: FIXED_NOW
    ))

    return out
}

@main
enum WebQuotaParsersTest {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count >= 2 else {
            print("用法: test <baseline.json> [scripts_raw.json]")
            exit(2)
        }
        let baselinePath = args[1]
        let combined: [String: Any] = [
            "zh": runAllCases(isChinese: true),
            "en": runAllCases(isChinese: false),
        ]
        let data = try JSONSerialization.data(withJSONObject: combined, options: [.prettyPrinted, .sortedKeys])
        let actualText = String(data: data, encoding: .utf8)! + "\n"

        if args.contains("--record") {
            try actualText.write(toFile: baselinePath, atomically: true, encoding: .utf8)
            print("Recorded Swift parser baseline to \(baselinePath)")
            exit(0)
        }

        let expectedText = try String(contentsOfFile: baselinePath, encoding: .utf8)
        if actualText != expectedText {
            let aLines = actualText.split(separator: "\n", omittingEmptySubsequences: false)
            let eLines = expectedText.split(separator: "\n", omittingEmptySubsequences: false)
            let limit = max(aLines.count, eLines.count)
            for i in 0..<limit {
                let al = i < aLines.count ? String(aLines[i]) : "<EOF>"
                let el = i < eLines.count ? String(eLines[i]) : "<EOF>"
                if al != el {
                    print("Swift 解析基线第 \(i + 1) 行不一致:\n  期望: \(el)\n  实际: \(al)")
                    break
                }
            }
            exit(1)
        }

        // 同时校验 Swift 编译期展开后的 8 段脚本字符串与搬家前原文逐字一致
        if args.count >= 3, !args[2].hasPrefix("--") {
            let rawData = try Data(contentsOf: URL(fileURLWithPath: args[2]))
            guard let expectedScripts = try JSONSerialization.jsonObject(with: rawData) as? [String: String] else {
                print("无法读取脚本原文基线")
                exit(1)
            }
            let runtimeScripts: [String: String] = [
                "workBuddyScanJS": WebQuotaScripts.workBuddyScanJS,
                "grokBotScanJS": WebQuotaScripts.grokBotScanJS,
                "geminiAppScanJS": WebQuotaScripts.geminiAppScanJS,
                "cursorFetchSummaryJS": WebQuotaScripts.cursorFetchSummaryJS,
                "windsurfScanJS": WebQuotaScripts.windsurfScanJS,
                "traeScanJS": WebQuotaScripts.traeScanJS,
                "museCheckAuthJS": WebQuotaScripts.museCheckAuthJS,
                "museScanSubPageJS": WebQuotaScripts.museScanSubPageJS,
            ]
            for (k, exp) in expectedScripts {
                if runtimeScripts[k] != exp {
                    print("Swift 运行时脚本 \(k) 与搬家前原文不一致")
                    exit(1)
                }
            }
        }
        exit(0)
    }
}
