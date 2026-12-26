// 测 Windows 的 errors.log：没查到额度、没同步到手机、没存下设置时要留一行，正常时什么都不记，也不能带令牌和网址。
// 由 tests/windows/error_log.ps1 和 windows\*.cs 一起编译运行。数据全是编的，接口用本机的替身。

using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace AgentWidget
{
    static class ErrorLogTest
    {
        const string Secret = "fake-token-000";
        const string ClaudeUsage = "{\"five_hour\":{\"utilization\":40,\"resets_at\":null},\"seven_day\":null}";
        const string CodexUsage = "{\"rate_limit\":{\"primary_window\":{\"used_percent\":5,\"limit_window_seconds\":18000}}}";
        static readonly string LogPath = Path.Combine(Store.Dir, "errors.log");
        static readonly string ClaudeLogin = Path.Combine(Store.Home, ".claude", ".credentials.json");
        static readonly string CodexLogin = Path.Combine(Store.Home, ".codex", "auth.json");
        static readonly string Hubs = Path.Combine(Store.Home, ".gemini", "antigravity", "daemon");
        static readonly string ICloud = Path.Combine(Store.Home, "iCloudDrive");
        // mono 往同名文件夹上写会写到里面去，不报错，这几处只能在 Windows 上测
        static readonly bool Windows = Environment.OSVersion.Platform == PlatformID.Win32NT;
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
            Lines();
            if (Windows) CannotWrite();
            Fetching();
            Antigravity();
            BrokenFile();
            CloudSync();
            if (Windows)
            {
                CannotSave();
                Settings();
            }
            else Console.WriteLine("没测：写不进去、保存位置和排版，只能在 Windows 上测");
            Check(Directory.GetFiles(Store.Dir, "*.tmp").Length == 0, "留下了临时文件");
            foreach (string p in problems) Console.WriteLine("没通过：" + p);
            Console.WriteLine(problems.Count == 0 ? "通过：" + checks + " 处都对" : "");
            return problems.Count == 0 ? 0 : 1;
        }

        // 日志里除了时间以外的内容，一行一个
        static List<string> Logged()
        {
            var res = new List<string>();
            if (!File.Exists(LogPath)) return res;
            string text = File.ReadAllText(LogPath, Encoding.UTF8);
            Check(!text.Contains(Secret) && !text.Contains("://") && !text.Contains(Store.Home), "日志里有令牌、网址或文件夹：" + text);
            Check(text.EndsWith("\n") && !text.Contains("\r"), "每行后面只能有一个换行，和 Mac 一样");
            foreach (string line in text.TrimEnd('\n').Split('\n'))
            {
                Check(Regex.IsMatch(line, @"^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d \S"), "格式不对：" + line);
                res.Add(line.Substring(20));
            }
            return res;
        }

        static void Expect(string what, params string[] expected)
        {
            string got = string.Join(" | ", Logged().ToArray()), want = string.Join(" | ", expected);
            Check(got == want, what + "：应该是 [" + want + "]，实际 [" + got + "]");
            File.Delete(LogPath);
        }

        // ---------------- 写日志 ----------------

        static void Lines()
        {
            File.Delete(LogPath);
            ErrorLog.Problem("a", "1");
            ErrorLog.Problem("b", "1");
            ErrorLog.Problem("a", "1");
            Expect("同一个问题只留一行，挪到最后", "b 1", "a 1");

            File.WriteAllText(LogPath, "2020-01-01 00:00:00 a 1\n短\n2020-01-01 00:00:00 b 1\n");
            ErrorLog.Problem("a", "1");
            string[] lines = File.ReadAllLines(LogPath);
            Check(lines.Length == 3 && lines[0] == "短" && lines[1] == "2020-01-01 00:00:00 b 1", "别的行要原样留着");
            Check(lines[2].StartsWith(DateTime.Now.Year + "-"), "时间要换成最近一次");
            File.Delete(LogPath);

            for (int i = 0; i < 205; i++) ErrorLog.Problem("x", "p" + i);
            var kept = Logged();
            Check(kept.Count == 200 && kept[0] == "x p5" && kept[199] == "x p204", "最多 200 行，丢最旧的");
            File.Delete(LogPath);

            ErrorLog.Error("x", new IOException(Secret + " https://example.com"));
            Expect("只记类型", "x IOException");
        }

        static void CannotWrite()
        {
            Directory.CreateDirectory(LogPath);
            try { ErrorLog.Problem("x", "1"); Check(true, ""); }
            catch (Exception e) { Check(false, "日志写不了时报错了：" + e.GetType().Name); }
            Directory.Delete(LogPath);
        }

        // ---------------- 查额度 ----------------

        // 装成接口：每来一个请求就回一次
        class FakeServer : IDisposable
        {
            public readonly string Url;
            readonly TcpListener listener = new TcpListener(IPAddress.Loopback, 0);
            volatile bool stopped;

            public FakeServer(int status, string body)
            {
                listener.Start();
                Url = "http://127.0.0.1:" + ((IPEndPoint)listener.LocalEndpoint).Port + "/";
                new Thread(delegate () { Serve(status, body); }) { IsBackground = true }.Start();
            }

            void Serve(int status, string body)
            {
                try
                {
                    while (true)
                        using (var client = listener.AcceptTcpClient())
                        {
                            var reader = new StreamReader(client.GetStream(), Encoding.ASCII);
                            while (!string.IsNullOrEmpty(reader.ReadLine())) { }
                            byte[] reply = Encoding.ASCII.GetBytes("HTTP/1.1 " + status + " x\r\nContent-Length: " + body.Length + "\r\nConnection: close\r\n\r\n" + body);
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

        // 不走 Run：它还会去找真的 Antigravity
        static void Fetch(string name)
        {
            var safe = typeof(Fetcher).GetMethod("Safe", BindingFlags.NonPublic | BindingFlags.Static);
            var fetch = typeof(Fetcher).GetMethod("Fetch" + name, BindingFlags.NonPublic | BindingFlags.Instance);
            safe.Invoke(null, new object[] { name.ToLowerInvariant(), Delegate.CreateDelegate(typeof(Action), new Fetcher(), fetch) });
        }

        static void Ask(string name, int status, string body, params string[] expected)
        {
            using (var server = new FakeServer(status, body))
            {
                Fetcher.ClaudeUrl = Fetcher.CodexUrl = server.Url;
                Fetch(name);
                Fetch(name);
                Expect(name + " " + status + " " + body, expected);
            }
        }

        static void Fetching()
        {
            Directory.CreateDirectory(Path.GetDirectoryName(ClaudeLogin));   // 文件夹不存在的话，Delete 会报错
            Directory.CreateDirectory(Path.GetDirectoryName(CodexLogin));
            File.Delete(ClaudeLogin);
            File.Delete(CodexLogin);
            Fetch("Claude");
            Fetch("Codex");
            Expect("没登录不算出错");

            File.WriteAllText(ClaudeLogin, "{\"claudeAiOauth\":{\"accessToken\":\"" + Secret + "\"}}");
            File.WriteAllText(CodexLogin, "{\"tokens\":{\"access_token\":\"" + Secret + "\"}}");
            Ask("Claude", 200, ClaudeUsage);
            Ask("Codex", 200, CodexUsage);
            foreach (string name in new[] { "Claude", "Codex" })
            {
                string who = name.ToLowerInvariant();
                Ask(name, 401, "{}", who + " http 401");
                Ask(name, 500, Secret, who + " http 500");
                Ask(name, 200, "{}", who + " unreadable reply");
                Ask(name, 200, "<html>" + Secret, who + " unreadable reply");
                Fetcher.ClaudeUrl = Fetcher.CodexUrl = "http://127.0.0.1:1/" + Secret;
                Fetch(name);
                Expect(name + " 连不上", who + " ConnectFailure");
            }
            File.Delete(ClaudeLogin);   // 不删的话，后面别的测试会拿假令牌去问真的接口
            File.Delete(CodexLogin);
        }

        static void Antigravity()
        {
            Directory.CreateDirectory(Hubs);
            foreach (string old in Directory.GetFiles(Hubs)) File.Delete(old);   // debug_log.ps1 会留下一个假的
            // 自动检查的机器上没有 Antigravity。mono 查不了进程，会多记一行，不算
            Predicate<string> notWindows = line => line == "gemini processes NotImplementedException";
            Fetch("Gemini");
            var got = Logged();
            got.RemoveAll(notWindows);
            Check(got.Count == 0, "没开 Antigravity 不算出错，实际 [" + string.Join(" | ", got.ToArray()) + "]");
            File.Delete(LogPath);

            string hub = Path.Combine(Hubs, "hub_50997.json");   // 没有程序在听这个端口
            File.WriteAllText(hub, "{\"pid\":" + System.Diagnostics.Process.GetCurrentProcess().Id + ",\"csrfToken\":\"" + Secret + "\"}");
            Fetch("Gemini");
            got = Logged();
            got.RemoveAll(notWindows);
            Check(got.Count == 1 && got[0] == "gemini Antigravity is open but its quota could not be read", "开着却读不到要记，实际 [" + string.Join(" | ", got.ToArray()) + "]");
            File.Delete(hub);
            File.Delete(LogPath);
        }

        // ---------------- 文件 ----------------

        static void BrokenFile()
        {
            string file = Path.Combine(Store.Dir, "kimi.json");
            File.Delete(file);
            Store.Load("kimi.json");
            Expect("没有这个文件是正常的");
            File.WriteAllText(file, "{\"half\": ");
            Check(Store.Load("kimi.json").Count == 0, "坏文件当成空的");
            Expect("文件坏了要记", "kimi.json unreadable file");
            File.Delete(file);
        }

        static void CloudSync()
        {
            Store.SyncICloud();
            Expect("没有 iCloud 云盘是正常的");
            string dir = Path.Combine(ICloud, "AgentWidget"), target = Path.Combine(dir, "agent-usage.json");
            Directory.CreateDirectory(ICloud);
            Store.SyncICloud();
            Check(File.Exists(target), "要同步一份");
            Expect("第一次同步，之前没有旧文件是正常的");

            Directory.Delete(dir, true);
            File.WriteAllText(dir, "");
            Store.SyncICloud();
            var got = Logged();
            Check(got.Count == 1 && Regex.IsMatch(got[0], "^icloud \\w+Exception$"), "建不了文件夹要记，实际 [" + string.Join(" | ", got.ToArray()) + "]");
            File.Delete(LogPath);
            Directory.Delete(ICloud, true);
        }

        static void CannotSave()
        {
            string dir = Path.Combine(ICloud, "AgentWidget"), target = Path.Combine(dir, "agent-usage.json");
            Directory.CreateDirectory(target);
            Store.SyncICloud();
            Expect("写不进 iCloud 要记", "icloud UnauthorizedAccessException");
            Check(Directory.GetFiles(dir).Length == 0, "iCloud 里留下了临时文件");
            Directory.Delete(ICloud, true);

            string file = Path.Combine(Store.Dir, "claude.json");
            File.Delete(file);
            Directory.CreateDirectory(file);
            Action save = delegate { ClaudeQuota.Save("api", null, null); };
            typeof(Fetcher).GetMethod("Safe", BindingFlags.NonPublic | BindingFlags.Static).Invoke(null, new object[] { "claude", save });
            Directory.Delete(file);
            Expect("额度存不下来要记", "claude UnauthorizedAccessException");
        }

        static void Settings()
        {
            var flags = BindingFlags.NonPublic | BindingFlags.Instance | BindingFlags.Static;
            foreach (string field in new[] { "posFile", "layoutFile" })
            {
                using (var form = new WidgetForm())
                {
                    string file = (string)typeof(WidgetForm).GetField(field, flags).GetValue(form);
                    string who = field == "posFile" ? "save position" : "save layout";
                    Action save = delegate
                    {
                        if (field == "posFile") typeof(WidgetForm).GetMethod("SavePosition", flags).Invoke(form, null);
                        else typeof(WidgetForm).GetMethod("SetCompact", flags).Invoke(form, new object[] { true });
                    };
                    File.Delete(file);
                    save();
                    Check(File.Exists(file), who + " 要存下来");
                    Expect(who + " 正常时不记");
                    File.Delete(file);
                    Directory.CreateDirectory(file);
                    save();
                    Directory.Delete(file);
                    Expect(who + " 存不下来要记", who + " UnauthorizedAccessException");
                }
            }
        }
    }
}
