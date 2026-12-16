#!/usr/bin/env python3
"""新手友好型智能任务编排器（Claude Code + Codex 双引擎难度路由）。

被 AgentWidget 的独立前台窗口（MuseLogin.app --orchestrator）调用：
  - --status      返回本机 Claude / Codex CLI 可用状态与小组件实时余量
  - --plan        用极省额低档评估任务：简单任务直通，复杂任务拆解为 2~5 步并给出大白话理由
  - --run-step    按指定引擎与档位执行单个子任务，支持失败自动升档，实时流式输出 JSONL
  - --synthesize  多步完成后汇总最终结果

仅使用本机已安装的官方 CLI（claude -p / codex exec），不另收 API 费，不持久化污染会话记录。
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
try:
    from common import load, load_acc_data, load_accounts, loc
except Exception:
    def loc(zh, en):
        return zh
    DATA_DIR = os.path.expanduser("~/.agent-widget")

    def load(name):
        try:
            with open(os.path.join(DATA_DIR, name)) as f:
                return json.load(f)
        except Exception:
            return {}

    def load_accounts():
        return []

    def load_acc_data(_aid):
        return {}


# 档位阶梯（从最省额到最强推理），weight 用于估算相对 Opus 高档的额度节省
TIER_ORDER = ["low", "medium", "high", "max"]
CLAUDE_TIERS = {
    "low":    {"model": "haiku",  "effort": "low",    "label": loc("轻档（Haiku · low）", "Light (Haiku · low)"),     "weight": 1.0},
    "medium": {"model": "sonnet", "effort": "medium", "label": loc("中档（Sonnet · medium）", "Medium (Sonnet · medium)"), "weight": 3.5},
    "high":   {"model": "opus",   "effort": "high",   "label": loc("高档（Opus · high）", "High (Opus · high)"),     "weight": 11.0},
    "max":    {"model": "opus",   "effort": "max",    "label": loc("满档（Opus · max）", "Max (Opus · max)"),      "weight": 15.0},
}
CODEX_TIERS = {
    "low":    {"effort": "low",    "label": loc("轻档（Codex · low）", "Light (Codex · low)"),    "weight": 1.5},
    "medium": {"effort": "medium", "label": loc("中档（Codex · medium）", "Medium (Codex · medium)"), "weight": 4.0},
    "high":   {"effort": "high",   "label": loc("高档（Codex · high）", "High (Codex · high)"),   "weight": 10.0},
    "max":    {"effort": "high",   "label": loc("满档（Codex · high）", "Max (Codex · high)"),   "weight": 12.0},
}
AGY_TIERS = {
    "low":    {"model": "gemini-4-hydrogen-low", "effort": "low",    "label": loc("轻档（AGY Hydrogen · low）", "Light (AGY Hydrogen · low)"),    "weight": 1.0},
    "medium": {"model": "gemini-4-neon-medium",  "effort": "medium", "label": loc("中档（AGY Neon · medium）", "Medium (AGY Neon · medium)"),   "weight": 3.5},
    "high":   {"model": "gemini-4-neon-high",    "effort": "high",   "label": loc("高档（AGY Neon · high）", "High (AGY Neon · high)"),     "weight": 10.0},
    "max":    {"model": "gemini-4-neon-xhigh",   "effort": "max",    "label": loc("满档（AGY Neon · xhigh）", "Max (AGY Neon · xhigh)"),    "weight": 14.0},
}
BASELINE_WEIGHT = 11.0  # 以「全程无脑开 Opus high」作为省额对照基准


def _tier_map(eng):
    if eng == "agy":
        return AGY_TIERS
    if eng == "codex":
        return CODEX_TIERS
    return CLAUDE_TIERS


def _emit(obj):
    sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def _find_bin(name):
    extra_paths = [
        os.path.expanduser("~/.local/bin"),
        os.path.expanduser("~/.npm-global/bin"),
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin",
    ]
    env_path = os.environ.get("PATH", "")
    search_path = os.pathsep.join(extra_paths + ([env_path] if env_path else []))
    return shutil.which(name, path=search_path)


def _window_remaining(d, key):
    w = d.get(key) if isinstance(d, dict) else None
    if not isinstance(w, dict) or w.get("used_percentage") is None:
        return None
    reset = w.get("resets_at")
    if isinstance(reset, (int, float)) and time.time() > reset:
        return 100.0
    try:
        return round(max(0.0, min(100.0, 100.0 - float(w["used_percentage"]))), 1)
    except Exception:
        return None


def _claude_logged_in(config_dir=None):
    if config_dir:
        real = os.path.realpath(os.path.expanduser(config_dir))
        h = hashlib.sha256(real.encode("utf-8")).hexdigest()[:8]
        try:
            r = subprocess.run(
                ["security", "find-generic-password", "-s", f"Claude Code-credentials-{h}", "-w"],
                capture_output=True, text=True, timeout=3,
            )
            if r.returncode == 0 and r.stdout.strip():
                return True
        except Exception:
            pass
        return os.path.exists(os.path.join(real, ".credentials.json"))
    if os.path.exists(os.path.expanduser("~/.claude/.credentials.json")):
        return True
    try:
        r = subprocess.run(
            ["security", "find-generic-password", "-s", "Claude Code-credentials", "-w"],
            capture_output=True, text=True, timeout=3,
        )
        if r.returncode == 0 and r.stdout.strip():
            return True
    except Exception:
        pass
    d = load("claude.json")
    return bool(isinstance(d, dict) and (d.get("five_hour") or d.get("seven_day")))


def _codex_logged_in(config_dir=None):
    if config_dir:
        p = os.path.join(os.path.expanduser(config_dir), "auth.json")
        if os.path.exists(p):
            try:
                a = json.load(open(p))
                return bool(isinstance(a, dict) and (a.get("tokens") or a.get("OPENAI_API_KEY")))
            except Exception:
                pass
        return False
    auth_p = os.path.expanduser("~/.codex/auth.json")
    if os.path.exists(auth_p):
        try:
            a = json.load(open(auth_p))
            if isinstance(a, dict) and (a.get("tokens") or a.get("OPENAI_API_KEY")):
                return True
        except Exception:
            pass
    try:
        r = subprocess.run(
            ["security", "find-generic-password", "-s", "Codex Auth", "-w"],
            capture_output=True, text=True, timeout=3,
        )
        if r.returncode == 0 and r.stdout.strip():
            return True
    except Exception:
        pass
    return False


def _agy_bucket_rem(d, match):
    q = d.get("quota") if isinstance(d, dict) and isinstance(d.get("quota"), dict) else {}
    for k in sorted(q.keys()):
        kl = k.lower()
        if "gemini" in kl and any(m in kl for m in match):
            rf = q[k].get("remaining_fraction")
            if rf is not None:
                try:
                    return round(max(0.0, min(100.0, float(rf) * 100.0)), 1)
                except Exception:
                    pass
    return None


def _agy_logged_in(config_dir=None):
    agy_bin = _find_bin("agy")
    if not agy_bin:
        return False
    if not config_dir:
        gd = load("gemini.json")
        if isinstance(gd, dict) and isinstance(gd.get("quota"), dict) and gd["quota"]:
            return True
    else:
        if not os.path.isdir(os.path.expanduser(config_dir)):
            return False
    env = _clean_env(agy_home=config_dir)
    try:
        r = subprocess.run([agy_bin, "login", "--status"], capture_output=True, text=True, env=env, timeout=6)
        return r.returncode == 0
    except Exception:
        return False


def list_cli_accounts():
    """汇总所有本机已配置的 Claude / AGY / Codex 账号（默认主号 + accounts.json 附加号）。"""
    claude_bin = _find_bin("claude")
    agy_bin = _find_bin("agy")
    codex_bin = _find_bin("codex")
    cd = load("claude.json")
    gd = load("gemini.json")
    xd = load("codex.json")
    out = [
        {
            "id": "claude:default",
            "engine": "claude",
            "label": loc("Claude 主号", "Claude (main)"),
            "config_dir": "",
            "installed": bool(claude_bin),
            "logged_in": bool(claude_bin and _claude_logged_in()),
            "five_hour_rem": _window_remaining(cd, "five_hour"),
            "weekly_rem": _window_remaining(cd, "seven_day"),
        },
        {
            "id": "agy:default",
            "engine": "agy",
            "label": loc("AGY 主号", "AGY (main)"),
            "config_dir": "",
            "installed": bool(agy_bin),
            "logged_in": bool(agy_bin and _agy_logged_in()),
            "five_hour_rem": _agy_bucket_rem(gd, ("5h", "five")),
            "weekly_rem": _agy_bucket_rem(gd, ("week", "7d")),
        },
        {
            "id": "codex:default",
            "engine": "codex",
            "label": loc("Codex 主号", "Codex (main)"),
            "config_dir": "",
            "installed": bool(codex_bin),
            "logged_in": bool(codex_bin and _codex_logged_in()),
            "five_hour_rem": _window_remaining(xd, "five_hour"),
            "weekly_rem": _window_remaining(xd, "weekly"),
        },
    ]
    for acc in load_accounts():
        prov = str(acc.get("provider") or "").lower()
        if prov not in ("claude", "codex", "gemini", "agy"):
            continue
        aid = str(acc["id"])
        lbl = str(acc.get("label") or aid)
        cdir = os.path.expanduser(str(acc.get("config_dir") or ""))
        d = load_acc_data(aid)
        if prov == "claude":
            out.append({
                "id": f"claude:{aid}",
                "engine": "claude",
                "label": f"Claude · {lbl}",
                "config_dir": cdir,
                "installed": bool(claude_bin),
                "logged_in": bool(claude_bin and _claude_logged_in(cdir)),
                "five_hour_rem": _window_remaining(d, "five_hour"),
                "weekly_rem": _window_remaining(d, "seven_day"),
            })
        elif prov in ("gemini", "agy"):
            has_q = isinstance(d, dict) and isinstance(d.get("quota"), dict) and bool(d["quota"])
            out.append({
                "id": f"agy:{aid}",
                "engine": "agy",
                "label": f"AGY · {lbl}",
                "config_dir": cdir,
                "installed": bool(agy_bin),
                "logged_in": bool(agy_bin and (has_q or _agy_logged_in(cdir))),
                "five_hour_rem": _agy_bucket_rem(d, ("5h", "five")),
                "weekly_rem": _agy_bucket_rem(d, ("week", "7d")),
            })
        else:
            out.append({
                "id": f"codex:{aid}",
                "engine": "codex",
                "label": f"Codex · {lbl}",
                "config_dir": cdir,
                "installed": bool(codex_bin),
                "logged_in": bool(codex_bin and _codex_logged_in(cdir)),
                "five_hour_rem": _window_remaining(d, "five_hour"),
                "weekly_rem": _window_remaining(d, "weekly"),
            })
    return out


def _pick_best_account(accounts, engine_filter=None, exclude_ids=()):
    cands = [a for a in accounts if a["logged_in"] and a["id"] not in exclude_ids]
    if engine_filter in ("claude", "agy", "codex"):
        same = [a for a in cands if a["engine"] == engine_filter]
        if same:
            cands = same
    if not cands:
        return None
    def score(a):
        r5 = a["five_hour_rem"] if a["five_hour_rem"] is not None else 50.0
        rw = a["weekly_rem"] if a["weekly_rem"] is not None else 50.0
        healthy = 1 if r5 > 15 else 0
        pref = 2 if a["engine"] == "claude" else (1 if a["engine"] == "agy" else 0)
        return (healthy, r5, rw, pref)
    return max(cands, key=score)


def get_status():
    accounts = list_cli_accounts()
    claude_accs = [a for a in accounts if a["engine"] == "claude"]
    agy_accs = [a for a in accounts if a["engine"] == "agy"]
    codex_accs = [a for a in accounts if a["engine"] == "codex"]
    best_c = _pick_best_account(claude_accs) or claude_accs[0]
    best_a = _pick_best_account(agy_accs) or agy_accs[0]
    best_x = _pick_best_account(codex_accs) or codex_accs[0]
    best_all = _pick_best_account(accounts)

    recommended = best_all["engine"] if best_all else "claude"
    rec_acc_id = best_all["id"] if best_all else "claude:default"
    reason = ""
    if best_all and best_all["id"] != "claude:default":
        c0 = claude_accs[0]
        if c0["logged_in"] and c0["five_hour_rem"] is not None and c0["five_hour_rem"] <= 15:
            reason = loc(f"Claude 主号 5h 仅剩 {int(round(c0['five_hour_rem']))}%，已自动优先推荐余量更足的「{best_all['label']}」。", f"Your main Claude account has only {int(round(c0['five_hour_rem']))}% of its 5-hour limit left, so {best_all['label']} is suggested instead.")
        elif not c0["logged_in"]:
            reason = loc(f"默认使用已登录的「{best_all['label']}」。", f"Using {best_all['label']} (signed in).")
    elif best_all and best_all["five_hour_rem"] is not None and best_all["five_hour_rem"] <= 15:
        reason = loc(f"提醒：「{best_all['label']}」5h 仅剩 {int(round(best_all['five_hour_rem']))}%，建议优先保留轻档或添加备用号分流。", f"Heads up: {best_all['label']} has only {int(round(best_all['five_hour_rem']))}% of its 5-hour limit left. Stick to Light, or add a backup account.")

    return {
        "claude": {
            "installed": best_c["installed"],
            "path": _find_bin("claude") or "",
            "logged_in": any(a["logged_in"] for a in claude_accs),
            "five_hour_rem": best_c["five_hour_rem"],
            "weekly_rem": best_c["weekly_rem"],
            "count": sum(1 for a in claude_accs if a["logged_in"]),
        },
        "agy": {
            "installed": best_a["installed"],
            "path": _find_bin("agy") or "",
            "logged_in": any(a["logged_in"] for a in agy_accs),
            "five_hour_rem": best_a["five_hour_rem"],
            "weekly_rem": best_a["weekly_rem"],
            "count": sum(1 for a in agy_accs if a["logged_in"]),
        },
        "codex": {
            "installed": best_x["installed"],
            "path": _find_bin("codex") or "",
            "logged_in": any(a["logged_in"] for a in codex_accs),
            "five_hour_rem": best_x["five_hour_rem"],
            "weekly_rem": best_x["weekly_rem"],
            "count": sum(1 for a in codex_accs if a["logged_in"]),
        },
        "accounts": accounts,
        "recommended_engine": recommended,
        "recommended_account": rec_acc_id,
        "notice": reason,
    }


def _clean_env(claude_dir=None, codex_dir=None, agy_home=None):
    env = os.environ.copy()
    extra = [os.path.expanduser("~/.local/bin"), os.path.expanduser("~/.npm-global/bin"), "/opt/homebrew/bin", "/usr/local/bin"]
    env["PATH"] = os.pathsep.join(extra + [env.get("PATH", "")])
    env.pop("CLAUDECODE", None)
    if claude_dir:
        env["CLAUDE_CONFIG_DIR"] = os.path.realpath(os.path.expanduser(claude_dir))
    else:
        env.pop("CLAUDE_CONFIG_DIR", None)
    if codex_dir:
        env["CODEX_HOME"] = os.path.realpath(os.path.expanduser(codex_dir))
    else:
        env.pop("CODEX_HOME", None)
    if agy_home:
        env["HOME"] = os.path.realpath(os.path.expanduser(agy_home))
    return env


def _extract_json_block(text):
    """从模型输出中稳健提取 JSON 对象。"""
    if not text:
        return None
    s = text.strip()
    # 1. 直接解析
    try:
        o = json.loads(s)
        if isinstance(o, dict):
            return o
    except Exception:
        pass
    # 2. ```json ... ``` 代码块
    m = re.search(r"```(?:json)?\s*(\{[\s\S]*?\})\s*```", s)
    if m:
        try:
            o = json.loads(m.group(1))
            if isinstance(o, dict):
                return o
        except Exception:
            pass
    # 3. 最外层大括号
    start = s.find("{")
    end = s.rfind("}")
    if start != -1 and end > start:
        try:
            o = json.loads(s[start:end + 1])
            if isinstance(o, dict):
                return o
        except Exception:
            pass
    return None


def _run_claude_once(prompt, difficulty, cwd=None, allow_edits=False, no_tools=False, timeout=240, config_dir=None):
    claude_bin = _find_bin("claude")
    if not claude_bin:
        return {"ok": False, "error": loc("未找到 claude 命令行，请先安装并登录 Claude Code。", "Couldn\'t find the claude command. Install Claude Code and sign in first.")}
    tier = CLAUDE_TIERS.get(difficulty, CLAUDE_TIERS["medium"])
    cmd = [
        claude_bin, "-p",
        "--model", tier["model"],
        "--effort", tier["effort"],
        "--output-format", "json",
        "--no-session-persistence",
        "--permission-prompts", "none",
    ]
    if no_tools:
        cmd += ["--tools", ""]
    elif allow_edits and cwd and os.path.isdir(cwd):
        cmd += ["--permission-mode", "acceptEdits"]
    else:
        cmd += ["--permission-mode", "plan"]

    run_cwd = cwd if (cwd and os.path.isdir(cwd)) else os.path.expanduser("~")
    t0 = time.time()
    try:
        r = subprocess.run(
            cmd,
            input=prompt,
            capture_output=True,
            text=True,
            cwd=run_cwd,
            env=_clean_env(claude_dir=config_dir),
            timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return {"ok": False, "error": loc(f"执行超时（>{timeout}s）", f"Timed out (>{timeout}s)"), "duration_s": round(time.time() - t0, 1)}
    except Exception as e:
        return {"ok": False, "error": str(e), "duration_s": round(time.time() - t0, 1)}

    dur = round(time.time() - t0, 1)
    raw = (r.stdout or "").strip()
    data = _extract_json_block(raw)
    if isinstance(data, dict) and ("result" in data or "is_error" in data):
        is_err = bool(data.get("is_error"))
        res_text = str(data.get("result") or "").strip()
        usage = data.get("usage") if isinstance(data.get("usage"), dict) else {}
        cost = float(data.get("total_cost_usd") or 0.0)
        in_tok = int(usage.get("input_tokens") or 0) + int(usage.get("cache_read_input_tokens") or 0) + int(usage.get("cache_creation_input_tokens") or 0)
        out_tok = int(usage.get("output_tokens") or 0)
        if r.returncode != 0 or is_err or not res_text:
            return {
                "ok": False,
                "error": res_text or (r.stderr or "").strip() or loc(f"Claude 退出码 {r.returncode}", f"Claude exited with code {r.returncode}"),
                "duration_s": dur,
                "cost_usd": cost,
                "input_tokens": in_tok,
                "output_tokens": out_tok,
            }
        return {
            "ok": True,
            "text": res_text,
            "duration_s": dur,
            "cost_usd": cost,
            "input_tokens": in_tok,
            "output_tokens": out_tok,
            "weight": tier["weight"],
        }

    if r.returncode == 0 and raw:
        return {"ok": True, "text": raw, "duration_s": dur, "cost_usd": 0.0, "input_tokens": 0, "output_tokens": 0, "weight": tier["weight"]}
    err = (r.stderr or raw or loc(f"Claude 退出码 {r.returncode}", f"Claude exited with code {r.returncode}")).strip()
    return {"ok": False, "error": err[:500], "duration_s": dur, "cost_usd": 0.0, "input_tokens": 0, "output_tokens": 0}


def _run_codex_once(prompt, difficulty, cwd=None, allow_edits=False, no_tools=False, timeout=240, config_dir=None):
    codex_bin = _find_bin("codex")
    if not codex_bin:
        return {"ok": False, "error": loc("未找到 codex 命令行，请先安装并在终端运行 codex login。", "Couldn\'t find the codex command. Install it and run codex login in Terminal first.")}
    tier = CODEX_TIERS.get(difficulty, CODEX_TIERS["medium"])
    run_cwd = cwd if (cwd and os.path.isdir(cwd)) else os.path.expanduser("~")
    sandbox = "workspace-write" if (allow_edits and not no_tools and cwd and os.path.isdir(cwd)) else "read-only"
    cmd = [
        codex_bin, "exec",
        "-c", f"model_reasoning_effort={tier['effort']}",
        "-s", sandbox,
        "--ephemeral",
        "--skip-git-repo-check",
        "--json",
        "-C", run_cwd,
        "-",
    ]
    t0 = time.time()
    try:
        r = subprocess.run(
            cmd,
            input=prompt,
            capture_output=True,
            text=True,
            cwd=run_cwd,
            env=_clean_env(codex_dir=config_dir),
            timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return {"ok": False, "error": loc(f"Codex 执行超时（>{timeout}s）", f"Codex timed out (>{timeout}s)"), "duration_s": round(time.time() - t0, 1)}
    except Exception as e:
        return {"ok": False, "error": str(e), "duration_s": round(time.time() - t0, 1)}

    dur = round(time.time() - t0, 1)
    messages = []
    in_tok = 0
    out_tok = 0
    err_msg = ""
    for line in (r.stdout or "").splitlines():
        line = line.strip()
        if not line.startswith("{"):
            continue
        try:
            ev = json.loads(line)
        except Exception:
            continue
        etype = str(ev.get("type") or "")
        if etype == "item.completed":
            item = ev.get("item") if isinstance(ev.get("item"), dict) else {}
            if item.get("type") in ("agent_message", "message") and item.get("text"):
                messages.append(str(item["text"]))
        elif etype == "turn.completed":
            u = ev.get("usage") if isinstance(ev.get("usage"), dict) else {}
            in_tok += int(u.get("input_tokens") or 0) + int(u.get("cached_input_tokens") or 0)
            out_tok += int(u.get("output_tokens") or 0)
        elif etype in ("error", "turn.failed"):
            err_msg = str(ev.get("message") or (ev.get("error") or {}).get("message") or err_msg)

    text = "\n\n".join(m.strip() for m in messages if m.strip()).strip()
    if r.returncode != 0 or not text:
        err = err_msg or (r.stderr or "").strip() or loc(f"Codex 退出码 {r.returncode}（请确认已运行 codex login）", f"Codex exited with code {r.returncode} (make sure you ran codex login)")
        return {"ok": False, "error": err[:500], "duration_s": dur, "cost_usd": 0.0, "input_tokens": in_tok, "output_tokens": out_tok}
    return {
        "ok": True,
        "text": text,
        "duration_s": dur,
        "cost_usd": 0.0,
        "input_tokens": in_tok,
        "output_tokens": out_tok,
        "weight": tier["weight"],
    }


def _run_agy_once(prompt, difficulty, cwd=None, allow_edits=False, no_tools=False, timeout=240, config_dir=None):
    agy_bin = _find_bin("agy")
    if not agy_bin:
        return {"ok": False, "error": loc("未找到 agy 命令行，请先安装并运行 agy login。", "Couldn\'t find the agy command. Install it and run agy login first.")}
    tier = AGY_TIERS.get(difficulty, AGY_TIERS["medium"])
    mode = "accept-edits" if (allow_edits and not no_tools and cwd and os.path.isdir(cwd)) else "plan"
    cmd = [
        agy_bin,
        "--model", tier["model"],
        "--effort", tier["effort"],
        "--mode", mode,
        "--output-format", "json",
        "--disable-slash-commands",
    ]
    if cwd and os.path.isdir(cwd):
        cmd += ["--add-dir", cwd]
    # 新版 agy 的 -p 必须直接带上提示词（不再从标准输入读取），所以放在最后并紧跟提示词
    cmd += ["-p", prompt]
    run_cwd = cwd if (cwd and os.path.isdir(cwd)) else os.path.expanduser("~")
    t0 = time.time()
    try:
        r = subprocess.run(
            cmd,
            input="",
            capture_output=True,
            text=True,
            cwd=run_cwd,
            env=_clean_env(agy_home=config_dir),
            timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return {"ok": False, "error": loc(f"AGY 执行超时（>{timeout}s）", f"AGY timed out (>{timeout}s)"), "duration_s": round(time.time() - t0, 1)}
    except Exception as e:
        return {"ok": False, "error": str(e), "duration_s": round(time.time() - t0, 1)}

    dur = round(time.time() - t0, 1)
    raw = (r.stdout or "").strip()
    data = _extract_json_block(raw)
    if isinstance(data, dict) and ("response" in data or "status" in data):
        ok_status = str(data.get("status") or "").upper() in ("SUCCESS", "OK", "")
        res_text = str(data.get("response") or "").strip()
        usage = data.get("usage") if isinstance(data.get("usage"), dict) else {}
        in_tok = int(usage.get("input_tokens") or 0) + int(usage.get("cache_read_tokens") or 0)
        out_tok = int(usage.get("output_tokens") or 0) + int(usage.get("thinking_tokens") or 0)
        if r.returncode != 0 or not ok_status or not res_text:
            return {
                "ok": False,
                "error": res_text or (r.stderr or "").strip() or loc(f"AGY 退出码 {r.returncode}", f"AGY exited with code {r.returncode}"),
                "duration_s": dur, "cost_usd": 0.0, "input_tokens": in_tok, "output_tokens": out_tok,
            }
        return {
            "ok": True, "text": res_text, "duration_s": dur, "cost_usd": 0.0,
            "input_tokens": in_tok, "output_tokens": out_tok, "weight": tier["weight"],
        }
    if r.returncode == 0 and raw:
        return {"ok": True, "text": raw, "duration_s": dur, "cost_usd": 0.0, "input_tokens": 0, "output_tokens": 0, "weight": tier["weight"]}
    err = (r.stderr or raw or loc(f"AGY 退出码 {r.returncode}", f"AGY exited with code {r.returncode}")).strip()
    return {"ok": False, "error": err[:500], "duration_s": dur, "cost_usd": 0.0, "input_tokens": 0, "output_tokens": 0}


def _normalize_tier(t):
    s = str(t or "").strip().lower()
    if s in ("low", "easy", "simple", "轻", "低", "简单"):
        return "low"
    if s in ("medium", "mid", "normal", "中", "中等"):
        return "medium"
    if s in ("high", "hard", "complex", "高", "困难"):
        return "high"
    if s in ("max", "xhigh", "extreme", "满", "最高"):
        return "max"
    return "medium"


def normalize_plan(raw_plan, task, default_engine="claude", available_engines=("claude",)):
    """清洗并校验路由器生成的任务拆解方案。"""
    if not isinstance(raw_plan, dict):
        return {
            "mode": "direct",
            "summary": loc("任务较聚焦，直接一步完成更省额度。", "The task is focused, so doing it in one step uses less quota."),
            "steps": [{
                "id": 1,
                "title": loc("直接完成任务", "Do the task"),
                "prompt": task,
                "difficulty": "medium",
                "engine": default_engine,
                "reason": loc("使用均衡中档直接处理，避免多余的拆解开销。", "Using the balanced Medium level directly, with no extra planning cost."),
            }],
        }

    steps_in = raw_plan.get("steps")
    if not isinstance(steps_in, list) or not steps_in:
        steps_in = [{
            "title": loc("直接完成任务", "Do the task"),
            "prompt": task,
            "difficulty": raw_plan.get("difficulty") or "low",
            "engine": default_engine,
            "reason": raw_plan.get("reason") or loc("简单任务无需拆解，直通执行最省额度。", "Simple task, no need to split it up. Running it directly uses the least quota."),
        }]

    steps_out = []
    for idx, st in enumerate(steps_in[:5], 1):
        if not isinstance(st, dict):
            continue
        diff = _normalize_tier(st.get("difficulty"))
        eng = str(st.get("engine") or default_engine).strip().lower()
        if eng not in available_engines:
            eng = default_engine
        title = str(st.get("title") or loc(f"步骤 {idx}", f"Step {idx}")).strip()[:40]
        pr = str(st.get("prompt") or task).strip()
        reason = str(st.get("reason") or "").strip()
        if not reason:
            reason_map = {
                "low": loc("这一步属于整理、检索或基础改写，用轻档就能搞定，省下主额度。", "This step is sorting, looking things up or simple rewriting. Light can handle it and saves your main quota."),
                "medium": loc("需要一定代码或逻辑理解，用均衡中档兼顾质量与省额。", "This needs some code or logic understanding, so Medium balances quality and quota."),
                "high": loc("涉及复杂分析、排错或架构决策，直接给高档保证一次做对。", "This involves complex analysis, debugging or design decisions, so High gets it right the first time."),
                "max": loc("高难度疑难攻坚，启用满档深度思考。", "A very hard problem, so Max thinks it through."),
            }
            reason = reason_map[diff]
        steps_out.append({
            "id": idx,
            "title": title,
            "prompt": pr,
            "difficulty": diff,
            "engine": eng,
            "reason": reason,
        })

    if not steps_out:
        steps_out = [{
            "id": 1,
            "title": loc("直接完成任务", "Do the task"),
            "prompt": task,
            "difficulty": "medium",
            "engine": default_engine,
            "reason": loc("默认中档直通执行。", "Running at Medium by default."),
        }]

    mode = "direct" if len(steps_out) == 1 else "split"
    summary = str(raw_plan.get("summary") or "").strip()
    if not summary:
        summary = loc("任务较简单，直接一步直通（不浪费拆解额度）。", "A simple task, done in one step (no quota spent on planning).") if mode == "direct" else loc(f"已按难度拆成 {len(steps_out)} 步，简单活给轻档、难活给高档。", f"Split into {len(steps_out)} steps by difficulty: easy parts at Light, hard parts at High.")
    return {"mode": mode, "summary": summary, "steps": steps_out}


def estimate_savings(steps_metrics):
    """估算相对「全程无脑用 Opus high」节省了多少额度百分比。"""
    if not steps_metrics:
        return {"saved_pct": 0, "actual_units": 0.0, "baseline_units": 0.0}
    actual_units = 0.0
    baseline_units = 0.0
    for m in steps_metrics:
        toks = max(500, int(m.get("output_tokens") or 0) + int(m.get("input_tokens") or 0) // 4)
        scale = toks / 1000.0
        w = float(m.get("weight") or 3.5)
        actual_units += scale * w
        baseline_units += scale * BASELINE_WEIGHT
    if baseline_units <= 0:
        return {"saved_pct": 0, "actual_units": 0.0, "baseline_units": 0.0}
    saved = max(0, min(95, int(round((1.0 - actual_units / baseline_units) * 100.0))))
    return {
        "saved_pct": saved,
        "actual_units": round(actual_units, 1),
        "baseline_units": round(baseline_units, 1),
    }


def cmd_plan(req):
    task = str(req.get("task") or "").strip()
    if not task:
        _emit({"ok": False, "error": loc("任务内容不能为空", "Please describe a task")})
        return
    st = get_status()
    avail = []
    if st["claude"]["logged_in"]:
        avail.append("claude")
    if st["agy"]["logged_in"]:
        avail.append("agy")
    if st["codex"]["logged_in"]:
        avail.append("codex")
    if not avail:
        _emit({"ok": False, "error": loc("未检测到已登录的 Claude Code / Antigravity (agy) / Codex CLI，请先在终端登录任意一个。", "No signed-in Claude Code, Antigravity (agy) or Codex CLI found. Sign in to one of them in Terminal first.")})
        return

    pref = str(req.get("preferred_engine") or "auto").lower()
    pref_acc = str(req.get("preferred_account") or "auto")
    all_accs = st.get("accounts") or []
    chosen_acc = None
    if pref_acc != "auto":
        chosen_acc = next((a for a in all_accs if a["id"] == pref_acc and a["logged_in"]), None)
    if not chosen_acc:
        chosen_acc = _pick_best_account(all_accs, engine_filter=pref if pref in avail else None)
    default_eng = chosen_acc["engine"] if chosen_acc else (pref if pref in avail else avail[0])
    default_cdir = chosen_acc["config_dir"] if chosen_acc else ""
    default_acc_id = chosen_acc["id"] if chosen_acc else f"{default_eng}:default"

    cwd = str(req.get("cwd") or "").strip()
    allow_edits = bool(req.get("allow_edits"))
    allow_split = bool(req.get("allow_split", False))
    cwd_hint = f"目标工作目录：{cwd}（{'允许修改文件' if allow_edits else '只读分析，禁止改文件'}）" if cwd else "无指定目录（纯问答/文案/分析任务）"

    if allow_split:
        split_rule = """1. 默认优先单步（mode="direct"、1个步骤）以完整复用上下文缓存（Prompt Cache）；
2. 只有当任务明确包含两件完全不同性质、且前一步能大幅压缩上下文的大活（例如：先扫描大量日志提炼摘要，再排查复杂并发死锁）时，才拆成最多 2~3 个步骤（mode="split"）；不要把一个连贯的建站/开发任务强拆成多步来回切模型。"""
    else:
        split_rule = """1. 必须返回 mode="direct" 且 steps 只有【1 个步骤】！不要拆分步骤，让单个最合适档位的模型一口气完成，完整吃满上下文缓存（Prompt Cache）最省额度。"""

    out_lang = loc("简体中文", "English（英文）")
    planner_prompt = f"""你是面向新手的「AI 缓存友好型省额路由器」。请评估用户任务的整体难度，选出最划算的档位，输出严格 JSON（不要输出任何额外说明或 Markdown 以外文字）：

规则：
{split_rule}
3. 难度分级（difficulty）：
   - "low"：改文案、翻译、格式化、简单问答、写注释、轻量脚本（最省额度，Claude=Haiku low / AGY=Gemini 4 Hydrogen low）
   - "medium"：搭前端页面、常规功能开发、写单测、阅读理解中等逻辑、总结报告（均衡主力，Claude=Sonnet medium / AGY=Gemini 4 Neon medium）
   - "high"：复杂 Bug 排查、架构设计、多文件深度重构、复杂推理（Claude=Opus high / AGY=Gemini 4 Neon high）
   - "max"：极难底层并发/算法攻坚（谨慎使用，Claude=Opus max / AGY=Gemini 4 Neon xhigh）
4. 每个步骤的 reason 必须用「新手一眼能懂的大白话（15~34字）」解释为什么选这个具体档位，以及为什么整单直通更省缓存。
5. 可用引擎列表：{json.dumps(avail)}，默认引擎："{default_eng}"。
6. summary、title、reason 三个字段必须使用{out_lang}书写。

输出 JSON 格式：
{{
  "mode": "direct" 或 "split",
  "summary": "一句话总结方案（20字以内）",
  "steps": [
    {{
      "title": "简短任务名（4~12字）",
      "difficulty": "low|medium|high|max",
      "engine": "{default_eng}",
      "reason": "大白话解释为什么选这个档位",
      "prompt": "发给执行模型的清晰指令（直接基于用户原任务）"
    }}
  ]
}}

上下文：{cwd_hint}
用户任务：
{task}
"""
    if default_eng == "claude":
        res = _run_claude_once(planner_prompt, "low", cwd=None, allow_edits=False, no_tools=True, timeout=60, config_dir=default_cdir)
    elif default_eng == "agy":
        res = _run_agy_once(planner_prompt, "low", cwd=None, allow_edits=False, no_tools=True, timeout=60, config_dir=default_cdir)
    else:
        res = _run_codex_once(planner_prompt, "low", cwd=None, allow_edits=False, no_tools=True, timeout=60, config_dir=default_cdir)

    if not res.get("ok"):
        # 规划器失败时兜底返回单步直通方案，不卡死用户
        fallback = normalize_plan(None, task, default_engine=default_eng, available_engines=tuple(avail))
        for s in fallback["steps"]:
            s["account_id"] = default_acc_id
        fallback["warning"] = loc(f"自动评估暂未响应（{res.get('error', '')}），已自动回退为单步均衡方案。", f"Couldn't get a plan right now ({res.get('error', '')}). Falling back to one step at Medium.")
        _emit({"ok": True, "plan": fallback, "planner_usage": {"cost_usd": 0.0, "duration_s": res.get("duration_s", 0)}})
        return

    parsed = _extract_json_block(res.get("text", ""))
    plan = normalize_plan(parsed, task, default_engine=default_eng, available_engines=tuple(avail))
    if not allow_split and len(plan["steps"]) > 1:
        # 强制整单直通，避免切模型导致 Prompt Cache 失效
        max_rank = max(TIER_ORDER.index(s["difficulty"]) for s in plan["steps"])
        best_diff = TIER_ORDER[max_rank]
        plan = {
            "mode": "direct",
            "summary": plan.get("summary") or loc("整单直通，吃满上下文缓存", "One step, reusing the context cache"),
            "steps": [{
                "id": 1,
                "title": plan["steps"][0]["title"],
                "prompt": task,
                "difficulty": best_diff,
                "engine": default_eng,
                "reason": loc("整单交给单一最合适档位一口气完成，避免切模型导致缓存失效、更省额度。", "One model at the right level does the whole task in one go. Switching models would throw away the cache, so this uses less quota."),
            }],
        }
    for s in plan["steps"]:
        s["account_id"] = default_acc_id if s["engine"] == default_eng else (
            (_pick_best_account(all_accs, engine_filter=s["engine"]) or {}).get("id") or f"{s['engine']}:default"
        )
    _emit({
        "ok": True,
        "plan": plan,
        "planner_usage": {
            "cost_usd": res.get("cost_usd", 0.0),
            "input_tokens": res.get("input_tokens", 0),
            "output_tokens": res.get("output_tokens", 0),
            "duration_s": res.get("duration_s", 0.0),
            "weight": 1.0,
        },
    })


def _next_tier(cur):
    try:
        idx = TIER_ORDER.index(cur)
        if idx + 1 < len(TIER_ORDER):
            return TIER_ORDER[idx + 1]
    except ValueError:
        pass
    return None


def _is_rate_limit_error(err_str):
    s = str(err_str or "").lower()
    return any(k in s for k in ("rate limit", "rate_limit", "429", "usage limit", "limit reached", "overloaded", "too many requests", "quota", "credit balance"))


def cmd_run_step(req):
    step = req.get("step") if isinstance(req.get("step"), dict) else {}
    task = str(req.get("task") or "").strip()
    prev_ctx = str(req.get("prev_context") or "").strip()
    cwd = str(req.get("cwd") or "").strip()
    allow_edits = bool(req.get("allow_edits"))
    auto_upgrade = bool(req.get("auto_upgrade", True))

    diff = _normalize_tier(step.get("difficulty"))
    eng = str(step.get("engine") or "claude").strip().lower()
    if eng not in ("claude", "agy", "codex"):
        eng = "claude"
    req_acc_id = str(step.get("account_id") or "auto")
    all_accs = list_cli_accounts()
    cur_acc = None
    if req_acc_id != "auto":
        cur_acc = next((a for a in all_accs if a["id"] == req_acc_id and a["logged_in"]), None)
    if not cur_acc:
        cur_acc = _pick_best_account(all_accs, engine_filter=eng) or _pick_best_account(all_accs)
    if cur_acc:
        eng = cur_acc["engine"]
    cdir = cur_acc["config_dir"] if cur_acc else ""
    acc_label = cur_acc["label"] if cur_acc else (loc("Claude 主号", "Claude (main)") if eng == "claude" else (loc("AGY 主号", "AGY (main)") if eng == "agy" else loc("Codex 主号", "Codex (main)")))
    acc_id = cur_acc["id"] if cur_acc else f"{eng}:default"

    step_prompt = str(step.get("prompt") or task).strip()
    title = str(step.get("title") or loc("执行步骤", "Run step")).strip()

    full_prompt = f"用户总目标：\n{task}\n\n"
    if prev_ctx:
        full_prompt += f"前面已完成步骤的结果摘要（请直接基于此继续）：\n{prev_ctx[:6000]}\n\n"
    full_prompt += f"当前步骤（{title}）：\n{step_prompt}\n\n" + loc("请用简洁清晰的中文给出结果。", "Answer clearly and concisely in English.")
    if not allow_edits and cwd:
        full_prompt += "\n注意：当前处于只读安全模式，不要修改磁盘文件，仅给出分析或建议代码。"

    tier_info = _tier_map(eng)[diff]
    _emit({"event": "start", "engine": eng, "account_id": acc_id, "account_label": acc_label, "difficulty": diff, "tier_label": tier_info["label"]})

    def _exec_on(target_eng, target_diff, target_cdir):
        if target_eng == "agy":
            fn = _run_agy_once
        elif target_eng == "codex":
            fn = _run_codex_once
        else:
            fn = _run_claude_once
        no_tools = not bool(cwd and os.path.isdir(cwd))
        return fn(full_prompt, target_diff, cwd=cwd, allow_edits=allow_edits, no_tools=no_tools, config_dir=target_cdir)

    res = _exec_on(eng, diff, cdir)

    upgraded = False
    switched_account = False
    final_diff = diff
    total_cost = float(res.get("cost_usd") or 0.0)
    total_in = int(res.get("input_tokens") or 0)
    total_out = int(res.get("output_tokens") or 0)
    total_dur = float(res.get("duration_s") or 0.0)

    # 1. 若命中限流 / 额度不足，自动切到余量最足的备用号无缝续跑
    if (not res.get("ok")) and _is_rate_limit_error(res.get("error")):
        alt = _pick_best_account(all_accs, engine_filter=eng, exclude_ids=(acc_id,)) or _pick_best_account(all_accs, exclude_ids=(acc_id,))
        if alt:
            _emit({
                "event": "switching_account",
                "from": acc_label,
                "to": alt["label"],
                "account_id": alt["id"],
                "engine": alt["engine"],
                "why": loc(f"「{acc_label}」触发限流，已自动切到「{alt['label']}」无缝继续…", f"{acc_label} hit a usage limit. Switched to {alt['label']} to keep going…"),
            })
            eng = alt["engine"]
            cdir = alt["config_dir"]
            acc_label = alt["label"]
            acc_id = alt["id"]
            switched_account = True
            res2 = _exec_on(eng, diff, cdir)
            total_cost += float(res2.get("cost_usd") or 0.0)
            total_in += int(res2.get("input_tokens") or 0)
            total_out += int(res2.get("output_tokens") or 0)
            total_dur = round(total_dur + float(res2.get("duration_s") or 0.0), 1)
            res = res2

    # 2. 低档做砸自动升档重跑（仅在 auto_upgrade=True 且当前低于 high 时触发）
    if (not res.get("ok")) and auto_upgrade and diff in ("low", "medium"):
        nxt = _next_tier(diff)
        if nxt:
            nxt_info = _tier_map(eng)[nxt]
            _emit({
                "event": "upgrading",
                "from": diff,
                "to": nxt,
                "tier_label": nxt_info["label"],
                "why": loc(f"当前档位执行失败（{str(res.get('error') or '')[:80]}），已自动升到{nxt_info['label']}重做…", f"This level failed ({str(res.get('error') or '')[:80]}). Retrying at {nxt_info['label']}…"),
            })
            res2 = _exec_on(eng, nxt, cdir)
            total_cost += float(res2.get("cost_usd") or 0.0)
            total_in += int(res2.get("input_tokens") or 0)
            total_out += int(res2.get("output_tokens") or 0)
            total_dur = round(total_dur + float(res2.get("duration_s") or 0.0), 1)
            res = res2
            final_diff = nxt
            upgraded = True

    final_info = _tier_map(eng)[final_diff]
    _emit({
        "event": "done",
        "ok": bool(res.get("ok")),
        "text": res.get("text", ""),
        "error": res.get("error", ""),
        "engine": eng,
        "account_id": acc_id,
        "account_label": acc_label,
        "switched_account": switched_account,
        "difficulty": final_diff,
        "tier_label": final_info["label"],
        "upgraded": upgraded,
        "cost_usd": round(total_cost, 5),
        "input_tokens": total_in,
        "output_tokens": total_out,
        "duration_s": total_dur,
        "weight": final_info["weight"],
    })


def cmd_synthesize(req):
    """本地零消耗拼接各步结果（不再额外消耗一次 LLM 汇总调用）。"""
    results = req.get("results") if isinstance(req.get("results"), list) else []
    if not results:
        _emit({"ok": False, "error": loc("没有可汇总的步骤结果", "No step results to combine")})
        return
    if len(results) == 1:
        _emit({"ok": True, "text": str(results[0].get("text") or ""), "cost_usd": 0.0, "input_tokens": 0, "output_tokens": 0, "duration_s": 0.0, "weight": 0.0})
        return
    parts = []
    for i, r in enumerate(results, 1):
        parts.append(loc(f"### 第 {i} 步 · {r.get('title', '')}（{r.get('tier_label', '')}）\n{str(r.get('text') or '').strip()}", f"### Step {i} · {r.get('title', '')} ({r.get('tier_label', '')})\n{str(r.get('text') or '').strip()}"))
    _emit({"ok": True, "text": "\n\n---\n\n".join(parts), "cost_usd": 0.0, "input_tokens": 0, "output_tokens": 0, "duration_s": 0.0, "weight": 0.0})


def main():
    args = sys.argv[1:]
    if "--status" in args:
        _emit(get_status())
        return
    raw_in = sys.stdin.read().strip() if not sys.stdin.isatty() else ""
    req = {}
    if raw_in:
        try:
            req = json.loads(raw_in)
        except Exception:
            req = {}
    if "--plan" in args:
        cmd_plan(req)
    elif "--run-step" in args:
        cmd_run_step(req)
    elif "--synthesize" in args:
        cmd_synthesize(req)
    else:
        _emit(get_status())


if __name__ == "__main__":
    main()
