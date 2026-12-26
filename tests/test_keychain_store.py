"""存登录令牌时，令牌不能出现在命令里。"""
import os
import unittest

from swift_case import ROOT, SwiftTest


class KeychainStoreTest(SwiftTest):
    def test_keychain_store(self):
        self.run_swift("KeychainStore.swift", "keychain_store.swift")


class OnlyOnePlaceTest(unittest.TestCase):
    def test_only_keychain_store_saves_tokens(self):
        folder = os.path.join(ROOT, "Sources")
        users = []
        for name in sorted(os.listdir(folder)):
            with open(os.path.join(folder, name), encoding="utf-8") as f:
                if "add-generic-password" in f.read():
                    users.append(name)
        self.assertEqual(users, ["KeychainStore.swift"])


if __name__ == "__main__":
    unittest.main()
