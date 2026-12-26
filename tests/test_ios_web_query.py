"""iPhone 手机直连：网页没登录、没订阅、接口出错时，提示要是看得懂的话。"""
import os
import shutil
import subprocess
import unittest

from swift_case import ROOT
from test_quota_window import skip_or_fail


class IosWebQueryTest(unittest.TestCase):
    def test_messages(self):
        if not shutil.which("node"):
            skip_or_fail(self, "没装 Node，iPhone 登录网页的提示没测")
        r = subprocess.run(["node", os.path.join(ROOT, "tests", "ios_web_query.mjs")], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)


if __name__ == "__main__":
    unittest.main()
