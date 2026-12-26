"""解析测试共用的准备工作：换到临时文件夹、把时间固定住、禁止联网和运行外部命令。

运行全部测试：python3 -m unittest discover -s tests -v
"""
import os
import sys
import tempfile
import unittest
from unittest import mock

# common.py 一加载就会在用户文件夹里建 ~/.agent-widget，所以要先换成临时文件夹再加载
_HOME = tempfile.TemporaryDirectory()
TEST_HOME = _HOME.name
os.environ["HOME"] = TEST_HOME
os.environ["AGENT_WIDGET_LANG"] = "zh"
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts"))
import fetcher  # noqa: E402

NOW = 1_800_000_000                    # 2027-01-15 08:00:00 UTC
RESET_ISO = "2027-01-15T10:00:00Z"     # NOW 之后两小时
RESET = 1_800_007_200
NOT_A_DICT = (None, [], [1], "x", 5)


class ParserTest(unittest.TestCase):
    def setUp(self):
        for target, options in (
            ("fetcher.time.time", {"return_value": NOW}),
            ("fetcher.urllib.request.urlopen", {"side_effect": AssertionError("测试不能联网")}),
            ("fetcher.subprocess.run", {"side_effect": AssertionError("测试不能运行外部命令")}),
        ):
            patcher = mock.patch(target, **options)
            patcher.start()
            self.addCleanup(patcher.stop)

    def assert_no_data(self, parse, *payloads):
        for payload in payloads:
            with self.subTest(payload=payload):
                self.assertIsNone(parse(payload))
