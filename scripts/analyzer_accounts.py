"""汇总各平台多账号余量明细、计算可用账号数并标出最优账号。"""
from analyzer_metrics import _num, _q_bucket, _win_pct
from common import load_acc_data, load_accounts, loc


def _fmt_money(v, cur):
    sym = "¥" if str(cur or "CNY").upper() == "CNY" else "$"
    return f"{sym}{v:.0f}" if v >= 100 else f"{sym}{v:.2f}"


def _acc_entry(prov, d, aid, label, now):
    if not isinstance(d, dict) or not d:
        return None
    p_pct, s_pct, p_lbl, s_lbl, v_txt, rst, plan = None, None, loc("额度", "Quota"), "", "", None, ""
    if prov == "claude":
        p_pct, rst = _win_pct(d.get("five_hour"), now)
        s_pct, rst2 = _win_pct(d.get("seven_day"), now)
        p_lbl, s_lbl = "5h", loc("7天", "7d")
        rst = rst or rst2
        plan = str(d.get("model") or "Claude")
    elif prov == "gemini":
        qd = d.get("quota") if isinstance(d.get("quota"), dict) else {}
        p_pct, rst = _q_bucket(qd, "gemini", ("5h", "five"))
        s_pct, rst2 = _q_bucket(qd, "gemini", ("week", "7d"))
        p_lbl, s_lbl = "5h", loc("周", "Week")
        rst = rst or rst2
        plan = "Antigravity"
    elif prov == "ag3p":
        qd = d.get("quota") if isinstance(d.get("quota"), dict) else {}
        p_pct, rst = _q_bucket(qd, "3p", ("5h", "five"))
        s_pct, rst2 = _q_bucket(qd, "3p", ("week", "7d"))
        p_lbl, s_lbl = "5h", loc("周", "Week")
        rst = rst or rst2
        plan = "AG Claude/GPT"
    elif prov == "codex":
        p_pct, rst = _win_pct(d.get("five_hour"), now)
        s_pct, rst2 = _win_pct(d.get("weekly"), now)
        p_lbl, s_lbl = "5h", loc("周", "Week")
        rst = rst or rst2
        plan = str(d.get("plan") or "Codex")
    elif prov == "muse":
        u = d.get("usage") if isinstance(d.get("usage"), dict) else {}
        p_pct, rst = _win_pct(u, now)
        if str(u.get("state") or "").upper() == "UNLIMITED":
            p_pct, v_txt = 100.0, loc("不限", "∞")
        p_lbl, plan = loc("额度", "Quota"), str(d.get("tier") or "Muse")
    elif prov == "cursor":
        p_pct, rst = _win_pct(d.get("monthly"), now)
        if p_pct is None:
            p_pct, rst = _num(d.get("remaining_pct")), _num(d.get("resets_at"))
        if d.get("is_unlimited") is True:
            p_pct, v_txt = 100.0, loc("不限", "∞")
        p_lbl, plan = loc("月额", "Monthly"), str(d.get("plan") or "Cursor")
    elif prov == "windsurf":
        p_pct, rst = _win_pct(d.get("daily"), now)
        s_pct, rst2 = _win_pct(d.get("weekly"), now)
        if p_pct is None and s_pct is None:
            p_pct, rst = _num(d.get("remaining_pct")), _num(d.get("resets_at"))
        p_lbl, s_lbl = loc("日额", "Daily"), (loc("周额", "Weekly") if s_pct is not None else "")
        rst = rst or rst2
        plan = str(d.get("plan") or "Windsurf")
    elif prov == "trae":
        p_pct, rst = _win_pct(d.get("monthly"), now)
        if p_pct is None:
            p_pct, rst = _num(d.get("remaining_pct")), _num(d.get("resets_at"))
        if _num(d.get("remaining_requests")) is not None:
            v_txt = loc(f"{int(round(_num(d.get('remaining_requests'))))}次", f"{int(round(_num(d.get('remaining_requests'))))} req")
        elif _num(d.get("balance")) is not None:
            v_txt = _fmt_money(_num(d.get("balance")), d.get("currency") or "USD")
        p_lbl, plan = loc("月额", "Monthly"), str(d.get("plan") or "Trae")
    elif prov == "grokbot":
        p_pct, rst = _win_pct(d.get("weekly"), now)
        if p_pct is None:
            p_pct, rst = _num(d.get("remaining_pct")), _num(d.get("resets_at"))
        if _num(d.get("balance")) is not None:
            v_txt = _fmt_money(_num(d.get("balance")), d.get("currency") or "USD")
        p_lbl, plan = loc("周池", "Weekly"), str(d.get("plan") or "GrokBot")
    elif prov == "workbuddy":
        p_pct, rst = _num(d.get("remaining_pct")), _num(d.get("resets_at"))
        if _num(d.get("remaining_credits")) is not None:
            v_txt = loc(f"{int(round(_num(d.get('remaining_credits'))))}分", f"{int(round(_num(d.get('remaining_credits'))))} cr")
            if p_pct is None:
                p_pct = 100.0
        p_lbl, plan = loc("积分", "Credits"), str(d.get("plan") or "WorkBuddy")
    elif prov in ("kimi", "minimax", "glm"):
        p_pct, rst = _win_pct(d.get("five_hour"), now)
        s_pct, rst2 = _win_pct(d.get("weekly") or d.get("secondary"), now)
        if p_pct is None and _num(d.get("balance")) is not None:
            p_pct = _num(d.get("remaining_pct")) or 100.0
            v_txt = _fmt_money(_num(d.get("balance")), d.get("currency") or "CNY")
            p_lbl = loc("余额", "Balance")
        else:
            p_lbl, s_lbl = "5h", (loc("周", "Week") if s_pct is not None else "")
        rst = rst or rst2
        plan = str(d.get("plan") or d.get("model") or prov.upper())
    elif prov in ("deepseek", "siliconflow", "openrouter"):
        bal = _num(d.get("balance"))
        if bal is not None:
            p_pct = _num(d.get("remaining_pct")) if _num(d.get("remaining_pct")) is not None else (100.0 if bal > 0 else 0.0)
            v_txt = _fmt_money(bal, d.get("currency") or ("USD" if prov == "openrouter" else "CNY"))
            p_lbl = loc("余额", "Balance")
            plan = str(d.get("plan") or prov)
    elif prov == "copilot":
        p_pct, rst = _win_pct(d.get("premium"), now)
        if p_pct is None:
            p_pct, rst = _win_pct(d.get("chat"), now)
        p_lbl, plan = loc("高级", "Premium"), str(d.get("plan") or "Copilot")

    if p_pct is None and s_pct is None and not v_txt:
        return None
    return {
        "id": aid,
        "label": label,
        "primary_pct": round(p_pct, 1) if p_pct is not None else None,
        "secondary_pct": round(s_pct, 1) if s_pct is not None else None,
        "primary_label": p_lbl,
        "secondary_label": s_lbl,
        "value_text": v_txt,
        "reset_at": rst,
        "plan": plan,
        "is_best": False,
    }


def attach_multi_account_summary(result, primary_raw, now):
    """附加多账号统一汇总（任意平台支持多号，自动标出最优号 + 角标总数）。"""
    extra_by_prov = {}
    for acc in load_accounts():
        p = "gemini" if acc["provider"] == "agy" else acc["provider"]
        extra_by_prov.setdefault(p, []).append(acc)
        # 添加一个 Antigravity (agy) 号，同时自动汇总到 AG 3P 的多账号明细里
        if p == "gemini":
            extra_by_prov.setdefault("ag3p", []).append(acc)

    for prov, extras in extra_by_prov.items():
        if prov not in result["providers"]:
            continue
        entries = []
        base_entry = _acc_entry(prov, primary_raw.get(prov), "default", loc("默认主号", "Main account"), now)
        if base_entry:
            entries.append(base_entry)
        for acc in extras:
            aid = acc["id"]
            lbl = str(acc.get("label") or aid)
            e = _acc_entry(prov, load_acc_data(aid), aid, lbl, now)
            if e:
                entries.append(e)
            else:
                entries.append({
                    "id": aid, "label": lbl, "primary_pct": None, "secondary_pct": None,
                    "primary_label": loc("待登录", "Not signed in"), "secondary_label": "", "value_text": loc("待同步", "Syncing"),
                    "reset_at": None, "plan": "", "is_best": False,
                })
        live = [x for x in entries if x["primary_pct"] is not None or x["secondary_pct"] is not None]
        best = None
        if live:
            best = max(live, key=lambda x: (x["primary_pct"] if x["primary_pct"] is not None else -1.0,
                                            x["secondary_pct"] if x["secondary_pct"] is not None else -1.0))
            best["is_best"] = True
        result["providers"][prov]["accounts"] = entries
        result["providers"][prov]["account_count"] = len(live)
        if best:
            result["providers"][prov]["best_account"] = best
