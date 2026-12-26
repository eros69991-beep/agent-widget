// 算一个额度窗口（5 小时、一周、一个月）还剩多少。只做计算。
// 四个端的规则一样，测试都读 tests/quota_window_cases.tsv。

using System;

namespace AgentWidget
{
    static class QuotaWindow
    {
        // 过了重置时间后，等新数字的时间。Claude 平时 15 分钟查一次，留一倍，一次没查到也不会马上变成“—”
        const double ResetGrace = 30 * 60;

        // 还剩百分之几；null 是不知道，界面显示“—”。时间都是 Unix 秒，updated 是最近一次查到数据的时间
        public static double? Remaining(double used, double? resetAt, double? updated, double now)
        {
            if (resetAt == null || now <= resetAt.Value) return Math.Max(0, Math.Min(100, 100 - used));
            // 重置之后查到过，只是没给这个窗口的新数字：说明还没开始用，是满的
            if (updated != null && updated.Value > resetAt.Value) return 100;
            // 重置之后一直没查到，时间短就先当作满的，时间长了就不能再猜
            return now - resetAt.Value <= ResetGrace ? 100 : (double?)null;
        }

        // 数字是不是重置之前查到的：重置过了，之后又没再查到。这时旧的剩余、积分、次数都不能再用
        public static bool IsFromBeforeReset(double? resetAt, double? updated, double now)
        {
            return resetAt != null && now > resetAt.Value && (updated ?? 0) <= resetAt.Value;
        }

        // 有的服务直接给“还剩多少”。重置之后查到过，数字就是真的，照原样用（情况表 tests/quota_left_cases.tsv）
        public static double? Left(double left, double? resetAt, double? updated, double now)
        {
            if (!IsFromBeforeReset(resetAt, updated, now)) return left;
            return now - resetAt.Value <= ResetGrace ? 100 : (double?)null;
        }
    }
}
