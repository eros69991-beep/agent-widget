#!/usr/bin/env python3
"""主动查询额度：桌面小组件每分钟调用一次。
这样你在 Claude 客户端或 Antigravity 编辑器里聊天，圆环也会跟着变。

注意：两个接口都是非官方的（没有公开文档），随时可能失效。
失效时脚本静默退出，小组件继续用状态栏采集到的数据。

各家怎么查在 fetch_*.py 里，这里只管先查谁、多久查一次、出错怎么办。
"""
import os, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import claude_schedule
from common import load, load_acc_data, load_accounts, log_error, log_problem, save, sync_icloud
from fetch_accounts import _fetch_account
from fetch_common import failures, log
from fetch_keys import fetch_deepseek, fetch_glm, fetch_kimi, fetch_minimax, fetch_openrouter, fetch_siliconflow
from fetch_local import fetch_claude, fetch_codex, fetch_gemini
from fetch_web import (
    fetch_copilot, fetch_cursor, fetch_geminiapp, fetch_grokbot, fetch_muse, fetch_trae, fetch_windsurf,
    fetch_workbuddy,
)

STATE = "fetcher_state.json"
GEMINI_INTERVAL = 60           # 本地服务每分钟最多查一次
CODEX_INTERVAL = 120           # ChatGPT 接口每 2 分钟最多查一次
MUSE_INTERVAL = 120            # Muse 接口每 2 分钟最多查一次
GEMINIAPP_INTERVAL = 600       # Gemini App 要开一个隐藏网页去读，10 分钟一次就够
EXTRA_INTERVAL = 180           # Kimi / MiniMax / GLM / DeepSeek / Copilot / OpenRouter 每 3 分钟最多查一次


def due(state, key, interval):
    return time.time() >= state.get(key + "_next", 0) and time.time() - state.get(key + "_last", 0) >= interval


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


def _updated(data):
    return data.get("updated") if isinstance(data, dict) else None


def _fetch(who, read_data, fetch, *args):
    """查一家。碰到过问题、数字又没更新，才算没查到，记进 errors.log。"""
    failures.clear()
    before = _updated(read_data())
    _guard(who, fetch, *args)
    if failures and _updated(read_data()) == before:
        log_problem(who, ", ".join(dict.fromkeys(failures)))


def _fetch_if_due(state, key, who, interval, read_data, fetch, *args):
    if due(state, key, interval):
        state[key + "_last"] = time.time()
        _fetch(who, read_data, fetch, *args)
        save(STATE, state)   # 查完一家存一次，中途被关掉也不会从头再来


def main(opened=False):
    """opened：用户刚点开灵动岛或菜单栏，或者点了"立即刷新"。只影响 Claude，其他家照旧按时间查。"""
    state = load(STATE)
    _fetch("claude", lambda: load("claude.json"), _ask_claude, state, opened)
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
        _fetch_if_due(state, key, key, interval, lambda: load(f"{key}.json"), fetch, state)
    for acc in load_accounts():
        # 日志里只写是哪一家的附加账号，不写账号名
        _fetch_if_due(state, f"acc_{acc['id']}", f"acc_{acc['provider']}", EXTRA_INTERVAL,
                      lambda: load_acc_data(acc["id"]), _fetch_account, acc, state)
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
