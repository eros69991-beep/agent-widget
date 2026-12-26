#!/usr/bin/env python3
"""本地额度消耗分析与省额建议汇总入口（纯本机运行，不读取也不上传对话正文，只统计数值字段）。

数据来源：
  1. ~/.agent-widget/{claude,gemini,codex,muse}.json  -> 实时余量、精确重置时间、官方 7 天端别细分
  2. ~/.agent-widget/history.json                     -> 每次查询的余量快照（计算近期消耗速率）
  3. ~/.claude/projects/*/*.jsonl                     -> Claude Code 近 7 天真实模型/缓存/思考/项目占比
  4. ~/Library/Group Containers/Q6L2SF6YDW.com.anthropic.aibo.macOS.v2/.../aibo-threads/*.json
                                                      -> Claude Duet 近 7 天本机活跃统计
  5. ~/.gemini/antigravity/brain/*/.system_generated/logs/transcript.jsonl
                                                      -> Antigravity 近 7 天 Gemini vs 3P 模型与 Token 拆分
  6. ~/Library/Caches/com.meta.endo/HatchEmbedDurableCache/*.json
                                                      -> Muse 近 7 天本机活跃统计
  7. ~/.codex/sessions/**/*.jsonl                     -> Codex 近 7 天会话统计（若存在）

输出：~/.agent-widget/insights.json（同时随 common.sync_icloud() 同步给手机端）
"""
import json, os, time

from analyzer_accounts import attach_multi_account_summary
from analyzer_logs import (
    analyze_antigravity_logs,
    analyze_claude_logs,
    analyze_duet_logs,
    analyze_muse_logs,
)
from analyzer_metrics import (
    ONE_DAY,
    SEVEN_DAYS,
    _iso_to_epoch,
    _num,
    _q_bucket,
    _win_pct,
    recent_drop,
    record_history,
)
from analyzer_tips import build_tips, pick_backup_provider
from common import load, loc, save


def _muse_auth_configured():
    ws = load("muse_web_state.json")
    if isinstance(ws, dict) and ws.get("logged_in") is True:
        return True
    if (os.environ.get("MUSE_ACCESS_TOKEN") or "").strip():
        return True
    cfg = load("muse_auth.json")
    if not isinstance(cfg, dict):
        return False
    return bool((cfg.get("access_token") or cfg.get("abra_access_token") or cfg.get("token") or cfg.get("cookie") or "").strip())


def _claude_surface_rows(claude_d):
    """提取 Anthropic 官方 /api/oauth/usage 返回的 seven_day_breakdown。"""
    bd = claude_d.get("seven_day_breakdown")
    if not isinstance(bd, dict) or not isinstance(bd.get("rows"), list):
        return [], 0, 0
    labels = {
        "claude_code": "Claude Code",
        "chat": loc("对话 / Duet", "Chat / Duet"),
        "cowork": "Cowork",
        "other": loc("其他", "Other"),
    }
    rows = []
    chat_share = 0
    chat_of_limit = 0
    for r in bd["rows"]:
        if not isinstance(r, dict):
            continue
        k = str(r.get("key") or "").lower()
        pct = int(round(_num(r.get("percent")) or 0))
        pol = int(round(_num(r.get("percent_of_limit")) or 0))
        if k == "chat":
            chat_share, chat_of_limit = pct, pol
        if pct <= 0 and pol <= 0:
            continue
        lbl = labels.get(k) or str(r.get("display_name") or k)
        rows.append({"label": lbl, "pct": pct, "detail": loc(f"占周额 {pol}%", f"{pol}% of weekly")})
    rows.sort(key=lambda x: -x["pct"])
    return rows, chat_share, chat_of_limit


def _duet_headline(duet_api):
    if not isinstance(duet_api, dict):
        return ""
    hl = duet_api.get("headline")
    if isinstance(hl, str):
        return hl.strip()
    if isinstance(hl, dict):
        for k in ("text", "title", "label", "summary"):
            if isinstance(hl.get(k), str) and hl[k].strip():
                return hl[k].strip()
    return ""


# ---------------- 汇总生成 insights.json ----------------

def build_insights():
    claude_d = load("claude.json")
    gemini_d = load("gemini.json")
    codex_d = load("codex.json")
    muse_d = load("muse.json")
    kimi_d = load("kimi.json")
    minimax_d = load("minimax.json")
    glm_d = load("glm.json")
    deepseek_d = load("deepseek.json")
    copilot_d = load("copilot.json")
    openrouter_d = load("openrouter.json")
    workbuddy_d = load("workbuddy.json")
    grokbot_d = load("grokbot.json")
    geminiapp_d = load("geminiapp.json")
    cursor_d = load("cursor.json")
    windsurf_d = load("windsurf.json")
    trae_d = load("trae.json")
    siliconflow_d = load("siliconflow.json")
    pts = record_history(claude_d, gemini_d, codex_d, muse_d)

    claude_stats = analyze_claude_logs()
    duet_stats = analyze_duet_logs()
    ag_stats = analyze_antigravity_logs()
    muse_stats = analyze_muse_logs()
    muse_auth_ok = _muse_auth_configured()

    # 提取当前各家 5h / 周余量与重置时间戳
    now = time.time()

    c5_p, c5_r = _win_pct(claude_d.get("five_hour"), claude_d.get("updated"), now)
    c7_p, c7_r = _win_pct(claude_d.get("seven_day"), claude_d.get("updated"), now)

    q = gemini_d.get("quota") or {}
    g5_p, g5_r = _q_bucket(q, "gemini", ("5h", "five"))
    gw_p, gw_r = _q_bucket(q, "gemini", ("week", "7d"))
    a5_p, a5_r = _q_bucket(q, "3p", ("5h", "five"))
    aw_p, aw_r = _q_bucket(q, "3p", ("week", "7d"))

    x5_p, x5_r = _win_pct(codex_d.get("five_hour"), codex_d.get("updated"), now)
    xw_p, xw_r = _win_pct(codex_d.get("weekly"), codex_d.get("updated"), now)

    mu_u = muse_d.get("usage") if isinstance(muse_d.get("usage"), dict) else {}
    mu_state = str(mu_u.get("state") or "").upper()
    m_p, m_r = _win_pct(mu_u, muse_d.get("updated"), now)
    if mu_state == "UNLIMITED" and m_p is None:
        m_p = 100.0

    # 扩展国产与海外模型余量提取。有重置时间却没有余量，是过期太久不知道，这时不能退回旧的 remaining_pct
    k5_p, k5_r = _win_pct(kimi_d.get("five_hour"), kimi_d.get("updated"), now)
    kw_p, kw_r = _win_pct(kimi_d.get("weekly"), kimi_d.get("updated"), now)
    if k5_p is None and kw_p is None and k5_r is None and kw_r is None:
        k5_p = _num(kimi_d.get("remaining_pct"))

    mm5_p, mm5_r = _win_pct(minimax_d.get("five_hour"), minimax_d.get("updated"), now)
    mmw_p, mmw_r = _win_pct(minimax_d.get("weekly"), minimax_d.get("updated"), now)

    gl5_p, gl5_r = _win_pct(glm_d.get("five_hour"), glm_d.get("updated"), now)
    gl2_p, gl2_r = _win_pct(glm_d.get("secondary"), glm_d.get("updated"), now)

    ds_p = _num(deepseek_d.get("remaining_pct"))

    cp_p, cp_r = _win_pct(copilot_d.get("premium"), copilot_d.get("updated"), now)
    cpc_p, cpc_r = _win_pct(copilot_d.get("chat"), copilot_d.get("updated"), now)
    if cp_p is None and cp_r is None:
        cp_p, cp_r = cpc_p, cpc_r

    or_p = _num(openrouter_d.get("remaining_pct"))

    wb_p = _num(workbuddy_d.get("remaining_pct"))
    wb_r = _num(workbuddy_d.get("resets_at"))

    gb_p, gb_r = _win_pct(grokbot_d.get("weekly"), grokbot_d.get("updated"), now)
    if gb_p is None and gb_r is None:
        gb_p = _num(grokbot_d.get("remaining_pct"))
        gb_r = _num(grokbot_d.get("resets_at"))

    ga5_p, ga5_r = _win_pct(geminiapp_d.get("five_hour"), geminiapp_d.get("updated"), now)
    gaw_p, gaw_r = _win_pct(geminiapp_d.get("weekly"), geminiapp_d.get("updated"), now)

    cur_p, cur_r = _win_pct(cursor_d.get("monthly"), cursor_d.get("updated"), now)
    if cur_p is None and cur_r is None:
        cur_p = _num(cursor_d.get("remaining_pct"))
        cur_r = _num(cursor_d.get("resets_at"))

    ws_d_p, ws_d_r = _win_pct(windsurf_d.get("daily"), windsurf_d.get("updated"), now)
    ws_w_p, ws_w_r = _win_pct(windsurf_d.get("weekly"), windsurf_d.get("updated"), now)
    if ws_d_p is None and ws_w_p is None and ws_d_r is None and ws_w_r is None:
        ws_d_p = _num(windsurf_d.get("remaining_pct"))
        ws_d_r = _num(windsurf_d.get("resets_at"))

    tr_p, tr_r = _win_pct(trae_d.get("monthly"), trae_d.get("updated"), now)
    if tr_p is None and tr_r is None:
        tr_p = _num(trae_d.get("remaining_pct"))
        tr_r = _num(trae_d.get("resets_at"))

    sf_p = _num(siliconflow_d.get("remaining_pct"))

    rem_5h = {
        "claude": c5_p, "gemini": g5_p, "ag3p": a5_p, "codex": x5_p, "muse": m_p,
        "kimi": k5_p if k5_p is not None else kw_p,
        "minimax": mm5_p, "glm": gl5_p, "deepseek": ds_p, "siliconflow": sf_p,
        "copilot": cp_p, "openrouter": or_p, "workbuddy": wb_p, "grokbot": gb_p,
        "geminiapp": ga5_p if ga5_p is not None else gaw_p,
        "cursor": cur_p, "windsurf": ws_d_p if ws_d_p is not None else ws_w_p, "trae": tr_p,
    }

    surfaces, chat_share, chat_of_limit = _claude_surface_rows(claude_d)
    duet_api = claude_d.get("duet") if isinstance(claude_d.get("duet"), dict) else {}
    duet_info = {
        "installed": duet_stats["installed"],
        "state": str(duet_api.get("state") or "off"),
        "headline": _duet_headline(duet_api),
        "turns_7d": duet_stats["turns_7d"],
        "turns_24h": duet_stats["turns_24h"],
        "threads_7d": duet_stats["threads_7d"],
    }

    def _pack(key, stats, p5, pw, rw, active_model, extra=None):
        drop_1h = recent_drop(pts, key, 3600)
        drop_24h = recent_drop(pts, key, ONE_DAY)
        out_obj = {
            "active_model": active_model or "",
            "drop_1h": drop_1h,
            "drop_24h": drop_24h,
            "turns_7d": stats["turns_7d"] if stats else 0,
            "breakdown": stats["breakdown"] if stats else [],
            "models": stats["models"] if stats else [],
            "projects": stats["projects"] if stats else [],
            "tips": build_tips(key, p5, pw, rw, stats, drop_1h, rem_5h, extra=extra),
        }
        return out_obj

    claude_pack = _pack("claude", claude_stats, c5_p, c7_p, c7_r, claude_d.get("model"),
                        extra={"chat_share": chat_share, "chat_of_limit": chat_of_limit})
    claude_pack["surfaces"] = surfaces
    claude_pack["duet"] = duet_info

    muse_model = muse_d.get("tier") or (loc("本地缓存", "Local cache") if muse_stats["turns_7d"] > 0 else (loc("待同步", "Syncing") if muse_auth_ok else loc("未登录", "Not signed in")))
    muse_pack = _pack(
        "muse",
        {"turns_7d": muse_stats["turns_7d"], "breakdown": muse_stats["breakdown"], "models": [], "projects": []},
        m_p, m_p, m_r, muse_model,
        extra={"auth_configured": muse_auth_ok, "usage_state": mu_state},
    )
    muse_pack["installed"] = muse_stats["installed"]
    muse_pack["turns_24h"] = muse_stats["turns_24h"]
    muse_pack["user_msgs_7d"] = muse_stats["user_msgs_7d"]
    muse_pack["auth_configured"] = muse_auth_ok
    muse_pack["usage_state"] = mu_state
    muse_pack["quota_status"] = str(mu_u.get("quota_status") or "")
    muse_pack["usage_footer"] = str(mu_u.get("footer") or muse_d.get("status_subtitle") or "")

    def _bal_breakdown(d, pairs):
        items = []
        tot = sum(max(0.0, _num(d.get(k)) or 0.0) for k, _ in pairs)
        if tot <= 0:
            return []
        cur = "¥" if str(d.get("currency") or "CNY").upper() == "CNY" else "$"
        for k, lbl in pairs:
            v = max(0.0, _num(d.get(k)) or 0.0)
            if v > 0:
                items.append({"label": lbl, "pct": round(v / tot * 100), "detail": f"{cur}{v:.2f}"})
        items.sort(key=lambda x: -x["pct"])
        return items

    kimi_bd = _bal_breakdown(kimi_d, [("cash_balance", loc("现金余额", "Cash balance")), ("voucher_balance", loc("代金券余额", "Voucher balance"))]) if kimi_d.get("mode") == "balance" else []
    ds_bd = _bal_breakdown(deepseek_d, [("topped_up_balance", loc("充值余额", "Paid balance")), ("granted_balance", loc("赠送余额", "Granted balance"))])
    sf_bd = _bal_breakdown(siliconflow_d, [("charge_balance", loc("充值余额", "Paid balance")), ("gift_balance", loc("赠送余额", "Granted balance"))])
    or_bd = []
    if _num(openrouter_d.get("total_credits")) and _num(openrouter_d.get("total_credits")) > 0:
        tot_c = _num(openrouter_d.get("total_credits"))
        rem_c = _num(openrouter_d.get("balance")) or 0.0
        used_c = _num(openrouter_d.get("total_usage")) or 0.0
        or_bd = [
            {"label": loc("剩余额度", "Remaining"), "pct": round(rem_c / tot_c * 100), "detail": f"${rem_c:.2f}"},
            {"label": loc("累计已用", "Used so far"), "pct": round(used_c / tot_c * 100), "detail": f"${used_c:.2f}"},
        ]

    wb_ws = load("workbuddy_web_state.json")
    wb_authed = isinstance(wb_ws, dict) and wb_ws.get("logged_in") is True
    wb_pack = _pack("workbuddy", None, wb_p, wb_p, wb_r, workbuddy_d.get("plan") or (loc("已登录", "Signed in") if wb_authed else loc("未登录", "Not signed in")))
    wb_pack["auth_configured"] = wb_authed
    wb_pack["usage_footer"] = str(workbuddy_d.get("subtitle") or "")

    gb_ws = load("grokbot_web_state.json")
    gb_authed = isinstance(gb_ws, dict) and gb_ws.get("logged_in") is True
    gb_pack = _pack("grokbot", None, gb_p, gb_p, gb_r, grokbot_d.get("plan") or (loc("已登录", "Signed in") if gb_authed else loc("未登录", "Not signed in")))
    gb_pack["auth_configured"] = gb_authed
    gb_pack["usage_footer"] = str(grokbot_d.get("subtitle") or "")

    ga_ws = load("geminiapp_web_state.json")
    ga_authed = isinstance(ga_ws, dict) and ga_ws.get("logged_in") is True
    ga_pack = _pack("geminiapp", None, ga5_p, gaw_p, gaw_r, geminiapp_d.get("plan") or (loc("已登录", "Signed in") if ga_authed else loc("未登录", "Not signed in")))
    ga_pack["auth_configured"] = ga_authed

    cur_ws = load("cursor_web_state.json")
    cur_authed = isinstance(cur_ws, dict) and cur_ws.get("logged_in") is True
    cur_bd = []
    cur_m = cursor_d.get("monthly") if isinstance(cursor_d.get("monthly"), dict) else {}
    cur_auto = _num(cur_m.get("auto_pct"))
    cur_api = _num(cur_m.get("api_pct"))
    if (cur_auto or 0) > 0 or (cur_api or 0) > 0:
        tot_p = max(0.01, (cur_auto or 0) + (cur_api or 0))
        if (cur_auto or 0) > 0:
            cur_bd.append({"label": loc("Auto 模型池", "Auto models"), "pct": round(cur_auto / tot_p * 100), "detail": loc(f"已用 {cur_auto:.0f}%", f"{cur_auto:.0f}% used")})
        if (cur_api or 0) > 0:
            cur_bd.append({"label": loc("指定 API 模型", "Named API models"), "pct": round(cur_api / tot_p * 100), "detail": loc(f"已用 {cur_api:.0f}%", f"{cur_api:.0f}% used")})
        cur_bd.sort(key=lambda x: -x["pct"])
    elif _num(cur_m.get("limit_usd")) and _num(cur_m.get("limit_usd")) > 0:
        lim_u = _num(cur_m.get("limit_usd"))
        used_u = _num(cur_m.get("used_usd")) or 0.0
        rem_u = _num(cur_m.get("remaining_usd")) if _num(cur_m.get("remaining_usd")) is not None else max(0.0, lim_u - used_u)
        cur_bd = [
            {"label": loc("套餐剩余", "Plan left"), "pct": round(rem_u / lim_u * 100), "detail": f"${rem_u:.2f}"},
            {"label": loc("套餐已用", "Plan used"), "pct": round(used_u / lim_u * 100), "detail": f"${used_u:.2f}"},
        ]
    cur_pack = _pack(
        "cursor",
        {"turns_7d": 0, "breakdown": cur_bd, "models": [], "projects": []} if cur_bd else None,
        cur_p, cur_p, cur_r,
        cursor_d.get("plan") or (loc("已登录", "Signed in") if cur_authed else loc("未登录", "Not signed in")),
    )
    cur_pack["auth_configured"] = cur_authed
    cur_od = cursor_d.get("on_demand") if isinstance(cursor_d.get("on_demand"), dict) else {}
    if cur_od.get("enabled") and _num(cur_od.get("used_usd")) is not None:
        od_u = _num(cur_od.get("used_usd"))
        od_l = _num(cur_od.get("limit_usd"))
        cur_pack["usage_footer"] = loc(f"On-Demand 已用 ${od_u:.2f}", f"On-Demand: ${od_u:.2f} used") + (f" / ${od_l:.0f}" if od_l else "")
    else:
        cur_pack["usage_footer"] = ""

    ws_st = load("windsurf_web_state.json")
    ws_authed = isinstance(ws_st, dict) and ws_st.get("logged_in") is True
    ws_pack = _pack("windsurf", None, ws_d_p if ws_d_p is not None else ws_w_p, ws_w_p, ws_w_r or ws_d_r,
                    windsurf_d.get("plan") or (loc("已登录", "Signed in") if ws_authed else loc("未登录", "Not signed in")))
    ws_pack["auth_configured"] = ws_authed
    ws_pack["usage_footer"] = str(windsurf_d.get("subtitle") or "")

    tr_st = load("trae_web_state.json")
    tr_authed = isinstance(tr_st, dict) and tr_st.get("logged_in") is True
    tr_pack = _pack("trae", None, tr_p, tr_p, tr_r, trae_d.get("plan") or (loc("已登录", "Signed in") if tr_authed else loc("未登录", "Not signed in")))
    tr_pack["auth_configured"] = tr_authed
    tr_pack["usage_footer"] = str(trae_d.get("subtitle") or "")

    result = {
        "updated": round(now, 1),
        "providers": {
            "claude": claude_pack,
            "gemini": _pack("gemini", ag_stats.get("gemini"), g5_p, gw_p, gw_r, gemini_d.get("model") if "gemini" in str(gemini_d.get("model") or "").lower() else ""),
            "ag3p":   _pack("ag3p",   ag_stats.get("ag3p"),   a5_p, aw_p, aw_r, gemini_d.get("model") if "gemini" not in str(gemini_d.get("model") or "").lower() else ""),
            "codex":  _pack("codex",  None,                   x5_p, xw_p, xw_r, codex_d.get("plan")),
            "muse":   muse_pack,
            "kimi":   _pack("kimi",   {"turns_7d": 0, "breakdown": kimi_bd, "models": [], "projects": []} if kimi_bd else None, k5_p, kw_p, kw_r, kimi_d.get("plan")),
            "minimax": _pack("minimax", None,                 mm5_p, mmw_p, mmw_r, minimax_d.get("model")),
            "glm":    _pack("glm",    None,                   gl5_p, gl2_p, gl2_r, glm_d.get("plan")),
            "deepseek": _pack("deepseek", {"turns_7d": 0, "breakdown": ds_bd, "models": [], "projects": []} if ds_bd else None, ds_p, ds_p, None, "DeepSeek API"),
            "siliconflow": _pack("siliconflow", {"turns_7d": 0, "breakdown": sf_bd, "models": [], "projects": []} if sf_bd else None, sf_p, sf_p, None, loc("硅基流动", "SiliconFlow")),
            "workbuddy": wb_pack,
            "grokbot": gb_pack,
            "geminiapp": ga_pack,
            "cursor": cur_pack,
            "windsurf": ws_pack,
            "trae": tr_pack,
            "copilot": _pack("copilot", None,                 cp_p, cpc_p, cp_r, copilot_d.get("plan")),
            "openrouter": _pack("openrouter", {"turns_7d": 0, "breakdown": or_bd, "models": [], "projects": []} if or_bd else None, or_p, or_p, None, "OpenRouter"),
        },
    }

    primary_raw = {
        "claude": claude_d, "gemini": gemini_d, "ag3p": gemini_d, "codex": codex_d, "muse": muse_d, "cursor": cursor_d,
        "windsurf": windsurf_d, "trae": trae_d, "grokbot": grokbot_d, "workbuddy": workbuddy_d,
        "kimi": kimi_d, "minimax": minimax_d, "glm": glm_d, "deepseek": deepseek_d,
        "siliconflow": siliconflow_d, "copilot": copilot_d, "openrouter": openrouter_d,
    }
    attach_multi_account_summary(result, primary_raw, now)

    save("insights.json", result)
    return result


if __name__ == "__main__":
    res = build_insights()
    print(json.dumps(res, ensure_ascii=False, indent=2))
