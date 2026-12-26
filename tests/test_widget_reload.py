"""WidgetModel.reload() 的多场景基准测试：隔离真实数据目录、电池与时间，中英文全量比对。"""
import os
import unittest

from swift_case import ROOT, SwiftTest


class WidgetReloadTest(SwiftTest):
    def test_widget_reload_baseline(self):
        baseline = os.path.join(ROOT, "tests", "fixtures", "widget_reload_baseline.json")
        self.assertTrue(os.path.exists(baseline), f"基准文件不存在：{baseline}")
        self.run_swift(
            [
                "AppLang.swift",
                "ErrorLog.swift",
                "QuotaWindow.swift",
                "RingPick.swift",
                "WidgetTypes.swift",
                "WidgetModel.swift",
            ],
            "widget_reload.swift",
            baseline,
        )


if __name__ == "__main__":
    unittest.main()
