#!/usr/bin/env python3
"""本地额度消耗分析与省额建议引擎（纯本机运行，不读取也不上传对话正文，只统计数值字段）。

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
import datetime, glob, json, os, time

from common import load, load_acc_data, load_accounts, loc, save

SEVEN_DAYS = 7 * 86400
ONE_DAY = 86400


def _num(v):
    if v is None:
        return None
    try:
        return float(v)
    except Exception:
        return None


def _iso_to_epoch(s):
    if not s or not isinstance(s, str):
        return None
    try:
        s = s.replace("Z", "+00:00")
        if "." in s:
            head, rest = s.split(".", 1)
            digits = ""
            for ch in rest:
                if ch.isdigit():
                    digits += ch
                else:
                    break
            s = head + "." + digits[:6].ljust(6, "0") + rest[len(digits):]
        return datetime.datetime.fromisoformat(s).timestamp()
    except Exception:
        return None


def _fmt_tokens(n):
    if n >= 1_000_000:
        return f"{n / 1_000_000:.1f}M"
    if n >= 1_000:
        return f"{n / 1_000:.0f}K"
    return str(int(n))


def _short_model(name):
    if not name:
        return loc("未知模型", "Unknown model")
    s = str(name).strip()
    s = s.replace("claude-", "").replace("models/", "")
    if len(s) > 26:
        s = s[:25] + "…"
    return s


# ---------------- 1. 历史快照（算消耗速率） ----------------

def record_history(claude_d, gemini_d, codex_d, muse_d=None):
    """每次拉取记录一次轻量余量点，只保留近 48 小时，避免文件膨胀。"""
    now = time.time()
    hist = load("history.json")
    pts = hist.get("points") if isinstance(hist.get("points"), list) else []
    pts = [p for p in pts if isinstance(p, dict) and now - (p.get("t") or 0) <= 48 * 3600]

    snap = {"t": round(now)}
    c5 = (claude_d.get("five_hour") or {}).get("used_percentage")
    if c5 is not None:
        snap["claude"] = round(max(0.0, 100.0 - float(c5)), 1)
    q = gemini_d.get("quota") or {}
    for k, tag in (("gemini-5h", "gemini"), ("3p-5h", "ag3p")):
        b = q.get(k) or {}
        if b.get("remaining_fraction") is not None:
            snap[tag] = round(float(b["remaining_fraction"]) * 100.0, 1)
    x5 = (codex_d.get("five_hour") or {}).get("used_percentage")
    if x5 is not None:
        snap["codex"] = round(max(0.0, 100.0 - float(x5)), 1)
    mu = ((muse_d or {}).get("usage") or {}).get("used_percentage")
    if mu is not None:
        snap["muse"] = round(max(0.0, 100.0 - float(mu)), 1)

    # 与上一个点至少隔 3 分钟或有数值变化才记
    if not pts or (now - pts[-1].get("t", 0) >= 180) or any(pts[-1].get(k) != snap.get(k) for k in ("claude", "gemini", "ag3p", "codex", "muse")):
        pts.append(snap)
        save("history.json", {"points": pts[-300:]})
    return pts


def recent_drop(pts, key, window_sec=3600):
    """统计最近 window_sec 内该平台 5h 剩余百分比累计下降了多少（跳过重置上升）。"""
    now = time.time()
    vals = [p.get(key) for p in pts if now - p.get("t", 0) <= window_sec and p.get(key) is not None]
    if len(vals) < 2:
        return 0.0
    drop = 0.0
    for a, b in zip(vals, vals[1:]):
        if a > b:
            drop += (a - b)
    return round(drop, 1)


# ---------------- 2. Claude Code 本地消耗剖析 ----------------

def analyze_claude_logs():
    now = time.time()
    cutoff = now - SEVEN_DAYS
    pattern = os.path.expanduser("~/.claude/projects/*/*.jsonl")
    files = [f for f in glob.glob(pattern) if os.path.getmtime(f) >= cutoff]

    by_model = {}
    by_project = {}
    totals = {"new_input": 0, "cache_write": 0, "cache_read": 0, "output": 0, "thinking": 0, "turns": 0, "high_effort": 0}
    seen_req = set()

    for path in files:
        try:
            with open(path, "r", encoding="utf-8", errors="ignore") as fh:
                for line in fh:
                    if '"usage"' not in line:
                        continue
                    try:
                        d = json.loads(line)
                    except Exception:
                        continue
                    ts = _iso_to_epoch(d.get("timestamp"))
                    if ts is not None and ts < cutoff:
                        continue
                    req_id = d.get("requestId") or d.get("uuid")
                    if req_id and req_id in seen_req:
                        continue
                    msg = d.get("message")
                    if not isinstance(msg, dict):
                        continue
                    u = msg.get("usage")
                    if not isinstance(u, dict):
                        continue
                    if req_id:
                        seen_req.add(req_id)

                    inp = int(u.get("input_tokens") or 0)
                    cw = int(u.get("cache_creation_input_tokens") or 0)
                    cr = int(u.get("cache_read_input_tokens") or 0)
                    out = int(u.get("output_tokens") or 0)
                    thk = int(((u.get("output_tokens_details") or {}).get("thinking_tokens")) or 0)
                    # 按实际计费权重估算消耗占比：输出 5x、缓存写 1.25x、新输入 1x、缓存读 0.1x
                    cost_w = out * 5.0 + cw * 1.25 + inp * 1.0 + cr * 0.1
                    if cost_w <= 0:
                        continue

                    totals["new_input"] += inp
                    totals["cache_write"] += cw
                    totals["cache_read"] += cr
                    totals["output"] += out
                    totals["thinking"] += thk
                    totals["turns"] += 1
                    if str(d.get("effort") or d.get("perTurnEffort") or "").lower() in ("high", "max"):
                        totals["high_effort"] += 1

                    m = _short_model(msg.get("model") or d.get("requestedModel") or "Claude")
                    by_model[m] = by_model.get(m, 0.0) + cost_w

                    cwd = d.get("cwd") or ""
                    proj = os.path.basename(cwd.rstrip("/")) if cwd else loc("未命名会话", "Untitled session")
                    by_project[proj] = by_project.get(proj, 0.0) + cost_w
        except Exception:
            continue

    if totals["turns"] == 0:
        return None

    w_out = totals["output"] * 5.0
    w_cw = totals["cache_write"] * 1.25 + totals["new_input"]
    w_cr = totals["cache_read"] * 0.1
    w_all = max(1.0, w_out + w_cw + w_cr)

    breakdown = [
        {"label": loc("上下文/缓存写入", "Context / cache writes"), "pct": round(w_cw / w_all * 100), "detail": _fmt_tokens(totals["cache_write"] + totals["new_input"])},
        {"label": loc("生成与思考输出", "Output & thinking"), "pct": round(w_out / w_all * 100), "detail": _fmt_tokens(totals["output"])},
        {"label": loc("缓存命中读取", "Cache reads"), "pct": round(w_cr / w_all * 100), "detail": _fmt_tokens(totals["cache_read"])},
    ]
    breakdown.sort(key=lambda x: -x["pct"])

    m_total = max(1.0, sum(by_model.values()))
    models = [{"label": k, "pct": round(v / m_total * 100)} for k, v in sorted(by_model.items(), key=lambda kv: -kv[1])[:3]]

    p_total = max(1.0, sum(by_project.values()))
    projects = [{"label": k, "pct": round(v / p_total * 100)} for k, v in sorted(by_project.items(), key=lambda kv: -kv[1])[:3]]

    return {
        "turns_7d": totals["turns"],
        "breakdown": breakdown,
        "models": models,
        "projects": projects,
        "cache_write_ratio": w_cw / w_all,
        "output_ratio": w_out / w_all,
        "thinking_ratio": (totals["thinking"] / max(1, totals["output"])),
        "high_effort_ratio": totals["high_effort"] / max(1, totals["turns"]),
        "opus_ratio": sum(v for k, v in by_model.items() if "opus" in k.lower()) / m_total,
    }


# ---------------- 3. Antigravity 本地消耗剖析（自动拆分 Gemini vs AG 3P） ----------------

def analyze_antigravity_logs():
    now = time.time()
    cutoff = now - SEVEN_DAYS
    pattern = os.path.expanduser("~/.gemini/antigravity/brain/*/.system_generated/logs/transcript.jsonl")
    files = [f for f in glob.glob(pattern) if os.path.getmtime(f) >= cutoff]

    buckets = {
        "gemini": {"models": {}, "new_input": 0, "cache_read": 0, "output": 0, "turns": 0, "high": 0, "convs": {}},
        "ag3p":   {"models": {}, "new_input": 0, "cache_read": 0, "output": 0, "turns": 0, "high": 0, "convs": {}},
    }

    for path in files:
        conv_id = os.path.basename(os.path.dirname(os.path.dirname(os.path.dirname(path))))[:8]
        try:
            with open(path, "r", encoding="utf-8", errors="ignore") as fh:
                for line in fh:
                    if '"output_tokens"' not in line and '"input_tokens"' not in line:
                        continue
                    try:
                        d = json.loads(line)
                    except Exception:
                        continue
                    model = d.get("model")
                    if not model:
                        continue
                    ts = _iso_to_epoch(d.get("created_at"))
                    if ts is not None and ts < cutoff:
                        continue
                    inp = int(d.get("input_tokens") or 0)
                    cr = int(d.get("cache_read_tokens") or 0)
                    out = int(d.get("output_tokens") or 0)
                    if inp + cr + out <= 0:
                        continue

                    ml = str(model).lower()
                    key = "gemini" if "gemini" in ml else "ag3p"
                    b = buckets[key]
                    # 非缓存输入 + 输出 4x + 缓存读 0.15x
                    uncached = max(0, inp - cr) if inp >= cr else inp
                    cost_w = uncached * 1.0 + out * 4.0 + cr * 0.15

                    b["new_input"] += uncached
                    b["cache_read"] += cr
                    b["output"] += out
                    b["turns"] += 1
                    if any(tag in ml for tag in ("(high)", "-high", "_high", "opus", "pro")):
                        b["high"] += 1
                    sm = _short_model(model)
                    b["models"][sm] = b["models"].get(sm, 0.0) + cost_w
                    b["convs"][conv_id] = b["convs"].get(conv_id, 0.0) + cost_w
        except Exception:
            continue

    out = {}
    for key, b in buckets.items():
        if b["turns"] == 0:
            out[key] = None
            continue
        w_in = b["new_input"] * 1.0
        w_out = b["output"] * 4.0
        w_cr = b["cache_read"] * 0.15
        w_all = max(1.0, w_in + w_out + w_cr)
        breakdown = [
            {"label": loc("新输入上下文", "New input"), "pct": round(w_in / w_all * 100), "detail": _fmt_tokens(b["new_input"])},
            {"label": loc("模型思考与输出", "Thinking & output"), "pct": round(w_out / w_all * 100), "detail": _fmt_tokens(b["output"])},
            {"label": loc("缓存命中读取", "Cache reads"), "pct": round(w_cr / w_all * 100), "detail": _fmt_tokens(b["cache_read"])},
        ]
        breakdown.sort(key=lambda x: -x["pct"])

        m_tot = max(1.0, sum(b["models"].values()))
        models = [{"label": k, "pct": round(v / m_tot * 100)} for k, v in sorted(b["models"].items(), key=lambda kv: -kv[1])[:3]]
        c_tot = max(1.0, sum(b["convs"].values()))
        top_conv_pct = round(max(b["convs"].values()) / c_tot * 100) if b["convs"] else 0

        out[key] = {
            "turns_7d": b["turns"],
            "breakdown": breakdown,
            "models": models,
            "projects": [{"label": loc(f"最重单个会话 ({len(b['convs'])} 个中)", f"Heaviest session (of {len(b['convs'])})"), "pct": top_conv_pct}] if top_conv_pct >= 25 else [],
            "new_input_ratio": w_in / w_all,
            "output_ratio": w_out / w_all,
            "high_ratio": b["high"] / max(1, b["turns"]),
            "top_conv_pct": top_conv_pct,
        }
    return out


# ---------------- 3.5. Claude Duet & Muse 本地活跃剖析 ----------------

def analyze_duet_logs():
    """读取 Claude Duet（Aibo）本地会话元数据，只统计时间与条数，不读取对话正文。"""
    now = time.time()
    cutoff_7d = now - SEVEN_DAYS
    cutoff_24h = now - ONE_DAY
    group_dir = os.path.expanduser(
        "~/Library/Group Containers/Q6L2SF6YDW.com.anthropic.aibo.macOS.v2"
    )
    installed = os.path.exists("/Applications/Claude Duet.app") or os.path.isdir(group_dir)
    pattern = os.path.join(
        group_dir,
        "Library/Application Support/com.anthropic.aibo.macOS/accounts/*/claude.ai/orgs/*/aibo-threads/*.json",
    )
    files = glob.glob(pattern)
    seen = set()
    turns_7d = 0
    turns_24h = 0
    user_7d = 0
    active_threads = set()

    for path in files:
        try:
            with open(path, "r", encoding="utf-8", errors="ignore") as fh:
                d = json.load(fh)
        except Exception:
            continue
        msgs = d.get("messages") if isinstance(d, dict) else None
        if not isinstance(msgs, list):
            continue
        fname = os.path.basename(path)
        for m in msgs:
            if not isinstance(m, dict):
                continue
            mid = m.get("uuid") or f"{fname}:{m.get('index')}:{m.get('created_at')}"
            if mid in seen:
                continue
            ts = _iso_to_epoch(m.get("created_at") or m.get("updated_at"))
            if ts is None or ts < cutoff_7d:
                continue
            seen.add(mid)
            sender = str(m.get("sender") or m.get("role") or "").lower()
            active_threads.add(fname)
            if sender == "assistant":
                turns_7d += 1
                if ts >= cutoff_24h:
                    turns_24h += 1
            elif sender in ("human", "user"):
                user_7d += 1

    return {
        "installed": installed,
        "turns_7d": turns_7d,
        "turns_24h": turns_24h,
        "user_msgs_7d": user_7d,
        "threads_7d": len(active_threads),
    }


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


def analyze_muse_logs():
    """读取 Muse（com.meta.endo）本地缓存的会话元数据，只统计时间与回复轮次，不读取对话正文。"""
    now = time.time()
    cutoff_7d = now - SEVEN_DAYS
    cutoff_24h = now - ONE_DAY
    cache_dir = os.path.expanduser("~/Library/Caches/com.meta.endo/HatchEmbedDurableCache")
    installed = os.path.exists("/Applications/Muse.app") or os.path.isdir(cache_dir)
    files = glob.glob(os.path.join(cache_dir, "*.json")) if os.path.isdir(cache_dir) else []

    seen = set()
    turns_7d = 0
    turns_24h = 0
    user_7d = 0
    cached_at = None

    for path in files:
        try:
            with open(path, "r", encoding="utf-8", errors="ignore") as fh:
                d = json.load(fh)
        except Exception:
            continue
        if not isinstance(d, dict) or not isinstance(d.get("messagesById"), dict):
            continue
        cam = _num(d.get("cachedAtMs"))
        if cam:
            ts_c = cam / 1000.0 if cam > 1e12 else cam
            cached_at = max(cached_at or 0.0, ts_c)
        for key_id, m in d["messagesById"].items():
            if not isinstance(m, dict):
                continue
            mid = m.get("messageId") or m.get("id") or key_id
            if mid in seen:
                continue
            ts = _iso_to_epoch(m.get("createdAt") or m.get("clientSentAt") or m.get("updatedAt"))
            if ts is None or ts < cutoff_7d:
                continue
            seen.add(mid)
            role = str(m.get("role") or "").lower()
            if role == "assistant":
                turns_7d += 1
                if ts >= cutoff_24h:
                    turns_24h += 1
            elif role == "user":
                user_7d += 1

    breakdown = []
    if turns_7d > 0:
        earlier = max(0, turns_7d - turns_24h)
        p24 = round(turns_24h / turns_7d * 100)
        pe = max(0, 100 - p24) if earlier > 0 else 0
        if turns_24h > 0:
            breakdown.append({"label": loc("近 24 小时回复", "Replies, last 24h"), "pct": p24, "detail": loc(f"{turns_24h} 条", f"{turns_24h}")})
        if earlier > 0:
            breakdown.append({"label": loc("更早 6 天回复", "Replies, 6 days before"), "pct": pe, "detail": loc(f"{earlier} 条", f"{earlier}")})
        breakdown.sort(key=lambda x: -x["pct"])

    return {
        "installed": installed,
        "turns_7d": turns_7d,
        "turns_24h": turns_24h,
        "user_msgs_7d": user_7d,
        "cached_at": cached_at,
        "breakdown": breakdown,
    }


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


# ---------------- 4. 动态省额度建议生成器 ----------------

def pick_backup_provider(current_key, remaining_map):
    names = {
        "claude": "Claude", "gemini": "AG Gemini", "ag3p": "AG Claude/GPT", "codex": "Codex", "muse": "Muse",
        "kimi": "Kimi", "minimax": "MiniMax", "glm": loc("智谱 GLM", "Zhipu GLM"), "deepseek": "DeepSeek",
        "workbuddy": "WorkBuddy", "grokbot": "GrokBot", "cursor": "Cursor", "geminiapp": "Gemini App",
        "windsurf": "Windsurf", "trae": "Trae", "siliconflow": loc("硅基流动", "SiliconFlow"),
        "copilot": "Copilot", "openrouter": "OpenRouter",
    }
    best_k, best_v = None, -1.0
    for k, v in remaining_map.items():
        if k == current_key or v is None:
            continue
        if v > best_v:
            best_k, best_v = k, v
    if best_k and best_v >= 50:
        return names.get(best_k, best_k), int(round(best_v))
    return None, None


def build_tips(key, pct_5h, pct_w, reset_w, stats, drop_1h, remaining_map, extra=None):
    tips = []
    now = time.time()
    extra = extra or {}

    # 1. 应急分流建议（5h / 主窗口告急时直接推荐余量最充裕的另一家）
    if pct_5h is not None and pct_5h <= 20:
        bk_name, bk_pct = pick_backup_provider(key, remaining_map)
        win_name = loc("额度", "Muse quota") if key == "muse" else loc("5h 窗口", "5-hour limit")
        if bk_name:
            tips.append(loc(f"当前{win_name}仅剩 {int(round(pct_5h))}%，建议先切到余量充足的 {bk_name}（剩 {bk_pct}%）过渡，等重置后再切回。", f"Only {int(round(pct_5h))}% of your {win_name} is left. Switch to {bk_name} ({bk_pct}% left) for now, and come back after it resets."))
        else:
            tips.append(loc(f"当前{win_name}仅剩 {int(round(pct_5h))}%，复杂任务先暂停或缩小修改范围，避免中途撞限流。", f"Only {int(round(pct_5h))}% of your {win_name} is left. Pause big tasks or keep changes small so you don\'t hit the limit halfway."))

    # 2. 基于真实本地日志 / 官方细分的消耗痛点建议
    if key == "claude":
        chat_share = extra.get("chat_share", 0)
        chat_of_limit = extra.get("chat_of_limit", 0)
        if chat_share >= 60 and chat_of_limit >= 15:
            tips.append(loc(f"近 7 天 Claude 消耗有 {chat_share}% 来自对话 / Claude Duet（已用总周额 {chat_of_limit}%）：Duet 与 Claude Code 共用同一份额度池，长对话建议定期新开。", f"{chat_share}% of your Claude usage in the last 7 days came from chat / Claude Duet ({chat_of_limit}% of your weekly limit). Duet shares one limit with Claude Code, so start fresh chats now and then instead of one long one."))
    if key == "muse":
        if not extra.get("auth_configured") and pct_5h is None:
            tips.append(loc("点击上方「登录 Muse」按钮（或右键小组件 → 登录 Muse…），登录一次 muse.ai 后就会自动在后台同步实时剩余额度。", "Click \"Sign In to Muse\" above (or right-click the widget → Sign In to Muse…). After you sign in to muse.ai once, your quota syncs in the background."))
        elif extra.get("auth_configured") and pct_5h is None and extra.get("usage_state") != "UNLIMITED":
            tips.append(loc("Muse 登录态可能已过期，或尚未打开订阅页同步；点「登录 Muse」重新登录即可恢复自动刷新。", "Your Muse sign-in may have expired, or the subscription page hasn\'t synced yet. Click \"Sign In to Muse\" to sign in again."))
        elif extra.get("usage_state") == "UNLIMITED":
            tips.append(loc("当前 Muse 订阅为不限额状态（UNLIMITED），日常对话与后台任务可以放心使用。", "Your Muse plan is unlimited right now, so use it freely."))
    if stats:
        if key == "claude":
            if stats.get("opus_ratio", 0) >= 0.65:
                tips.append(loc(f"近 7 天 Opus 占了约 {int(round(stats['opus_ratio']*100))}% 消耗：读代码、写测试、改样式可切 Sonnet，架构与疑难排错再开 Opus。", f"Opus made up about {int(round(stats['opus_ratio']*100))}% of your usage in the last 7 days. Use Sonnet for reading code, writing tests and styling; save Opus for architecture and tough bugs."))
            if stats.get("cache_write_ratio", 0) >= 0.42:
                tips.append(loc("上下文缓存写入占比偏高：换任务时用 /compact 或新开会话，少把整份超长日志直接粘贴进对话。", "A lot of your usage is context cache writes. Use /compact or start a new session when you switch tasks, and avoid pasting huge logs into the chat."))
            if stats.get("high_effort_ratio", 0) >= 0.50:
                tips.append(loc("高推理档位（High effort）开启较多，简单改动调低 effort 能明显省思考 Token。", "You use High effort a lot. Lowering effort for simple changes saves a lot of thinking tokens."))
        elif key in ("gemini", "ag3p"):
            if stats.get("high_ratio", 0) >= 0.60:
                if key == "ag3p":
                    tips.append(loc("Antigravity 第三方模型（3P）独立计额且消耗更快：日常检索与小改切回 Gemini 4，高难编码再用 Claude Opus。", "Antigravity\'s third-party models (3P) have their own limit and run out faster. Use Gemini 4 for everyday lookups and small edits; save Claude Opus for hard coding."))
                else:
                    tips.append(loc(f"High / Pro 档位占了近 {int(round(stats['high_ratio']*100))}% 轮次：常规改动切 Medium / Flash 档位，额度能多撑一倍。", f"High / Pro levels made up about {int(round(stats['high_ratio']*100))}% of your turns. Switch to Medium / Flash for routine changes and your limit can last twice as long."))
            if stats.get("top_conv_pct", 0) >= 45:
                tips.append(loc(f"单个超长会话吃掉了近 {stats['top_conv_pct']}% 消耗：一个功能做完就新开会话，能避免每轮重复重读历史上下文。", f"One very long session used about {stats['top_conv_pct']}% of your quota. Start a new session after each feature so the model doesn't re-read old context every turn."))
            if stats.get("new_input_ratio", 0) >= 0.45:
                tips.append(loc("新输入上下文占比较高：少在单轮里一次读太多无关大文件，指明具体文件路径更省额。", "A lot of your usage is new input. Avoid loading many unrelated large files at once; pointing to specific file paths uses less."))

    # 3. 周预算 / 周期预算分配建议
    if pct_w is not None and pct_w <= 35 and reset_w and reset_w > now + 3600 * 18:
        days_left = max(1.0, (reset_w - now) / 86400.0)
        daily = max(1, int(round(pct_w / days_left)))
        unit = loc("周期额度", "cycle limit") if key in ("muse", "cursor", "trae") else loc("周额度", "weekly limit")
        tips.append(loc(f"{unit}还剩 {int(round(pct_w))}%（距重置约 {days_left:.1f} 天），建议每天预算控制在 {daily}% 以内。", f"{int(round(pct_w))}% of your {unit} is left (resets in about {days_left:.1f} days). Try to stay under {daily}% a day."))

    # 4. 近期突增速率提醒
    if drop_1h >= 20:
        tips.append(loc(f"过去 1 小时消耗了约 {int(round(drop_1h))}%，节奏偏快，连续自动化跑任务前建议先缩小范围。", f"You used about {int(round(drop_1h))}% in the last hour, which is fast. Narrow the scope before running long automated tasks."))

    # 5. 兜底通用建议（没有本地日志时也给实用建议）
    if not tips:
        if key == "codex":
            tips.append(loc("给 Codex 下指令时直接指定文件路径和验收命令，减少它反复全库搜索，可显著节省每次 5h 窗口消耗。", "Give Codex exact file paths and a command to check the result, so it doesn\'t search the whole repo over and over. This saves a lot of your 5-hour limit."))
        elif key == "ag3p":
            tips.append(loc("Antigravity 里 Claude/GPT 和 Gemini 是两个独立额度池：简单任务用 Gemini，关键代码再切 Claude/GPT，两边交替用基本不会断档。", "In Antigravity, Claude/GPT and Gemini are two separate pools. Use Gemini for simple tasks and Claude/GPT for key code; alternating means you rarely run out."))
        elif key == "gemini":
            tips.append(loc("Antigravity 的 Gemini 与 Claude/GPT 额度分开计算：对话变长时及时新开窗口，可大幅降低重复上下文消耗。", "Antigravity counts Gemini and Claude/GPT separately. Start a new conversation when one gets long to cut repeated context."))
        elif key == "muse":
            tips.append(loc("Muse 当前额度充裕：长任务拆分成清晰步骤，避免重复触发云端浏览器与虚拟机操作。", "You have plenty of Muse quota. Break long tasks into clear steps to avoid repeating cloud browser and VM actions."))
        elif key == "kimi":
            tips.append(loc("Kimi 支持长上下文与代码任务：长文档检索放同一会话命中缓存，日常补全可切轻量模型更省额。", "Kimi handles long context well. Keep long-document lookups in one session to hit the cache, and use a lighter model for everyday completions."))
        elif key == "minimax":
            tips.append(loc("MiniMax Coding Plan 按 5h 窗口重置次数：批量重构拆成清晰单次请求，减少无意义的多轮空转。", "MiniMax Coding Plan counts requests per 5-hour window. Turn big refactors into clear single requests instead of many back-and-forth turns."))
        elif key == "glm":
            tips.append(loc("智谱 GLM Coding Plan 5h Token 池宽裕：日常代码问答、单测与文档生成可放心分流到这里。", "Your Zhipu GLM Coding Plan has plenty of 5-hour tokens. It\'s a good place for everyday code questions, unit tests and docs."))
        elif key == "deepseek":
            tips.append(loc("DeepSeek 命中缓存输入单价大幅降低：保持系统提示和前缀稳定，能明显节省余额消耗。", "DeepSeek charges much less for cached input. Keep your system prompt and prefix the same to save balance."))
        elif key == "workbuddy":
            tips.append(loc("WorkBuddy 按积分（Credits）计费：高推理模型与多步 Agent 任务耗分更快，简单问答选轻量模型更省积分。", "WorkBuddy bills in credits. Reasoning models and multi-step agent tasks use credits faster; pick a light model for simple questions."))
        elif key == "geminiapp":
            tips.append(loc("Gemini App（网页 / 桌面 / 手机）的额度和 Antigravity 分开算：生成视频、图片和 Deep Research 最耗额度，日常问答用默认模型更省。", "Gemini App limits (web, desktop and phone) are separate from Antigravity. Video, images and Deep Research use the most; the default model is cheapest for everyday questions."))
        elif key == "grokbot":
            tips.append(loc("GrokBot 与 Grok 应用/插件共用同一份每周额度池（Weekly Pool）：后台常驻任务与超长编码会话耗额更快，超额后可在 grok.com/dashboard 设月支出上限。", "GrokBot shares one weekly pool with the Grok apps and plugins. Background tasks and very long coding sessions use it faster; you can set a monthly spending cap at grok.com/dashboard."))
        elif key == "cursor":
            tips.append(loc("Cursor 按月度套餐池消耗：常规补全与小改优先用 Auto 模型，复杂重构再切指定旗舰 API 模型，并可在 Dashboard 控制 On-Demand 上限。", "Cursor draws from your monthly plan. Use the Auto model for everyday edits and a specific top model only for complex refactors. You can cap On-Demand spending in the Dashboard."))
        elif key == "windsurf":
            tips.append(loc("Windsurf Tab 自动补全不限额，主要消耗在日/周 Cascade 额度池：多步重构尽量一次讲清需求，减少重复上下文。", "Windsurf Tab completions are unlimited; your daily/weekly limits go to Cascade. Explain multi-step refactors clearly up front to avoid repeated context."))
        elif key == "trae":
            tips.append(loc("Trae Max Mode 与大上下文任务消耗更快：日常问答和局部改动用普通模式更省月度额度。", "Trae Max Mode and large-context tasks use quota faster. Normal mode is enough for everyday questions and small edits."))
        elif key == "siliconflow":
            tips.append(loc("硅基流动优先消耗赠送余额：日常检索和简单脚本选 Qwen / DeepSeek 轻量模型性价比最高。", "SiliconFlow uses your granted balance first. Light Qwen / DeepSeek models are the best value for lookups and simple scripts."))
        elif key == "copilot":
            tips.append(loc("GitHub Copilot 自动补全通常不限额，主要关注 Premium 高级模型请求配额：简单修改用默认模型即可。", "Copilot completions are usually unlimited; watch your premium requests instead. The default model is fine for simple edits."))
        elif key == "openrouter":
            tips.append(loc("OpenRouter 聚合多厂商模型：常规任务优先选高性价比路由（如 DeepSeek / Gemini Flash），疑难问题再切旗舰。", "OpenRouter gives you many models. Use good-value ones (like DeepSeek or Gemini Flash) for routine work and top models for hard problems."))
        else:
            tips.append(loc("目前消耗很健康：日常保持任务聚焦、长对话定期 /compact 压缩即可。", "Your usage looks healthy. Keep tasks focused and /compact long chats now and then."))

    return tips[:3]


# ---------------- 5. 汇总生成 insights.json ----------------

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

    def _win_pct(w):
        if not isinstance(w, dict) or _num(w.get("used_percentage")) is None:
            return None, None
        reset = _num(w.get("resets_at"))
        pct = 100.0 if (reset and now > reset) else max(0.0, 100.0 - _num(w.get("used_percentage")))
        return pct, reset

    def _q_bucket(q, prefix, match):
        if not isinstance(q, dict):
            return None, None
        for k in sorted(q.keys()):
            kl = k.lower()
            if prefix in kl and any(m in kl for m in match):
                b = q[k]
                pct = _num(b.get("remaining_fraction"))
                pct = pct * 100.0 if pct is not None else None
                reset = _num(b.get("reset_epoch")) or _iso_to_epoch(b.get("reset_time"))
                return pct, reset
        return None, None

    c5_p, c5_r = _win_pct(claude_d.get("five_hour"))
    c7_p, c7_r = _win_pct(claude_d.get("seven_day"))

    q = gemini_d.get("quota") or {}
    g5_p, g5_r = _q_bucket(q, "gemini", ("5h", "five"))
    gw_p, gw_r = _q_bucket(q, "gemini", ("week", "7d"))
    a5_p, a5_r = _q_bucket(q, "3p", ("5h", "five"))
    aw_p, aw_r = _q_bucket(q, "3p", ("week", "7d"))

    x5_p, x5_r = _win_pct(codex_d.get("five_hour"))
    xw_p, xw_r = _win_pct(codex_d.get("weekly"))

    mu_u = muse_d.get("usage") if isinstance(muse_d.get("usage"), dict) else {}
    mu_state = str(mu_u.get("state") or "").upper()
    m_p, m_r = _win_pct(mu_u)
    if mu_state == "UNLIMITED" and m_p is None:
        m_p = 100.0

    # 扩展国产与海外模型余量提取
    k5_p, k5_r = _win_pct(kimi_d.get("five_hour"))
    kw_p, kw_r = _win_pct(kimi_d.get("weekly"))
    if k5_p is None and kw_p is None:
        k5_p = _num(kimi_d.get("remaining_pct"))

    mm5_p, mm5_r = _win_pct(minimax_d.get("five_hour"))
    mmw_p, mmw_r = _win_pct(minimax_d.get("weekly"))

    gl5_p, gl5_r = _win_pct(glm_d.get("five_hour"))
    gl2_p, gl2_r = _win_pct(glm_d.get("secondary"))

    ds_p = _num(deepseek_d.get("remaining_pct"))

    cp_p, cp_r = _win_pct(copilot_d.get("premium"))
    cpc_p, cpc_r = _win_pct(copilot_d.get("chat"))
    if cp_p is None:
        cp_p, cp_r = cpc_p, cpc_r

    or_p = _num(openrouter_d.get("remaining_pct"))

    wb_p = _num(workbuddy_d.get("remaining_pct"))
    wb_r = _num(workbuddy_d.get("resets_at"))

    gb_p, gb_r = _win_pct(grokbot_d.get("weekly"))
    if gb_p is None:
        gb_p = _num(grokbot_d.get("remaining_pct"))
        gb_r = _num(grokbot_d.get("resets_at"))

    ga5_p, ga5_r = _win_pct(geminiapp_d.get("five_hour"))
    gaw_p, gaw_r = _win_pct(geminiapp_d.get("weekly"))

    cur_p, cur_r = _win_pct(cursor_d.get("monthly"))
    if cur_p is None:
        cur_p = _num(cursor_d.get("remaining_pct"))
        cur_r = _num(cursor_d.get("resets_at"))

    ws_d_p, ws_d_r = _win_pct(windsurf_d.get("daily"))
    ws_w_p, ws_w_r = _win_pct(windsurf_d.get("weekly"))
    if ws_d_p is None and ws_w_p is None:
        ws_d_p = _num(windsurf_d.get("remaining_pct"))
        ws_d_r = _num(windsurf_d.get("resets_at"))

    tr_p, tr_r = _win_pct(trae_d.get("monthly"))
    if tr_p is None:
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

    # ── 附加多账号统一汇总（任意平台支持多号，自动标出最优号 + 角标总数） ──
    primary_raw = {
        "claude": claude_d, "gemini": gemini_d, "ag3p": gemini_d, "codex": codex_d, "muse": muse_d, "cursor": cursor_d,
        "windsurf": windsurf_d, "trae": trae_d, "grokbot": grokbot_d, "workbuddy": workbuddy_d,
        "kimi": kimi_d, "minimax": minimax_d, "glm": glm_d, "deepseek": deepseek_d,
        "siliconflow": siliconflow_d, "copilot": copilot_d, "openrouter": openrouter_d,
    }

    def _fmt_money(v, cur):
        sym = "¥" if str(cur or "CNY").upper() == "CNY" else "$"
        return f"{sym}{v:.0f}" if v >= 100 else f"{sym}{v:.2f}"

    def _acc_entry(prov, d, aid, label):
        if not isinstance(d, dict) or not d:
            return None
        p_pct, s_pct, p_lbl, s_lbl, v_txt, rst, plan = None, None, loc("额度", "Quota"), "", "", None, ""
        if prov == "claude":
            p_pct, rst = _win_pct(d.get("five_hour"))
            s_pct, rst2 = _win_pct(d.get("seven_day"))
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
            p_pct, rst = _win_pct(d.get("five_hour"))
            s_pct, rst2 = _win_pct(d.get("weekly"))
            p_lbl, s_lbl = "5h", loc("周", "Week")
            rst = rst or rst2
            plan = str(d.get("plan") or "Codex")
        elif prov == "muse":
            u = d.get("usage") if isinstance(d.get("usage"), dict) else {}
            p_pct, rst = _win_pct(u)
            if str(u.get("state") or "").upper() == "UNLIMITED":
                p_pct, v_txt = 100.0, loc("不限", "∞")
            p_lbl, plan = loc("额度", "Quota"), str(d.get("tier") or "Muse")
        elif prov == "cursor":
            p_pct, rst = _win_pct(d.get("monthly"))
            if p_pct is None:
                p_pct, rst = _num(d.get("remaining_pct")), _num(d.get("resets_at"))
            if d.get("is_unlimited") is True:
                p_pct, v_txt = 100.0, loc("不限", "∞")
            p_lbl, plan = loc("月额", "Monthly"), str(d.get("plan") or "Cursor")
        elif prov == "windsurf":
            p_pct, rst = _win_pct(d.get("daily"))
            s_pct, rst2 = _win_pct(d.get("weekly"))
            if p_pct is None and s_pct is None:
                p_pct, rst = _num(d.get("remaining_pct")), _num(d.get("resets_at"))
            p_lbl, s_lbl = loc("日额", "Daily"), (loc("周额", "Weekly") if s_pct is not None else "")
            rst = rst or rst2
            plan = str(d.get("plan") or "Windsurf")
        elif prov == "trae":
            p_pct, rst = _win_pct(d.get("monthly"))
            if p_pct is None:
                p_pct, rst = _num(d.get("remaining_pct")), _num(d.get("resets_at"))
            if _num(d.get("remaining_requests")) is not None:
                v_txt = loc(f"{int(round(_num(d.get('remaining_requests'))))}次", f"{int(round(_num(d.get('remaining_requests'))))} req")
            elif _num(d.get("balance")) is not None:
                v_txt = _fmt_money(_num(d.get("balance")), d.get("currency") or "USD")
            p_lbl, plan = loc("月额", "Monthly"), str(d.get("plan") or "Trae")
        elif prov == "grokbot":
            p_pct, rst = _win_pct(d.get("weekly"))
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
            p_pct, rst = _win_pct(d.get("five_hour"))
            s_pct, rst2 = _win_pct(d.get("weekly") or d.get("secondary"))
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
            p_pct, rst = _win_pct(d.get("premium"))
            if p_pct is None:
                p_pct, rst = _win_pct(d.get("chat"))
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
        base_entry = _acc_entry(prov, primary_raw.get(prov), "default", loc("默认主号", "Main account"))
        if base_entry:
            entries.append(base_entry)
        for acc in extras:
            aid = acc["id"]
            lbl = str(acc.get("label") or aid)
            e = _acc_entry(prov, load_acc_data(aid), aid, lbl)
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

    save("insights.json", result)
    return result


if __name__ == "__main__":
    res = build_insights()
    print(json.dumps(res, ensure_ascii=False, indent=2))
