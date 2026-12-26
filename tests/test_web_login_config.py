"""7 家网页登录窗口差异表（中英文基线）与路径现取、参数优先、域名筛选、清除行为的 Swift 测试。"""
import os
import unittest

from swift_case import ROOT, SwiftTest

BASELINE = os.path.join(ROOT, "tests", "fixtures", "web_login_config_baseline.json")


class WebLoginConfigTest(SwiftTest):
    def test_web_login_config(self):
        self.run_swift(["AppLang.swift", "WebLoginConfig.swift"], "web_login_config.swift", BASELINE)


if __name__ == "__main__":
    unittest.main()
