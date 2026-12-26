"""scripts/analyzer.py 拆分前后的基线与回归测试。

全部使用编造数据、独立临时 HOME（同时替换 common.DATA_DIR 与 common.ACC_DIR）、
固定时间和模拟 /Applications/*.app 状态，不读取真实聊天记录和额度数据，不联网。
"""
import datetime
import json
import os
import tempfile
import unittest
from unittest import mock

# 先通过 parser_case 把 HOME 切到临时目录，确保 common.py 首次加载时不碰真实 ~/.agent-widget
from parser_case import NOW

import analyzer
import analyzer_accounts
import analyzer_metrics
import common

FIXTURES_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")
BASELINE_ZH = os.path.join(FIXTURES_DIR, "analyzer_baseline_zh.json")
BASELINE_EN = os.path.join(FIXTURES_DIR, "analyzer_baseline_en.json")

HOUR = 3600
DAY = 86400
SEVEN_DAYS = 7 * DAY

DUET_APP_PATH = "/Applications/Claude Duet.app"
MUSE_APP_PATH = "/Applications/Muse.app"

_REAL_EXISTS = os.path.exists


def _iso(epoch):
    return datetime.datetime.fromtimestamp(epoch, tz=datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _write_json(path, obj, mtime=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(obj, fh, ensure_ascii=False)
    if mtime is not None:
        os.utime(path, (mtime, mtime))


def _write_lines(path, lines, mtime=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        for item in lines:
            if isinstance(item, str):
                fh.write(item + "\n")
            else:
                fh.write(json.dumps(item, ensure_ascii=False) + "\n")
    if mtime is not None:
        os.utime(path, (mtime, mtime))


def seed_full_fixture(home_dir):
    """在临时 HOME 下写入覆盖全部 18 家提供商、4 类本机日志、历史点与多账号的编造数据。

    所有参与排序或取最大值的数值均刻意互不相等，避免文件系统枚举顺序导致结果抖动。
    """
    data_dir = os.path.join(home_dir, ".agent-widget")
    acc_dir = os.path.join(data_dir, "acc_data")
    os.makedirs(acc_dir, exist_ok=True)

    # 1. 历史快照（含一条超过 48 小时的过期点，验证会被清理）
    _write_json(os.path.join(data_dir, "history.json"), {
        "points": [
            {"t": NOW - 50 * HOUR, "claude": 99.0, "gemini": 99.0, "ag3p": 99.0, "codex": 99.0, "muse": 99.0},
            {"t": NOW - 5 * HOUR, "claude": 92.0, "gemini": 88.0, "ag3p": 76.0, "codex": 80.0, "muse": 90.0},
            {"t": NOW - 2400, "claude": 45.0, "gemini": 74.0, "ag3p": 50.0, "codex": 68.0, "muse": 72.0},
            {"t": NOW - 900, "claude": 18.0, "gemini": 69.0, "ag3p": 25.0, "codex": 64.0, "muse": 66.0},
        ]
    })

    # 2. 全部 18 家提供商主数据（rem_5h 数值全部严格互异，最大值为 glm=89.0）
    provider_files = {
        "claude.json": {
            "model": "claude-opus-4-6",
            "five_hour": {"used_percentage": 85, "resets_at": NOW + HOUR},
            "seven_day": {"used_percentage": 72, "resets_at": NOW + 3 * DAY},
            "seven_day_breakdown": {
                "rows": [
                    {"key": "chat", "percent": 68, "percent_of_limit": 22},
                    {"key": "claude_code", "percent": 24, "percent_of_limit": 8},
                    {"key": "cowork", "percent": 8, "percent_of_limit": 3},
                    {"key": "other", "percent": 0, "percent_of_limit": 0},
                ]
            },
            "duet": {"state": "active", "headline": {"title": "Duet active today"}},
        },
        "gemini.json": {
            "model": "gemini-2.5-pro-high",
            "quota": {
                "gemini-5h": {"remaining_fraction": 0.64, "reset_epoch": NOW + 2 * HOUR},
                "gemini-week": {"remaining_fraction": 0.77, "reset_time": _iso(NOW + 5 * DAY)},
                "3p-5h": {"remaining_fraction": 0.17, "reset_epoch": NOW + 5400},
                "3p-week": {"remaining_fraction": 0.31, "reset_epoch": NOW + 4 * DAY},
            },
        },
        "codex.json": {
            "plan": "Plus",
            # resets_at 早于 NOW，测试 _win_pct 在已过重置时间时归回 100.0
            "five_hour": {"used_percentage": 62, "resets_at": NOW - 600},
            "weekly": {"used_percentage": 22, "resets_at": NOW + 5 * DAY},
        },
        "muse.json": {
            "tier": "Muse Pro",
            "usage": {
                "used_percentage": 34,
                "resets_at": NOW + 5 * DAY,
                "state": "ACTIVE",
                "quota_status": "normal",
                "footer": "Monthly pool",
            },
        },
        "muse_web_state.json": {"logged_in": True},
        "kimi.json": {
            "mode": "balance",
            "plan": "Kimi API",
            "currency": "CNY",
            "cash_balance": 82.5,
            "voucher_balance": 17.5,
            "balance": 100.0,
            "remaining_pct": 73.0,
        },
        "minimax.json": {
            "model": "MiniMax-M1",
            "five_hour": {"used_percentage": 29, "resets_at": NOW + 3 * HOUR},
            "weekly": {"used_percentage": 15, "resets_at": NOW + 4 * DAY},
        },
        "glm.json": {
            "plan": "GLM Coding",
            "five_hour": {"used_percentage": 11, "resets_at": NOW + 3 * HOUR},
            "secondary": {"used_percentage": 19, "resets_at": NOW + 6 * DAY},
        },
        "deepseek.json": {
            "currency": "CNY",
            "topped_up_balance": 63.0,
            "granted_balance": 27.0,
            "balance": 90.0,
            "remaining_pct": 68.0,
        },
        "siliconflow.json": {
            "currency": "CNY",
            "charge_balance": 42.0,
            "gift_balance": 18.0,
            "balance": 60.0,
            "remaining_pct": 54.0,
        },
        "copilot.json": {
            "plan": "Copilot Pro",
            "premium": {"used_percentage": 48, "resets_at": NOW + 2 * DAY},
            "chat": {"used_percentage": 12, "resets_at": NOW + 2 * DAY},
        },
        "openrouter.json": {
            "total_credits": 50.0,
            "balance": 37.0,
            "total_usage": 13.0,
            "remaining_pct": 74.0,
        },
        "workbuddy.json": {
            "plan": "WorkBuddy Pro",
            "remaining_pct": 47.0,
            "remaining_credits": 470,
            "resets_at": NOW + 6 * DAY,
            "subtitle": "470 credits left",
        },
        "workbuddy_web_state.json": {"logged_in": True},
        "grokbot.json": {
            "plan": "SuperGrok",
            "weekly": {"used_percentage": 39, "resets_at": NOW + 3 * DAY},
            "balance": 19.5,
            "subtitle": "Weekly pool",
        },
        "grokbot_web_state.json": {"logged_in": True},
        "geminiapp.json": {
            "plan": "AI Pro",
            "five_hour": {"used_percentage": 24, "resets_at": NOW + 2 * HOUR},
            "weekly": {"used_percentage": 16, "resets_at": NOW + 4 * DAY},
        },
        "geminiapp_web_state.json": {"logged_in": False},
        "cursor.json": {
            "plan": "Cursor Pro",
            "monthly": {
                "used_percentage": 56,
                "resets_at": NOW + 10 * DAY,
                "auto_pct": 65,
                "api_pct": 35,
            },
            "on_demand": {"enabled": True, "used_usd": 4.25, "limit_usd": 20},
        },
        "cursor_web_state.json": {"logged_in": True},
        "windsurf.json": {
            "plan": "Windsurf Pro",
            "daily": {"used_percentage": 33, "resets_at": NOW + 12 * HOUR},
            "weekly": {"used_percentage": 25, "resets_at": NOW + 4 * DAY},
            "subtitle": "Cascade pool",
        },
        "windsurf_web_state.json": {"logged_in": True},
        "trae.json": {
            "plan": "Trae Pro",
            "monthly": {"used_percentage": 69, "resets_at": NOW + 8 * DAY},
            "remaining_requests": 155,
            "subtitle": "155 requests left",
        },
        "trae_web_state.json": {"logged_in": True},
    }
    for name, payload in provider_files.items():
        _write_json(os.path.join(data_dir, name), payload)

    # 3. 多账号注册表与附加账号数据（覆盖全部平台分支、agy->gemini/ag3p、不限额、空号、过期 resets_at）
    _write_json(os.path.join(data_dir, "accounts.json"), {
        "accounts": [
            {"id": "claude_work", "provider": "claude", "label": "Work Claude"},
            {"id": "claude_empty", "provider": "claude", "label": "Pending Claude"},
            {"id": "agy_alt", "provider": "agy", "label": "Alt AGY"},
            {"id": "codex_alt", "provider": "codex", "label": "Work Codex"},
            {"id": "muse_unlim", "provider": "muse", "label": "Muse Unlimited"},
            {"id": "kimi_alt", "provider": "kimi", "label": "Kimi Code"},
            {"id": "minimax_alt", "provider": "minimax", "label": "MiniMax Balance"},
            {"id": "glm_alt", "provider": "glm", "label": "GLM Reset"},
            {"id": "deepseek_alt", "provider": "deepseek", "label": "DS Alt"},
            {"id": "siliconflow_alt", "provider": "siliconflow", "label": "SF Alt"},
            {"id": "workbuddy_alt", "provider": "workbuddy", "label": "WB Alt"},
            {"id": "grokbot_alt", "provider": "grokbot", "label": "Grok Team"},
            {"id": "cursor_alt", "provider": "cursor", "label": "Team Cursor"},
            {"id": "windsurf_alt", "provider": "windsurf", "label": "Windsurf Team"},
            {"id": "trae_alt", "provider": "trae", "label": "Backup Trae"},
            {"id": "copilot_alt", "provider": "copilot", "label": "Copilot Alt"},
            {"id": "openrouter_alt", "provider": "openrouter", "label": "OR Alt"},
        ]
    })
    acc_payloads = {
        "claude_work.json": {
            "model": "claude-sonnet-4-5",
            "five_hour": {"used_percentage": 21, "resets_at": NOW + 3 * HOUR},
            "seven_day": {"used_percentage": 30, "resets_at": NOW + 4 * DAY},
        },
        "agy_alt.json": {
            "quota": {
                "gemini-5h": {"remaining_fraction": 0.91, "reset_epoch": NOW + 3 * HOUR},
                "gemini-week": {"remaining_fraction": 0.88, "reset_epoch": NOW + 5 * DAY},
                "3p-5h": {"remaining_fraction": 0.83, "reset_epoch": NOW + 3 * HOUR},
                "3p-week": {"remaining_fraction": 0.79, "reset_epoch": NOW + 5 * DAY},
            }
        },
        "codex_alt.json": {
            "plan": "Pro",
            "five_hour": {"used_percentage": 27, "resets_at": NOW + 2 * HOUR},
            "weekly": {"used_percentage": 18, "resets_at": NOW + 6 * DAY},
        },
        "muse_unlim.json": {
            "tier": "Enterprise",
            "usage": {"state": "UNLIMITED"},
        },
        "kimi_alt.json": {
            "plan": "Kimi Code",
            "five_hour": {"used_percentage": 16, "resets_at": NOW + 3 * HOUR},
            "weekly": {"used_percentage": 22, "resets_at": NOW + 5 * DAY},
        },
        "minimax_alt.json": {
            "model": "MiniMax-Pro",
            "balance": 88.5,
            "currency": "CNY",
            "remaining_pct": 93.0,
        },
        "glm_alt.json": {
            "plan": "GLM Pro",
            # resets_at 早于 NOW，校验 _acc_entry 里 _win_pct 正确传入 now 后归回 100.0
            "five_hour": {"used_percentage": 55, "resets_at": NOW - 300},
            "secondary": {"used_percentage": 25, "resets_at": NOW + 6 * DAY},
        },
        "deepseek_alt.json": {
            "plan": "DeepSeek",
            "balance": 150.0,
            "currency": "CNY",
        },
        "siliconflow_alt.json": {
            "plan": "SiliconFlow Pro",
            "balance": 35.5,
            "currency": "CNY",
            "remaining_pct": 84.0,
        },
        "workbuddy_alt.json": {
            "plan": "WB",
            "remaining_credits": 95,
        },
        "grokbot_alt.json": {
            "plan": "Grok Team",
            "weekly": {"used_percentage": 15, "resets_at": NOW + 5 * DAY},
            "balance": 25.0,
            "currency": "USD",
        },
        "cursor_alt.json": {
            "plan": "Team",
            "is_unlimited": True,
        },
        "windsurf_alt.json": {
            "plan": "Windsurf Team",
            "daily": {"used_percentage": 19, "resets_at": NOW + 6 * HOUR},
            "weekly": {"used_percentage": 14, "resets_at": NOW + 5 * DAY},
        },
        "trae_alt.json": {
            "plan": "Trae Plus",
            "remaining_pct": 82.0,
            "balance": 12.5,
            "currency": "USD",
            "resets_at": NOW + 9 * DAY,
        },
        "copilot_alt.json": {
            "plan": "Copilot Alt",
            "chat": {"used_percentage": 14, "resets_at": NOW + 2 * DAY},
        },
        "openrouter_alt.json": {
            "plan": "OpenRouter Team",
            "balance": 18.25,
            "currency": "USD",
            "remaining_pct": 91.0,
        },
    }
    for name, payload in acc_payloads.items():
        _write_json(os.path.join(acc_dir, name), payload)

    # 4. Claude Code 假日志（含 7 天内文件、重复 requestId、过期行，以及一个超过 7 天修改时间的过期文件）
    claude_proj = os.path.join(home_dir, ".claude", "projects", "demo")
    _write_lines(
        os.path.join(claude_proj, "recent.jsonl"),
        [
            {
                "timestamp": _iso(NOW - 2 * HOUR),
                "requestId": "req-1",
                "effort": "high",
                "cwd": "/fake/proj-alpha",
                "message": {
                    "model": "claude-opus-4-6",
                    "usage": {
                        "input_tokens": 4000,
                        "cache_creation_input_tokens": 18000,
                        "cache_read_input_tokens": 30000,
                        "output_tokens": 2200,
                        "output_tokens_details": {"thinking_tokens": 900},
                    },
                },
            },
            # 重复 requestId，应去重
            {
                "timestamp": _iso(NOW - 2 * HOUR),
                "requestId": "req-1",
                "effort": "high",
                "cwd": "/fake/proj-alpha",
                "message": {
                    "model": "claude-opus-4-6",
                    "usage": {"input_tokens": 99999, "output_tokens": 99999},
                },
            },
            {
                "timestamp": _iso(NOW - HOUR),
                "requestId": "req-2",
                "perTurnEffort": "max",
                "cwd": "/fake/proj-alpha",
                "message": {
                    "model": "claude-opus-4-6",
                    "usage": {
                        "input_tokens": 2000,
                        "cache_creation_input_tokens": 12000,
                        "cache_read_input_tokens": 10000,
                        "output_tokens": 1500,
                        "output_tokens_details": {"thinking_tokens": 500},
                    },
                },
            },
            {
                "timestamp": _iso(NOW - 1800),
                "requestId": "req-3",
                "effort": "low",
                "cwd": "/fake/proj-beta",
                "message": {
                    "model": "claude-sonnet-4-5",
                    "usage": {
                        "input_tokens": 1000,
                        "cache_creation_input_tokens": 2000,
                        "cache_read_input_tokens": 5000,
                        "output_tokens": 600,
                        "output_tokens_details": {"thinking_tokens": 100},
                    },
                },
            },
            # 行内时间戳超过 7 天，应忽略
            {
                "timestamp": _iso(NOW - 10 * DAY),
                "requestId": "req-old-row",
                "cwd": "/fake/proj-old",
                "message": {
                    "model": "claude-sonnet-4-5",
                    "usage": {"input_tokens": 50000, "output_tokens": 50000},
                },
            },
            '{"not_usage": true}',
            '{"usage": broken-json',
        ],
        mtime=NOW - HOUR,
    )
    _write_lines(
        os.path.join(claude_proj, "expired_file.jsonl"),
        [
            {
                "timestamp": _iso(NOW - HOUR),
                "requestId": "req-expired-file",
                "cwd": "/fake/proj-expired",
                "message": {
                    "model": "claude-haiku-4-5",
                    "usage": {"input_tokens": 800000, "output_tokens": 800000},
                },
            }
        ],
        mtime=NOW - SEVEN_DAYS - HOUR,
    )

    # 5. Antigravity 假日志（含 2 个 7 天内会话与 1 个超过 7 天修改时间的过期会话）
    ag_brain = os.path.join(home_dir, ".gemini", "antigravity", "brain")
    _write_lines(
        os.path.join(ag_brain, "conv1111aaaa", ".system_generated", "logs", "transcript.jsonl"),
        [
            {
                "model": "models/gemini-2.5-pro-high",
                "created_at": _iso(NOW - 2 * HOUR),
                "input_tokens": 20000,
                "cache_read_tokens": 5000,
                "output_tokens": 1800,
            },
            {
                "model": "models/gemini-2.5-pro-high",
                "created_at": _iso(NOW - HOUR),
                "input_tokens": 14000,
                "cache_read_tokens": 4000,
                "output_tokens": 1200,
            },
            {
                "model": "claude-opus-4-6-high",
                "created_at": _iso(NOW - 5400),
                "input_tokens": 12000,
                "cache_read_tokens": 2000,
                "output_tokens": 3500,
            },
            {
                "model": "claude-opus-4-6-high",
                "created_at": _iso(NOW - 2700),
                "input_tokens": 6000,
                "cache_read_tokens": 1000,
                "output_tokens": 1500,
            },
            # 行内时间超过 7 天，应忽略
            {
                "model": "models/gemini-2.5-pro-high",
                "created_at": _iso(NOW - 9 * DAY),
                "input_tokens": 90000,
                "cache_read_tokens": 0,
                "output_tokens": 90000,
            },
        ],
        mtime=NOW - 1800,
    )
    _write_lines(
        os.path.join(ag_brain, "conv2222bbbb", ".system_generated", "logs", "transcript.jsonl"),
        [
            {
                "model": "models/gemini-2.5-flash",
                "created_at": _iso(NOW - 1800),
                "input_tokens": 4000,
                "cache_read_tokens": 1000,
                "output_tokens": 500,
            },
            {
                "model": "gpt-5-mini",
                "created_at": _iso(NOW - 900),
                "input_tokens": 3000,
                "cache_read_tokens": 500,
                "output_tokens": 400,
            },
        ],
        mtime=NOW - 900,
    )
    _write_lines(
        os.path.join(ag_brain, "conv9999old", ".system_generated", "logs", "transcript.jsonl"),
        [
            {
                "model": "models/gemini-2.5-pro-high",
                "created_at": _iso(NOW - 600),
                "input_tokens": 500000,
                "cache_read_tokens": 0,
                "output_tokens": 500000,
            },
            {
                "model": "claude-opus-4-6-high",
                "created_at": _iso(NOW - 600),
                "input_tokens": 500000,
                "cache_read_tokens": 0,
                "output_tokens": 500000,
            },
        ],
        mtime=NOW - SEVEN_DAYS - 2 * HOUR,
    )

    # 6. Claude Duet 本地会话元数据（含 7 天内与超过 7 天消息）
    duet_threads = os.path.join(
        home_dir,
        "Library/Group Containers/Q6L2SF6YDW.com.anthropic.aibo.macOS.v2",
        "Library/Application Support/com.anthropic.aibo.macOS/accounts/acc1/claude.ai/orgs/org1/aibo-threads",
    )
    _write_json(
        os.path.join(duet_threads, "thread1.json"),
        {
            "messages": [
                {"uuid": "d-1", "sender": "human", "created_at": _iso(NOW - 3 * HOUR)},
                {"uuid": "d-2", "sender": "assistant", "created_at": _iso(NOW - 2 * HOUR)},
                {"uuid": "d-2", "sender": "assistant", "created_at": _iso(NOW - 2 * HOUR)},
                {"uuid": "d-3", "sender": "user", "created_at": _iso(NOW - 90 * 60)},
                {"uuid": "d-4", "sender": "assistant", "created_at": _iso(NOW - HOUR)},
                {"uuid": "d-5", "sender": "assistant", "created_at": _iso(NOW - 3 * DAY)},
                {"uuid": "d-old", "sender": "assistant", "created_at": _iso(NOW - 10 * DAY)},
            ]
        },
        mtime=NOW - 1000,
    )
    _write_json(
        os.path.join(duet_threads, "thread2.json"),
        {
            "messages": [
                {"uuid": "d-6", "sender": "human", "created_at": _iso(NOW - 2 * DAY - 60)},
                {"uuid": "d-7", "sender": "assistant", "created_at": _iso(NOW - 2 * DAY)},
            ]
        },
        mtime=NOW - 2000,
    )

    # 7. Muse 本地缓存元数据（近 24h 3 条，更早 6 天 1 条，避免 50/50 并列；另有 1 条超 7 天）
    muse_cache = os.path.join(home_dir, "Library/Caches/com.meta.endo/HatchEmbedDurableCache")
    _write_json(
        os.path.join(muse_cache, "cache1.json"),
        {
            "cachedAtMs": (NOW - 600) * 1000,
            "messagesById": {
                "m-u1": {"messageId": "m-u1", "role": "user", "createdAt": _iso(NOW - 3 * HOUR)},
                "m-a1": {"messageId": "m-a1", "role": "assistant", "createdAt": _iso(NOW - 2 * HOUR)},
                "m-u2": {"messageId": "m-u2", "role": "user", "createdAt": _iso(NOW - 90 * 60)},
                "m-a2": {"messageId": "m-a2", "role": "assistant", "createdAt": _iso(NOW - HOUR)},
                "m-a3": {"messageId": "m-a3", "role": "assistant", "createdAt": _iso(NOW - 1800)},
                "m-a4": {"messageId": "m-a4", "role": "assistant", "createdAt": _iso(NOW - 4 * DAY)},
                "m-old": {"messageId": "m-old", "role": "assistant", "createdAt": _iso(NOW - 9 * DAY)},
            },
        },
        mtime=NOW - 600,
    )


class TempHome(unittest.TestCase):
    """每个测试用例独立临时 HOME，并显式替换 common.DATA_DIR/ACC_DIR、时间与 /Applications 存在状态。"""

    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.home_dir = self._tmp.name
        self.data_dir = os.path.join(self.home_dir, ".agent-widget")
        self.acc_dir = os.path.join(self.data_dir, "acc_data")
        os.makedirs(self.acc_dir, exist_ok=True)

        self.app_exists = {DUET_APP_PATH: False, MUSE_APP_PATH: False}

        def fake_exists(path):
            if path in self.app_exists:
                return self.app_exists[path]
            return _REAL_EXISTS(path)

        patches = [
            mock.patch.dict(os.environ, {"HOME": self.home_dir, "MUSE_ACCESS_TOKEN": ""}),
            mock.patch.object(common, "DATA_DIR", self.data_dir),
            mock.patch.object(common, "ACC_DIR", self.acc_dir),
            mock.patch("time.time", return_value=NOW),
            mock.patch("os.path.exists", side_effect=fake_exists),
        ]
        for p in patches:
            p.start()
            self.addCleanup(p.stop)


class AnalyzerTestCase(TempHome):
    def _assert_baseline(self, is_zh, baseline_path):
        seed_full_fixture(self.home_dir)
        with mock.patch.object(common, "IS_ZH", is_zh):
            result = analyzer.build_insights()

        # 确认基线里的 4 类本机日志统计全部非空且剔除了超 7 天数据
        provs = result["providers"]
        self.assertEqual(provs["claude"]["turns_7d"], 3)
        self.assertEqual(provs["claude"]["duet"]["turns_7d"], 4)
        self.assertEqual(provs["gemini"]["turns_7d"], 3)
        self.assertEqual(provs["ag3p"]["turns_7d"], 3)
        self.assertEqual(provs["muse"]["turns_7d"], 4)
        # 确认主数据与附加账号的过期 resets_at 均已按 NOW 归回 100.0
        self.assertEqual(provs["codex"]["best_account"]["id"], "default")
        self.assertEqual(provs["codex"]["best_account"]["primary_pct"], 100.0)
        self.assertEqual(provs["glm"]["best_account"]["id"], "glm_alt")
        self.assertEqual(provs["glm"]["best_account"]["primary_pct"], 100.0)

        with open(baseline_path, "r", encoding="utf-8") as fh:
            expected_text = fh.read()
        expected_obj = json.loads(expected_text)

        actual_text = json.dumps(result, ensure_ascii=False, indent=2) + "\n"
        self.assertEqual(actual_text, expected_text)
        self.assertEqual(result, expected_obj)

        # 落盘的 insights.json 也必须与基线一致
        saved_insights = common.load("insights.json")
        self.assertEqual(saved_insights, expected_obj)

        # history.json 应清掉超 48h 过期点，并追加当前快照
        saved_hist = common.load("history.json")
        times = [p["t"] for p in saved_hist["points"]]
        self.assertEqual(times, [NOW - 5 * HOUR, NOW - 2400, NOW - 900, NOW])

    def test_build_insights_baseline_zh(self):
        self._assert_baseline(True, BASELINE_ZH)

    def test_build_insights_baseline_en(self):
        self._assert_baseline(False, BASELINE_EN)

    def test_expired_log_files_are_excluded(self):
        claude_proj = os.path.join(self.home_dir, ".claude", "projects", "only-old")
        _write_lines(
            os.path.join(claude_proj, "old.jsonl"),
            [
                {
                    "timestamp": _iso(NOW - 600),
                    "requestId": "old-file-req",
                    "cwd": "/fake/old",
                    "message": {
                        "model": "claude-opus-4-6",
                        "usage": {"input_tokens": 5000, "output_tokens": 5000},
                    },
                }
            ],
            mtime=NOW - SEVEN_DAYS - 60,
        )
        ag_old = os.path.join(
            self.home_dir, ".gemini", "antigravity", "brain", "oldconv",
            ".system_generated", "logs", "transcript.jsonl",
        )
        _write_lines(
            ag_old,
            [
                {
                    "model": "models/gemini-2.5-pro",
                    "created_at": _iso(NOW - 600),
                    "input_tokens": 5000,
                    "cache_read_tokens": 0,
                    "output_tokens": 2000,
                }
            ],
            mtime=NOW - SEVEN_DAYS - 60,
        )
        self.assertIsNone(analyzer.analyze_claude_logs())
        self.assertEqual(analyzer.analyze_antigravity_logs(), {"gemini": None, "ag3p": None})

    def test_app_installed_flag_is_controlled_not_host_dependent(self):
        with mock.patch.object(common, "IS_ZH", True):
            self.assertFalse(analyzer.analyze_duet_logs()["installed"])
            self.assertFalse(analyzer.analyze_muse_logs()["installed"])

            self.app_exists[DUET_APP_PATH] = True
            self.app_exists[MUSE_APP_PATH] = True
            self.assertTrue(analyzer.analyze_duet_logs()["installed"])
            self.assertTrue(analyzer.analyze_muse_logs()["installed"])

    def test_recent_drop_ignores_quota_resets_and_record_history_throttles(self):
        pts = [
            {"t": NOW - 3000, "claude": 80.0},
            {"t": NOW - 2000, "claude": 55.0},
            {"t": NOW - 1500, "claude": 100.0},  # 重置回满，不计入下降
            {"t": NOW - 500, "claude": 88.0},
        ]
        self.assertEqual(analyzer.recent_drop(pts, "claude", window_sec=HOUR), 37.0)

        # 距上一个点不足 3 分钟且数值无变化时，不应追加新点
        _write_json(os.path.join(self.data_dir, "history.json"), {
            "points": [{"t": NOW - 60, "claude": 75.0}]
        })
        after = analyzer.record_history({"five_hour": {"used_percentage": 25}}, {}, {}, {})
        self.assertEqual(len(after), 1)

    def test_cursor_usd_fallback_and_muse_unauthed_tips_both_languages(self):
        _write_json(os.path.join(self.data_dir, "cursor.json"), {
            "plan": "Cursor Pro",
            "monthly": {"used_percentage": 40, "limit_usd": 20.0, "used_usd": 8.0},
        })
        for is_zh, expected_muse_tip_substr, expected_cursor_label in (
            (True, "登录 Muse", "套餐剩余"),
            (False, "Sign In to Muse", "Plan left"),
        ):
            with self.subTest(is_zh=is_zh), mock.patch.object(common, "IS_ZH", is_zh):
                res = analyzer.build_insights()
                muse = res["providers"]["muse"]
                self.assertFalse(muse["auth_configured"])
                self.assertTrue(any(expected_muse_tip_substr in t for t in muse["tips"]))
                cur_bd = res["providers"]["cursor"]["breakdown"]
                self.assertEqual(cur_bd[0]["label"], expected_cursor_label)
                self.assertEqual(cur_bd[0]["pct"], 60)

    def test_no_backup_and_muse_expired_and_unlimited_tips_both_languages(self):
        # 1. 无可用备选平台（其他家均低于 50%）+ Muse 已登录但无余量（登录过期）
        _write_json(os.path.join(self.data_dir, "claude.json"), {
            "five_hour": {"used_percentage": 88, "resets_at": NOW + HOUR},
        })
        _write_json(os.path.join(self.data_dir, "codex.json"), {
            "five_hour": {"used_percentage": 65, "resets_at": NOW + HOUR},
        })
        _write_json(os.path.join(self.data_dir, "muse_web_state.json"), {"logged_in": True})
        _write_json(os.path.join(self.data_dir, "muse.json"), {"usage": {"state": "EXPIRED"}})

        for is_zh, no_bk_substr, muse_exp_substr in (
            (True, "复杂任务先暂停或缩小修改范围", "Muse 登录态可能已过期"),
            (False, "Pause big tasks or keep changes small", "Your Muse sign-in may have expired"),
        ):
            with self.subTest(case="expired", is_zh=is_zh), mock.patch.object(common, "IS_ZH", is_zh):
                res = analyzer.build_insights()
                self.assertTrue(any(no_bk_substr in t for t in res["providers"]["claude"]["tips"]))
                self.assertTrue(any(muse_exp_substr in t for t in res["providers"]["muse"]["tips"]))

        # 2. Muse 订阅为 UNLIMITED
        _write_json(os.path.join(self.data_dir, "muse.json"), {"usage": {"state": "UNLIMITED"}})
        for is_zh, muse_unlim_substr in (
            (True, "不限额状态（UNLIMITED）"),
            (False, "Your Muse plan is unlimited right now"),
        ):
            with self.subTest(case="unlimited", is_zh=is_zh), mock.patch.object(common, "IS_ZH", is_zh):
                res = analyzer.build_insights()
                self.assertTrue(any(muse_unlim_substr in t for t in res["providers"]["muse"]["tips"]))


    def test_claude_logs_count_whole_seven_days(self):
        def row(req_id, age):
            return {"timestamp": _iso(NOW - age), "requestId": req_id,
                    "message": {"model": "claude-opus-4-6", "usage": {"input_tokens": 100, "output_tokens": 100}}}

        _write_lines(
            os.path.join(self.home_dir, ".claude", "projects", "demo", "week.jsonl"),
            [row("3-days", 3 * DAY), row("almost-7", SEVEN_DAYS - 60), row("over-7", SEVEN_DAYS + 60)],
            mtime=NOW - 3 * DAY,
        )
        self.assertEqual(analyzer.analyze_claude_logs()["turns_7d"], 2)


# 每一家的主窗口，和一起出现的第二个窗口
WINDOWS = {
    "claude": ("five_hour", "seven_day"),
    "codex": ("five_hour", "weekly"),
    "muse": ("usage", None),
    "cursor": ("monthly", None),
    "windsurf": ("daily", "weekly"),
    "trae": ("monthly", None),
    "grokbot": ("weekly", None),
    "kimi": ("five_hour", "weekly"),
    "minimax": ("five_hour", "weekly"),
    "glm": ("five_hour", "secondary"),
    "copilot": ("premium", "chat"),
}


class StaleQuotaTest(TempHome):
    """过了重置时间又一直查不到时，不能再当成 100%，也不能退回旧数字。规则见 quota_window_cases.tsv。"""

    def service(self, prov, updated, resets_at, second_reset=None):
        first, second = WINDOWS[prov]
        d = {
            "updated": updated,
            first: {"used_percentage": 70, "resets_at": resets_at},
            # 几家的数据里还有一份总的剩余，过期后同样不能用
            "remaining_pct": 30.0, "resets_at": resets_at,
        }
        if second:
            d[second] = {"used_percentage": 40, "resets_at": second_reset or resets_at}
        return d

    def build(self, prov, main, extra=None, others=None):
        _write_json(os.path.join(self.data_dir, prov + ".json"), main)
        for name, d in (others or {}).items():
            _write_json(os.path.join(self.data_dir, name + ".json"), d)
        accounts = [] if extra is None else [{"id": "alt", "provider": prov, "label": "Alt"}]
        _write_json(os.path.join(self.data_dir, "accounts.json"), {"accounts": accounts})
        _write_json(os.path.join(self.acc_dir, "alt.json"), extra or {})
        with mock.patch.object(common, "IS_ZH", True):
            return analyzer.build_insights()["providers"]

    def test_same_rule_as_the_four_apps(self):
        def number(text, base=0.0):
            return None if text == "-" else base + float(text)

        path = os.path.join(os.path.dirname(FIXTURES_DIR), "quota_window_cases.tsv")
        with open(path, encoding="utf-8") as fh:
            rows = [line.rstrip("\n").split("\t") for line in fh if line.strip() and not line.startswith("#")]
        self.assertGreaterEqual(len(rows), 12)
        for name, used, reset, updated, expected in rows:
            with self.subTest(name):
                actual = analyzer_metrics.remaining_percent(
                    float(used), number(reset, NOW), number(updated, NOW), NOW)
                self.assertEqual(actual, number(expected))

    def test_same_rule_for_what_is_left(self):
        path = os.path.join(os.path.dirname(FIXTURES_DIR), "quota_left_cases.tsv")
        with open(path, encoding="utf-8") as fh:
            rows = [line.rstrip("\n").split("\t") for line in fh if line.strip() and not line.startswith("#")]
        self.assertGreaterEqual(len(rows), 13)
        for name, left, reset, updated, expected in rows:
            with self.subTest(name):
                at = lambda text: None if text == "-" else NOW + float(text)  # noqa: E731
                actual = analyzer_metrics.left_percent(float(left), at(reset), at(updated), NOW)
                self.assertEqual(actual, None if expected == "-" else float(expected))

    def left(self, prov, updated, reset, pct=41.0, **extra):
        """只给了剩余的几家。"""
        if prov in ("gemini", "ag3p"):
            key = {"gemini": "gemini", "ag3p": "3p"}[prov]
            bucket = {"remaining_fraction": pct / 100, "reset_epoch": reset}
            return {"updated": updated, "quota": {f"{key}-5h": bucket, f"{key}-weekly": dict(bucket)}}
        return {"updated": updated, "remaining_pct": pct, "resets_at": reset, **extra}

    def test_only_what_is_left_is_given(self):
        texts = {"workbuddy": ({"remaining_credits": 123}, "123分"), "trae": ({"remaining_requests": 45}, "45次")}
        for prov in ("gemini", "ag3p", "cursor", "windsurf", "trae", "grokbot", "workbuddy"):
            extra, text = texts.get(prov, ({}, ""))
            for what, updated, reset, pct, value in (
                    ("还没重置", NOW - DAY, NOW + HOUR, 41.0, text), ("重置后查到过", NOW - 60, NOW - HOUR, 41.0, text),
                    ("刚重置", NOW - HOUR, NOW - 60, 100.0, ""), ("过期太久", NOW - DAY, NOW - HOUR, None, "—"),
                    ("没有重置时间", NOW - DAY, None, 41.0, text)):
                with self.subTest(prov, what=what):
                    entry = analyzer_accounts._acc_entry(prov, self.left(prov, updated, reset, **extra), "a", "A", NOW)
                    self.assertEqual((entry["primary_pct"], entry["value_text"]), (pct, value))
                    self.assertEqual(entry.get("stale", False), pct is None)

    def test_only_credits_or_requests(self):
        for prov, extra, text in (("workbuddy", {"remaining_credits": 123}, "123分"), ("trae", {"remaining_requests": 45}, "45次")):
            for updated, reset, expected in ((NOW - DAY, NOW + HOUR, text), (NOW - HOUR, NOW - 60, ""), (NOW - DAY, NOW - HOUR, "—")):
                with self.subTest(prov, expected=expected):
                    d = {"updated": updated, "resets_at": reset, **extra}
                    entry = analyzer_accounts._acc_entry(prov, d, "a", "A", NOW)
                    self.assertEqual((entry["value_text"], entry.get("stale", False)), (expected, expected == "—"))
                    if not expected:
                        self.assertEqual(entry["primary_pct"], 100.0)

    def test_antigravity_first_window_expired_second_known(self):
        d = self.left("gemini", NOW - DAY, NOW - HOUR)
        d["quota"]["gemini-weekly"]["reset_epoch"] = NOW + DAY
        entry = analyzer_accounts._acc_entry("gemini", d, "a", "A", NOW)
        self.assertEqual((entry["primary_pct"], entry["secondary_pct"], entry["value_text"]), (None, 41.0, "—"))

    def test_antigravity_without_a_number(self):
        d = {"updated": NOW - DAY, "quota": {"gemini-5h": {"reset_epoch": NOW - HOUR}}}
        self.assertIsNone(analyzer_accounts._acc_entry("gemini", d, "a", "A", NOW))

    def test_antigravity_only_weekly(self):
        for reset, expected in ((NOW - HOUR, (None, None, "—")), (NOW - 60, (None, 100.0, "")), (NOW + DAY, (None, 41.0, ""))):
            d = self.left("gemini", NOW - DAY, reset)
            del d["quota"]["gemini-5h"]
            entry = analyzer_accounts._acc_entry("gemini", d, "a", "A", NOW)
            self.assertEqual((entry["primary_pct"], entry["secondary_pct"], entry["value_text"]), expected)

    def test_tips_skip_services_that_only_give_what_is_left(self):
        low = {"updated": NOW, "five_hour": {"used_percentage": 95, "resets_at": NOW + HOUR}}
        for prov in ("gemini", "workbuddy", "grokbot", "cursor", "windsurf", "trae"):
            with self.subTest(prov):
                old = self.left(prov, NOW - DAY, NOW - HOUR, pct=90.0)
                tip = self.build("claude", low, others={prov: old})["claude"]["tips"][0]
                self.assertIn("复杂任务先暂停", tip)
                tip = self.build("claude", low, others={prov: {**old, "updated": NOW}})["claude"]["tips"][0]
                self.assertIn("剩 90%", tip)
                os.remove(os.path.join(self.data_dir, prov + ".json"))

    def test_stale_account_shows_a_dash(self):
        stale = (NOW - DAY, NOW - HOUR)
        fresh = (NOW - 60, NOW + HOUR)
        for prov in WINDOWS:
            with self.subTest(prov):
                got = self.build(prov, self.service(prov, *fresh), self.service(prov, *stale))[prov]
                alt = got["accounts"][1]
                self.assertIsNone(alt["primary_pct"])
                self.assertIsNone(alt["secondary_pct"])
                self.assertEqual((alt["value_text"], alt["reset_at"], alt["stale"]), ("—", None, True))
                self.assertNotEqual(alt["primary_label"], "待登录")
                # 不能当最优，但还是登录着的，角标要算上
                self.assertEqual(got["best_account"]["id"], "default")
                self.assertEqual(got["best_account"]["primary_pct"], 30.0)
                self.assertNotIn("stale", got["accounts"][0])
                self.assertEqual(got["account_count"], 2)

    def test_all_accounts_stale_has_no_best(self):
        old = self.service("claude", NOW - DAY, NOW - HOUR)
        got = self.build("claude", old, old)["claude"]
        self.assertNotIn("best_account", got)
        self.assertEqual(got["account_count"], 2)

    def test_second_window_still_known(self):
        alt = self.service("claude", NOW - DAY, NOW - HOUR, second_reset=NOW + DAY)
        got = self.build("claude", {}, alt)["claude"]
        self.assertEqual(got["best_account"]["value_text"], "—")
        self.assertEqual((got["best_account"]["primary_pct"], got["best_account"]["secondary_pct"]), (None, 60.0))
        self.assertEqual(got["account_count"], 1)

    def test_checked_after_reset_is_full(self):
        for prov in WINDOWS:
            with self.subTest(prov):
                alt = self.service(prov, NOW - 60, NOW - HOUR)
                got = self.build(prov, {}, alt)[prov]["best_account"]
                self.assertEqual((got["id"], got["primary_pct"]), ("alt", 100.0))
                if WINDOWS[prov][1] and prov != "copilot":  # Copilot 只显示一个窗口
                    self.assertEqual(got["secondary_pct"], 100.0)

    def test_one_window_missing(self):
        # 只有一个窗口时，过期了也不能退回总的剩余；查到过就是满的
        for prov, (first, second) in WINDOWS.items():
            if second is None:
                continue
            for missing in (first, second):
                with self.subTest(prov, missing=missing):
                    old = self.service(prov, NOW - DAY, NOW - HOUR)
                    del old[missing]
                    got = self.build(prov, {}, old)[prov]["accounts"][0]
                    self.assertEqual((got["primary_pct"], got["secondary_pct"], got["value_text"]), (None, None, "—"))
                    got = self.build(prov, {}, {**old, "updated": NOW})[prov]["accounts"][0]
                    self.assertNotIn("stale", got)
                    self.assertIn(100.0, (got["primary_pct"], got["secondary_pct"]))

    def test_first_window_known_second_expired(self):
        alt = self.service("claude", NOW - DAY, NOW + HOUR, second_reset=NOW - HOUR)
        got = self.build("claude", {}, alt)["claude"]["accounts"][0]
        self.assertEqual((got["primary_pct"], got["secondary_pct"], got["value_text"]), (30.0, None, ""))
        self.assertNotIn("stale", got)

    def test_copilot_does_not_swap_windows(self):
        # 高级请求过期了，不能拿聊天的数字冒充
        alt = self.service("copilot", NOW - DAY, NOW - HOUR, second_reset=NOW + DAY)
        got = self.build("copilot", {}, alt)["copilot"]["accounts"][0]
        self.assertEqual((got["primary_pct"], got["value_text"]), (None, "—"))

    def test_old_balance_is_not_a_full_quota(self):
        alt = {**self.service("kimi", NOW - DAY, NOW - HOUR), "balance": 20.0}
        got = self.build("kimi", {}, alt)["kimi"]["accounts"][0]
        self.assertEqual((got["primary_pct"], got["value_text"]), (None, "—"))

    def test_balance_and_unlimited_are_kept(self):
        trae = {**self.service("trae", NOW - DAY, NOW - HOUR), "remaining_requests": 155}
        got = self.build("trae", {}, trae)["trae"]["accounts"][0]
        self.assertEqual((got["primary_pct"], got["value_text"]), (None, "—"))   # 次数是重置之前的，不能再用
        trae = {**self.service("trae", NOW - DAY, NOW - HOUR), "balance": 12.5}
        got = self.build("trae", {}, trae)["trae"]["accounts"][0]
        self.assertEqual((got["primary_pct"], got["value_text"]), (None, "$12.50"))   # 钱不会到点重置
        muse = self.service("muse", NOW - DAY, NOW - HOUR)
        muse["usage"]["state"] = "UNLIMITED"
        got = self.build("muse", {}, muse)["muse"]["accounts"][0]
        self.assertEqual((got["primary_pct"], got["value_text"]), (100.0, "不限"))

    def test_account_never_signed_in_is_unchanged(self):
        got = self.build("claude", self.service("claude", NOW, NOW + HOUR), {})["claude"]
        self.assertEqual(got["accounts"][1]["primary_label"], "待登录")
        self.assertEqual(got["account_count"], 1)

    def test_tips_do_not_recommend_a_stale_service(self):
        low = {"updated": NOW, "five_hour": {"used_percentage": 95, "resets_at": NOW + HOUR}}
        old_window = {"used_percentage": 10, "resets_at": NOW - HOUR}
        # 这几家没有主窗口时，会拿第二个窗口来推荐，所以两个都要单独试
        single = {"kimi": ("five_hour", "weekly"), "geminiapp": ("five_hour", "weekly"), "windsurf": ("daily", "weekly")}
        for prov in list(WINDOWS) + ["geminiapp"]:
            asking = "codex" if prov == "claude" else "claude"
            for key in single.get(prov) or (WINDOWS[prov][0],):
                with self.subTest(prov, window=key):
                    old = {"updated": NOW - DAY, "remaining_pct": 90.0, "resets_at": NOW - HOUR, key: old_window}
                    tip = self.build(asking, low, others={prov: old})[asking]["tips"][0]
                    self.assertIn("复杂任务先暂停", tip)
                    tip = self.build(asking, low, others={prov: {**old, "updated": NOW}})[asking]["tips"][0]
                    self.assertIn("剩 100%", tip)
                    os.remove(os.path.join(self.data_dir, prov + ".json"))

    def test_copilot_tip_uses_chat_only_without_premium(self):
        low = {"updated": NOW, "five_hour": {"used_percentage": 95, "resets_at": NOW + HOUR}}
        chat = {"updated": NOW - DAY, "chat": {"used_percentage": 10, "resets_at": NOW + HOUR}}
        tip = self.build("claude", low, others={"copilot": chat})["claude"]["tips"][0]
        self.assertIn("Copilot（剩 90%）", tip)
        both = {**chat, "premium": {"used_percentage": 10, "resets_at": NOW - HOUR}}
        tip = self.build("claude", low, others={"copilot": both})["claude"]["tips"][0]
        self.assertIn("复杂任务先暂停", tip)
        checked = {"updated": NOW, "chat": {"used_percentage": 10, "resets_at": NOW - HOUR}}
        tip = self.build("claude", low, others={"copilot": checked})["claude"]["tips"][0]
        self.assertIn("Copilot（剩 100%）", tip)


if __name__ == "__main__":
    unittest.main()
