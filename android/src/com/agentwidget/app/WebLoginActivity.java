package com.agentwidget.app;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.graphics.Color;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.webkit.CookieManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;
import org.json.JSONObject;

/** 内置登录页：登录 ChatGPT（Codex）或 Claude 后点「完成并抓取额度」，与 iPhone Scriptable 手机直连逻辑一致 */
public class WebLoginActivity extends Activity {
    public static final String EXTRA_PROVIDER = "provider"; // "codex" | "claude"

    private WebView webView;
    private String provider;

    private static final String CODEX_JS =
            "(async function(){ try {"
                    + "const s = await fetch('/api/auth/session', {credentials:'include'});"
                    + "const sj = await s.json();"
                    + I18n.t("if(!sj || !sj.accessToken){ AndroidBridge.onResult(JSON.stringify({err:'还没登录 ChatGPT'})); return; }", "if(!sj || !sj.accessToken){ AndroidBridge.onResult(JSON.stringify({err:'Not signed in to ChatGPT yet'})); return; }")
                    + "const h = {Authorization:'Bearer '+sj.accessToken, Accept:'application/json'};"
                    + "if(sj.account && sj.account.id) h['ChatGPT-Account-Id'] = sj.account.id;"
                    + "const u = await fetch('/backend-api/wham/usage', {headers:h, credentials:'include'});"
                    + I18n.t("if(u.status !== 200){ AndroidBridge.onResult(JSON.stringify({err:'额度接口返回 '+u.status})); return; }", "if(u.status !== 200){ AndroidBridge.onResult(JSON.stringify({err:'Usage API returned '+u.status})); return; }")
                    + "const d = await u.json();"
                    + "AndroidBridge.onResult(JSON.stringify({ok:true, raw:d, token:sj.accessToken, account:(sj.account&&sj.account.id)||''}));"
                    + "} catch(e){ AndroidBridge.onResult(JSON.stringify({err:String(e)})); } })();";

    private static final String CLAUDE_JS =
            "(async function(){ try {"
                    + "const r = await fetch('/api/organizations', {credentials:'include'});"
                    + I18n.t("if(r.status !== 200){ AndroidBridge.onResult(JSON.stringify({err:'还没登录 Claude ('+r.status+')'})); return; }", "if(r.status !== 200){ AndroidBridge.onResult(JSON.stringify({err:'Not signed in to Claude yet ('+r.status+')'})); return; }")
                    + "const orgs = await r.json();"
                    + "for(const o of orgs){"
                    + "  const u = await fetch('/api/organizations/'+o.uuid+'/usage', {credentials:'include'});"
                    + "  if(u.status === 200){ AndroidBridge.onResult(JSON.stringify({ok:true, usage:await u.json()})); return; }"
                    + "}"
                    + I18n.t("AndroidBridge.onResult(JSON.stringify({err:'未找到 Pro/Max 订阅额度'}));", "AndroidBridge.onResult(JSON.stringify({err:'No Pro/Max plan quota found'}));")
                    + "} catch(e){ AndroidBridge.onResult(JSON.stringify({err:String(e)})); } })();";

    @SuppressLint("SetJavaScriptEnabled")
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        provider = getIntent().getStringExtra(EXTRA_PROVIDER);
        if (provider == null) provider = "codex";

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(Color.rgb(20, 20, 22));

        // 顶部栏
        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setPadding(24, 36, 24, 18);
        bar.setBackgroundColor(Color.rgb(28, 28, 30));

        Button btnClose = new Button(this);
        btnClose.setText(I18n.t("取消", "Cancel"));
        btnClose.setTextColor(Color.LTGRAY);
        btnClose.setBackgroundColor(Color.TRANSPARENT);
        btnClose.setOnClickListener(new View.OnClickListener() {
            @Override public void onClick(View v) { finish(); }
        });
        bar.addView(btnClose);

        TextView title = new TextView(this);
        title.setText("codex".equals(provider) ? I18n.t("登录 ChatGPT (Codex)", "Sign In to ChatGPT (Codex)") : I18n.t("登录 Claude", "Sign In to Claude"));
        title.setTextColor(Color.WHITE);
        title.setTextSize(15f);
        title.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams tlp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        bar.addView(title, tlp);

        Button btnDone = new Button(this);
        btnDone.setText(I18n.t("完成并抓取", "Done"));
        btnDone.setTextColor(Color.rgb(48, 209, 88));
        btnDone.setBackgroundColor(Color.TRANSPARENT);
        btnDone.setOnClickListener(new View.OnClickListener() {
            @Override public void onClick(View v) { triggerExtract(); }
        });
        bar.addView(btnDone);
        root.addView(bar);

        webView = new WebView(this);
        WebSettings ws = webView.getSettings();
        ws.setJavaScriptEnabled(true);
        ws.setDomStorageEnabled(true);
        CookieManager.getInstance().setAcceptCookie(true);
        CookieManager.getInstance().setAcceptThirdPartyCookies(webView, true);
        webView.setWebViewClient(new WebViewClient());
        webView.addJavascriptInterface(new Bridge(), "AndroidBridge");

        root.addView(webView, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
        setContentView(root);

        String startUrl = "codex".equals(provider) ? "https://chatgpt.com/" : "https://claude.ai/";
        webView.loadUrl(startUrl);
    }

    private void triggerExtract() {
        Toast.makeText(this, I18n.t("正在抓取额度...", "Getting your quota..."), Toast.LENGTH_SHORT).show();
        webView.evaluateJavascript("codex".equals(provider) ? CODEX_JS : CLAUDE_JS, null);
    }

    private class Bridge {
        @JavascriptInterface
        public void onResult(final String jsonStr) {
            runOnUiThread(new Runnable() {
                @Override
                public void run() {
                    try {
                        JSONObject res = new JSONObject(jsonStr);
                        if (!res.optBoolean("ok", false)) {
                            Toast.makeText(WebLoginActivity.this, res.optString("err", I18n.t("抓取失败", "Couldn't get your quota")), Toast.LENGTH_LONG).show();
                            return;
                        }
                        if ("codex".equals(provider)) {
                            String tok = res.optString("token", "");
                            String acc = res.optString("account", "");
                            if (!tok.isEmpty()) DataStore.saveCodexAuth(WebLoginActivity.this, tok, acc);
                            JSONObject parsed = UsageFetcher.parseCodexUsage(res.optJSONObject("raw"));
                            if (parsed != null) {
                                DataStore.savePhoneProvider(WebLoginActivity.this, "codex", parsed);
                                DataStore.setDemoMode(WebLoginActivity.this, false);
                                AgentAppWidgetProvider.updateAllWidgets(WebLoginActivity.this);
                                Toast.makeText(WebLoginActivity.this, I18n.t("Codex 手机直连已开启（后台自动刷新）", "Codex connected on this phone (refreshes in the background)"), Toast.LENGTH_LONG).show();
                                finish();
                            } else {
                                Toast.makeText(WebLoginActivity.this, I18n.t("返回中未找到额度字段", "No quota found in the response"), Toast.LENGTH_LONG).show();
                            }
                        } else {
                            JSONObject parsed = UsageFetcher.parseClaudeUsage(res.optJSONObject("usage"));
                            if (parsed != null) {
                                DataStore.setClaudeOn(WebLoginActivity.this, true);
                                DataStore.savePhoneProvider(WebLoginActivity.this, "claude", parsed);
                                DataStore.setDemoMode(WebLoginActivity.this, false);
                                AgentAppWidgetProvider.updateAllWidgets(WebLoginActivity.this);
                                Toast.makeText(WebLoginActivity.this, I18n.t("Claude 额度已更新", "Claude quota updated"), Toast.LENGTH_LONG).show();
                                finish();
                            } else {
                                Toast.makeText(WebLoginActivity.this, I18n.t("未找到 Claude 额度（需 Pro/Max）", "No Claude quota found (needs Pro/Max)"), Toast.LENGTH_LONG).show();
                            }
                        }
                    } catch (Exception e) {
                        Toast.makeText(WebLoginActivity.this, I18n.t("解析失败：", "Couldn't read the response: ") + e.getMessage(), Toast.LENGTH_LONG).show();
                    }
                }
            });
        }
    }
}
