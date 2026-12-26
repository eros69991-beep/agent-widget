"""没有 5 小时额度的账号不画那个圆环；太久没更新的要留着。"""
import unittest

from swift_case import SwiftTest


class RingPickTest(SwiftTest):
    def test_ring_pick(self):
        self.run_swift("RingPick.swift", "ring_pick.swift")


if __name__ == "__main__":
    unittest.main()
