"""几家共用的小函数：打印调试信息、换算时间和数字、读 API Key 配置、发网络请求、读钥匙串。"""
import datetime, json, os, re, subprocess, sys, urllib.request

from common import load

BACKOFF = 600                  # 出错（如 429 / 401）后等 10 分钟再试
DEBUG = bool(os.environ.get("AGENT_WIDGET_DEBUG"))


def log(*a):
    if DEBUG:
        print(*a, file=sys.stderr)


def iso_to_epoch(s):
    if not s or not isinstance(s, str):
        return None
    try:
        s = s.replace("Z", "+00:00")
        if "." in s:   # 截掉过长的小数秒，兼容 Python 3.9 的 fromisoformat
            head, rest = s.split(".", 1)
            frac = re.match(r"\d+", rest).group(0)
            s = head + "." + frac[:6].ljust(6, "0") + rest[len(frac):]
        return datetime.datetime.fromisoformat(s).timestamp()
    except Exception:
        return None


def _epoch_any(v):
    if v is None:
        return None
    if isinstance(v, (int, float)):
        return float(v) / 1000.0 if v > 1e12 else float(v)
    if isinstance(v, str):
        try:
            n = float(v)
            return n / 1000.0 if n > 1e12 else n
        except Exception:
            return iso_to_epoch(v)
    return None


def _providers_auth():
    cfg = load("providers_auth.json")
    return cfg if isinstance(cfg, dict) else {}


def _p_cfg(name):
    c = _providers_auth().get(name)
    return c if isinstance(c, dict) else {}


def _http_json(url, headers=None, timeout=10, method="GET", body=None):
    req = urllib.request.Request(url, data=body, headers=headers or {}, method=method)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.load(r)


def _num_any(v):
    if v is None:
        return None
    try:
        return float(v)
    except Exception:
        return None


def _keychain_get(service, account):
    try:
        r = subprocess.run(
            ["security", "find-generic-password", "-s", service, "-a", account, "-w"],
            capture_output=True, text=True, timeout=6,
        )
        if r.returncode == 0 and r.stdout.strip():
            return r.stdout.strip()
    except Exception:
        pass
    return None
