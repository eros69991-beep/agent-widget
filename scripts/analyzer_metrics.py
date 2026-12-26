"""数值与时间解析、额度窗口余量提取，以及近 48 小时历史快照与消耗速率计算。"""
import datetime, time

from common import load, save

SEVEN_DAYS = 7 * 86400
ONE_DAY = 86400
# 过了重置时间后等新数字的时间，和 Sources/QuotaWindow.swift 的 resetGraceSeconds 一样
RESET_GRACE = 30 * 60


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


def remaining_percent(used, reset, updated, now):
    """还剩百分之几，None 是不知道。和四个端同一条规则，测试都读 tests/quota_window_cases.tsv。"""
    if reset is None or now <= reset:
        return max(0.0, min(100.0, 100.0 - used))
    # 重置之后查到过，只是没给这个窗口的新数字：还没开始用，是满的
    if updated is not None and updated > reset:
        return 100.0
    # 重置之后一直没查到，时间短就先当作满的，时间长了就不能再猜
    return 100.0 if now - reset <= RESET_GRACE else None


def is_from_before_reset(reset, updated, now):
    """数字是不是重置之前查到的：重置过了，之后又没再查到。这时旧的剩余、积分、次数都不能再用。"""
    return reset is not None and now > reset and (updated is None or updated <= reset)


def left_percent(left, reset, updated, now):
    """有的服务直接给"还剩多少"。重置之后查到过，数字就是真的，照原样用。测试读 tests/quota_left_cases.tsv。"""
    if not is_from_before_reset(reset, updated, now):
        return left
    return 100.0 if now - reset <= RESET_GRACE else None


def _total_pct(d, now):
    """只给了一个总剩余的，返回（剩余, 重置时间）。过期太久不知道剩多少是 (None, 重置时间)。"""
    left, reset = _num(d.get("remaining_pct")), _num(d.get("resets_at"))
    if left is None:
        return None, reset
    return left_percent(left, reset, _num(d.get("updated")), now), reset


def _win_pct(w, updated, now):
    """返回（剩余, 重置时间）。没有这个窗口是 (None, None)，过期太久不知道剩多少是 (None, 重置时间)。"""
    used = _num(w.get("used_percentage")) if isinstance(w, dict) else None
    if used is None:
        return None, None
    reset = _num(w.get("resets_at"))
    return remaining_percent(used, reset, _num(updated), now), reset


def _q_bucket(q, prefix, match, updated, now):
    if not isinstance(q, dict):
        return None, None
    for k in sorted(q.keys()):
        kl = k.lower()
        if prefix in kl and any(m in kl for m in match):
            b = q[k]
            pct = _num(b.get("remaining_fraction"))
            reset = _num(b.get("reset_epoch")) or _iso_to_epoch(b.get("reset_time"))
            if pct is None:
                return None, None
            return left_percent(pct * 100.0, reset, _num(updated), now), reset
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
