// 决定现在该不该查 Claude 的额度接口。只做判断和记账，不联网、不读写文件。
// 规则和 Mac 的 scripts/claude_schedule.py 一样，改一边要改另一边。
//
// 接口每小时大约只让查 28 到 30 次，超了会一直返回 429，所以平时少查，用户点开时才马上查。

using System;
using System.Collections.Generic;

namespace AgentWidget
{
    class ClaudeSchedule
    {
        public const double Fresh = 60;            // 1 分钟内的数字算新的，点开也不用再查
        public const double Idle = 900;            // 没人点开时，15 分钟查一次
        public const double Hour = 3600;
        public const int MaxPerHour = 20;          // 比接口的上限低一截，给用户同时开着的其他工具留余量
        public const double LimitedFirst = 600;    // 第一次 429 等 10 分钟，再被拒就翻倍
        public const double LimitedMax = 3600;

        readonly List<double> asks = new List<double>();   // 最近一小时查过的时间
        double limitedUntil;
        int limitedCount;

        // updated 是 claude.json 上次更新的时间（不管谁更新的）；opened 是用户刚点开详情或点了刷新
        public bool ShouldAsk(double? updated, double now, bool opened)
        {
            // 电脑时间被往回调过的话，记在“未来”的不算
            asks.RemoveAll(t => now - t < 0 || now - t >= Hour);
            if (IsLimited(now) || asks.Count >= MaxPerHour) return false;
            double sinceAsk = asks.Count > 0 ? now - asks[asks.Count - 1] : Hour;
            if (sinceAsk < Fresh) return false;
            double age = now - (updated ?? 0);
            bool isFresh = age >= 0 && age < Fresh;
            return sinceAsk >= Idle || (opened && !isFresh);
        }

        public void RecordAsk(double now)
        {
            asks.Add(now);
        }

        // 根本没连上（比如刚唤醒、网还没好）就不算次数，下一分钟再试，不用等 Idle
        public void ForgetAsk()
        {
            if (asks.Count > 0) asks.RemoveAt(asks.Count - 1);
        }

        public bool IsLimited(double now)
        {
            // 等待不会超过 LimitedMax，更久说明电脑时间被改过，不算
            double wait = limitedUntil - now;
            return wait > 0 && wait <= LimitedMax;
        }

        public void RecordLimited(double now)
        {
            limitedCount++;
            limitedUntil = now + Math.Min(LimitedFirst * Math.Pow(2, limitedCount - 1), LimitedMax);
        }

        public void RecordAnswered()
        {
            limitedCount = 0;
            limitedUntil = 0;
        }
    }
}
