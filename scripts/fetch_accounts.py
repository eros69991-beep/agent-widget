"""附加账号的额度查询：每家除了主账号，还可以再加几个账号。"""
import hashlib, json, os, subprocess, time, urllib.error, urllib.request

import claude_schedule
from common import ACC_DIR, save_acc_data
from fetch_common import NO_WEB_DATA, UNREADABLE, _epoch_any, _http_json, _keychain_get, _num_any, failed, failures, iso_to_epoch, log
from fetch_keys import (
    parse_deepseek, parse_glm, parse_kimi_balance, parse_kimi_coding, parse_minimax, parse_openrouter,
    parse_siliconflow,
)
from fetch_local import _codex_from_blob, claude_token, parse_codex
from fetch_web import parse_copilot, parse_cursor_summary, parse_muse


# ---------------- 多账号统一拉取（所有 17 家通用） ----------------

def claude_token_for_dir(config_dir):
    """按官方 CLAUDE_CONFIG_DIR 规则读取对应账号的 macOS 钥匙串（哈希后缀）或 .credentials.json。"""
    if not config_dir:
        return claude_token()
    real = os.path.realpath(os.path.expanduser(config_dir))
    h = hashlib.sha256(real.encode("utf-8")).hexdigest()[:8]
    for svc in (f"Claude Code-credentials-{h}",):
        try:
            out = subprocess.run(["security", "find-generic-password", "-s", svc, "-w"],
                                 capture_output=True, text=True, timeout=8)
            if out.returncode == 0:
                tok = (json.loads(out.stdout).get("claudeAiOauth") or {}).get("accessToken")
                if tok:
                    return tok
        except Exception:
            pass
    for rel in (".credentials.json", "credentials.json"):
        p = os.path.join(real, rel)
        if os.path.exists(p):
            try:
                tok = (json.load(open(p)).get("claudeAiOauth") or {}).get("accessToken")
                if tok:
                    return tok
            except Exception:
                pass
    return None


def _fetch_claude_acc(acc, state):
    aid = acc["id"]
    skey = "acc_" + aid
    if claude_schedule.is_limited(state, skey, time.time()):
        return
    tok = claude_token_for_dir(acc.get("config_dir"))
    if not tok:
        return
    req = urllib.request.Request("https://api.anthropic.com/api/oauth/usage", headers={
        "Authorization": f"Bearer {tok}",
        "anthropic-beta": "oauth-2025-04-20",
        "User-Agent": "agent-widget",
    })
    del tok
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            data = json.load(r)
    except Exception as e:
        failed(f"acc claude: {aid}", e)
        if isinstance(e, urllib.error.HTTPError) and e.code == 429:
            claude_schedule.record_limited(state, skey, time.time())
        return
    claude_schedule.record_answered(state, skey)
    def win(w):
        if not isinstance(w, dict) or w.get("utilization") is None:
            return None
        return {"used_percentage": float(w["utilization"]), "resets_at": iso_to_epoch(w.get("resets_at"))}
    five, seven = win(data.get("five_hour")), win(data.get("seven_day"))
    if five is None and seven is None:
        failed(f"acc claude: {aid}", UNREADABLE)
        return
    save_acc_data(aid, {
        "updated": time.time(), "source": "api", "label": acc.get("label") or aid,
        "five_hour": five, "seven_day": seven,
    })
    log("acc claude ok:", aid, five, seven)


def _fetch_codex_acc(acc):
    aid = acc["id"]
    cdir = os.path.expanduser(str(acc.get("config_dir") or ""))
    if not cdir:
        return
    auth = None
    p = os.path.join(cdir, "auth.json")
    if os.path.exists(p):
        try:
            auth = _codex_from_blob(json.load(open(p)))
        except Exception:
            pass
    if not auth:
        return
    tok, account = auth
    headers = {"Authorization": f"Bearer {tok}", "User-Agent": "codex-cli", "Accept": "application/json"}
    if account:
        headers["ChatGPT-Account-Id"] = account
    del tok
    try:
        with urllib.request.urlopen(urllib.request.Request("https://chatgpt.com/backend-api/wham/usage", headers=headers), timeout=10) as r:
            data = json.load(r)
    except Exception as e:
        failed(f"acc codex: {aid}", e)
        return
    windows = parse_codex(data)
    if windows:
        save_acc_data(aid, {"updated": time.time(), "source": "api", "label": acc.get("label") or aid, "plan": data.get("plan_type"), **windows})
        log("acc codex ok:", aid, windows)
    else:
        failed(f"acc codex: {aid}", UNREADABLE)


def parse_agy_usage(data):
    """解析 agy usage --json 输出的 groups[].buckets[] 到标准 quota 字典。"""
    if not isinstance(data, dict):
        return None
    cmd_d = data.get("command") if isinstance(data.get("command"), dict) else {}
    inner = cmd_d.get("data") if isinstance(cmd_d.get("data"), dict) else data
    groups = inner.get("groups")
    if not isinstance(groups, list):
        return None
    quota = {}
    for g in groups:
        if not isinstance(g, dict):
            continue
        for b in (g.get("buckets") or []):
            if not isinstance(b, dict):
                continue
            bid = str(b.get("id") or "").strip()
            rf = _num_any(b.get("remaining_fraction"))
            if not bid or rf is None:
                continue
            rt = b.get("reset_time")
            quota[bid] = {
                "remaining_fraction": max(0.0, min(1.0, rf)),
                "reset_time": rt,
                "reset_epoch": iso_to_epoch(rt) if isinstance(rt, str) else _epoch_any(rt),
            }
    if not quota:
        return None
    return {"updated": time.time(), "source": "agy", "quota": quota}


def _fetch_agy_acc(acc):
    aid = acc["id"]
    cdir = os.path.expanduser(str(acc.get("config_dir") or ""))
    if not cdir or not os.path.isdir(cdir):
        return
    agy_bin = None
    for cand in (os.path.expanduser("~/.local/bin/agy"), "/opt/homebrew/bin/agy", "/usr/local/bin/agy"):
        if os.path.exists(cand):
            agy_bin = cand
            break
    if not agy_bin:
        return
    env = os.environ.copy()
    env["HOME"] = os.path.realpath(cdir)
    try:
        r = subprocess.run([agy_bin, "usage", "--json"], capture_output=True, text=True, env=env, timeout=20)
        if r.returncode != 0:
            failed(f"acc agy: {aid}", f"agy exit {r.returncode}")
            return
        raw = (r.stdout or "").strip()
        s = raw.find("{")
        if s == -1:
            failed(f"acc agy: {aid}", UNREADABLE)
            return
        parsed = parse_agy_usage(json.loads(raw[s:]))
        if parsed:
            parsed["label"] = acc.get("label") or aid
            save_acc_data(aid, parsed)
            log("acc agy ok:", aid, list(parsed["quota"].keys()))
        else:
            failed(f"acc agy: {aid}", UNREADABLE)
    except Exception as e:
        failed(f"acc agy: {aid}", e)


def _fetch_web_acc(acc):
    aid = acc["id"]
    prov = acc["provider"]
    uuid_s = str(acc.get("store_uuid") or "").strip()

    # 1. Muse / Cursor 优先直连钥匙串中的每账号凭据
    if prov == "muse":
        tok = _keychain_get(f"AgentWidget-Muse-{aid}", "access_token")
        if tok:
            try:
                data = _http_json("https://hatch-api.meta.ai/hatch/subscription", headers={
                    "Authorization": f"Bearer {tok}", "Accept": "application/json", "User-Agent": "EndoForMacOS/16.1"
                })
                parsed = parse_muse(data)
                if parsed:
                    parsed["label"] = acc.get("label") or aid
                    save_acc_data(aid, parsed)
                    return
                failed(f"acc muse api: {aid}", UNREADABLE)
            except Exception as e:
                failed(f"acc muse api: {aid}", e)
    elif prov == "cursor":
        ck = _keychain_get(f"AgentWidget-Cursor-{aid}", "session_token")
        if ck:
            try:
                data = _http_json("https://cursor.com/api/usage-summary", headers={
                    "Cookie": f"WorkosCursorSessionToken={ck}",
                    "Accept": "application/json",
                    "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15",
                    "Origin": "https://cursor.com",
                    "Referer": "https://cursor.com/dashboard?tab=billing",
                })
                parsed = parse_cursor_summary(data)
                if parsed:
                    parsed["label"] = acc.get("label") or aid
                    save_acc_data(aid, parsed)
                    return
                failed(f"acc cursor api: {aid}", UNREADABLE)
            except Exception as e:
                failed(f"acc cursor api: {aid}", e)

    # 2. 兜底：若该账号已登录网页，走独立隔离沙盒静默刷新
    st_path = os.path.join(ACC_DIR, f"{aid}_web_state.json")
    try:
        ws = json.load(open(st_path))
    except Exception:
        ws = {}
    if not isinstance(ws, dict) or ws.get("logged_in") is not True:
        return
    helper = os.path.expanduser("~/Applications/AgentWidget.app/Contents/Helpers/MuseLogin.app/Contents/MacOS/MuseLogin")
    if not os.path.exists(helper):
        return
    flag_map = {"muse": None, "cursor": "--cursor", "windsurf": "--windsurf", "trae": "--trae", "grokbot": "--grokbot", "workbuddy": "--workbuddy"}
    cmd = [helper, "--refresh", "--account", aid]
    if flag_map.get(prov):
        cmd.append(flag_map[prov])
    if uuid_s:
        cmd += ["--store-uuid", uuid_s]
    try:
        subprocess.run(cmd, capture_output=True, timeout=25)
        failed(f"acc web refresh: {aid}", NO_WEB_DATA)   # 读到了的话数字会更新，就不会记
    except Exception as e:
        failed(f"acc web refresh: {aid}", e)


def _fetch_key_acc(acc):
    aid = acc["id"]
    prov = acc["provider"]
    key = str(acc.get("api_key") or "").strip()
    if not key:
        return
    region = str(acc.get("region") or "cn").lower()
    budget = _num_any(acc.get("budget"))
    parsed = None
    try:
        if prov == "kimi":
            if key.startswith("sk-kimi-"):
                data = _http_json("https://api.kimi.com/coding/v1/usages", headers={
                    "Authorization": f"Bearer {key}", "Accept": "application/json", "User-Agent": "claude-code/2.1.0"
                })
                parsed = parse_kimi_coding(data)
            else:
                hosts = ["https://api.moonshot.ai", "https://api.moonshot.cn"] if region == "intl" else ["https://api.moonshot.cn", "https://api.moonshot.ai"]
                for b in hosts:
                    try:
                        parsed = parse_kimi_balance(_http_json(b + "/v1/users/me/balance", headers={"Authorization": f"Bearer {key}"}), budget)
                        if parsed:
                            break
                    except Exception as e:
                        failed(f"acc key: {aid} kimi", e)
        elif prov == "minimax":
            hosts = ["https://api.minimax.io", "https://api.minimaxi.com"] if region == "intl" else ["https://api.minimaxi.com", "https://api.minimax.io"]
            for b in hosts:
                try:
                    parsed = parse_minimax(_http_json(b + "/v1/api/openplatform/coding_plan/remains", headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"}))
                    if parsed:
                        break
                except Exception as e:
                    failed(f"acc key: {aid} minimax", e)
        elif prov == "glm":
            hosts = ["https://api.z.ai", "https://open.bigmodel.cn"] if region == "intl" else ["https://open.bigmodel.cn", "https://api.z.ai"]
            for b in hosts:
                for av in (key, f"Bearer {key}"):
                    try:
                        parsed = parse_glm(_http_json(b + "/api/monitor/usage/quota/limit", headers={"Authorization": av, "Accept": "application/json"}))
                        if parsed:
                            break
                    except Exception as e:
                        failed(f"acc key: {aid} glm", e)
                if parsed:
                    break
        elif prov == "deepseek":
            parsed = parse_deepseek(_http_json("https://api.deepseek.com/user/balance", headers={"Authorization": f"Bearer {key}"}), budget)
        elif prov == "siliconflow":
            base = "https://api.siliconflow.com" if region in ("intl", "global", "com") else "https://api.siliconflow.cn"
            parsed = parse_siliconflow(_http_json(base + "/v1/user/info", headers={"Authorization": f"Bearer {key}"}), budget, region)
        elif prov == "copilot":
            parsed = parse_copilot(_http_json("https://api.github.com/copilot_internal/user", headers={
                "Authorization": f"Bearer {key}", "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28"
            }))
        elif prov == "openrouter":
            parsed = parse_openrouter(_http_json("https://openrouter.ai/api/v1/credits", headers={"Authorization": f"Bearer {key}"}))
    except Exception as e:
        failed(f"acc key: {aid} {prov}", e)
    del key
    if parsed:
        parsed["label"] = acc.get("label") or aid
        save_acc_data(aid, parsed)
        log("acc key ok:", aid, prov)
    elif not failures:
        failed(f"acc key: {aid} {prov}", UNREADABLE)


def _fetch_account(acc, state):
    prov = acc["provider"]
    if prov == "claude":
        _fetch_claude_acc(acc, state)
    elif prov == "codex":
        _fetch_codex_acc(acc)
    elif prov in ("gemini", "agy"):
        _fetch_agy_acc(acc)
    elif acc.get("kind") == "web" or prov in ("muse", "cursor", "windsurf", "trae", "grokbot", "workbuddy"):
        _fetch_web_acc(acc)
    else:
        _fetch_key_acc(acc)
