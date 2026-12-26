// Sources/IslandHover.swift 的测试，由 tests/test_island_hover.py 编译运行。
import CoreGraphics   // CGRect(x:y:width:height:) 在这里面，只引 Foundation 编译不过
import Foundation

/// 停够时间才展开。每一步是（第几秒，在不在小岛上，该不该展开）
func checkDelay() -> Int {
    let runs: [(name: String, steps: [(at: Double, isTouching: Bool, expected: Bool)])] = [
        ("快速扫过去", [(0, true, false), (0.1, true, false), (0.2, false, false), (0.5, false, false)]),
        ("差一点点到时间", [(0, true, false), (0.29, true, false)]),
        ("停够了", [(0, true, false), (0.31, true, true)]),
        ("一直停着，后面再看也要展开", [(0, true, false), (0.1, true, false), (0.2, true, false), (5, true, true)]),
        ("离开又回来，重新算", [(0, true, false), (0.2, false, false), (0.25, true, false), (0.4, true, false), (0.56, true, true)]),
        ("来回扫很多次，加起来够久也不算", [(0, true, false), (0.2, false, false), (0.4, true, false), (0.6, false, false),
                                              (0.8, true, false), (1.0, false, false)]),
    ]
    var failures = 0
    for run in runs {
        var hover = IslandHover()
        for step in run.steps {
            // 开机时间不会从 0 开始，加一个大一点的数
            let actual = hover.shouldExpand(isTouching: step.isTouching, now: 90_000 + step.at)
            if actual != step.expected || hover.isWaiting != step.isTouching {
                failures += 1
                print("失败：\(run.name)，第 \(step.at) 秒应该是 \(step.expected)，实际是 \(actual)")
            }
        }
    }
    return failures
}

@main
enum IslandHoverTest {
    static func main() {
        // 屏幕顶边在 y = 1000，岛贴着顶边。坐标从左下角算起
        let window = CGRect(x: 400, y: 800, width: 600, height: 200)
        let collapsed = CGRect(x: 642, y: 970, width: 116, height: 30)
        let cases: [(name: String, mouse: CGPoint, isExpanded: Bool, expected: Bool)] = [
            ("刚收起，碰到原来展开的下半截", CGPoint(x: 700, y: 850), false, false),
            ("刚收起，碰到小岛左边的空地", CGPoint(x: 641, y: 985), false, false),
            ("刚收起，碰到小岛右边的空地", CGPoint(x: 759, y: 985), false, false),
            ("刚收起，碰到小岛正下方", CGPoint(x: 700, y: 969), false, false),
            ("收起时，碰到小岛本身", CGPoint(x: 700, y: 985), false, true),
            ("收起时，鼠标顶到屏幕最上沿", CGPoint(x: 700, y: 1000), false, true),
            ("展开时，在下半截", CGPoint(x: 700, y: 850), true, true),
            ("展开时，顶到屏幕最上沿", CGPoint(x: 450, y: 1000), true, true),
            ("展开时，在外面", CGPoint(x: 300, y: 850), true, false),
        ]
        var failures = 0
        for c in cases {
            let actual = isTouchingIsland(mouse: c.mouse, window: window, collapsed: collapsed, isExpanded: c.isExpanded)
            if actual != c.expected {
                failures += 1
                print("失败：\(c.name)，应该是 \(c.expected)，实际是 \(actual)")
            }
        }
        failures += checkDelay()
        exit(failures == 0 ? 0 : 1)
    }
}
