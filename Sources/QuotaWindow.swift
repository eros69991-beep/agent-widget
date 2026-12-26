// 算一个额度窗口（5 小时、一周、一个月）还剩多少。只做计算，这样能单独测（tests/swift/quota_window.swift）。

/// 过了重置时间后，等新数字的时间。Claude 平时 15 分钟查一次，留一倍，一次没查到也不会马上变成"—"
let resetGraceSeconds: Double = 30 * 60

/// 返回还剩百分之几；nil 是不知道，界面显示"—"。时间都是 Unix 秒。
/// updated 是最近一次查到数据的时间。
func remainingPercent(used: Double, resetAt: Double?, updated: Double?, now: Double) -> Double? {
    guard let resetAt, now > resetAt else { return max(0, min(100, 100 - used)) }
    // 重置之后查到过，只是没给这个窗口的新数字：说明还没开始用，是满的
    if let updated, updated > resetAt { return 100 }
    // 重置之后一直没查到，时间短就先当作满的，时间长了就不能再猜
    return now - resetAt <= resetGraceSeconds ? 100 : nil
}

/// 数字是不是重置之前查到的：重置过了，之后又没再查到。这时旧的剩余、积分、次数都不能再用
func isFromBeforeReset(resetAt: Double?, updated: Double?, now: Double) -> Bool {
    guard let resetAt, now > resetAt else { return false }
    return (updated ?? 0) <= resetAt
}

/// 有的服务直接给"还剩多少"。重置之后查到过，数字就是真的，照原样用（情况表 tests/quota_left_cases.tsv）
func remainingPercent(left: Double, resetAt: Double?, updated: Double?, now: Double) -> Double? {
    guard let resetAt, isFromBeforeReset(resetAt: resetAt, updated: updated, now: now) else { return left }
    return now - resetAt <= resetGraceSeconds ? 100 : nil
}
