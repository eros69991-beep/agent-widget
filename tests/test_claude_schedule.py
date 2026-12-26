"""什么时候查 Claude 接口的测试：先测 claude_schedule.py 的规则，再测 fetcher.py 有没有照着做。"""
import io
import json
import os
import random
import runpy
import sys
import unittest
import urllib.error
from unittest import mock

from parser_case import NOW, TEST_HOME

import claude_schedule as schedule
import fetcher

MINUTE = 60
OTHER_SERVICES = ("fetch_gemini", "fetch_codex", "fetch_muse", "fetch_kimi", "fetch_minimax", "fetch_glm",
                  "fetch_deepseek", "fetch_copilot", "fetch_openrouter", "fetch_workbuddy", "fetch_grokbot",
                  "fetch_cursor", "fetch_siliconflow", "fetch_windsurf", "fetch_trae", "fetch_geminiapp",
                  "sync_icloud", "_fetch_duet_usage")
USAGE = {"five_hour": {"utilization": 40, "resets_at": None}, "seven_day": {"utilization": 10, "resets_at": None}}


def http_error(code):
    return urllib.error.HTTPError("https://api.anthropic.com", code, "", {}, None)


class RulesTest(unittest.TestCase):
    def ask(self, asked_ago=None, updated_ago=None, opened=False, **state):
        if asked_ago is not None:
            state["claude_asks"] = [NOW - asked_ago]
        updated = None if updated_ago is None else NOW - updated_ago
        return schedule.should_ask(state, updated, NOW, opened)

    def test_first_time(self):
        self.assertTrue(self.ask())
        self.assertTrue(self.ask(opened=True))

    def test_opened_asks_unless_the_number_is_under_a_minute_old(self):
        self.assertFalse(self.ask(asked_ago=5 * MINUTE, updated_ago=59, opened=True))
        self.assertTrue(self.ask(asked_ago=5 * MINUTE, updated_ago=60, opened=True))
        self.assertTrue(self.ask(asked_ago=5 * MINUTE, opened=True))   # 从来没有过数字
        self.assertFalse(self.ask(asked_ago=59, updated_ago=5 * MINUTE, opened=True))
        self.assertTrue(self.ask(asked_ago=60, updated_ago=5 * MINUTE, opened=True))

    def test_not_opened_asks_every_15_minutes_even_if_claude_code_keeps_it_fresh(self):
        self.assertFalse(self.ask(asked_ago=15 * MINUTE - 1, updated_ago=15 * MINUTE - 1))
        self.assertTrue(self.ask(asked_ago=15 * MINUTE, updated_ago=1))

    def test_at_most_20_in_any_hour(self):
        asks = [NOW - 3599 + i * 150 for i in range(20)]
        self.assertFalse(self.ask(updated_ago=5 * MINUTE, opened=True, claude_asks=asks))
        self.assertTrue(self.ask(updated_ago=5 * MINUTE, opened=True, claude_asks=asks[1:]))
        self.assertTrue(self.ask(updated_ago=5 * MINUTE, opened=True, claude_asks=[NOW - 3600] + asks[1:]))

    def test_429_waits_10_20_40_then_60_minutes(self):
        state = {}
        for minutes in (10, 20, 40, 60, 60):
            schedule.record_limited(state, "claude", NOW)
            self.assertTrue(schedule.is_limited(state, "claude", NOW + minutes * MINUTE - 1))
            self.assertFalse(schedule.is_limited(state, "claude", NOW + minutes * MINUTE))
            self.assertFalse(schedule.should_ask(state, None, NOW + 1, True))
        schedule.record_answered(state, "claude")
        self.assertEqual(state, {})
        schedule.record_limited(state, "claude", NOW)
        self.assertFalse(schedule.is_limited(state, "claude", NOW + 10 * MINUTE))

    def test_clock_moved_back_does_not_block_forever(self):
        self.assertTrue(self.ask(opened=True, asked_ago=-99999, updated_ago=-99999))
        self.assertTrue(self.ask(opened=True, asked_ago=5 * MINUTE, updated_ago=-99999))
        self.assertTrue(self.ask(claude_limited_until=NOW + 99999))

    def test_forget_only_the_last_ask(self):
        state = {"claude_asks": [1, 2, 3]}
        schedule.forget_ask(state)
        self.assertEqual(state["claude_asks"], [1, 2])

    def test_a_day_of_random_clicks_never_passes_the_limit(self):
        for seed in range(20):
            rng, state, asked, updated = random.Random(seed), {}, [], None
            now = NOW
            while now < NOW + 24 * 3600:
                now += rng.choice((1, 5, 20, 60, 300))
                if schedule.should_ask(state, updated, now, rng.random() < 0.8):
                    schedule.record_ask(state, now)
                    asked.append(now)
                    updated = now if rng.random() < 0.7 else updated
            for t in asked:
                self.assertLessEqual(sum(t <= a < t + 3600 for a in asked), 20)
            self.assertGreaterEqual(len(asked), 24 * 4)
            self.assertLessEqual(len(state["claude_asks"]), 20)


class FetcherTest(unittest.TestCase):
    """时间固定、不联网，其他家都换成空的，只看 Claude 查了几次、记了什么。"""

    def setUp(self):
        self.data = os.path.join(TEST_HOME, ".agent-widget")
        for name in ("claude.json", "fetcher_state.json", "accounts.json"):
            path = os.path.join(self.data, name)
            if os.path.exists(path):
                os.remove(path)
        self.now = NOW
        self.reply = USAGE
        self.requests = []
        patches = [mock.patch("fetcher.time.time", side_effect=lambda: self.now),
                   mock.patch("fetcher.urllib.request.urlopen", side_effect=self.urlopen),
                   mock.patch("fetcher.claude_token", return_value="fake-token"),
                   mock.patch("fetcher.claude_token_for_dir", return_value="fake-token"),
                   mock.patch.dict(sys.modules, {"analyzer": mock.Mock()})]
        patches += [mock.patch(f"fetcher.{name}", return_value=None) for name in OTHER_SERVICES]
        for p in patches:
            p.start()
            self.addCleanup(p.stop)

    def urlopen(self, request, timeout=None):
        self.requests.append(request.full_url)
        if isinstance(self.reply, Exception):
            raise self.reply
        return io.StringIO(json.dumps(self.reply))

    def state(self):
        return fetcher.load("fetcher_state.json")

    def test_timer_asks_4_times_an_hour_instead_of_30(self):
        for minute in range(60):
            self.now = NOW + minute * MINUTE
            fetcher.main()
        self.assertEqual(len(self.requests), 4)

    def test_opened_gets_a_new_number_right_away(self):
        fetcher.main()
        self.now += 2 * MINUTE
        fetcher.main()
        self.assertEqual(len(self.requests), 1)
        self.reply = {**USAGE, "five_hour": {"utilization": 55, "resets_at": None}}
        fetcher.main(opened=True)
        self.assertEqual(len(self.requests), 2)
        self.assertEqual(fetcher.load("claude.json")["five_hour"]["used_percentage"], 55)

    def test_opened_uses_the_number_claude_code_just_sent(self):
        fetcher.main()
        self.now += 5 * MINUTE
        fetcher.save("claude.json", {"updated": self.now - 10, "source": "mod"})
        fetcher.main(opened=True)
        self.assertEqual(len(self.requests), 1)

    def test_429_doubles_and_an_answer_resets_it(self):
        self.reply = http_error(429)
        fetcher.main()
        self.assertEqual(self.state()["claude_limited_until"], NOW + 10 * MINUTE)
        self.now += 5 * MINUTE
        fetcher.main(opened=True)
        self.assertEqual(len(self.requests), 1)
        self.now = NOW + 10 * MINUTE
        fetcher.main(opened=True)
        self.assertEqual(self.state()["claude_limited_until"], self.now + 20 * MINUTE)
        self.now += 20 * MINUTE
        self.reply = USAGE
        fetcher.main(opened=True)
        self.assertNotIn("claude_limited_until", self.state())
        self.assertNotIn("claude_limited_count", self.state())

    def test_other_http_errors_wait_10_minutes_but_do_not_double(self):
        self.reply = http_error(401)
        fetcher.main()
        self.assertEqual(self.state()["claude_next"], NOW + 10 * MINUTE)
        self.assertNotIn("claude_limited_until", self.state())
        self.now += 10 * MINUTE - 1
        fetcher.main(opened=True)
        self.assertEqual(len(self.requests), 1)

    def test_no_network_is_retried_next_minute_and_not_counted(self):
        self.reply = urllib.error.URLError("没网")
        for minute in range(30):
            self.now = NOW + minute * MINUTE
            fetcher.main()
        self.assertEqual(len(self.requests), 30)
        self.assertEqual(self.state()["claude_asks"], [])

    def test_slow_answer_is_counted(self):
        self.reply = TimeoutError("等太久")   # 对方可能已经收到了，要算一次
        fetcher.main()
        self.assertEqual(self.state()["claude_asks"], [NOW])

    def test_ask_is_remembered_even_if_another_service_crashes(self):
        # L2：别家报错会让整个查询退出，以前这一次就白记了，下一分钟又查 Claude
        with mock.patch("fetcher.fetch_gemini", side_effect=ValueError("别家出错")):
            for minute in range(10):
                self.now = NOW + minute * MINUTE
                with self.assertRaises(ValueError):
                    fetcher.main()
        self.assertEqual(len(self.requests), 1)

    def test_ask_is_remembered_even_if_claude_itself_crashes(self):
        with mock.patch("fetcher.parse_claude", side_effect=ValueError("格式变了")):
            for minute in range(10):
                self.now = NOW + minute * MINUTE
                if minute == 0:
                    with self.assertRaises(ValueError):
                        fetcher.main()
                else:
                    fetcher.main()
        self.assertEqual(len(self.requests), 1)

    def test_429_is_remembered_even_if_another_service_crashes(self):
        self.reply = http_error(429)
        with mock.patch("fetcher.fetch_gemini", side_effect=ValueError("别家出错")):
            with self.assertRaises(ValueError):
                fetcher.main()
        self.assertIn("claude_limited_until", self.state())

    def test_extra_account_waits_after_429(self):
        fetcher.save("accounts.json", {"accounts": [{"id": "a1", "provider": "claude", "config_dir": "~/x"}]})
        fetcher.save("fetcher_state.json", {"claude_asks": [NOW]})   # 主账号刚查过，下面只剩附加账号
        self.reply = http_error(429)
        fetcher.main()
        self.assertEqual(self.state()["acc_a1_limited_until"], NOW + 10 * MINUTE)
        self.now += 5 * MINUTE
        fetcher.main()
        self.assertEqual(len(self.requests), 1)
        self.now = NOW + 10 * MINUTE
        self.reply = USAGE
        fetcher.main()
        self.assertEqual(len(self.requests), 2)
        self.assertNotIn("acc_a1_limited_until", self.state())
        self.assertEqual(fetcher.load_acc_data("a1")["five_hour"]["used_percentage"], 40)


    def test_extra_account_does_not_wait_after_other_errors(self):
        for error in (http_error(500), urllib.error.URLError("没网")):
            with self.subTest(error=error):
                self.reply = error
                state = {}
                fetcher._fetch_claude_acc({"id": "a1", "provider": "claude"}, state)
                self.assertEqual(state, {})


class CommandLineTest(unittest.TestCase):
    """真的按命令行跑一遍 fetcher.py，看参数和"立即刷新"。"""

    def run_script(self, state, *args):
        fetcher.save("fetcher_state.json", state)
        fetcher.save("claude.json", {"updated": NOW - 5 * MINUTE})
        path = os.path.join(TEST_HOME, ".claude", ".credentials.json")
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            json.dump({"claudeAiOauth": {"accessToken": "fake-token"}}, f)
        asked = []

        def urlopen(request, timeout=None):
            asked.append(getattr(request, "full_url", request))
            raise http_error(500)

        with mock.patch("time.time", return_value=NOW), mock.patch("urllib.request.urlopen", side_effect=urlopen), \
                mock.patch("subprocess.run", side_effect=OSError("测试不能运行外部命令")), \
                mock.patch.object(sys, "argv", ["fetcher.py", *args]), \
                mock.patch.dict(sys.modules, {"analyzer": mock.Mock()}):
            runpy.run_path(fetcher.__file__, run_name="__main__")
        return sum("anthropic" in str(url) for url in asked)

    def test_opened_and_force_count_as_the_user_looking(self):
        state = {"claude_asks": [NOW - 5 * MINUTE]}
        self.assertEqual(self.run_script(state), 0)
        self.assertEqual(self.run_script(state, "--opened"), 1)
        self.assertEqual(self.run_script(state, "--force"), 1)

    def test_force_skips_the_401_wait_but_not_429_or_the_hourly_cap(self):
        asks = [NOW - 5 * MINUTE]
        self.assertEqual(self.run_script({"claude_asks": asks, "claude_next": NOW + 300}, "--force"), 1)
        self.assertEqual(self.run_script({"claude_asks": asks, "claude_limited_until": NOW + 300}, "--force"), 0)
        many = [NOW - 3000 + i * 100 for i in range(20)]
        self.assertEqual(self.run_script({"claude_asks": many}, "--force"), 0)


if __name__ == "__main__":
    unittest.main()
