#!/usr/bin/env python3
"""状态栏采集器：Claude Code / Antigravity CLI 每次刷新状态栏时调用。
从状态栏数据里取额度写进 ~/.agent-widget/；如果你原来有自己的状态栏命令，会原样调用它。
Claude Code 插件（claude-mod/）也用它存额度，参数是 claude-mod，数据格式和状态栏一样。"""
import json, os, subprocess, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import DATA_DIR, load, log_error, save, sync_icloud

kind = sys.argv[1] if len(sys.argv) > 1 else "claude"
from_mod = kind == "claude-mod"
raw = sys.stdin.read()
try:
    p = json.loads(raw)
except Exception:
    p = {}

m = p.get("model")
model = m.get("display_name") if isinstance(m, dict) else m
now = time.time()

try:
    if kind == "claude" or from_mod:
        rl = p.get("rate_limits") or {}
        if rl:
            old = load("claude.json")
            save("claude.json", {
                "updated": now, "source": "mod" if from_mod else "statusline", "model": model or old.get("model"),
                # 某个窗口暂时缺失时保留上一次的值（重置时间过了小组件会当作 100%）
                "five_hour": rl.get("five_hour") or old.get("five_hour"),
                "seven_day": rl.get("seven_day") or old.get("seven_day"),
                "seven_day_breakdown": old.get("seven_day_breakdown"),
                "extra_usage": old.get("extra_usage"),
                "duet": old.get("duet"),
            })
    else:
        if os.environ.get("AGENT_WIDGET_DEBUG"):
            save("gemini_last_payload.json", p)   # 调试用：保存原始数据
        q = p.get("quota")
        if q:
            save("gemini.json", {"updated": now, "source": "statusline", "model": model, "quota": q})
    sync_icloud()
except Exception as e:
    log_error("claude-mod" if from_mod else f"{kind} statusline", e)
    if from_mod:   # 插件会把这句写进 Claude Code 的调试日志；状态栏那边不能往外打印，会显示在用户的状态栏里
        sys.exit(f"{type(e).__name__}: {e}")

if from_mod:   # 插件没有状态栏要显示，也不能去运行用户原来的状态栏命令
    sys.exit(0)

prev = os.path.join(DATA_DIR, f"prev_{kind}.txt")
if os.path.exists(prev):
    cmd = open(prev).read().strip()
    if cmd:
        try:
            r = subprocess.run(cmd, shell=True, input=raw, capture_output=True, text=True, timeout=5)
            sys.stdout.write(r.stdout)
            sys.exit(0)
        except Exception as e:
            log_error(f"{kind} previous statusline", e)   # 用户原来的状态栏命令没跑成，下面显示模型名
print(model or "")
