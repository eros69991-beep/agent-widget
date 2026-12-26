// Sources/QuotaWindow.swift 的测试，由 tests/test_quota_window.py 编译运行。参数是情况表的路径。
import Foundation

@main
enum QuotaWindowTest {
    static func main() throws {
        let now: Double = 1_800_000_000
        let table = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
        var checked = 0, failures = 0
        for line in table.split(separator: "\n") where !line.hasPrefix("#") {
            let c = line.split(separator: "\t").map(String.init)
            let expected = Double(c[4])   // "-" 转不成数字，就是 nil
            let actual = remainingPercent(used: Double(c[1]) ?? .nan, resetAt: Double(c[2]).map { now + $0 },
                                          updated: Double(c[3]).map { now + $0 }, now: now)
            checked += 1
            if actual != expected {
                failures += 1
                print("失败：\(c[0])，应该是 \(String(describing: expected))，实际是 \(String(describing: actual))")
            }
        }
        if checked == 0 { print("情况表是空的") }
        exit(failures == 0 && checked > 0 ? 0 : 1)
    }
}
