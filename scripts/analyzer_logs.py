"""读取并剖析本机会话日志与缓存元数据（Claude Code、Antigravity、Claude Duet、Muse 近 7 天统计）。"""
import glob, json, os, time

from analyzer_metrics import ONE_DAY, SEVEN_DAYS, _iso_to_epoch, _num
from common import loc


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


# ---------------- Claude Code 本地消耗剖析 ----------------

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


# ---------------- Antigravity 本地消耗剖析（自动拆分 Gemini vs AG 3P） ----------------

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


# ---------------- Claude Duet & Muse 本地活跃剖析 ----------------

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
