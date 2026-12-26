// 测 Windows 的 Claude 额度：什么时候该查（ClaudeSchedule），查完记了什么（Fetcher），怎么存（ClaudeQuota）。
// 由 tests/windows/claude.ps1 和 windows\*.cs 一起编译运行。数据全是编的，接口用本机的替身。

using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Text;
using System.Threading;

namespace AgentWidget
{
    static class ClaudeTest
    {
        const double Now = 1800000000, Minute = 60;
        const string Usage = "{\"five_hour\":{\"utilization\":40,\"resets_at\":\"2027-01-15T10:00:00Z\"},\"seven_day\":{\"utilization\":10,\"resets_at\":null}}";
        static readonly string Credentials = Path.Combine(Store.Home, ".claude", ".credentials.json");
        static readonly List<string> problems = new List<string>();
        static int checks;

        static void Check(bool ok, string what)
        {
            checks++;
            if (!ok) problems.Add(what);
        }

        static int Main()
        {
            Console.OutputEncoding = Encoding.UTF8;
            Schedule();
            DayOfRandomClicks();
            Fetching();
            FromMod();
            foreach (string p in problems) Console.WriteLine("没通过：" + p);
            Console.WriteLine(problems.Count == 0 ? "通过：" + checks + " 处都对" : "");
            return problems.Count == 0 ? 0 : 1;
        }

        // ---------------- 规则 ----------------

        // askedAgo、updatedAgo 是多少秒以前；null 表示从来没有
        static bool Ask(double? askedAgo, double? updatedAgo, bool opened)
        {
            var s = new ClaudeSchedule();
            if (askedAgo != null) s.RecordAsk(Now - askedAgo.Value);
            return s.ShouldAsk(updatedAgo == null ? (double?)null : Now - updatedAgo.Value, Now, opened);
        }

        static void Schedule()
        {
            Check(Ask(null, null, false) && Ask(null, null, true), "第一次要查");
            Check(!Ask(5 * Minute, 59, true), "数字不到 1 分钟，点开不查");
            Check(Ask(5 * Minute, 60, true), "数字满 1 分钟，点开要查");
            Check(Ask(5 * Minute, null, true), "从来没有过数字，点开要查");
            Check(!Ask(59, 5 * Minute, true) && Ask(60, 5 * Minute, true), "两次至少隔 1 分钟");
            Check(!Ask(15 * Minute - 1, 15 * Minute - 1, false), "没人点开，不到 15 分钟不查");
            Check(Ask(15 * Minute, 1, false), "满 15 分钟就查，就算插件一直在送新数字");
            Check(Ask(5 * Minute, -99999, true) && Ask(-99999, -99999, true), "电脑时间往回调过，不能一直不查");

            var twice = new ClaudeSchedule();
            twice.RecordAsk(Now - 16 * Minute);
            twice.RecordAsk(Now - 30);
            Check(!twice.ShouldAsk(null, Now, true), "要从最近那次算起，不是最早那次");

            var full = new ClaudeSchedule();
            for (int i = 0; i < 20; i++) full.RecordAsk(Now - 3599 + i * 150);
            Check(!full.ShouldAsk(null, Now, true), "一小时查满 20 次就不查");
            Check(full.ShouldAsk(null, Now + 1, true), "最早那次满一小时后，又能查了");

            var s = new ClaudeSchedule();
            foreach (int minutes in new[] { 10, 20, 40, 60, 60 })
            {
                s.RecordLimited(Now);
                Check(s.IsLimited(Now + minutes * Minute - 1) && !s.IsLimited(Now + minutes * Minute), "429 应该等 " + minutes + " 分钟");
                Check(!s.ShouldAsk(null, Now + 1, true), "429 等待时，点开也不查");
            }
            Check(!s.IsLimited(Now - 99999), "电脑时间往回调过，429 不能一直等");
            s.RecordAnswered();
            Check(!s.IsLimited(Now + 1), "查到了就不用再等");
            s.RecordLimited(Now);
            Check(!s.IsLimited(Now + 10 * Minute), "查到过以后，429 重新从 10 分钟算起");

            var f = new ClaudeSchedule();
            f.ForgetAsk();   // 什么都没记过，也不能出错
            f.RecordAsk(Now - 16 * Minute);
            f.RecordAsk(Now - 1);
            f.ForgetAsk();
            Check(f.ShouldAsk(null, Now, false), "没连上的那次不算，马上能再试");
            var g = new ClaudeSchedule();
            g.RecordAsk(Now - 5 * Minute);
            g.RecordAsk(Now - 1);
            g.ForgetAsk();
            Check(!g.ShouldAsk(null, Now, false), "只忘掉最后一次，之前的还算");
        }

        static void DayOfRandomClicks()
        {
            for (int seed = 0; seed < 20; seed++)
            {
                var random = new Random(seed);
                var s = new ClaudeSchedule();
                var asked = new List<double>();
                double? updated = null;
                for (double now = Now; now < Now + 24 * 3600; now += new[] { 1, 5, 20, 60, 300 }[random.Next(5)])
                {
                    if (!s.ShouldAsk(updated, now, random.NextDouble() < 0.8)) continue;
                    s.RecordAsk(now);
                    asked.Add(now);
                    if (random.NextDouble() < 0.7) updated = now;
                }
                int most = 0;
                foreach (double t in asked) most = Math.Max(most, asked.FindAll(a => a >= t && a < t + 3600).Count);
                Check(most <= 20, "乱点一整天，有一小时查了 " + most + " 次");
                Check(asked.Count >= 24 * 4, "乱点一整天，只查了 " + asked.Count + " 次，太少");
            }
        }

        // ---------------- 查询流程 ----------------

        // 装成 Claude 的接口：每来一个请求就按 Status 回一次
        class FakeClaude : IDisposable
        {
            public int Status = 200, DelayMs;
            public volatile int Requests;
            public string Body = Usage;
            volatile bool stopped;
            readonly TcpListener listener = new TcpListener(IPAddress.Loopback, 0);

            public FakeClaude()
            {
                listener.Start();
                Fetcher.ClaudeUrl = "http://127.0.0.1:" + ((IPEndPoint)listener.LocalEndpoint).Port + "/";
                new Thread(Serve) { IsBackground = true }.Start();
            }

            void Serve()
            {
                try
                {
                    while (true)
                        using (var client = listener.AcceptTcpClient())
                        {
                            var reader = new StreamReader(client.GetStream(), Encoding.ASCII);
                            string line;
                            while (!string.IsNullOrEmpty(line = reader.ReadLine())) { }
                            Requests++;
                            Thread.Sleep(DelayMs);
                            byte[] reply = Encoding.ASCII.GetBytes("HTTP/1.1 " + Status + " x\r\nContent-Length: " + Body.Length + "\r\nConnection: close\r\n\r\n" + Body);
                            client.GetStream().Write(reply, 0, reply.Length);
                        }
                }
                catch (Exception)
                {
                    if (!stopped) throw;   // 关掉以后，等在 Accept 上的会报错，这是正常的
                }
            }

            public void Dispose()
            {
                stopped = true;
                listener.Stop();
            }
        }

        static void Age(double seconds)
        {
            var d = Store.Load("claude.json");
            d["updated"] = Util.Now() - seconds;
            Store.Save("claude.json", d);
        }

        static void Fetching()
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Credentials));
            File.WriteAllText(Credentials, "{\"claudeAiOauth\":{\"accessToken\":\"fake-token\"}}");
            File.Delete(Path.Combine(Store.Dir, "claude.json"));

            using (var claude = new FakeClaude())
            {
                var fetcher = new Fetcher();
                fetcher.Run(false, false);
                fetcher.Run(false, false);
                Check(claude.Requests == 1, "定时查两次，只该问一次，问了 " + claude.Requests);
                var saved = Store.Load("claude.json");
                Check(Json.Str(Json.Get(saved, "source")) == "api" && Json.Num(Json.Get(Json.Get(saved, "five_hour"), "used_percentage")) == 40, "接口的额度没存对");
                Age(5 * Minute);
                fetcher.Run(false, true);
                Check(claude.Requests == 1, "刚问过不到 1 分钟，点开也不问");
            }
            using (var claude = new FakeClaude())
            {
                claude.Status = 429;
                var fetcher = new Fetcher();
                fetcher.Run(true, true);
                fetcher.Run(true, true);
                Check(claude.Requests == 1, "429 之后点刷新，不该再问，问了 " + claude.Requests);
            }
            using (var claude = new FakeClaude())
            {
                var fetcher = new Fetcher();
                ScheduleOf(fetcher).RecordAsk(Util.Now() - 5 * Minute);
                Age(10);
                fetcher.Run(false, true);
                Check(claude.Requests == 0, "插件刚送来新数字，点开也不用问");
                Age(5 * Minute);
                fetcher.Run(false, false);
                Check(claude.Requests == 0, "没人点开，不到 15 分钟不该问");
                fetcher.Run(false, true);
                Check(claude.Requests == 1, "数字旧了，点开应该马上问");
            }
            WaitRules();
            Queue();
            NoNetwork();
            File.Delete(Credentials);   // 不删的话，后面别的测试会拿假令牌去问真的 Claude
        }

        // 直接改小组件自己的记账，就不用真的等 1 分钟、10 分钟
        static ClaudeSchedule ScheduleOf(Fetcher fetcher)
        {
            return (ClaudeSchedule)typeof(Fetcher).GetField("claude", BindingFlags.NonPublic | BindingFlags.Instance).GetValue(fetcher);
        }

        static void WaitRules()
        {
            foreach (int status in new[] { 401, 429 })
                using (var claude = new FakeClaude())
                {
                    claude.Status = status;
                    Age(5 * Minute);
                    var fetcher = new Fetcher();
                    fetcher.Run(false, true);
                    ScheduleOf(fetcher).ForgetAsk();
                    fetcher.Run(false, true);
                    Check(claude.Requests == 1, status + " 之后点开，应该等，问了 " + claude.Requests);
                    fetcher.Run(true, true);
                    int expected = status == 401 ? 2 : 1;   // 重新登录后点刷新要马上能用；429 不能跳过
                    Check(claude.Requests == expected, status + " 之后点刷新，应该共问 " + expected + " 次，问了 " + claude.Requests);
                }
            using (var claude = new FakeClaude())
            {
                Age(5 * Minute);
                var fetcher = new Fetcher();
                var schedule = ScheduleOf(fetcher);
                schedule.RecordLimited(Util.Now() - 601);   // 被拒过一次，刚等完
                fetcher.Run(false, true);
                schedule.RecordLimited(Util.Now());
                Check(claude.Requests == 1 && !schedule.IsLimited(Util.Now() + 601), "查到以后，429 应该重新从 10 分钟算起");
            }
        }

        static void Queue()
        {
            using (var claude = new FakeClaude())
            {
                claude.Body = "{}";   // 没有额度，这样查完数字还是旧的，排队的那次才需要再查
                claude.DelayMs = 1000;
                Age(5 * Minute);
                var fetcher = new Fetcher();
                var first = new Thread(() => fetcher.Run(false, false));
                first.Start();
                while (claude.Requests == 0) Thread.Sleep(10);
                ScheduleOf(fetcher).ForgetAsk();
                fetcher.Run(false, true);    // 正在查，排队
                Check(claude.Requests == 1, "正在查的时候点开，不该同时查两份");
                first.Join();
                Check(claude.Requests == 2, "正在查的时候点开，查完应该再查一次，共问了 " + claude.Requests);
            }
        }

        static void NoNetwork()
        {
            var listener = new TcpListener(IPAddress.Loopback, 0);
            listener.Start();
            int port = ((IPEndPoint)listener.LocalEndpoint).Port;
            listener.Stop();
            Fetcher.ClaudeUrl = "http://127.0.0.1:" + port + "/";   // 没有程序在听
            var fetcher = new Fetcher();
            fetcher.Run(false, false);
            using (var claude = new FakeClaude())
            {
                fetcher.Run(false, false);
                Check(claude.Requests == 1, "没连上的那次不算，下一分钟应该再试");
            }
        }

        // ---------------- 插件送来的额度 ----------------

        static void FromMod()
        {
            string path = Path.Combine(Store.Dir, "claude.json");
            File.WriteAllText(path, "{\"model\":\"Opus\",\"seven_day\":{\"used_percentage\":7,\"resets_at\":1}}");
            Check(ClaudeQuota.Receive(new StringReader("{\"rate_limits\":{\"five_hour\":{\"used_percentage\":61,\"resets_at\":1800007200}}}")), "有额度应该返回 true");
            var d = Store.Load("claude.json");
            Check(Json.Num(Json.Get(Json.Get(d, "five_hour"), "used_percentage")) == 61 && Json.Num(Json.Get(Json.Get(d, "five_hour"), "resets_at")) == 1800007200, "插件的额度没存对");
            Check(Json.Num(Json.Get(Json.Get(d, "seven_day"), "used_percentage")) == 7 && Json.Str(Json.Get(d, "model")) == "Opus", "这次没给的要留着上一次的");
            Check(Json.Str(Json.Get(d, "source")) == "mod" && Math.Abs(Util.Now() - (ClaudeQuota.Updated() ?? 0)) < 60, "来源或时间没记对");

            string before = File.ReadAllText(path);
            foreach (string bad in new[] { "{}", "[]", "null", "{\"rate_limits\":null}", "{\"rate_limits\":{\"five_hour\":null}}", "{\"rate_limits\":{\"five_hour\":{\"used_percentage\":null}}}" })
                Check(!ClaudeQuota.Receive(new StringReader(bad)) && File.ReadAllText(path) == before, "没有额度就不该动文件：" + bad);
            Check(Directory.GetFiles(Store.Dir, "*.tmp").Length == 0, "留下了临时文件");
        }
    }
}
