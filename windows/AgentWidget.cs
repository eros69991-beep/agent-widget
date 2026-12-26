// Agent 额度小组件 · Windows 版
// 把 Claude / Gemini（Antigravity）/ ChatGPT（Codex）的剩余额度画成苹果电量风格的圆环，贴在桌面上。
//
// 和同一个文件夹里的其他 .cs 文件一起，用 Windows 自带的 .NET Framework 4 编译器（csc.exe）编译，不需要装 Visual Studio 或 Python。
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
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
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
                    ErrorLog.Error("claude-mod", e);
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
