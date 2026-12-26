"""读这台电脑上的登录信息去查额度：Claude、Antigravity、Codex。

  Claude：读取 Claude Code 存在钥匙串里的登录令牌，查询 api.anthropic.com/api/oauth/usage
          （含官方 7 天各端细分，涵盖 Claude Duet / Chats），并顺带查询 v1/code/aibo/usage。
          令牌只在内存里用一次，不写盘、不打印。
  Gemini：找到本机正在运行的 Antigravity 语言服务进程，向 127.0.0.1 上的本地端口查询额度。
          不对外发请求。
  Codex ：读取 Codex 的登录信息（~/.codex/auth.json，或钥匙串里的 "Codex Auth"），
          查询 chatgpt.com/backend-api/wham/usage。只读不写，不刷新令牌（刷新会让 Codex 自己的令牌失效）。
"""
import json, os, re, subprocess, sys, time, urllib.error, urllib.request

import claude_schedule
from common import load, save
from fetch_common import BACKOFF, DEBUG, UNREADABLE, failed, iso_to_epoch, log


# ---------------- Claude ----------------

def claude_token():
    try:
        out = subprocess.run(["security", "find-generic-password", "-s", "Claude Code-credentials", "-w"],
                             capture_output=True, text=True, timeout=10)
        if out.returncode == 0:
            return (json.loads(out.stdout).get("claudeAiOauth") or {}).get("accessToken") or None
    except Exception:
        pass
    try:   # Linux / 旧版本会存成文件
        with open(os.path.expanduser("~/.claude/.credentials.json")) as f:
            return (json.load(f).get("claudeAiOauth") or {}).get("accessToken") or None
    except Exception:
        return None


def _fetch_duet_usage(token):
    """顺带查询 Claude Duet（Aibo）独立用量接口；失败时静默返回 None，不影响主额度。"""
    req = urllib.request.Request("https://api.anthropic.com/v1/code/aibo/usage", headers={
        "Authorization": f"Bearer {token}",
        "anthropic-beta": "oauth-2025-04-20",
        "anthropic-version": "2023-06-01",
        "User-Agent": "agent-widget",
    })
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            d = json.load(r)
        if not isinstance(d, dict):
            return None
        return {
            "state": d.get("state") or "off",
            "as_of": d.get("as_of"),
            "headline": d.get("headline"),
            "week": d.get("week"),
            "resets": d.get("resets"),
            "scheduled": d.get("scheduled"),
            "you_asked": d.get("you_asked"),
            "credits": d.get("credits"),
        }
    except Exception as e:
        log("duet:", e)
        return None


def _claude_window(w):
    if not isinstance(w, dict) or w.get("utilization") is None:
        return None
    return {"used_percentage": float(w["utilization"]), "resets_at": iso_to_epoch(w.get("resets_at"))}


def parse_claude(data):
    """解析 api.anthropic.com/api/oauth/usage 返回。有的账号 five_hour 是 null，那一项就是 None；两个窗口都没有才算没数据。"""
    five, seven = _claude_window(data.get("five_hour")), _claude_window(data.get("seven_day"))
    if five is None and seven is None:
        return None
    breakdown = data.get("seven_day_breakdown")
    extra = data.get("extra_usage")
    extra_clean = None
    if isinstance(extra, dict) and extra.get("is_enabled"):
        extra_clean = {
            "is_enabled": True,
            "utilization": extra.get("utilization"),
            "used_credits": extra.get("used_credits"),
            "monthly_limit": extra.get("monthly_limit"),
            "currency": extra.get("currency"),
        }
    return {
        "five_hour": five,
        "seven_day": seven,
        "seven_day_breakdown": breakdown if isinstance(breakdown, dict) else None,
        "extra_usage": extra_clean,
    }


def fetch_claude(state):
    token = claude_token()
    if not token:
        log("claude: no token")
        return
    req = urllib.request.Request("https://api.anthropic.com/api/oauth/usage", headers={
        "Authorization": f"Bearer {token}",
        "anthropic-beta": "oauth-2025-04-20",
        "User-Agent": "agent-widget",
    })
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            data = json.load(r)
    except urllib.error.HTTPError as e:
        del token
        failed("claude:", e)   # 401 = 令牌过期，打开一次 Claude Code 就会续上
        if e.code == 429:
            claude_schedule.record_limited(state, "claude", time.time())
        else:
            state["claude_next"] = time.time() + BACKOFF
        return
    except Exception as e:
        del token
        failed("claude:", e)
        if isinstance(e, urllib.error.URLError):
            claude_schedule.forget_ask(state)
        return

    claude_schedule.record_answered(state, "claude")
    duet_data = _fetch_duet_usage(token)
    del token

    parsed = parse_claude(data)
    if parsed is None:
        failed("claude:", UNREADABLE)
        return
    five, seven, breakdown = parsed["five_hour"], parsed["seven_day"], parsed["seven_day_breakdown"]
    old = load("claude.json")
    save("claude.json", {
        "updated": time.time(), "source": "api", "model": old.get("model"),
        "five_hour": five or old.get("five_hour"),
        "seven_day": seven or old.get("seven_day"),
        "seven_day_breakdown": breakdown if breakdown is not None else old.get("seven_day_breakdown"),
        "extra_usage": parsed["extra_usage"],
        "duet": duet_data if duet_data is not None else old.get("duet"),
    })
    log("claude: ok", five, seven, "duet:", (duet_data or {}).get("state"))


# ---------------- Antigravity ----------------

SVC = "/exa.language_server_pb.LanguageServerService/"
META = {"metadata": {"ideName": "antigravity", "extensionName": "antigravity", "locale": "en", "ideVersion": "unknown"}}


class LocalHTTPError(Exception):
    def __init__(self, code):
        super().__init__(f"HTTP {code}")
        self.code = code


def post_local(port, tls, token, method):
    """用系统 curl 发请求：macOS 自带的 Python 用的是老版 LibreSSL，和 Antigravity 本地服务握手会失败；
    本地服务的明文端口又只接受 HTTP/2，所以统一交给 curl。令牌通过标准输入传给 curl，不出现在进程列表里。"""
    url = f"{'https' if tls else 'http'}://127.0.0.1:{port}{SVC}{method}"
    args = ["curl", "-sS", "--max-time", "5", "-X", "POST", "-H", "@-",
            "--data-binary", json.dumps(META), "-w", "\n%{http_code}", url]
    args[1:1] = ["-k"] if tls else ["--http2-prior-knowledge"]
    headers = ("Content-Type: application/json\n"
               "Connect-Protocol-Version: 1\n"
               f"X-Codeium-Csrf-Token: {token}\n")
    r = subprocess.run(args, input=headers, capture_output=True, text=True, timeout=10)
    if r.returncode != 0:
        raise RuntimeError(f"curl exit {r.returncode}: {r.stderr.strip()[:120]}")
    body, _, code = r.stdout.rpartition("\n")
    if code != "200":
        raise LocalHTTPError(code)
    return json.loads(body)


def pid_alive(pid):
    try:
        os.kill(int(pid), 0)
        return True
    except PermissionError:
        return True
    except Exception:
        return False


def hub_candidates():
    """新版 Antigravity 会把本地服务的端口和令牌写在 ~/.gemini/antigravity/daemon/hub_<端口>.json。"""
    import glob
    out = []
    for f in sorted(glob.glob(os.path.expanduser("~/.gemini/antigravity/daemon/hub_*.json")),
                    key=os.path.getmtime, reverse=True):
        m = re.search(r"hub_(\d+)\.json$", f)
        try:
            with open(f) as fh:
                d = json.load(fh)
        except Exception:
            continue
        if not isinstance(d, dict):
            continue
        token = d.get("csrfToken")
        pid = d.get("pid")
        if not m or not token or (pid and not pid_alive(pid)):
            continue
        out.append({"pid": pid or 0, "token": token, "ext_port": int(m.group(1)), "hub": True, "ide": True})
    log("gemini: hub files", [(c["pid"], c["ext_port"]) for c in out])
    return out


def find_candidates():
    """找 Antigravity 的语言服务进程，取出 PID、端口和 CSRF 令牌。"""
    try:
        out = subprocess.run(["pgrep", "-fl", "(agy|language_server)"], capture_output=True, text=True,
                             timeout=5, env={**os.environ, "LC_ALL": "C"}).stdout
    except Exception:
        return []
    cands = []
    for line in out.splitlines():
        parts = line.strip().split(None, 1)
        if len(parts) < 2 or not parts[0].isdigit():
            continue
        pid, cmd = int(parts[0]), parts[1]
        low = cmd.lower()
        if not any(f in cmd for f in ("--extension_server_port", "--hub-port", "--csrf_token")):
            continue
        if "antigravity" not in low and not ("agy" in low and "--hub" in low):
            continue
        token = None
        m = re.search(r"--csrf_token[=\s]+([A-Za-z0-9-]+)", cmd)
        if m:
            token = m.group(1)
        hub = re.search(r"--hub-port[=\s]+(\d+)", cmd)
        if not token and hub:   # 新版 agy hub 把令牌放在 daemon 文件里
            try:
                with open(os.path.expanduser(f"~/.gemini/antigravity/daemon/hub_{hub.group(1)}.json")) as f:
                    d = json.load(f)
                if d.get("pid") == pid:
                    token = d.get("csrfToken")
            except Exception:
                pass
        if not token:
            continue
        pm = re.search(r"--(?:extension_server_port|hub-port)[=\s]+(\d+)", cmd)
        is_hub = bool(re.search(r"(?:^|\s)--hub(?:\s|=|$)", cmd))
        cands.append({"pid": pid, "token": token, "ext_port": int(pm.group(1)) if pm else 0, "hub": is_hub,
                      "ide": "antigravity.app" in low or "--app_data_dir" in low})
    cands.sort(key=lambda c: not c["ide"])   # 优先编辑器自己的服务
    log("gemini: process candidates", [(c["pid"], c["ext_port"]) for c in cands])
    return cands


def listening_ports(pid):
    try:
        out = subprocess.run(["lsof", "-nP", "-a", "-iTCP", "-sTCP:LISTEN", "-p", str(pid)],
                             capture_output=True, text=True, timeout=5).stdout
        return sorted({int(m) for m in re.findall(r":(\d+) \(LISTEN\)", out)})
    except Exception:
        return []


def parse_summary(data):
    quota = {}
    for g in ((data or {}).get("response") or {}).get("groups") or []:
        for b in g.get("buckets") or []:
            bid = b.get("bucketId") or b.get("bucket_id")
            if not bid:
                continue
            reset = b.get("resetTime") or b.get("reset_time") or ""
            frac = b.get("remainingFraction", b.get("remaining_fraction"))
            if frac is None:   # proto3 省略了 0：有重置时间 = 用完了，没有 = 满的
                ts = iso_to_epoch(reset)
                frac = 0.0 if ts and ts > 0 else 1.0
            entry = {"remaining_fraction": float(frac)}
            if reset:
                entry["reset_time"] = reset
                if iso_to_epoch(reset):
                    entry["reset_epoch"] = iso_to_epoch(reset)
            quota[bid] = entry
    return quota


def try_conn(conn):
    data = post_local(conn["port"], conn["tls"], conn["token"], "RetrieveUserQuotaSummary")
    return parse_summary(data)


def fetch_gemini(state):
    conn = state.get("ag_conn")
    quota = None
    problem = None   # 没开 Antigravity 不算出错；找到了服务却都读不出额度才算
    if conn:
        try:
            quota = try_conn(conn)
        except Exception as e:
            log("gemini: cached conn failed", e)   # 多半是重启过，下面会重新找
            conn = None
    if not quota:
        conn = None
        for c in hub_candidates() + find_candidates():
            ports = listening_ports(c["pid"]) if c["pid"] else []
            if c["ext_port"]:
                ports = [c["ext_port"]] + [p for p in ports if p != c["ext_port"]]
            for port in ports:
                for tls in ([False, True] if c["hub"] else [True, False]):
                    cand = {"pid": c["pid"], "port": port, "tls": tls, "token": c["token"]}
                    try:
                        q = try_conn(cand)
                    except Exception as e:
                        log(f"gemini: pid {c['pid']} port {port} {'https' if tls else 'http'} -> {e}")
                        problem = e
                        continue
                    log(f"gemini: pid {c['pid']} port {port} {'https' if tls else 'http'} -> ok, buckets {list(q)}")
                    if q:
                        conn, quota = cand, q
                        break
                    problem = UNREADABLE
                if quota:
                    break
            if quota:
                break
    state["ag_conn"] = conn
    if not quota:
        log("gemini: no local server / no quota")
        if problem:
            failed("gemini:", problem)
        return
    save("gemini.json", {"updated": time.time(), "source": "local", "model": load("gemini.json").get("model"),
                         "quota": quota})
    log("gemini: ok", quota)


# ---------------- Codex（ChatGPT） ----------------

def codex_home():
    return os.path.expanduser(os.environ.get("CODEX_HOME") or "~/.codex")


def _codex_from_blob(d):
    """auth.json 和钥匙串里存的是同一种结构：tokens.access_token / tokens.account_id。"""
    if not isinstance(d, dict):
        return None
    t = d.get("tokens") or {}
    tok = t.get("access_token") or t.get("accessToken")
    if not tok:
        return None
    return tok, t.get("account_id") or t.get("accountId")


def codex_auth():
    try:
        with open(os.path.join(codex_home(), "auth.json")) as f:
            r = _codex_from_blob(json.load(f))
            if r:
                return r
    except Exception:
        pass
    if sys.platform == "darwin":   # cli_auth_credentials_store = "keyring" 时存在钥匙串
        try:
            out = subprocess.run(["security", "find-generic-password", "-s", "Codex Auth", "-w"],
                                 capture_output=True, text=True, timeout=10)
            if out.returncode == 0:
                return _codex_from_blob(json.loads(out.stdout))
        except Exception:
            pass
    return None


def parse_codex(data):
    """按窗口长度归类：一天以内算“5 小时”，更长的算“每周”。免费账号可能只有其中一个窗口。"""
    rl = (data or {}).get("rate_limit") or {}
    out = {}
    for w in (rl.get("primary_window"), rl.get("secondary_window")):
        if not isinstance(w, dict) or w.get("used_percent") is None:
            continue
        secs = w.get("limit_window_seconds") or 0
        reset = w.get("reset_at")
        if reset is None and w.get("reset_after_seconds") is not None:
            reset = time.time() + float(w["reset_after_seconds"])
        if isinstance(reset, (int, float)) and reset > 1e12:
            reset = reset / 1000
        key = "five_hour" if secs and secs <= 86400 else "weekly"
        out[key] = {"used_percentage": float(w["used_percent"]), "resets_at": reset, "window_seconds": secs}
    return out


def fetch_codex(state):
    auth = codex_auth()
    if not auth:
        log("codex: not logged in")
        return
    token, account = auth
    headers = {"Authorization": f"Bearer {token}", "User-Agent": "codex-cli", "Accept": "application/json"}
    if account:
        headers["ChatGPT-Account-Id"] = account
    req = urllib.request.Request("https://chatgpt.com/backend-api/wham/usage", headers=headers)
    del token, headers
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            data = json.load(r)
    except urllib.error.HTTPError as e:
        failed("codex:", e)    # 401 = 令牌过期，打开一次 Codex 就会续上
        state["codex_next"] = time.time() + BACKOFF
        return
    except Exception as e:
        failed("codex:", e)
        return
    if DEBUG:   # 调试用：保存原始返回（不含令牌），方便排查接口变化
        save("codex_last_payload.json", data)
    windows = parse_codex(data)
    if not windows:
        log("codex: no rate_limit in response", list(data) if isinstance(data, dict) else type(data))
        failed("codex:", UNREADABLE)
        return
    save("codex.json", {"updated": time.time(), "source": "api", "plan": data.get("plan_type"), **windows})
    log("codex: ok", data.get("plan_type"), windows)
