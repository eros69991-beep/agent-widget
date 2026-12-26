"""要登录网页或者用登录令牌查的几家：Muse、WorkBuddy、GrokBot、Gemini App、Cursor、Windsurf、Trae、GitHub Copilot。

  Muse  ：读取手动配置的 ~/.agent-widget/muse_auth.json（或环境变量 MUSE_ACCESS_TOKEN），
          查询 hatch-api.meta.ai/hatch/subscription。只读不写，令牌不落日志。
"""
import json, os, subprocess, sys, time, urllib.error, urllib.request

from common import load, loc, save
from fetch_common import BACKOFF, DEBUG, NO_WEB_DATA, UNREADABLE, _epoch_any, _http_json, _num_any, _p_cfg, failed, log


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
        failed("muse:", e)
        if e.code in (401, 403) and _muse_headless_refresh():
            log("muse: re-synced via helper after", e.code)
            return
        state["muse_next"] = time.time() + BACKOFF
        return
    except Exception as e:
        failed("muse:", e)
        return
    if DEBUG:
        save("muse_last_payload.json", data)
    parsed = parse_muse(data)
    if not parsed:
        log("muse: unexpected response keys", list(data) if isinstance(data, dict) else type(data))
        failed("muse:", UNREADABLE)
        return
    save("muse.json", parsed)
    log("muse: ok", parsed.get("tier"), parsed.get("usage"))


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
        failed("copilot:", e)
        state["copilot_next"] = time.time() + BACKOFF
        return
    except Exception as e:
        failed("copilot:", e)
        return
    parsed = parse_copilot(data)
    if parsed:
        save("copilot.json", parsed)
        log("copilot: ok", parsed.get("plan"))
    else:
        failed("copilot:", UNREADABLE)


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
        failed("workbuddy:", NO_WEB_DATA)   # 读到了的话数字会更新，就不会记
    except Exception as e:
        failed("workbuddy: helper", e)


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
            failed("grokbot: api", UNREADABLE)
        except urllib.error.HTTPError as e:
            failed("grokbot: api", e)
        except Exception as e:
            failed("grokbot: api", e)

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
        failed("grokbot:", NO_WEB_DATA)   # 读到了的话数字会更新，就不会记
    except Exception as e:
        failed("grokbot: helper", e)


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
        failed("geminiapp:", NO_WEB_DATA)   # 读到了的话数字会更新，就不会记
    except Exception as e:
        failed("geminiapp: helper", e)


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
            failed("cursor: api", UNREADABLE)
        except urllib.error.HTTPError as e:
            failed("cursor: api", e)
        except Exception as e:
            failed("cursor: api", e)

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
            failed("cursor: admin", UNREADABLE)
        except urllib.error.HTTPError as e:
            failed("cursor: admin", e)
            state["cursor_next"] = time.time() + BACKOFF
        except Exception as e:
            failed("cursor: admin", e)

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
        failed("cursor:", NO_WEB_DATA)   # 读到了的话数字会更新，就不会记
    except Exception as e:
        failed("cursor: helper", e)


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
        failed("windsurf:", NO_WEB_DATA)   # 读到了的话数字会更新，就不会记
    except Exception as e:
        failed("windsurf: helper", e)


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
        failed("trae:", NO_WEB_DATA)   # 读到了的话数字会更新，就不会记
    except Exception as e:
        failed("trae: helper", e)
