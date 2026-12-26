// 判断鼠标算不算碰到灵动岛、停得够不够久。只做计算，不碰窗口，这样能单独测（tests/swift/island_hover.swift）。
import Foundation

/// 岛收起后，窗口会先保持展开的大小，等动画放完才缩小。多出来的那片看不见，
/// 所以收起后只认小岛那一块，不然一碰到空地又会打开。
func isTouchingIsland(mouse: CGPoint, window: CGRect, collapsed: CGRect, isExpanded: Bool) -> Bool {
    // 用 NSMouseInRect 而不是 contains：鼠标顶到屏幕最上沿时也要算碰到
    NSMouseInRect(mouse, isExpanded ? window : collapsed, false)
}

/// 鼠标要在小岛上停这么多秒才展开，路过不算。嫌慢或者还会误触，改这个数
let islandHoverSeconds: Double = 0.3

/// 记着鼠标从什么时候开始停在小岛上
struct IslandHover {
    private var since: Double?

    var isWaiting: Bool { since != nil }

    /// 中途离开过就重新算。now 是开机以来的秒数，不受改系统时间影响
    mutating func shouldExpand(isTouching: Bool, now: Double) -> Bool {
        guard isTouching else { since = nil; return false }
        let start = since ?? now
        since = start
        return now - start >= islandHoverSeconds
    }
}
