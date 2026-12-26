package com.agentwidget.app;

import android.app.Activity;
import android.app.AlertDialog;
import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.DialogInterface;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import java.util.List;

/** 极简暗色原生控制页：实时小组件预览 + 双模式排版切换 + 手机直连登录 + 电脑同步地址 */
public class MainActivity extends Activity {
    private ImageView previewImg;
    private LinearLayout chipsRow;
    private Button btnGrouped;
    private Button btnCompact;
    private Button btnDemo;
    private TextView statusTxt;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        buildUI();
    }

    @Override
    protected void onResume() {
        super.onResume();
        refreshPreview();
    }

    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    private GradientDrawable roundBg(int fillColor, int radiusDp, int strokeColor) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(fillColor);
        d.setCornerRadius(dp(radiusDp));
        if (strokeColor != 0) d.setStroke(dp(1), strokeColor);
        return d;
    }

    private void buildUI() {
        ScrollView scroll = new ScrollView(this);
        scroll.setBackgroundColor(Color.rgb(15, 15, 17));

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(18), dp(44), dp(18), dp(28));
        scroll.addView(root);

        // 标题
        TextView title = new TextView(this);
        title.setText(I18n.t("Agent 额度小组件", "Agent Widget"));
        title.setTextColor(Color.WHITE);
        title.setTextSize(22f);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        root.addView(title);

        statusTxt = new TextView(this);
        statusTxt.setTextColor(Color.argb(155, 255, 255, 255));
        statusTxt.setTextSize(12.5f);
        statusTxt.setPadding(0, dp(4), 0, dp(14));
        root.addView(statusTxt);

        // 实时桌面小组件预览
        previewImg = new ImageView(this);
        previewImg.setAdjustViewBounds(true);
        previewImg.setScaleType(ImageView.ScaleType.FIT_CENTER);
        LinearLayout.LayoutParams plp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(148));
        plp.bottomMargin = dp(10);
        root.addView(previewImg, plp);

        // 点击任意 AI 查看精确刷新时间、消耗构成与省额建议
        root.addView(sectionLabel(I18n.t("点下方图标查看详情、刷新时间与省额建议", "Tap a service below for details, reset times and tips")));
        chipsRow = new LinearLayout(this);
        chipsRow.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        clp.bottomMargin = dp(16);
        root.addView(chipsRow, clp);

        // 排版切换卡片（展开分组 vs 紧凑嵌套双环）
        root.addView(sectionLabel(I18n.t("排版样式（四端统一）", "Layout (same on every device)")));
        LinearLayout seg = new LinearLayout(this);
        seg.setOrientation(LinearLayout.HORIZONTAL);
        seg.setPadding(dp(4), dp(4), dp(4), dp(4));
        seg.setBackground(roundBg(Color.rgb(30, 30, 34), 14, Color.argb(24, 255, 255, 255)));

        btnGrouped = makeSegBtn(I18n.t("展开分组（每家 2 环）", "Grouped (2 rings per service)"), new View.OnClickListener() {
            @Override public void onClick(View v) {
                DataStore.setCompact(MainActivity.this, false);
                AgentAppWidgetProvider.updateAllWidgets(MainActivity.this);
                refreshPreview();
            }
        });
        btnCompact = makeSegBtn(I18n.t("嵌套双环（每家 1 环）", "Compact (1 ring per service)"), new View.OnClickListener() {
            @Override public void onClick(View v) {
                DataStore.setCompact(MainActivity.this, true);
                AgentAppWidgetProvider.updateAllWidgets(MainActivity.this);
                refreshPreview();
            }
        });
        seg.addView(btnGrouped, new LinearLayout.LayoutParams(0, dp(40), 1f));
        seg.addView(btnCompact, new LinearLayout.LayoutParams(0, dp(40), 1f));
        LinearLayout.LayoutParams slp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        slp.bottomMargin = dp(16);
        root.addView(seg, slp);

        // 快捷操作
        root.addView(sectionLabel(I18n.t("数据来源与操作", "Data & Actions")));
        root.addView(makeActionBtn(I18n.t("立即刷新额度", "Refresh Now"), DataStore.COLOR_BLUE, new View.OnClickListener() {
            @Override public void onClick(View v) { doRefresh(); }
        }));
        root.addView(makeActionBtn(I18n.t("手机直连：登录 Codex (ChatGPT)", "Connect Codex on This Phone (ChatGPT)"), Color.rgb(44, 44, 48), new View.OnClickListener() {
            @Override public void onClick(View v) { openLogin("codex"); }
        }));
        root.addView(makeActionBtn(I18n.t("手机直连：登录 Claude", "Connect Claude on This Phone"), Color.rgb(44, 44, 48), new View.OnClickListener() {
            @Override public void onClick(View v) { openLogin("claude"); }
        }));
        root.addView(makeActionBtn(I18n.t("配置电脑同步地址（局域网 / 云端 JSON）", "Set Computer Sync URL (local network / cloud JSON)"), Color.rgb(44, 44, 48), new View.OnClickListener() {
            @Override public void onClick(View v) { showSyncUrlDialog(); }
        }));
        root.addView(makeActionBtn(I18n.t("自定义显示项与顺序", "Choose What to Show"), Color.rgb(44, 44, 48), new View.OnClickListener() {
            @Override public void onClick(View v) { showOrderDialog(); }
        }));

        btnDemo = makeActionBtn(I18n.t("开启演示数据（预览双模式排版）", "Show Demo Data (preview both layouts)"), Color.rgb(44, 44, 48), new View.OnClickListener() {
            @Override public void onClick(View v) {
                boolean next = !DataStore.isDemoMode(MainActivity.this);
                DataStore.setDemoMode(MainActivity.this, next);
                AgentAppWidgetProvider.updateAllWidgets(MainActivity.this);
                refreshPreview();
            }
        });
        root.addView(btnDemo);

        root.addView(makeActionBtn(I18n.t("一键添加到手机桌面", "Add to Home Screen"), DataStore.COLOR_GREEN, new View.OnClickListener() {
            @Override public void onClick(View v) { pinToHomeScreen(); }
        }));

        root.addView(makeActionBtn(I18n.t("清除本机直连登录态", "Disconnect This Phone"), Color.rgb(66, 28, 28), new View.OnClickListener() {
            @Override public void onClick(View v) {
                DataStore.clearDirectAuth(MainActivity.this);
                AgentAppWidgetProvider.updateAllWidgets(MainActivity.this);
                refreshPreview();
                Toast.makeText(MainActivity.this, I18n.t("已清除本机登录态与手机缓存数据", "Signed out on this phone and cleared its cached data"), Toast.LENGTH_SHORT).show();
            }
        }));

        setContentView(scroll);
    }

    private TextView sectionLabel(String text) {
        TextView tv = new TextView(this);
        tv.setText(text);
        tv.setTextColor(Color.argb(130, 255, 255, 255));
        tv.setTextSize(12f);
        tv.setPadding(dp(2), 0, 0, dp(8));
        return tv;
    }

    private Button makeSegBtn(String text, View.OnClickListener l) {
        Button b = new Button(this);
        b.setText(text);
        b.setTextSize(12.5f);
        b.setAllCaps(false);
        b.setOnClickListener(l);
        return b;
    }

    private Button makeActionBtn(String text, int bgColor, View.OnClickListener l) {
        Button b = new Button(this);
        b.setText(text);
        b.setTextColor(Color.WHITE);
        b.setTextSize(14f);
        b.setAllCaps(false);
        b.setGravity(Gravity.CENTER);
        b.setBackground(roundBg(bgColor, 12, Color.argb(20, 255, 255, 255)));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(46));
        lp.bottomMargin = dp(10);
        b.setLayoutParams(lp);
        b.setOnClickListener(l);
        return b;
    }

    private void refreshPreview() {
        boolean compact = DataStore.isCompact(this);
        boolean demo = DataStore.isDemoMode(this);

        btnGrouped.setBackground(roundBg(compact ? Color.TRANSPARENT : Color.rgb(58, 58, 64), 10, 0));
        btnGrouped.setTextColor(compact ? Color.argb(150, 255, 255, 255) : Color.WHITE);
        btnCompact.setBackground(roundBg(compact ? Color.rgb(58, 58, 64) : Color.TRANSPARENT, 10, 0));
        btnCompact.setTextColor(compact ? Color.WHITE : Color.argb(150, 255, 255, 255));

        btnDemo.setText(demo ? I18n.t("关闭演示数据（恢复真实数据）", "Hide Demo Data (back to real data)") : I18n.t("开启演示数据（预览双模式排版）", "Show Demo Data (preview both layouts)"));

        String codexState = DataStore.getCodexToken(this).isEmpty() ? I18n.t("未连", "off") : I18n.t("已连", "on");
        String claudeState = DataStore.isClaudeOn(this) ? I18n.t("已连", "on") : I18n.t("未连", "off");
        String syncState = DataStore.getSyncUrl(this).isEmpty() ? I18n.t("未配", "not set") : I18n.t("已配", "set");
        statusTxt.setText("Codex " + codexState + " · Claude " + claudeState + I18n.t(" · 电脑同步 ", " · Computer sync ") + syncState
                + (demo ? I18n.t(" · [演示中]", " · [demo]") : ""));

        List<DataStore.ProviderGroup> groups = DataStore.buildGroups(this);
        Bitmap bmp = WidgetRenderer.render(this, groups, compact, 340, 140);
        previewImg.setImageBitmap(bmp);

        // 更新可点击的 AI 详情胶囊按钮
        chipsRow.removeAllViews();
        for (int i = 0; i < groups.size(); i++) {
            final DataStore.ProviderGroup grp = groups.get(i);
            if (grp.isDevice) continue;
            Button chip = new Button(this);
            chip.setText(grp.name + I18n.t(" 详情", " Details"));
            chip.setTextColor(grp.color);
            chip.setTextSize(11.5f);
            chip.setAllCaps(false);
            chip.setBackground(roundBg(Color.rgb(32, 32, 36), 10, Color.argb(40, Color.red(grp.color), Color.green(grp.color), Color.blue(grp.color))));
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, dp(36), 1f);
            if (chipsRow.getChildCount() > 0) lp.leftMargin = dp(6);
            chip.setLayoutParams(lp);
            chip.setOnClickListener(new View.OnClickListener() {
                @Override public void onClick(View v) { showProviderDetail(grp, groups); }
            });
            chipsRow.addView(chip);
        }
    }

    private void showProviderDetail(DataStore.ProviderGroup grp, List<DataStore.ProviderGroup> allGroups) {
        StringBuilder sb = new StringBuilder();
        if ("ag3p".equals(grp.id)) sb.append(I18n.t("Antigravity 第三方模型独立额度（Claude 等）\n\n", "Antigravity's separate limit for third-party models (like Claude)\n\n"));
        else if ("gemini".equals(grp.id)) sb.append(I18n.t("Antigravity Gemini 独立额度\n\n", "Antigravity's Gemini limit\n\n"));

        sb.append(I18n.t("【详细刷新时间】\n", "[Reset times]\n"));
        for (DataStore.RingItem r : grp.rings) {
            String p = (r.valueText != null && !r.valueText.isEmpty()) ? r.valueText : (r.pct == null ? I18n.t("暂无数据", "No data yet") : (I18n.t("剩 ", "") + Math.round(r.pct) + "%"));
            String rst = DataStore.formatExactReset(r.resetAt);
            String cd = r.sub.isEmpty() ? "" : (I18n.t("（", r.resetAt != null && r.resetAt > System.currentTimeMillis() / 1000.0 ? " (in " : " (") + r.sub + I18n.t("）", ")"));
            sb.append("• ").append(r.label).append(I18n.t("：", ": ")).append(p).append("\n");
            sb.append(I18n.t("  重置：", "  Resets: ")).append(rst).append(cd).append("\n");
        }

        // 读取电脑同步过来的近 7 天真实消耗剖析
        org.json.JSONObject merged = DataStore.loadMergedData(this);
        org.json.JSONObject insRoot = merged.optJSONObject("insights");
        org.json.JSONObject provs = insRoot != null ? insRoot.optJSONObject("providers") : null;
        org.json.JSONObject ins = provs != null ? provs.optJSONObject(grp.id) : null;

        if (ins != null) {
            org.json.JSONArray accs = ins.optJSONArray("accounts");
            if (accs != null && accs.length() >= 2) {
                sb.append(I18n.t("\n【多账号明细（共 ", "\n[Accounts (")).append(accs.length()).append(I18n.t(" 个号）】\n", ")]\n"));
                for (int i = 0; i < accs.length(); i++) {
                    org.json.JSONObject a = accs.optJSONObject(i);
                    if (a == null) continue;
                    String tag = a.optBoolean("is_best", false) ? I18n.t(" [最优]", " [best]") : "";
                    String vt = a.optString("value_text", "");
                    String val = !vt.isEmpty() ? vt : (a.has("primary_pct") && !a.isNull("primary_pct")
                            ? (a.optString("primary_label", I18n.t("额度", "Quota")) + I18n.t(" 剩 ", " ") + Math.round(a.optDouble("primary_pct")) + "%")
                            : I18n.t("待同步", "Syncing"));
                    sb.append("• ").append(a.optString("label")).append(tag).append(I18n.t("：", ": ")).append(val).append("\n");
                }
            }
            org.json.JSONArray surf = ins.optJSONArray("surfaces");
            if (surf != null && surf.length() > 0) {
                sb.append(I18n.t("\n【近 7 天端别占比（含 Claude Duet）】\n", "\n[Usage by app, last 7 days (incl. Claude Duet)]\n"));
                for (int i = 0; i < surf.length(); i++) {
                    org.json.JSONObject o = surf.optJSONObject(i);
                    if (o == null) continue;
                    String det = o.optString("detail", "");
                    sb.append("• ").append(o.optString("label")).append(I18n.t("：", ": ")).append(o.optInt("pct")).append("%");
                    if (!det.isEmpty()) sb.append(" (").append(det).append(")");
                    sb.append("\n");
                }
            }
            org.json.JSONArray bd = ins.optJSONArray("breakdown");
            if (bd != null && bd.length() > 0) {
                sb.append(I18n.t("\n【近 7 天消耗去向】\n", "\n[Where your quota went, last 7 days]\n"));
                for (int i = 0; i < bd.length(); i++) {
                    org.json.JSONObject o = bd.optJSONObject(i);
                    if (o == null) continue;
                    String det = o.optString("detail", "");
                    sb.append("• ").append(o.optString("label")).append(I18n.t("：", ": ")).append(o.optInt("pct")).append("%");
                    if (!det.isEmpty()) sb.append(" (").append(det).append(")");
                    sb.append("\n");
                }
            }
            org.json.JSONArray ms = ins.optJSONArray("models");
            if (ms != null && ms.length() > 0) {
                sb.append(I18n.t("• 主要模型：", "• Main models: "));
                for (int i = 0; i < ms.length(); i++) {
                    org.json.JSONObject o = ms.optJSONObject(i);
                    if (o == null) continue;
                    if (i > 0) sb.append(" / ");
                    sb.append(o.optString("label")).append(" ").append(o.optInt("pct")).append("%");
                }
                sb.append("\n");
            }
            org.json.JSONArray tips = ins.optJSONArray("tips");
            if (tips != null && tips.length() > 0) {
                sb.append(I18n.t("\n【省额度建议】\n", "\n[Tips to save quota]\n"));
                for (int i = 0; i < tips.length(); i++) {
                    sb.append("• ").append(tips.optString(i)).append("\n");
                }
            }
        } else {
            sb.append(I18n.t("\n【省额度建议】\n", "\n[Tips to save quota]\n"));
            if ("ag3p".equals(grp.id)) sb.append(I18n.t("• Antigravity 的 Claude/GPT 和 Gemini 额度分开算，日常小改切 Gemini，复杂任务再切 Claude/GPT。\n", "• Antigravity counts Claude/GPT and Gemini separately: use Gemini for small edits and Claude/GPT for complex tasks.\n"));
            else if ("claude".equals(grp.id)) sb.append(I18n.t("• 换子任务时用 /compact 或新开会话，常规改动切 Sonnet 更省额。\n", "• Use /compact or a new session when you switch tasks, and Sonnet for routine changes.\n"));
            else if ("gemini".equals(grp.id)) sb.append(I18n.t("• 对话变长时及时新开窗口，常规改动用 Medium/Flash 更划算。\n", "• Start a new conversation when one gets long, and use Medium/Flash for routine changes.\n"));
            else sb.append(I18n.t("• 提问时指明具体文件路径与验收命令，减少反复搜索消耗。\n", "• Give exact file paths and a command to check the result, so it doesn't search over and over.\n"));
        }

        new AlertDialog.Builder(this)
                .setTitle(grp.name + I18n.t(" 额度详情", " Details"))
                .setMessage(sb.toString().trim())
                .setPositiveButton(I18n.t("好", "OK"), null)
                .show();
    }

    private void doRefresh() {
        Toast.makeText(this, I18n.t("正在刷新...", "Refreshing..."), Toast.LENGTH_SHORT).show();
        new Thread(new Runnable() {
            @Override
            public void run() {
                final String msg = UsageFetcher.refreshAllSync(MainActivity.this);
                runOnUiThread(new Runnable() {
                    @Override
                    public void run() {
                        AgentAppWidgetProvider.updateAllWidgets(MainActivity.this);
                        refreshPreview();
                        Toast.makeText(MainActivity.this, msg, Toast.LENGTH_SHORT).show();
                    }
                });
            }
        }).start();
    }

    private void openLogin(String provider) {
        Intent it = new Intent(this, WebLoginActivity.class);
        it.putExtra(WebLoginActivity.EXTRA_PROVIDER, provider);
        startActivity(it);
    }

    private void showSyncUrlDialog() {
        final EditText input = new EditText(this);
        input.setHint(I18n.t("例如 http://192.168.1.8:18923/agent-usage.json", "e.g. http://192.168.1.8:18923/agent-usage.json"));
        input.setText(DataStore.getSyncUrl(this));
        input.setSingleLine(true);
        new AlertDialog.Builder(this)
                .setTitle(I18n.t("电脑同步地址（JSON）", "Computer Sync URL (JSON)"))
                .setMessage(I18n.t("填入电脑共享出的 agent-usage.json 地址，留空则仅使用手机直连。", "Enter the URL of the agent-usage.json your computer shares. Leave blank to use phone-only mode."))
                .setView(input)
                .setPositiveButton(I18n.t("保存并刷新", "Save & Refresh"), new DialogInterface.OnClickListener() {
                    @Override
                    public void onClick(DialogInterface dialog, int which) {
                        DataStore.setSyncUrl(MainActivity.this, input.getText().toString());
                        doRefresh();
                    }
                })
                .setNegativeButton(I18n.t("取消", "Cancel"), null)
                .show();
    }

    private void showOrderDialog() {
        final EditText input = new EditText(this);
        input.setHint(I18n.t("留空自动；如 phone claude gemini ag3p codex", "Blank = automatic, e.g. phone claude gemini ag3p codex"));
        input.setText(DataStore.getShowCsv(this));
        input.setSingleLine(true);
        new AlertDialog.Builder(this)
                .setTitle(I18n.t("自定义显示项与顺序", "Choose What to Show"))
                .setMessage(I18n.t("可用名称：phone、claude、gemini、ag3p、codex，空格隔开。留空恢复自动。", "Names: phone, claude, gemini, ag3p, codex, separated by spaces. Leave blank for automatic."))
                .setView(input)
                .setPositiveButton(I18n.t("保存", "Save"), new DialogInterface.OnClickListener() {
                    @Override
                    public void onClick(DialogInterface dialog, int which) {
                        DataStore.setShowCsv(MainActivity.this, input.getText().toString());
                        AgentAppWidgetProvider.updateAllWidgets(MainActivity.this);
                        refreshPreview();
                    }
                })
                .setNegativeButton(I18n.t("取消", "Cancel"), null)
                .show();
    }

    private void pinToHomeScreen() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            AppWidgetManager mgr = AppWidgetManager.getInstance(this);
            ComponentName cn = new ComponentName(this, AgentAppWidgetProvider.class);
            if (mgr.isRequestPinAppWidgetSupported()) {
                mgr.requestPinAppWidget(cn, null, null);
                return;
            }
        }
        Toast.makeText(this, I18n.t("请回到手机桌面长按空白处 → 添加小组件 → 找到「Agent 额度」", "Go to your home screen, touch and hold an empty spot → Widgets → find \"Agent Widget\""), Toast.LENGTH_LONG).show();
    }
}
