// 灵动岛模式下，按当前有没有屏幕、灵动岛是否已显示，决定等待、显示还是重新排版（只做判断，不碰窗口，方便单独测）。

enum IslandScreenAction: Equatable {
    case wait
    case show
    case relayout
}

/// 决定灵动岛在启动或屏幕变化时该做什么。
func islandScreenAction(hasScreen: Bool, isShown: Bool) -> IslandScreenAction {
    guard hasScreen else { return .wait }
    return isShown ? .relayout : .show
}
