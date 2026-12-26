"""过了重置时间又一直查不到时，要显示"—"，不能显示假的 100%。

Mac、iPhone、Android 都读 quota_window_cases.tsv 和 quota_left_cases.tsv；Windows 的在 tests/windows/quota_window.ps1，analyzer 的在 test_analyzer.py。
"""
import json
import os
import shutil
import subprocess
import tempfile
import unittest

from parser_case import NOW
from swift_case import ROOT, SwiftTest

import common

CASES = os.path.join(ROOT, "tests", "quota_window_cases.tsv")
LEFT_CASES = os.path.join(ROOT, "tests", "quota_left_cases.tsv")


def skip_or_fail(test, reason):
    """自己电脑上缺工具就跳过；CI 上不行，不然等于没测。"""
    test.fail(reason) if os.environ.get("CI") else test.skipTest(reason)


class MacTest(SwiftTest):
    def test_mac(self):
        self.run_swift("QuotaWindow.swift", "quota_window.swift", CASES, LEFT_CASES)

    def test_mac_services_that_only_give_what_is_left(self):
        self.run_swift(["AppLang.swift", "ErrorLog.swift", "QuotaWindow.swift", "RingPick.swift", "WidgetTypes.swift", "WidgetModel.swift"],
                       "widget_left.swift", LEFT_CASES)


class PhoneTest(unittest.TestCase):
    def run_ok(self, *args):
        r = subprocess.run(args, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_iphone(self):
        if not shutil.which("node"):
            skip_or_fail(self, "没装 Node，iPhone 的规则没测")
        self.run_ok("node", os.path.join(ROOT, "tests", "ios_quota_window.mjs"), CASES, LEFT_CASES)

    def test_android(self):
        # Mac 自带一个假的 javac，没装 Java 时一运行就报错，所以要真的跑一下
        if not shutil.which("javac") or subprocess.run(["javac", "-version"], capture_output=True).returncode != 0:
            skip_or_fail(self, "没装 Java，Android 的规则没测")
        with tempfile.TemporaryDirectory() as out:
            self.run_ok("javac", "-encoding", "UTF-8", "-d", out,
                        os.path.join(ROOT, "android/src/com/agentwidget/app/QuotaWindow.java"),
                        os.path.join(ROOT, "tests/java/QuotaWindowTest.java"))
            self.run_ok("java", "-cp", out, "QuotaWindowTest", CASES, LEFT_CASES)


class SyncTimeTest(unittest.TestCase):
    """手机靠更新时间判断数字旧不旧，所以数字没变也要隔一会儿同步一次时间。"""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.target = os.path.join(tmp.name, "agent-usage.json")
        self.folder = tmp.name

    def sync(self, updated, used=10):
        common._write_if_changed(self.folder, {"claude": {"updated": updated, "used": used}, "codex": {}})
        with open(self.target) as f:
            return json.load(f)["claude"]

    def test_same_number(self):
        self.sync(NOW)
        self.assertEqual(self.sync(NOW + 899)["updated"], NOW)
        self.assertEqual(self.sync(NOW + 900)["updated"], NOW + 900)

    def test_changed_number_is_written_at_once(self):
        self.sync(NOW)
        self.assertEqual(self.sync(NOW + 1, used=11), {"updated": NOW + 1, "used": 11})

    def test_new_service_or_broken_file(self):
        self.sync(NOW)
        common._write_if_changed(self.folder, {"claude": {"updated": NOW, "used": 10}, "codex": {"updated": NOW}})
        with open(self.target) as f:
            self.assertEqual(json.load(f)["codex"], {"updated": NOW})
        for broken in ("[]", '{"claude": 3}', "坏的"):
            with open(self.target, "w") as f:
                f.write(broken)
            self.assertEqual(self.sync(NOW), {"updated": NOW, "used": 10})


if __name__ == "__main__":
    unittest.main()
