"""Sources/ErrorLog.swift 的单元测试，含 Python 与 Swift 跨语言共用 errors.log 去重验证。"""
import os
import re
import subprocess
import sys
import tempfile
import unittest

from swift_case import ROOT, SwiftTest

import parser_case  # 先把 HOME 切到临时目录，确保 import common 不碰真实的 ~/.agent-widget
import common


class ErrorLogSwiftTest(SwiftTest):
    def test_error_log_swift_unit(self):
        self.run_swift("ErrorLog.swift", "error_log.swift")

    def test_cross_language_dedup_python_and_swift(self):
        orig_data_dir = common.DATA_DIR
        try:
            with tempfile.TemporaryDirectory() as tmp:
                program = os.path.join(tmp, "error_log_cli")
                build = subprocess.run(
                    [
                        "swiftc", "-swift-version", "5", "-parse-as-library",
                        os.path.join(ROOT, "Sources", "ErrorLog.swift"),
                        os.path.join(ROOT, "tests", "swift", "error_log.swift"),
                        "-o", program,
                    ],
                    capture_output=True,
                    text=True,
                )
                self.assertEqual(build.returncode, 0, build.stderr)

                # 方向 1：先 Python 写，再 Swift 写同一个问题 -> 只留一行
                dir1 = os.path.join(tmp, "py_then_swift")
                os.makedirs(dir1, exist_ok=True)
                common.DATA_DIR = dir1
                common.log_problem("sync", "timeout")
                common.log_problem("other", "keep_me")
                run1 = subprocess.run([program, "log", dir1, "sync", "timeout"], capture_output=True, text=True)
                self.assertEqual(run1.returncode, 0, run1.stdout + run1.stderr)

                with open(os.path.join(dir1, "errors.log"), encoding="utf-8") as f:
                    lines1 = f.read().splitlines()
                self.assertEqual(len(lines1), 2, lines1)
                self.assertTrue(lines1[0].endswith(" other keep_me"), lines1)
                self.assertTrue(re.match(r"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} sync timeout$", lines1[1]), lines1)

                # 方向 2：先 Swift 写，再 Python 写同一个问题 -> 只留一行
                dir2 = os.path.join(tmp, "swift_then_py")
                os.makedirs(dir2, exist_ok=True)
                common.DATA_DIR = dir2
                run2 = subprocess.run(
                    [program, "log", dir2, "save", "config.json NSCocoaErrorDomain 513"],
                    capture_output=True,
                    text=True,
                )
                self.assertEqual(run2.returncode, 0, run2.stdout + run2.stderr)
                common.log_problem("claude", "http 429")
                common.log_problem("save", "config.json NSCocoaErrorDomain 513")

                with open(os.path.join(dir2, "errors.log"), encoding="utf-8") as f:
                    lines2 = f.read().splitlines()
                self.assertEqual(len(lines2), 2, lines2)
                self.assertTrue(lines2[0].endswith(" claude http 429"), lines2)
                self.assertTrue(
                    re.match(r"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} save config\.json NSCocoaErrorDomain 513$", lines2[1]),
                    lines2,
                )
        finally:
            common.DATA_DIR = orig_data_dir


if __name__ == "__main__":
    unittest.main()
