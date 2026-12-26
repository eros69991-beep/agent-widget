// 数据文件、系统里存的 Codex 登录，和几处共用的小工具。

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

namespace AgentWidget
{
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
            catch (FormatException) { ErrorLog.Problem(name, "unreadable file"); }   // 文件坏了
            catch { }   // 没有这个文件，或者正好在写，下次再读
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
                try { File.Copy(tmp, path, true); }
                finally { File.Delete(tmp); }   // 写不进去也别留下临时文件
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
            catch (Exception e) { ErrorLog.Error("icloud", e); }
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
                    catch { }   // 还没同步过，或者旧的坏了，重新写一份
                    WriteAtomic(target, Json.Stringify(combined, false));
                }
                catch (Exception e) { ErrorLog.Error("icloud", e); }   // 手机收不到新数字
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
}
