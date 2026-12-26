"""一家查额度出错，只能影响它自己：别家照查，时间存下来，汇总和同步照做，错误记进 errors.log。"""
import io
import json
import os
import shutil
import sys
import unittest
from unittest import mock

from parser_case import NOW, TEST_HOME

import common
import fetch_local
import fetcher

MINUTE = 60
# 查的顺序和多久查一次，改 fetcher.py 时不能不小心改掉
SERVICES = [("gemini", 60), ("codex", 120), ("muse", 120), ("kimi", 180), ("minimax", 180), ("glm", 180),
            ("deepseek", 180), ("copilot", 180), ("openrouter", 180), ("workbuddy", 180), ("grokbot", 180),
            ("cursor", 180), ("siliconflow", 180), ("windsurf", 180), ("trae", 180), ("geminiapp", 600)]
NAMES = [name for name, _ in SERVICES]
SECRET = "sk-fake-secret-000"


class MainTest(unittest.TestCase):
    def setUp(self):
        self.data = os.path.join(TEST_HOME, ".agent-widget")
        self.clean()
        self.addCleanup(self.clean)
        self.now, self.called, self.broken = NOW, [], set()
        self.insights, self.sync = mock.Mock(), mock.Mock()
        patches = [mock.patch("fetcher.time.time", side_effect=lambda: self.now),
                   mock.patch("fetcher._ask_claude", side_effect=lambda *a: self.fetch("claude")),
                   mock.patch("fetcher._fetch_account", side_effect=lambda acc, state: self.fetch(acc["id"])),
                   mock.patch("fetcher.sync_icloud", self.sync),
                   mock.patch.dict(sys.modules, {"analyzer": self.insights})]
        patches += [mock.patch(f"fetcher.fetch_{n}", side_effect=lambda state, n=n: self.fetch(n)) for n in NAMES]
        for p in patches:
            p.start()
            self.addCleanup(p.stop)
        fetcher.save("accounts.json", {"accounts": [
            {"id": "one", "provider": "kimi", "label": "someone@example.com"},
            {"id": "two", "provider": "codex"}]})

    def clean(self):
        shutil.rmtree(self.data)
        os.makedirs(os.path.join(self.data, "acc_data"))

    def fetch(self, name):
        self.called.append(name)
        if name in self.broken:
            raise AttributeError(f"list has no get, token={SECRET}")

    def run_main(self):
        self.called = []
        fetcher.main()
        return self.called

    def errors(self):
        try:
            with open(os.path.join(self.data, "errors.log"), encoding="utf-8") as f:
                return f.read().splitlines()
        except FileNotFoundError:
            return []

    def test_every_service_is_asked_in_order(self):
        self.assertEqual(self.run_main(), ["claude", *NAMES, "one", "two"])
        self.assertEqual(self.errors(), [])

    def test_one_broken_service_does_not_stop_the_others(self):
        for name in ["claude", *NAMES, "one", "two"]:
            with self.subTest(name):
                self.clean()
                fetcher.save("accounts.json", {"accounts": [{"id": "one", "provider": "kimi", "label": "someone@example.com"},
                                                            {"id": "two", "provider": "codex"}]})
                self.insights.build_insights.reset_mock()
                self.sync.reset_mock()
                self.broken = {name}
                self.assertEqual(self.run_main(), ["claude", *NAMES, "one", "two"])
                self.insights.build_insights.assert_called_once()
                self.sync.assert_called_once()
                state = fetcher.load("fetcher_state.json")
                for key in [*NAMES, "acc_one", "acc_two"]:
                    self.assertEqual(state[key + "_last"], NOW)
                who = {"one": "acc_kimi", "two": "acc_codex"}.get(name, name)
                self.assertEqual(len(self.errors()), 1)
                self.assertIn(f" {who} AttributeError fetcher.py:", self.errors()[0])

    def test_broken_service_is_not_asked_every_minute(self):
        self.broken = set(NAMES) | {"one", "two"}
        asked = {n: 0 for n in [*NAMES, "one", "two"]}
        for minute in range(60):
            self.now = NOW + minute * MINUTE
            for name in self.run_main():
                if name != "claude":
                    asked[name] += 1
        self.assertEqual(asked, {**{n: 3600 // every for n, every in SERVICES}, "one": 20, "two": 20})

    def test_finished_services_are_remembered_if_closed_halfway(self):
        with mock.patch("fetcher.fetch_glm", side_effect=KeyboardInterrupt):
            with self.assertRaises(KeyboardInterrupt):
                fetcher.main()
        self.now += 30
        self.assertEqual(self.run_main(), ["claude", *NAMES[NAMES.index("glm"):], "one", "two"])

    def test_broken_summary_does_not_stop_the_sync(self):
        self.insights.build_insights.side_effect = ValueError("坏了")
        self.run_main()
        self.sync.assert_called_once()
        self.assertIn(" analyzer ValueError ", self.errors()[0])

    def test_log_has_no_secret_and_no_account_name(self):
        self.broken = set(NAMES) | {"one", "two"}
        self.run_main()
        text = "\n".join(self.errors())
        self.assertNotIn(SECRET, text)
        self.assertNotIn("someone@example.com", text)

    def test_log_keeps_the_newest_200_lines(self):
        self.broken = {"gemini"}
        for i in range(205):
            self.now = NOW + i * MINUTE
            self.run_main()
        with mock.patch("common.time.strftime", return_value="最新"):
            self.now += MINUTE
            self.run_main()
        self.assertEqual(len(self.errors()), 200)
        self.assertTrue(self.errors()[-1].startswith("最新 gemini "))

    def test_unwritable_log_does_not_stop_the_others(self):
        os.makedirs(os.path.join(self.data, "errors.log"))   # 同名文件夹，读写都会失败
        self.broken = {"gemini"}
        self.assertEqual(self.run_main(), ["claude", *NAMES, "one", "two"])

    def test_damaged_log_starts_over(self):
        with open(os.path.join(self.data, "errors.log"), "wb") as f:
            f.write(b"\xff\xfe\x00bad")
        self.broken = {"gemini"}
        self.run_main()
        self.assertEqual(len(self.errors()), 1)


class OddReplyTest(unittest.TestCase):
    """真的查询函数收到看不懂的格式时，整个查询也要走完。"""

    ODD = (None, [], [1], "x", 5, True, {"rate_limit": [1]}, {"rate_limit": {"primary_window": {"used_percent": "abc"}}},
           {"five_hour": {"utilization": "abc"}}, {"response": {"groups": [1]}}, {"limits": 5}, {"data": [1]})

    def setUp(self):
        self.data = os.path.join(TEST_HOME, ".agent-widget")
        self.config = os.path.join(TEST_HOME, "acc")
        self.clean()
        self.addCleanup(self.clean)
        self.reply = None
        for target, options in (
            ("urllib.request.urlopen", {"side_effect": lambda *a, **k: io.StringIO(json.dumps(self.reply))}),
            ("subprocess.run", {"side_effect": OSError("测试不能运行外部命令")}),
            ("fetch_local.claude_token", {"return_value": "fake"}),
            ("fetch_local.codex_auth", {"return_value": ("fake", None)}),
            ("fetch_local.post_local", {"side_effect": lambda *a: self.reply}),
            ("fetcher.sync_icloud", {}),
        ):
            p = mock.patch(target, **options)
            p.start()
            self.addCleanup(p.stop)

    def clean(self):
        for folder in (self.data, self.config, os.path.join(TEST_HOME, ".gemini")):
            shutil.rmtree(folder, ignore_errors=True)
        os.makedirs(os.path.join(self.data, "acc_data"))

    def test_odd_replies(self):
        for reply in self.ODD:
            with self.subTest(reply=reply):
                self.clean()
                os.makedirs(self.config)
                for name, d in (("auth.json", {"tokens": {"access_token": "fake"}}),
                                (".credentials.json", {"claudeAiOauth": {"accessToken": "fake"}})):
                    with open(os.path.join(self.config, name), "w") as f:
                        json.dump(d, f)
                keys = ("kimi", "minimax", "glm", "deepseek", "copilot", "openrouter", "siliconflow", "cursor")
                fetcher.save("providers_auth.json", {k: {"api_key": "fake"} for k in keys})
                fetcher.save("accounts.json", {"accounts": [
                    {"id": f"a_{p}", "provider": p, "api_key": "fake", "config_dir": self.config}
                    for p in ("claude", "codex", *keys)]})
                self.reply = reply
                fetcher.main()
                state = fetcher.load("fetcher_state.json")
                self.assertIn("acc_a_siliconflow_last", state)
                self.assertTrue(os.path.exists(os.path.join(self.data, "insights.json")))

    def test_odd_antigravity_file_is_skipped(self):
        folder = os.path.join(TEST_HOME, ".gemini/antigravity/daemon")
        os.makedirs(folder)
        for port, content in ((1111, [1]), (2222, {"csrfToken": "fake"})):
            with open(os.path.join(folder, f"hub_{port}.json"), "w") as f:
                json.dump(content, f)
        self.assertEqual([c["ext_port"] for c in fetch_local.hub_candidates()], [2222])


class AccountTest(unittest.TestCase):
    def test_each_account_goes_to_the_right_way(self):
        ways = ("claude", "codex", "agy", "web", "key")
        cases = [({"provider": "claude"}, "claude"), ({"provider": "codex"}, "codex"), ({"provider": "gemini"}, "agy"),
                 ({"provider": "agy"}, "agy"), ({"provider": "kimi"}, "key"), ({"provider": "kimi", "kind": "web"}, "web")]
        cases += [({"provider": p}, "web") for p in ("muse", "cursor", "windsurf", "trae", "grokbot", "workbuddy")]
        for acc, expected in cases:
            with self.subTest(acc):
                fakes = {f"_fetch_{w}_acc": mock.Mock() for w in ways}
                with mock.patch.multiple("fetch_accounts", **fakes):
                    fetcher._fetch_account(acc, {})
                self.assertEqual([w for w in ways if fakes[f"_fetch_{w}_acc"].called], [expected])


class LogErrorTest(unittest.TestCase):
    def test_line_is_the_last_one_in_our_code(self):
        self.addCleanup(lambda: os.path.exists(path) and os.remove(path))
        path = os.path.join(common.DATA_DIR, "errors.log")
        reply = {"response": {"groups": [{"buckets": [{"bucketId": "x", "remainingFraction": "abc"}]}]}}
        patcher = mock.patch("fetch_local.post_local", return_value=reply)
        patcher.start()
        self.addCleanup(patcher.stop)
        try:   # try_conn 调 parse_summary 时出错，要记里面那一行
            fetch_local.try_conn({"port": 1, "tls": False, "token": "fake"})
        except ValueError as e:
            common.log_error("gemini", e)
        with open(path, encoding="utf-8") as f:
            line = f.read().split()
        self.assertEqual(line[2:4], ["gemini", "ValueError"])
        name, number = line[4].split(":")
        with open(os.path.join(os.path.dirname(common.__file__), name), encoding="utf-8") as f:
            self.assertIn("float(frac)", f.read().splitlines()[int(number) - 1])

    def test_file_is_where_it_really_broke(self):
        path = os.path.join(common.DATA_DIR, "errors.log")
        self.addCleanup(lambda: os.path.exists(path) and os.remove(path))
        fetcher._guard("claude", fetcher._ask_claude, {"claude_asks": 5}, False)
        with open(path, encoding="utf-8") as f:
            self.assertIn(" claude TypeError claude_schedule.py:", f.read())


if __name__ == "__main__":
    unittest.main()
