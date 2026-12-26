package android.content;

/** 假的 Context：只够 DataStore 用。json 是"电脑同步来的数据"。 */
public class Context {
    public static final int MODE_PRIVATE = 0;
    public static String json = "{}";

    public Context getApplicationContext() { return this; }

    public Intent registerReceiver(Object receiver, IntentFilter filter) { return null; }

    public SharedPreferences getSharedPreferences(String name, int mode) {
        return new SharedPreferences() {
            public String getString(String key, String fallback) { return key.equals("sync_json") ? json : fallback; }
            public boolean getBoolean(String key, boolean fallback) { return fallback; }
            public Editor edit() { return null; }
        };
    }
}
