package com.agentwidget.app;

/** 算一个额度窗口（5 小时、一周、一个月）还剩多少。只做计算，不用 Android 的东西，这样在电脑上就能测。
 *  四个端的规则一样，测试都读 tests/quota_window_cases.tsv。 */
public final class QuotaWindow {
    /** 过了重置时间后，等新数字的时间（秒）。电脑平时 15 分钟查一次 Claude，留一倍 */
    private static final double RESET_GRACE = 30 * 60;

    private QuotaWindow() {}

    /** 还剩百分之几；null 是不知道，界面显示"—"。时间都是 Unix 秒，updated 是最近一次查到数据的时间。 */
    public static Double remaining(double used, Double resetAt, Double updated, double now) {
        if (resetAt == null || now <= resetAt) return Math.max(0.0, Math.min(100.0, 100.0 - used));
        // 重置之后查到过，只是没给这个窗口的新数字：说明还没开始用，是满的
        if (updated != null && updated > resetAt) return 100.0;
        // 重置之后一直没查到，时间短就先当作满的，时间长了就不能再猜
        if (now - resetAt <= RESET_GRACE) return 100.0;
        return null;
    }

    /** 数字是不是重置之前查到的：重置过了，之后又没再查到。这时旧的剩余、积分、次数都不能再用。 */
    public static boolean isFromBeforeReset(Double resetAt, Double updated, double now) {
        return resetAt != null && now > resetAt && (updated == null || updated <= resetAt);
    }

    /** 有的服务直接给"还剩多少"。重置之后查到过，数字就是真的，照原样用（情况表 tests/quota_left_cases.tsv）。 */
    public static Double left(double left, Double resetAt, Double updated, double now) {
        if (!isFromBeforeReset(resetAt, updated, now)) return left;
        if (now - resetAt <= RESET_GRACE) return 100.0;
        return null;
    }
}
