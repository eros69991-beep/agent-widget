#!/usr/bin/env python3
"""主动查询额度：桌面小组件每分钟调用一次。
这样你在 Claude 客户端或 Antigravity 编辑器里聊天，圆环也会跟着变。

注意：两个接口都是非官方的（没有公开文档），随时可能失效。
失效时脚本静默退出，小组件继续用状态栏采集到的数据。

  Claude：读取 Claude Code 存在钥匙串里的登录令牌，查询 api.anthropic.com/api/oauth/usage
          （含官方 7 天各端细分，涵盖 Claude Duet / Chats），并顺带查询 v1/code/aibo/usage。
          令牌只在内存里用一次，不写盘、不打印。
  Gemini：找到本机正在运行的 Antigravity 语言服务进程，向 127.0.0.1 上的本地端口查询额度。
          不对外发请求。
  Codex ：读取 Codex 的登录信息（~/.codex/auth.json，或钥匙串里的 "Codex Auth"），
          查询 chatgpt.com/backend-api/wham/usage。只读不写，不刷新令牌（刷新会让 Codex 自己的令牌失效）。
  Muse  ：读取手动配置的 ~/.agent-widget/muse_auth.json（或环境变量 MUSE_ACCESS_TOKEN），
          查询 hatch-api.meta.ai/hatch/subscription。只读不写，令牌不落日志。
"""
import datetime, hashlib, json, os, re, subprocess, sys, time, urllib.error, urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import claude_schedule
from common import ACC_DIR, DATA_DIR, load, load_acc_data, load_accounts, loc, log_error, save, save_acc_data, sync_icloud

STATE = "fetcher_state.json"
GEMINI_INTERVAL = 60           # 本地服务每分钟最多查一次
CODEX_INTERVAL = 120           # ChatGPT 接口每 2 分钟最多查一次
MUSE_INTERVAL = 120            # Muse 接口每 2 分钟最多查一次
GEMINIAPP_INTERVAL = 600       # Gemini App 要开一个隐藏网页去读，10 分钟一次就够
EXTRA_INTERVAL = 180           # Kimi / MiniMax / GLM / DeepSeek / Copilot / OpenRouter 每 3 分钟最多查一次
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


def due(state, key, interval):
    return time.time() >= state.get(key + "_next", 0) and time.time() - state.get(key + "_last", 0) >= interval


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
        log("claude: http", e.code)   # 401 = 令牌过期，打开一次 Claude Code 就会续上
        if e.code == 429:
            claude_schedule.record_limited(state, "claude", time.time())
        else:
            state["claude_next"] = time.time() + BACKOFF
        return
    except Exception as e:
        del token
        log("claude:", e)
        if isinstance(e, urllib.error.URLError):
            claude_schedule.forget_ask(state)
        return

    claude_schedule.record_answered(state, "claude")
    duet_data = _fetch_duet_usage(token)
    del token

    parsed = parse_claude(data)
    if parsed is None:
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
    if conn:
        try:
            quota = try_conn(conn)
        except Exception as e:
            log("gemini: cached conn failed", e)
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
                        continue
                    log(f"gemini: pid {c['pid']} port {port} {'https' if tls else 'http'} -> ok, buckets {list(q)}")
                    if q:
                        conn, quota = cand, q
                        break
                if quota:
                    break
            if quota:
                break
    state["ag_conn"] = conn
    if not quota:
        log("gemini: no local server / no quota")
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
        log("codex: http", e.code)    # 401 = 令牌过期，打开一次 Codex 就会续上
        state["codex_next"] = time.time() + BACKOFF
        return
    except Exception as e:
        log("codex:", e)
        return
    if DEBUG:   # 调试用：保存原始返回（不含令牌），方便排查接口变化
        save("codex_last_payload.json", data)
    windows = parse_codex(data)
    if not windows:
        log("codex: no rate_limit in response", list(data) if isinstance(data, dict) else type(data))
        return
    save("codex.json", {"updated": time.time(), "source": "api", "plan": data.get("plan_type"), **windows})
    log("codex: ok", data.get("plan_type"), windows)


# ---------------- Muse（Meta Endo） ----------------

def muse_keychain_token():
    if sys.platform != "darwin":
        return None
    try:
        out = subprocess.run(
            ["security", "find-generic-password", "-s", "AgentWidget-Muse", "-a", "access_token", "-w"],
            capture_output=True, text=True, timeout=10,
        )
        if out.returncode == 0 and out.stdout.strip():
            return out.stdout.strip()
    except Exception:
        pass
    return None


def muse_auth():
    """读取 Muse 凭据：优先环境变量，其次内置登录存入钥匙串的 AgentWidget-Muse，最后兼容手动 ~/.agent-widget/muse_auth.json。"""
    env_tok = (os.environ.get("MUSE_ACCESS_TOKEN") or "").strip()
    if env_tok:
        return {"token": env_tok, "cookie": None, "endpoint": "https://hatch-api.meta.ai/hatch/subscription"}
    kc_tok = muse_keychain_token()
    if kc_tok:
        return {"token": kc_tok, "cookie": None, "endpoint": "https://hatch-api.meta.ai/hatch/subscription"}
    cfg = load("muse_auth.json")
    if not isinstance(cfg, dict):
        return None
    tok = (cfg.get("access_token") or cfg.get("abra_access_token") or cfg.get("token") or "").strip()
    cookie = (cfg.get("cookie") or "").strip()
    endpoint = (cfg.get("endpoint") or "https://hatch-api.meta.ai/hatch/subscription").strip()
    if not tok and not cookie:
        return None
    return {"token": tok or None, "cookie": cookie or None, "endpoint": endpoint}


def _muse_headless_refresh():
    """令牌过期或缺失但已登录过网页时，静默调 MuseLogin.app --refresh 用已保存 Cookie 续期。"""
    ws = load("muse_web_state.json")
    if not isinstance(ws, dict) or ws.get("logged_in") is not True:
        return False
    helper = os.path.expanduser("~/Applications/AgentWidget.app/Contents/Helpers/MuseLogin.app/Contents/MacOS/MuseLogin")
    if not os.path.exists(helper):
        return False
    try:
        r = subprocess.run([helper, "--refresh"], capture_output=True, timeout=25)
        return r.returncode == 0
    except Exception as e:
        log("muse: headless refresh err", e)
        return False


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


def parse_muse(data):
    """解析 hatch-api.meta.ai/hatch/subscription 返回的订阅与用量结构。"""
    if not isinstance(data, dict):
        return None
    sub = data.get("subscription") if isinstance(data.get("subscription"), dict) else data
    tier = sub.get("tier") if isinstance(sub.get("tier"), dict) else {}
    usage = sub.get("usage") if isinstance(sub.get("usage"), dict) else {}
    if not tier and not usage:
        return None

    state_u = str(usage.get("state") or "UNKNOWN").upper()
    pct_used = usage.get("percent_used", usage.get("percentUsed"))
    if pct_used is not None:
        try:
            pct_used = max(0.0, min(100.0, float(pct_used)))
        except Exception:
            pct_used = None
    reset_at = _epoch_any(usage.get("resets_at", usage.get("resetsAt")))
    quota_status = str(usage.get("quota_status") or usage.get("quotaStatus") or "").upper() or None

    topup_bal = sub.get("topup_balance", sub.get("topupBalance"))
    topup_tot = sub.get("topup_total", sub.get("topupTotal"))
    topup = None
    try:
        if topup_bal is not None or topup_tot is not None:
            topup = {
                "balance": float(topup_bal or 0),
                "total": float(topup_tot or 0),
                "label": sub.get("topup_row_label") or "",
                "value_label": sub.get("topup_row_value_label") or "",
            }
    except Exception:
        topup = None

    return {
        "updated": time.time(),
        "source": "api",
        "tier": tier.get("name") or tier.get("tier_code") or sub.get("subscription_type") or "Muse",
        "subscription_type": sub.get("subscription_type"),
        "status_subtitle": sub.get("status_subtitle") or "",
        "usage": {
            "state": state_u,
            "used_percentage": pct_used,
            "resets_at": reset_at,
            "quota_status": quota_status,
            "label": sub.get("usage_row_label") or "",
            "value_label": sub.get("usage_row_value_label") or "",
            "footer": sub.get("usage_row_footer") or "",
        },
        "topup": topup,
    }


def fetch_muse(state):
    auth = muse_auth()
    if not auth:
        if _muse_headless_refresh():
            log("muse: refreshed via helper")
            return
        log("muse: no auth configured")
        return
    headers = {"Accept": "application/json", "User-Agent": "EndoForMacOS/16.1"}
    if auth["token"]:
        headers["Authorization"] = f"Bearer {auth['token']}"
    if auth["cookie"]:
        headers["Cookie"] = auth["cookie"]
    req = urllib.request.Request(auth["endpoint"], headers=headers)
    del auth, headers
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            data = json.load(r)
    except urllib.error.HTTPError as e:
        log("muse: http", e.code)
        if e.code in (401, 403) and _muse_headless_refresh():
            log("muse: re-synced via helper after", e.code)
            return
        state["muse_next"] = time.time() + BACKOFF
        return
    except Exception as e:
        log("muse:", e)
        return
    if DEBUG:
        save("muse_last_payload.json", data)
    parsed = parse_muse(data)
    if not parsed:
        log("muse: unexpected response keys", list(data) if isinstance(data, dict) else type(data))
        return
    save("muse.json", parsed)
    log("muse: ok", parsed.get("tier"), parsed.get("usage"))


# ---------------- 扩展国产与海外模型（Kimi / MiniMax / GLM / DeepSeek / Copilot / OpenRouter） ----------------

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


# ---- 1. Kimi（月之暗面：Kimi Code 会员额度 + Moonshot 开放平台余额） ----

def _kimi_local_key():
    for envk in ("KIMI_API_KEY", "KIMI_CODE_API_KEY", "MOONSHOT_API_KEY"):
        val = (os.environ.get(envk) or "").strip()
        if val:
            return val
    # 兼容 kimi-cli 的 ~/.kimi/config.toml 或 config.json
    for rel in ("~/.kimi/config.toml", "~/.kimi/config.json"):
        p = os.path.expanduser(rel)
        if not os.path.exists(p):
            continue
        try:
            txt = open(p, "r", encoding="utf-8", errors="ignore").read()
            m = re.search(r'(?:api_key|apiKey|token)\s*[:=]\s*["\'](sk-[A-Za-z0-9_-]{12,})["\']', txt)
            if m:
                return m.group(1)
        except Exception:
            pass
    return None


def parse_kimi_coding(data):
    """解析 https://api.kimi.com/coding/v1/usages 返回的 5h 与周窗口额度。"""
    if not isinstance(data, dict):
        return None
    out = {}

    def _entry(obj):
        if not isinstance(obj, dict):
            return None
        lim = _num_any(obj.get("limit"))
        used = _num_any(obj.get("used"))
        rem = _num_any(obj.get("remaining"))
        pct_used = None
        if lim and lim > 0:
            if used is not None:
                pct_used = max(0.0, min(100.0, used / lim * 100.0))
            elif rem is not None:
                pct_used = max(0.0, min(100.0, (lim - rem) / lim * 100.0))
        elif used is not None:
            pct_used = max(0.0, min(100.0, used))
        elif rem is not None:
            pct_used = max(0.0, min(100.0, 100.0 - rem))
        if pct_used is None:
            return None
        reset = _epoch_any(obj.get("resetTime") or obj.get("reset_time") or obj.get("resets_at"))
        return {"used_percentage": round(pct_used, 2), "resets_at": reset}

    top_u = _entry(data.get("usage"))
    if top_u:
        out["weekly"] = top_u

    for item in (data.get("limits") or []):
        if not isinstance(item, dict):
            continue
        w = item.get("window") or {}
        det = _entry(item.get("detail") or item)
        if not det:
            continue
        dur = _num_any(w.get("duration")) or 0
        unit = str(w.get("timeUnit") or w.get("time_unit") or "").upper()
        secs = dur * 60 if "MINUTE" in unit else (dur * 3600 if "HOUR" in unit else dur)
        key = "five_hour" if (secs and secs <= 86400) else "weekly"
        out[key] = det

    if not out:
        return None
    level = (((data.get("user") or {}).get("membership") or {}).get("level") or "").replace("LEVEL_", "")
    return {"updated": time.time(), "source": "api", "mode": "coding", "plan": level or "Kimi Code", **out}


def parse_kimi_balance(data, budget=50.0):
    """解析 https://api.moonshot.cn/v1/users/me/balance 返回的开放平台余额。"""
    if not isinstance(data, dict):
        return None
    d = data.get("data") if isinstance(data.get("data"), dict) else data
    avail = _num_any(d.get("available_balance"))
    if avail is None:
        return None
    voucher = _num_any(d.get("voucher_balance")) or 0.0
    cash = _num_any(d.get("cash_balance")) or 0.0
    ref = max(1.0, float(budget or 50.0))
    return {
        "updated": time.time(), "source": "api", "mode": "balance", "plan": "Moonshot API",
        "balance": round(avail, 2), "currency": "CNY",
        "voucher_balance": round(voucher, 2), "cash_balance": round(cash, 2),
        "budget": ref,
        "remaining_pct": round(max(0.0, min(100.0, avail / ref * 100.0)), 1),
    }


def fetch_kimi(state):
    cfg = _p_cfg("kimi")
    key = (cfg.get("api_key") or "").strip() or _kimi_local_key()
    if not key:
        return
    region = (cfg.get("region") or "cn").lower()
    budget = _num_any(cfg.get("budget")) or 50.0
    headers = {"Authorization": f"Bearer {key}", "Accept": "application/json", "User-Agent": "agent-widget"}

    # sk-kimi- 优先走 Kimi Code 订阅接口，其它 sk- 走 Moonshot 余额接口（互为回退）
    urls = (
        [("coding", "https://api.kimi.com/coding/v1/usages"),
         ("balance", "https://api.moonshot.ai/v1/users/me/balance" if region == "intl" else "https://api.moonshot.cn/v1/users/me/balance")]
        if key.startswith("sk-kimi-") else
        [("balance", "https://api.moonshot.ai/v1/users/me/balance" if region == "intl" else "https://api.moonshot.cn/v1/users/me/balance"),
         ("coding", "https://api.kimi.com/coding/v1/usages")]
    )
    del key
    last_code = None
    for kind, url in urls:
        try:
            data = _http_json(url, headers=headers)
            parsed = parse_kimi_coding(data) if kind == "coding" else parse_kimi_balance(data, budget)
            if parsed:
                save("kimi.json", parsed)
                log("kimi: ok", kind, parsed.get("plan"))
                return
        except urllib.error.HTTPError as e:
            last_code = e.code
            log("kimi:", kind, "http", e.code)
        except Exception as e:
            log("kimi:", kind, e)
    if last_code in (401, 403, 429):
        state["kimi_next"] = time.time() + BACKOFF


# ---- 2. MiniMax（海螺 Coding Plan / M Plan） ----

def parse_minimax(data):
    """解析 MiniMax coding_plan/remains 返回。
    注意官方字段反直觉：current_interval_usage_count 实际是【剩余可用次数】，不是已用次数。"""
    if not isinstance(data, dict):
        return None
    items = data.get("model_remains")
    if not isinstance(items, list) or not items:
        return None
    # 优先选文本/代码主模型 MiniMax-M*，否则取第一项有总额的
    chosen = None
    for it in items:
        if not isinstance(it, dict):
            continue
        name = str(it.get("model_name") or "")
        tot = _num_any(it.get("current_interval_total_count")) or 0
        if tot > 0 and ("minimax-m" in name.lower() or "text" in name.lower()):
            chosen = it
            break
    if not chosen:
        chosen = next((it for it in items if isinstance(it, dict) and (_num_any(it.get("current_interval_total_count")) or 0) > 0), None)
    if not chosen:
        return None

    tot_5h = _num_any(chosen.get("current_interval_total_count")) or 0
    rem_5h = _num_any(chosen.get("current_interval_usage_count"))
    if tot_5h <= 0 or rem_5h is None:
        return None
    used_pct_5h = max(0.0, min(100.0, (tot_5h - rem_5h) / tot_5h * 100.0))

    reset_5h = _epoch_any(chosen.get("end_time"))
    if reset_5h is None and _num_any(chosen.get("remains_time")) is not None:
        rt = _num_any(chosen.get("remains_time"))
        reset_5h = time.time() + (rt / 1000.0 if rt > 86400 * 30 else rt)

    out = {
        "updated": time.time(), "source": "api",
        "model": str(chosen.get("model_name") or "MiniMax"),
        "five_hour": {
            "used_percentage": round(used_pct_5h, 2),
            "resets_at": reset_5h,
            "remaining_count": int(round(rem_5h)),
            "total_count": int(round(tot_5h)),
        },
    }
    tot_w = _num_any(chosen.get("current_weekly_total_count")) or 0
    rem_w = _num_any(chosen.get("current_weekly_usage_count"))
    if tot_w > 0 and rem_w is not None:
        used_pct_w = max(0.0, min(100.0, (tot_w - rem_w) / tot_w * 100.0))
        reset_w = _epoch_any(chosen.get("weekly_end_time"))
        if reset_w is None and _num_any(chosen.get("weekly_remains_time")) is not None:
            wrt = _num_any(chosen.get("weekly_remains_time"))
            reset_w = time.time() + (wrt / 1000.0 if wrt > 86400 * 30 else wrt)
        out["weekly"] = {
            "used_percentage": round(used_pct_w, 2),
            "resets_at": reset_w,
            "remaining_count": int(round(rem_w)),
            "total_count": int(round(tot_w)),
        }
    return out


def fetch_minimax(state):
    cfg = _p_cfg("minimax")
    key = (cfg.get("api_key") or "").strip() or (os.environ.get("MINIMAX_API_KEY") or "").strip()
    if not key:
        return
    region = (cfg.get("region") or "cn").lower()
    hosts = ["https://api.minimax.io", "https://api.minimaxi.com"] if region == "intl" else ["https://api.minimaxi.com", "https://api.minimax.io"]
    headers = {"Authorization": f"Bearer {key}", "Accept": "application/json", "Content-Type": "application/json", "User-Agent": "agent-widget"}
    del key
    last_code = None
    for base in hosts:
        url = base + "/v1/api/openplatform/coding_plan/remains"
        try:
            data = _http_json(url, headers=headers)
            parsed = parse_minimax(data)
            if parsed:
                save("minimax.json", parsed)
                log("minimax: ok", parsed.get("model"), parsed.get("five_hour"))
                return
        except urllib.error.HTTPError as e:
            last_code = e.code
            log("minimax:", base, "http", e.code)
        except Exception as e:
            log("minimax:", base, e)
    if last_code in (401, 403, 429):
        state["minimax_next"] = time.time() + BACKOFF


# ---- 3. 智谱 GLM（BigModel / Z.ai Coding Plan） ----

def parse_glm(data):
    """解析 open.bigmodel.cn / api.z.ai 的 /api/monitor/usage/quota/limit 返回。"""
    if not isinstance(data, dict):
        return None
    d = data.get("data") if isinstance(data.get("data"), dict) else data
    limits = d.get("limits")
    if not isinstance(limits, list) or not limits:
        return None
    out = {}
    for item in limits:
        if not isinstance(item, dict):
            continue
        t = str(item.get("type") or "").upper()
        pct = _num_any(item.get("percentage"))
        if pct is None:
            pct = _num_any(item.get("percentage5Hour"))
        if pct is None:
            cur = _num_any(item.get("currentValue") or item.get("current5HourTokens") or item.get("usage"))
            lim = _num_any(item.get("usage") if item.get("currentValue") is not None else item.get("limit5HourTokens"))
            if cur is not None and lim and lim > 0:
                pct = cur / lim * 100.0
        if pct is None:
            continue
        pct = max(0.0, min(100.0, pct))
        reset = _epoch_any(item.get("nextResetTime") or item.get("resetTime") or item.get("reset_at"))
        unit = int(_num_any(item.get("unit")) or 0)
        # TOKENS_LIMIT (5h 窗口) -> five_hour；TIME_LIMIT（MCP/月度）或其他长窗口 -> secondary
        if "TOKEN" in t or unit == 3 or (unit == 5 and "five_hour" not in out):
            out["five_hour"] = {"used_percentage": round(pct, 2), "resets_at": reset}
        else:
            out["secondary"] = {"used_percentage": round(pct, 2), "resets_at": reset, "label": "MCP" if "TIME" in t else loc("周期", "Cycle")}
    if not out:
        return None
    plan = str(d.get("level") or d.get("planName") or "GLM Coding")
    return {"updated": time.time(), "source": "api", "plan": plan, **out}


def fetch_glm(state):
    cfg = _p_cfg("glm")
    key = (cfg.get("api_key") or "").strip() or (os.environ.get("ZHIPU_API_KEY") or os.environ.get("GLM_API_KEY") or os.environ.get("ZAI_API_KEY") or "").strip()
    if not key:
        return
    region = (cfg.get("region") or "cn").lower()
    hosts = ["https://api.z.ai", "https://open.bigmodel.cn"] if region == "intl" else ["https://open.bigmodel.cn", "https://api.z.ai"]
    base_headers = {"Accept": "application/json", "User-Agent": "agent-widget"}
    if cfg.get("org_id"):
        base_headers["bigmodel-organization"] = str(cfg["org_id"]).strip()
    if cfg.get("project_id"):
        base_headers["bigmodel-project"] = str(cfg["project_id"]).strip()
    last_code = None
    for base in hosts:
        for auth_val in (key, f"Bearer {key}"):
            headers = {**base_headers, "Authorization": auth_val}
            for qs in ("", "?type=1"):
                try:
                    data = _http_json(base + "/api/monitor/usage/quota/limit" + qs, headers=headers)
                    parsed = parse_glm(data)
                    if parsed:
                        save("glm.json", parsed)
                        log("glm: ok", base, parsed.get("five_hour"))
                        return
                except urllib.error.HTTPError as e:
                    last_code = e.code
                    log("glm:", base, "http", e.code)
                except Exception as e:
                    log("glm:", base, e)
    del key
    if last_code in (401, 403, 429):
        state["glm_next"] = time.time() + BACKOFF


# ---- 4. DeepSeek（官方余额接口） ----

def parse_deepseek(data, budget=50.0):
    """解析 https://api.deepseek.com/user/balance 返回。"""
    if not isinstance(data, dict):
        return None
    infos = data.get("balance_infos")
    if not isinstance(infos, list) or not infos:
        return None
    # 优先选有余额或 CNY
    chosen = None
    for it in infos:
        if isinstance(it, dict) and (_num_any(it.get("total_balance")) or 0) > 0:
            chosen = it
            break
    if not chosen:
        chosen = next((it for it in infos if isinstance(it, dict) and str(it.get("currency")).upper() == "CNY"), infos[0])
    if not isinstance(chosen, dict):
        return None
    tot = _num_any(chosen.get("total_balance"))
    if tot is None:
        return None
    cur = str(chosen.get("currency") or "CNY").upper()
    granted = _num_any(chosen.get("granted_balance")) or 0.0
    topped = _num_any(chosen.get("topped_up_balance")) or 0.0
    ref = max(1.0, float(budget or (10.0 if cur == "USD" else 50.0)))
    return {
        "updated": time.time(), "source": "api",
        "is_available": bool(data.get("is_available", tot > 0)),
        "balance": round(tot, 2), "currency": cur,
        "granted_balance": round(granted, 2), "topped_up_balance": round(topped, 2),
        "budget": ref,
        "remaining_pct": round(max(0.0, min(100.0, tot / ref * 100.0)), 1),
    }


def fetch_deepseek(state):
    cfg = _p_cfg("deepseek")
    key = (cfg.get("api_key") or "").strip() or (os.environ.get("DEEPSEEK_API_KEY") or "").strip()
    if not key:
        return
    budget = _num_any(cfg.get("budget"))
    headers = {"Authorization": f"Bearer {key}", "Accept": "application/json", "User-Agent": "agent-widget"}
    del key
    try:
        data = _http_json("https://api.deepseek.com/user/balance", headers=headers)
    except urllib.error.HTTPError as e:
        log("deepseek: http", e.code)
        state["deepseek_next"] = time.time() + BACKOFF
        return
    except Exception as e:
        log("deepseek:", e)
        return
    parsed = parse_deepseek(data, budget)
    if parsed:
        save("deepseek.json", parsed)
        log("deepseek: ok", parsed.get("currency"), parsed.get("balance"))


# ---- 5. GitHub Copilot（自动检测 gh / hosts.json / 手动 Token） ----

def _copilot_local_token():
    cfg = _p_cfg("copilot")
    tok = (cfg.get("api_key") or cfg.get("token") or "").strip()
    if tok:
        return tok
    for envk in ("GITHUB_COPILOT_TOKEN", "GH_TOKEN", "GITHUB_TOKEN"):
        v = (os.environ.get(envk) or "").strip()
        if v:
            return v
    for rel in ("~/.config/github-copilot/hosts.json", "~/.config/github-copilot/apps.json"):
        p = os.path.expanduser(rel)
        if not os.path.exists(p):
            continue
        try:
            d = json.load(open(p))
            if isinstance(d, dict):
                for v in d.values():
                    if isinstance(v, dict) and v.get("oauth_token"):
                        return str(v["oauth_token"]).strip()
        except Exception:
            pass
    try:
        r = subprocess.run(["gh", "auth", "token"], capture_output=True, text=True, timeout=5)
        if r.returncode == 0 and r.stdout.strip():
            return r.stdout.strip()
    except Exception:
        pass
    return None


def parse_copilot(data):
    """解析 https://api.github.com/copilot_internal/user 返回。"""
    if not isinstance(data, dict):
        return None
    snaps = data.get("quota_snapshots")
    if not isinstance(snaps, dict):
        return None
    reset = _epoch_any(data.get("quota_reset_date_utc") or data.get("quota_reset_date"))

    def _snap(obj):
        if not isinstance(obj, dict):
            return None
        if obj.get("unlimited") is True:
            return {"used_percentage": 0.0, "resets_at": reset, "unlimited": True}
        pr = _num_any(obj.get("percent_remaining"))
        if pr is None:
            ent = _num_any(obj.get("entitlement"))
            rem = _num_any(obj.get("remaining"))
            if ent and ent > 0 and rem is not None:
                pr = rem / ent * 100.0
        if pr is None:
            return None
        pr = max(0.0, min(100.0, pr))
        return {
            "used_percentage": round(100.0 - pr, 2),
            "resets_at": reset,
            "remaining": obj.get("remaining"),
            "entitlement": obj.get("entitlement"),
        }

    prem = _snap(snaps.get("premium_interactions"))
    chat = _snap(snaps.get("chat"))
    comp = _snap(snaps.get("completions"))
    primary = prem or chat or comp
    if not primary:
        return None
    out = {
        "updated": time.time(), "source": "api",
        "plan": str(data.get("copilot_plan") or "Copilot"),
        "premium": prem,
        "chat": chat,
    }
    return out


def fetch_copilot(state):
    tok = _copilot_local_token()
    if not tok:
        return
    headers = {
        "Authorization": f"Bearer {tok}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "agent-widget",
    }
    del tok
    try:
        data = _http_json("https://api.github.com/copilot_internal/user", headers=headers)
    except urllib.error.HTTPError as e:
        log("copilot: http", e.code)
        state["copilot_next"] = time.time() + BACKOFF
        return
    except Exception as e:
        log("copilot:", e)
        return
    parsed = parse_copilot(data)
    if parsed:
        save("copilot.json", parsed)
        log("copilot: ok", parsed.get("plan"))


# ---- 6. OpenRouter（官方 credits 接口） ----

def parse_openrouter(data):
    if not isinstance(data, dict):
        return None
    d = data.get("data") if isinstance(data.get("data"), dict) else data
    tot = _num_any(d.get("total_credits"))
    used = _num_any(d.get("total_usage"))
    if tot is None or used is None:
        return None
    rem = max(0.0, tot - used)
    rem_pct = (rem / tot * 100.0) if tot > 0 else 0.0
    return {
        "updated": time.time(), "source": "api",
        "balance": round(rem, 2), "total_credits": round(tot, 2), "total_usage": round(used, 2),
        "currency": "USD",
        "remaining_pct": round(max(0.0, min(100.0, rem_pct)), 1),
    }


def fetch_openrouter(state):
    cfg = _p_cfg("openrouter")
    key = (cfg.get("api_key") or "").strip() or (os.environ.get("OPENROUTER_API_KEY") or "").strip()
    if not key:
        return
    headers = {"Authorization": f"Bearer {key}", "Accept": "application/json", "User-Agent": "agent-widget"}
    del key
    try:
        data = _http_json("https://openrouter.ai/api/v1/credits", headers=headers)
    except urllib.error.HTTPError as e:
        log("openrouter: http", e.code)
        state["openrouter_next"] = time.time() + BACKOFF
        return
    except Exception as e:
        log("openrouter:", e)
        return
    parsed = parse_openrouter(data)
    if parsed:
        save("openrouter.json", parsed)
        log("openrouter: ok", parsed.get("balance"))


# ---- 7. WorkBuddy（腾讯 · CodeBuddy 积分，复用独立前台 Helper 网页会话） ----

def fetch_workbuddy(state):
    ws = load("workbuddy_web_state.json")
    if not isinstance(ws, dict) or ws.get("logged_in") is not True:
        return
    helper = os.path.expanduser("~/Applications/AgentWidget.app/Contents/Helpers/MuseLogin.app/Contents/MacOS/MuseLogin")
    if not os.path.exists(helper):
        return
    try:
        r = subprocess.run([helper, "--workbuddy", "--refresh"], capture_output=True, timeout=25)
        log("workbuddy: helper refresh rc=", r.returncode)
    except Exception as e:
        log("workbuddy: helper refresh err", e)


# ---- 8. GrokBot（xAI：grok.com/dashboard 周额度池 + 可选 Management API 预付余额） ----

def parse_grokbot_billing(data, budget=25.0):
    if not isinstance(data, dict):
        return None
    d = data.get("data") if isinstance(data.get("data"), dict) else data
    cents = _num_any(d.get("balance_cents"))
    if cents is None:
        return None
    bal = cents / 100.0
    tot_grant = (_num_any(d.get("total_granted_cents")) or 0.0) / 100.0
    tot_spent = (_num_any(d.get("total_spent_cents")) or 0.0) / 100.0
    ref = max(1.0, float(budget or 25.0))
    return {
        "updated": time.time(), "source": "api", "plan": "xAI Prepaid",
        "balance": round(bal, 2), "currency": str(d.get("currency") or "USD").upper(),
        "total_granted": round(tot_grant, 2), "total_spent": round(tot_spent, 2),
        "remaining_pct": round(max(0.0, min(100.0, bal / ref * 100.0)), 1),
    }


def fetch_grokbot(state):
    # 1. 若已配置 xAI Management API Key + team_id，直连官方余额接口
    cfg = _p_cfg("grokbot")
    mkey = (cfg.get("api_key") or "").strip() or (os.environ.get("XAI_MANAGEMENT_KEY") or "").strip()
    team_id = (cfg.get("team_id") or os.environ.get("XAI_TEAM_ID") or "").strip()
    if mkey and team_id:
        headers = {"Authorization": f"Bearer {mkey}", "Accept": "application/json", "User-Agent": "agent-widget"}
        del mkey
        try:
            data = _http_json(f"https://management-api.x.ai/v1/billing/teams/{team_id}/prepaid/balance", headers=headers)
            parsed = parse_grokbot_billing(data, _num_any(cfg.get("budget")))
            if parsed:
                save("grokbot.json", parsed)
                log("grokbot: api ok", parsed.get("balance"))
                return
        except urllib.error.HTTPError as e:
            log("grokbot: api http", e.code)
        except Exception as e:
            log("grokbot: api", e)

    # 2. 网页登录态：复用独立前台 Helper 静默刷新 grok.com/dashboard
    ws = load("grokbot_web_state.json")
    if not isinstance(ws, dict) or ws.get("logged_in") is not True:
        return
    helper = os.path.expanduser("~/Applications/AgentWidget.app/Contents/Helpers/MuseLogin.app/Contents/MacOS/MuseLogin")
    if not os.path.exists(helper):
        return
    try:
        r = subprocess.run([helper, "--grokbot", "--refresh"], capture_output=True, timeout=25)
        log("grokbot: helper refresh rc=", r.returncode)
    except Exception as e:
        log("grokbot: helper refresh err", e)


# ---- 8b. Gemini App（gemini.google.com/usage：5 小时 + 每周额度，和 Antigravity 分开算） ----

def fetch_geminiapp(state):
    ws = load("geminiapp_web_state.json")
    if not isinstance(ws, dict) or ws.get("logged_in") is not True:
        return
    helper = os.path.expanduser("~/Applications/AgentWidget.app/Contents/Helpers/MuseLogin.app/Contents/MacOS/MuseLogin")
    if not os.path.exists(helper):
        return
    try:
        r = subprocess.run([helper, "--geminiapp", "--refresh"], capture_output=True, timeout=30)
        log("geminiapp: helper refresh rc=", r.returncode)
    except Exception as e:
        log("geminiapp: helper refresh err", e)


# ---- 9. Cursor（cursor.com/api/usage-summary + 网页登录 Cookie + 可选 Team Admin API） ----

def _cursor_keychain_cookie():
    try:
        r = subprocess.run(
            ["security", "find-generic-password", "-s", "AgentWidget-Cursor", "-a", "session_token", "-w"],
            capture_output=True, text=True, timeout=5,
        )
        if r.returncode == 0 and r.stdout.strip():
            return r.stdout.strip()
    except Exception:
        pass
    return None


def parse_cursor_summary(data):
    """解析 https://cursor.com/api/usage-summary 返回。"""
    if not isinstance(data, dict):
        return None
    ind = data.get("individualUsage") if isinstance(data.get("individualUsage"), dict) else {}
    plan = ind.get("plan") if isinstance(ind.get("plan"), dict) else {}
    od = ind.get("onDemand") if isinstance(ind.get("onDemand"), dict) else {}
    if not plan and not od and "membershipType" not in data and "isUnlimited" not in data:
        return None

    mtype = str(data.get("membershipType") or "").strip().lower()
    tier_map = {
        "free": "Cursor Hobby",
        "hobby": "Cursor Hobby",
        "pro": "Cursor Pro",
        "pro_plus": "Cursor Pro+",
        "ultra": "Cursor Ultra",
        "team": "Cursor Team",
        "enterprise": "Cursor Enterprise",
    }
    plan_name = tier_map.get(mtype, f"Cursor {mtype.title()}" if mtype else "Cursor")
    is_unlim = bool(data.get("isUnlimited"))
    reset = _epoch_any(data.get("billingCycleEnd"))

    used_c = _num_any(plan.get("used"))
    lim_c = _num_any(plan.get("limit"))
    rem_c = _num_any(plan.get("remaining"))
    pct_used = _num_any(plan.get("totalPercentUsed"))
    if pct_used is None and lim_c and lim_c > 0 and used_c is not None:
        pct_used = used_c / lim_c * 100.0
    if is_unlim and pct_used is None:
        pct_used = 0.0
    if pct_used is not None:
        pct_used = round(max(0.0, min(100.0, pct_used)), 2)

    monthly = None
    if pct_used is not None or is_unlim:
        monthly = {
            "used_percentage": pct_used if pct_used is not None else 0.0,
            "resets_at": reset,
        }
        if used_c is not None:
            monthly["used_usd"] = round(used_c / 100.0, 2)
        if lim_c is not None and lim_c > 0:
            monthly["limit_usd"] = round(lim_c / 100.0, 2)
        if rem_c is not None:
            monthly["remaining_usd"] = round(max(0.0, rem_c / 100.0), 2)
        auto_p = _num_any(plan.get("autoPercentUsed"))
        api_p = _num_any(plan.get("apiPercentUsed"))
        if auto_p is not None:
            monthly["auto_pct"] = round(max(0.0, min(100.0, auto_p)), 1)
        if api_p is not None:
            monthly["api_pct"] = round(max(0.0, min(100.0, api_p)), 1)

    on_demand = None
    if isinstance(od, dict) and od.get("enabled") is True:
        od_used = _num_any(od.get("used")) or 0.0
        od_lim = _num_any(od.get("limit"))
        od_rem = _num_any(od.get("remaining"))
        if od_used > 0 or (od_lim is not None and od_lim > 0):
            on_demand = {
                "enabled": True,
                "used_usd": round(od_used / 100.0, 2),
            }
            if od_lim is not None and od_lim > 0:
                on_demand["limit_usd"] = round(od_lim / 100.0, 2)
                rem_u = od_rem / 100.0 if od_rem is not None else max(0.0, (od_lim - od_used) / 100.0)
                on_demand["remaining_usd"] = round(max(0.0, rem_u), 2)
                on_demand["used_percentage"] = round(max(0.0, min(100.0, od_used / od_lim * 100.0)), 2)

    if not monthly and not on_demand:
        return None
    rem_pct = round(max(0.0, min(100.0, 100.0 - monthly["used_percentage"])), 1) if monthly else None
    return {
        "updated": time.time(),
        "source": "api",
        "plan": plan_name,
        "is_unlimited": is_unlim,
        "monthly": monthly,
        "on_demand": on_demand,
        "remaining_pct": rem_pct,
        "resets_at": reset,
    }


def parse_cursor_admin_spend(data):
    """解析 Cursor Team Admin API POST https://api.cursor.com/teams/spend 返回。"""
    if not isinstance(data, dict):
        return None
    members = data.get("teamMemberSpend")
    if not isinstance(members, list) or not members:
        return None
    tot_spend = sum(_num_any(m.get("spendCents")) or 0.0 for m in members if isinstance(m, dict))
    tot_limit = sum(_num_any(m.get("hardLimitOverrideDollars") or m.get("limitDollars")) or 0.0 for m in members if isinstance(m, dict)) * 100.0
    if tot_limit <= 0:
        tot_limit = max(2000.0, len(members) * 4000.0)
    used_pct = round(max(0.0, min(100.0, tot_spend / tot_limit * 100.0)), 2)
    return {
        "updated": time.time(),
        "source": "api",
        "plan": loc(f"Cursor Team ({len(members)}人)", f"Cursor Team ({len(members)})"),
        "is_unlimited": False,
        "monthly": {
            "used_percentage": used_pct,
            "resets_at": None,
            "used_usd": round(tot_spend / 100.0, 2),
            "limit_usd": round(tot_limit / 100.0, 2),
            "remaining_usd": round(max(0.0, (tot_limit - tot_spend) / 100.0), 2),
        },
        "on_demand": None,
        "remaining_pct": round(max(0.0, 100.0 - used_pct), 1),
        "resets_at": None,
    }


def fetch_cursor(state):
    # 1. 若有 Keychain 中保存的 WorkosCursorSessionToken，直接请求 /api/usage-summary（快速、静默）
    cookie_val = _cursor_keychain_cookie() or (os.environ.get("CURSOR_SESSION_TOKEN") or "").strip()
    if cookie_val:
        ck = cookie_val if "WorkosCursorSessionToken=" in cookie_val else f"WorkosCursorSessionToken={cookie_val}"
        headers = {
            "Cookie": ck,
            "Accept": "application/json",
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Safari/605.1.15",
            "Origin": "https://cursor.com",
            "Referer": "https://cursor.com/dashboard?tab=billing",
        }
        del cookie_val, ck
        try:
            data = _http_json("https://cursor.com/api/usage-summary", headers=headers)
            parsed = parse_cursor_summary(data)
            if parsed:
                save("cursor.json", parsed)
                log("cursor: api ok", parsed.get("plan"), parsed.get("remaining_pct"))
                return
        except urllib.error.HTTPError as e:
            log("cursor: api http", e.code)
        except Exception as e:
            log("cursor: api", e)

    # 2. 若配置了 Cursor Team Admin API Key，查询团队账单消耗
    cfg = _p_cfg("cursor")
    akey = (cfg.get("api_key") or "").strip() or (os.environ.get("CURSOR_ADMIN_API_KEY") or "").strip()
    if akey:
        import base64
        b64 = base64.b64encode(f"{akey}:".encode()).decode()
        del akey
        headers = {
            "Authorization": f"Basic {b64}",
            "Content-Type": "application/json",
            "Accept": "application/json",
            "User-Agent": "agent-widget",
        }
        try:
            data = _http_json("https://api.cursor.com/teams/spend", headers=headers, method="POST", body=b"{}")
            parsed = parse_cursor_admin_spend(data)
            if parsed:
                save("cursor.json", parsed)
                log("cursor: admin api ok", parsed.get("plan"))
                return
        except urllib.error.HTTPError as e:
            log("cursor: admin http", e.code)
            state["cursor_next"] = time.time() + BACKOFF
        except Exception as e:
            log("cursor: admin", e)

    # 3. 兜底：若已通过网页登录，调用独立前台 Helper 静默刷新 cursor.com/dashboard
    ws = load("cursor_web_state.json")
    if not isinstance(ws, dict) or ws.get("logged_in") is not True:
        return
    helper = os.path.expanduser("~/Applications/AgentWidget.app/Contents/Helpers/MuseLogin.app/Contents/MacOS/MuseLogin")
    if not os.path.exists(helper):
        return
    try:
        r = subprocess.run([helper, "--cursor", "--refresh"], capture_output=True, timeout=25)
        log("cursor: helper refresh rc=", r.returncode)
    except Exception as e:
        log("cursor: helper refresh err", e)


# ---- 10. 硅基流动 SiliconFlow（官方 /v1/user/info 余额接口） ----

def parse_siliconflow(data, budget=50.0, region="cn"):
    """解析 https://api.siliconflow.cn/v1/user/info 返回。"""
    if not isinstance(data, dict):
        return None
    d = data.get("data") if isinstance(data.get("data"), dict) else data
    tot = _num_any(d.get("totalBalance"))
    charge = _num_any(d.get("chargeBalance"))
    gift = _num_any(d.get("balance"))
    if tot is None:
        if charge is None and gift is None:
            return None
        tot = (charge or 0.0) + (gift or 0.0)
    cur = "USD" if str(region).lower() in ("intl", "global", "com") else "CNY"
    ref = max(1.0, float(budget or (10.0 if cur == "USD" else 50.0)))
    return {
        "updated": time.time(),
        "source": "api",
        "plan": loc("硅基流动", "SiliconFlow"),
        "balance": round(max(0.0, tot), 2),
        "charge_balance": round(max(0.0, charge or 0.0), 2),
        "gift_balance": round(max(0.0, gift or 0.0), 2),
        "currency": cur,
        "budget": ref,
        "remaining_pct": round(max(0.0, min(100.0, tot / ref * 100.0)), 1),
    }


def fetch_siliconflow(state):
    cfg = _p_cfg("siliconflow")
    key = (cfg.get("api_key") or "").strip() or (os.environ.get("SILICONFLOW_API_KEY") or "").strip()
    if not key:
        return
    region = str(cfg.get("region") or "cn").lower()
    budget = _num_any(cfg.get("budget"))
    base = "https://api.siliconflow.com" if region in ("intl", "global", "com") else "https://api.siliconflow.cn"
    headers = {"Authorization": f"Bearer {key}", "Accept": "application/json", "User-Agent": "agent-widget"}
    del key
    try:
        data = _http_json(base + "/v1/user/info", headers=headers)
    except urllib.error.HTTPError as e:
        log("siliconflow: http", e.code)
        state["siliconflow_next"] = time.time() + BACKOFF
        return
    except Exception as e:
        log("siliconflow:", e)
        return
    parsed = parse_siliconflow(data, budget, region)
    if parsed:
        save("siliconflow.json", parsed)
        log("siliconflow: ok", parsed.get("currency"), parsed.get("balance"))


# ---- 11. Windsurf（windsurf.com/subscription/usage 日/周额度，网页会话静默刷新） ----

def fetch_windsurf(state):
    ws = load("windsurf_web_state.json")
    if not isinstance(ws, dict) or ws.get("logged_in") is not True:
        return
    helper = os.path.expanduser("~/Applications/AgentWidget.app/Contents/Helpers/MuseLogin.app/Contents/MacOS/MuseLogin")
    if not os.path.exists(helper):
        return
    try:
        r = subprocess.run([helper, "--windsurf", "--refresh"], capture_output=True, timeout=25)
        log("windsurf: helper refresh rc=", r.returncode)
    except Exception as e:
        log("windsurf: helper refresh err", e)


# ---- 12. Trae（字节跳动 trae.ai / trae.cn 额度与 Fast Requests，网页会话静默刷新） ----

def fetch_trae(state):
    ws = load("trae_web_state.json")
    if not isinstance(ws, dict) or ws.get("logged_in") is not True:
        return
    helper = os.path.expanduser("~/Applications/AgentWidget.app/Contents/Helpers/MuseLogin.app/Contents/MacOS/MuseLogin")
    if not os.path.exists(helper):
        return
    try:
        r = subprocess.run([helper, "--trae", "--refresh"], capture_output=True, timeout=25)
        log("trae: helper refresh rc=", r.returncode)
    except Exception as e:
        log("trae: helper refresh err", e)


# ---------------- 多账号统一拉取（所有 17 家通用） ----------------

def claude_token_for_dir(config_dir):
    """按官方 CLAUDE_CONFIG_DIR 规则读取对应账号的 macOS 钥匙串（哈希后缀）或 .credentials.json。"""
    if not config_dir:
        return claude_token()
    real = os.path.realpath(os.path.expanduser(config_dir))
    h = hashlib.sha256(real.encode("utf-8")).hexdigest()[:8]
    for svc in (f"Claude Code-credentials-{h}",):
        try:
            out = subprocess.run(["security", "find-generic-password", "-s", svc, "-w"],
                                 capture_output=True, text=True, timeout=8)
            if out.returncode == 0:
                tok = (json.loads(out.stdout).get("claudeAiOauth") or {}).get("accessToken")
                if tok:
                    return tok
        except Exception:
            pass
    for rel in (".credentials.json", "credentials.json"):
        p = os.path.join(real, rel)
        if os.path.exists(p):
            try:
                tok = (json.load(open(p)).get("claudeAiOauth") or {}).get("accessToken")
                if tok:
                    return tok
            except Exception:
                pass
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


def _fetch_claude_acc(acc, state):
    aid = acc["id"]
    skey = "acc_" + aid
    if claude_schedule.is_limited(state, skey, time.time()):
        return
    tok = claude_token_for_dir(acc.get("config_dir"))
    if not tok:
        return
    req = urllib.request.Request("https://api.anthropic.com/api/oauth/usage", headers={
        "Authorization": f"Bearer {tok}",
        "anthropic-beta": "oauth-2025-04-20",
        "User-Agent": "agent-widget",
    })
    del tok
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            data = json.load(r)
    except Exception as e:
        log("acc claude:", aid, e)
        if isinstance(e, urllib.error.HTTPError) and e.code == 429:
            claude_schedule.record_limited(state, skey, time.time())
        return
    claude_schedule.record_answered(state, skey)
    def win(w):
        if not isinstance(w, dict) or w.get("utilization") is None:
            return None
        return {"used_percentage": float(w["utilization"]), "resets_at": iso_to_epoch(w.get("resets_at"))}
    five, seven = win(data.get("five_hour")), win(data.get("seven_day"))
    if five is None and seven is None:
        return
    save_acc_data(aid, {
        "updated": time.time(), "source": "api", "label": acc.get("label") or aid,
        "five_hour": five, "seven_day": seven,
    })
    log("acc claude ok:", aid, five, seven)


def _fetch_codex_acc(acc):
    aid = acc["id"]
    cdir = os.path.expanduser(str(acc.get("config_dir") or ""))
    if not cdir:
        return
    auth = None
    p = os.path.join(cdir, "auth.json")
    if os.path.exists(p):
        try:
            auth = _codex_from_blob(json.load(open(p)))
        except Exception:
            pass
    if not auth:
        return
    tok, account = auth
    headers = {"Authorization": f"Bearer {tok}", "User-Agent": "codex-cli", "Accept": "application/json"}
    if account:
        headers["ChatGPT-Account-Id"] = account
    del tok
    try:
        with urllib.request.urlopen(urllib.request.Request("https://chatgpt.com/backend-api/wham/usage", headers=headers), timeout=10) as r:
            data = json.load(r)
    except Exception as e:
        log("acc codex:", aid, e)
        return
    windows = parse_codex(data)
    if windows:
        save_acc_data(aid, {"updated": time.time(), "source": "api", "label": acc.get("label") or aid, "plan": data.get("plan_type"), **windows})
        log("acc codex ok:", aid, windows)


def parse_agy_usage(data):
    """解析 agy usage --json 输出的 groups[].buckets[] 到标准 quota 字典。"""
    if not isinstance(data, dict):
        return None
    cmd_d = data.get("command") if isinstance(data.get("command"), dict) else {}
    inner = cmd_d.get("data") if isinstance(cmd_d.get("data"), dict) else data
    groups = inner.get("groups")
    if not isinstance(groups, list):
        return None
    quota = {}
    for g in groups:
        if not isinstance(g, dict):
            continue
        for b in (g.get("buckets") or []):
            if not isinstance(b, dict):
                continue
            bid = str(b.get("id") or "").strip()
            rf = _num_any(b.get("remaining_fraction"))
            if not bid or rf is None:
                continue
            rt = b.get("reset_time")
            quota[bid] = {
                "remaining_fraction": max(0.0, min(1.0, rf)),
                "reset_time": rt,
                "reset_epoch": iso_to_epoch(rt) if isinstance(rt, str) else _epoch_any(rt),
            }
    if not quota:
        return None
    return {"updated": time.time(), "source": "agy", "quota": quota}


def _fetch_agy_acc(acc):
    aid = acc["id"]
    cdir = os.path.expanduser(str(acc.get("config_dir") or ""))
    if not cdir or not os.path.isdir(cdir):
        return
    agy_bin = None
    for cand in (os.path.expanduser("~/.local/bin/agy"), "/opt/homebrew/bin/agy", "/usr/local/bin/agy"):
        if os.path.exists(cand):
            agy_bin = cand
            break
    if not agy_bin:
        return
    env = os.environ.copy()
    env["HOME"] = os.path.realpath(cdir)
    try:
        r = subprocess.run([agy_bin, "usage", "--json"], capture_output=True, text=True, env=env, timeout=20)
        if r.returncode != 0:
            log("acc agy rc:", aid, r.returncode)
            return
        raw = (r.stdout or "").strip()
        s = raw.find("{")
        if s == -1:
            return
        parsed = parse_agy_usage(json.loads(raw[s:]))
        if parsed:
            parsed["label"] = acc.get("label") or aid
            save_acc_data(aid, parsed)
            log("acc agy ok:", aid, list(parsed["quota"].keys()))
    except Exception as e:
        log("acc agy:", aid, e)


def _fetch_web_acc(acc):
    aid = acc["id"]
    prov = acc["provider"]
    uuid_s = str(acc.get("store_uuid") or "").strip()

    # 1. Muse / Cursor 优先直连钥匙串中的每账号凭据
    if prov == "muse":
        tok = _keychain_get(f"AgentWidget-Muse-{aid}", "access_token")
        if tok:
            try:
                data = _http_json("https://hatch-api.meta.ai/hatch/subscription", headers={
                    "Authorization": f"Bearer {tok}", "Accept": "application/json", "User-Agent": "EndoForMacOS/16.1"
                })
                parsed = parse_muse(data)
                if parsed:
                    parsed["label"] = acc.get("label") or aid
                    save_acc_data(aid, parsed)
                    return
            except Exception as e:
                log("acc muse api:", aid, e)
    elif prov == "cursor":
        ck = _keychain_get(f"AgentWidget-Cursor-{aid}", "session_token")
        if ck:
            try:
                data = _http_json("https://cursor.com/api/usage-summary", headers={
                    "Cookie": f"WorkosCursorSessionToken={ck}",
                    "Accept": "application/json",
                    "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15",
                    "Origin": "https://cursor.com",
                    "Referer": "https://cursor.com/dashboard?tab=billing",
                })
                parsed = parse_cursor_summary(data)
                if parsed:
                    parsed["label"] = acc.get("label") or aid
                    save_acc_data(aid, parsed)
                    return
            except Exception as e:
                log("acc cursor api:", aid, e)

    # 2. 兜底：若该账号已登录网页，走独立隔离沙盒静默刷新
    st_path = os.path.join(ACC_DIR, f"{aid}_web_state.json")
    try:
        ws = json.load(open(st_path))
    except Exception:
        ws = {}
    if not isinstance(ws, dict) or ws.get("logged_in") is not True:
        return
    helper = os.path.expanduser("~/Applications/AgentWidget.app/Contents/Helpers/MuseLogin.app/Contents/MacOS/MuseLogin")
    if not os.path.exists(helper):
        return
    flag_map = {"muse": None, "cursor": "--cursor", "windsurf": "--windsurf", "trae": "--trae", "grokbot": "--grokbot", "workbuddy": "--workbuddy"}
    cmd = [helper, "--refresh", "--account", aid]
    if flag_map.get(prov):
        cmd.append(flag_map[prov])
    if uuid_s:
        cmd += ["--store-uuid", uuid_s]
    try:
        subprocess.run(cmd, capture_output=True, timeout=25)
    except Exception as e:
        log("acc web refresh:", aid, e)


def _fetch_key_acc(acc):
    aid = acc["id"]
    prov = acc["provider"]
    key = str(acc.get("api_key") or "").strip()
    if not key:
        return
    region = str(acc.get("region") or "cn").lower()
    budget = _num_any(acc.get("budget"))
    parsed = None
    try:
        if prov == "kimi":
            if key.startswith("sk-kimi-"):
                data = _http_json("https://api.kimi.com/coding/v1/usages", headers={
                    "Authorization": f"Bearer {key}", "Accept": "application/json", "User-Agent": "claude-code/2.1.0"
                })
                parsed = parse_kimi_coding(data)
            else:
                hosts = ["https://api.moonshot.ai", "https://api.moonshot.cn"] if region == "intl" else ["https://api.moonshot.cn", "https://api.moonshot.ai"]
                for b in hosts:
                    try:
                        parsed = parse_kimi_balance(_http_json(b + "/v1/users/me/balance", headers={"Authorization": f"Bearer {key}"}), budget)
                        if parsed:
                            break
                    except Exception:
                        pass
        elif prov == "minimax":
            hosts = ["https://api.minimax.io", "https://api.minimaxi.com"] if region == "intl" else ["https://api.minimaxi.com", "https://api.minimax.io"]
            for b in hosts:
                try:
                    parsed = parse_minimax(_http_json(b + "/v1/api/openplatform/coding_plan/remains", headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"}))
                    if parsed:
                        break
                except Exception:
                    pass
        elif prov == "glm":
            hosts = ["https://api.z.ai", "https://open.bigmodel.cn"] if region == "intl" else ["https://open.bigmodel.cn", "https://api.z.ai"]
            for b in hosts:
                for av in (key, f"Bearer {key}"):
                    try:
                        parsed = parse_glm(_http_json(b + "/api/monitor/usage/quota/limit", headers={"Authorization": av, "Accept": "application/json"}))
                        if parsed:
                            break
                    except Exception:
                        pass
                if parsed:
                    break
        elif prov == "deepseek":
            parsed = parse_deepseek(_http_json("https://api.deepseek.com/user/balance", headers={"Authorization": f"Bearer {key}"}), budget)
        elif prov == "siliconflow":
            base = "https://api.siliconflow.com" if region in ("intl", "global", "com") else "https://api.siliconflow.cn"
            parsed = parse_siliconflow(_http_json(base + "/v1/user/info", headers={"Authorization": f"Bearer {key}"}), budget, region)
        elif prov == "copilot":
            parsed = parse_copilot(_http_json("https://api.github.com/copilot_internal/user", headers={
                "Authorization": f"Bearer {key}", "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28"
            }))
        elif prov == "openrouter":
            parsed = parse_openrouter(_http_json("https://openrouter.ai/api/v1/credits", headers={"Authorization": f"Bearer {key}"}))
    except Exception as e:
        log("acc key:", aid, prov, e)
    del key
    if parsed:
        parsed["label"] = acc.get("label") or aid
        save_acc_data(aid, parsed)
        log("acc key ok:", aid, prov)


def _fetch_account(acc, state):
    prov = acc["provider"]
    if prov == "claude":
        _fetch_claude_acc(acc, state)
    elif prov == "codex":
        _fetch_codex_acc(acc)
    elif prov in ("gemini", "agy"):
        _fetch_agy_acc(acc)
    elif acc.get("kind") == "web" or prov in ("muse", "cursor", "windsurf", "trae", "grokbot", "workbuddy"):
        _fetch_web_acc(acc)
    else:
        _fetch_key_acc(acc)


def _ask_claude(state, opened):
    now = time.time()
    if now >= state.get("claude_next", 0) and claude_schedule.should_ask(
            state, load("claude.json").get("updated"), now, opened):
        claude_schedule.record_ask(state, now)
        save(STATE, state)   # 先记再查：查到一半被关掉，这次也不会白记，不然下一分钟又会查
        fetch_claude(state)


def _guard(who, fetch, *args):
    """一家出了没料到的错，只影响它自己，后面的照常查。"""
    try:
        fetch(*args)
    except Exception as e:
        log(f"{who}: {type(e).__name__} {e}")
        log_error(who, e)


def _fetch_if_due(state, key, who, interval, fetch, *args):
    if due(state, key, interval):
        state[key + "_last"] = time.time()
        _guard(who, fetch, *args)
        save(STATE, state)   # 查完一家存一次，中途被关掉也不会从头再来


def main(opened=False):
    """opened：用户刚点开灵动岛或菜单栏，或者点了"立即刷新"。只影响 Claude，其他家照旧按时间查。"""
    state = load(STATE)
    _guard("claude", _ask_claude, state, opened)
    save(STATE, state)
    for key, interval, fetch in (
        ("gemini", GEMINI_INTERVAL, fetch_gemini),
        ("codex", CODEX_INTERVAL, fetch_codex),
        ("muse", MUSE_INTERVAL, fetch_muse),
        ("kimi", EXTRA_INTERVAL, fetch_kimi),
        ("minimax", EXTRA_INTERVAL, fetch_minimax),
        ("glm", EXTRA_INTERVAL, fetch_glm),
        ("deepseek", EXTRA_INTERVAL, fetch_deepseek),
        ("copilot", EXTRA_INTERVAL, fetch_copilot),
        ("openrouter", EXTRA_INTERVAL, fetch_openrouter),
        ("workbuddy", EXTRA_INTERVAL, fetch_workbuddy),
        ("grokbot", EXTRA_INTERVAL, fetch_grokbot),
        ("cursor", EXTRA_INTERVAL, fetch_cursor),
        ("siliconflow", EXTRA_INTERVAL, fetch_siliconflow),
        ("windsurf", EXTRA_INTERVAL, fetch_windsurf),
        ("trae", EXTRA_INTERVAL, fetch_trae),
        ("geminiapp", GEMINIAPP_INTERVAL, fetch_geminiapp),
    ):
        _fetch_if_due(state, key, key, interval, fetch, state)
    for acc in load_accounts():
        # 日志里只写是哪一家的附加账号，不写账号名
        _fetch_if_due(state, f"acc_{acc['id']}", f"acc_{acc['provider']}", EXTRA_INTERVAL, _fetch_account, acc, state)
    _guard("analyzer", _build_insights)
    sync_icloud()


def _build_insights():
    import analyzer
    analyzer.build_insights()


if __name__ == "__main__":
    if "--force" in sys.argv:
        s = load(STATE)
        for k in list(s.keys()):
            if k.endswith("_last") or k.endswith("_next"):
                s.pop(k, None)
        save(STATE, s)
    main(opened="--force" in sys.argv or "--opened" in sys.argv)
