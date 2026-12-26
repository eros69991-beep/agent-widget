// 生成菜单栏图标的悬停提示文字：按小字类型拼接，避免把“多久前更新”“已重置”或账号名误拼成“重置”。
import Foundation

private func isCountdownSub(_ sub: String, isChinese: Bool) -> Bool {
    let pattern = isChinese
        ? #"^(\d+天\d+时后|\d+时\d+分后|\d+分后)$"#
        : #"^(\d+d \d+h|\d+h \d+m|\d+m)$"#
    return sub.range(of: pattern, options: .regularExpression) != nil
}

private func isUpdatedAgoSub(_ sub: String, isChinese: Bool) -> Bool {
    isChinese ? sub.hasSuffix("前更新") : sub.hasSuffix(" ago")
}

/// 生成菜单栏按钮的 toolTip（只做字符串判断，不碰界面，方便单独测）。
func menuBarToolTip(
    fullLabel: String,
    pct: Double?,
    sub: String,
    resetAt: Double?,
    now: Double,
    isChinese: Bool
) -> String {
    let text = sub.trimmingCharacters(in: .whitespacesAndNewlines)
    let hasPct = (pct != nil)

    // 1. 空白小字
    if text.isEmpty {
        if hasPct {
            return isChinese ? "\(fullLabel) 剩余" : "\(fullLabel) left"
        }
        return isChinese ? "\(fullLabel)，暂无数据" : "\(fullLabel), no data yet"
    }

    // 2. 已重置
    if (isChinese && text == "已重置") || (!isChinese && text == "Reset") {
        if hasPct {
            return isChinese ? "\(fullLabel) 剩余，已重置" : "\(fullLabel) left, just reset"
        }
        return isChinese ? "\(fullLabel)，已重置" : "\(fullLabel), just reset"
    }

    // 3. 多久前更新（数据过期，菜单栏此时显示“—”）
    if !hasPct && isUpdatedAgoSub(text, isChinese: isChinese) {
        return isChinese ? "\(fullLabel)，\(text)" : "\(fullLabel), updated \(text)"
    }

    // 4. 未来的重置倒计时
    if hasPct, let resetAt, resetAt > now, isCountdownSub(text, isChinese: isChinese) {
        return isChinese ? "\(fullLabel) 剩余，\(text)重置" : "\(fullLabel) left, resets in \(text)"
    }

    // 5. 账号名或其他说明文字（小字已包含在 fullLabel 里就不再重复）
    if fullLabel.contains(text) {
        if hasPct {
            return isChinese ? "\(fullLabel) 剩余" : "\(fullLabel) left"
        }
        return isChinese ? "\(fullLabel)，暂无数据" : "\(fullLabel), no data yet"
    }

    if hasPct {
        return isChinese ? "\(fullLabel) 剩余，\(text)" : "\(fullLabel) left, \(text)"
    }
    return isChinese ? "\(fullLabel)，\(text)" : "\(fullLabel), \(text)"
}
