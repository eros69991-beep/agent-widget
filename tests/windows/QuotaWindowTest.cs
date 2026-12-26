// 测 Windows 的额度窗口：过了重置时间又一直查不到，要显示“—”；还有隔一会儿同步一次更新时间，手机才知道数字旧不旧。
// 由 tests/windows/quota_window.ps1 和 windows\*.cs 一起编译运行。参数是两张情况表的路径。数据全是编的。

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;

namespace AgentWidget
{
    static class QuotaWindowTest
    {
        static readonly List<string> problems = new List<string>();
        static int checks;

        static void Check(bool ok, string what)
        {
            checks++;
            if (!ok) problems.Add(what);
        }

        static int Main(string[] args)
        {
            Console.OutputEncoding = Encoding.UTF8;
            Directory.CreateDirectory(Store.Dir);
            Table(args[0], QuotaWindow.Remaining);
            Table(args[1], QuotaWindow.Left);
            Ago();
            Rings();
            Lefts(args[1]);
            LeftTexts();
            SyncTime();
            foreach (string p in problems) Console.WriteLine("没通过：" + p);
            if (problems.Count == 0) Console.WriteLine("通过：" + checks + " 处都对");
            return problems.Count == 0 ? 0 : 1;
        }

        static double? Value(string text)
        {
            return text == "-" ? (double?)null : double.Parse(text, CultureInfo.InvariantCulture);
        }

        static void Table(string path, Func<double, double?, double?, double, double?> rule)
        {
            const double now = 1800000000;
            int rows = 0;
            foreach (string line in File.ReadAllLines(path, Encoding.UTF8))
            {
                if (line.Length == 0 || line[0] == '#') continue;
                string[] c = line.Split('\t');
                double? actual = rule(Value(c[1]).Value, now + Value(c[2]), now + Value(c[3]), now);
                Check(actual == Value(c[4]), c[0] + "，应该是 " + Value(c[4]) + "，实际是 " + actual);
                rows++;
            }
            Check(rows > 0, "情况表是空的");
        }

        static void Ago()
        {
            foreach (var kv in new Dictionary<int, string> { { 59, "59分钟前更新|59m ago" }, { 180, "3小时前更新|3h ago" }, { 47 * 60, "47小时前更新|47h ago" }, { 48 * 60, "2天前更新|2d ago" } })
                Check(kv.Value.Split('|').Contains(Util.UpdatedAgo(Util.Now() - kv.Key * 60 - 5)), kv.Key + " 分钟前，写成了 " + Util.UpdatedAgo(Util.Now() - kv.Key * 60 - 5));
            Check(Util.UpdatedAgo(null) == "", "没有更新时间，应该什么都不写");
        }

        static void Save(string name, double resetAgo, double updatedAgo, params string[] windows)
        {
            var d = new Dictionary<string, object>();
            d["updated"] = Util.Now() - updatedAgo;
            foreach (string w in windows)
                d[w] = new Dictionary<string, object> { { "used_percentage", 59.0 }, { "resets_at", Util.Now() - resetAgo } };
            Store.Save(name, d);
        }

        // 界面上三处算额度的地方都要用同一条规则
        static void Rings()
        {
            foreach (string f in new[] { "config.json", "insights.json" }) File.Delete(Path.Combine(Store.Dir, f));
            foreach (var c in new[] { new { Reset = -3600.0, Expected = (double?)41 }, new { Reset = 600.0, Expected = (double?)100 }, new { Reset = 7200.0, Expected = (double?)null } })
            {
                Save("claude.json", c.Reset, 10800, "five_hour", "seven_day");
                Save("codex.json", c.Reset, 10800, "five_hour", "weekly");
                Save("minimax.json", c.Reset, 10800, "five_hour", "weekly");
                var groups = Model.BuildGroups();
                foreach (string id in new[] { "claude", "codex", "minimax" })
                {
                    var group = groups.FirstOrDefault(g => g.Id == id);
                    Check(group != null, id + " 的圆环不见了，重置在 " + c.Reset + " 秒前");
                    if (group == null) continue;
                    foreach (var ring in group.Rings)
                    {
                        Check(ring.Pct == c.Expected, id + " 应该是 " + c.Expected + "，实际是 " + ring.Pct);
                        bool saysAgo = ring.Sub == Util.UpdatedAgo(Util.Now() - 10800);
                        Check(saysAgo == (c.Expected == null), id + " 的小字不对：" + ring.Sub);
                    }
                }
            }
            foreach (string f in new[] { "claude.json", "codex.json", "minimax.json" }) File.Delete(Path.Combine(Store.Dir, f));
        }

        static Dictionary<string, object> Total(double left, double? reset, double? updated)
        {
            var d = new Dictionary<string, object> { { "remaining_pct", left } };
            if (reset != null) d["resets_at"] = Util.Now() + reset.Value;
            if (updated != null) d["updated"] = Util.Now() + updated.Value;
            return d;
        }

        static void Clean(IEnumerable<string> names)
        {
            foreach (string f in names) File.Delete(Path.Combine(Store.Dir, f + ".json"));
        }

        // 直接给“还剩多少”的几家，界面上都要按情况表来
        static void Lefts(string path)
        {
            var totals = new[] { "cursor", "windsurf", "trae", "grokbot", "workbuddy" };
            foreach (string line in File.ReadAllLines(path, Encoding.UTF8))
            {
                if (line.Length == 0 || line[0] == '#') continue;
                string[] c = line.Split('\t');
                double? reset = Value(c[2]), updated = Value(c[3]), expected = Value(c[4]);
                // 真的时间一直在走，正好卡在边上的那几行在 Table 里测过了
                if (reset == 0 || reset == -1800 || reset == -1801 || reset == updated) continue;
                foreach (string id in totals) Store.Save(id + ".json", Total(Value(c[1]).Value, reset, updated));
                var bucket = new Dictionary<string, object> { { "remaining_fraction", Value(c[1]).Value / 100 } };
                if (reset != null) bucket["reset_epoch"] = Util.Now() + reset.Value;
                var gemini = new Dictionary<string, object> { { "quota", new Dictionary<string, object> { { "gemini-5h", bucket }, { "3p-5h", bucket } } } };
                if (updated != null) gemini["updated"] = Util.Now() + updated.Value;
                Store.Save("gemini.json", gemini);
                var groups = Model.BuildGroups();
                foreach (string id in totals.Concat(new[] { "gemini", "ag3p" }))
                {
                    var group = groups.FirstOrDefault(g => g.Id == id);
                    Check(group != null, id + " 的圆环不见了：" + c[0]);
                    if (group == null) continue;
                    double? pct = group.Rings[0].Pct;
                    Check(pct == null ? expected == null : expected != null && Math.Abs(pct.Value - expected.Value) < 0.001, id + "，" + c[0] + "，应该是 " + expected + "，实际是 " + pct);
                    if (updated != null) Check((group.Rings[0].Sub == Util.UpdatedAgo(Util.Now() + updated)) == (expected == null), id + " 的小字不对：" + c[0] + "，" + group.Rings[0].Sub);
                }
                // 多账号里剩得最多的那个
                var best = new Dictionary<string, object> { { "id", "alt" }, { "label", "Alt" }, { "primary_label", "5h" }, { "primary_pct", Value(c[1]) } };
                if (reset != null) best["reset_at"] = Util.Now() + reset.Value;
                var kimi = new Dictionary<string, object> { { "accounts", new List<object> { best } }, { "best_account", best } };
                var insights = new Dictionary<string, object> { { "providers", new Dictionary<string, object> { { "kimi", kimi } } } };
                if (updated != null) insights["updated"] = Util.Now() + updated.Value;
                Store.Save("insights.json", insights);
                Check(Model.BuildGroups().First(g => g.Id == "kimi").Rings[0].Pct == expected, "多账号，" + c[0]);
                Clean(new[] { "insights" });
            }
            Clean(totals.Concat(new[] { "gemini" }));
        }

        // 积分和次数是重置之前的就不显示，钱照旧
        static void LeftTexts()
        {
            foreach (var c in new[] { new { Updated = -9000.0, Credits = (string)null, Requests = (string)null }, new { Updated = -60.0, Credits = "123", Requests = "45" } })
            {
                var d = Total(41, -7200, c.Updated);
                d["remaining_credits"] = 123.0;
                d["remaining_requests"] = 45.0;
                d["balance"] = 12.5;
                Store.Save("workbuddy.json", d);
                Store.Save("trae.json", d);
                var groups = Model.BuildGroups();
                Check(groups.First(g => g.Id == "workbuddy").Rings[0].ValueText == c.Credits, "积分不对：" + groups.First(g => g.Id == "workbuddy").Rings[0].ValueText);
                var trae = groups.First(g => g.Id == "trae").Rings;
                Check(trae[0].ValueText == c.Requests, "次数不对：" + trae[0].ValueText);
                Check(trae[1].ValueText != null && trae[1].ValueText.StartsWith("$12.5"), "余额不对：" + trae[1].ValueText);
            }
            Clean(new[] { "workbuddy", "trae" });
        }

        static void SyncTime()
        {
            string cloud = Path.Combine(Store.Home, "iCloudDrive"), target = Path.Combine(cloud, "AgentWidget", "agent-usage.json");
            Directory.CreateDirectory(cloud);
            Func<double?> synced = () => Json.Num(Json.Get(Json.Get(Json.Parse(File.ReadAllText(target)), "claude"), "updated"));
            var d = new Dictionary<string, object> { { "updated", 1000.0 }, { "used", 10.0 } };
            Store.Save("claude.json", d);
            Store.SyncICloud();
            Check(synced() == 1000, "第一次没有同步");
            d["updated"] = 1899.0;
            Store.Save("claude.json", d);
            Store.SyncICloud();
            Check(synced() == 1000, "数字没变，不到 15 分钟不该写");
            d["updated"] = 1900.0;
            Store.Save("claude.json", d);
            Store.SyncICloud();
            Check(synced() == 1900, "数字没变，满 15 分钟要同步时间");
            d["updated"] = 1901.0;
            d["used"] = 11.0;
            Store.Save("claude.json", d);
            Store.SyncICloud();
            Check(synced() == 1901, "数字变了要马上同步");
            Directory.Delete(cloud, true);
            File.Delete(Path.Combine(Store.Dir, "claude.json"));
        }
    }
}
