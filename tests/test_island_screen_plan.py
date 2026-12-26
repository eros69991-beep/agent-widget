"""无屏幕启动与屏幕恢复判断（L24）的单元测试。"""
import unittest

from swift_case import SwiftTest


class IslandScreenPlanTest(SwiftTest):
    def test_island_screen_plan(self):
        self.run_swift("IslandScreenPlan.swift", "island_screen_plan.swift")


if __name__ == "__main__":
    unittest.main()
