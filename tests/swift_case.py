"""Swift 测试共用的准备工作：把 Sources/ 里只做计算的文件和 tests/swift/ 里的测试一起编译，再运行。"""
import os
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")


@unittest.skipUnless(sys.platform == "darwin", "只有 Mac 能编译 Swift")
class SwiftTest(unittest.TestCase):
    def run_swift(self, source, test, *args):
        sources = [source] if isinstance(source, str) else list(source)
        with tempfile.TemporaryDirectory() as tmp:
            program = os.path.join(tmp, "test")
            build = subprocess.run(["swiftc", "-swift-version", "5", "-parse-as-library",
                                    *[os.path.join(ROOT, "Sources", s) for s in sources],
                                    os.path.join(ROOT, "tests", "swift", test), "-o", program],
                                   capture_output=True, text=True)
            self.assertEqual(build.returncode, 0, build.stderr)
            run = subprocess.run([program, *args], capture_output=True, text=True)
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
