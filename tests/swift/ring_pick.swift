// Sources/RingPick.swift 的测试，由 tests/test_ring_pick.py 编译运行。
import Foundation

struct FakeRing: QuotaRing {
    let id: String
    var pct: Double? = nil
    var resetAt: Double? = nil
}

@main
enum RingPickTest {
    static func main() {
        let mac = FakeRing(id: "mac", pct: 80)
        let five = FakeRing(id: "c5", pct: 41, resetAt: 100)
        let fiveUnused = FakeRing(id: "c5", pct: 100)                // 还没开始用：有百分比，没有重置时间
        let fiveStale = FakeRing(id: "c5", resetAt: 100)             // 太久没更新
        let fiveMissing = FakeRing(id: "c5")                         // 这个账号没有 5 小时额度
        let seven = FakeRing(id: "c7", pct: 25, resetAt: 900)
        let sevenMissing = FakeRing(id: "c7")
        let codex = FakeRing(id: "x5", pct: 65, resetAt: 300)

        // 名称、Claude 的两个窗口、应该画哪几个、和电量及 Codex 放在一起时菜单栏显示哪个
        let cases: [(name: String, claude: [FakeRing], drawn: [String], menuBar: String)] = [
            ("两个都有", [five, seven], ["c5", "c7"], "c5"),
            ("还没开始用", [fiveUnused, seven], ["c5", "c7"], "c5"),
            ("没有 5 小时额度", [fiveMissing, seven], ["c7"], "c7"),
            ("没有 7 天额度", [five, sevenMissing], ["c5"], "c5"),
            ("5 小时太久没更新，留着显示横线，菜单栏不换成 7 天的", [fiveStale, seven], ["c5", "c7"], "c5"),
            ("两个都没有，照旧画空的，菜单栏换成有数字的那家", [fiveMissing, sevenMissing], ["c5", "c7"], "x5"),
        ]
        var failures = 0
        func check(_ name: String, _ actual: String, _ expected: String) {
            if actual != expected {
                failures += 1
                print("失败：\(name)，应该是 \(expected)，实际是 \(actual)")
            }
        }
        for c in cases {
            let drawn = ringsToDraw(c.claude)
            check(c.name + "（画哪几个）", drawn.map(\.id).joined(separator: ","), c.drawn.joined(separator: ","))
            check(c.name + "（菜单栏）", ringInMenuBar([mac] + drawn + [codex])?.id ?? "无", c.menuBar)
        }
        check("一家都没有数字，显示第一家的横线", ringInMenuBar([mac, fiveMissing, sevenMissing])?.id ?? "无", "c5")
        check("只显示电量", ringInMenuBar([mac])?.id ?? "无", "mac")
        check("什么都没有", ringInMenuBar([FakeRing]())?.id ?? "无", "无")
        exit(failures == 0 ? 0 : 1)
    }
}
