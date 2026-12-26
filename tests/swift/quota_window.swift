// Sources/QuotaWindow.swift 的测试，由 tests/test_quota_window.py 编译运行。参数是两张情况表的路径。
import Foundation

@main
enum QuotaWindowTest {
    static func main() throws {
        let now: Double = 1_800_000_000
        var failures = 0
        for (path, isLeft) in [(CommandLine.arguments[1], false), (CommandLine.arguments[2], true)] {
            let table = try String(contentsOfFile: path, encoding: .utf8)
            var checked = 0
            for line in table.split(separator: "\n") where !line.hasPrefix("#") {
                let c = line.split(separator: "\t").map(String.init)
                let number = Double(c[1]) ?? .nan
                let resetAt = Double(c[2]).map { now + $0 }   // "-" 转不成数字，就是 nil
                let updated = Double(c[3]).map { now + $0 }
                let expected = Double(c[4])
                let actual = isLeft ? remainingPercent(left: number, resetAt: resetAt, updated: updated, now: now)
                                    : remainingPercent(used: number, resetAt: resetAt, updated: updated, now: now)
                checked += 1
                if actual != expected {
                    failures += 1
                    print("失败：\(c[0])，应该是 \(String(describing: expected))，实际是 \(String(describing: actual))")
                }
            }
            if checked == 0 { failures += 1; print("情况表是空的：\(path)") }
        }
        exit(failures == 0 ? 0 : 1)
    }
}
