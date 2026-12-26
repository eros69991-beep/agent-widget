"""install.sh 的复制清单不能漏脚本，脚本之间也不能漏导入。漏了的话，装完就有几家查不了额度。"""
import builtins
import dis
import importlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import types
import unittest

import parser_case  # noqa: F401  先换好临时文件夹，再加载脚本

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
NOT_INSTALLED = {"configure.py", "forget_logins.py"}   # 只在安装和卸载时用，直接在仓库里运行


class InstallScriptsTest(unittest.TestCase):
    def setUp(self):
        with open(os.path.join(ROOT, "install.sh"), encoding="utf-8") as f:
            line = next(x for x in f if x.startswith("cp scripts/"))
        self.copied = re.findall(r"scripts/(\w+\.py)", line)

    def test_every_script_is_copied(self):
        scripts = {n for n in os.listdir(os.path.join(ROOT, "scripts")) if n.endswith(".py")}
        self.assertEqual(sorted(self.copied), sorted(scripts - NOT_INSTALLED))

    def test_copied_scripts_can_start(self):
        with tempfile.TemporaryDirectory() as home:
            for name in self.copied:
                shutil.copy(os.path.join(ROOT, "scripts", name), home)
            run = subprocess.run([sys.executable, "-c", "import fetcher, analyzer"], cwd=home,
                                 env={**os.environ, "HOME": home, "PYTHONPATH": ""},
                                 stdin=subprocess.DEVNULL, capture_output=True, text=True)
            self.assertEqual(run.returncode, 0, run.stderr)


class MissingImportTest(unittest.TestCase):
    """很多查询函数会吞掉自己的错，漏了导入不会报错，只会一直没有数据，所以直接查用到的名字在不在。"""

    def used_names(self, code):
        for step in dis.get_instructions(code):
            if step.opname in ("LOAD_GLOBAL", "LOAD_NAME"):
                yield step.argval
        for const in code.co_consts:
            if isinstance(const, types.CodeType):
                yield from self.used_names(const)

    def set_at_top(self, code):
        """if __name__ == "__main__" 里的变量，导入时不会有，单独算进来。"""
        return {step.argval for step in dis.get_instructions(code) if step.opname == "STORE_NAME"}

    def test_every_name_exists(self):
        for name in ("fetcher", "fetch_common", "fetch_local", "fetch_keys", "fetch_web", "fetch_accounts"):
            with self.subTest(name):
                module = importlib.import_module(name)
                with open(module.__file__, encoding="utf-8") as f:
                    code = compile(f.read(), module.__file__, "exec")
                known = {*vars(module), *vars(builtins), *self.set_at_top(code)}
                self.assertEqual(set(self.used_names(code)) - known, set())


if __name__ == "__main__":
    unittest.main()
