import android.content.Context;
import com.agentwidget.app.DataStore;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.HashMap;
import java.util.Map;
import java.util.Objects;
import org.json.JSONArray;
import org.json.JSONObject;

/** 把 DataStore.java 整段跑一遍，看各家的圆环对不对。由 tests/android/run.sh 编译运行，不用手机。
 *  数据全是编的。参数是 quota_window_cases.tsv 和 quota_left_cases.tsv 的路径。 */
public class DataStoreTest {
    static final double NOW = System.currentTimeMillis() / 1000.0;
    /** 只给了一个总剩余的几家 */
    static final String[] TOTALS = {"cursor", "windsurf", "trae", "grokbot", "workbuddy"};
    static int checks = 0, failures = 0;

    static void check(boolean ok, String what) {
        checks++;
        if (!ok) {
            failures++;
            System.out.println("失败：" + what);
        }
    }

    static Double value(String text) {
        return text.equals("-") ? null : Double.valueOf(text);
    }

    static Double at(String text) {
        return text.equals("-") ? null : (Double) (NOW + Double.parseDouble(text));
    }

    /** put 里的 null 会删掉这一项，正好表示"没有" */
    static JSONObject json(Object... pairs) throws Exception {
        JSONObject o = new JSONObject();
        for (int i = 0; i < pairs.length; i += 2) o.put((String) pairs[i], pairs[i + 1]);
        return o;
    }

    static Map<String, DataStore.ProviderGroup> build(JSONObject data) {
        Context.json = data.toString();
        Map<String, DataStore.ProviderGroup> groups = new HashMap<>();
        for (DataStore.ProviderGroup g : DataStore.buildGroups(new Context())) groups.put(g.id, g);
        return groups;
    }

    static void checkFirstRing(Map<String, DataStore.ProviderGroup> groups, String id, String what, Double expected, boolean hasUpdated) {
        DataStore.ProviderGroup g = groups.get(id);
        check(g != null, id + " 的圆环不见了：" + what);
        if (g == null) return;
        DataStore.RingItem ring = g.rings.get(0);
        boolean same = ring.pct == null || expected == null ? ring.pct == expected : Math.abs(ring.pct - expected) < 0.001;
        check(same, id + "，" + what + "，应该是 " + expected + "，实际是 " + ring.pct);
        boolean saysAgo = ring.sub.endsWith("更新") || ring.sub.endsWith("ago");
        if (hasUpdated) check(saysAgo == (expected == null), id + " 的小字不对：" + what + "，" + ring.sub);
    }

    /** 真的时间一直在走，正好卡在边上的几行在 QuotaWindowTest 里测 */
    static boolean isOnTheEdge(String[] c) {
        return c[2].equals("0") || c[2].equals("-1800") || c[2].equals("-1801") || (c[2].equals(c[3]) && !c[2].equals("-"));
    }

    static void windows(String path) throws Exception {
        int rows = 0;
        for (String line : Files.readAllLines(Paths.get(path), StandardCharsets.UTF_8)) {
            if (line.isEmpty() || line.startsWith("#")) continue;
            String[] c = line.split("\t");
            if (isOnTheEdge(c)) continue;
            rows++;
            JSONObject window = json("used_percentage", value(c[1]), "resets_at", at(c[2]));
            JSONObject data = json("claude", json("five_hour", window, "updated", at(c[3])),
                                   "codex", json("five_hour", window, "updated", at(c[3])),
                                   "minimax", json("five_hour", window, "updated", at(c[3])));
            Map<String, DataStore.ProviderGroup> groups = build(data);
            for (String id : new String[]{"claude", "codex", "minimax"}) {
                checkFirstRing(groups, id, c[0], value(c[4]), at(c[3]) != null);
            }
        }
        check(rows > 0, "情况表是空的：" + path);
    }

    static void lefts(String path) throws Exception {
        int rows = 0;
        for (String line : Files.readAllLines(Paths.get(path), StandardCharsets.UTF_8)) {
            if (line.isEmpty() || line.startsWith("#")) continue;
            String[] c = line.split("\t");
            if (isOnTheEdge(c)) continue;
            rows++;
            double left = value(c[1]);
            Double reset = at(c[2]), updated = at(c[3]);
            JSONObject data = new JSONObject();
            for (String id : TOTALS) data.put(id, json("remaining_pct", left, "resets_at", reset, "updated", updated));
            JSONObject bucket = json("remaining_fraction", left / 100, "reset_epoch", reset);
            data.put("gemini", json("quota", json("gemini-5h", bucket, "3p-5h", bucket), "updated", updated));
            JSONObject best = json("id", "alt", "label", "Alt", "primary_label", "5h", "primary_pct", left, "reset_at", reset);
            JSONObject kimi = json("accounts", new JSONArray().put(best), "best_account", best);
            data.put("insights", json("providers", json("kimi", kimi), "updated", updated));

            Map<String, DataStore.ProviderGroup> groups = build(data);
            for (String id : TOTALS) checkFirstRing(groups, id, c[0], value(c[4]), updated != null);
            for (String id : new String[]{"gemini", "ag3p", "kimi"}) checkFirstRing(groups, id, c[0], value(c[4]), updated != null);
        }
        check(rows > 0, "情况表是空的：" + path);
    }

    /** 积分和次数是重置之前的就不显示，钱照旧 */
    static void texts() throws Exception {
        for (boolean isOld : new boolean[]{true, false}) {
            JSONObject d = json("remaining_pct", 41.0, "resets_at", NOW - 7200, "updated", isOld ? NOW - 9000 : NOW - 60,
                                "remaining_credits", 123, "remaining_requests", 45, "balance", 12.5);
            Map<String, DataStore.ProviderGroup> groups = build(json("workbuddy", d, "trae", d));
            check(Objects.equals(groups.get("workbuddy").rings.get(0).valueText, isOld ? null : "123"), "积分");
            check(Objects.equals(groups.get("trae").rings.get(0).valueText, isOld ? null : "45"), "次数");
            check(groups.get("trae").rings.get(1).valueText.startsWith("$12.5"), "钱");
        }
    }

    public static void main(String[] args) throws Exception {
        windows(args[0]);
        lefts(args[1]);
        texts();
        System.out.println((failures == 0 ? "通过：" : "没通过：") + checks + " 处，失败 " + failures + " 处");
        System.exit(failures == 0 ? 0 : 1);
    }
}
