"""Claude Code 插件（claude-mod/）和 collector.py 的测试：额度从插件一路存进 claude.json。"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
FIVE = {"used_percentage": 61, "resets_at": 1_800_007_200}
SEVEN = {"used_percentage": 12.5, "resets_at": 1_800_259_200}


class ClaudeModTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = tmp.name
        self.data = os.path.join(self.home, ".agent-widget")
        os.makedirs(self.data)
        for name in ("common.py", "collector.py"):
            shutil.copy(os.path.join(ROOT, "scripts", name), self.data)
        self.env = {**os.environ, "HOME": self.home, "AGENT_WIDGET_LANG": "zh"}

    def write(self, name, text):
        with open(os.path.join(self.data, name), "w") as f:
            f.write(text)

    def saved(self):
        with open(os.path.join(self.data, "claude.json")) as f:
            return json.load(f)

    def collect(self, kind, payload):
        return subprocess.run([sys.executable, os.path.join(self.data, "collector.py"), kind],
                              input=json.dumps(payload), capture_output=True, text=True, env=self.env)

    def test_mod_saves_quota_and_keeps_the_rest(self):
        self.write("claude.json", json.dumps({
            "model": "Opus", "extra_usage": {"is_enabled": True}, "duet": {"state": "ok"},
            "seven_day_breakdown": {"x": 1}, "five_hour": {"used_percentage": 1, "resets_at": 1}}))
        r = self.collect("claude-mod", {"rate_limits": {"five_hour": FIVE, "seven_day": SEVEN}})
        self.assertEqual((r.returncode, r.stdout, r.stderr), (0, "", ""))
        d = self.saved()
        self.assertLess(abs(time.time() - d.pop("updated")), 60)
        self.assertEqual(d, {
            "source": "mod", "model": "Opus", "five_hour": FIVE, "seven_day": SEVEN,
            "extra_usage": {"is_enabled": True}, "duet": {"state": "ok"}, "seven_day_breakdown": {"x": 1}})

    def test_only_statusline_runs_the_users_own_command(self):
        # 用户原来的状态栏命令只该在状态栏刷新时运行，插件每轮都跑一次就错了
        mark = os.path.join(self.home, "ran")
        self.write("prev_claude.txt", f"touch '{mark}'; echo mine")
        payload = {"rate_limits": {"five_hour": FIVE}, "model": {"display_name": "Opus"}}
        self.assertEqual(self.collect("claude-mod", payload).stdout, "")
        self.assertFalse(os.path.exists(mark))
        self.assertEqual(self.collect("claude", payload).stdout.strip(), "mine")
        self.assertTrue(os.path.exists(mark))
        self.assertEqual(self.saved()["source"], "statusline")

    def test_save_failure_is_reported_to_mod_but_not_shown_in_statusline(self):
        os.mkdir(os.path.join(self.data, "claude.json"))   # 占住文件名，让保存一定失败
        payload = {"rate_limits": {"five_hour": FIVE}, "model": "Opus"}
        mod = self.collect("claude-mod", payload)
        self.assertEqual(mod.returncode, 1)
        self.assertIn("Error", mod.stderr)
        line = self.collect("claude", payload)
        self.assertEqual((line.returncode, line.stdout, line.stderr), (0, "Opus\n", ""))

    def test_mod_end_to_end(self):
        node = shutil.which("node")
        if not node:
            if os.environ.get("CI"):
                self.fail("CI 上必须有 Node，不然插件等于没测")
            self.skipTest("这台电脑没装 Node，插件没测")
        r = subprocess.run([node, "--test", os.path.join(ROOT, "tests", "claude_mod.test.mjs")],
                           capture_output=True, text=True, env={**self.env, "MOD_TEST_HOME": self.home})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        d = self.saved()
        self.assertEqual((d["source"], d["five_hour"], d["seven_day"]), ("mod", FIVE, SEVEN))


if __name__ == "__main__":
    unittest.main()
