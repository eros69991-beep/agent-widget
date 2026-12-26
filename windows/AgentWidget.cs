// Agent 额度小组件 · Windows 版
// 把 Claude / Gemini（Antigravity）/ ChatGPT（Codex）的剩余额度画成苹果电量风格的圆环，贴在桌面上。
//
// 和同一个文件夹里的 LocalHttp2.cs 一起，用 Windows 自带的 .NET Framework 4 编译器（csc.exe）编译，不需要装 Visual Studio 或 Python。
// 只用 C# 5 语法，因为系统自带的 csc 只支持到 C# 5。
//
// 三个查询接口都是非官方的（没有公开文档），随时可能失效，失效时圆环显示“—”，程序不会崩。
//   Claude：读取 %USERPROFILE%\.claude\.credentials.json 里的登录令牌，查询 api.anthropic.com/api/oauth/usage
//   Codex ：读取 %USERPROFILE%\.codex\auth.json（或凭据管理器里的 Codex Auth），查询 chatgpt.com/backend-api/wham/usage
//   Gemini：找到本机正在运行的 Antigravity 本地服务，只连 127.0.0.1，不对外发请求
// 令牌只在内存里用，不写盘、不打印；只读不改，不刷新令牌。
//
// 数据格式和 Mac 版一样，放在 %USERPROFILE%\.agent-widget\，并同步一份到 iCloud 云盘\AgentWidget\ 给 iPhone 小组件用。

using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Management;
using System.Net;
using System.Net.Security;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

namespace AgentWidget
{
    // 界面语言：系统显示语言是中文就显示中文，否则显示英文
    static class I18n
    {
        public static readonly bool IsZh = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "zh";
        public static string L(string zh, string en) { return IsZh ? zh : en; }
    }

    // ===================== 小型 JSON 读写（不依赖额外的库） =====================
    static class Json
    {
        public static object Parse(string s)
        {
            int i = 0;
            object v = Val(s, ref i);
            return v;
        }

        static void Ws(string s, ref int i)
        {
            while (i < s.Length && char.IsWhiteSpace(s[i])) i++;
        }

        static bool Lit(string s, ref int i, string word)
        {
            if (s.Length - i >= word.Length && string.CompareOrdinal(s, i, word, 0, word.Length) == 0)
            {
                i += word.Length;
                return true;
            }
            return false;
        }

        static object Val(string s, ref int i)
        {
            Ws(s, ref i);
            if (i >= s.Length) throw new FormatException("JSON 意外结束");
            char c = s[i];
            if (c == '{')
            {
                var d = new Dictionary<string, object>();
                i++;
                Ws(s, ref i);
                if (s[i] == '}') { i++; return d; }
                while (true)
                {
                    Ws(s, ref i);
                    string k = Str(s, ref i);
                    Ws(s, ref i);
                    if (s[i] != ':') throw new FormatException("缺少冒号");
                    i++;
                    d[k] = Val(s, ref i);
                    Ws(s, ref i);
                    if (s[i] == ',') { i++; continue; }
                    if (s[i] == '}') { i++; return d; }
                    throw new FormatException("缺少逗号");
                }
            }
            if (c == '[')
            {
                var l = new List<object>();
                i++;
                Ws(s, ref i);
                if (s[i] == ']') { i++; return l; }
                while (true)
                {
                    l.Add(Val(s, ref i));
                    Ws(s, ref i);
                    if (s[i] == ',') { i++; continue; }
                    if (s[i] == ']') { i++; return l; }
                    throw new FormatException("缺少逗号");
                }
            }
            if (c == '"') return Str(s, ref i);
            if (Lit(s, ref i, "true")) return true;
            if (Lit(s, ref i, "false")) return false;
            if (Lit(s, ref i, "null")) return null;
            int st = i;
            while (i < s.Length && "+-0123456789.eE".IndexOf(s[i]) >= 0) i++;
            if (st == i) throw new FormatException("无法识别的字符");
            return double.Parse(s.Substring(st, i - st), NumberStyles.Float, CultureInfo.InvariantCulture);
        }

        static string Str(string s, ref int i)
        {
            if (s[i] != '"') throw new FormatException("缺少引号");
            i++;
            var sb = new StringBuilder();
            while (true)
            {
                char c = s[i++];
                if (c == '"') break;
                if (c != '\\') { sb.Append(c); continue; }
                char e = s[i++];
                switch (e)
                {
                    case 'n': sb.Append('\n'); break;
                    case 'r': sb.Append('\r'); break;
                    case 't': sb.Append('\t'); break;
                    case 'b': sb.Append('\b'); break;
                    case 'f': sb.Append('\f'); break;
                    case 'u':
                        sb.Append((char)Convert.ToInt32(s.Substring(i, 4), 16));
                        i += 4;
                        break;
                    default: sb.Append(e); break;
                }
            }
            return sb.ToString();
        }

        public static string Stringify(object o, bool sortKeys)
        {
            var sb = new StringBuilder();
            W(sb, o, sortKeys);
            return sb.ToString();
        }

        static void W(StringBuilder sb, object o, bool sortKeys)
        {
            if (o == null) { sb.Append("null"); return; }
            if (o is string) { Q(sb, (string)o); return; }
            if (o is bool) { sb.Append((bool)o ? "true" : "false"); return; }
            if (o is double || o is float || o is int || o is long || o is decimal)
            {
                double d = Convert.ToDouble(o, CultureInfo.InvariantCulture);
                sb.Append(double.IsNaN(d) || double.IsInfinity(d) ? "null" : d.ToString("R", CultureInfo.InvariantCulture));
                return;
            }
            var dict = o as IDictionary<string, object>;
            if (dict != null)
            {
                sb.Append('{');
                IEnumerable<string> keys = dict.Keys;
                if (sortKeys) keys = keys.OrderBy(k => k, StringComparer.Ordinal);
                bool first = true;
                foreach (string k in keys)
                {
                    if (!first) sb.Append(',');
                    first = false;
                    Q(sb, k);
                    sb.Append(':');
                    W(sb, dict[k], sortKeys);
                }
                sb.Append('}');
                return;
            }
            var list = o as IEnumerable;
            if (list != null)
            {
                sb.Append('[');
                bool first = true;
                foreach (object x in list)
                {
                    if (!first) sb.Append(',');
                    first = false;
                    W(sb, x, sortKeys);
                }
                sb.Append(']');
                return;
            }
            Q(sb, o.ToString());
        }

        static void Q(StringBuilder sb, string s)
        {
            sb.Append('"');
            foreach (char c in s)
            {
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    default:
                        if (c < 0x20) sb.Append("\\u" + ((int)c).ToString("x4"));
                        else sb.Append(c);
                        break;
                }
            }
            sb.Append('"');
        }

        // ---- 取值小工具 ----
        public static object Get(object o, string key)
        {
            var d = o as Dictionary<string, object>;
            object v;
            if (d != null && d.TryGetValue(key, out v)) return v;
            return null;
        }

        public static double? Num(object o)
        {
            if (o is double) return (double)o;
            if (o is int) return (int)o;
            if (o is long) return (long)o;
            var s = o as string;
            double d;
            if (s != null && double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out d)) return d;
            return null;
        }

        public static string Str(object o)
        {
            return o as string;
        }
    }

    // ===================== 工具 =====================
    static class Util
    {
        static readonly DateTime Epoch = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc);

        public static double Now()
        {
            return (DateTime.UtcNow - Epoch).TotalSeconds;
        }

        public static double? IsoToEpoch(string s)
        {
            if (string.IsNullOrEmpty(s)) return null;
            s = Regex.Replace(s, @"\.(\d{7})\d+", ".$1");   // 小数秒太长会解析失败
            DateTimeOffset dto;
            if (DateTimeOffset.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out dto))
                return (dto.UtcDateTime - Epoch).TotalSeconds;
            return null;
        }

        public static string Countdown(double? t)
        {
            if (t == null) return "";
            int s = (int)Math.Floor(t.Value - Now());
            if (s <= 0) return I18n.L("已重置", "Reset");
            int h = s / 3600, m = (s % 3600) / 60;
            if (h >= 24) return (h / 24) + I18n.L("天", "d ") + (h % 24) + I18n.L("时后", "h");
            if (h > 0) return h + I18n.L("时", "h ") + m + I18n.L("分后", "m");
            return m + I18n.L("分后", "m");
        }

        public static string UpdatedAgo(double? t)
        {
            if (t == null) return "";
            int m = (int)Math.Max(0, Now() - t.Value) / 60;
            if (m >= 48 * 60) return I18n.L((m / 1440) + "天前更新", (m / 1440) + "d ago");
            if (m >= 60) return I18n.L((m / 60) + "小时前更新", (m / 60) + "h ago");
            return I18n.L(m + "分钟前更新", m + "m ago");
        }

        public static string FormatExactReset(double? t)
        {
            if (t == null) return I18n.L("暂无重置时间", "No reset time yet");
            if (t.Value <= Now()) return I18n.L("已重置", "Reset");
            DateTime local = Epoch.AddSeconds(t.Value).ToLocalTime();
            DateTime today = DateTime.Now.Date;
            if (local.Date == today) return I18n.L("今天 ", "Today ") + local.ToString("HH:mm");
            if (local.Date == today.AddDays(1)) return I18n.L("明天 ", "Tomorrow ") + local.ToString("HH:mm");
            return local.ToString(I18n.L("M月d日 HH:mm", "MMM d, HH:mm"));
        }

        // error 是程序自己的报错原文，要写日志的话先过一遍 Fetcher.Reason
        public static string RunProcess(string exe, string args, int timeoutMs, out int exitCode, out string error)
        {
            exitCode = -1;
            error = "";
            var psi = new ProcessStartInfo(exe, args);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardOutput = true;
            psi.RedirectStandardError = true;
            psi.StandardOutputEncoding = Encoding.UTF8;
            using (var p = Process.Start(psi))
            {
                var outTask = p.StandardOutput.ReadToEndAsync();
                var errTask = p.StandardError.ReadToEndAsync();
                if (!p.WaitForExit(timeoutMs))
                {
                    try { p.Kill(); } catch { }
                    error = I18n.L("超时", "timed out");
                    return null;
                }
                exitCode = p.ExitCode;
                error = errTask.Result;
                return outTask.Result;
            }
        }
    }

    // ===================== 数据文件 =====================
    static class Store
    {
        public static readonly string Home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        public static readonly string Dir = Path.Combine(Home, ".agent-widget");

        public static Dictionary<string, object> Load(string name)
        {
            try
            {
                var d = Json.Parse(File.ReadAllText(Path.Combine(Dir, name), Encoding.UTF8)) as Dictionary<string, object>;
                if (d != null) return d;
            }
            catch { }
            return new Dictionary<string, object>();
        }

        // 原子写入，避免小组件读到写了一半的文件
        public static void Save(string name, object o)
        {
            Directory.CreateDirectory(Dir);
            WriteAtomic(Path.Combine(Dir, name), Json.Stringify(o, false));
        }

        public static void WriteAtomic(string path, string text)
        {
            // 插件会另外启动一个 AgentWidget.exe 来存，名字里带上进程编号，两边就不会写到同一个临时文件
            string tmp = path + "." + Process.GetCurrentProcess().Id + ".tmp";
            File.WriteAllText(tmp, text, new UTF8Encoding(false));
            try
            {
                if (File.Exists(path)) File.Replace(tmp, path, null);
                else File.Move(tmp, path);
            }
            catch
            {
                File.Copy(tmp, path, true);
                File.Delete(tmp);
            }
        }

        static object Strip(object o)
        {
            var d = o as Dictionary<string, object>;
            if (d == null) return o;
            var r = new Dictionary<string, object>();
            foreach (var kv in d)
                if (kv.Key != "updated" && kv.Key != "reset_in_seconds" && kv.Key != "source") r[kv.Key] = Strip(kv.Value);
            return r;
        }

        // 手机要靠更新时间判断数字旧不旧，所以数字没变，也至少每 15 分钟同步一次；再勤就白白占用 iCloud
        const double SyncTimeEvery = 900;

        static bool HasNewerTime(object old, Dictionary<string, object> now)
        {
            foreach (var kv in now)
            {
                double? time = Json.Num(Json.Get(kv.Value, "updated"));
                if (time != null && time.Value - (Json.Num(Json.Get(Json.Get(old, kv.Key), "updated")) ?? 0) >= SyncTimeEvery) return true;
            }
            return false;
        }

        // 同步一份到 iCloud 云盘（装了 iCloud for Windows 才有这个文件夹），给 iPhone 小组件用
        //   iCloud 云盘\AgentWidget\                       iPhone 上用 Scriptable 的“文件书签”指向这里
        //   iCloud 云盘\iCloud~dk~simonbs~Scriptable\     Scriptable 自己的文件夹（有就顺便写一份）
        public static void SyncICloud()
        {
            string root = Path.Combine(Home, "iCloudDrive");
            if (!Directory.Exists(root)) return;
            var combined = new Dictionary<string, object>();
            string[] syncKeys = new string[] {
                "claude", "gemini", "codex", "muse", "cursor", "windsurf", "trae", "grokbot",
                "kimi", "minimax", "glm", "deepseek", "siliconflow", "workbuddy", "copilot", "openrouter", "insights"
            };
            foreach (string sk in syncKeys) combined[sk] = Load(sk + ".json");
            var targets = new List<string>();
            try
            {
                string dir = Path.Combine(root, "AgentWidget");
                Directory.CreateDirectory(dir);
                targets.Add(dir);
            }
            catch { }
            string scriptable = Path.Combine(root, "iCloud~dk~simonbs~Scriptable");
            if (Directory.Exists(scriptable)) targets.Add(scriptable);
            foreach (string dir in targets)
            {
                try
                {
                    string target = Path.Combine(dir, "agent-usage.json");
                    try
                    {
                        var old = Json.Parse(File.ReadAllText(target, Encoding.UTF8));
                        if (Json.Stringify(Strip(old), true) == Json.Stringify(Strip(combined), true) && !HasNewerTime(old, combined)) continue;
                    }
                    catch { }
                    WriteAtomic(target, Json.Stringify(combined, false));
                }
                catch { }
            }
        }
    }

    // ===================== 凭据管理器（Codex 设成存系统钥匙串时用） =====================
    static class CredStore
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct CREDENTIAL
        {
            public int Flags;
            public int Type;
            public IntPtr TargetName;
            public IntPtr Comment;
            public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
            public int CredentialBlobSize;
            public IntPtr CredentialBlob;
            public int Persist;
            public int AttributeCount;
            public IntPtr Attributes;
            public IntPtr TargetAlias;
            public IntPtr UserName;
        }

        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern bool CredEnumerate(string filter, int flags, out int count, out IntPtr credentials);

        [DllImport("advapi32.dll")]
        static extern void CredFree(IntPtr buffer);

        public static List<string> Find(string filter)
        {
            var res = new List<string>();
            int n;
            IntPtr p;
            if (!CredEnumerate(filter, 0, out n, out p)) return res;
            try
            {
                for (int i = 0; i < n; i++)
                {
                    IntPtr cp = Marshal.ReadIntPtr(p, i * IntPtr.Size);
                    var c = (CREDENTIAL)Marshal.PtrToStructure(cp, typeof(CREDENTIAL));
                    if (c.CredentialBlobSize <= 0 || c.CredentialBlob == IntPtr.Zero) continue;
                    var b = new byte[c.CredentialBlobSize];
                    Marshal.Copy(c.CredentialBlob, b, 0, b.Length);
                    bool utf16 = b.Length >= 2 && b[1] == 0;
                    res.Add(utf16 ? Encoding.Unicode.GetString(b) : Encoding.UTF8.GetString(b));
                }
            }
            finally
            {
                CredFree(p);
            }
            return res;
        }
    }

    // ===================== 查询额度 =====================
    class Fetcher
    {
        const double GeminiInterval = 60;    // 本地服务每分钟最多查一次
        const double CodexInterval = 120;    // ChatGPT 接口每 2 分钟最多查一次
        const double Backoff = 600;          // 出错（如 429 / 401）后等 10 分钟再试

        const int NoConnection = -1;         // HttpGet 的 code：根本没连上，对方一定没收到

        public static bool Debug;
        public static string ClaudeUrl = "https://api.anthropic.com/api/oauth/usage";   // 测试会换成本机的替身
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
            catch (Exception e) { Log(name + ": " + e.GetType().Name + " " + e.Message); }
        }

        static string HttpGet(string url, Dictionary<string, string> headers, out int code)
        {
            code = 0;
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
                    r.Close();
                }
                else
                {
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
            string body = HttpGet(ClaudeUrl, h, out code);
            if (body == null)
            {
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
            if (five == null && seven == null) { Log(I18n.L("claude: 返回里没有额度数据", "claude: no quota data in the response")); return; }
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
            string body = HttpGet("https://chatgpt.com/backend-api/wham/usage", h, out code);
            if (body == null)
            {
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
            if (found == 0) { Log(I18n.L("codex: 返回里没有 rate_limit", "codex: no rate_limit in the response")); return; }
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
                try { cands.AddRange(HubCandidates()); } catch (Exception e) { Log(I18n.L("gemini: 读 hub 文件出错 ", "gemini: error reading hub files: ") + e.Message); }
                try { cands.AddRange(ProcessCandidates()); } catch (Exception e) { Log(I18n.L("gemini: 查进程出错 ", "gemini: error checking processes: ") + e.Message); }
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
            if (quota == null) { Log(I18n.L("gemini: 没找到 Antigravity 本地服务（Antigravity 要开着）", "gemini: Antigravity's local service not found (Antigravity needs to be open)")); return; }
            var o = new Dictionary<string, object>();
            o["updated"] = Util.Now();
            o["source"] = "local";
            o["model"] = Json.Get(Store.Load("gemini.json"), "model");
            o["quota"] = quota;
            Store.Save("gemini.json", o);
            Log("gemini: ok, " + string.Join(", ", quota.Keys.ToArray()));
        }
    }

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
                        list.Add(new Ring("cur-plan", I18n.L("月额", "Monthly"), icon, Json.Num(Json.Get(d, "remaining_pct")), col, Util.Countdown(Json.Num(Json.Get(d, "resets_at"))), Json.Num(Json.Get(d, "resets_at"))));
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
                    list.Add(new Ring("ws-main", I18n.L("额度", "Quota"), icon, Json.Num(Json.Get(d, "remaining_pct")), col, Util.Countdown(Json.Num(Json.Get(d, "resets_at"))), Json.Num(Json.Get(d, "resets_at"))));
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
                    list.Add(new Ring("tr-req", I18n.L("快请", "Fast"), icon, pct, col, Util.Countdown(Json.Num(Json.Get(d, "resets_at"))), Json.Num(Json.Get(d, "resets_at")), ((int)Math.Round(rem)).ToString()));
                }
                else if (Json.Num(Json.Get(d, "remaining_pct")) != null)
                    list.Add(new Ring("tr-m", I18n.L("月额", "Monthly"), icon, Json.Num(Json.Get(d, "remaining_pct")), col, Util.Countdown(Json.Num(Json.Get(d, "resets_at"))), Json.Num(Json.Get(d, "resets_at"))));
                if (Json.Num(Json.Get(d, "balance")) != null)
                    list.Add(new Ring("tr-bal", list.Count == 0 ? I18n.L("余额", "Balance") : I18n.L("额度", "Quota"), icon, Json.Num(Json.Get(d, "remaining_pct")) ?? 100, col, I18n.L("月余额", "Monthly balance"), Json.Num(Json.Get(d, "resets_at")), FmtMoney(Json.Num(Json.Get(d, "balance")).Value, Json.Str(Json.Get(d, "currency")) ?? "USD")));
            }
            else if (id == "grokbot")
            {
                var wk = WinRing(d, "weekly", "gb-wk", I18n.L("周池", "Weekly"), icon, col);
                if (wk != null) list.Add(wk);
                else if (Json.Num(Json.Get(d, "remaining_pct")) != null && Json.Num(Json.Get(d, "balance")) == null)
                    list.Add(new Ring("gb-wk", I18n.L("周池", "Weekly"), icon, Json.Num(Json.Get(d, "remaining_pct")), col, Util.Countdown(Json.Num(Json.Get(d, "resets_at"))), Json.Num(Json.Get(d, "resets_at"))));
                if (Json.Num(Json.Get(d, "balance")) != null)
                    list.Add(new Ring("gb-bal", list.Count == 0 ? I18n.L("余额", "Balance") : I18n.L("加量", "Top-up"), icon, Json.Num(Json.Get(d, "remaining_pct")) ?? 100, col, "Additional", null, FmtMoney(Json.Num(Json.Get(d, "balance")).Value, Json.Str(Json.Get(d, "currency")) ?? "USD")));
            }
            else if (id == "workbuddy")
            {
                double? rem = Json.Num(Json.Get(d, "remaining_credits"));
                double? pct = Json.Num(Json.Get(d, "remaining_pct"));
                if (rem != null || pct != null)
                    list.Add(new Ring("wb-main", I18n.L("积分", "Credits"), icon, pct ?? 100, col, Util.Countdown(Json.Num(Json.Get(d, "resets_at"))), Json.Num(Json.Get(d, "resets_at")), rem != null ? ((int)Math.Round(rem.Value)).ToString() : null));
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
            double updated = Json.Num(Json.Get(g, "updated")) ?? 0;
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
                if (r != null) reset = updated + r.Value;
            }
            if (reset != null && reset.Value < Util.Now()) reset = null;
            return new Ring(id, label, icon, pct, color, Util.Countdown(reset), reset);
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
            has["gemini"] = gemini.Any(r => r.Pct != null);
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
            var insProvs = Json.Get(Store.Load("insights.json"), "providers") as Dictionary<string, object>;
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
                            promoted.Add(new Ring(kv.Key + "-b1", pl, grp.Icon, Json.Num(Json.Get(best, "primary_pct")), grp.Color,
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

    // ===================== 画图（与 Mac 版双模式一致：展开分组自动折行 / 紧凑嵌套双环） =====================
    static class Renderer
    {
        const float PadX = 16, PadY = 14, Radius = 24;
        // 展开分组尺寸
        const float ColW = 60, InnerGap = 5, GroupGap = 18, HeaderH = 17, RingD = 50, LineW = 5.5f;
        // 紧凑嵌套双环尺寸
        const float CompactColW = 64, CompactGap = 8, OuterD = 52, OuterW = 5.2f, InnerD = 37, InnerW = 4.0f;
        const float RowSepGap = 16;

        public static readonly List<KeyValuePair<RectangleF, ProviderGroup>> HitBoxes = new List<KeyValuePair<RectangleF, ProviderGroup>>();
        static string fontName;

        static string FontName()
        {
            if (fontName != null) return fontName;
            var names = new HashSet<string>(FontFamily.Families.Select(f => f.Name));
            foreach (string n in new[] { "Microsoft YaHei UI", "Microsoft YaHei", "Segoe UI", "PingFang SC", "Noto Sans CJK SC", "DejaVu Sans" })
                if (names.Contains(n)) { fontName = n; return n; }
            fontName = FontFamily.GenericSansSerif.Name;
            return fontName;
        }

        static GraphicsPath RoundRect(RectangleF r, float rad)
        {
            var p = new GraphicsPath();
            float d = rad * 2;
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        static List<List<ProviderGroup>> SplitRows(List<ProviderGroup> groups, bool compact)
        {
            int maxUnits = 7;
            int total = 0;
            foreach (var g in groups) total += compact ? 1 : Math.Max(1, g.Rings.Count);
            if (total <= maxUnits || groups.Count <= 1)
                return new List<List<ProviderGroup>> { groups };

            int half = (total + 1) / 2;
            int bestIdx = 1, bestDiff = int.MaxValue, acc = 0;
            for (int i = 0; i < groups.Count - 1; i++)
            {
                acc += compact ? 1 : Math.Max(1, groups[i].Rings.Count);
                int diff = Math.Abs(acc - half);
                if (diff < bestDiff) { bestDiff = diff; bestIdx = i + 1; }
            }
            return new List<List<ProviderGroup>> {
                groups.GetRange(0, bestIdx),
                groups.GetRange(bestIdx, groups.Count - bestIdx)
            };
        }

        static float GroupWidth(ProviderGroup g)
        {
            int n = Math.Max(1, g.Rings.Count);
            return n * ColW + (n - 1) * InnerGap;
        }

        static float RowWidth(List<ProviderGroup> row, bool compact)
        {
            if (row.Count == 0) return ColW;
            if (compact)
            {
                float w = row.Count * CompactColW + (row.Count - 1) * CompactGap;
                if (row.Count > 1 && row[0].IsDevice) w += CompactGap + 1;
                return w;
            }
            float gw = 0;
            for (int i = 0; i < row.Count; i++)
            {
                if (i > 0) gw += GroupGap;
                gw += GroupWidth(row[i]);
            }
            return gw;
        }

        static float SingleRowHeight(bool compact)
        {
            if (compact) return OuterD + 4 + 20 + 14 + 13;
            return HeaderH + RingD + 4 + 20 + 14 + 13;
        }

        public static SizeF LogicalSize(List<ProviderGroup> groups, bool compact)
        {
            var rows = SplitRows(groups, compact);
            float maxW = 0;
            foreach (var row in rows) maxW = Math.Max(maxW, RowWidth(row, compact));
            float rowH = SingleRowHeight(compact);
            float h = PadY * 2 + rows.Count * rowH + (rows.Count - 1) * RowSepGap;
            return new SizeF(PadX * 2 + maxW, h);
        }

        static void DrawArcRing(Graphics g, float cx, float cy, float diam, float lw, double? pct, Color color, int trackAlpha)
        {
            float rad = (diam - lw) / 2f;
            var rect = new RectangleF(cx - rad, cy - rad, rad * 2, rad * 2);
            using (var track = new Pen(Color.FromArgb(trackAlpha, 255, 255, 255), lw))
                g.DrawEllipse(track, rect);
            if (pct != null && pct.Value > 0.2)
            {
                using (var pen = new Pen(color, lw))
                {
                    pen.StartCap = LineCap.Round;
                    pen.EndCap = LineCap.Round;
                    float sweep = (float)Math.Min(359.99, 360 * pct.Value / 100.0);
                    g.DrawArc(pen, rect, -90, sweep);
                }
            }
        }

        public static Bitmap Render(List<ProviderGroup> groups, bool compact, float scale)
        {
            HitBoxes.Clear();
            SizeF size = LogicalSize(groups, compact);
            var rows = SplitRows(groups, compact);
            float rowH = SingleRowHeight(compact);

            var bmp = new Bitmap((int)Math.Ceiling(size.Width * scale), (int)Math.Ceiling(size.Height * scale), PixelFormat.Format32bppArgb);
            using (var g = Graphics.FromImage(bmp))
            {
                g.Clear(Color.Transparent);
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                g.ScaleTransform(scale, scale);

                var bg = new RectangleF(0.5f, 0.5f, size.Width - 1, size.Height - 1);
                using (var path = RoundRect(bg, Radius))
                {
                    using (var b = new SolidBrush(Color.FromArgb(240, 28, 28, 28))) g.FillPath(b, path);
                    using (var p = new Pen(Color.FromArgb(22, 255, 255, 255), 1)) g.DrawPath(p, path);
                }

                string fn = FontName();
                using (var fHead = new Font(fn, 10, FontStyle.Bold, GraphicsUnit.Pixel))
                using (var fPct = new Font(fn, 15, FontStyle.Bold, GraphicsUnit.Pixel))
                using (var fLabel = new Font(fn, 10, FontStyle.Regular, GraphicsUnit.Pixel))
                using (var fSub = new Font(fn, 9, FontStyle.Regular, GraphicsUnit.Pixel))
                using (var sf = new StringFormat())
                {
                    sf.Alignment = StringAlignment.Center;
                    sf.LineAlignment = StringAlignment.Near;
                    sf.Trimming = StringTrimming.EllipsisCharacter;
                    sf.FormatFlags = StringFormatFlags.NoWrap;

                    float y = PadY;
                    for (int rIdx = 0; rIdx < rows.Count; rIdx++)
                    {
                        if (rIdx > 0)
                        {
                            float sepY = y - RowSepGap / 2f;
                            using (var b = new SolidBrush(Color.FromArgb(22, 255, 255, 255)))
                                g.FillRectangle(b, PadX, sepY, size.Width - PadX * 2, 0.7f);
                        }

                        var row = rows[rIdx];
                        float rw = RowWidth(row, compact);
                        float x = (size.Width - rw) / 2f;

                        if (compact)
                        {
                            for (int gi = 0; gi < row.Count; gi++)
                            {
                                var grp = row[gi];
                                HitBoxes.Add(new KeyValuePair<RectangleF, ProviderGroup>(
                                    new RectangleF(x * scale, y * scale, CompactColW * scale, rowH * scale), grp));
                                float cx = x + CompactColW / 2f;
                                float cy = y + OuterD / 2f;
                                Ring primary = grp.Rings.Count > 0 ? grp.Rings[0] : null;
                                Ring secondary = grp.Rings.Count >= 2 ? grp.Rings[1] : null;

                                if (secondary != null)
                                {
                                    Color outerCol = (primary != null && primary.Pct != null && primary.Pct.Value <= 20) ? Model.LowRed : grp.Color;
                                    Color innerBase = Color.FromArgb(175, grp.Color.R, grp.Color.G, grp.Color.B);
                                    Color innerCol = (secondary.Pct != null && secondary.Pct.Value <= 20) ? Model.LowRed : innerBase;
                                    DrawArcRing(g, cx, cy, OuterD, OuterW, primary != null ? primary.Pct : null, outerCol, 30);
                                    DrawArcRing(g, cx, cy, InnerD, InnerW, secondary.Pct, innerCol, 24);
                                    DrawIcon(g, grp.Icon, cx, cy, 0.76f);
                                }
                                else
                                {
                                    Color col = (primary != null && primary.Pct != null && primary.Pct.Value <= 20) ? Model.LowRed : grp.Color;
                                    DrawArcRing(g, cx, cy, OuterD, LineW, primary != null ? primary.Pct : null, col, 33);
                                    DrawIcon(g, grp.Icon, cx, cy, 0.96f);
                                }

                                float ty = y + OuterD + 4;
                                string pctText = (primary == null) ? "—" : (!string.IsNullOrEmpty(primary.ValueText) ? primary.ValueText : (primary.Pct == null ? "—" : ((int)Math.Round(primary.Pct.Value)) + "%"));
                                using (var b = new SolidBrush(Color.White))
                                    g.DrawString(pctText, fPct, b, new RectangleF(x - 2, ty, CompactColW + 4, 20), sf);
                                ty += 20;
                                string nameText = grp.AccountCount > 1 ? (grp.Name + " ×" + grp.AccountCount) : grp.Name;
                                using (var b = new SolidBrush(grp.Color))
                                    g.DrawString(nameText, fHead, b, new RectangleF(x - 2, ty, CompactColW + 4, 14), sf);
                                ty += 14;

                                string subText = grp.IsDevice ? (primary != null ? primary.Label : I18n.L("电量", "Battery")) : (primary != null ? primary.Sub : "");
                                bool subLow = false;
                                if (!grp.IsDevice && secondary != null)
                                {
                                    subText = secondary.Label + (I18n.IsZh ? "" : " ") + (secondary.Pct == null ? "—" : ((int)Math.Round(secondary.Pct.Value)) + "%");
                                    subLow = secondary.Pct != null && secondary.Pct.Value <= 20;
                                }
                                Color subCol = subLow ? Model.LowRed : Color.FromArgb(120, 255, 255, 255);
                                using (var b = new SolidBrush(subCol))
                                    g.DrawString(subText ?? "", fSub, b, new RectangleF(x - 2, ty, CompactColW + 4, 13), sf);

                                x += CompactColW + CompactGap;
                                if (grp.IsDevice && gi < row.Count - 1)
                                {
                                    using (var b = new SolidBrush(Color.FromArgb(26, 255, 255, 255)))
                                        g.FillRectangle(b, x - CompactGap / 2f, y + 6, 0.7f, rowH - 14);
                                    x += CompactGap + 1;
                                }
                            }
                        }
                        else
                        {
                            for (int gi = 0; gi < row.Count; gi++)
                            {
                                var grp = row[gi];
                                if (gi > 0)
                                {
                                    float sepX = x - GroupGap / 2f;
                                    using (var b = new SolidBrush(Color.FromArgb(24, 255, 255, 255)))
                                        g.FillRectangle(b, sepX, y + 14, 0.7f, rowH - 22);
                                }

                                float gw = GroupWidth(grp);
                                HitBoxes.Add(new KeyValuePair<RectangleF, ProviderGroup>(
                                    new RectangleF(x * scale, y * scale, gw * scale, rowH * scale), grp));
                                string grpTitle = grp.AccountCount > 1 ? (grp.Name + " ×" + grp.AccountCount) : grp.Name;
                                using (var b = new SolidBrush(grp.Color))
                                    g.DrawString(grpTitle, fHead, b, new RectangleF(x - 2, y, gw + 4, 15), sf);

                                float rx = x;
                                for (int ri = 0; ri < grp.Rings.Count; ri++)
                                {
                                    var r = grp.Rings[ri];
                                    float cx = rx + ColW / 2f;
                                    float cy = y + HeaderH + RingD / 2f;
                                    Color tint = (r.Pct != null && r.Pct.Value <= 20) ? Model.LowRed : r.Color;
                                    DrawArcRing(g, cx, cy, RingD, LineW, r.Pct, tint, 33);
                                    DrawIcon(g, r.Icon, cx, cy, 0.92f);

                                    float ty = y + HeaderH + RingD + 4;
                                    string pctText = !string.IsNullOrEmpty(r.ValueText) ? r.ValueText : (r.Pct == null ? "—" : ((int)Math.Round(r.Pct.Value)) + "%");
                                    using (var b = new SolidBrush(Color.White))
                                        g.DrawString(pctText, fPct, b, new RectangleF(rx - 2, ty, ColW + 4, 20), sf);
                                    ty += 20;
                                    using (var b = new SolidBrush(Color.FromArgb(158, 255, 255, 255)))
                                        g.DrawString(r.Label, fLabel, b, new RectangleF(rx - 2, ty, ColW + 4, 14), sf);
                                    ty += 14;
                                    using (var b = new SolidBrush(Color.FromArgb(107, 255, 255, 255)))
                                        g.DrawString(r.Sub ?? "", fSub, b, new RectangleF(rx - 2, ty, ColW + 4, 13), sf);

                                    rx += ColW + InnerGap;
                                }

                                x += gw + GroupGap;
                            }
                        }

                        y += rowH + RowSepGap;
                    }
                }
            }
            return bmp;
        }

        // 图标全部用线条画，不依赖系统字体里有没有这个符号
        static void DrawIcon(Graphics g, string icon, float cx, float cy, float iconScale)
        {
            var st = g.Save();
            g.TranslateTransform(cx, cy);
            g.ScaleTransform(iconScale, iconScale);
            using (var pen = new Pen(Color.White, 1.9f))
            using (var brush = new SolidBrush(Color.White))
            {
                pen.StartCap = LineCap.Round;
                pen.EndCap = LineCap.Round;
                pen.LineJoin = LineJoin.Round;
                switch (icon)
                {
                    case "claude":   // 六角星号
                        for (int a = 0; a < 3; a++)
                        {
                            double ang = Math.PI / 2 + a * Math.PI / 3;
                            float dx = (float)(8 * Math.Cos(ang)), dy = (float)(8 * Math.Sin(ang));
                            g.DrawLine(pen, -dx, -dy, dx, dy);
                        }
                        break;
                    case "gemini":   // 四角闪光
                        using (var p = new GraphicsPath())
                        {
                            float R = 9, k = 1.1f;
                            p.AddBezier(0, -R, k, -k, k, -k, R, 0);
                            p.AddBezier(R, 0, k, k, k, k, 0, R);
                            p.AddBezier(0, R, -k, k, -k, k, -R, 0);
                            p.AddBezier(-R, 0, -k, -k, -k, -k, 0, -R);
                            p.CloseFigure();
                            g.FillPath(brush, p);
                        }
                        break;
                    case "ag3p":     // 双四角星（Antigravity 第三方模型独立额度）
                        using (var p = new GraphicsPath())
                        {
                            float R = 7.2f, k = 1.0f, ox = -2.0f, oy = 1.2f;
                            p.AddBezier(ox, oy - R, ox + k, oy - k, ox + k, oy - k, ox + R, oy);
                            p.AddBezier(ox + R, oy, ox + k, oy + k, ox + k, oy + k, ox, oy + R);
                            p.AddBezier(ox, oy + R, ox - k, oy + k, ox - k, oy + k, ox - R, oy);
                            p.AddBezier(ox - R, oy, ox - k, oy - k, ox - k, oy - k, ox, oy - R);
                            p.CloseFigure();
                            g.FillPath(brush, p);
                        }
                        using (var p2 = new GraphicsPath())
                        {
                            float R = 3.8f, k = 0.6f, ox = 5.4f, oy = -5.2f;
                            p2.AddBezier(ox, oy - R, ox + k, oy - k, ox + k, oy - k, ox + R, oy);
                            p2.AddBezier(ox + R, oy, ox + k, oy + k, ox + k, oy + k, ox, oy + R);
                            p2.AddBezier(ox, oy + R, ox - k, oy + k, ox - k, oy + k, ox - R, oy);
                            p2.AddBezier(ox - R, oy, ox - k, oy - k, ox - k, oy - k, ox, oy - R);
                            p2.CloseFigure();
                            g.FillPath(brush, p2);
                        }
                        break;
                    case "codex":    // </>
                        pen.Width = 1.7f;
                        g.DrawLines(pen, new[] { new PointF(-4.5f, -4.5f), new PointF(-9, 0), new PointF(-4.5f, 4.5f) });
                        g.DrawLines(pen, new[] { new PointF(4.5f, -4.5f), new PointF(9, 0), new PointF(4.5f, 4.5f) });
                        g.DrawLine(pen, 1.8f, -6, -1.8f, 6);
                        break;
                    case "bolt":     // 闪电（充电中）
                        g.FillPolygon(brush, new[] {
                            new PointF(1.8f, -9), new PointF(-5.5f, 1.2f), new PointF(-0.6f, 1.2f),
                            new PointF(-1.8f, 9), new PointF(5.5f, -1.2f), new PointF(0.6f, -1.2f) });
                        break;
                    case "cursor":   // 指针箭头
                        g.FillPolygon(brush, new[] {
                            new PointF(-5f, -7.5f), new PointF(6.5f, 1.5f), new PointF(0.5f, 2.2f),
                            new PointF(-2.5f, 7.5f) });
                        break;
                    case "windsurf": // 三道风线
                        pen.Width = 1.6f;
                        g.DrawLine(pen, -7.5f, -4f, 5.5f, -4f);
                        g.DrawLine(pen, -5.5f, 0f, 8.0f, 0f);
                        g.DrawLine(pen, -7.5f, 4f, 4.0f, 4f);
                        break;
                    case "grokbot":  // 原子轨道
                        pen.Width = 1.4f;
                        g.DrawEllipse(pen, -7.5f, -3.5f, 15, 7);
                        g.DrawEllipse(pen, -3.5f, -7.5f, 7, 15);
                        g.FillEllipse(brush, -2f, -2f, 4, 4);
                        break;
                    case "muse":
                    case "trae":
                    case "kimi":
                    case "minimax":
                    case "glm":
                    case "deepseek":
                    case "siliconflow":
                    case "workbuddy":
                    case "copilot":
                    case "openrouter":
                        // 统一圆润首字母 / 菱形芯片图标
                        pen.Width = 1.6f;
                        g.DrawPolygon(pen, new[] {
                            new PointF(0, -7.5f), new PointF(7.5f, 0), new PointF(0, 7.5f), new PointF(-7.5f, 0) });
                        g.FillEllipse(brush, -2.2f, -2.2f, 4.4f, 4.4f);
                        break;
                    default:         // 笔记本电脑
                        pen.Width = 1.6f;
                        using (var p = RoundRect(new RectangleF(-7.5f, -6.5f, 15, 10), 1.6f)) g.DrawPath(pen, p);
                        pen.Width = 1.9f;
                        g.DrawLine(pen, -10, 6, 10, 6);
                        break;
                }
            }
            g.Restore(st);
        }
    }

    // ===================== 桌面窗口（分层窗口：圆角 + 半透明） =====================
    class WidgetForm : Form
    {
        const int WS_EX_LAYERED = 0x80000, WS_EX_TOOLWINDOW = 0x80, WS_EX_NOACTIVATE = 0x8000000;
        const int WM_WINDOWPOSCHANGING = 0x46, WM_MOUSEACTIVATE = 0x21, WM_EXITSIZEMOVE = 0x232, WM_NCLBUTTONDOWN = 0xA1, WM_DISPLAYCHANGE = 0x7E;
        const int SWP_NOZORDER = 0x4, SWP_NOSIZE = 0x1, SWP_NOMOVE = 0x2, SWP_NOACTIVATE = 0x10;
        static readonly IntPtr HWND_BOTTOM = new IntPtr(1);

        [StructLayout(LayoutKind.Sequential)]
        struct WINDOWPOS { public IntPtr hwnd, hwndInsertAfter; public int x, y, cx, cy, flags; }
        [StructLayout(LayoutKind.Sequential)]
        struct POINT { public int x, y; public POINT(int x, int y) { this.x = x; this.y = y; } }
        [StructLayout(LayoutKind.Sequential)]
        struct SIZE { public int cx, cy; public SIZE(int cx, int cy) { this.cx = cx; this.cy = cy; } }
        [StructLayout(LayoutKind.Sequential, Pack = 1)]
        struct BLENDFUNCTION { public byte BlendOp, BlendFlags, SourceConstantAlpha, AlphaFormat; }

        [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr hWnd);
        [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
        [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr hDC);
        [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr hdc);
        [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr hDC, IntPtr hObject);
        [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr hObject);
        [DllImport("user32.dll")] static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref POINT pptDst, ref SIZE psize, IntPtr hdcSrc, ref POINT pprSrc, int crKey, ref BLENDFUNCTION pblend, int dwFlags);
        [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr hWnd, IntPtr after, int x, int y, int cx, int cy, int flags);
        [DllImport("user32.dll")] static extern bool ReleaseCapture();
        [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, IntPtr lParam);

        readonly Fetcher fetcher = new Fetcher();
        readonly System.Windows.Forms.Timer uiTimer = new System.Windows.Forms.Timer();
        System.Threading.Timer fetchTimer;
        readonly ContextMenuStrip menu = new ContextMenuStrip();
        readonly ToolStripMenuItem menuGrouped = new ToolStripMenuItem(I18n.L("展开分组排版", "Grouped Layout"));
        readonly ToolStripMenuItem menuCompact = new ToolStripMenuItem(I18n.L("紧凑嵌套双环（每家 1 环）", "Compact Layout (one ring per service)"));
        readonly string posFile = Path.Combine(Store.Dir, "windows_position.txt");
        readonly string layoutFile = Path.Combine(Store.Dir, "windows_layout.txt");
        bool compactMode = false;
        float scale = 1;
        int lastWidth = -1;

        public WidgetForm()
        {
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.Manual;
            Text = "AgentWidget";
            try { compactMode = File.ReadAllText(layoutFile).Trim() == "compact"; } catch { }
            menuGrouped.Checked = !compactMode;
            menuCompact.Checked = compactMode;
            menuGrouped.Click += delegate { SetCompact(false); };
            menuCompact.Click += delegate { SetCompact(true); };

            menu.Items.Add(I18n.L("立即刷新", "Refresh Now"), null, delegate { ThreadPool.QueueUserWorkItem(delegate { fetcher.Run(true, true); Redraw(); }); });
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(menuGrouped);
            menu.Items.Add(menuCompact);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(I18n.L("退出小组件", "Quit Agent Widget"), null, delegate { Close(); });
        }

        void SetCompact(bool compact)
        {
            compactMode = compact;
            menuGrouped.Checked = !compact;
            menuCompact.Checked = compact;
            try
            {
                Directory.CreateDirectory(Store.Dir);
                File.WriteAllText(layoutFile, compact ? "compact" : "grouped");
            }
            catch { }
            Redraw();
        }

        protected override CreateParams CreateParams
        {
            get
            {
                var cp = base.CreateParams;
                cp.ExStyle |= WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE;
                return cp;
            }
        }

        protected override void OnLoad(EventArgs e)
        {
            base.OnLoad(e);
            using (var g = CreateGraphics()) scale = g.DpiX / 96f;
            var groups = Model.BuildGroups();
            SizeF ls = Renderer.LogicalSize(groups, compactMode);
            int w = (int)Math.Ceiling(ls.Width * scale), h = (int)Math.Ceiling(ls.Height * scale);
            Rectangle wa = Screen.PrimaryScreen.WorkingArea;
            Point pos = new Point(wa.Right - w - (int)(24 * scale), wa.Top + (int)(24 * scale));   // 默认放在右上角
            try
            {
                var t = File.ReadAllText(posFile).Split(',');
                var saved = new Point(int.Parse(t[0]), int.Parse(t[1]));
                foreach (var s in Screen.AllScreens)
                    if (s.WorkingArea.Contains(saved)) { pos = saved; break; }   // 显示器拔掉了就回到默认位置
            }
            catch { }
            Bounds = new Rectangle(pos, new Size(w, h));
            lastWidth = w;
            Redraw();
            SendToBack2();

            uiTimer.Interval = 5000;   // 每 5 秒重读一次数据（倒计时、电量）
            uiTimer.Tick += delegate { Redraw(); };
            uiTimer.Start();
            // 每分钟查一次额度（各接口自己还会控制频率），在后台线程里跑，不卡界面
            fetchTimer = new System.Threading.Timer(delegate { fetcher.Run(false, false); Redraw(); }, null, 0, 60000);
        }

        void Redraw()
        {
            if (InvokeRequired)
            {
                try { BeginInvoke(new MethodInvoker(Redraw)); } catch { }
                return;
            }
            if (IsDisposed) return;
            try
            {
                using (var bmp = Renderer.Render(Model.BuildGroups(), compactMode, scale)) SetBitmap(bmp);
            }
            catch (Exception ex)
            {
                Fetcher.Log("redraw: " + ex.Message);
            }
        }

        void SetBitmap(Bitmap bmp)
        {
            int left = Left;
            if (lastWidth > 0 && lastWidth != bmp.Width) left += lastWidth - bmp.Width;   // 圆环数量变了：右边缘不动
            lastWidth = bmp.Width;
            IntPtr screenDc = GetDC(IntPtr.Zero);
            IntPtr memDc = CreateCompatibleDC(screenDc);
            IntPtr hBitmap = IntPtr.Zero, old = IntPtr.Zero;
            try
            {
                hBitmap = bmp.GetHbitmap(Color.FromArgb(0));
                old = SelectObject(memDc, hBitmap);
                var size = new SIZE(bmp.Width, bmp.Height);
                var src = new POINT(0, 0);
                var dst = new POINT(left, Top);
                var blend = new BLENDFUNCTION { BlendOp = 0, BlendFlags = 0, SourceConstantAlpha = 255, AlphaFormat = 1 };
                UpdateLayeredWindow(Handle, screenDc, ref dst, ref size, memDc, ref src, 0, ref blend, 2);
            }
            finally
            {
                ReleaseDC(IntPtr.Zero, screenDc);
                if (hBitmap != IntPtr.Zero) { SelectObject(memDc, old); DeleteObject(hBitmap); }
                DeleteDC(memDc);
            }
        }

        void SendToBack2()
        {
            SetWindowPos(Handle, HWND_BOTTOM, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        }

        void SavePosition()
        {
            try
            {
                Directory.CreateDirectory(Store.Dir);
                File.WriteAllText(posFile, Left + "," + Top);
            }
            catch { }
        }

        Point dragStartPos;
        Point clickLocal;
        Form detailPopup;

        void ShowDetailPopup(ProviderGroup grp, List<ProviderGroup> allGroups)
        {
            if (detailPopup != null && !detailPopup.IsDisposed) { detailPopup.Close(); detailPopup = null; }
            var sb = new StringBuilder();
            sb.AppendLine(grp.Name + (grp.Id == "ag3p" ? I18n.L("（Antigravity 第三方模型独立额度）", " (Antigravity's separate limit for third-party models)") : (grp.Id == "gemini" ? I18n.L("（Antigravity Gemini 独立额度）", " (Antigravity's Gemini limit)") : "")));
            sb.AppendLine("─────────────────");
            foreach (var r in grp.Rings)
            {
                string p = !string.IsNullOrEmpty(r.ValueText) ? r.ValueText : (r.Pct == null ? I18n.L("暂无数据", "No data yet") : (I18n.L("剩 ", "") + ((int)Math.Round(r.Pct.Value)) + "%"));
                if (grp.IsDevice)
                {
                    sb.AppendLine("• " + r.Label + I18n.L("：", ": ") + p);
                }
                else
                {
                    string rst = Util.FormatExactReset(r.ResetAt);
                    string cd = string.IsNullOrEmpty(r.Sub) ? "" : (I18n.L("（", (r.ResetAt ?? 0) > Util.Now() ? " (in " : " (") + r.Sub + I18n.L("）", ")"));
                    sb.AppendLine("• " + r.Label + I18n.L("：", ": ") + p);
                    sb.AppendLine(I18n.L("  重置时间：", "  Resets: ") + rst + cd);
                }
            }
            if (!grp.IsDevice)
            {
                var insProvs = Json.Get(Store.Load("insights.json"), "providers") as Dictionary<string, object>;
                var ins = (insProvs != null && insProvs.ContainsKey(grp.Id)) ? insProvs[grp.Id] : null;
                var accs = Json.Get(ins, "accounts") as List<object>;
                if (accs != null && accs.Count >= 2)
                {
                    sb.AppendLine();
                    sb.AppendLine(I18n.L("多账号明细（共 ", "Accounts (") + accs.Count + I18n.L(" 个号）：", "):"));
                    foreach (object ao in accs)
                    {
                        string al = Json.Str(Json.Get(ao, "label")) ?? "";
                        object ib = Json.Get(ao, "is_best");
                        string tag = (ib is bool && (bool)ib) ? I18n.L(" [最优]", " [best]") : "";
                        string vt = Json.Str(Json.Get(ao, "value_text"));
                        double? pp = Json.Num(Json.Get(ao, "primary_pct"));
                        string pl = Json.Str(Json.Get(ao, "primary_label")) ?? I18n.L("额度", "Quota");
                        string val = !string.IsNullOrEmpty(vt) ? vt : (pp != null ? (pl + I18n.L(" 剩 ", " ") + ((int)Math.Round(pp.Value)) + "%") : I18n.L("待同步", "Syncing"));
                        sb.AppendLine("• " + al + tag + I18n.L("：", ": ") + val);
                    }
                }
            }
            if (!grp.IsDevice)
            {
                sb.AppendLine();
                sb.AppendLine(I18n.L("省额度建议：", "Tips to save quota:"));
                var r0 = grp.Rings.Count > 0 ? grp.Rings[0] : null;
                var r1 = grp.Rings.Count > 1 ? grp.Rings[1] : null;
                if (r0 != null && r0.Pct != null && r0.Pct.Value <= 20)
                {
                    ProviderGroup best = null;
                    double bestP = -1;
                    foreach (var og in allGroups)
                    {
                        if (og.IsDevice || og.Id == grp.Id || og.Rings.Count == 0 || og.Rings[0].Pct == null) continue;
                        if (og.Rings[0].Pct.Value > bestP) { bestP = og.Rings[0].Pct.Value; best = og; }
                    }
                    if (best != null && bestP >= 50)
                        sb.AppendLine(I18n.L("• 5h 窗口告急，建议先切到余量充足的 ", "• Your 5-hour limit is almost used up. Switch to ") + best.Name + I18n.L("（剩 ", " (") + ((int)Math.Round(bestP)) + I18n.L("%）过渡。", "% left) for now."));
                    else
                        sb.AppendLine(I18n.L("• 5h 窗口告急，建议暂停大范围重构，等待重置。", "• Your 5-hour limit is almost used up. Pause big refactors until it resets."));
                }
                if (r1 != null && r1.Pct != null && r1.Pct.Value <= 30 && r1.ResetAt != null && r1.ResetAt.Value > Util.Now() + 86400)
                {
                    double days = Math.Max(1.0, (r1.ResetAt.Value - Util.Now()) / 86400.0);
                    sb.AppendLine(I18n.L("• 周额度偏紧，建议接下来每天控制在 ", "• Your weekly limit is getting tight. Try to stay under ") + Math.Max(1, (int)Math.Round(r1.Pct.Value / days)) + I18n.L("% 以内。", "% a day."));
                }
                if (grp.Id == "ag3p")
                    sb.AppendLine(I18n.L("• Antigravity 的 Claude/GPT 和 Gemini 额度分开算：简单改代码切回 Gemini，复杂任务再用 Claude/GPT。", "• Antigravity counts Claude/GPT and Gemini separately: use Gemini for simple code changes and Claude/GPT for complex tasks."));
                else if (grp.Id == "claude")
                    sb.AppendLine(I18n.L("• 换子任务时用 /compact 或新开会话，常规改动切 Sonnet，能明显省额度。", "• Use /compact or a new session when you switch tasks, and Sonnet for routine changes. It saves a lot."));
                else if (grp.Id == "gemini")
                    sb.AppendLine(I18n.L("• 对话变长时及时新开窗口，简单任务切 Medium/Flash 档位更省额。", "• Start a new conversation when one gets long, and use Medium/Flash for simple tasks."));
                else
                    sb.AppendLine(I18n.L("• 提问时直接给出文件路径和验收命令，减少反复搜索消耗。", "• Give exact file paths and a command to check the result, so it doesn't search over and over."));
            }

            var f = new Form();
            f.FormBorderStyle = FormBorderStyle.None;
            f.ShowInTaskbar = false;
            f.StartPosition = FormStartPosition.Manual;
            f.TopMost = true;
            f.BackColor = Color.FromArgb(30, 30, 34);
            f.Padding = new Padding(14);
            var lbl = new Label();
            lbl.AutoSize = true;
            lbl.MaximumSize = new Size((int)(310 * scale), 0);
            lbl.ForeColor = Color.White;
            lbl.Font = new Font("Microsoft YaHei UI", 9.5f);
            lbl.Text = sb.ToString().TrimEnd();
            f.Controls.Add(lbl);
            f.ClientSize = new Size(lbl.PreferredWidth + 28, lbl.PreferredHeight + 28);

            Rectangle wa = Screen.FromControl(this).WorkingArea;
            int px = Math.Max(wa.Left + 8, Math.Min(wa.Right - f.Width - 8, Left + clickLocal.X - f.Width / 2));
            int py = Bottom + 8;
            if (py + f.Height > wa.Bottom - 8) py = Math.Max(wa.Top + 8, Top - f.Height - 8);
            f.Location = new Point(px, py);
            f.Deactivate += delegate { f.Close(); };
            lbl.Click += delegate { f.Close(); };
            f.Click += delegate { f.Close(); };
            detailPopup = f;
            f.Show();
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button == MouseButtons.Left)
            {
                dragStartPos = Location;
                clickLocal = e.Location;
                ReleaseCapture();
                SendMessage(Handle, WM_NCLBUTTONDOWN, new IntPtr(2), IntPtr.Zero);
                if (Math.Abs(Location.X - dragStartPos.X) <= 3 && Math.Abs(Location.Y - dragStartPos.Y) <= 3)
                {
                    foreach (var kv in Renderer.HitBoxes)
                    {
                        if (kv.Key.Contains(clickLocal.X, clickLocal.Y))
                        {
                            ShowDetailPopup(kv.Value, Model.BuildGroups());
                            ThreadPool.QueueUserWorkItem(delegate { fetcher.Run(false, true); Redraw(); });
                            break;
                        }
                    }
                }
            }
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            if (e.Button == MouseButtons.Right) menu.Show(Cursor.Position);
        }

        protected override void WndProc(ref Message m)
        {
            switch (m.Msg)
            {
                case WM_WINDOWPOSCHANGING:
                    // 永远待在最底层：在桌面图标之上、其他窗口之下
                    var wp = (WINDOWPOS)Marshal.PtrToStructure(m.LParam, typeof(WINDOWPOS));
                    wp.hwndInsertAfter = HWND_BOTTOM;
                    wp.flags &= ~SWP_NOZORDER;
                    Marshal.StructureToPtr(wp, m.LParam, true);
                    break;
                case WM_MOUSEACTIVATE:
                    m.Result = new IntPtr(3);   // MA_NOACTIVATE：点它不会跑到最前面
                    return;
                case WM_EXITSIZEMOVE:
                    SavePosition();
                    break;
                case WM_DISPLAYCHANGE:
                    BeginInvoke(new MethodInvoker(Redraw));
                    break;
            }
            base.WndProc(ref m);
        }

        protected override void OnFormClosed(FormClosedEventArgs e)
        {
            uiTimer.Stop();
            if (fetchTimer != null) fetchTimer.Dispose();
            base.OnFormClosed(e);
        }
    }

    static class Program
    {
        [DllImport("user32.dll")] static extern bool SetProcessDPIAware();

        static Dictionary<string, object> Win(double used, double resetsAt)
        {
            var d = new Dictionary<string, object>();
            d["used_percentage"] = used;
            d["resets_at"] = resetsAt;
            return d;
        }

        static Dictionary<string, object> Bucket(double remaining, double resetEpoch)
        {
            var d = new Dictionary<string, object>();
            d["remaining_fraction"] = remaining;
            d["reset_epoch"] = resetEpoch;
            return d;
        }

        // 写入的格式和真实数据一样，只是 source 标成 demo，方便以后识别、删除
        static void WriteDemo()
        {
            double now = Util.Now();
            var c = new Dictionary<string, object>();
            c["updated"] = now; c["source"] = "demo"; c["model"] = "demo";
            c["five_hour"] = Win(22, now + 3 * 3600 + 40 * 60);
            c["seven_day"] = Win(82, now + 3 * 86400 + 10 * 3600);
            Store.Save("claude.json", c);

            var q = new Dictionary<string, object>();
            q["gemini-5h"] = Bucket(1.0, now + 4 * 3600 + 59 * 60);
            q["gemini-weekly"] = Bucket(0.58, now + 2 * 86400 + 4 * 3600);
            var g = new Dictionary<string, object>();
            g["updated"] = now; g["source"] = "demo"; g["model"] = "demo"; g["quota"] = q;
            Store.Save("gemini.json", g);

            var x = new Dictionary<string, object>();
            x["updated"] = now; x["source"] = "demo"; x["plan"] = "demo";
            x["five_hour"] = Win(35, now + 2 * 3600 + 10 * 60);
            x["weekly"] = Win(88, now + 2 * 86400 + 23 * 3600);
            Store.Save("codex.json", x);
        }

        [STAThread]
        static void Main(string[] args)
        {
            // 开发用：把界面画成图片看效果。AgentWidget.exe --render out.png [demo] [compact|grouped]
            if (args.Length >= 2 && args[0] == "--render")
            {
                bool useDemo = args.Any(a => a == "demo");
                bool useCompact = args.Any(a => a == "compact");
                var groups = useDemo ? Model.DemoGroups() : Model.BuildGroups();
                using (var bmp = Renderer.Render(groups, useCompact, 2)) bmp.Save(args[1], ImageFormat.Png);
                return;
            }
            // 演示数据：AgentWidget.exe --demo 写入三家的假额度（拍视频、没装 agent 时看效果）；--clear-demo 删除
            if (args.Length >= 1 && args[0] == "--demo")
            {
                WriteDemo();
                return;
            }
            if (args.Length >= 1 && args[0] == "--clear-demo")
            {
                foreach (string f in new[] { "claude.json", "gemini.json", "codex.json" })
                    if (Json.Str(Json.Get(Store.Load(f), "source")) == "demo")
                        try { File.Delete(Path.Combine(Store.Dir, f)); } catch { }
                return;
            }
            // 排查问题：AgentWidget.exe --debug，查一次额度，把过程写进 .agent-widget\debug.log 并打开
            if (args.Length >= 1 && args[0] == "--debug")
            {
                Fetcher.Debug = true;
                try { File.Delete(Fetcher.LogPath); } catch { }
                Fetcher.Log(I18n.L("Agent 额度小组件 · 调试日志（不含登录令牌）", "Agent Widget · debug log (no sign-in tokens)"));
                new Fetcher().Run(true, true);
                Fetcher.Log(I18n.L("完成。数据文件在 ", "Done. Data files are in ") + Store.Dir);
                try { Process.Start("notepad.exe", "\"" + Fetcher.LogPath + "\""); } catch { }
                return;
            }

            // Claude Code 插件送额度来：AgentWidget.exe --claude-mod，数据从标准输入进来，存好就退出
            if (args.Length >= 1 && args[0] == "--claude-mod")
            {
                try { ClaudeQuota.Receive(new StreamReader(Console.OpenStandardInput(), Encoding.UTF8)); }
                catch (Exception e)
                {
                    Console.Error.WriteLine(e.GetType().Name + ": " + e.Message);   // 插件会写进 Claude Code 的调试日志
                    Environment.ExitCode = 1;
                }
                return;
            }

            bool created;
            using (var mutex = new Mutex(true, "Local\\AgentWidget.Kai", out created))
            {
                if (!created) return;   // 已经在运行了
                try { SetProcessDPIAware(); } catch { }
                Application.EnableVisualStyles();
                Application.Run(new WidgetForm());
            }
        }
    }
}
