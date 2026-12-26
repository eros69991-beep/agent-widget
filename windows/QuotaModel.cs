// 把数据文件变成要画的圆环，逻辑同 Mac 版。

using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.Linq;
using System.Windows.Forms;

namespace AgentWidget
{
    // ===================== 圆环数据（逻辑同 Mac 版） =====================
    class Ring
    {
        public string Id, Label, Sub, Icon, ValueText;
        public double? Pct;       // 剩余百分比，null = 还没有数据
        public double? ResetAt;   // 精确重置时间戳
        public Color Color;

        public Ring(string id, string label, string icon, double? pct, Color color, string sub, double? resetAt)
            : this(id, label, icon, pct, color, sub, resetAt, null) { }

        public Ring(string id, string label, string icon, double? pct, Color color, string sub, double? resetAt, string valueText)
        {
            Id = id; Label = label; Icon = icon; Pct = pct; Color = color; Sub = sub; ResetAt = resetAt; ValueText = valueText;
        }
    }

    class ProviderGroup
    {
        public string Id, Name, Icon;
        public Color Color;
        public bool IsDevice;
        public int AccountCount;
        public List<Ring> Rings;

        public ProviderGroup(string id, string name, string icon, Color color, bool isDevice, List<Ring> rings)
        {
            Id = id; Name = name; Icon = icon; Color = color; IsDevice = isDevice; Rings = rings; AccountCount = 1;
        }
    }

    static class Model
    {
        public static readonly Color Clay = Color.FromArgb(217, 120, 87);
        public static readonly Color GeminiBlue = Color.FromArgb(77, 140, 245);
        public static readonly Color Ag3pPurple = Color.FromArgb(158, 115, 250);
        public static readonly Color CodexSilver = Color.FromArgb(219, 224, 235);
        public static readonly Color MuseTeal = Color.FromArgb(56, 199, 191);
        public static readonly Color CursorTint = Color.FromArgb(143, 184, 255);
        public static readonly Color WindsurfAqua = Color.FromArgb(20, 204, 184);
        public static readonly Color TraeCoral = Color.FromArgb(252, 87, 112);
        public static readonly Color GrokGold = Color.FromArgb(242, 158, 64);
        public static readonly Color KimiCyan = Color.FromArgb(64, 184, 255);
        public static readonly Color MinimaxCoral = Color.FromArgb(250, 107, 133);
        public static readonly Color GlmIndigo = Color.FromArgb(92, 128, 250);
        public static readonly Color DeepseekBlue = Color.FromArgb(77, 158, 250);
        public static readonly Color SiliconPurple = Color.FromArgb(148, 112, 250);
        public static readonly Color WorkbuddyGreen = Color.FromArgb(31, 199, 143);
        public static readonly Color CopilotMint = Color.FromArgb(115, 219, 173);
        public static readonly Color OpenrouterAmber = Color.FromArgb(245, 173, 61);
        public static readonly Color Green = Color.FromArgb(48, 209, 89);
        public static readonly Color LowRed = Color.FromArgb(255, 69, 59);

        static string FmtMoney(double v, string cur)
        {
            string sym = (cur != null && cur.ToUpperInvariant() == "CNY") ? "¥" : "$";
            return v >= 100 ? (sym + ((int)Math.Round(v)).ToString()) : (sym + v.ToString("0.0", CultureInfo.InvariantCulture));
        }

        // 一个窗口的圆环：太久没查到新数字时，百分比是 null，下面的小字写多久前更新的
        static Ring WindowRing(string id, string label, string icon, Color color, double used, double? reset, double? updated)
        {
            double? pct = QuotaWindow.Remaining(used, reset, updated, Util.Now());
            return new Ring(id, label, icon, pct, color, pct == null ? Util.UpdatedAgo(updated) : Util.Countdown(reset), reset);
        }

        static Ring WinRing(Dictionary<string, object> d, string key, string id, string label, string icon, Color col)
        {
            var w = Json.Get(d, key);
            double? used = Json.Num(Json.Get(w, "used_percentage"));
            if (used == null) return null;
            double? reset = Json.Num(Json.Get(w, "resets_at"));
            return WindowRing(id, label, icon, col, used.Value, reset, Json.Num(Json.Get(d, "updated")));
        }

        // 有的服务直接给“还剩多少”。重置之前的旧数字不能用，text（积分、次数）也一样
        static Ring LeftRing(string id, string label, string icon, Color color, double? left, double? reset, double? updated, string text = null)
        {
            double now = Util.Now();
            double? pct = left == null ? null : QuotaWindow.Left(left.Value, reset, updated, now);
            string sub = left != null && pct == null ? Util.UpdatedAgo(updated) : Util.Countdown(reset);
            return new Ring(id, label, icon, pct, color, sub, reset, QuotaWindow.IsFromBeforeReset(reset, updated, now) ? null : text);
        }

        static Ring LeftRing(string id, string label, string icon, Color color, double? left, object d, string text = null)
        {
            return LeftRing(id, label, icon, color, left, Json.Num(Json.Get(d, "resets_at")), Json.Num(Json.Get(d, "updated")), text);
        }

        static List<Ring> ExtraProviderRings(string id, string icon, Color col)
        {
            var d = Store.Load(id + ".json");
            var list = new List<Ring>();
            if (d == null || d.Count == 0) return list;
            if (id == "muse")
            {
                var u = Json.Get(d, "usage");
                string st = (Json.Str(Json.Get(u, "state")) ?? "").ToUpperInvariant();
                if (st == "UNLIMITED")
                    list.Add(new Ring("mu-main", I18n.L("额度", "Quota"), icon, 100, col, Util.Countdown(Json.Num(Json.Get(u, "resets_at"))), Json.Num(Json.Get(u, "resets_at")), I18n.L("不限", "∞")));
                else
                {
                    var r = WinRing(d, "usage", "mu-main", I18n.L("额度", "Quota"), icon, col);
                    if (r != null) list.Add(r);
                }
            }
            else if (id == "cursor")
            {
                object unlim = Json.Get(d, "is_unlimited");
                if (unlim is bool && (bool)unlim)
                    list.Add(new Ring("cur-plan", I18n.L("套餐", "Plan"), icon, 100, col, Util.Countdown(Json.Num(Json.Get(d, "resets_at"))), Json.Num(Json.Get(d, "resets_at")), I18n.L("不限", "∞")));
                else
                {
                    var m = WinRing(d, "monthly", "cur-plan", I18n.L("月额", "Monthly"), icon, col);
                    if (m != null) list.Add(m);
                    else if (Json.Num(Json.Get(d, "remaining_pct")) != null)
                        list.Add(LeftRing("cur-plan", I18n.L("月额", "Monthly"), icon, col, Json.Num(Json.Get(d, "remaining_pct")), d));
                }
                var od = Json.Get(d, "on_demand");
                object odEn = Json.Get(od, "enabled");
                double? odUsed = Json.Num(Json.Get(od, "used_usd"));
                if (odEn is bool && (bool)odEn && odUsed != null && odUsed.Value > 0)
                {
                    double? odLim = Json.Num(Json.Get(od, "limit_usd"));
                    double? odRem = Json.Num(Json.Get(od, "remaining_usd"));
                    double pct = (odLim != null && odLim.Value > 0) ? Math.Max(0, Math.Min(100, (1.0 - odUsed.Value / odLim.Value) * 100.0)) : 100;
                    double show = odRem != null ? odRem.Value : ((odLim != null && odLim.Value > 0) ? Math.Max(0, odLim.Value - odUsed.Value) : odUsed.Value);
                    list.Add(new Ring("cur-od", I18n.L("按量", "On-Demand"), icon, pct, col, "OnDemand", null, FmtMoney(show, "USD")));
                }
            }
            else if (id == "windsurf")
            {
                var day = WinRing(d, "daily", "ws-day", I18n.L("日额", "Daily"), icon, col);
                var wk = WinRing(d, "weekly", "ws-wk", I18n.L("周额", "Weekly"), icon, col);
                if (day != null) list.Add(day);
                if (wk != null) list.Add(wk);
                if (list.Count == 0 && Json.Num(Json.Get(d, "remaining_pct")) != null)
                    list.Add(LeftRing("ws-main", I18n.L("额度", "Quota"), icon, col, Json.Num(Json.Get(d, "remaining_pct")), d));
            }
            else if (id == "trae")
            {
                var m = WinRing(d, "monthly", "tr-m", I18n.L("月额", "Monthly"), icon, col);
                if (m != null) list.Add(m);
                else if (Json.Num(Json.Get(d, "remaining_requests")) != null)
                {
                    double rem = Json.Num(Json.Get(d, "remaining_requests")).Value;
                    double? tot = Json.Num(Json.Get(d, "total_requests"));
                    double pct = Json.Num(Json.Get(d, "remaining_pct")) ?? ((tot != null && tot.Value > 0) ? Math.Max(0, Math.Min(100, rem / tot.Value * 100)) : 100);
                    list.Add(LeftRing("tr-req", I18n.L("快请", "Fast"), icon, col, pct, d, ((int)Math.Round(rem)).ToString()));
                }
                else if (Json.Num(Json.Get(d, "remaining_pct")) != null)
                    list.Add(LeftRing("tr-m", I18n.L("月额", "Monthly"), icon, col, Json.Num(Json.Get(d, "remaining_pct")), d));
                if (Json.Num(Json.Get(d, "balance")) != null)
                    list.Add(new Ring("tr-bal", list.Count == 0 ? I18n.L("余额", "Balance") : I18n.L("额度", "Quota"), icon, Json.Num(Json.Get(d, "remaining_pct")) ?? 100, col, I18n.L("月余额", "Monthly balance"), Json.Num(Json.Get(d, "resets_at")), FmtMoney(Json.Num(Json.Get(d, "balance")).Value, Json.Str(Json.Get(d, "currency")) ?? "USD")));
            }
            else if (id == "grokbot")
            {
                var wk = WinRing(d, "weekly", "gb-wk", I18n.L("周池", "Weekly"), icon, col);
                if (wk != null) list.Add(wk);
                else if (Json.Num(Json.Get(d, "remaining_pct")) != null && Json.Num(Json.Get(d, "balance")) == null)
                    list.Add(LeftRing("gb-wk", I18n.L("周池", "Weekly"), icon, col, Json.Num(Json.Get(d, "remaining_pct")), d));
                if (Json.Num(Json.Get(d, "balance")) != null)
                    list.Add(new Ring("gb-bal", list.Count == 0 ? I18n.L("余额", "Balance") : I18n.L("加量", "Top-up"), icon, Json.Num(Json.Get(d, "remaining_pct")) ?? 100, col, "Additional", null, FmtMoney(Json.Num(Json.Get(d, "balance")).Value, Json.Str(Json.Get(d, "currency")) ?? "USD")));
            }
            else if (id == "workbuddy")
            {
                double? rem = Json.Num(Json.Get(d, "remaining_credits"));
                double? pct = Json.Num(Json.Get(d, "remaining_pct"));
                if (rem != null || pct != null)
                    list.Add(LeftRing("wb-main", I18n.L("积分", "Credits"), icon, col, pct ?? 100, d, rem != null ? ((int)Math.Round(rem.Value)).ToString() : null));
            }
            else if (id == "kimi" || id == "minimax" || id == "glm")
            {
                var w5 = WinRing(d, "five_hour", id + "-5h", "5h", icon, col);
                var ww = WinRing(d, "weekly", id + "-wk", I18n.L("周", "Week"), icon, col) ?? WinRing(d, "secondary", id + "-sec", I18n.L("周期", "Cycle"), icon, col);
                if (w5 != null) list.Add(w5);
                if (ww != null) list.Add(ww);
                if (list.Count == 0 && Json.Num(Json.Get(d, "balance")) != null)
                    list.Add(new Ring(id + "-bal", I18n.L("余额", "Balance"), icon, Json.Num(Json.Get(d, "remaining_pct")) ?? 100, col, I18n.L("余额", "Balance"), null, FmtMoney(Json.Num(Json.Get(d, "balance")).Value, Json.Str(Json.Get(d, "currency")) ?? "CNY")));
            }
            else if (id == "deepseek" || id == "siliconflow" || id == "openrouter")
            {
                double? bal = Json.Num(Json.Get(d, "balance"));
                if (bal != null)
                {
                    string cur = Json.Str(Json.Get(d, "currency")) ?? (id == "openrouter" ? "USD" : "CNY");
                    list.Add(new Ring(id + "-bal", I18n.L("余额", "Balance"), icon, Json.Num(Json.Get(d, "remaining_pct")) ?? (bal.Value > 0 ? 100 : 0), col, I18n.L("余额", "Balance"), null, FmtMoney(bal.Value, cur)));
                }
            }
            else if (id == "copilot")
            {
                var p = WinRing(d, "premium", "cp-prem", I18n.L("高级", "Premium"), icon, col);
                var ch = WinRing(d, "chat", "cp-chat", I18n.L("对话", "Chat"), icon, col);
                if (p != null) list.Add(p);
                if (ch != null) list.Add(ch);
            }
            return list;
        }

        static Ring ClaudeRing(Dictionary<string, object> c, string key, string label)
        {
            var w = Json.Get(c, key);
            double? reset = Json.Num(Json.Get(w, "resets_at"));
            double? used = Json.Num(Json.Get(w, "used_percentage"));
            if (used == null) return new Ring("c-" + key, label, "claude", null, Clay, Util.Countdown(reset), reset);
            return WindowRing("c-" + key, label, "claude", Clay, used.Value, reset, Json.Num(Json.Get(c, "updated")));
        }

        static Ring AgBucketRing(Dictionary<string, object> g, string prefix, string[] match, string label, string id, string icon, Color color)
        {
            var quota = Json.Get(g, "quota") as Dictionary<string, object>;
            if (quota == null) return null;
            double? updated = Json.Num(Json.Get(g, "updated"));
            var keys = quota.Keys.OrderBy(k => k, StringComparer.Ordinal).ToList();
            string pick = keys.FirstOrDefault(k => k.ToLowerInvariant().Contains(prefix) && match.Any(m => k.ToLowerInvariant().Contains(m)));
            if (pick == null) return null;
            var b = quota[pick];
            double? pct = null, reset = null;
            var f = Json.Num(Json.Get(b, "remaining_fraction"));
            if (f != null) pct = f.Value * 100;
            reset = Json.Num(Json.Get(b, "reset_epoch"))
                ?? Util.IsoToEpoch(Json.Str(Json.Get(b, "reset_time")));
            if (reset == null)
            {
                var r = Json.Num(Json.Get(b, "reset_in_seconds"));
                if (r != null) reset = (updated ?? 0) + r.Value;
            }
            // 重置之后查到过：数字是真的，只是没给新的重置时间
            if (reset != null && reset.Value < Util.Now() && (pct == null || !QuotaWindow.IsFromBeforeReset(reset, updated, Util.Now()))) reset = null;
            return LeftRing(id, label, icon, color, pct, reset, updated);
        }

        static Ring CodexRing(Dictionary<string, object> x, string key, string label)
        {
            var w = Json.Get(x, key);
            double? used = Json.Num(Json.Get(w, "used_percentage"));
            if (used == null) return null;
            double? reset = Json.Num(Json.Get(w, "resets_at"));
            return WindowRing("x-" + key, label, "codex", CodexSilver, used.Value, reset, Json.Num(Json.Get(x, "updated")));
        }

        public static List<ProviderGroup> BuildGroups()
        {
            var claudeData = Store.Load("claude.json");
            var geminiData = Store.Load("gemini.json");
            var codexData = Store.Load("codex.json");

            var claude = new List<Ring> { ClaudeRing(claudeData, "five_hour", "5h"), ClaudeRing(claudeData, "seven_day", I18n.L("7天", "7d")) };

            var g5 = AgBucketRing(geminiData, "gemini", new[] { "5h", "five" }, "5h", "g-5h", "gemini", GeminiBlue)
                ?? new Ring("g-5h", "5h", "gemini", null, GeminiBlue, "", null);
            var gw = AgBucketRing(geminiData, "gemini", new[] { "week", "7d" }, I18n.L("周", "Week"), "g-week", "gemini", GeminiBlue)
                ?? new Ring("g-week", I18n.L("周", "Week"), "gemini", null, GeminiBlue, "", null);
            var gemini = new List<Ring> { g5, gw };

            var ag3pReal = new List<Ring> {
                AgBucketRing(geminiData, "3p", new[] { "5h", "five" }, "5h", "a3-5h", "ag3p", Ag3pPurple),
                AgBucketRing(geminiData, "3p", new[] { "week", "7d" }, I18n.L("周", "Week"), "a3-week", "ag3p", Ag3pPurple)
            }.Where(r => r != null).ToList();
            var ag3p = ag3pReal.Count > 0 ? ag3pReal : new List<Ring> {
                new Ring("a3-5h", "5h", "ag3p", null, Ag3pPurple, "", null),
                new Ring("a3-week", I18n.L("周", "Week"), "ag3p", null, Ag3pPurple, "", null) };

            var codexReal = new List<Ring> { CodexRing(codexData, "five_hour", "5h"), CodexRing(codexData, "weekly", I18n.L("周", "Week")) }
                .Where(r => r != null).ToList();
            var codex = codexReal.Count > 0 ? codexReal : new List<Ring> {
                new Ring("x-five_hour", "5h", "codex", null, CodexSilver, "", null),
                new Ring("x-weekly", I18n.L("周", "Week"), "codex", null, CodexSilver, "", null) };

            var map = new Dictionary<string, ProviderGroup>();
            map["claude"] = new ProviderGroup("claude", "Claude", "claude", Clay, false, claude);
            map["gemini"] = new ProviderGroup("gemini", "AG Gemini", "gemini", GeminiBlue, false, gemini);
            map["ag3p"] = new ProviderGroup("ag3p", "AG Claude/GPT", "ag3p", Ag3pPurple, false, ag3p);
            map["codex"] = new ProviderGroup("codex", "Codex", "codex", CodexSilver, false, codex);

            var extraDefs = new object[][] {
                new object[] { "muse", "Muse", "muse", MuseTeal },
                new object[] { "cursor", "Cursor", "cursor", CursorTint },
                new object[] { "windsurf", "Windsurf", "windsurf", WindsurfAqua },
                new object[] { "trae", "Trae", "trae", TraeCoral },
                new object[] { "grokbot", "GrokBot", "grokbot", GrokGold },
                new object[] { "kimi", "Kimi", "kimi", KimiCyan },
                new object[] { "minimax", "MiniMax", "minimax", MinimaxCoral },
                new object[] { "glm", I18n.L("智谱GLM", "Zhipu GLM"), "glm", GlmIndigo },
                new object[] { "deepseek", "DeepSeek", "deepseek", DeepseekBlue },
                new object[] { "siliconflow", I18n.L("硅基流动", "SiliconFlow"), "siliconflow", SiliconPurple },
                new object[] { "workbuddy", "WorkBuddy", "workbuddy", WorkbuddyGreen },
                new object[] { "copilot", "Copilot", "copilot", CopilotMint },
                new object[] { "openrouter", "OpenRouter", "openrouter", OpenrouterAmber },
            };
            var has = new Dictionary<string, bool>();
            has["claude"] = claude.Any(r => r.Pct != null || r.ResetAt != null);   // 数字太旧变成“—”时，圆环要留着
            has["gemini"] = gemini.Any(r => r.Pct != null || r.ResetAt != null);
            has["ag3p"] = ag3pReal.Count > 0;
            has["codex"] = codexReal.Count > 0;
            foreach (var def in extraDefs)
            {
                string eid = (string)def[0], ename = (string)def[1], eicon = (string)def[2];
                Color ecol = (Color)def[3];
                var erings = ExtraProviderRings(eid, eicon, ecol);
                map[eid] = new ProviderGroup(eid, ename, eicon, ecol, false, erings);
                has[eid] = erings.Count > 0;
            }

            // 读取 insights.json 的多账号汇总（角标 ×N + 最优号主环映射）
            var insights = Store.Load("insights.json");
            double? insUpdated = Json.Num(Json.Get(insights, "updated"));
            var insProvs = Json.Get(insights, "providers") as Dictionary<string, object>;
            if (insProvs != null)
            {
                foreach (var kv in insProvs)
                {
                    if (!map.ContainsKey(kv.Key)) continue;
                    var grp = map[kv.Key];
                    var accs = Json.Get(kv.Value, "accounts") as List<object>;
                    if (accs == null || accs.Count == 0) continue;
                    double? cnt = Json.Num(Json.Get(kv.Value, "account_count"));
                    grp.AccountCount = Math.Max(1, cnt != null ? (int)Math.Round(cnt.Value) : accs.Count);
                    var best = Json.Get(kv.Value, "best_account");
                    if (best != null)
                    {
                        has[kv.Key] = true;
                        string bid = Json.Str(Json.Get(best, "id")) ?? "";
                        if (bid != "default" || grp.Rings.Count == 0 || grp.Rings.All(r => r.Pct == null))
                        {
                            var promoted = new List<Ring>();
                            string pl = Json.Str(Json.Get(best, "primary_label")) ?? I18n.L("额度", "Quota");
                            string vt = Json.Str(Json.Get(best, "value_text"));
                            double? rst = Json.Num(Json.Get(best, "reset_at"));
                            double? pp = Json.Num(Json.Get(best, "primary_pct"));
                            // 有文字的（钱、不限、积分）照旧显示：汇总里分不出哪些会重置
                            if (string.IsNullOrEmpty(vt) && rst != null)
                                promoted.Add(LeftRing(kv.Key + "-b1", pl, grp.Icon, grp.Color, pp, rst, insUpdated));
                            else
                                promoted.Add(new Ring(kv.Key + "-b1", pl, grp.Icon, pp, grp.Color,
                                    rst != null ? Util.Countdown(rst) : (Json.Str(Json.Get(best, "label")) ?? ""), rst, string.IsNullOrEmpty(vt) ? null : vt));
                            double? sp = Json.Num(Json.Get(best, "secondary_pct"));
                            string sl = Json.Str(Json.Get(best, "secondary_label")) ?? "";
                            if (sp != null && sl.Length > 0)
                                promoted.Add(new Ring(kv.Key + "-b2", sl, grp.Icon, sp, grp.Color, Json.Str(Json.Get(best, "label")) ?? "", rst));
                            grp.Rings = promoted;
                        }
                    }
                }
            }

            var all = new[] { "claude", "gemini", "ag3p", "codex", "muse", "cursor", "windsurf", "trae", "grokbot", "kimi", "minimax", "glm", "deepseek", "siliconflow", "workbuddy", "copilot", "openrouter" };

            var want = new List<string>();
            var show = Json.Get(Store.Load("config.json"), "show") as List<object>;
            if (show != null)
            {
                foreach (object s in show)
                {
                    if (s is string)
                    {
                        string low = ((string)s).ToLowerInvariant();
                        want.Add(low == "3p" ? "ag3p" : low);
                    }
                }
            }
            var order = want.Where(k => map.ContainsKey(k)).ToList();
            bool showPc = want.Contains("pc") || want.Contains("mac") || want.Contains("device");
            if (order.Count == 0 && !showPc)
            {
                showPc = true;
                order = all.Where(k => has[k]).ToList();
                if (order.Count == 0) order = new List<string> { "claude", "gemini", "codex" };
            }

            var result = new List<ProviderGroup>();
            if (showPc)
            {
                try
                {
                    var ps = SystemInformation.PowerStatus;
                    bool noBattery = (ps.BatteryChargeStatus & BatteryChargeStatus.NoSystemBattery) != 0;
                    if (!noBattery)
                    {
                        bool onAC = ps.PowerLineStatus == PowerLineStatus.Online;
                        double? bat = ps.BatteryLifePercent <= 1 ? (double?)(ps.BatteryLifePercent * 100) : null;
                        string icon = onAC ? "bolt" : "pc";
                        var pcRing = new Ring("pc", onAC ? I18n.L("充电中", "Charging") : I18n.L("电量", "Battery"), icon, bat, Green, "", null);
                        result.Add(new ProviderGroup("pc", I18n.L("电脑", "PC"), icon, Green, true, new List<Ring> { pcRing }));
                    }
                }
                catch { }
            }
            foreach (string k in order) result.Add(map[k]);
            return result;
        }

        public static List<ProviderGroup> DemoGroups()
        {
            double now = Util.Now();
            return new List<ProviderGroup> {
                new ProviderGroup("pc", I18n.L("电脑", "PC"), "bolt", Green, true, new List<Ring> {
                    new Ring("pc", I18n.L("充电中", "Charging"), "bolt", 91, Green, "", null) }),
                new ProviderGroup("claude", "Claude", "claude", Clay, false, new List<Ring> {
                    new Ring("c-five_hour", "5h", "claude", 82, Clay, Util.Countdown(now + 17 * 60), now + 17 * 60),
                    new Ring("c-seven_day", I18n.L("7天", "7d"), "claude", 18, Clay, Util.Countdown(now + 3 * 86400 + 10 * 3600), now + 3 * 86400 + 10 * 3600) }),
                new ProviderGroup("gemini", "AG Gemini", "gemini", GeminiBlue, false, new List<Ring> {
                    new Ring("g-5h", "5h", "gemini", 100, GeminiBlue, Util.Countdown(now + 4 * 3600 + 59 * 60), now + 4 * 3600 + 59 * 60),
                    new Ring("g-week", I18n.L("周", "Week"), "gemini", 58, GeminiBlue, Util.Countdown(now + 2 * 86400 + 4 * 3600), now + 2 * 86400 + 4 * 3600) }),
                new ProviderGroup("ag3p", "AG Claude/GPT", "ag3p", Ag3pPurple, false, new List<Ring> {
                    new Ring("a3-5h", "5h", "ag3p", 12, Ag3pPurple, Util.Countdown(now + 1 * 3600 + 30 * 60), now + 1 * 3600 + 30 * 60),
                    new Ring("a3-week", I18n.L("周", "Week"), "ag3p", 50, Ag3pPurple, Util.Countdown(now + 5 * 86400 + 2 * 3600), now + 5 * 86400 + 2 * 3600) }),
                new ProviderGroup("codex", "Codex", "codex", CodexSilver, false, new List<Ring> {
                    new Ring("x-five_hour", "5h", "codex", 65, CodexSilver, Util.Countdown(now + 2 * 3600 + 9 * 60), now + 2 * 3600 + 9 * 60),
                    new Ring("x-weekly", I18n.L("周", "Week"), "codex", 12, CodexSilver, Util.Countdown(now + 2 * 86400 + 23 * 3600), now + 2 * 86400 + 23 * 3600) }),
            };
        }
    }
}
