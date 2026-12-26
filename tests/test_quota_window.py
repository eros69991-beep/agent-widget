"""过了重置时间又一直查不到时，要显示"—"，不能显示假的 100%。"""
import unittest

from swift_case import SwiftTest


class QuotaWindowTest(SwiftTest):
    def test_quota_window(self):
        self.run_swift("QuotaWindow.swift", "quota_window.swift")


if __name__ == "__main__":
    unittest.main()
