"""决定现在该不该查 Claude 的额度接口。只做判断和记账，不联网、不读写文件。

接口每小时大约只让查 28 到 30 次，超了会一直返回 429，所以平时少查，用户点开时才马上查。
Windows 的 windows/ClaudeSchedule.cs 是同样的规则，改一边要改另一边。
记账都放在 fetcher_state.json 里。键名故意不用 _last / _next 结尾：
"立即刷新"会清掉那些键，而次数上限和 429 的等待不能被清掉。
"""
FRESH = 60              # 1 分钟内的数字算新的，点开也不用再查
IDLE = 900              # 没人点开时，15 分钟查一次
HOUR = 3600
MAX_PER_HOUR = 20       # 比接口的上限低一截，给用户同时开着的其他工具留余量
LIMITED_FIRST = 600     # 第一次 429 等 10 分钟，再被拒就翻倍
LIMITED_MAX = 3600


def _asks(state, now):
    """最近一小时查过的时间。电脑时间被往回调过的话，记在"未来"的不算。"""
    return [t for t in state.get("claude_asks") or [] if 0 <= now - t < HOUR]


def should_ask(state, updated, now, opened):
    """updated 是 claude.json 上次更新的时间（不管谁更新的）；opened 是用户刚点开或点了刷新。"""
    asks = _asks(state, now)
    if is_limited(state, "claude", now) or len(asks) >= MAX_PER_HOUR:
        return False
    since_ask = now - asks[-1] if asks else HOUR
    if since_ask < FRESH:
        return False
    is_fresh = 0 <= now - (updated or 0) < FRESH
    # 分类明细和 Claude Duet 的用量只有接口才有，所以就算 Claude Code 一直在送新数字，到时间也要查
    return since_ask >= IDLE or (opened and not is_fresh)


def record_ask(state, now):
    state["claude_asks"] = _asks(state, now) + [now]


def forget_ask(state):
    """根本没连上（比如刚唤醒、网还没好）就不算次数，下一分钟再试，不用等 IDLE。"""
    state["claude_asks"] = (state.get("claude_asks") or [])[:-1]


def is_limited(state, key, now):
    # 等待不会超过 LIMITED_MAX，更久说明电脑时间被改过，不算
    return 0 < state.get(key + "_limited_until", 0) - now <= LIMITED_MAX


def record_limited(state, key, now):
    count = state.get(key + "_limited_count", 0) + 1
    state[key + "_limited_count"] = count
    state[key + "_limited_until"] = now + min(LIMITED_FIRST * 2 ** (count - 1), LIMITED_MAX)


def record_answered(state, key):
    state.pop(key + "_limited_count", None)
    state.pop(key + "_limited_until", None)
