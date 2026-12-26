"""8 段网页抓数脚本的 Node 测试：核对搬家前后逐字一致，并测 7 家中/英/无额度/异常数字页面。"""
import os
import shutil
import subprocess
import unittest

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
TEST_JS = os.path.join(ROOT, "tests", "web_quota_scripts.test.mjs")
BEHAVIOR_JS = os.path.join(ROOT, "tests", "web_quota_scripts_behavior.test.mjs")


class WebQuotaScriptsTest(unittest.TestCase):
    def _run_node(self, script_path):
        node = shutil.which("node")
        if not node:
            if os.environ.get("CI"):
                self.fail("CI 上必须有 Node，不然网页脚本等于没测")
            self.skipTest("这台电脑没装 Node，网页脚本没测")
        env = {**os.environ, "TZ": "UTC"}
        r = subprocess.run([node, "--test", script_path], capture_output=True, text=True, env=env)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_web_quota_scripts(self):
        self._run_node(TEST_JS)

    def test_web_quota_scripts_behavior(self):
        self._run_node(BEHAVIOR_JS)


if __name__ == "__main__":
    unittest.main()
