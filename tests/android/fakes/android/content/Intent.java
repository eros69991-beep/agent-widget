package android.content;

public class Intent {
    public static final String ACTION_BATTERY_CHANGED = "battery";

    public int getIntExtra(String name, int fallback) { return fallback; }
}
