package com.agentwidget.app;

import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.os.BatteryManager;
import org.json.JSONObject;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Iterator;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;

public class DataStore {
    private static final String PREF = "agent_widget_prefs";
    private static final String KEY_LAYOUT = "layout";          // grouped | compact
    private static final String KEY_SYNC_URL = "sync_url";
    private static final String KEY_SYNC_JSON = "sync_json";
    private static final String KEY_PHONE_JSON = "phone_json";
    private static final String KEY_CODEX_TOKEN = "codex_token";
    private static final String KEY_CODEX_ACC = "codex_account";
    private static final String KEY_CLAUDE_ON = "claude_on";
    private static final String KEY_SHOW_CSV = "show_csv";      // 空=自动
    private static final String KEY_DEMO = "demo_mode";

    public static final int COLOR_CLAY = Color.rgb(217, 119, 87);
    public static final int COLOR_BLUE = Color.rgb(76, 141, 246);
    public static final int COLOR_PURPLE = Color.rgb(158, 115, 250);
    public static final int COLOR_SILVER = Color.rgb(220, 224, 234);
    public static final int COLOR_MUSE = Color.rgb(56, 199, 191);
    public static final int COLOR_CURSOR = Color.rgb(143, 184, 255);
    public static final int COLOR_WINDSURF = Color.rgb(20, 204, 184);
    public static final int COLOR_TRAE = Color.rgb(252, 87, 112);
    public static final int COLOR_GROK = Color.rgb(242, 158, 64);
    public static final int COLOR_KIMI = Color.rgb(64, 184, 255);
    public static final int COLOR_MINIMAX = Color.rgb(250, 107, 133);
    public static final int COLOR_GLM = Color.rgb(92, 128, 250);
    public static final int COLOR_DEEPSEEK = Color.rgb(77, 158, 250);
    public static final int COLOR_SILICON = Color.rgb(148, 112, 250);
    public static final int COLOR_WORKBUDDY = Color.rgb(31, 199, 143);
    public static final int COLOR_COPILOT = Color.rgb(115, 219, 173);
    public static final int COLOR_OPENROUTER = Color.rgb(245, 173, 61);
    public static final int COLOR_GREEN = Color.rgb(48, 209, 88);
    public static final int COLOR_RED = Color.rgb(255, 69, 58);

    public static class RingItem {
        public final String id;
        public final String label;
        public final String icon;
        public final Double pct;      // null 表示 —
        public final Double resetAt;  // 精确重置时间戳
        public final int color;
        public final String sub;
        public final String valueText;

        public RingItem(String id, String label, String icon, Double pct, int color, String sub, Double resetAt) {
            this(id, label, icon, pct, color, sub, resetAt, null);
        }

        public RingItem(String id, String label, String icon, Double pct, int color, String sub, Double resetAt, String valueText) {
            this.id = id;
            this.label = label;
            this.icon = icon;
            this.pct = pct;
            this.color = color;
            this.sub = sub == null ? "" : sub;
            this.resetAt = resetAt;
            this.valueText = valueText;
        }
    }

    public static class ProviderGroup {
        public final String id;
        public final String name;
        public final String icon;
        public final int color;
        public final boolean isDevice;
        public int accountCount;
        public List<RingItem> rings;

        public ProviderGroup(String id, String name, String icon, int color, boolean isDevice, List<RingItem> rings) {
            this.id = id;
            this.name = name;
            this.icon = icon;
            this.color = color;
            this.isDevice = isDevice;
            this.rings = rings;
            this.accountCount = 1;
        }
    }

    private static SharedPreferences sp(Context ctx) {
        return ctx.getApplicationContext().getSharedPreferences(PREF, Context.MODE_PRIVATE);
    }

    public static boolean isCompact(Context ctx) {
        return "compact".equals(sp(ctx).getString(KEY_LAYOUT, "grouped"));
    }

    public static void setCompact(Context ctx, boolean compact) {
        sp(ctx).edit().putString(KEY_LAYOUT, compact ? "compact" : "grouped").apply();
    }

    public static String getSyncUrl(Context ctx) {
        return sp(ctx).getString(KEY_SYNC_URL, "");
    }

    public static void setSyncUrl(Context ctx, String url) {
        sp(ctx).edit().putString(KEY_SYNC_URL, url == null ? "" : url.trim()).apply();
    }

    public static boolean isDemoMode(Context ctx) {
        return sp(ctx).getBoolean(KEY_DEMO, false);
    }

    public static void setDemoMode(Context ctx, boolean demo) {
        sp(ctx).edit().putBoolean(KEY_DEMO, demo).apply();
    }

    public static String getShowCsv(Context ctx) {
        return sp(ctx).getString(KEY_SHOW_CSV, "");
    }

    public static void setShowCsv(Context ctx, String csv) {
        sp(ctx).edit().putString(KEY_SHOW_CSV, csv == null ? "" : csv.trim()).apply();
    }

    public static String getCodexToken(Context ctx) {
        return sp(ctx).getString(KEY_CODEX_TOKEN, "");
    }

    public static String getCodexAccount(Context ctx) {
        return sp(ctx).getString(KEY_CODEX_ACC, "");
    }

    public static void saveCodexAuth(Context ctx, String token, String account) {
        sp(ctx).edit()
                .putString(KEY_CODEX_TOKEN, token == null ? "" : token)
                .putString(KEY_CODEX_ACC, account == null ? "" : account)
                .apply();
    }

    public static boolean isClaudeOn(Context ctx) {
        return sp(ctx).getBoolean(KEY_CLAUDE_ON, false);
    }

    public static void setClaudeOn(Context ctx, boolean on) {
        sp(ctx).edit().putBoolean(KEY_CLAUDE_ON, on).apply();
    }

    public static void clearDirectAuth(Context ctx) {
        sp(ctx).edit()
                .remove(KEY_CODEX_TOKEN)
                .remove(KEY_CODEX_ACC)
                .remove(KEY_CLAUDE_ON)
                .remove(KEY_PHONE_JSON)
                .apply();
    }

    public static void saveSyncJson(Context ctx, String json) {
        sp(ctx).edit().putString(KEY_SYNC_JSON, json).apply();
    }

    public static JSONObject loadPhoneJson(Context ctx) {
        try {
            String raw = sp(ctx).getString(KEY_PHONE_JSON, "{}");
            return new JSONObject(raw == null || raw.isEmpty() ? "{}" : raw);
        } catch (Exception e) {
            return new JSONObject();
        }
    }

    public static void savePhoneProvider(Context ctx, String provider, JSONObject payload) {
        try {
            JSONObject root = loadPhoneJson(ctx);
            root.put(provider, payload);
            sp(ctx).edit().putString(KEY_PHONE_JSON, root.toString()).apply();
        } catch (Exception ignored) {}
    }

    public static JSONObject loadMergedData(Context ctx) {
        JSONObject merged = new JSONObject();
        try {
            String syncRaw = sp(ctx).getString(KEY_SYNC_JSON, "{}");
            if (syncRaw != null && !syncRaw.isEmpty()) merged = new JSONObject(syncRaw);
        } catch (Exception ignored) {}

        JSONObject phone = loadPhoneJson(ctx);
        String[] keys = new String[]{"claude", "codex", "gemini"};
        for (String k : keys) {
            JSONObject p = phone.optJSONObject(k);
            JSONObject c = merged.optJSONObject(k);
            if (p != null && p.length() > 0) {
                double pUpd = p.optDouble("updated", 0);
                double cUpd = c != null ? c.optDouble("updated", 0) : 0;
                if (c == null || c.length() == 0 || pUpd > cUpd) {
                    try { merged.put(k, p); } catch (Exception ignored) {}
                }
            }
        }
        return merged;
    }

    public static String countdown(Double epochSec) {
        if (epochSec == null) return "";
        long s = (long) Math.floor(epochSec - (System.currentTimeMillis() / 1000.0));
        if (s <= 0) return I18n.t("已重置", "Reset");
        long h = s / 3600;
        long m = (s % 3600) / 60;
        if (h >= 24) return (h / 24) + I18n.t("天", "d ") + (h % 24) + I18n.t("时后", "h");
        if (h > 0) return h + I18n.t("时", "h ") + m + I18n.t("分后", "m");
        return m + I18n.t("分后", "m");
    }

    private static String updatedAgo(Double epochSec) {
        if (epochSec == null) return "";
        long m = (long) (Math.max(0.0, System.currentTimeMillis() / 1000.0 - epochSec) / 60);
        if (m >= 48 * 60) return I18n.t((m / 1440) + "天前更新", (m / 1440) + "d ago");
        if (m >= 60) return I18n.t((m / 60) + "小时前更新", (m / 60) + "h ago");
        return I18n.t(m + "分钟前更新", m + "m ago");
    }

    public static String formatExactReset(Double epochSec) {
        if (epochSec == null) return I18n.t("暂无重置时间", "No reset time yet");
        long ms = (long) (epochSec * 1000.0);
        if (ms <= System.currentTimeMillis()) return I18n.t("已重置", "Reset");
        java.util.Calendar target = java.util.Calendar.getInstance();
        target.setTimeInMillis(ms);
        java.util.Calendar today = java.util.Calendar.getInstance();
        SimpleDateFormat hm = new SimpleDateFormat("HH:mm", Locale.CHINA);
        if (target.get(java.util.Calendar.YEAR) == today.get(java.util.Calendar.YEAR)
                && target.get(java.util.Calendar.DAY_OF_YEAR) == today.get(java.util.Calendar.DAY_OF_YEAR)) {
            return I18n.t("今天 ", "Today ") + hm.format(target.getTime());
        }
        today.add(java.util.Calendar.DAY_OF_YEAR, 1);
        if (target.get(java.util.Calendar.YEAR) == today.get(java.util.Calendar.YEAR)
                && target.get(java.util.Calendar.DAY_OF_YEAR) == today.get(java.util.Calendar.DAY_OF_YEAR)) {
            return I18n.t("明天 ", "Tomorrow ") + hm.format(target.getTime());
        }
        SimpleDateFormat md = new SimpleDateFormat(I18n.t("M月d日 HH:mm", "MMM d, HH:mm"), I18n.ZH ? Locale.CHINA : Locale.US);
        return md.format(target.getTime());
    }

    public static Double parseIsoEpoch(String s) {
        if (s == null || s.isEmpty()) return null;
        try {
            String clean = s.replace("Z", "+00:00");
            int dot = clean.indexOf('.');
            if (dot > 0) {
                int tz = Math.max(clean.indexOf('+', dot), clean.indexOf('-', dot));
                if (tz > dot) {
                    String frac = clean.substring(dot + 1, tz);
                    if (frac.length() > 3) frac = frac.substring(0, 3);
                    while (frac.length() < 3) frac += "0";
                    clean = clean.substring(0, dot + 1) + frac + clean.substring(tz);
                }
            }
            String[] fmts = new String[]{
                    "yyyy-MM-dd'T'HH:mm:ss.SSSXXX",
                    "yyyy-MM-dd'T'HH:mm:ssXXX"
            };
            for (String f : fmts) {
                try {
                    SimpleDateFormat sdf = new SimpleDateFormat(f, Locale.US);
                    sdf.setTimeZone(TimeZone.getTimeZone("UTC"));
                    return sdf.parse(clean).getTime() / 1000.0;
                } catch (Exception ignored) {}
            }
        } catch (Exception ignored) {}
        return null;
    }

    /** 一个窗口的圆环：太久没查到新数字时，百分比是 null，下面的小字写多久前更新的。data 是这一家的数据，里面有更新时间 */
    private static RingItem buildWindowRing(String id, String label, String icon, int color, double used, Double reset, JSONObject data) {
        Double updated = updatedOf(data);
        Double pct = QuotaWindow.remaining(used, reset, updated, System.currentTimeMillis() / 1000.0);
        return new RingItem(id, label, icon, pct, color, pct == null ? updatedAgo(updated) : countdown(reset), reset);
    }

    /** 最近一次查到数据的时间，没有就是 null */
    private static Double updatedOf(JSONObject data) {
        return data != null && data.has("updated") && !data.isNull("updated") ? (Double) data.optDouble("updated") : null;
    }

    /** 有的服务直接给"还剩多少"。重置之前的旧数字不能用，text（积分、次数）也一样 */
    private static RingItem buildLeftRing(String id, String label, String icon, int color, Double left, Double reset, Double updated, String text) {
        double now = System.currentTimeMillis() / 1000.0;
        Double pct = left == null ? null : QuotaWindow.left(left, reset, updated, now);
        String sub = left != null && pct == null ? updatedAgo(updated) : countdown(reset);
        return new RingItem(id, label, icon, pct, color, sub, reset, QuotaWindow.isFromBeforeReset(reset, updated, now) ? null : text);
    }

    private static RingItem buildClaudeRing(JSONObject c, String key, String label) {
        if (c == null) return new RingItem("c-" + key, label, "claude", null, COLOR_CLAY, "", null);
        JSONObject w = c.optJSONObject(key);
        if (w == null || !w.has("used_percentage") || w.isNull("used_percentage")) {
            return new RingItem("c-" + key, label, "claude", null, COLOR_CLAY, "", null);
        }
        double used = w.optDouble("used_percentage", Double.NaN);
        if (Double.isNaN(used)) return new RingItem("c-" + key, label, "claude", null, COLOR_CLAY, "", null);
        Double reset = w.has("resets_at") && !w.isNull("resets_at") ? w.optDouble("resets_at") : null;
        return buildWindowRing("c-" + key, label, "claude", COLOR_CLAY, used, reset, c);
    }

    private static RingItem buildCodexRing(JSONObject x, String key, String label) {
        if (x == null) return null;
        JSONObject w = x.optJSONObject(key);
        if (w == null || !w.has("used_percentage") || w.isNull("used_percentage")) return null;
        double used = w.optDouble("used_percentage", Double.NaN);
        if (Double.isNaN(used)) return null;
        Double reset = w.has("resets_at") && !w.isNull("resets_at") ? w.optDouble("resets_at") : null;
        return buildWindowRing("x-" + key, label, "codex", COLOR_SILVER, used, reset, x);
    }

    private static RingItem buildAgBucketRing(JSONObject g, String prefix, String[] match, String label, String id, String icon, int color) {
        if (g == null) return null;
        JSONObject q = g.optJSONObject("quota");
        if (q == null) return null;
        Double updated = updatedOf(g);
        List<String> keys = new ArrayList<>();
        Iterator<String> it = q.keys();
        while (it.hasNext()) keys.add(it.next());
        Collections.sort(keys);

        String hit = null;
        for (String k : keys) {
            String low = k.toLowerCase(Locale.US);
            if (!low.contains(prefix)) continue;
            for (String m : match) {
                if (low.contains(m)) { hit = k; break; }
            }
            if (hit != null) break;
        }
        if (hit == null) return null;
        JSONObject b = q.optJSONObject(hit);
        if (b == null) return null;

        Double pct = (b.has("remaining_fraction") && !b.isNull("remaining_fraction"))
                ? b.optDouble("remaining_fraction") * 100.0 : null;
        Double reset = null;
        if (b.has("reset_epoch") && !b.isNull("reset_epoch")) {
            reset = b.optDouble("reset_epoch");
        } else if (b.has("reset_time") && !b.isNull("reset_time")) {
            reset = parseIsoEpoch(b.optString("reset_time"));
        } else if (b.has("reset_in_seconds") && !b.isNull("reset_in_seconds")) {
            reset = (updated == null ? 0.0 : updated) + b.optDouble("reset_in_seconds");
        }
        // 重置之后查到过：数字是真的，只是没给新的重置时间
        double now = System.currentTimeMillis() / 1000.0;
        if (reset != null && now > reset && (pct == null || !QuotaWindow.isFromBeforeReset(reset, updated, now))) reset = null;
        return buildLeftRing(id, label, icon, color, pct, reset, updated, null);
    }

    private static ProviderGroup buildBatteryGroup(Context ctx) {
        double pct = 80.0;
        boolean charging = false;
        try {
            Intent bi = ctx.registerReceiver(null, new IntentFilter(Intent.ACTION_BATTERY_CHANGED));
            if (bi != null) {
                int level = bi.getIntExtra(BatteryManager.EXTRA_LEVEL, -1);
                int scale = bi.getIntExtra(BatteryManager.EXTRA_SCALE, 100);
                int status = bi.getIntExtra(BatteryManager.EXTRA_STATUS, -1);
                if (level >= 0 && scale > 0) pct = (level * 100.0) / scale;
                charging = (status == BatteryManager.BATTERY_STATUS_CHARGING || status == BatteryManager.BATTERY_STATUS_FULL);
            }
        } catch (Exception ignored) {}
        String icon = charging ? "bolt" : "phone";
        RingItem r = new RingItem("phone", charging ? I18n.t("充电中", "Charging") : I18n.t("电量", "Battery"), icon, pct, COLOR_GREEN, "", null);
        return new ProviderGroup("phone", I18n.t("手机", "Phone"), icon, COLOR_GREEN, true, Collections.singletonList(r));
    }

    public static List<ProviderGroup> buildGroups(Context ctx) {
        if (isDemoMode(ctx)) return buildDemoGroups(ctx);

        JSONObject data = loadMergedData(ctx);
        JSONObject c = data.optJSONObject("claude");
        JSONObject g = data.optJSONObject("gemini");
        JSONObject x = data.optJSONObject("codex");

        List<RingItem> claudeRings = new ArrayList<>();
        claudeRings.add(buildClaudeRing(c, "five_hour", "5h"));
        claudeRings.add(buildClaudeRing(c, "seven_day", I18n.t("7天", "7d")));

        RingItem g5 = buildAgBucketRing(g, "gemini", new String[]{"5h", "five"}, "5h", "g-5h", "gemini", COLOR_BLUE);
        RingItem gw = buildAgBucketRing(g, "gemini", new String[]{"week", "7d"}, I18n.t("周", "Week"), "g-week", "gemini", COLOR_BLUE);
        List<RingItem> geminiRings = new ArrayList<>();
        geminiRings.add(g5 != null ? g5 : new RingItem("g-5h", "5h", "gemini", null, COLOR_BLUE, "", null));
        geminiRings.add(gw != null ? gw : new RingItem("g-week", I18n.t("周", "Week"), "gemini", null, COLOR_BLUE, "", null));

        List<RingItem> ag3pReal = new ArrayList<>();
        RingItem a5 = buildAgBucketRing(g, "3p", new String[]{"5h", "five"}, "5h", "a3-5h", "ag3p", COLOR_PURPLE);
        RingItem aw = buildAgBucketRing(g, "3p", new String[]{"week", "7d"}, I18n.t("周", "Week"), "a3-week", "ag3p", COLOR_PURPLE);
        if (a5 != null) ag3pReal.add(a5);
        if (aw != null) ag3pReal.add(aw);
        List<RingItem> ag3pRings = ag3pReal.isEmpty() ? new ArrayList<RingItem>() : ag3pReal;
        if (ag3pRings.isEmpty()) {
            ag3pRings.add(new RingItem("a3-5h", "5h", "ag3p", null, COLOR_PURPLE, "", null));
            ag3pRings.add(new RingItem("a3-week", I18n.t("周", "Week"), "ag3p", null, COLOR_PURPLE, "", null));
        }

        List<RingItem> codexReal = new ArrayList<>();
        RingItem x5 = buildCodexRing(x, "five_hour", "5h");
        RingItem xw = buildCodexRing(x, "weekly", I18n.t("周", "Week"));
        if (x5 != null) codexReal.add(x5);
        if (xw != null) codexReal.add(xw);
        List<RingItem> codexRings = codexReal.isEmpty() ? new ArrayList<RingItem>() : codexReal;
        if (codexRings.isEmpty()) {
            codexRings.add(new RingItem("x-five_hour", "5h", "codex", null, COLOR_SILVER, "", null));
            codexRings.add(new RingItem("x-weekly", I18n.t("周", "Week"), "codex", null, COLOR_SILVER, "", null));
        }

        boolean hasClaude = false;
        for (RingItem r : claudeRings) if (r.pct != null || r.resetAt != null) hasClaude = true;   // 数字太旧变成"—"时，圆环要留着
        boolean hasGemini = false;
        for (RingItem r : geminiRings) if (r.pct != null || r.resetAt != null) hasGemini = true;
        boolean hasAg3p = !ag3pReal.isEmpty();
        boolean hasCodex = !codexReal.isEmpty();

        java.util.LinkedHashMap<String, ProviderGroup> map = new java.util.LinkedHashMap<>();
        java.util.HashMap<String, Boolean> hasMap = new java.util.HashMap<>();
        map.put("claude", new ProviderGroup("claude", "Claude", "claude", COLOR_CLAY, false, claudeRings));
        map.put("gemini", new ProviderGroup("gemini", "AG Gemini", "gemini", COLOR_BLUE, false, geminiRings));
        map.put("ag3p", new ProviderGroup("ag3p", "AG Claude/GPT", "ag3p", COLOR_PURPLE, false, ag3pRings));
        map.put("codex", new ProviderGroup("codex", "Codex", "codex", COLOR_SILVER, false, codexRings));
        hasMap.put("claude", hasClaude);
        hasMap.put("gemini", hasGemini);
        hasMap.put("ag3p", hasAg3p);
        hasMap.put("codex", hasCodex);

        Object[][] extraDefs = new Object[][]{
                {"muse", "Muse", "muse", COLOR_MUSE},
                {"cursor", "Cursor", "cursor", COLOR_CURSOR},
                {"windsurf", "Windsurf", "windsurf", COLOR_WINDSURF},
                {"trae", "Trae", "trae", COLOR_TRAE},
                {"grokbot", "GrokBot", "grokbot", COLOR_GROK},
                {"kimi", "Kimi", "kimi", COLOR_KIMI},
                {"minimax", "MiniMax", "minimax", COLOR_MINIMAX},
                {"glm", I18n.t("智谱GLM", "Zhipu GLM"), "glm", COLOR_GLM},
                {"deepseek", "DeepSeek", "deepseek", COLOR_DEEPSEEK},
                {"siliconflow", I18n.t("硅基流动", "SiliconFlow"), "siliconflow", COLOR_SILICON},
                {"workbuddy", "WorkBuddy", "workbuddy", COLOR_WORKBUDDY},
                {"copilot", "Copilot", "copilot", COLOR_COPILOT},
                {"openrouter", "OpenRouter", "openrouter", COLOR_OPENROUTER},
        };
        for (Object[] def : extraDefs) {
            String id = (String) def[0], name = (String) def[1], icon = (String) def[2];
            int col = (Integer) def[3];
            List<RingItem> er = buildExtraRings(data.optJSONObject(id), id, icon, col);
            map.put(id, new ProviderGroup(id, name, icon, col, false, er));
            hasMap.put(id, !er.isEmpty());
        }

        // 多账号汇总：角标 ×N + 最优号自动展示在主环
        JSONObject insRoot = data.optJSONObject("insights");
        JSONObject insProvs = insRoot != null ? insRoot.optJSONObject("providers") : null;
        if (insProvs != null) {
            for (String pid : map.keySet()) {
                JSONObject ins = insProvs.optJSONObject(pid);
                if (ins == null) continue;
                org.json.JSONArray accs = ins.optJSONArray("accounts");
                if (accs == null || accs.length() == 0) continue;
                ProviderGroup grp = map.get(pid);
                int cnt = ins.optInt("account_count", accs.length());
                grp.accountCount = Math.max(1, cnt);
                JSONObject best = ins.optJSONObject("best_account");
                if (best != null) {
                    hasMap.put(pid, true);
                    String bid = best.optString("id", "");
                    boolean emptyRings = grp.rings.isEmpty();
                    if (!emptyRings) {
                        emptyRings = true;
                        for (RingItem ri : grp.rings) if (ri.pct != null) { emptyRings = false; break; }
                    }
                    if (!"default".equals(bid) || emptyRings) {
                        List<RingItem> promoted = new ArrayList<>();
                        Double pp = best.has("primary_pct") && !best.isNull("primary_pct") ? best.optDouble("primary_pct") : null;
                        Double rst = best.has("reset_at") && !best.isNull("reset_at") ? best.optDouble("reset_at") : null;
                        String vt = best.optString("value_text", "");
                        String pl = best.optString("primary_label", I18n.t("额度", "Quota"));
                        // 有文字的（钱、不限、积分）照旧显示：汇总里分不出哪些会重置
                        if (vt.isEmpty() && rst != null) {
                            promoted.add(buildLeftRing(pid + "-b1", pl, grp.icon, grp.color, pp, rst, updatedOf(insRoot), null));
                        } else {
                            promoted.add(new RingItem(pid + "-b1", pl, grp.icon, pp, grp.color,
                                    rst != null ? countdown(rst) : best.optString("label", ""), rst, vt.isEmpty() ? null : vt));
                        }
                        if (best.has("secondary_pct") && !best.isNull("secondary_pct")) {
                            String sl = best.optString("secondary_label", "");
                            if (!sl.isEmpty()) {
                                promoted.add(new RingItem(pid + "-b2", sl, grp.icon, best.optDouble("secondary_pct"),
                                        grp.color, best.optString("label", ""), rst));
                            }
                        }
                        grp.rings = promoted;
                    }
                }
            }
        }

        String csv = getShowCsv(ctx).toLowerCase(Locale.US);
        List<String> want = new ArrayList<>();
        if (!csv.isEmpty()) {
            for (String p : csv.split("[^a-z0-9]+")) {
                if (!p.isEmpty()) want.add("3p".equals(p) ? "ag3p" : p);
            }
        }

        boolean showPhone;
        List<String> order = new ArrayList<>();
        if (want.isEmpty()) {
            showPhone = true;
            for (String k : map.keySet()) {
                if (Boolean.TRUE.equals(hasMap.get(k))) order.add(k);
            }
            if (order.isEmpty()) {
                order.add("claude");
                order.add("gemini");
                order.add("codex");
            }
        } else {
            showPhone = want.contains("phone") || want.contains("android") || want.contains("battery");
            for (String k : want) {
                if (map.containsKey(k) && !order.contains(k)) order.add(k);
            }
        }

        List<ProviderGroup> result = new ArrayList<>();
        if (showPhone) result.add(buildBatteryGroup(ctx));
        for (String k : order) {
            ProviderGroup gItem = map.get(k);
            if (gItem != null) result.add(gItem);
        }
        return result;
    }

    private static String fmtMoney(double v, String cur) {
        String sym = "CNY".equalsIgnoreCase(cur) ? "¥" : "$";
        return v >= 100.0 ? (sym + Math.round(v)) : String.format(Locale.US, "%s%.1f", sym, v);
    }

    private static RingItem buildWinRing(JSONObject d, String key, String id, String label, String icon, int color) {
        if (d == null) return null;
        JSONObject w = d.optJSONObject(key);
        if (w == null || !w.has("used_percentage") || w.isNull("used_percentage")) return null;
        double used = w.optDouble("used_percentage", Double.NaN);
        if (Double.isNaN(used)) return null;
        Double reset = w.has("resets_at") && !w.isNull("resets_at") ? w.optDouble("resets_at") : null;
        return buildWindowRing(id, label, icon, color, used, reset, d);
    }

    private static List<RingItem> buildExtraRings(JSONObject d, String id, String icon, int col) {
        List<RingItem> list = new ArrayList<>();
        if (d == null || d.length() == 0) return list;
        if ("muse".equals(id)) {
            JSONObject u = d.optJSONObject("usage");
            if (u != null) {
                if ("UNLIMITED".equalsIgnoreCase(u.optString("state"))) {
                    Double rst = u.has("resets_at") && !u.isNull("resets_at") ? u.optDouble("resets_at") : null;
                    list.add(new RingItem("mu-main", I18n.t("额度", "Quota"), icon, 100.0, col, countdown(rst), rst, I18n.t("不限", "∞")));
                } else {
                    RingItem r = buildWinRing(d, "usage", "mu-main", I18n.t("额度", "Quota"), icon, col);
                    if (r != null) list.add(r);
                }
            }
        } else if ("cursor".equals(id)) {
            Double rst = d.has("resets_at") && !d.isNull("resets_at") ? d.optDouble("resets_at") : null;
            if (d.optBoolean("is_unlimited", false)) {
                list.add(new RingItem("cur-plan", I18n.t("套餐", "Plan"), icon, 100.0, col, countdown(rst), rst, I18n.t("不限", "∞")));
            } else {
                RingItem m = buildWinRing(d, "monthly", "cur-plan", I18n.t("月额", "Monthly"), icon, col);
                if (m != null) list.add(m);
                else if (d.has("remaining_pct") && !d.isNull("remaining_pct")) {
                    list.add(buildLeftRing("cur-plan", I18n.t("月额", "Monthly"), icon, col, d.optDouble("remaining_pct"), rst, updatedOf(d), null));
                }
            }
            JSONObject od = d.optJSONObject("on_demand");
            if (od != null && od.optBoolean("enabled", false) && od.optDouble("used_usd", 0) > 0) {
                double u = od.optDouble("used_usd", 0);
                double lim = od.optDouble("limit_usd", 0);
                double pct = lim > 0 ? Math.max(0.0, Math.min(100.0, (1.0 - u / lim) * 100.0)) : 100.0;
                double show = od.has("remaining_usd") && !od.isNull("remaining_usd") ? od.optDouble("remaining_usd") : (lim > 0 ? Math.max(0, lim - u) : u);
                list.add(new RingItem("cur-od", I18n.t("按量", "On-Demand"), icon, pct, col, "OnDemand", null, fmtMoney(show, "USD")));
            }
        } else if ("windsurf".equals(id)) {
            RingItem day = buildWinRing(d, "daily", "ws-day", I18n.t("日额", "Daily"), icon, col);
            RingItem wk = buildWinRing(d, "weekly", "ws-wk", I18n.t("周额", "Weekly"), icon, col);
            if (day != null) list.add(day);
            if (wk != null) list.add(wk);
            if (list.isEmpty() && d.has("remaining_pct") && !d.isNull("remaining_pct")) {
                Double rst = d.has("resets_at") && !d.isNull("resets_at") ? d.optDouble("resets_at") : null;
                list.add(buildLeftRing("ws-main", I18n.t("额度", "Quota"), icon, col, d.optDouble("remaining_pct"), rst, updatedOf(d), null));
            }
        } else if ("trae".equals(id)) {
            Double rst = d.has("resets_at") && !d.isNull("resets_at") ? d.optDouble("resets_at") : null;
            RingItem m = buildWinRing(d, "monthly", "tr-m", I18n.t("月额", "Monthly"), icon, col);
            if (m != null) list.add(m);
            else if (d.has("remaining_requests") && !d.isNull("remaining_requests")) {
                double rem = d.optDouble("remaining_requests");
                double tot = d.optDouble("total_requests", 0);
                double pct = d.has("remaining_pct") && !d.isNull("remaining_pct") ? d.optDouble("remaining_pct") : (tot > 0 ? Math.max(0, Math.min(100, rem / tot * 100)) : 100);
                list.add(buildLeftRing("tr-req", I18n.t("快请", "Fast"), icon, col, pct, rst, updatedOf(d), String.valueOf(Math.round(rem))));
            } else if (d.has("remaining_pct") && !d.isNull("remaining_pct")) {
                list.add(buildLeftRing("tr-m", I18n.t("月额", "Monthly"), icon, col, d.optDouble("remaining_pct"), rst, updatedOf(d), null));
            }
            if (d.has("balance") && !d.isNull("balance")) {
                list.add(new RingItem("tr-bal", list.isEmpty() ? I18n.t("余额", "Balance") : I18n.t("额度", "Quota"), icon, d.optDouble("remaining_pct", 100.0), col, I18n.t("月余额", "Monthly balance"), rst, fmtMoney(d.optDouble("balance"), d.optString("currency", "USD"))));
            }
        } else if ("grokbot".equals(id)) {
            Double rst = d.has("resets_at") && !d.isNull("resets_at") ? d.optDouble("resets_at") : null;
            RingItem wk = buildWinRing(d, "weekly", "gb-wk", I18n.t("周池", "Weekly"), icon, col);
            if (wk != null) list.add(wk);
            else if (d.has("remaining_pct") && !d.isNull("remaining_pct") && !d.has("balance")) {
                list.add(buildLeftRing("gb-wk", I18n.t("周池", "Weekly"), icon, col, d.optDouble("remaining_pct"), rst, updatedOf(d), null));
            }
            if (d.has("balance") && !d.isNull("balance")) {
                list.add(new RingItem("gb-bal", list.isEmpty() ? I18n.t("余额", "Balance") : I18n.t("加量", "Top-up"), icon, d.optDouble("remaining_pct", 100.0), col, "Additional", null, fmtMoney(d.optDouble("balance"), d.optString("currency", "USD"))));
            }
        } else if ("workbuddy".equals(id)) {
            if (d.has("remaining_credits") || d.has("remaining_pct")) {
                Double rst = d.has("resets_at") && !d.isNull("resets_at") ? d.optDouble("resets_at") : null;
                String vt = d.has("remaining_credits") && !d.isNull("remaining_credits") ? String.valueOf(Math.round(d.optDouble("remaining_credits"))) : null;
                list.add(buildLeftRing("wb-main", I18n.t("积分", "Credits"), icon, col, d.optDouble("remaining_pct", 100.0), rst, updatedOf(d), vt));
            }
        } else if ("kimi".equals(id) || "minimax".equals(id) || "glm".equals(id)) {
            RingItem w5 = buildWinRing(d, "five_hour", id + "-5h", "5h", icon, col);
            RingItem ww = buildWinRing(d, "weekly", id + "-wk", I18n.t("周", "Week"), icon, col);
            if (ww == null) ww = buildWinRing(d, "secondary", id + "-sec", I18n.t("周期", "Cycle"), icon, col);
            if (w5 != null) list.add(w5);
            if (ww != null) list.add(ww);
            if (list.isEmpty() && d.has("balance") && !d.isNull("balance")) {
                list.add(new RingItem(id + "-bal", I18n.t("余额", "Balance"), icon, d.optDouble("remaining_pct", 100.0), col, I18n.t("余额", "Balance"), null, fmtMoney(d.optDouble("balance"), d.optString("currency", "CNY"))));
            }
        } else if ("deepseek".equals(id) || "siliconflow".equals(id) || "openrouter".equals(id)) {
            if (d.has("balance") && !d.isNull("balance")) {
                double bal = d.optDouble("balance");
                String cur = d.optString("currency", "openrouter".equals(id) ? "USD" : "CNY");
                list.add(new RingItem(id + "-bal", I18n.t("余额", "Balance"), icon, d.optDouble("remaining_pct", bal > 0 ? 100.0 : 0.0), col, I18n.t("余额", "Balance"), null, fmtMoney(bal, cur)));
            }
        } else if ("copilot".equals(id)) {
            RingItem p = buildWinRing(d, "premium", "cp-prem", I18n.t("高级", "Premium"), icon, col);
            RingItem ch = buildWinRing(d, "chat", "cp-chat", I18n.t("对话", "Chat"), icon, col);
            if (p != null) list.add(p);
            if (ch != null) list.add(ch);
        }
        return list;
    }

    public static List<ProviderGroup> buildDemoGroups(Context ctx) {
        double now = System.currentTimeMillis() / 1000.0;
        List<ProviderGroup> out = new ArrayList<>();
        out.add(buildBatteryGroup(ctx));

        List<RingItem> c = new ArrayList<>();
        c.add(new RingItem("c-5h", "5h", "claude", 86.0, COLOR_CLAY, countdown(now + 2 * 3600 + 18 * 60), now + 2 * 3600 + 18 * 60));
        c.add(new RingItem("c-7d", I18n.t("7天", "7d"), "claude", 18.0, COLOR_CLAY, countdown(now + 3 * 86400 + 6 * 3600), now + 3 * 86400 + 6 * 3600));
        out.add(new ProviderGroup("claude", "Claude", "claude", COLOR_CLAY, false, c));

        List<RingItem> g = new ArrayList<>();
        g.add(new RingItem("g-5h", "5h", "gemini", 100.0, COLOR_BLUE, countdown(now + 4 * 3600 + 52 * 60), now + 4 * 3600 + 52 * 60));
        g.add(new RingItem("g-w", I18n.t("周", "Week"), "gemini", 62.0, COLOR_BLUE, countdown(now + 2 * 86400 + 11 * 3600), now + 2 * 86400 + 11 * 3600));
        out.add(new ProviderGroup("gemini", "AG Gemini", "gemini", COLOR_BLUE, false, g));

        List<RingItem> a3 = new ArrayList<>();
        a3.add(new RingItem("a3-5h", "5h", "ag3p", 12.0, COLOR_PURPLE, countdown(now + 1 * 3600 + 20 * 60), now + 1 * 3600 + 20 * 60));
        a3.add(new RingItem("a3-w", I18n.t("周", "Week"), "ag3p", 50.0, COLOR_PURPLE, countdown(now + 5 * 86400 + 4 * 3600), now + 5 * 86400 + 4 * 3600));
        out.add(new ProviderGroup("ag3p", "AG Claude/GPT", "ag3p", COLOR_PURPLE, false, a3));

        List<RingItem> x = new ArrayList<>();
        x.add(new RingItem("x-5h", "5h", "codex", 68.0, COLOR_SILVER, countdown(now + 1 * 3600 + 44 * 60), now + 1 * 3600 + 44 * 60));
        x.add(new RingItem("x-w", I18n.t("周", "Week"), "codex", 14.0, COLOR_SILVER, countdown(now + 5 * 86400 + 4 * 3600), now + 5 * 86400 + 4 * 3600));
        out.add(new ProviderGroup("codex", "Codex", "codex", COLOR_SILVER, false, x));

        return out;
    }
}
