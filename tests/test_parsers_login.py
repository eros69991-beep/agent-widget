"""测登录后查询的几家：Claude、Antigravity、Codex、Muse、Copilot、Cursor。

数据全是编的，预期数字是手算的。
"""
import os

from parser_case import NOT_A_DICT, NOW, RESET, RESET_ISO, TEST_HOME, ParserTest

import common
import fetch_accounts
import fetch_local
import fetch_web


class SafetyTest(ParserTest):
    def test_real_data_folder_is_not_used(self):
        self.assertEqual(common.DATA_DIR, os.path.join(TEST_HOME, ".agent-widget"))


class ClaudeTest(ParserTest):
    WEEK = {"utilization": 75, "resets_at": RESET_ISO}
    WEEK_PARSED = {"used_percentage": 75.0, "resets_at": RESET}

    def test_normal(self):
        got = fetch_local.parse_claude({
            "five_hour": {"utilization": 12.5, "resets_at": "2027-01-15T10:00:00.123456789+00:00"},
            "seven_day": self.WEEK,
            "seven_day_breakdown": {"web": 30},
            "extra_usage": {"is_enabled": True, "utilization": 10, "used_credits": 500, "monthly_limit": 5000,
                            "currency": "USD", "unknown": 1}})
        self.assertEqual(got, {
            "five_hour": {"used_percentage": 12.5, "resets_at": RESET + 0.123456},
            "seven_day": self.WEEK_PARSED,
            "seven_day_breakdown": {"web": 30},
            "extra_usage": {"is_enabled": True, "utilization": 10, "used_credits": 500, "monthly_limit": 5000,
                            "currency": "USD"}})

    def test_one_window_is_null(self):
        # 真实情况：有的账号 five_hour 是 null（见 PR #1）
        nothing_else = {"seven_day_breakdown": None, "extra_usage": None}
        self.assertEqual(fetch_local.parse_claude({"five_hour": None, "seven_day": self.WEEK}),
                         {"five_hour": None, "seven_day": self.WEEK_PARSED, **nothing_else})
        self.assertEqual(fetch_local.parse_claude({"five_hour": self.WEEK, "seven_day": None}),
                         {"five_hour": self.WEEK_PARSED, "seven_day": None, **nothing_else})

    def test_zero_used_is_not_missing(self):
        got = fetch_local.parse_claude({"five_hour": {"utilization": 0}})
        self.assertEqual(got["five_hour"], {"used_percentage": 0.0, "resets_at": None})

    def test_unreadable_reset_time_keeps_the_percent(self):
        for resets_at in (None, "soon", 123):
            with self.subTest(resets_at=resets_at):
                got = fetch_local.parse_claude({"seven_day": {"utilization": 75, "resets_at": resets_at}})
                self.assertEqual(got["seven_day"], {"used_percentage": 75.0, "resets_at": None})

    def test_extra_parts_in_wrong_shape_are_dropped(self):
        for breakdown, extra in (("x", "x"), ([1], [1]), (None, {"is_enabled": False, "utilization": 10})):
            with self.subTest(breakdown=breakdown, extra=extra):
                got = fetch_local.parse_claude({"seven_day": self.WEEK, "seven_day_breakdown": breakdown,
                                            "extra_usage": extra})
                self.assertIsNone(got["seven_day_breakdown"])
                self.assertIsNone(got["extra_usage"])

    def test_no_data(self):
        self.assert_no_data(fetch_local.parse_claude, {}, {"five_hour": None, "seven_day": None},
                            {"five_hour": "x", "seven_day": [1]}, {"five_hour": {}, "seven_day": {"utilization": None}},
                            {"extra_usage": {"is_enabled": True}})


class AntigravitySummaryTest(ParserTest):
    @staticmethod
    def payload(*buckets):
        return {"response": {"groups": [{"buckets": list(buckets)}]}}

    def test_normal(self):
        got = fetch_local.parse_summary(self.payload(
            {"bucketId": "gemini-5h", "remainingFraction": 0.25, "resetTime": RESET_ISO},
            {"bucket_id": "3p-weekly", "remaining_fraction": 0.5, "reset_time": RESET_ISO}))
        self.assertEqual(got, {
            "gemini-5h": {"remaining_fraction": 0.25, "reset_time": RESET_ISO, "reset_epoch": RESET},
            "3p-weekly": {"remaining_fraction": 0.5, "reset_time": RESET_ISO, "reset_epoch": RESET}})

    def test_missing_fraction_with_reset_time_means_used_up(self):
        got = fetch_local.parse_summary(self.payload({"bucketId": "a", "resetTime": RESET_ISO}))
        self.assertEqual(got["a"]["remaining_fraction"], 0.0)

    def test_missing_fraction_without_reset_time_means_full(self):
        got = fetch_local.parse_summary(self.payload({"bucketId": "a"}))
        self.assertEqual(got, {"a": {"remaining_fraction": 1.0}})

    def test_missing_fraction_with_zero_epoch_means_full(self):
        got = fetch_local.parse_summary(self.payload({"bucketId": "a", "resetTime": "1970-01-01T00:00:00Z"}))
        self.assertEqual(got["a"]["remaining_fraction"], 1.0)

    def test_unreadable_reset_time_has_no_epoch(self):
        got = fetch_local.parse_summary(self.payload({"bucketId": "a", "remainingFraction": 0.5, "resetTime": "soon"}))
        self.assertEqual(got, {"a": {"remaining_fraction": 0.5, "reset_time": "soon"}})

    def test_bucket_without_id_does_not_hide_the_next_one(self):
        got = fetch_local.parse_summary(self.payload(
            {"remainingFraction": 0.5}, {"bucketId": "a", "remainingFraction": 0.75}))
        self.assertEqual(got, {"a": {"remaining_fraction": 0.75}})

    def test_missing_fields(self):
        for payload in (None, {}, {"response": None}, {"response": {}}, {"response": {"groups": [{}]}}):
            with self.subTest(payload=payload):
                self.assertEqual(fetch_local.parse_summary(payload), {})


class AgyUsageTest(ParserTest):
    def test_normal(self):
        got = fetch_accounts.parse_agy_usage({"command": {"data": {"groups": [{"buckets": [
            {"id": "gemini-5h", "remaining_fraction": 0.25, "reset_time": RESET_ISO},
            {"id": "gemini-weekly", "remaining_fraction": "0.5", "reset_time": RESET}]}]}}})
        self.assertEqual(got, {"updated": NOW, "source": "agy", "quota": {
            "gemini-5h": {"remaining_fraction": 0.25, "reset_time": RESET_ISO, "reset_epoch": RESET},
            "gemini-weekly": {"remaining_fraction": 0.5, "reset_time": RESET, "reset_epoch": RESET}}})

    def test_groups_at_top_level_and_fraction_is_clamped(self):
        got = fetch_accounts.parse_agy_usage({"groups": [{"buckets": [
            {"id": "high", "remaining_fraction": 1.5}, {"id": "low", "remaining_fraction": -1}]}]})
        self.assertEqual(got["quota"]["high"]["remaining_fraction"], 1.0)
        self.assertEqual(got["quota"]["low"]["remaining_fraction"], 0.0)

    def test_bad_items_do_not_hide_good_ones(self):
        got = fetch_accounts.parse_agy_usage({"groups": ["x", {}, {"buckets": [
            "x", {"remaining_fraction": 0.5}, {"id": "a"}, {"id": "b", "remaining_fraction": "abc"},
            {"id": "ok", "remaining_fraction": 0.5}]}]})
        self.assertEqual(list(got["quota"]), ["ok"])

    def test_no_data(self):
        self.assert_no_data(fetch_accounts.parse_agy_usage, *NOT_A_DICT, {}, {"groups": "x"}, {"groups": []})


class CodexTest(ParserTest):
    @staticmethod
    def payload(primary=None, secondary=None):
        return {"rate_limit": {"primary_window": primary, "secondary_window": secondary}}

    def test_normal(self):
        got = fetch_local.parse_codex(self.payload(
            {"used_percent": 30, "limit_window_seconds": 18000, "reset_at": RESET},
            {"used_percent": 60, "limit_window_seconds": 604800, "reset_at": RESET}))
        self.assertEqual(got, {
            "five_hour": {"used_percentage": 30.0, "resets_at": RESET, "window_seconds": 18000},
            "weekly": {"used_percentage": 60.0, "resets_at": RESET, "window_seconds": 604800}})

    def test_window_length_decides_the_kind(self):
        for seconds, kind in ((1, "five_hour"), (86400, "five_hour"), (86401, "weekly"), (None, "weekly")):
            with self.subTest(seconds=seconds):
                got = fetch_local.parse_codex(self.payload({"used_percent": 1, "limit_window_seconds": seconds}))
                self.assertEqual(list(got), [kind])

    def test_reset_after_seconds_counts_from_now(self):
        got = fetch_local.parse_codex(self.payload({"used_percent": 1, "reset_after_seconds": 7200}))
        self.assertEqual(got["weekly"]["resets_at"], RESET)

    def test_reset_in_milliseconds(self):
        got = fetch_local.parse_codex(self.payload({"used_percent": 1, "reset_at": RESET * 1000}))
        self.assertEqual(got["weekly"]["resets_at"], RESET)

    def test_window_without_percent_does_not_hide_the_other(self):
        got = fetch_local.parse_codex(self.payload({"limit_window_seconds": 18000}, {"used_percent": 0}))
        self.assertEqual(got, {"weekly": {"used_percentage": 0.0, "resets_at": None, "window_seconds": 0}})

    def test_missing_fields(self):
        for payload in (None, {}, {"rate_limit": None}, self.payload(), self.payload("x", [1])):
            with self.subTest(payload=payload):
                self.assertEqual(fetch_local.parse_codex(payload), {})


class MuseTest(ParserTest):
    def test_normal(self):
        got = fetch_web.parse_muse({"subscription": {
            "tier": {"name": "Plus"}, "subscription_type": "monthly", "status_subtitle": "续订中",
            "usage": {"state": "active", "percent_used": 40, "resets_at": RESET_ISO, "quota_status": "ok"},
            "usage_row_label": "用量", "usage_row_value_label": "40%", "usage_row_footer": "每周恢复",
            "topup_balance": 3, "topup_total": "10", "topup_row_label": "加量", "topup_row_value_label": "3/10"}})
        self.assertEqual(got, {
            "updated": NOW, "source": "api", "tier": "Plus", "subscription_type": "monthly",
            "status_subtitle": "续订中",
            "usage": {"state": "ACTIVE", "used_percentage": 40.0, "resets_at": RESET, "quota_status": "OK",
                      "label": "用量", "value_label": "40%", "footer": "每周恢复"},
            "topup": {"balance": 3.0, "total": 10.0, "label": "加量", "value_label": "3/10"}})

    def test_camel_case_names_without_wrapper(self):
        got = fetch_web.parse_muse({"usage": {"percentUsed": "40", "resetsAt": RESET * 1000, "quotaStatus": "ok"},
                                  "topupBalance": 3, "topupTotal": 10})
        self.assertEqual(got["usage"]["used_percentage"], 40.0)
        self.assertEqual(got["usage"]["resets_at"], RESET)
        self.assertEqual(got["usage"]["quota_status"], "OK")
        self.assertEqual((got["topup"]["balance"], got["topup"]["total"]), (3.0, 10.0))

    def test_missing_fields_use_defaults(self):
        got = fetch_web.parse_muse({"tier": {"tier_code": "T1"}})
        self.assertEqual(got, {
            "updated": NOW, "source": "api", "tier": "T1", "subscription_type": None, "status_subtitle": "",
            "usage": {"state": "UNKNOWN", "used_percentage": None, "resets_at": None, "quota_status": None,
                      "label": "", "value_label": "", "footer": ""},
            "topup": None})

    def test_tier_name_falls_back(self):
        usage = {"percent_used": 1}
        self.assertEqual(fetch_web.parse_muse({"usage": usage, "subscription_type": "monthly"})["tier"], "monthly")
        self.assertEqual(fetch_web.parse_muse({"usage": usage})["tier"], "Muse")

    def test_percent_is_clamped_and_bad_values_are_dropped(self):
        for raw, expected in ((150, 100.0), (-5, 0.0), ("abc", None)):
            with self.subTest(raw=raw):
                got = fetch_web.parse_muse({"usage": {"percent_used": raw}})
                self.assertEqual(got["usage"]["used_percentage"], expected)
        self.assertIsNone(fetch_web.parse_muse({"usage": {"state": "x"}, "topup_balance": "abc"})["topup"])

    def test_topup_with_only_one_number(self):
        usage = {"state": "x"}
        only_balance = fetch_web.parse_muse({"usage": usage, "topup_balance": 3})["topup"]
        only_total = fetch_web.parse_muse({"usage": usage, "topup_total": 10})["topup"]
        self.assertEqual(only_balance, {"balance": 3.0, "total": 0.0, "label": "", "value_label": ""})
        self.assertEqual(only_total, {"balance": 0.0, "total": 10.0, "label": "", "value_label": ""})

    def test_no_data(self):
        self.assert_no_data(fetch_web.parse_muse, *NOT_A_DICT, {}, {"tier": "x", "usage": "x"})


class CopilotTest(ParserTest):
    @staticmethod
    def payload(**snapshots):
        return {"quota_snapshots": snapshots}

    def test_normal(self):
        got = fetch_web.parse_copilot({
            "copilot_plan": "pro", "quota_reset_date_utc": RESET_ISO, "quota_snapshots": {
                "premium_interactions": {"percent_remaining": 66.666, "remaining": 200, "entitlement": 300},
                "chat": {"unlimited": True}}})
        self.assertEqual(got, {
            "updated": NOW, "source": "api", "plan": "pro",
            "premium": {"used_percentage": 33.33, "resets_at": RESET, "remaining": 200, "entitlement": 300},
            "chat": {"used_percentage": 0.0, "resets_at": RESET, "unlimited": True}})

    def test_percent_from_counts(self):
        for entitlement, remaining, used in ((300, 75, 75.0), (1, 0.5, 50.0), (10, 20, 0.0), (10, -5, 100.0)):
            with self.subTest(remaining=remaining):
                got = fetch_web.parse_copilot(self.payload(chat={"entitlement": entitlement, "remaining": remaining}))
                self.assertEqual(got["chat"]["used_percentage"], used)

    def test_missing_fields(self):
        got = fetch_web.parse_copilot(dict(self.payload(completions={"percent_remaining": 50}),
                                         quota_reset_date=RESET_ISO))
        self.assertEqual(got, {"updated": NOW, "source": "api", "plan": "Copilot", "premium": None, "chat": None})
        got = fetch_web.parse_copilot(dict(self.payload(chat={"percent_remaining": 50}), quota_reset_date=RESET_ISO))
        self.assertEqual(got["chat"]["resets_at"], RESET)

    def test_no_data(self):
        self.assert_no_data(fetch_web.parse_copilot, *NOT_A_DICT, {}, {"quota_snapshots": "x"}, self.payload(),
                            self.payload(chat="x"), self.payload(chat={"percent_remaining": "abc"}),
                            self.payload(chat={"entitlement": 0, "remaining": 0}),
                            self.payload(chat={"entitlement": 10}))


class CursorTest(ParserTest):
    @staticmethod
    def payload(plan=None, on_demand=None, **extra):
        return dict({"individualUsage": {"plan": plan, "onDemand": on_demand}}, **extra)

    def test_summary_normal(self):
        got = fetch_web.parse_cursor_summary(self.payload(
            {"used": 512.6, "limit": 2050.4, "remaining": 1537.8, "totalPercentUsed": 25.004,
             "autoPercentUsed": 10.06, "apiPercentUsed": 20.06},
            {"enabled": True, "used": 1000.6, "limit": 4000.6, "remaining": 3000.6},
            membershipType="pro", billingCycleEnd=RESET_ISO))
        self.assertEqual(got, {
            "updated": NOW, "source": "api", "plan": "Cursor Pro", "is_unlimited": False,
            "monthly": {"used_percentage": 25.0, "resets_at": RESET, "used_usd": 5.13, "limit_usd": 20.5,
                        "remaining_usd": 15.38, "auto_pct": 10.1, "api_pct": 20.1},
            "on_demand": {"enabled": True, "used_usd": 10.01, "limit_usd": 40.01, "remaining_usd": 30.01,
                          "used_percentage": 25.01},
            "remaining_pct": 75.0, "resets_at": RESET})

    def test_summary_plan_names(self):
        for raw, name in (("free", "Cursor Hobby"), ("hobby", "Cursor Hobby"), ("PRO", "Cursor Pro"),
                          ("pro_plus", "Cursor Pro+"), ("ultra", "Cursor Ultra"), ("team", "Cursor Team"),
                          ("enterprise", "Cursor Enterprise"), ("student", "Cursor Student"), (None, "Cursor")):
            with self.subTest(raw=raw):
                got = fetch_web.parse_cursor_summary(self.payload({"totalPercentUsed": 1}, membershipType=raw))
                self.assertEqual(got["plan"], name)

    def test_summary_percent_from_amounts_is_clamped(self):
        for used, limit, expected in ((50, 200, 25.0), (300, 200, 100.0), (-5, 200, 0.0), (0.5, 1, 50.0)):
            with self.subTest(used=used):
                got = fetch_web.parse_cursor_summary(self.payload({"used": used, "limit": limit}))
                self.assertEqual(got["monthly"]["used_percentage"], expected)
                self.assertEqual(got["remaining_pct"], 100.0 - expected)

    def test_summary_remaining_percent_is_rounded(self):
        got = fetch_web.parse_cursor_summary(self.payload({"used": 1, "limit": 3}))
        self.assertEqual((got["monthly"]["used_percentage"], got["remaining_pct"]), (33.33, 66.7))

    def test_summary_amounts_are_clamped(self):
        got = fetch_web.parse_cursor_summary(self.payload(
            {"totalPercentUsed": 1, "remaining": -5, "limit": 0, "autoPercentUsed": 150, "apiPercentUsed": -1}))
        self.assertEqual(got["monthly"], {"used_percentage": 1.0, "resets_at": None, "remaining_usd": 0.0,
                                          "auto_pct": 100.0, "api_pct": 0.0})
        got = fetch_web.parse_cursor_summary(self.payload(
            {"totalPercentUsed": 1, "autoPercentUsed": -1, "apiPercentUsed": 150}))
        self.assertEqual((got["monthly"]["auto_pct"], got["monthly"]["api_pct"]), (0.0, 100.0))

    def test_summary_small_limit_is_kept(self):
        got = fetch_web.parse_cursor_summary(self.payload({"used": 0, "limit": 1}))
        self.assertEqual(got["monthly"]["limit_usd"], 0.01)

    def test_summary_unlimited(self):
        got = fetch_web.parse_cursor_summary({"isUnlimited": True})
        self.assertTrue(got["is_unlimited"])
        self.assertEqual(got["monthly"], {"used_percentage": 0.0, "resets_at": None})
        self.assertEqual(got["remaining_pct"], 100.0)
        got = fetch_web.parse_cursor_summary(self.payload({"totalPercentUsed": 5}, isUnlimited=True))
        self.assertEqual(got["monthly"]["used_percentage"], 5.0)

    def test_summary_on_demand_only(self):
        for on_demand, expected in (
                ({"used": 1000}, {"used_usd": 10.0}),
                ({"used": 1000, "limit": 0}, {"used_usd": 10.0}),
                ({"used": 1}, {"used_usd": 0.01}),
                ({"used": 1000, "limit": 4000},
                 {"used_usd": 10.0, "limit_usd": 40.0, "remaining_usd": 30.0, "used_percentage": 25.0}),
                ({"used": 5000, "limit": 4000},
                 {"used_usd": 50.0, "limit_usd": 40.0, "remaining_usd": 0.0, "used_percentage": 100.0}),
                ({"used": -100, "limit": 4000, "remaining": -1},
                 {"used_usd": -1.0, "limit_usd": 40.0, "remaining_usd": 0.0, "used_percentage": 0.0}),
                ({"limit": 1},
                 {"used_usd": 0.0, "limit_usd": 0.01, "remaining_usd": 0.01, "used_percentage": 0.0})):
            with self.subTest(on_demand=on_demand):
                got = fetch_web.parse_cursor_summary(self.payload(None, dict(on_demand, enabled=True)))
                self.assertEqual(got["on_demand"], dict(expected, enabled=True))
                self.assertIsNone(got["monthly"])
                self.assertIsNone(got["remaining_pct"])

    def test_summary_no_data(self):
        self.assert_no_data(
            fetch_web.parse_cursor_summary, *NOT_A_DICT, {}, {"individualUsage": "x"}, {"membershipType": "pro"},
            self.payload({"used": 5}), self.payload({"used": 5, "limit": 0}), self.payload({"totalPercentUsed": "abc"}),
            self.payload(None, {"enabled": False, "used": 1000}), self.payload(None, {"enabled": True}),
            self.payload(None, {"enabled": True, "limit": 0}))

    def test_team_spend_normal(self):
        got = fetch_web.parse_cursor_admin_spend({"teamMemberSpend": [
            {"spendCents": 1000.6, "hardLimitOverrideDollars": 30}, {"spendCents": 500, "limitDollars": 20}, "x"]})
        self.assertEqual(got, {
            "updated": NOW, "source": "api", "plan": "Cursor Team (3人)", "is_unlimited": False,
            "monthly": {"used_percentage": 30.01, "resets_at": None, "used_usd": 15.01, "limit_usd": 50.0,
                        "remaining_usd": 34.99},
            "on_demand": None, "remaining_pct": 70.0, "resets_at": None})

    def test_team_spend_without_limit_uses_40_dollars_each(self):
        got = fetch_web.parse_cursor_admin_spend({"teamMemberSpend": [{"spendCents": 2000}, {}]})
        self.assertEqual(got["monthly"], {"used_percentage": 25.0, "resets_at": None, "used_usd": 20.0,
                                          "limit_usd": 80.0, "remaining_usd": 60.0})

    def test_team_spend_limit_is_rounded(self):
        got = fetch_web.parse_cursor_admin_spend({"teamMemberSpend": [{"limitDollars": 50.006}]})
        self.assertEqual(got["monthly"]["limit_usd"], 50.01)

    def test_team_spend_is_clamped(self):
        for cents, used, remaining_usd, remaining in ((9000, 100.0, 0.0, 0.0), (-100, 0.0, 51.0, 100.0)):
            with self.subTest(cents=cents):
                got = fetch_web.parse_cursor_admin_spend({"teamMemberSpend": [{"spendCents": cents, "limitDollars": 50}]})
                self.assertEqual(got["monthly"]["used_percentage"], used)
                self.assertEqual(got["monthly"]["remaining_usd"], remaining_usd)
                self.assertEqual(got["remaining_pct"], remaining)

    def test_team_spend_no_data(self):
        self.assert_no_data(fetch_web.parse_cursor_admin_spend, *NOT_A_DICT, {}, {"teamMemberSpend": "x"},
                            {"teamMemberSpend": []})
