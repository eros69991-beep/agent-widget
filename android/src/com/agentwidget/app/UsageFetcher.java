package com.agentwidget.app;

import android.content.Context;
import org.json.JSONObject;
import java.io.BufferedReader;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;

/** 后台拉取：支持 Codex 令牌直连 + 电脑局域网/云盘直链 JSON 同步 */
public class UsageFetcher {

    public static String refreshAllSync(Context ctx) {
        StringBuilder sb = new StringBuilder();

        // 1. 电脑同步 JSON（局域网地址或云端直链）
        String syncUrl = DataStore.getSyncUrl(ctx);
        if (!syncUrl.isEmpty()) {
            try {
                String body = httpGet(syncUrl, null, null, null);
                if (body != null && body.trim().startsWith("{")) {
                    new JSONObject(body); // 校验合法 JSON
                    DataStore.saveSyncJson(ctx, body);
                    sb.append(I18n.t("电脑同步成功 ", "Synced from computer "));
                }
            } catch (Exception e) {
                sb.append(I18n.t("同步失败(", "Sync failed (")).append(e.getClass().getSimpleName()).append(") ");
            }
        }

        // 2. Codex 令牌直连（不靠电脑，后台可自动刷新）
        String token = DataStore.getCodexToken(ctx);
        if (!token.isEmpty()) {
            try {
                String acc = DataStore.getCodexAccount(ctx);
                String body = httpGet(
                        "https://chatgpt.com/backend-api/wham/usage",
                        "Bearer " + token,
                        "codex-cli",
                        acc
                );
                if (body != null) {
                    JSONObject raw = new JSONObject(body);
                    JSONObject parsed = parseCodexUsage(raw);
                    if (parsed != null) {
                        DataStore.savePhoneProvider(ctx, "codex", parsed);
                        sb.append(I18n.t("Codex 已更新", "Codex updated"));
                    }
                }
            } catch (Exception e) {
                sb.append(I18n.t("Codex 刷新失败", "Codex refresh failed"));
            }
        }

        return sb.length() == 0 ? I18n.t("已刷新本地数据", "Refreshed local data") : sb.toString().trim();
    }

    public static JSONObject parseCodexUsage(JSONObject raw) {
        try {
            JSONObject rl = raw.optJSONObject("rate_limit");
            if (rl == null) return null;
            JSONObject out = new JSONObject();
            out.put("updated", System.currentTimeMillis() / 1000.0);
            out.put("source", "phone");
            if (raw.has("plan_type")) out.put("plan", raw.optString("plan_type"));

            boolean any = false;
            String[] ks = new String[]{"primary_window", "secondary_window"};
            for (String k : ks) {
                JSONObject w = rl.optJSONObject(k);
                if (w == null || !w.has("used_percent") || w.isNull("used_percent")) continue;
                double used = w.optDouble("used_percent", Double.NaN);
                if (Double.isNaN(used)) continue;
                long secs = w.optLong("limit_window_seconds", 0);
                Double reset = w.has("reset_at") && !w.isNull("reset_at") ? w.optDouble("reset_at") : null;
                if (reset == null && w.has("reset_after_seconds") && !w.isNull("reset_after_seconds")) {
                    reset = (System.currentTimeMillis() / 1000.0) + w.optDouble("reset_after_seconds");
                }
                if (reset != null && reset > 1e12) reset = reset / 1000.0;

                JSONObject win = new JSONObject();
                win.put("used_percentage", used);
                if (reset != null) win.put("resets_at", reset);
                String targetKey = (secs > 0 && secs <= 86400) ? "five_hour" : "weekly";
                out.put(targetKey, win);
                any = true;
            }
            return any ? out : null;
        } catch (Exception e) {
            return null;
        }
    }

    public static JSONObject parseClaudeUsage(JSONObject usage) {
        try {
            JSONObject out = new JSONObject();
            out.put("updated", System.currentTimeMillis() / 1000.0);
            out.put("source", "phone");
            boolean any = false;
            String[] ks = new String[]{"five_hour", "seven_day"};
            for (String k : ks) {
                JSONObject w = usage.optJSONObject(k);
                if (w == null || !w.has("utilization") || w.isNull("utilization")) continue;
                double used = w.optDouble("utilization", Double.NaN);
                if (Double.isNaN(used)) continue;
                JSONObject win = new JSONObject();
                win.put("used_percentage", used);
                Double reset = DataStore.parseIsoEpoch(w.optString("resets_at", ""));
                if (reset != null) win.put("resets_at", reset);
                out.put(k, win);
                any = true;
            }
            return any ? out : null;
        } catch (Exception e) {
            return null;
        }
    }

    private static String httpGet(String urlStr, String auth, String ua, String chatgptAcc) throws Exception {
        HttpURLConnection conn = (HttpURLConnection) new URL(urlStr).openConnection();
        conn.setConnectTimeout(8000);
        conn.setReadTimeout(10000);
        conn.setRequestMethod("GET");
        conn.setRequestProperty("Accept", "application/json");
        if (auth != null) conn.setRequestProperty("Authorization", auth);
        if (ua != null) conn.setRequestProperty("User-Agent", ua);
        if (chatgptAcc != null && !chatgptAcc.isEmpty()) {
            conn.setRequestProperty("ChatGPT-Account-Id", chatgptAcc);
        }
        int code = conn.getResponseCode();
        if (code != 200) throw new RuntimeException("HTTP " + code);
        InputStream is = conn.getInputStream();
        BufferedReader br = new BufferedReader(new InputStreamReader(is, StandardCharsets.UTF_8));
        StringBuilder sb = new StringBuilder();
        String line;
        while ((line = br.readLine()) != null) sb.append(line);
        br.close();
        conn.disconnect();
        return sb.toString();
    }
}
