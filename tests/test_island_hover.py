"""灵动岛收起后，碰到旁边的空地不能又打开；鼠标路过也不能打开。"""
import unittest

from swift_case import SwiftTest


class IslandHoverTest(SwiftTest):
    def test_island_hover(self):
        self.run_swift("IslandHover.swift", "island_hover.swift")


if __name__ == "__main__":
    unittest.main()
