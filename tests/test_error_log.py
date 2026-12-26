"""查不到额度、同步不到手机时，要在 errors.log 里留一行，而且不能带令牌、账号和网址。"""
import io
import json
import os
import shutil
import subprocess
import sys
import unittest
import urllib.error
from unittest import mock

from parser_case import NOW, TEST_HOME

import common
import fetch_accounts
import fetch_common
import fetch_keys
import fetch_local
import fetch_web
import fetcher

SECRET = "sk-fake-secret-000"
DATA = os.path.join(TEST_HOME, ".agent-widget")
SCRIPTS = os.path.dirname(common.__file__)
DEEPSEEK_OK = {"balance_infos": [{"currency": "CNY", "total_balance": "10"}]}


def http_error(code, url="https://example.com/" + SECRET):
    return urllib.error.HTTPError(url, code, f"token={SECRET}", {}, None)


class ErrorLogTest(unittest.TestCase):
    def setUp(self):
        shutil.rmtree(DATA, ignore_errors=True)
        os.makedirs(os.path.join(DATA, "acc_data"))
        self.addCleanup(lambda: (shutil.rmtree(DATA, ignore_errors=True), os.makedirs(os.path.join(DATA, "acc_data"))))
        self.now = NOW
        self.replies = []   # 依次返回的内容，是错误就抛出去
        self.helper = None   # 假的前台助手
        # 自己电脑上可能真的设了这些，会让别的几家也去查
        environ = {k: v for k, v in os.environ.items() if not k.endswith(("_KEY", "_TOKEN"))}
        patcher = mock.patch.dict(os.environ, environ, clear=True)
        patcher.start()
        self.addCleanup(patcher.stop)
        for target, options in (("time.time", {"side_effect": lambda: self.now}),
                                ("time.strftime", {"side_effect": self.clock}),
                                ("urllib.request.urlopen", {"side_effect": self.urlopen}),
                                ("subprocess.run", {"side_effect": self.run_command}),
                                # 默认什么都没登录，别的测试留下的假登录文件不能算数
                                ("fetch_local.claude_token", {"return_value": None}), ("fetch_local.codex_auth", {"return_value": None}),
                                ("fetch_local.find_candidates", {"return_value": []}), ("fetch_local.hub_candidates", {"return_value": []}),
                                ("fetcher._build_insights", {}), ("fetcher.sync_icloud", {})):
            patcher = mock.patch(target, **options)
            patcher.start()
            self.addCleanup(patcher.stop)

    def clock(self, *args):
        minutes = int(self.now - NOW) // 60
        return f"2027-01-15 {8 + minutes // 60:02d}:{minutes % 60:02d}:00"

    def run_command(self, command, **kwargs):
        if self.helper and command[0].endswith("/MuseLogin"):
            return self.helper()
        raise OSError("测试不能运行外部命令")

    def urlopen(self, *args, **kwargs):
        reply = self.replies.pop(0) if self.replies else urllib.error.URLError(TimeoutError(SECRET))
        if isinstance(reply, Exception):
            raise reply
        return io.StringIO(json.dumps(reply))

    def use(self, **keys):
        common.save("providers_auth.json", {name: {"api_key": key} for name, key in keys.items()})

    def lines(self):
        try:
            with open(os.path.join(DATA, "errors.log"), encoding="utf-8") as f:
                text = f.read()
        except FileNotFoundError:
            return []
        self.assertNotIn(SECRET, text)
        self.assertNotIn("http:", text)
        self.assertNotIn("https:", text)
        return text.splitlines()

    def run_main(self, minutes=0):
        self.now += minutes * 60
        fetcher.main()
        return [line[common.TIME_LENGTH + 1:] for line in self.lines()]

    def test_nothing_to_ask_is_not_a_problem(self):
        self.assertEqual(self.run_main(), [])

    def test_http_error(self):
        self.use(deepseek=SECRET)
        self.replies = [http_error(401)]
        self.assertEqual(self.run_main(), ["deepseek http 401"])

    def test_no_network(self):
        self.use(deepseek=SECRET)
        self.assertEqual(self.run_main(), ["deepseek TimeoutError"])

    def test_unreadable_reply(self):
        for name in ("deepseek", "openrouter", "siliconflow", "kimi", "minimax", "glm", "copilot"):
            with self.subTest(name):
                self.now += 3600
                self.use(**{name: SECRET})
                self.replies = [{"hello": 1}] * 8
                self.assertEqual(self.run_main()[-1], f"{name} unreadable reply")

    def test_same_problem_keeps_one_line_with_the_newest_time(self):
        self.use(deepseek=SECRET, openrouter=SECRET)
        for _ in range(3):
            self.assertEqual(sorted(self.run_main(minutes=5)), ["deepseek TimeoutError", "openrouter TimeoutError"])
        self.assertTrue(all(line.startswith("2027-01-15 08:15:00 ") for line in self.lines()))

    def test_different_problems_are_both_kept(self):
        self.use(deepseek=SECRET)
        self.run_main()
        self.replies = [http_error(500)]
        self.assertEqual(self.run_main(minutes=5), ["deepseek TimeoutError", "deepseek http 500"])

    def test_working_again_adds_nothing(self):
        self.use(deepseek=SECRET)
        self.run_main()
        self.replies = [DEEPSEEK_OK]
        self.assertEqual(self.run_main(minutes=5), ["deepseek TimeoutError"])
        self.assertTrue(self.lines()[0].startswith("2027-01-15 08:00:00 "))

    def test_second_address_works(self):
        self.use(kimi=SECRET)   # 先查余额接口，不行再查另一个
        self.replies = [http_error(404), {"usage": {"limit": 100, "used": 10}}]
        self.assertEqual(self.run_main(), [])

    def test_all_addresses_fail(self):
        self.use(kimi=SECRET)
        self.replies = [http_error(401), http_error(404)]
        self.assertEqual(self.run_main(), ["kimi http 401, http 404"])

    def test_claude_and_codex(self):
        with mock.patch("fetch_local.claude_token", return_value=SECRET), \
                mock.patch("fetch_local.codex_auth", return_value=(SECRET, None)):
            self.replies = [http_error(429), http_error(401)]
            self.assertEqual(self.run_main(), ["claude http 429", "codex http 401"])

    def test_every_way_to_fail(self):
        """每一家碰到"返回错误码、断网、返回的内容看不懂"，都要留下原因。数字是一共问几次。"""
        self.use(**{name: SECRET for name in ("kimi", "minimax", "glm", "deepseek", "openrouter", "siliconflow", "copilot")})
        codex_dir = os.path.join(TEST_HOME, "codex-acc")
        os.makedirs(codex_dir)
        self.addCleanup(shutil.rmtree, codex_dir)
        with open(os.path.join(codex_dir, "auth.json"), "w") as f:
            json.dump({"tokens": {"access_token": SECRET}}, f)
        account = {"id": "a1", "config_dir": codex_dir, "api_key": SECRET}
        muse = {"token": SECRET, "cookie": None, "endpoint": "https://example.com/x"}
        ways = [(name, getattr(module, "fetch_" + name), ({},), times) for name, module, times in (
            ("kimi", fetch_keys, 2), ("minimax", fetch_keys, 2), ("glm", fetch_keys, 8), ("deepseek", fetch_keys, 1),
            ("openrouter", fetch_keys, 1), ("siliconflow", fetch_keys, 1), ("copilot", fetch_web, 1),
            ("claude", fetch_local, 1), ("codex", fetch_local, 1), ("muse", fetch_web, 1))]
        ways += [("acc_claude", fetch_accounts._fetch_claude_acc, (account, {}), 1),
                 ("acc_codex", fetch_accounts._fetch_codex_acc, (account,), 1)]
        ways += [("acc_" + name, fetch_accounts._fetch_key_acc, ({**account, "provider": name},), times) for name, times in (
            ("deepseek", 1), ("openrouter", 1), ("siliconflow", 1), ("copilot", 1))]
        with mock.patch("fetch_local.claude_token", return_value=SECRET), \
                mock.patch("fetch_local.codex_auth", return_value=(SECRET, None)), \
                mock.patch("fetch_accounts.claude_token_for_dir", return_value=SECRET), \
                mock.patch("fetch_web.muse_auth", side_effect=lambda: dict(muse)):
            for name, fetch, args, times in ways:
                for reply, expected in ((http_error(500), "http 500"), (ConnectionResetError(SECRET), "ConnectionResetError"),
                                        (urllib.error.URLError("no " + SECRET), "URLError"), ({"hello": 1}, "unreadable reply")):
                    with self.subTest(name, expected=expected):
                        fetch_common.failures.clear()
                        self.replies = [reply] * times
                        fetch(*args)
                        self.assertEqual(fetch_common.failures, [expected] * times)
                        self.assertEqual(self.replies, [])

    def test_web_providers_with_their_own_token(self):
        """有令牌的先直接问，没问到也要留下原因。"""
        common.save("providers_auth.json", {"grokbot": {"api_key": SECRET, "team_id": "t"}, "cursor": {"api_key": SECRET}})
        account = {"id": "a1", "store_uuid": ""}
        with mock.patch("fetch_web._cursor_keychain_cookie", return_value=SECRET), \
                mock.patch("fetch_accounts._keychain_get", return_value=SECRET):
            for name, fetch, args, times in (
                    ("grokbot", fetch_web.fetch_grokbot, ({},), 1), ("cursor", fetch_web.fetch_cursor, ({},), 2),
                    ("acc_muse", fetch_accounts._fetch_web_acc, ({**account, "provider": "muse"},), 1),
                    ("acc_cursor", fetch_accounts._fetch_web_acc, ({**account, "provider": "cursor"},), 1)):
                for reply, expected in ((http_error(500), "http 500"), (ConnectionResetError(SECRET), "ConnectionResetError"),
                                        ({"hello": 1}, "unreadable reply")):
                    with self.subTest(name, expected=expected):
                        fetch_common.failures.clear()
                        self.replies = [reply] * times
                        fetch(*args)
                        self.assertEqual(fetch_common.failures, [expected] * times)

    def test_account_web_page_without_a_quota(self):
        common.save_acc_data("a1_web_state", {"logged_in": True})
        common.save("accounts.json", {"accounts": [{"id": "a1", "provider": "trae"}]})
        with mock.patch("fetch_accounts.os.path.exists", return_value=True):
            self.helper = lambda: mock.Mock(returncode=0)
            self.assertEqual(self.run_main(), ["acc_trae no quota on the web page"])
            self.helper = mock.Mock(side_effect=subprocess.TimeoutExpired(SECRET, 25))
            self.assertEqual(self.run_main(minutes=30)[-1], "acc_trae TimeoutExpired")
            before = self.lines()
            self.helper = lambda: common.save_acc_data("a1", {"updated": self.now})
            self.run_main(minutes=30)
            self.assertEqual(self.lines(), before)

    def test_account_with_a_second_address(self):
        common.save("accounts.json", {"accounts": [{"id": "a1", "provider": "minimax", "api_key": SECRET}]})
        reply = {"model_remains": [{"model_name": "M", "current_interval_total_count": 10, "current_interval_usage_count": 1}]}
        self.replies = [http_error(404), reply]
        self.assertEqual(self.run_main(), [])
        self.assertTrue(common.load_acc_data("a1").get("updated"))

    def test_account_from_the_agy_command(self):
        folder = os.path.join(TEST_HOME, "agy-acc")
        os.makedirs(folder)
        self.addCleanup(shutil.rmtree, folder)
        for result, expected in ((mock.Mock(returncode=3, stdout=SECRET), "agy exit 3"),
                                 (mock.Mock(returncode=0, stdout=SECRET), "unreadable reply"),
                                 (mock.Mock(returncode=0, stdout='{"x": 1}'), "unreadable reply"),
                                 (subprocess.TimeoutExpired(SECRET, 20), "TimeoutExpired")):
            with self.subTest(expected), mock.patch("fetch_accounts.os.path.exists", return_value=True), \
                    mock.patch("fetch_accounts.subprocess.run", side_effect=[result]):
                fetch_common.failures.clear()
                fetch_accounts._fetch_agy_acc({"id": "a1", "config_dir": folder})
                self.assertEqual(fetch_common.failures, [expected])

    def test_antigravity(self):
        found = [{"pid": 0, "ext_port": 1234, "hub": True, "token": SECRET}]
        with mock.patch("fetch_local.find_candidates", return_value=[]), mock.patch("fetch_local.hub_candidates") as hub:
            hub.return_value = []
            self.assertEqual(self.run_main(), [])   # 没开 Antigravity
            hub.return_value = found
            with mock.patch("fetch_local.post_local", side_effect=ConnectionRefusedError(SECRET)):
                self.assertEqual(self.run_main(minutes=2), ["gemini ConnectionRefusedError"])
            with mock.patch("fetch_local.post_local", return_value={}):
                self.assertEqual(self.run_main(minutes=2)[-1], "gemini unreadable reply")

    def web(self, name, reads):
        common.save(f"{name}_web_state.json", {"logged_in": True})

        def helper():
            if reads:
                common.save(f"{name}.json", {"updated": self.now})
            return mock.Mock(returncode=0)
        self.helper = helper

    def test_web_page_without_a_quota(self):
        for name in ("workbuddy", "grokbot", "geminiapp", "cursor", "windsurf", "trae"):
            with self.subTest(name), mock.patch("fetch_web.os.path.exists", return_value=True):
                self.now += 3600
                self.web(name, reads=True)
                self.assertNotIn(f"{name} no quota on the web page", self.run_main())
                self.web(name, reads=False)
                self.assertIn(f"{name} no quota on the web page", self.run_main(minutes=15))
                self.helper = mock.Mock(side_effect=subprocess.TimeoutExpired(SECRET, 25))
                self.assertIn(f"{name} TimeoutExpired", self.run_main(minutes=15))
                os.remove(os.path.join(DATA, f"{name}_web_state.json"))

    def test_accounts_are_logged_without_their_name(self):
        for prov, replies, expected in (
                ("deepseek", [http_error(401)], "http 401"), ("deepseek", [{"x": 1}], "unreadable reply"),
                ("minimax", [http_error(401), http_error(403)], "http 401, http 403"),
                ("glm", [http_error(401)] * 4, "http 401"), ("kimi", [http_error(401)] * 2, "http 401")):
            with self.subTest(prov, expected=expected):
                self.now += 3600
                common.save("accounts.json", {"accounts": [
                    {"id": "id-" + SECRET, "provider": prov, "label": "someone@example.com", "api_key": SECRET}]})
                self.replies = list(replies)
                self.assertEqual(self.run_main()[-1], f"acc_{prov} {expected}")
                self.assertNotIn("someone", "".join(self.lines()))
        self.replies = [DEEPSEEK_OK]
        before = self.lines()
        common.save("accounts.json", {"accounts": [{"id": "ok", "provider": "deepseek", "api_key": SECRET}]})
        self.run_main(minutes=5)
        self.assertEqual(self.lines(), before)

    def test_broken_file(self):
        self.assertEqual(common.load("kimi.json"), {})
        self.assertEqual(common.load_acc_data("nobody"), {})
        self.assertEqual(self.lines(), [])
        for path in ("kimi.json", "acc_data/a1.json"):
            with open(os.path.join(DATA, path), "w") as f:
                f.write('{"half": ')
        self.assertEqual((common.load("kimi.json"), common.load_acc_data("a1")), ({}, {}))
        self.assertIn(" kimi.json JSONDecodeError common.py:", self.lines()[0])
        self.assertIn(" acc_data JSONDecodeError common.py:", self.lines()[1])

    def test_icloud(self):
        folder = os.path.join(TEST_HOME, "icloud")
        with mock.patch("common.ICLOUD_DIR", folder), mock.patch("common.CLOUDDOCS_DIR", os.path.join(TEST_HOME, "no", "x")):
            os.makedirs(folder)
            self.addCleanup(shutil.rmtree, folder)
            common.sync_icloud()
            self.assertEqual(self.lines(), [])
            with mock.patch("common.shutil.move", side_effect=PermissionError(SECRET)):
                common.save("claude.json", {"updated": NOW})
                common.sync_icloud()
        self.assertIn(" icloud PermissionError common.py:", self.lines()[0])

    def test_icloud_folder_cannot_be_made(self):
        with mock.patch("common.ICLOUD_DIR", "/no"), mock.patch("common.CLOUDDOCS_DIR", os.path.join(TEST_HOME, "AgentWidget")), \
                mock.patch("common.os.makedirs", side_effect=PermissionError(SECRET)):
            common.sync_icloud()
        self.assertIn(" icloud PermissionError common.py:", self.lines()[0])


class CollectorTest(unittest.TestCase):
    """状态栏那边不能往外打印错误，所以更要写日志。"""

    def setUp(self):
        self.home = os.path.join(TEST_HOME, "collector")
        self.addCleanup(shutil.rmtree, self.home, True)
        self.data = os.path.join(self.home, ".agent-widget")
        os.makedirs(self.data)

    def collect(self, kind, text):
        run = subprocess.run([sys.executable, os.path.join(SCRIPTS, "collector.py"), kind], input=text, text=True,
                             capture_output=True, env={**os.environ, "HOME": self.home})
        path = os.path.join(self.data, "errors.log")
        if not os.path.exists(path):
            return run, ""
        with open(path, encoding="utf-8") as f:
            return run, f.read()

    def test_good_data_logs_nothing(self):
        run, log = self.collect("claude", '{"model": "x", "rate_limits": {"five_hour": {"used_percentage": 1}}}')
        self.assertEqual((run.returncode, log), (0, ""))

    def test_odd_data(self):
        for kind, who, code in (("claude", " claude statusline AttributeError ", 0), ("claude-mod", " claude-mod AttributeError ", 1)):
            with self.subTest(kind):
                run, log = self.collect(kind, json.dumps({"rate_limits": [SECRET]}))
                self.assertIn(who, log)
                self.assertNotIn(SECRET, log)
                self.assertEqual(run.returncode, code)

    def test_previous_command_too_slow(self):
        with open(os.path.join(self.data, "prev_claude.txt"), "w") as f:
            f.write("sleep 7")
        run, log = self.collect("claude", '{"model": "x"}')
        self.assertIn(" claude previous statusline TimeoutExpired ", log)
        self.assertEqual(run.stdout, "x\n")


if __name__ == "__main__":
    unittest.main()
