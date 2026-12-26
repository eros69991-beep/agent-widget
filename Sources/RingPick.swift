// 哪些圆环要画、菜单栏和灵动岛收起时显示哪一个。只做挑选，这样能单独测（tests/swift/ring_pick.swift）。

protocol QuotaRing {
    var id: String { get }
    var pct: Double? { get }
    var resetAt: Double? { get }
}

extension QuotaRing {
    /// 有没有这个额度。没有百分比但有重置时间，是太久没更新，要留着显示"—"，不能当成没有
    var hasQuota: Bool { pct != nil || resetAt != nil }
}

/// 有的账号没有 5 小时额度，就不画那一个；一个都没有时照旧画空的，提示没查到
func ringsToDraw<R: QuotaRing>(_ rings: [R]) -> [R] {
    let real = rings.filter { $0.hasQuota }
    return real.isEmpty ? rings : real
}

/// 第一个有额度的。太久没更新的也算，不能悄悄换成别的数字，看着会像是 5 小时的
func ringInMenuBar<R: QuotaRing>(_ rings: [R]) -> R? {
    let quotas = rings.filter { $0.id != "mac" }
    return quotas.first { $0.hasQuota } ?? quotas.first ?? rings.first
}
