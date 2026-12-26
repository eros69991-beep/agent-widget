// 判断鼠标算不算碰到灵动岛。只做计算，不碰窗口，这样能单独测（tests/swift/island_hover.swift）。
import Foundation

/// 岛收起后，窗口会先保持展开的大小，等动画放完才缩小。多出来的那片看不见，
/// 所以收起后只认小岛那一块，不然一碰到空地又会打开。
func isTouchingIsland(mouse: CGPoint, window: CGRect, collapsed: CGRect, isExpanded: Bool) -> Bool {
    // 用 NSMouseInRect 而不是 contains：鼠标顶到屏幕最上沿时也要算碰到
    NSMouseInRect(mouse, isExpanded ? window : collapsed, false)
}
