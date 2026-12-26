"""安装和卸载时怎么改状态栏：反复安装也不能弄丢用户原来的，卸载只还原状态栏，不动别的设置。"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
CONFIGURE = os.path.join(ROOT, "scripts", "configure.py")

MINE = {"type": "command", "command": "my-line.sh", "padding": 2}


class StatusLineTest(unittest.TestCase):
    where, kind = ".claude/settings.json", "claude"

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = os.path.realpath(tmp.name)
        self.path = os.path.join(self.home, self.where)
        self.prev = os.path.join(self.home, ".agent-widget", f"prev_{self.kind}.txt")
        self.ours = f"python3 {self.home}/.agent-widget/collector.py {self.kind}"
        os.makedirs(os.path.dirname(self.path))
        os.makedirs(os.path.dirname(self.prev))

    def write(self, data):
        with open(self.path, "w") as f:
            f.write(data if isinstance(data, str) else json.dumps(data))

    def read(self):
        with open(self.path) as f:
            return json.load(f)

    def run_configure(self, *args):
        env = {**os.environ, "HOME": self.home, "AGENT_WIDGET_LANG": "zh"}
        return subprocess.run([sys.executable, CONFIGURE, *args], capture_output=True, text=True, env=env)

    def install(self, times=1):
        for _ in range(times):
            r = self.run_configure(self.path, self.ours, self.prev)
            self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.read()["statusLine"]["command"], self.ours)

    def restore(self):
        r = self.run_configure("--restore", self.path, self.prev)
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_original_comes_back(self):
        for times in (1, 2, 3):
            with self.subTest(times=times):
                self.write({"model": "opus", "statusLine": MINE})
                self.install(times)
                with open(self.prev) as f:
                    self.assertEqual(f.read(), "my-line.sh")
                self.assertEqual(self.read()["statusLine"]["padding"], 2)
                self.restore()
                self.assertEqual(self.read(), {"model": "opus", "statusLine": MINE})
                self.assertEqual(os.listdir(os.path.dirname(self.path)), ["settings.json"])

    def test_no_status_line_before(self):
        for before, after in ((None, {}), ("", {}), ({"model": "opus"}, {"model": "opus"})):
            for times in (1, 2):
                with self.subTest(before=before, times=times):
                    if os.path.exists(self.path):
                        os.remove(self.path)
                    if before is not None:
                        self.write(before)
                    self.install(times)
                    self.assertFalse(os.path.exists(self.prev))
                    self.restore()
                    self.assertEqual(self.read(), after)

    def test_later_changes_are_kept(self):
        self.write({"model": "opus", "statusLine": MINE})
        self.install()
        self.write({**self.read(), "model": "sonnet", "permissions": {"allow": ["Bash(ls)"]}})
        self.restore()
        self.assertEqual(self.read(), {"model": "sonnet", "permissions": {"allow": ["Bash(ls)"]}, "statusLine": MINE})

    def test_new_status_line_is_left_alone(self):
        self.write({"statusLine": MINE})
        self.install()
        new = {"statusLine": {"type": "command", "command": "new-line.sh"}}
        self.write(new)
        with open(self.path) as f:
            before = f.read()
        self.restore()
        with open(self.path) as f:
            self.assertEqual(f.read(), before)   # 没东西要改，连排版也不动

    def test_reinstall_after_user_changed_it(self):
        self.write({"statusLine": MINE})
        self.install()
        new = {"statusLine": {"type": "command", "command": "new-line.sh"}}
        self.write(new)
        self.install(2)
        self.restore()
        self.assertEqual(self.read(), new)
        # 删掉之后再安装，旧的命令不能又跑出来
        self.write({"statusLine": MINE})
        self.install()
        self.write({})
        self.install()
        self.assertFalse(os.path.exists(self.prev))
        self.restore()
        self.assertEqual(self.read(), {})
        # 整个设置文件删掉再安装也一样
        self.write({"statusLine": MINE})
        self.install()
        os.remove(self.path)
        self.install()
        self.restore()
        self.assertEqual(self.read(), {})

    def test_broken_backup_from_old_version(self):
        # 旧版装过两次：备份里已经是我们的命令
        broken = {"model": "opus", "statusLine": {**MINE, "command": self.ours}}
        for prev, expected in (("my-line.sh", {"model": "opus", "statusLine": MINE}), (None, {"model": "opus"})):
            for backup in (broken, "坏的", "[]", None):
                with self.subTest(prev=prev, backup=backup):
                    self.write(broken)
                    if backup is not None:
                        with open(self.path + ".bak-agent-widget", "w") as f:
                            f.write(backup if isinstance(backup, str) else json.dumps(backup))
                    if prev:
                        with open(self.prev, "w") as f:
                            f.write(prev)
                    elif os.path.exists(self.prev):
                        os.remove(self.prev)
                    self.install()
                    self.restore()
                    got = self.read()
                    # Antigravity 原来开没开已经查不到了，留着现在的
                    got.get("statusLine", {}).pop("enabled", None)
                    self.assertEqual(got, expected)

    def test_path_with_our_name_is_not_ours(self):
        mine = {"statusLine": {"type": "command", "command": "~/code/agent-widget/mine.sh"}}
        self.write(mine)
        self.install(2)
        self.restore()
        self.assertEqual(self.read(), mine)

    def test_link_and_permissions_are_kept(self):
        real = os.path.join(self.home, "dotfiles.json")
        with open(real, "w") as f:
            json.dump({"statusLine": MINE}, f)
        os.chmod(real, 0o600)
        os.symlink(real, self.path)
        self.install(2)
        self.restore()
        self.assertTrue(os.path.islink(self.path))
        self.assertEqual(os.stat(real).st_mode & 0o777, 0o600)
        self.assertEqual(self.read(), {"statusLine": MINE})

    def test_odd_status_line(self):
        for odd in (None, "x", [], {"command": 3}):
            with self.subTest(odd=odd):
                self.write({"statusLine": odd})
                self.install(2)
                self.restore()
                self.assertEqual(self.read(), {"statusLine": odd})

    def test_unreadable_settings_are_not_touched(self):
        self.write("{ // 有注释")
        for args in ((self.path, self.ours, self.prev), ("--restore", self.path, self.prev)):
            self.assertNotEqual(self.run_configure(*args).returncode, 0)
            with open(self.path) as f:
                self.assertEqual(f.read(), "{ // 有注释")

    def test_nothing_installed(self):
        self.restore()
        self.assertFalse(os.path.exists(self.path))


class AntigravityTest(StatusLineTest):
    where, kind = ".gemini/antigravity-cli/settings.json", "gemini"

    def test_enabled_is_restored(self):
        self.write({"statusLine": {**MINE, "enabled": False}})
        self.install(2)
        self.assertTrue(self.read()["statusLine"]["enabled"])
        self.restore()
        self.assertEqual(self.read(), {"statusLine": {**MINE, "enabled": False}})


class UninstallScriptTest(StatusLineTest):
    """真的跑一遍 uninstall.sh，用临时的用户文件夹，关程序和停开机启动的命令换成假的。"""

    def restore(self):
        r = self.uninstall()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertNotIn("没能改回", r.stdout)

    def uninstall(self):
        os.makedirs(os.path.dirname(self.prev), exist_ok=True)
        # 从别的文件夹运行也要能找到脚本
        r = subprocess.run(["bash", os.path.join(self.copy, "uninstall.sh")],
                           capture_output=True, text=True, cwd="/", env=self.env)
        self.assertFalse(os.path.exists(os.path.dirname(self.prev)))
        os.makedirs(os.path.dirname(self.prev))
        return r

    def setUp(self):
        super().setUp()
        self.copy = os.path.join(self.home, "download folder")
        os.makedirs(os.path.join(self.copy, "scripts"))
        for name in ("uninstall.sh", "scripts/configure.py", "scripts/common.py"):
            shutil.copy(os.path.join(ROOT, name), os.path.join(self.copy, name))
        fake = os.path.join(self.home, "fake-bin")
        os.makedirs(fake)
        self.called = os.path.join(self.home, "called.txt")
        for name in ("launchctl", "pkill", "defaults"):
            with open(os.path.join(fake, name), "w") as f:
                f.write(f'#!/bin/bash\n[ {name} = defaults ] && printf "(\\n  \\"zh-Hans\\"\\n)\\n"\necho {name} >> "{self.called}"\n')
            os.chmod(os.path.join(fake, name), 0o755)
        with open(os.path.join(fake, "python3"), "w") as f:
            f.write(f'#!/bin/bash\nexec "{sys.executable}" "$@"\n')
        os.chmod(os.path.join(fake, "python3"), 0o755)
        self.env = {"HOME": self.home, "PATH": fake + ":/usr/bin:/bin", "AGENT_WIDGET_LANG": "zh"}

    def test_no_enabled_for_claude(self):
        self.write({"statusLine": MINE})
        self.install()
        self.assertNotIn("enabled", self.read()["statusLine"])

    def test_removes_everything_else(self):
        for name in ("Applications/AgentWidget.app/x", ".claude/skills/agent-widget-quota/x",
                     "Library/LaunchAgents/io.github.eros69991-beep.agentwidget.plist", ".claude/skills/other/x"):
            full = os.path.join(self.home, name)
            os.makedirs(os.path.dirname(full), exist_ok=True)
            open(full, "w").close()
        self.uninstall()
        self.assertEqual(os.listdir(os.path.join(self.home, "Applications")), [])
        self.assertEqual(os.listdir(os.path.join(self.home, ".claude", "skills")), ["other"])
        self.assertEqual(os.listdir(os.path.join(self.home, "Library/LaunchAgents")), [])
        with open(self.called) as f:
            self.assertIn("pkill", f.read())   # 用的是假命令，没碰正在运行的小组件

    def test_restores_antigravity_too(self):
        path = os.path.join(self.home, ".gemini/antigravity-cli/settings.json")
        prev = os.path.join(self.home, ".agent-widget/prev_gemini.txt")
        os.makedirs(os.path.dirname(path))
        for name in (self.path, path):
            with open(name, "w") as f:
                json.dump({"statusLine": MINE}, f)
        self.install()
        self.assertEqual(self.run_configure(path, self.ours.replace("claude", "gemini"), prev).returncode, 0)
        self.uninstall()
        for name in (self.path, path):
            with open(name) as f:
                self.assertEqual(json.load(f), {"statusLine": MINE})

    def test_unreadable_settings_say_what_to_do(self):
        self.write("{ // 有注释")
        r = self.uninstall()
        self.assertIn("删掉 statusLine 那一段", r.stdout)
        self.assertIn("已卸载", r.stdout)
        with open(self.path) as f:
            self.assertEqual(f.read(), "{ // 有注释")


if __name__ == "__main__":
    unittest.main()
