"""测贴 API Key 查询的几家：Kimi、MiniMax、GLM、DeepSeek、OpenRouter、GrokBot、硅基流动。

数据全是编的，预期数字是手算的。
"""
from parser_case import NOT_A_DICT, NOW, RESET, RESET_ISO, ParserTest

import fetch_keys
import fetch_web


class KimiTest(ParserTest):
    def coding_percent(self, usage):
        return fetch_keys.parse_kimi_coding({"usage": usage})["weekly"]["used_percentage"]

    def test_coding_normal(self):
        got = fetch_keys.parse_kimi_coding({
            "usage": {"limit": 200, "used": 50, "resetTime": RESET_ISO},
            "limits": [{"window": {"duration": 300, "timeUnit": "TIME_UNIT_MINUTE"},
                        "detail": {"limit": "100", "remaining": "90", "reset_time": RESET}}],
            "user": {"membership": {"level": "LEVEL_PRO"}}})
        self.assertEqual(got, {
            "updated": NOW, "source": "api", "mode": "coding", "plan": "PRO",
            "weekly": {"used_percentage": 25.0, "resets_at": RESET},
            "five_hour": {"used_percentage": 10.0, "resets_at": RESET}})

    def test_coding_window_units(self):
        for duration, unit, kind in ((1440, "MINUTE", "five_hour"), (1441, "MINUTE", "weekly"),
                                     (24, "HOUR", "five_hour"), (25, "HOUR", "weekly"),
                                     (86400, "", "five_hour"), (86401, "", "weekly"), (None, "", "weekly")):
            with self.subTest(duration=duration, unit=unit):
                got = fetch_keys.parse_kimi_coding({"limits": [
                    {"window": {"duration": duration, "time_unit": unit}, "limit": 10, "used": 1}]})
                self.assertEqual(got[kind], {"used_percentage": 10.0, "resets_at": None})
                self.assertEqual(got["plan"], "Kimi Code")
                same = fetch_keys.parse_kimi_coding({"limits": [
                    {"window": {"duration": duration, "timeUnit": unit}, "limit": 10, "used": 1}]})
                self.assertEqual(same, got)

    def test_coding_percent_without_limit(self):
        self.assertEqual(self.coding_percent({"used": 30}), 30.0)
        self.assertEqual(self.coding_percent({"remaining": 30}), 70.0)
        self.assertEqual(self.coding_percent({"limit": 0, "used": 30}), 30.0)

    def test_coding_percent_is_clamped_and_rounded(self):
        for usage, expected in (({"limit": 10, "used": 20}, 100.0), ({"limit": 10, "used": -1}, 0.0),
                                ({"limit": 10, "remaining": 20}, 0.0), ({"limit": 10, "remaining": -5}, 100.0),
                                ({"used": 150}, 100.0), ({"used": -1}, 0.0),
                                ({"remaining": 150}, 0.0), ({"remaining": -1}, 100.0),
                                ({"limit": 3, "used": 1}, 33.33), ({"limit": 1, "used": 0.5}, 50.0)):
            with self.subTest(usage=usage):
                self.assertEqual(self.coding_percent(usage), expected)

    def test_coding_bad_items_do_not_hide_good_ones(self):
        got = fetch_keys.parse_kimi_coding({"usage": "x", "limits": [
            1, {"detail": {"limit": 10}}, {"detail": {"used": "abc"}}, {"detail": {"used": 5, "resets_at": RESET}},
            {"detail": {"used": "abc"}}]})
        self.assertEqual(got["weekly"], {"used_percentage": 5.0, "resets_at": RESET})

    def test_coding_no_data(self):
        self.assert_no_data(fetch_keys.parse_kimi_coding, *NOT_A_DICT, {}, {"usage": {}}, {"limits": []})

    def test_balance_normal(self):
        got = fetch_keys.parse_kimi_balance({"data": {
            "available_balance": 20.126, "voucher_balance": 5.126, "cash_balance": 15.126}}, 40)
        self.assertEqual(got, {
            "updated": NOW, "source": "api", "mode": "balance", "plan": "Moonshot API",
            "balance": 20.13, "currency": "CNY", "voucher_balance": 5.13, "cash_balance": 15.13,
            "budget": 40.0, "remaining_pct": 50.3})

    def test_balance_missing_fields_and_default_budget(self):
        got = fetch_keys.parse_kimi_balance({"available_balance": "10"})
        self.assertEqual((got["balance"], got["voucher_balance"], got["cash_balance"]), (10.0, 0.0, 0.0))
        self.assertEqual((got["budget"], got["remaining_pct"]), (50.0, 20.0))
        self.assertEqual(fetch_keys.parse_kimi_balance({"available_balance": 10}, None)["budget"], 50.0)

    def test_balance_limits(self):
        self.assertEqual(fetch_keys.parse_kimi_balance({"available_balance": 80}, 40)["remaining_pct"], 100.0)
        self.assertEqual(fetch_keys.parse_kimi_balance({"available_balance": -5}, 40)["remaining_pct"], 0.0)
        self.assertEqual(fetch_keys.parse_kimi_balance({"available_balance": 0.5}, 0.1)["budget"], 1.0)

    def test_balance_no_data(self):
        self.assert_no_data(fetch_keys.parse_kimi_balance, *NOT_A_DICT, {}, {"data": None},
                            {"available_balance": "abc"})


class MiniMaxTest(ParserTest):
    @staticmethod
    def item(**changes):
        # 官方字段名容易误会：usage_count 是剩余次数，不是已用次数
        return dict({"model_name": "MiniMax-M2", "current_interval_total_count": 1000,
                     "current_interval_usage_count": 750, "end_time": RESET * 1000}, **changes)

    def parse(self, *items):
        return fetch_keys.parse_minimax({"model_remains": list(items)})

    def test_normal(self):
        got = self.parse(self.item(current_weekly_total_count=300, current_weekly_usage_count=200,
                                   weekly_end_time=RESET))
        self.assertEqual(got, {
            "updated": NOW, "source": "api", "model": "MiniMax-M2",
            "five_hour": {"used_percentage": 25.0, "resets_at": RESET, "remaining_count": 750, "total_count": 1000},
            "weekly": {"used_percentage": 33.33, "resets_at": RESET, "remaining_count": 200, "total_count": 300}})

    def test_text_model_is_preferred(self):
        speech = self.item(model_name="speech-02")
        self.assertEqual(self.parse(speech, self.item())["model"], "MiniMax-M2")
        self.assertEqual(self.parse(speech, self.item(model_name="Text-01"))["model"], "Text-01")
        self.assertEqual(self.parse(self.item(current_interval_total_count=0), speech)["model"], "speech-02")
        self.assertEqual(self.parse(self.item(), self.item(model_name="MiniMax-M1"))["model"], "MiniMax-M2")
        self.assertEqual(self.parse(speech, self.item(current_interval_total_count=1))["model"], "MiniMax-M2")

    def test_reset_from_remaining_time(self):
        # 大于 30 天的数字当作毫秒，否则当作秒
        month = 86400 * 30
        for raw, expected in ((7200, RESET), (month, NOW + month), (month + 1, NOW + (month + 1) / 1000)):
            with self.subTest(raw=raw):
                got = self.parse(self.item(end_time=None, remains_time=raw, weekly_remains_time=raw,
                                           current_weekly_total_count=10, current_weekly_usage_count=5))
                self.assertEqual(got["five_hour"]["resets_at"], expected)
                self.assertEqual(got["weekly"]["resets_at"], expected)

    def test_percent_is_rounded(self):
        got = self.parse(self.item(current_interval_total_count=3, current_interval_usage_count=2))
        self.assertEqual(got["five_hour"]["used_percentage"], 33.33)

    def test_percent_is_clamped(self):
        for remaining, expected in ((2000, 0.0), (-10, 100.0), (0, 100.0)):
            with self.subTest(remaining=remaining):
                got = self.parse(self.item(current_interval_usage_count=remaining, current_weekly_total_count=1000,
                                           current_weekly_usage_count=remaining))
                self.assertEqual(got["five_hour"]["used_percentage"], expected)
                self.assertEqual(got["weekly"]["used_percentage"], expected)

    def test_missing_fields(self):
        got = self.parse({"current_interval_total_count": 1, "current_interval_usage_count": 1})
        self.assertEqual(got["model"], "MiniMax")
        self.assertIsNone(got["five_hour"]["resets_at"])
        self.assertNotIn("weekly", got)
        self.assertNotIn("weekly", self.parse(self.item(current_weekly_total_count=10)))
        got = self.parse(self.item(current_weekly_total_count=1, current_weekly_usage_count=1))
        self.assertIsNone(got["weekly"]["resets_at"])

    def test_no_data(self):
        self.assert_no_data(fetch_keys.parse_minimax, *NOT_A_DICT, {}, {"model_remains": 5}, {"model_remains": []},
                            {"model_remains": [1]}, {"model_remains": [self.item(current_interval_total_count="abc")]},
                            {"model_remains": [self.item(current_interval_usage_count=None)]})


class GlmTest(ParserTest):
    def parse(self, *limits):
        return fetch_keys.parse_glm({"limits": list(limits)})

    def test_normal(self):
        got = fetch_keys.parse_glm({"data": {"level": "Pro", "limits": [
            {"type": "TOKENS_LIMIT", "percentage": 12.345, "nextResetTime": RESET * 1000},
            {"type": "TIME_LIMIT", "percentage": 40.126, "resetTime": RESET}]}})
        self.assertEqual(got, {
            "updated": NOW, "source": "api", "plan": "Pro",
            "five_hour": {"used_percentage": 12.35, "resets_at": RESET},
            "secondary": {"used_percentage": 40.13, "resets_at": RESET, "label": "MCP"}})

    def test_kind_from_unit(self):
        self.assertIn("five_hour", self.parse({"unit": 3, "percentage": 1}))
        self.assertIn("five_hour", self.parse({"unit": 5, "percentage": 1}))
        got = self.parse({"unit": 3, "percentage": 1}, {"unit": 5, "percentage": 2})
        self.assertEqual(got["five_hour"]["used_percentage"], 1.0)
        self.assertEqual(got["secondary"], {"used_percentage": 2.0, "resets_at": None, "label": "周期"})
        self.assertNotIn("five_hour", self.parse({"percentage": 1}))

    def test_percent_from_other_fields(self):
        for item, expected in (({"percentage5Hour": 30}, 30.0),
                               ({"currentValue": 25, "usage": 100}, 25.0),
                               ({"current5HourTokens": 5, "limit5HourTokens": 20}, 25.0),
                               ({"usage": 5, "limit5HourTokens": 20}, 25.0),
                               ({"currentValue": 0.5, "usage": 1}, 50.0),
                               ({"percentage": 150}, 100.0), ({"percentage": -1}, 0.0)):
            with self.subTest(item=item):
                got = self.parse(dict(item, type="TOKENS_LIMIT", reset_at=RESET))
                self.assertEqual(got["five_hour"], {"used_percentage": expected, "resets_at": RESET})

    def test_plan_name_falls_back(self):
        limits = [{"percentage": 1}]
        self.assertEqual(fetch_keys.parse_glm({"limits": limits, "planName": "Lite"})["plan"], "Lite")
        self.assertEqual(fetch_keys.parse_glm({"limits": limits})["plan"], "GLM Coding")

    def test_bad_items_do_not_hide_good_ones(self):
        got = self.parse("x", {"type": "TOKENS_LIMIT", "percentage": "abc"}, {"type": "TOKENS_LIMIT", "percentage": 9})
        self.assertEqual(got["five_hour"]["used_percentage"], 9.0)

    def test_no_data(self):
        self.assert_no_data(fetch_keys.parse_glm, *NOT_A_DICT, {}, {"limits": 5}, {"limits": []}, {"limits": [{}]},
                            {"limits": [{"currentValue": 5, "usage": 0}]})


class DeepSeekTest(ParserTest):
    @staticmethod
    def payload(*infos, **extra):
        return dict({"balance_infos": list(infos)}, **extra)

    def test_normal(self):
        got = fetch_keys.parse_deepseek(self.payload(
            {"currency": "cny", "total_balance": "12.346", "granted_balance": "2.346", "topped_up_balance": "10.006"},
            is_available=True), 40)
        self.assertEqual(got, {
            "updated": NOW, "source": "api", "is_available": True, "balance": 12.35, "currency": "CNY",
            "granted_balance": 2.35, "topped_up_balance": 10.01, "budget": 40.0, "remaining_pct": 30.9})

    def test_currency_with_money_is_preferred(self):
        cny, usd = {"currency": "CNY", "total_balance": 0}, {"currency": "USD", "total_balance": 0.5}
        self.assertEqual(fetch_keys.parse_deepseek(self.payload(cny, usd))["currency"], "USD")
        usd["total_balance"] = 0
        self.assertEqual(fetch_keys.parse_deepseek(self.payload(usd, cny))["currency"], "CNY")
        self.assertEqual(fetch_keys.parse_deepseek(self.payload(usd))["currency"], "USD")
        usd["total_balance"] = cny["total_balance"] = 5
        self.assertEqual(fetch_keys.parse_deepseek(self.payload(usd, cny))["currency"], "USD")

    def test_default_budget_depends_on_currency(self):
        for currency, budget in (("USD", 10.0), ("CNY", 50.0)):
            with self.subTest(currency=currency):
                got = fetch_keys.parse_deepseek(self.payload({"currency": currency, "total_balance": 5}), None)
                self.assertEqual(got["budget"], budget)
        self.assertEqual(fetch_keys.parse_deepseek(self.payload({"total_balance": 5}))["budget"], 50.0)

    def test_missing_fields(self):
        got = fetch_keys.parse_deepseek(self.payload({"total_balance": 5}))
        self.assertEqual((got["currency"], got["granted_balance"], got["topped_up_balance"]), ("CNY", 0.0, 0.0))
        for total, extra, expected in ((0.5, {}, True), (0, {}, False), (5, {"is_available": False}, False)):
            with self.subTest(total=total, extra=extra):
                got = fetch_keys.parse_deepseek(self.payload({"total_balance": total}, **extra))
                self.assertIs(got["is_available"], expected)

    def test_limits(self):
        for total, budget, percent in ((80, 40, 100.0), (-5, 40, 0.0), (0.5, 0.1, 50.0)):
            with self.subTest(total=total):
                got = fetch_keys.parse_deepseek(self.payload({"total_balance": total}), budget)
                self.assertEqual(got["remaining_pct"], percent)

    def test_no_data(self):
        self.assert_no_data(fetch_keys.parse_deepseek, *NOT_A_DICT, {}, {"balance_infos": "x"}, self.payload(),
                            self.payload(1), self.payload({"total_balance": "abc"}))


class BalanceTest(ParserTest):
    """OpenRouter、GrokBot、硅基流动：只有余额，没有时间窗口。"""

    def test_openrouter_normal(self):
        got = fetch_keys.parse_openrouter({"data": {"total_credits": 30.126, "total_usage": 10.004}})
        self.assertEqual(got, {"updated": NOW, "source": "api", "balance": 20.12, "total_credits": 30.13,
                               "total_usage": 10.0, "currency": "USD", "remaining_pct": 66.8})

    def test_openrouter_limits(self):
        for total, used, balance, percent in ((10, 15, 0.0, 0.0), (0, 0, 0.0, 0.0), (1, 0.5, 0.5, 50.0),
                                              (10, -5, 15.0, 100.0)):
            with self.subTest(total=total, used=used):
                got = fetch_keys.parse_openrouter({"total_credits": total, "total_usage": used})
                self.assertEqual((got["balance"], got["remaining_pct"]), (balance, percent))

    def test_openrouter_no_data(self):
        self.assert_no_data(fetch_keys.parse_openrouter, *NOT_A_DICT, {}, {"data": None}, {"total_credits": 1},
                            {"total_usage": 1}, {"total_credits": "abc", "total_usage": 1})

    def test_grokbot_normal(self):
        got = fetch_web.parse_grokbot_billing({"data": {
            "balance_cents": 1234.5, "total_granted_cents": 5000.6, "total_spent_cents": 3766.6,
            "currency": "eur"}}, 40)
        self.assertEqual(got, {"updated": NOW, "source": "api", "plan": "xAI Prepaid", "balance": 12.35,
                               "currency": "EUR", "total_granted": 50.01, "total_spent": 37.67,
                               "remaining_pct": 30.9})

    def test_grokbot_missing_fields(self):
        got = fetch_web.parse_grokbot_billing({"balance_cents": 1000})
        self.assertEqual((got["currency"], got["total_granted"], got["total_spent"]), ("USD", 0.0, 0.0))
        self.assertEqual(got["remaining_pct"], 40.0)     # 没设预算时按 25 美元算
        self.assertEqual(fetch_web.parse_grokbot_billing({"balance_cents": 1000}, None)["remaining_pct"], 40.0)

    def test_grokbot_limits(self):
        for cents, budget, percent in ((5000, 25, 100.0), (-100, 25, 0.0), (50, 0.1, 50.0)):
            with self.subTest(cents=cents):
                got = fetch_web.parse_grokbot_billing({"balance_cents": cents}, budget)
                self.assertEqual(got["remaining_pct"], percent)

    def test_grokbot_no_data(self):
        self.assert_no_data(fetch_web.parse_grokbot_billing, *NOT_A_DICT, {}, {"balance_cents": "abc"})

    def test_siliconflow_normal(self):
        got = fetch_keys.parse_siliconflow({"data": {
            "totalBalance": "12.346", "chargeBalance": "10.006", "balance": "2.346"}}, 40)
        self.assertEqual(got, {"updated": NOW, "source": "api", "plan": "硅基流动", "balance": 12.35,
                               "charge_balance": 10.01, "gift_balance": 2.35, "currency": "CNY",
                               "budget": 40.0, "remaining_pct": 30.9})

    def test_siliconflow_total_is_added_up_when_missing(self):
        for payload, total in (({"chargeBalance": 10, "balance": 2}, 12.0), ({"chargeBalance": 10}, 10.0),
                               ({"balance": 2}, 2.0)):
            with self.subTest(payload=payload):
                self.assertEqual(fetch_keys.parse_siliconflow(payload)["balance"], total)

    def test_siliconflow_currency_and_default_budget(self):
        for region, currency, budget in (("cn", "CNY", 50.0), ("intl", "USD", 10.0), ("GLOBAL", "USD", 10.0),
                                         ("com", "USD", 10.0)):
            with self.subTest(region=region):
                got = fetch_keys.parse_siliconflow({"totalBalance": 5}, None, region)
                self.assertEqual((got["currency"], got["budget"]), (currency, budget))
        got = fetch_keys.parse_siliconflow({"totalBalance": 5})
        self.assertEqual((got["currency"], got["budget"]), ("CNY", 50.0))
        self.assertEqual((got["charge_balance"], got["gift_balance"]), (0.0, 0.0))

    def test_siliconflow_limits(self):
        got = fetch_keys.parse_siliconflow({"totalBalance": -5, "chargeBalance": -3, "balance": -2}, 40)
        self.assertEqual((got["balance"], got["charge_balance"], got["gift_balance"], got["remaining_pct"]),
                         (0.0, 0.0, 0.0, 0.0))
        self.assertEqual(fetch_keys.parse_siliconflow({"totalBalance": 80}, 40)["remaining_pct"], 100.0)
        self.assertEqual(fetch_keys.parse_siliconflow({"totalBalance": 0.5}, 0.1)["remaining_pct"], 50.0)

    def test_siliconflow_no_data(self):
        self.assert_no_data(fetch_keys.parse_siliconflow, *NOT_A_DICT, {}, {"data": None}, {"totalBalance": "abc"})
