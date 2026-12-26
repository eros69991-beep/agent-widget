// Sources/QuotaWindow.swift 的测试，由 tests/test_quota_window.py 编译运行。
import Foundation

@main
enum QuotaWindowTest {
    static func main() {
        let now: Double = 1_800_000_000
        let minute: Double = 60
        let cases: [(name: String, used: Double, resetAt: Double?, updated: Double?, expected: Double?)] = [
            ("还没到重置时间", 59, now + 60, now - 60, 41),
            ("还没到重置时间，数字很旧也照样显示", 59, now + 60, now - 9000, 41),
            ("没有重置时间", 12.5, nil, now - 9000, 87.5),
            ("正好到重置时间", 59, now, now - 60, 41),
            ("用超了，最少是 0", 130, now + 60, now, 0),
            ("负数，最多是 100", -5, now + 60, now, 100),
            ("刚过重置时间，还没查到新数字", 59, now - 1, now - 600, 100),
            ("过了 30 分钟整", 59, now - 30 * minute, now - 40 * minute, 100),
            ("过了 30 分钟多一秒，不知道", 59, now - 30 * minute - 1, now - 40 * minute, nil),
            ("过了两天，不知道", 21, now - 172_800, now - 180_000, nil),
            ("没记更新时间，也不知道", 21, now - 172_800, nil, nil),
            ("重置之后查到过，只是没给新窗口", 21, now - 7200, now - 60, 100),
            ("在重置那一刻更新的，不算重置之后", 21, now - 7200, now - 7200, nil),
        ]
        var failures = 0
        for c in cases {
            let actual = remainingPercent(used: c.used, resetAt: c.resetAt, updated: c.updated, now: now)
            if actual != c.expected {
                failures += 1
                print("失败：\(c.name)，应该是 \(String(describing: c.expected))，实际是 \(String(describing: actual))")
            }
        }
        exit(failures == 0 ? 0 : 1)
    }
}
