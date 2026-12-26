#!/usr/bin/env python3
"""卸载时删掉小组件自己存的登录：钥匙串里的令牌，和网页登录窗口的浏览器数据。uninstall.sh 会调用。

只删小组件自己建的，名字都写死在下面。Claude Code、Codex、Antigravity 主账号的登录不碰。
要在删 ~/.agent-widget 之前运行，附加账号的清单存在里面。
"""
import hashlib, json, os, shutil, subprocess, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import loc

# 和 build.sh、Info.plist 里的 CFBundleIdentifier 一样
APP_IDS = ("io.github.eros69991-beep.agentwidget", "io.github.eros69991-beep.agentwidget.muselogin")
WEB_FOLDERS = ("WebKit", "HTTPStorages", "Caches")
# 登录令牌存在钥匙串里的几家：条目名、账户名，和 Sources/KeychainStore.swift 一样
TOKENS = {"muse": ("AgentWidget-Muse", "access_token"), "cursor": ("AgentWidget-Cursor", "session_token")}
NOT_FOUND = 44   # security 找不到条目时的退出码


def keychain_items(accounts, data_dir):
    """要删的钥匙串条目：(条目名, 账户名)。账户名是 None 就不限。"""
    items = list(TOKENS.values())
    for acc in accounts:
        aid, provider = acc.get("id"), acc.get("provider")
        if not isinstance(aid, str) or not aid:
            continue
        if provider in TOKENS:
            service, account = TOKENS[provider]
            items.append((f"{service}-{aid}", account))
        elif provider == "claude" and own_folder(acc.get("config_dir"), aid, data_dir):
            items.append((claude_service(acc["config_dir"]), None))
    return items


def own_folder(config_dir, aid, data_dir):
    """只认 ~/.agent-widget/accounts/ 里这个账号自己的文件夹。"""
    if not isinstance(config_dir, str) or not config_dir.startswith("/") or aid in (".", "..") or "/" in aid:
        return False
    return os.path.realpath(config_dir) == os.path.join(os.path.realpath(data_dir), "accounts", aid)


def claude_service(config_dir):
    """Claude Code 给单独文件夹的账号起的条目名，末尾是文件夹路径算出来的 8 位，不会和主账号重名。"""
    return "Claude Code-credentials-" + hashlib.sha256(os.path.realpath(config_dir).encode()).hexdigest()[:8]


def web_paths(home):
    for app in APP_IDS:
        for folder in WEB_FOLDERS:
            yield os.path.join(home, "Library", folder, app)
        yield os.path.join(home, "Library", "HTTPStorages", app + ".binarycookies")


def read_accounts(data_dir):
    try:
        with open(os.path.join(data_dir, "accounts.json"), encoding="utf-8") as f:
            data = json.load(f)
    except FileNotFoundError:
        return []   # 没加过附加账号
    accounts = data.get("accounts") if isinstance(data, dict) else None
    return [a for a in accounts if isinstance(a, dict)] if isinstance(accounts, list) else []


def forget_token(service, account):
    command = ["/usr/bin/security", "delete-generic-password", "-s", service] + (["-a", account] if account else [])
    code = subprocess.run(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60).returncode
    if code not in (0, NOT_FOUND):
        raise OSError(f"security {code}")


def forget_web(path):
    if os.path.islink(path) or os.path.isfile(path):
        os.remove(path)
    elif os.path.isdir(path):
        shutil.rmtree(path)


def main(home):
    """有一样没删掉，也接着删后面的。返回没删掉的。"""
    data_dir = os.path.join(home, ".agent-widget")
    left = []
    try:
        accounts = read_accounts(data_dir)
    except (OSError, ValueError, RecursionError):   # 清单坏了，主账号和网页数据也要照删
        accounts = []
        left.append("accounts.json")
    steps = [(service, forget_token, (service, account)) for service, account in keychain_items(accounts, data_dir)]
    steps += [(path, forget_web, (path,)) for path in web_paths(home)]
    for name, forget, args in steps:
        try:
            forget(*args)
        except (OSError, subprocess.SubprocessError):
            left.append(name)
    return left


if __name__ == "__main__":
    remaining = main(os.path.expanduser("~"))
    if remaining:
        print(loc("这些登录信息没删掉，可以自己删：", "Couldn't remove these saved sign-ins. You can delete them yourself:"))
        print("\n".join("  " + name for name in remaining))
