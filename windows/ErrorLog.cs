// 出错时往 .agent-widget\errors.log 记一行：时间、哪一家、什么问题。Mac 上的格式和规则一样，在 scripts/common.py。
// debug.log 是用户排查问题时才写的详细过程（Fetcher.Log），这份平时就写，所以只记类型和状态码，不带令牌、账号和网址。

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

namespace AgentWidget
{
    static class ErrorLog
    {
        public const string Unreadable = "unreadable reply";   // 查到了，但返回的内容看不懂，多半是对方改了格式
        const string TimeFormat = "yyyy-MM-dd HH:mm:ss";
        const int MaxLines = 200;

        static readonly string LogPath = Path.Combine(Store.Dir, "errors.log");
        static readonly object gate = new object();   // 界面和查额度在两个线程里

        // 同一个问题只留一行，时间换成最近一次：每分钟查一次，每次都加一行的话，别的问题很快就被挤掉了
        public static void Problem(string who, string what)
        {
            string problem = " " + who + " " + what;
            lock (gate)
            {
                try
                {
                    var lines = new List<string>();
                    if (File.Exists(LogPath)) lines.AddRange(File.ReadAllLines(LogPath, Encoding.UTF8));
                    lines.RemoveAll(line => line.Length >= TimeFormat.Length && line.Substring(TimeFormat.Length) == problem);
                    lines.Add(DateTime.Now.ToString(TimeFormat, CultureInfo.InvariantCulture) + problem);
                    if (lines.Count > MaxLines) lines.RemoveRange(0, lines.Count - MaxLines);
                    Directory.CreateDirectory(Store.Dir);
                    Store.WriteAtomic(LogPath, string.Join("\n", lines.ToArray()) + "\n");
                }
                catch { }   // 连日志都写不了（比如磁盘满了），不能再连累小组件
            }
        }

        // 只记类型：错误内容里可能有网址、账号和文件夹名
        public static void Error(string who, Exception e)
        {
            Problem(who, e.GetType().Name);
        }
    }
}
