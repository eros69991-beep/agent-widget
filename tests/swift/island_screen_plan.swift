// Sources/IslandScreenPlan.swift 的单元测试，由 tests/test_island_screen_plan.py 编译运行。
import Foundation

private var failures = 0

private func expect(_ actual: IslandScreenAction, _ expected: IslandScreenAction, _ name: String) {
    if actual != expected {
        fputs("FAIL [\(name)]: expected \(expected), got \(actual)\n", stderr)
        failures += 1
    }
}

@main
enum IslandScreenPlanTestMain {
    static func main() {
        // 全部 4 种输入组合（真值表）
        expect(islandScreenAction(hasScreen: false, isShown: false), .wait, "no screen on launch -> wait")
        expect(islandScreenAction(hasScreen: true,  isShown: false), .show, "screen appears while not shown -> show")
        expect(islandScreenAction(hasScreen: true,  isShown: true),  .relayout, "screen changes while shown -> relayout")
        expect(islandScreenAction(hasScreen: false, isShown: true),  .wait, "all screens gone while shown -> wait (do nothing)")

        // 连续场景：无屏启动 -> 仍无屏 -> 屏幕回来 -> 再改分辨率
        var isShown = false
        let step1 = islandScreenAction(hasScreen: false, isShown: isShown)
        expect(step1, .wait, "sequence step1: launch without screen")
        let step2 = islandScreenAction(hasScreen: false, isShown: isShown)
        expect(step2, .wait, "sequence step2: still no screen")
        let step3 = islandScreenAction(hasScreen: true, isShown: isShown)
        expect(step3, .show, "sequence step3: screen returns")
        if step3 == .show { isShown = true }
        let step4 = islandScreenAction(hasScreen: true, isShown: isShown)
        expect(step4, .relayout, "sequence step4: screen resized after recovery")

        if failures > 0 {
            fputs("Total failures: \(failures)\n", stderr)
            exit(1)
        }
        print("PASS: all IslandScreenPlan assertions passed.")
    }
}
