"""同步到 iCloud 的文件里不能有项目名和账号备注名；Mac 自己看的 insights.json 照旧。"""
import json
import os
import shutil
import tempfile
import unittest
from unittest import mock

import parser_case  # noqa: F401  先换好临时文件夹，再加载脚本

import common

PROJECT = "secret-client-project"
LABEL = "someone@example.com"


def account(aid, label, pct=50):
    return {"id": aid, "label": label, "primary_pct": pct, "secondary_pct": None}


def insights():
    main, second, third = account("default", "默认主号"), account("claude_aa", LABEL, 90), account("claude_bb", "公司的号")
    return {"updated": 1, "tips": [], "providers": {
        "claude": {"projects": [{"label": PROJECT, "pct": 80}], "models": [{"label": "opus", "pct": 100}],
                   "accounts": [main, second, third], "best_account": second, "account_count": 3},
        "kimi": {"projects": [], "breakdown": []}}}


class SyncNamesTest(unittest.TestCase):
    def setUp(self):
        self.cloud = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.cloud)
        self.folder = os.path.join(self.cloud, "AgentWidget")
        for p in (mock.patch("common.CLOUDDOCS_DIR", self.folder), mock.patch("common.ICLOUD_DIR", self.cloud + "/none"),
                  mock.patch("common.loc", lambda zh, en: zh)):
            p.start()
            self.addCleanup(p.stop)
        common.save("insights.json", insights())
        self.addCleanup(os.remove, os.path.join(common.DATA_DIR, "insights.json"))

    def synced(self):
        common.sync_icloud()
        with open(os.path.join(self.folder, "agent-usage.json"), encoding="utf-8") as f:
            return json.load(f)

    def test_no_names_in_synced_file(self):
        text = json.dumps(self.synced(), ensure_ascii=False)
        for name in (PROJECT, LABEL, "公司的号"):
            self.assertNotIn(name, text)

    def test_accounts_are_numbered(self):
        claude = self.synced()["insights"]["providers"]["claude"]
        self.assertEqual([a["label"] for a in claude["accounts"]], ["默认主号", "账号 2", "账号 3"])
        self.assertEqual(claude["best_account"]["label"], "账号 2")

    def test_numbers_are_kept(self):
        got, want = self.synced()["insights"]["providers"]["claude"], insights()["providers"]["claude"]
        self.assertEqual([a["primary_pct"] for a in got["accounts"]], [50, 90, 50])
        for key in ("models", "account_count"):
            self.assertEqual(got[key], want[key])

    def test_mac_keeps_names(self):
        self.synced()
        self.assertEqual(common.load("insights.json"), insights())

    def test_old_synced_file_is_replaced(self):
        """以前同步过的文件里已经有名字，升级后第一次同步就要换掉。"""
        os.makedirs(self.folder)
        with open(os.path.join(self.folder, "agent-usage.json"), "w", encoding="utf-8") as f:
            json.dump({"insights": insights()}, f)
        self.assertNotIn(PROJECT, json.dumps(self.synced()))

    def test_no_main_account(self):
        data = insights()
        data["providers"]["claude"]["accounts"].pop(0)
        common.save("insights.json", data)
        self.assertEqual([a["label"] for a in self.synced()["insights"]["providers"]["claude"]["accounts"]], ["账号 2", "账号 3"])

    def test_names_do_not_leak_from_broken_data(self):
        for key, bad in (("accounts", 5), ("accounts", True), ("accounts", LABEL), ("accounts", {"label": LABEL}), ("accounts", [LABEL]),
                         ("best_account", LABEL), ("best_account", [LABEL]), ("best_account", [account("claude_aa", LABEL)]),
                         ("best_account", account("gone", LABEL)), ("best_account", account("default", LABEL)),
                         ("accounts", [account("default", LABEL)]), ("projects", PROJECT)):
            with self.subTest(key=key, bad=bad):
                data = insights()
                data["providers"]["claude"][key] = bad
                common.save("insights.json", data)
                text = json.dumps(self.synced(), ensure_ascii=False)
                self.assertNotIn(LABEL, text)
                self.assertNotIn(PROJECT, text)

    def test_unreadable_insights(self):
        for bad in ({}, {"providers": None}, {"providers": {"claude": None}}, {"providers": {"claude": {"accounts": [None]}}}):
            with self.subTest(bad):
                common.save("insights.json", bad)
                self.synced()


if __name__ == "__main__":
    unittest.main()
