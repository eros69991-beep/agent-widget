"""菜单栏图标提示（L23）的单元测试：覆盖 5 类小字及旧写法错句防回归。"""
import unittest

from swift_case import SwiftTest


class MenuBarTipTest(SwiftTest):
    def test_menu_bar_tip(self):
        self.run_swift("MenuBarTip.swift", "menu_bar_tip.swift")


if __name__ == "__main__":
    unittest.main()
