"""编译并运行 tests/swift/island_hover.swift：灵动岛收起后，碰到旁边的空地不能又打开。"""
import os
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")


@unittest.skipUnless(sys.platform == "darwin", "只有 Mac 能编译 Swift")
class IslandHoverTest(unittest.TestCase):
    def test_island_hover(self):
        with tempfile.TemporaryDirectory() as tmp:
            program = os.path.join(tmp, "island_hover")
            build = subprocess.run(["swiftc", "-swift-version", "5", "-parse-as-library",
                                    os.path.join(ROOT, "Sources", "IslandHover.swift"),
                                    os.path.join(ROOT, "tests", "swift", "island_hover.swift"), "-o", program],
                                   capture_output=True, text=True)
            self.assertEqual(build.returncode, 0, build.stderr)
            run = subprocess.run([program], capture_output=True, text=True)
            self.assertEqual(run.returncode, 0, run.stdout)


if __name__ == "__main__":
    unittest.main()
