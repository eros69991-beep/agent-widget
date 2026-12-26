"""填 API Key 查的几家：Kimi、MiniMax、GLM、DeepSeek、OpenRouter、硅基流动。"""
import os, re, time, urllib.error

from common import loc, save
from fetch_common import BACKOFF, UNREADABLE, _epoch_any, _http_json, _num_any, _p_cfg, failed, log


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
            failed(f"kimi: {kind}", UNREADABLE)
        except urllib.error.HTTPError as e:
            last_code = e.code
            failed(f"kimi: {kind}", e)
        except Exception as e:
            failed(f"kimi: {kind}", e)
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
            failed(f"minimax: {base}", UNREADABLE)
        except urllib.error.HTTPError as e:
            last_code = e.code
            failed(f"minimax: {base}", e)
        except Exception as e:
            failed(f"minimax: {base}", e)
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
                    failed(f"glm: {base}", UNREADABLE)
                except urllib.error.HTTPError as e:
                    last_code = e.code
                    failed(f"glm: {base}", e)
                except Exception as e:
                    failed(f"glm: {base}", e)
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
        failed("deepseek:", e)
        state["deepseek_next"] = time.time() + BACKOFF
        return
    except Exception as e:
        failed("deepseek:", e)
        return
    parsed = parse_deepseek(data, budget)
    if parsed:
        save("deepseek.json", parsed)
        log("deepseek: ok", parsed.get("currency"), parsed.get("balance"))
    else:
        failed("deepseek:", UNREADABLE)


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
        failed("openrouter:", e)
        state["openrouter_next"] = time.time() + BACKOFF
        return
    except Exception as e:
        failed("openrouter:", e)
        return
    parsed = parse_openrouter(data)
    if parsed:
        save("openrouter.json", parsed)
        log("openrouter: ok", parsed.get("balance"))
    else:
        failed("openrouter:", UNREADABLE)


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
        failed("siliconflow:", e)
        state["siliconflow_next"] = time.time() + BACKOFF
        return
    except Exception as e:
        failed("siliconflow:", e)
        return
    parsed = parse_siliconflow(data, budget, region)
    if parsed:
        save("siliconflow.json", parsed)
        log("siliconflow: ok", parsed.get("currency"), parsed.get("balance"))
    else:
        failed("siliconflow:", UNREADABLE)
