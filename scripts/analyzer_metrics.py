"""数值与时间解析、额度窗口余量提取，以及近 48 小时历史快照与消耗速率计算。"""
import datetime, time

from common import load, save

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


def _win_pct(w, now):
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


# ---------------- 历史快照（算消耗速率） ----------------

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
