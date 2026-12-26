// 把 Claude 的额度存进 claude.json。数字有两个来源：接口（AgentWidget.cs 的 FetchClaude），
// 和 Claude Code 插件（claude-mod/，每轮回复后启动一次 AgentWidget.exe --claude-mod）。

using System.Collections.Generic;
using System.IO;

namespace AgentWidget
{
    static class ClaudeQuota
    {
        const string FileName = "claude.json";

        public static double? Updated()
        {
            return Json.Num(Json.Get(Store.Load(FileName), "updated"));
        }

        // five、seven 是 { used_percentage, resets_at }；这次没给的那个留着上一次的值
        public static void Save(string source, object five, object seven)
        {
            var old = Store.Load(FileName);
            var o = new Dictionary<string, object>();
            o["updated"] = Util.Now();
            o["source"] = source;
            o["model"] = Json.Get(old, "model");
            o["five_hour"] = five ?? Json.Get(old, "five_hour");
            o["seven_day"] = seven ?? Json.Get(old, "seven_day");
            Store.Save(FileName, o);
        }

        // 收插件送来的 {"rate_limits": {"five_hour": {...}, "seven_day": {...}}}。没有能用的数字就返回 false，不动文件
        public static bool Receive(TextReader input)
        {
            object limits = Json.Get(Json.Parse(input.ReadToEnd()), "rate_limits");
            object five = Window(Json.Get(limits, "five_hour")), seven = Window(Json.Get(limits, "seven_day"));
            if (five == null && seven == null) return false;
            Save("mod", five, seven);
            return true;
        }

        static object Window(object w)
        {
            return Json.Num(Json.Get(w, "used_percentage")) == null ? null : w;
        }
    }
}
