"""几家共用的小函数：打印调试信息、换算时间和数字、读 API Key 配置、发网络请求、读钥匙串。"""
import datetime, json, os, re, subprocess, sys, urllib.error, urllib.parse, urllib.request

from common import load

BACKOFF = 600                  # 出错（如 429 / 401）后等 10 分钟再试
DEBUG = bool(os.environ.get("AGENT_WIDGET_DEBUG"))
UNREADABLE = "unreadable reply"            # 查到了，但返回的内容看不懂，多半是对方改了格式
NO_WEB_DATA = "no quota on the web page"   # 网页登录的几家：打开了网页，没读到额度


# 这一家这次碰到的问题。fetcher.py 查每一家之前清空，查完发现数字没更新，才写进 errors.log：
# 有几家会依次试几个网址，前面失败、后面成功，不算出错
failures = []


def log(*a):
    if DEBUG:
        print(*a, file=sys.stderr)


def failed(what, reason):
    """记下为什么没查到。reason 是错误，或者一句固定的话；只留类型和状态码，错误内容里可能有网址和账号。"""
    if isinstance(reason, urllib.error.HTTPError):
        short = shown = f"http {reason.code}"
    elif isinstance(reason, Exception):
        inner = getattr(reason, "reason", None)
        short = type(inner if isinstance(inner, Exception) else reason).__name__
        shown = reason
    else:
        short = shown = reason
    failures.append(short)
    log(what, shown)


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


def _same_site(old, new):
    """跳转以后还算不算同一家：协议和端口不变，域名相同、只差 www，或者是它下面的子域名。"""
    a, b = urllib.parse.urlsplit(old), urllib.parse.urlsplit(new)
    try:
        if (a.scheme, a.port) != (b.scheme, b.port):
            return False
    except ValueError:   # 端口写得不对
        return False
    was, now = (a.hostname or ""), (b.hostname or "")
    return bool(was) and (now == was or now.endswith("." + was) or was == "www." + now)


class _StayOnSite(urllib.request.HTTPRedirectHandler):
    """urllib 跟着跳转走时，会把令牌和 Cookie 一起发给新网址。跳到别家就停下，当成没查到。"""
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not _same_site(req.full_url, newurl):
            raise urllib.error.HTTPError(req.full_url, code, "redirected to another site", headers, fp)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


# 装进 urlopen 本身，几个 fetch_*.py 里的请求都会用上，以后新加的也不会漏
urllib.request.install_opener(urllib.request.build_opener(_StayOnSite))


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
