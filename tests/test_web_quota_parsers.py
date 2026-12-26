"""7 家网页登录的 Swift 算额度纯函数测试，以及 8 段脚本 Swift 编译期原文校验。"""
import os
import unittest

from swift_case import ROOT, SwiftTest

PARSERS_BASELINE = os.path.join(ROOT, "tests", "fixtures", "web_quota_parsers_baseline.json")
SCRIPTS_RAW = os.path.join(ROOT, "tests", "fixtures", "web_quota_scripts_raw.json")


class WebQuotaParsersTest(SwiftTest):
    def test_web_quota_parsers_and_scripts(self):
        self.run_swift(
            ["AppLang.swift", "WebQuotaScripts.swift", "WebQuotaParsers.swift"],
            "web_quota_parsers.swift",
            PARSERS_BASELINE,
            SCRIPTS_RAW,
        )


if __name__ == "__main__":
    unittest.main()
