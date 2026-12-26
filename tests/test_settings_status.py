"""设置窗口过期状态与删除附加账号安全校验（L22）的单元测试。"""
import unittest

from swift_case import SwiftTest


class SettingsStatusTest(SwiftTest):
    def test_settings_status_and_cleanup_safety(self):
        self.run_swift(
            ["AppLang.swift", "QuotaWindow.swift", "SettingsStatus.swift"],
            "settings_status.swift",
        )


if __name__ == "__main__":
    unittest.main()
