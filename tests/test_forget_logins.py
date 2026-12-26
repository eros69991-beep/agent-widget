"""卸载时要删掉小组件自己存的登录，别的一样都不能碰。全用临时文件夹和假的 security 命令。"""
import json
import os
import plistlib
import re
import shutil
import subprocess
import tempfile
import unittest
from unittest import mock

import parser_case  # noqa: F401  先换好临时文件夹，再加载脚本

import fetch_accounts
import forget_logins

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
HELPER = "io.github.eros69991-beep.agentwidget.muselogin"
MAIN_ITEMS = [("AgentWidget-Muse", "access_token"), ("AgentWidget-Cursor", "session_token")]


class ForgetLoginsTest(unittest.TestCase):
    def setUp(self):
        self.home = os.path.realpath(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.home)
        self.data = os.path.join(self.home, ".agent-widget")
        os.makedirs(self.data)
        self.commands, self.codes = [], {}
        patcher = mock.patch("subprocess.run", side_effect=self.run_command)
        patcher.start()
        self.addCleanup(patcher.stop)

    def run_command(self, command, **kwargs):
        self.commands.append(command)
        code = self.codes.get(command[3], 0)
        if isinstance(code, Exception):
            raise code
        return mock.Mock(returncode=code)

    def accounts(self, *accounts):
        with open(os.path.join(self.data, "accounts.json"), "w") as f:
            json.dump({"accounts": list(accounts)}, f)

    def folder(self, aid):
        path = os.path.join(self.data, "accounts", aid)
        os.makedirs(path)
        return path

    def make(self, *names):
        for name in names:
            path = os.path.join(self.home, "Library", name)
            os.makedirs(path)
            open(os.path.join(path, "data"), "w").close()

    def items(self):
        return [(c[3], c[5] if len(c) > 4 else None) for c in self.commands]

    def exists(self, name):
        return os.path.exists(os.path.join(self.home, "Library", name))

    def test_main_accounts(self):
        self.assertEqual(forget_logins.main(self.home), [])
        self.assertEqual(self.items(), MAIN_ITEMS)
        self.assertTrue(all(c[:2] == ["/usr/bin/security", "delete-generic-password"] for c in self.commands))

    def test_extra_accounts(self):
        path = self.folder("claude_1")
        self.accounts({"id": "muse_1", "provider": "muse"}, {"id": "cursor_1", "provider": "cursor"},
                      {"id": "claude_1", "provider": "claude", "config_dir": path},
                      {"id": "codex_1", "provider": "codex", "config_dir": self.folder("codex_1")},
                      {"id": "kimi_1", "provider": "kimi"})
        forget_logins.main(self.home)
        self.assertEqual(self.items(), MAIN_ITEMS + [
            ("AgentWidget-Muse-muse_1", "access_token"), ("AgentWidget-Cursor-cursor_1", "session_token"),
            (forget_logins.claude_service(path), None)])

    def test_same_claude_name_as_the_reader(self):
        """删的必须是查额度时读的那一条。"""
        path = self.folder("claude_1")
        self.codes = {}
        fetch_accounts.claude_token_for_dir(path)
        self.assertEqual(self.commands[0][:4], ["security", "find-generic-password", "-s", forget_logins.claude_service(path)])
        # 和 tests/swift/keychain_store.swift 里的一样
        with mock.patch("os.path.realpath", side_effect=lambda p: p):
            self.assertEqual(forget_logins.claude_service("/Users/someone/.agent-widget/accounts/claude_ab12cd34"),
                             "Claude Code-credentials-bf7237df")

    def test_never_touches_claude_code_main_sign_in(self):
        """清单被改坏了也不能删到别人的登录。"""
        outside = os.path.join(self.home, ".claude")
        os.makedirs(outside)
        os.makedirs(os.path.join(self.data, "accounts"))
        link = os.path.join(self.data, "accounts", "linked")
        os.symlink(outside, link)
        for aid, path in (("a", outside), ("a", None), ("a", ""), ("a", 5), ("..", self.data), (".", self.data + "/accounts"),
                          ("linked", link), ("a/b", self.data + "/accounts/a/b"), ("", self.data + "/accounts"), (None, outside),
                          ("a", self.data + "/accounts/b"), ("a", "accounts/a")):
            with self.subTest(aid=aid, path=path):
                self.commands = []
                self.accounts({"id": aid, "provider": "claude", "config_dir": path})
                forget_logins.main(self.home)
                self.assertEqual(self.items(), MAIN_ITEMS)

    def test_web_data(self):
        ours = [f"{folder}/{app}" for folder in ("WebKit", "HTTPStorages", "Caches") for app in (HELPER, HELPER[:-len(".muselogin")])]
        others = ["WebKit/com.apple.Safari", "WebKit/" + HELPER + "2", "Caches/com.anthropic.claudefordesktop",
                  "HTTPStorages/com.openai.codex", "Preferences/" + HELPER]
        self.make(*ours, *others)
        cookies = os.path.join(self.home, "Library", "HTTPStorages", HELPER + ".binarycookies")
        open(cookies, "w").close()
        self.assertEqual(forget_logins.main(self.home), [])
        self.assertEqual([n for n in ours if self.exists(n)], [])
        self.assertEqual([n for n in others if not self.exists(n)], [])
        self.assertFalse(os.path.exists(cookies))

    def test_linked_folder_only_loses_the_link(self):
        real = os.path.join(self.home, "Documents")
        os.makedirs(real)
        open(os.path.join(real, "keep"), "w").close()
        os.makedirs(os.path.join(self.home, "Library", "WebKit"))
        os.symlink(real, os.path.join(self.home, "Library", "WebKit", HELPER))
        forget_logins.main(self.home)
        self.assertTrue(os.path.exists(os.path.join(real, "keep")))

    def test_not_found_is_fine(self):
        self.codes = {name: 44 for name, _ in MAIN_ITEMS}
        self.assertEqual(forget_logins.main(self.home), [])

    def test_one_failure_does_not_stop_the_rest(self):
        self.make("WebKit/" + HELPER)
        for problem in (1, OSError("x"), subprocess.TimeoutExpired("security", 60)):
            with self.subTest(problem):
                self.commands, self.codes = [], {"AgentWidget-Muse": problem}
                self.assertEqual(forget_logins.main(self.home), ["AgentWidget-Muse"])
                self.assertEqual(self.items(), MAIN_ITEMS)
        self.assertFalse(self.exists("WebKit/" + HELPER))

    def test_broken_list(self):
        for text in ("{", "[" * 100000, "[]", "null", '{"accounts": 5}', '{"accounts": [null, 5, {}]}', '{"accounts": [{"provider": "muse"}]}'):
            with self.subTest(text):
                self.commands = []
                with open(os.path.join(self.data, "accounts.json"), "w") as f:
                    f.write(text)
                self.assertEqual(forget_logins.main(self.home), ["accounts.json"] if text[-1] in "{[" else [])
                self.assertEqual(self.items(), MAIN_ITEMS)


class SameNamesTest(unittest.TestCase):
    """名字在别处改了，这里也要改，不然就删不到了。"""

    def read(self, *path):
        with open(os.path.join(ROOT, *path), encoding="utf-8") as f:
            return f.read()

    def test_app_ids(self):
        with open(os.path.join(ROOT, "Info.plist"), "rb") as f:
            app = plistlib.load(f)["CFBundleIdentifier"]
        helper = re.search(r"CFBundleIdentifier</key><string>([^<]+)", self.read("build.sh")).group(1)
        self.assertEqual(forget_logins.APP_IDS, (app, helper))

    def test_token_names(self):
        code = self.read("Sources", "MuseLogin.swift")
        for service, account in forget_logins.TOKENS.values():
            self.assertIn(f'return "{service}"', code)
            self.assertIn(f'account: "{account}"', code)

    def test_uninstall_runs_it_before_deleting_the_list(self):
        script = self.read("uninstall.sh")
        self.assertLess(script.index("scripts/forget_logins.py"), script.index('rm -rf "$HOME/.agent-widget"'))


if __name__ == "__main__":
    unittest.main()
