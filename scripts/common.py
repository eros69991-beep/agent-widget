"""采集脚本和查询脚本共用的读写工具。数据都放在 ~/.agent-widget/。"""
import json, os, shutil, sys, tempfile, time, traceback

DATA_DIR = os.path.expanduser("~/.agent-widget")
ACC_DIR = os.path.join(DATA_DIR, "acc_data")
ICLOUD_DIR = os.path.expanduser("~/Library/Mobile Documents/iCloud~dk~simonbs~Scriptable/Documents")
# 普通 iCloud 云盘里的 AgentWidget 文件夹：手机上用 Scriptable 的“文件书签”指向它，比依赖 Scriptable 专属文件夹更可靠
CLOUDDOCS_DIR = os.path.expanduser("~/Library/Mobile Documents/com~apple~CloudDocs/AgentWidget")
SYNC_TIME_EVERY = 900
ERROR_LOG = "errors.log"
ERROR_LOG_LINES = 200
TIME_FORMAT = "%Y-%m-%d %H:%M:%S"
TIME_LENGTH = 19   # 上面这种时间有多少个字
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
    except FileNotFoundError:
        return {}   # 没用过这一家，正常
    except Exception as e:
        log_error(name, e)   # 文件坏了
        return {}


def save(name, obj):
    """原子写入，避免小组件读到写了一半的文件。"""
    fd, tmp = tempfile.mkstemp(dir=DATA_DIR)
    with os.fdopen(fd, "w") as f:
        json.dump(obj, f)
    os.replace(tmp, os.path.join(DATA_DIR, name))


def log_error(who, error):
    """把没料到的错误记进 errors.log，用户报问题时可以直接发出来。
    只记时间、哪一家、错误类型和代码第几行，不记错误内容：里面可能带着令牌或账号信息。"""
    here = os.path.dirname(os.path.abspath(__file__))
    ours = [f for f in traceback.extract_tb(error.__traceback__) if os.path.dirname(os.path.abspath(f.filename)) == here]
    where = f"{os.path.basename(ours[-1].filename)}:{ours[-1].lineno}" if ours else "?"
    log_problem(who, f"{type(error).__name__} {where}")


def log_problem(who, what):
    """往 errors.log 记一行：时间、哪一家、什么问题。what 里不能有令牌、账号和网址。
    同一个问题只留一行，时间换成最近一次：几分钟查一次，每次都加一行的话，别的问题很快就被挤掉了。"""
    path = os.path.join(DATA_DIR, ERROR_LOG)
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.read().splitlines()
    except (OSError, ValueError):
        lines = []
    problem = f" {who} {what}"
    lines = [line for line in lines if line[TIME_LENGTH:] != problem]
    lines.append(time.strftime(TIME_FORMAT) + problem)
    try:
        with open(path, "w", encoding="utf-8") as f:
            f.write("\n".join(lines[-ERROR_LOG_LINES:]) + "\n")
    except OSError:
        pass   # 连日志都写不了（比如磁盘满了），不能再连累后面的查询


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
    except FileNotFoundError:
        return {}
    except Exception as e:
        log_error("acc_data", e)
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


def _has_newer_time(old, new):
    """手机要靠更新时间判断数字旧不旧，所以数字没变，也至少每 SYNC_TIME_EVERY 秒同步一次；再勤就白白占用 iCloud。"""
    for key, d in new.items():
        before = old.get(key) if isinstance(old.get(key), dict) else {}
        if isinstance(d, dict) and (d.get("updated") or 0) - (before.get("updated") or 0) >= SYNC_TIME_EVERY:
            return True
    return False


def _write_if_changed(folder, combined):
    target = os.path.join(folder, "agent-usage.json")
    try:
        with open(target) as f:
            old = json.load(f)
            if _strip(old) == _strip(combined) and not _has_newer_time(old, combined):
                return
    except Exception:
        pass
    fd, tmp = tempfile.mkstemp(dir=DATA_DIR)
    with os.fdopen(fd, "w") as f:
        json.dump(combined, f)
    shutil.move(tmp, target)


def without_names(insights):
    """同步出去的文件可能被放到公开链接上，所以去掉项目名，账号的备注名换成"账号 2"。Mac 自己看的 insights.json 不变。"""
    if not isinstance(insights, dict) or not isinstance(insights.get("providers"), dict):
        return {}
    providers = {}
    for name, p in insights["providers"].items():
        if not isinstance(p, dict):
            continue
        p = {k: v for k, v in p.items() if k != "projects"}
        accounts = p.get("accounts")
        accounts = [a for a in accounts if isinstance(a, dict)] if isinstance(accounts, list) else []
        extras = [a.get("id") for a in accounts if a.get("id") != "default"]
        best = p.pop("best_account", None)   # 看不懂的就不放回去，里面可能有名字
        if "accounts" in p:
            p["accounts"] = [_numbered(a, extras) for a in accounts]
        if isinstance(best, dict):
            p["best_account"] = _numbered(best, extras)
        providers[name] = p
    return {**insights, "providers": providers}


def _numbered(account, extras):
    if account.get("id") == "default":
        return {**account, "label": loc("默认主号", "Main account")}
    # 主号算第 1 个，附加账号从 2 开始
    number = extras.index(account.get("id")) + 2 if account.get("id") in extras else ""
    return {**account, "label": loc(f"账号 {number}", f"Account {number}").strip()}


def sync_icloud():
    """同步一份到 iCloud 云盘，给 iPhone / Android 小组件用。数据变了马上写，没变就隔一会儿写一次更新时间。"""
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
        "insights": without_names(load("insights.json")),
    }
    targets = []
    if os.path.isdir(ICLOUD_DIR):
        targets.append(ICLOUD_DIR)
    if os.path.isdir(os.path.dirname(CLOUDDOCS_DIR)):   # iCloud 云盘开着才建文件夹
        try:
            os.makedirs(CLOUDDOCS_DIR, exist_ok=True)
            targets.append(CLOUDDOCS_DIR)
        except Exception as e:
            log_error("icloud", e)
    for folder in targets:
        try:
            _write_if_changed(folder, combined)
        except Exception as e:
            log_error("icloud", e)   # 手机上会一直是旧数字
