// 查各家额度，存进数据文件夹。

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Management;
using System.Net;
using System.Net.Security;
using System.Text;
using System.Text.RegularExpressions;

namespace AgentWidget
{
    // ===================== 查询额度 =====================
    class Fetcher
    {
        const double GeminiInterval = 60;    // 本地服务每分钟最多查一次
        const double CodexInterval = 120;    // ChatGPT 接口每 2 分钟最多查一次
        const double Backoff = 600;          // 出错（如 429 / 401）后等 10 分钟再试

        const int NoConnection = -1;         // HttpGet 的 code：根本没连上，对方一定没收到

        public static bool Debug;
        public static string ClaudeUrl = "https://api.anthropic.com/api/oauth/usage";   // 测试会换成本机的替身
        public static string CodexUrl = "https://chatgpt.com/backend-api/wham/usage";
        public static readonly string LogPath = Path.Combine(Store.Dir, "debug.log");

        readonly Dictionary<string, double> last = new Dictionary<string, double>();
        readonly Dictionary<string, double> next = new Dictionary<string, double>();
        readonly ClaudeSchedule claude = new ClaudeSchedule();
        readonly object gate = new object();
        bool running;
        bool openedWhileRunning;
        LocalConn agConn;

        static Fetcher()
        {
            // .NET Framework 默认可能不开 TLS 1.2
            ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072;
            // 本地 Antigravity 服务用的是自签名证书：只对 127.0.0.1 放行，其他地址照常校验
            ServicePointManager.ServerCertificateValidationCallback = delegate (object sender, System.Security.Cryptography.X509Certificates.X509Certificate cert, System.Security.Cryptography.X509Certificates.X509Chain chain, SslPolicyErrors errors)
            {
                if (errors == SslPolicyErrors.None) return true;
                var req = sender as HttpWebRequest;
                return req != null && req.RequestUri.Host == "127.0.0.1";
            };
        }

        public static void Log(string s)
        {
            if (!Debug) return;
            try
            {
                Directory.CreateDirectory(Store.Dir);
                File.AppendAllText(LogPath, DateTime.Now.ToString("HH:mm:ss") + "  " + s + Environment.NewLine, new UTF8Encoding(false));
            }
            catch { }
        }

        // force：点了“立即刷新”，各家都查。opened：用户正在看（点开详情或点了刷新），只影响 Claude，其他家照旧按时间查
        public void Run(bool force, bool opened)
        {
            lock (gate)
            {
                if (running)
                {
                    if (opened) openedWhileRunning = true;   // 正在查就排队，不然这次点开等于没查
                    return;
                }
                running = true;
            }
            RunOnce(force, opened);
            bool again;
            lock (gate) { again = openedWhileRunning; openedWhileRunning = false; }
            if (again) Run(false, true);
        }

        void RunOnce(bool force, bool opened)
        {
            try
            {
                if (force) { last.Clear(); next.Clear(); }
                if (ClaudeDue(opened)) Safe("claude", FetchClaude);
                if (Due("gemini", GeminiInterval)) Safe("gemini", FetchGemini);
                if (Due("codex", CodexInterval)) Safe("codex", FetchCodex);
                Store.SyncICloud();
            }
            finally
            {
                lock (gate) running = false;
            }
        }

        bool ClaudeDue(bool opened)
        {
            double now = Util.Now(), n;
            next.TryGetValue("claude", out n);   // 只管 401 这类错误的等待，“立即刷新”可以跳过；429 的等待在 ClaudeSchedule 里，不能跳过
            if (now < n || !claude.ShouldAsk(ClaudeQuota.Updated(), now, opened)) return false;
            claude.RecordAsk(now);
            return true;
        }

        bool Due(string key, double interval)
        {
            double now = Util.Now(), n, l;
            next.TryGetValue(key, out n);
            last.TryGetValue(key, out l);
            if (now >= n && now - l >= interval)
            {
                last[key] = now;
                return true;
            }
            return false;
        }

        static void Safe(string name, Action a)
        {
            try { a(); }
            catch (FormatException e)   // 返回的不是 JSON
            {
                Log(name + ": " + e.GetType().Name + " " + e.Message);
                ErrorLog.Problem(name, ErrorLog.Unreadable);
            }
            catch (Exception e)
            {
                Log(name + ": " + e.GetType().Name + " " + e.Message);
                ErrorLog.Error(name, e);
            }
        }

        // 没查到就返回 null，problem 是原因，写进 errors.log 用
        static string HttpGet(string url, Dictionary<string, string> headers, out int code, out string problem)
        {
            code = 0;
            problem = null;
            var req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = "GET";
            req.Timeout = 10000;
            req.ReadWriteTimeout = 10000;
            req.AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate;
            foreach (var kv in headers)
            {
                if (kv.Key == "User-Agent") req.UserAgent = kv.Value;
                else if (kv.Key == "Accept") req.Accept = kv.Value;
                else req.Headers[kv.Key] = kv.Value;
            }
            try
            {
                using (var resp = (HttpWebResponse)req.GetResponse())
                using (var sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
                {
                    code = (int)resp.StatusCode;
                    return sr.ReadToEnd();
                }
            }
            catch (WebException e)
            {
                var r = e.Response as HttpWebResponse;
                if (r != null)
                {
                    code = (int)r.StatusCode;
                    problem = "http " + code;
                    r.Close();
                }
                else
                {
                    problem = e.Status.ToString();
                    Log("  " + e.Status + " " + e.Message);
                    if (e.Status == WebExceptionStatus.NameResolutionFailure || e.Status == WebExceptionStatus.ProxyNameResolutionFailure
                        || e.Status == WebExceptionStatus.ConnectFailure) code = NoConnection;
                }
                return null;
            }
        }

        // ---------------- Claude ----------------
        static string ClaudeToken()
        {
            string dir = Environment.GetEnvironmentVariable("CLAUDE_CONFIG_DIR");
            if (string.IsNullOrEmpty(dir)) dir = Path.Combine(Store.Home, ".claude");
            try
            {
                var o = Json.Parse(File.ReadAllText(Path.Combine(dir, ".credentials.json"), Encoding.UTF8));
                return Json.Str(Json.Get(Json.Get(o, "claudeAiOauth"), "accessToken"));
            }
            catch
            {
                return null;
            }
        }

        static object ClaudeWindow(object w)
        {
            var used = Json.Num(Json.Get(w, "utilization"));
            if (used == null) return null;
            var d = new Dictionary<string, object>();
            d["used_percentage"] = used.Value;
            d["resets_at"] = Util.IsoToEpoch(Json.Str(Json.Get(w, "resets_at")));
            return d;
        }

        void FetchClaude()
        {
            string token = ClaudeToken();
            if (token == null) { Log(I18n.L("claude: 没有找到登录令牌（.claude\\.credentials.json）", "claude: no sign-in token found (.claude\\.credentials.json)")); return; }
            var h = new Dictionary<string, string>();
            h["Authorization"] = "Bearer " + token;
            h["anthropic-beta"] = "oauth-2025-04-20";
            h["User-Agent"] = "agent-widget";
            int code;
            string problem, body = HttpGet(ClaudeUrl, h, out code, out problem);
            if (body == null)
            {
                ErrorLog.Problem("claude", problem);
                Log("claude: http " + code + (code == 401 ? I18n.L("（令牌过期：打开一次 Claude Code 就会续上）", " (token expired: open Claude Code once to renew it)") : ""));
                if (code == NoConnection) claude.ForgetAsk();
                else if (code == 429) claude.RecordLimited(Util.Now());
                else if (code > 0) next["claude"] = Util.Now() + Backoff;
                return;
            }
            claude.RecordAnswered();
            var data = Json.Parse(body);
            object five = ClaudeWindow(Json.Get(data, "five_hour"));
            object seven = ClaudeWindow(Json.Get(data, "seven_day"));
            if (five == null && seven == null)
            {
                Log(I18n.L("claude: 返回里没有额度数据", "claude: no quota data in the response"));
                ErrorLog.Problem("claude", ErrorLog.Unreadable);
                return;
            }
            ClaudeQuota.Save("api", five, seven);
            Log("claude: ok");
        }

        // ---------------- Codex（ChatGPT） ----------------
        static string[] CodexFromBlob(object d)
        {
            var t = Json.Get(d, "tokens");
            string tok = Json.Str(Json.Get(t, "access_token")) ?? Json.Str(Json.Get(t, "accessToken"));
            if (tok == null) return null;
            return new string[] { tok, Json.Str(Json.Get(t, "account_id")) ?? Json.Str(Json.Get(t, "accountId")) };
        }

        static string[] CodexAuth()
        {
            string home = Environment.GetEnvironmentVariable("CODEX_HOME");
            if (string.IsNullOrEmpty(home)) home = Path.Combine(Store.Home, ".codex");
            try
            {
                var r = CodexFromBlob(Json.Parse(File.ReadAllText(Path.Combine(home, "auth.json"), Encoding.UTF8)));
                if (r != null) return r;
            }
            catch { }
            try
            {
                foreach (string blob in CredStore.Find("*Codex Auth*"))
                {
                    try
                    {
                        var r = CodexFromBlob(Json.Parse(blob));
                        if (r != null) return r;
                    }
                    catch { }
                }
            }
            catch { }
            return null;
        }

        void FetchCodex()
        {
            var auth = CodexAuth();
            if (auth == null) { Log(I18n.L("codex: 没有登录 Codex", "codex: not signed in to Codex")); return; }
            var h = new Dictionary<string, string>();
            h["Authorization"] = "Bearer " + auth[0];
            h["User-Agent"] = "codex-cli";
            h["Accept"] = "application/json";
            if (auth[1] != null) h["ChatGPT-Account-Id"] = auth[1];
            int code;
            string problem, body = HttpGet(CodexUrl, h, out code, out problem);
            if (body == null)
            {
                ErrorLog.Problem("codex", problem);
                Log("codex: http " + code + (code == 401 ? I18n.L("（令牌过期：打开一次 Codex 就会续上）", " (token expired: open Codex once to renew it)") : ""));
                if (code > 0) next["codex"] = Util.Now() + Backoff;
                return;
            }
            var data = Json.Parse(body);
            if (Debug) Store.Save("codex_last_payload.json", data);
            var rl = Json.Get(data, "rate_limit");
            var o = new Dictionary<string, object>();
            o["updated"] = Util.Now();
            o["source"] = "api";
            o["plan"] = Json.Get(data, "plan_type");
            int found = 0;
            // 按窗口长度归类：一天以内算“5 小时”，更长的算“每周”。免费账号可能只有其中一个窗口
            foreach (string key in new string[] { "primary_window", "secondary_window" })
            {
                var w = Json.Get(rl, key);
                var used = Json.Num(Json.Get(w, "used_percent"));
                if (used == null) continue;
                double secs = Json.Num(Json.Get(w, "limit_window_seconds")) ?? 0;
                double? reset = Json.Num(Json.Get(w, "reset_at"));
                if (reset == null)
                {
                    var after = Json.Num(Json.Get(w, "reset_after_seconds"));
                    if (after != null) reset = Util.Now() + after.Value;
                }
                if (reset != null && reset.Value > 1e12) reset = reset.Value / 1000;
                var win = new Dictionary<string, object>();
                win["used_percentage"] = used.Value;
                win["resets_at"] = reset;
                win["window_seconds"] = secs;
                o[secs > 0 && secs <= 86400 ? "five_hour" : "weekly"] = win;
                found++;
            }
            if (found == 0)
            {
                Log(I18n.L("codex: 返回里没有 rate_limit", "codex: no rate_limit in the response"));
                ErrorLog.Problem("codex", ErrorLog.Unreadable);
                return;
            }
            Store.Save("codex.json", o);
            Log("codex: ok, plan " + Json.Get(data, "plan_type"));
        }

        // ---------------- Gemini（Antigravity 本地服务） ----------------
        class LocalConn
        {
            public int Port;
            public bool Tls;
            public string Token;
        }

        class Candidate
        {
            public int Pid;
            public bool Hub;
            public List<string> Tokens = new List<string>();
            public List<int> Ports = new List<int>();
        }

        const string Svc = "/exa.language_server_pb.LanguageServerService/";
        const string Meta = "{\"metadata\":{\"ideName\":\"antigravity\",\"extensionName\":\"antigravity\",\"locale\":\"en\",\"ideVersion\":\"unknown\"}}";

        static bool Alive(int pid)
        {
            try { Process.GetProcessById(pid); return true; }
            catch { return false; }
        }

        // 新版 Antigravity 会把本地服务的端口和令牌写在 %USERPROFILE%\.gemini\antigravity\daemon\hub_<端口>.json
        static List<Candidate> HubCandidates()
        {
            var res = new List<Candidate>();
            string dir = Path.Combine(Path.Combine(Path.Combine(Store.Home, ".gemini"), "antigravity"), "daemon");
            if (!Directory.Exists(dir)) return res;
            var files = new DirectoryInfo(dir).GetFiles("hub_*.json").OrderByDescending(f => f.LastWriteTimeUtc);
            foreach (var f in files)
            {
                var m = Regex.Match(f.Name, @"hub_(\d+)\.json$");
                if (!m.Success) continue;
                try
                {
                    var d = Json.Parse(File.ReadAllText(f.FullName, Encoding.UTF8));
                    string token = Json.Str(Json.Get(d, "csrfToken"));
                    int pid = (int)(Json.Num(Json.Get(d, "pid")) ?? 0);
                    if (token == null || (pid > 0 && !Alive(pid))) continue;
                    var c = new Candidate();
                    c.Pid = pid;
                    c.Hub = true;
                    c.Tokens.Add(token);
                    c.Ports.Add(int.Parse(m.Groups[1].Value));
                    res.Add(c);
                }
                catch { }
            }
            Log(I18n.L("gemini: hub 文件 ", "gemini: hub files: ") + res.Count + I18n.L(" 个", ""));
            return res;
        }

        // 找 Antigravity 的语言服务进程（Windows 上叫 language_server_windows_x64.exe），从命令行参数里取端口和令牌
        static List<Candidate> ProcessCandidates()
        {
            var res = new List<Candidate>();
            using (var searcher = new ManagementObjectSearcher(
                "SELECT ProcessId, CommandLine FROM Win32_Process WHERE Name LIKE 'language_server%' OR Name LIKE 'agy%'"))
            {
                foreach (ManagementObject mo in searcher.Get())
                {
                    string cmd = mo["CommandLine"] as string;
                    if (string.IsNullOrEmpty(cmd)) continue;
                    string low = cmd.ToLowerInvariant();
                    bool isHub = Regex.IsMatch(cmd, @"(^|\s)--hub(\s|=|$)");
                    if (!low.Contains("antigravity") && !isHub) continue;   // 排除 Windsurf 等同名进程
                    var c = new Candidate();
                    c.Pid = Convert.ToInt32(mo["ProcessId"]);
                    c.Hub = isHub;
                    foreach (Match m in Regex.Matches(cmd, @"--(?:csrf_token|extension_server_csrf_token)[=\s]+""?([A-Za-z0-9-]+)"))
                        if (!c.Tokens.Contains(m.Groups[1].Value)) c.Tokens.Add(m.Groups[1].Value);
                    var hubPort = Regex.Match(cmd, @"--hub-port[=\s]+(\d+)");
                    if (c.Tokens.Count == 0 && hubPort.Success)
                    {
                        try
                        {
                            string f = Path.Combine(Path.Combine(Path.Combine(Path.Combine(Store.Home, ".gemini"), "antigravity"), "daemon"), "hub_" + hubPort.Groups[1].Value + ".json");
                            string t = Json.Str(Json.Get(Json.Parse(File.ReadAllText(f, Encoding.UTF8)), "csrfToken"));
                            if (t != null) c.Tokens.Add(t);
                        }
                        catch { }
                    }
                    if (c.Tokens.Count == 0) continue;
                    foreach (Match m in Regex.Matches(cmd, @"--(?:extension_server_port|https_server_port|http_server_port|hub-port|server_port)[=\s]+(\d+)"))
                    {
                        int port = int.Parse(m.Groups[1].Value);
                        if (port > 0 && !c.Ports.Contains(port)) c.Ports.Add(port);
                    }
                    res.Add(c);
                }
            }
            Log(I18n.L("gemini: 进程 ", "gemini: processes: ") + res.Count + I18n.L(" 个", ""));
            return res;
        }

        // 用 netstat 找每个进程正在监听的端口（只看“外部地址”是 :0 的行，不依赖系统语言）
        static Dictionary<int, List<int>> ListeningPorts()
        {
            var res = new Dictionary<int, List<int>>();
            int code;
            string error;
            string outp = Util.RunProcess("netstat.exe", "-ano -p TCP", 5000, out code, out error);
            if (outp == null) { Log("gemini: netstat " + Reason(error, null)); return res; }
            foreach (string line in outp.Split('\n'))
            {
                var t = line.Trim().Split(new char[] { ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries);
                if (t.Length < 5 || !t[0].StartsWith("TCP", StringComparison.OrdinalIgnoreCase)) continue;
                if (!t[2].EndsWith(":0")) continue;
                int pid, port;
                string local = t[1];
                if (!int.TryParse(t[t.Length - 1], out pid)) continue;
                if (!int.TryParse(local.Substring(local.LastIndexOf(':') + 1), out port)) continue;
                List<int> l;
                if (!res.TryGetValue(pid, out l)) { l = new List<int>(); res[pid] = l; }
                if (!l.Contains(port)) l.Add(port);
            }
            return res;
        }

        const int MaxReasonLength = 200;
        const int LocalTimeoutMs = 5000;

        // 把报错整理成能写进日志的一行。用户会把日志贴到网上，所以令牌要先换掉再截短：
        // 反过来的话，令牌可能被截成半个，就认不出来了
        static string Reason(string text, string token)
        {
            text = text ?? "";
            if (!string.IsNullOrEmpty(token)) text = text.Replace(token, "***");
            string line = text.Split('\n').Select(l => l.Trim()).FirstOrDefault(l => l != "") ?? I18n.L("没有说明原因", "no reason given");
            return line.Length > MaxReasonLength ? line.Substring(0, MaxReasonLength) + "…" : line;
        }

        // 失败时返回 null，reason 里写原因
        static string PostLocal(LocalConn c, string method, out string reason)
        {
            reason = null;
            string url = (c.Tls ? "https" : "http") + "://127.0.0.1:" + c.Port + Svc + method;
            if (!c.Tls)
            {
                // 明文端口只收 HTTP/2，.NET Framework 和 Windows 自带的 curl 都不支持，用自己写的
                var headers = new Dictionary<string, string>();
                headers["Content-Type"] = "application/json";
                headers["Connect-Protocol-Version"] = "1";
                headers["X-Codeium-Csrf-Token"] = c.Token;
                string reply = LocalHttp2.Post(c.Port, Svc + method, headers, Meta, LocalTimeoutMs, out reason);
                if (reply == null) reason = Reason(reason, c.Token);
                return reply;
            }
            var req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = "POST";
            req.Proxy = null;
            req.Timeout = LocalTimeoutMs;
            req.ReadWriteTimeout = LocalTimeoutMs;
            req.ContentType = "application/json";
            req.Headers["Connect-Protocol-Version"] = "1";
            req.Headers["X-Codeium-Csrf-Token"] = c.Token;
            byte[] body = Encoding.UTF8.GetBytes(Meta);
            req.ContentLength = body.Length;
            try
            {
                using (var s = req.GetRequestStream()) s.Write(body, 0, body.Length);
                using (var resp = (HttpWebResponse)req.GetResponse())
                using (var sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
                    return sr.ReadToEnd();
            }
            catch (WebException e)
            {
                var failed = e.Response as HttpWebResponse;
                reason = failed != null ? "HTTP " + (int)failed.StatusCode : e.Status + I18n.L("，", ", ") + Reason(e.Message, c.Token);
                if (e.Response != null) e.Response.Close();
                return null;
            }
        }

        static Dictionary<string, object> ParseSummary(object data)
        {
            var quota = new Dictionary<string, object>();
            var groups = Json.Get(Json.Get(data, "response"), "groups") as List<object>;
            if (groups == null) return quota;
            foreach (object g in groups)
            {
                var buckets = Json.Get(g, "buckets") as List<object>;
                if (buckets == null) continue;
                foreach (object b in buckets)
                {
                    string id = Json.Str(Json.Get(b, "bucketId")) ?? Json.Str(Json.Get(b, "bucket_id"));
                    if (id == null) continue;
                    string reset = Json.Str(Json.Get(b, "resetTime")) ?? Json.Str(Json.Get(b, "reset_time")) ?? "";
                    double? frac = Json.Num(Json.Get(b, "remainingFraction")) ?? Json.Num(Json.Get(b, "remaining_fraction"));
                    double? ts = Util.IsoToEpoch(reset);
                    if (frac == null) frac = ts != null && ts.Value > 0 ? 0.0 : 1.0;   // proto3 省略了 0：有重置时间 = 用完了
                    var e = new Dictionary<string, object>();
                    e["remaining_fraction"] = frac.Value;
                    if (reset != "") e["reset_time"] = reset;
                    if (ts != null) e["reset_epoch"] = ts.Value;
                    quota[id] = e;
                }
            }
            return quota;
        }

        static Dictionary<string, object> TryConn(LocalConn c, out string reason)
        {
            string body = PostLocal(c, "RetrieveUserQuotaSummary", out reason);
            if (body == null) return null;
            object data;
            try { data = Json.Parse(body); }
            catch (FormatException) { reason = I18n.L("连上了，但看不懂返回的内容", "connected, but could not read the response"); return null; }
            var q = ParseSummary(data);
            if (q.Count > 0) return q;
            reason = I18n.L("连上了，但返回里没有额度", "connected, but no quota in the response");
            return null;
        }

        void FetchGemini()
        {
            Dictionary<string, object> quota = null;
            string reason;
            bool found = false;   // 没开 Antigravity 是正常的，开着却读不到才算出错
            if (agConn != null)
            {
                quota = TryConn(agConn, out reason);
                if (quota == null)
                {
                    Log(I18n.L("gemini: 上次的连接不能用了：", "gemini: last connection no longer works: ") + reason);
                    agConn = null;
                }
            }
            if (quota == null)
            {
                var cands = new List<Candidate>();
                try { cands.AddRange(HubCandidates()); }
                catch (Exception e)
                {
                    Log(I18n.L("gemini: 读 hub 文件出错 ", "gemini: error reading hub files: ") + e.Message);
                    ErrorLog.Error("gemini hub files", e);
                }
                try { cands.AddRange(ProcessCandidates()); }
                catch (Exception e)
                {
                    Log(I18n.L("gemini: 查进程出错 ", "gemini: error checking processes: ") + e.Message);
                    ErrorLog.Error("gemini processes", e);
                }
                found = cands.Count > 0;
                Dictionary<int, List<int>> listening = null;
                foreach (var c in cands)
                {
                    var ports = new List<int>(c.Ports);
                    if (c.Pid > 0)
                    {
                        if (listening == null) listening = ListeningPorts();
                        List<int> l;
                        if (listening.TryGetValue(c.Pid, out l))
                            foreach (int p in l) if (!ports.Contains(p)) ports.Add(p);
                    }
                    foreach (int port in ports)
                    {
                        foreach (string token in c.Tokens)
                        {
                            foreach (bool tls in (c.Hub ? new bool[] { false, true } : new bool[] { true, false }))
                            {
                                var conn = new LocalConn();
                                conn.Port = port;
                                conn.Tls = tls;
                                conn.Token = token;
                                var q = TryConn(conn, out reason);
                                Log("gemini: pid " + c.Pid + I18n.L(" 端口 ", " port ") + port + (tls ? " https" : " http") + (q != null ? " -> ok" : I18n.L(" -> 不行：", " -> failed: ") + reason));
                                if (q != null) { quota = q; agConn = conn; break; }
                            }
                            if (quota != null) break;
                        }
                        if (quota != null) break;
                    }
                    if (quota != null) break;
                }
            }
            if (quota == null)
            {
                Log(I18n.L("gemini: 没找到 Antigravity 本地服务（Antigravity 要开着）", "gemini: Antigravity's local service not found (Antigravity needs to be open)"));
                if (found) ErrorLog.Problem("gemini", "Antigravity is open but its quota could not be read");
                return;
            }
            var o = new Dictionary<string, object>();
            o["updated"] = Util.Now();
            o["source"] = "local";
            o["model"] = Json.Get(Store.Load("gemini.json"), "model");
            o["quota"] = quota;
            Store.Save("gemini.json", o);
            Log("gemini: ok, " + string.Join(", ", quota.Keys.ToArray()));
        }
    }
}
