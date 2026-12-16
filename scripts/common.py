"""采集脚本和查询脚本共用的读写工具。数据都放在 ~/.agent-widget/。"""
import json, os, shutil, sys, tempfile

DATA_DIR = os.path.expanduser("~/.agent-widget")
ACC_DIR = os.path.join(DATA_DIR, "acc_data")
ICLOUD_DIR = os.path.expanduser("~/Library/Mobile Documents/iCloud~dk~simonbs~Scriptable/Documents")
# 普通 iCloud 云盘里的 AgentWidget 文件夹：手机上用 Scriptable 的“文件书签”指向它，比依赖 Scriptable 专属文件夹更可靠
CLOUDDOCS_DIR = os.path.expanduser("~/Library/Mobile Documents/com~apple~CloudDocs/AgentWidget")
os.makedirs(DATA_DIR, exist_ok=True)
os.makedirs(ACC_DIR, exist_ok=True)


def _detect_zh():
    """界面语言：环境变量 AGENT_WIDGET_LANG 优先；Mac 上读系统首选语言；否则看 LANG。"""
    v = os.environ.get("AGENT_WIDGET_LANG", "").strip().lower()
    if v:
        return v.startswith("zh")
    if sys.platform == "darwin":
        try:
            import subprocess
            out = subprocess.run(["defaults", "read", "-g", "AppleLanguages"],
                                 capture_output=True, text=True, timeout=3).stdout
            for tok in out.replace("(", " ").replace(")", " ").replace(",", " ").split():
                tok = tok.strip().strip('"')
                if tok:
                    return tok.lower().startswith("zh")
        except Exception:
            pass
    return (os.environ.get("LANG") or os.environ.get("LC_ALL") or "").lower().startswith("zh")


IS_ZH = _detect_zh()


def loc(zh, en):
    """中文系统显示中文，其他系统显示英文。"""
    return zh if IS_ZH else en


def load(name):
    try:
        with open(os.path.join(DATA_DIR, name)) as f:
            return json.load(f)
    except Exception:
        return {}


def save(name, obj):
    """原子写入，避免小组件读到写了一半的文件。"""
    fd, tmp = tempfile.mkstemp(dir=DATA_DIR)
    with os.fdopen(fd, "w") as f:
        json.dump(obj, f)
    os.replace(tmp, os.path.join(DATA_DIR, name))


def load_accounts():
    """读取所有附加多账号注册表（~/.agent-widget/accounts.json，0600 权限，不同步云盘）。"""
    d = load("accounts.json")
    accs = d.get("accounts") if isinstance(d, dict) else None
    if not isinstance(accs, list):
        return []
    return [a for a in accs if isinstance(a, dict) and a.get("id") and a.get("provider")]


def load_acc_data(acc_id):
    safe = "".join(c for c in str(acc_id) if c.isalnum() or c in ("-", "_"))
    if not safe:
        return {}
    try:
        with open(os.path.join(ACC_DIR, f"{safe}.json")) as f:
            return json.load(f)
    except Exception:
        return {}


def save_acc_data(acc_id, obj):
    safe = "".join(c for c in str(acc_id) if c.isalnum() or c in ("-", "_"))
    if not safe:
        return
    os.makedirs(ACC_DIR, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=ACC_DIR)
    with os.fdopen(fd, "w") as f:
        json.dump(obj, f)
    os.replace(tmp, os.path.join(ACC_DIR, f"{safe}.json"))


def _strip(o):
    if isinstance(o, dict):
        return {k: _strip(v) for k, v in o.items() if k not in ("updated", "reset_in_seconds", "source")}
    return o


def _write_if_changed(folder, combined):
    target = os.path.join(folder, "agent-usage.json")
    try:
        with open(target) as f:
            if _strip(json.load(f)) == _strip(combined):
                return
    except Exception:
        pass
    fd, tmp = tempfile.mkstemp(dir=DATA_DIR)
    with os.fdopen(fd, "w") as f:
        json.dump(combined, f)
    shutil.move(tmp, target)


def sync_icloud():
    """同步一份到 iCloud 云盘，给 iPhone / Android 小组件用。只在数据变化时写。"""
    combined = {
        "claude": load("claude.json"),
        "gemini": load("gemini.json"),
        "codex": load("codex.json"),
        "muse": load("muse.json"),
        "kimi": load("kimi.json"),
        "minimax": load("minimax.json"),
        "glm": load("glm.json"),
        "deepseek": load("deepseek.json"),
        "copilot": load("copilot.json"),
        "openrouter": load("openrouter.json"),
        "workbuddy": load("workbuddy.json"),
        "grokbot": load("grokbot.json"),
        "geminiapp": load("geminiapp.json"),
        "cursor": load("cursor.json"),
        "windsurf": load("windsurf.json"),
        "trae": load("trae.json"),
        "siliconflow": load("siliconflow.json"),
        "insights": load("insights.json"),
    }
    targets = []
    if os.path.isdir(ICLOUD_DIR):
        targets.append(ICLOUD_DIR)
    if os.path.isdir(os.path.dirname(CLOUDDOCS_DIR)):   # iCloud 云盘开着才建文件夹
        try:
            os.makedirs(CLOUDDOCS_DIR, exist_ok=True)
            targets.append(CLOUDDOCS_DIR)
        except Exception:
            pass
    for folder in targets:
        try:
            _write_if_changed(folder, combined)
        except Exception:
            pass
