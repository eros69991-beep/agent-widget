#!/usr/bin/env python3
"""安装时把 Claude Code / Antigravity 命令行版的状态栏接到采集器，卸载时改回原来的。

只改设置里的 statusLine 这一项，其他设置一律不动。
  安装：configure.py <设置文件> <采集器命令> <存原命令的文件>
  卸载：configure.py --restore <设置文件> <存原命令的文件>
"""
import json, os, shutil, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
try:
    from common import loc
except Exception:
    def loc(zh, en):
        return zh

BACKUP = ".bak-agent-widget"


def command_of(settings):
    line = settings.get("statusLine") if isinstance(settings, dict) else None
    cmd = line.get("command") if isinstance(line, dict) else None
    return cmd if isinstance(cmd, str) else ""


def is_ours(settings):
    # 认到脚本这一层：用户自己的命令路径里也可能带 agent-widget
    return ".agent-widget/collector.py" in command_of(settings)


def connected(settings, cmd, always_enabled):
    """返回接上采集器之后的设置。"""
    line = settings.get("statusLine")
    line = dict(line) if isinstance(line, dict) else {}
    line.update({"type": "command", "command": cmd})
    if always_enabled:
        line["enabled"] = True
    return {**settings, "statusLine": line}


def restored(settings, backup, prev_cmd):
    """返回改回原来状态栏之后的设置。用户后来自己换过状态栏，就原样返回。"""
    if not is_ours(settings):
        return settings
    out = dict(settings)
    if isinstance(backup, dict) and not is_ours(backup):
        if "statusLine" in backup:
            out["statusLine"] = backup["statusLine"]
        else:
            out.pop("statusLine")
    elif prev_cmd:
        # 旧版装过两次，备份已经是我们改过的，只剩下原来的命令
        out["statusLine"] = {**settings["statusLine"], "command": prev_cmd}
    else:
        out.pop("statusLine")
    return out


def read_settings(path):
    with open(path, encoding="utf-8") as f:
        txt = f.read().strip()
    data = json.loads(txt) if txt else {}
    if not isinstance(data, dict):
        raise ValueError(f"{path}: not a JSON object")
    return data


def write_settings(path, data):
    # 设置文件可能是软链接，要写到它指向的真文件，不能把链接换掉
    real = os.path.realpath(path)
    tmp = real + ".tmp-agent-widget"
    with open(tmp, "w", encoding="utf-8") as f:
        if os.path.exists(real):
            shutil.copymode(real, tmp)   # 里面可能有密钥，写之前先设好权限
        json.dump(data, f, indent=2, ensure_ascii=False)
    os.replace(tmp, real)


def install(path, cmd, prev):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    data = read_settings(path) if os.path.exists(path) else {}
    # 已经接过就不再备份，不然会用我们改过的盖掉用户原来的
    if not is_ours(data):
        for old in (path + BACKUP, prev):
            if os.path.exists(old):
                os.remove(old)
        if os.path.exists(path):
            shutil.copy(path, path + BACKUP)
        oldcmd = command_of(data)
        if oldcmd:
            with open(prev, "w", encoding="utf-8") as f:
                f.write(oldcmd)
            print(loc(f"  已保留你原来的状态栏命令：{oldcmd}", f"  Kept your existing status line command: {oldcmd}"))
    write_settings(path, connected(data, cmd, "antigravity" in path))
    print(loc(f"  已配置 {path}", f"  Configured {path}"))


def restore(path, prev):
    if not os.path.exists(path):
        return
    data = read_settings(path)
    try:
        backup = read_settings(path + BACKUP)
    except (OSError, ValueError):
        backup = None
    try:
        with open(prev, encoding="utf-8") as f:
            prev_cmd = f.read().strip()
    except OSError:
        prev_cmd = ""
    new = restored(data, backup, prev_cmd)
    if new != data:
        write_settings(path, new)
        print(loc(f"已把状态栏改回原来的：{path}", f"Restored your status line: {path}"))
    if os.path.exists(path + BACKUP):
        os.remove(path + BACKUP)


def main(args):
    if args[0] != "--restore":
        install(*args)
        return
    try:
        restore(*args[1:])
    except (OSError, ValueError) as e:
        sys.exit(f"{type(e).__name__}: {e}")   # 怎么手动改，由 uninstall.sh 告诉用户


if __name__ == "__main__":
    main([a if a == "--restore" else os.path.expanduser(a) for a in sys.argv[1:]])
