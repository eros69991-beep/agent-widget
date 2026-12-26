// 用 Node vm 沙箱测试 Sources/WebQuotaScripts.swift 里的 8 段网页脚本，并与搬家前基线比对。
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import vm from "node:vm";

const TESTS_DIR = path.dirname(new URL(import.meta.url).pathname);
const ROOT = path.resolve(TESTS_DIR, "..");
const SCRIPTS_SWIFT = path.join(ROOT, "Sources", "WebQuotaScripts.swift");
const RAW_BASELINE = path.join(TESTS_DIR, "fixtures", "web_quota_scripts_raw.json");
const RUN_BASELINE = path.join(TESTS_DIR, "fixtures", "web_quota_scripts_baseline.json");

const FIXED_NOW_MS = 1_800_000_000_000; // 2027-01-15T08:00:00Z

const SCRIPT_KEYS = [
  "workBuddyScanJS",
  "grokBotScanJS",
  "geminiAppScanJS",
  "cursorFetchSummaryJS",
  "windsurfScanJS",
  "traeScanJS",
  "museCheckAuthJS",
  "museScanSubPageJS",
];

function extractSwiftRawStrings(swiftSource) {
  const out = {};
  for (const key of SCRIPT_KEYS) {
    const marker = `static let ${key} = #"""\n`;
    const startIdx = swiftSource.indexOf(marker);
    assert.notEqual(startIdx, -1, `找不到 ${key} 定义`);
    const bodyStart = startIdx + marker.length;
    const rest = swiftSource.slice(bodyStart);
    const closeMatch = rest.match(/\n([ \t]*)"""#/);
    assert.ok(closeMatch, `找不到 ${key} 结束符`);
    const indent = closeMatch[1];
    const body = rest.slice(0, closeMatch.index);
    const lines = body.split("\n").map((ln) => {
      if (ln === "") return "";
      assert.ok(ln.startsWith(indent), `${key} 缩进不一致: ${JSON.stringify(ln)}`);
      return ln.slice(indent.length);
    });
    out[key] = lines.join("\n");
  }
  return out;
}

function makeFixedDateClass(nowMs) {
  const RealDate = Date;
  return class FixedDate extends RealDate {
    constructor(...args) {
      if (args.length === 0) {
        super(nowMs);
      } else {
        super(...args);
      }
    }
    static now() {
      return nowMs;
    }
  };
}

async function runInSandbox(jsCode, handlerName, env = {}) {
  const messages = [];
  const loc = {
    href: env.href || "https://example.com/",
    host: env.host || "example.com",
    hostname: env.hostname || env.host || "example.com",
    pathname: env.pathname || "/",
  };
  const scriptNodes = (env.scripts || []).map((textContent) => ({ textContent }));
  const windowObj = {
    webkit: {
      messageHandlers: {
        [handlerName]: {
          postMessage(msg) {
            messages.push(JSON.parse(JSON.stringify(msg)));
          },
        },
      },
    },
    __next_f: env.nextF,
  };
  const fetchImpl = async () => {
    if (env.fetchReject) {
      throw new Error(env.fetchReject);
    }
    const resp = env.fetchResponse || { ok: false, status: 500, body: "" };
    return {
      ok: Boolean(resp.ok),
      status: resp.status,
      async json() {
        return typeof resp.body === "string" ? JSON.parse(resp.body) : resp.body;
      },
      async text() {
        return typeof resp.body === "string" ? resp.body : JSON.stringify(resp.body);
      },
    };
  };

  const sandbox = {
    window: windowObj,
    document: {
      body: env.innerText === undefined ? null : { innerText: env.innerText },
      querySelectorAll(sel) {
        return sel === "script" ? scriptNodes : [];
      },
    },
    location: loc,
    fetch: fetchImpl,
    Date: makeFixedDateClass(FIXED_NOW_MS),
  };
  vm.createContext(sandbox);
  vm.runInContext(jsCode, sandbox);
  // 等待 fetch Promise 链执行完毕
  for (let i = 0; i < 6; i += 1) {
    await new Promise((resolve) => setImmediate(resolve));
  }
  return messages;
}

const CASES = [
  // 1. WorkBuddy
  {
    name: "workbuddy_zh",
    script: "workBuddyScanJS",
    handler: "agentWidgetWB",
    env: {
      href: "https://www.codebuddy.cn/usage",
      innerText: "账号概览\n当前剩余积分 1,250 / 5,000 积分\n本月已用 75%",
    },
  },
  {
    name: "workbuddy_zh_used_pair",
    script: "workBuddyScanJS",
    handler: "agentWidgetWB",
    env: {
      href: "https://www.codebuddy.cn/usage",
      innerText: "工作台用量\n本月已使用 300 / 1,200 积分",
    },
  },
  {
    name: "workbuddy_en",
    script: "workBuddyScanJS",
    handler: "agentWidgetWB",
    env: {
      href: "https://www.codebuddy.ai/usage",
      innerText: "CodeBuddy Account Overview\nRemaining Credits: 640 / 2,000\n68% used this cycle",
    },
  },
  {
    name: "workbuddy_no_quota",
    script: "workBuddyScanJS",
    handler: "agentWidgetWB",
    env: {
      href: "https://www.codebuddy.cn/",
      innerText: "欢迎来到 WorkBuddy 官网，请先登录您的账户以继续使用。",
    },
  },
  {
    name: "workbuddy_abnormal",
    script: "workBuddyScanJS",
    handler: "agentWidgetWB",
    env: {
      href: "https://www.codebuddy.cn/usage",
      innerText: "页面异常数据展示\n已用 150%\n已使用 200 / 0 积分\n暂无可用额度",
    },
  },

  // 2. GrokBot
  {
    name: "grokbot_zh",
    script: "grokBotScanJS",
    handler: "agentWidgetGB",
    env: {
      href: "https://grok.com/dashboard?tab=usage",
      innerText: "Grok Super 面板概览\n本周额度已用 35.5%，余额 $12.50",
    },
  },
  {
    name: "grokbot_en",
    script: "grokBotScanJS",
    handler: "agentWidgetGB",
    env: {
      href: "https://grok.com/dashboard",
      innerText: "Grok Ultra Dashboard\nWeekly usage limit: 42% remaining\nAdditional Usage $18.75",
    },
  },
  {
    name: "grokbot_no_quota",
    script: "grokBotScanJS",
    handler: "agentWidgetGB",
    env: {
      href: "https://grok.com/dashboard",
      innerText: "Sign in to Grok dashboard to manage your account settings.",
    },
  },
  {
    name: "grokbot_abnormal",
    script: "grokBotScanJS",
    handler: "agentWidgetGB",
    env: {
      href: "https://grok.com/dashboard",
      innerText: "Grok Dashboard\n145% used\n200% remaining\nBalance $abc",
    },
  },

  // 3. Gemini App
  {
    name: "geminiapp_zh",
    script: "geminiAppScanJS",
    handler: "agentWidgetGA",
    env: {
      host: "gemini.google.com",
      href: "https://gemini.google.com/usage",
      innerText: "Google AI Pro 订阅状态\n当前用量\n已使用 28%\n每周限额\n已使用 14%",
    },
  },
  {
    name: "geminiapp_en",
    script: "geminiAppScanJS",
    handler: "agentWidgetGA",
    env: {
      host: "gemini.google.com",
      href: "https://gemini.google.com/usage?hl=en",
      innerText: "Google AI Ultra\nCurrent usage\n40% used\nResets in 2 hours\nWeekly limit\n18% used\nResets Jan 20 10:30 AM",
    },
  },
  {
    name: "geminiapp_no_quota_signed_out",
    script: "geminiAppScanJS",
    handler: "agentWidgetGA",
    env: {
      host: "accounts.google.com",
      href: "https://accounts.google.com/signin",
      innerText: "Sign in with Google",
    },
  },
  {
    name: "geminiapp_no_quota_page",
    script: "geminiAppScanJS",
    handler: "agentWidgetGA",
    env: {
      host: "gemini.google.com",
      href: "https://gemini.google.com/app",
      innerText: "Welcome to Gemini App settings page without limits.",
    },
  },
  {
    name: "geminiapp_abnormal",
    script: "geminiAppScanJS",
    handler: "agentWidgetGA",
    env: {
      host: "gemini.google.com",
      href: "https://gemini.google.com/usage?hl=en",
      innerText: "Current usage\n130% used\nWeekly limit\n999% used",
    },
  },

  // 4. Cursor
  {
    name: "cursor_api_en",
    script: "cursorFetchSummaryJS",
    handler: "agentWidgetCursor",
    env: {
      host: "cursor.com",
      fetchResponse: {
        ok: true,
        status: 200,
        body: {
          membershipType: "pro",
          billingCycleEnd: "2027-02-01T00:00:00Z",
          individualUsage: { plan: { used: 800, limit: 2000, remaining: 1200, totalPercentUsed: 40 } },
        },
      },
    },
  },
  {
    name: "cursor_dom_zh",
    script: "cursorFetchSummaryJS",
    handler: "agentWidgetCursor",
    env: {
      host: "cursor.com",
      fetchResponse: { ok: true, status: 200, body: {} },
      innerText: "套餐用量概览\n本月已用 45.5% 额度",
    },
  },
  {
    name: "cursor_dom_en",
    script: "cursorFetchSummaryJS",
    handler: "agentWidgetCursor",
    env: {
      host: "cursor.com",
      fetchResponse: { ok: true, status: 200, body: {} },
      innerText: "Billing Overview\nIncluded Usage: 32.5% used",
    },
  },
  {
    name: "cursor_no_quota_unauth",
    script: "cursorFetchSummaryJS",
    handler: "agentWidgetCursor",
    env: {
      host: "cursor.com",
      fetchResponse: { ok: false, status: 401, body: {} },
    },
  },
  {
    name: "cursor_no_quota_dom",
    script: "cursorFetchSummaryJS",
    handler: "agentWidgetCursor",
    env: {
      host: "cursor.com",
      fetchResponse: { ok: true, status: 200, body: {} },
      innerText: "Cursor Billing Page without percentage numbers",
    },
  },
  {
    name: "cursor_abnormal",
    script: "cursorFetchSummaryJS",
    handler: "agentWidgetCursor",
    env: {
      host: "cursor.com",
      fetchResponse: { ok: true, status: 200, body: {} },
      innerText: "Billing Overview\n180% used\nIncluded Usage abc%",
    },
  },

  // 5. Windsurf
  {
    name: "windsurf_zh",
    script: "windsurfScanJS",
    handler: "agentWidgetWS",
    env: {
      href: "https://windsurf.com/subscription/usage",
      innerText: "Windsurf 订阅用量页面\n每日额度已用 25%\n每周额度已用 40%",
    },
  },
  {
    name: "windsurf_en",
    script: "windsurfScanJS",
    handler: "agentWidgetWS",
    env: {
      href: "https://windsurf.com/subscription/usage",
      innerText: "Windsurf Pro Plan\nDaily Quota 30% used\nWeekly Limit 60% remaining\nFlex Credits $14.50",
    },
  },
  {
    name: "windsurf_en_credits",
    script: "windsurfScanJS",
    handler: "agentWidgetWS",
    env: {
      href: "https://windsurf.com/subscription/usage",
      innerText: "Windsurf Teams\n250 / 1,000 prompt credits",
    },
  },
  {
    name: "windsurf_no_quota",
    script: "windsurfScanJS",
    handler: "agentWidgetWS",
    env: {
      href: "https://windsurf.com/subscription/usage",
      innerText: "Welcome to Windsurf account overview without quota details.",
    },
  },
  {
    name: "windsurf_abnormal",
    script: "windsurfScanJS",
    handler: "agentWidgetWS",
    env: {
      href: "https://windsurf.com/subscription/usage",
      innerText: "Windsurf Pro\nDaily Quota 150% used\nWeekly Limit 200% remaining\n900 / 0 prompt credits",
    },
  },

  // 6. Trae
  {
    name: "trae_zh",
    script: "traeScanJS",
    handler: "agentWidgetTrae",
    env: {
      href: "https://www.trae.cn/account-setting#usage",
      innerText: "Trae Pro 账户设置\n快速请求 120 / 600\n本月已用 20%",
    },
  },
  {
    name: "trae_zh_rem_pct",
    script: "traeScanJS",
    handler: "agentWidgetTrae",
    env: {
      href: "https://www.trae.cn/account-setting#usage",
      innerText: "Trae Pro 账户设置\n月度额度剩余 65%",
    },
  },
  {
    name: "trae_en",
    script: "traeScanJS",
    handler: "agentWidgetTrae",
    env: {
      href: "https://www.trae.ai/account-setting#usage",
      innerText: "Trae Ultra Billing\n$7.50 / $20.00\n150 / 600 Fast Requests",
    },
  },
  {
    name: "trae_no_quota",
    script: "traeScanJS",
    handler: "agentWidgetTrae",
    env: {
      href: "https://www.trae.ai/account-setting",
      innerText: "Trae account settings page with no usage metrics shown.",
    },
  },
  {
    name: "trae_abnormal",
    script: "traeScanJS",
    handler: "agentWidgetTrae",
    env: {
      href: "https://www.trae.ai/account-setting#usage",
      innerText: "Trae Account\n$50 / $10\n700 / 600 Fast Requests\n140% used",
    },
  },

  // 7. Muse (checkAuthJS + scanSubPageJS)
  {
    name: "muse_auth_token",
    script: "museCheckAuthJS",
    handler: "agentWidgetMuse",
    env: {
      hostname: "muse.ai",
      fetchResponse: { ok: true, status: 200, body: { access_token: "fake-muse-token-1234567890" } },
    },
  },
  {
    name: "muse_auth_ok_no_token",
    script: "museCheckAuthJS",
    handler: "agentWidgetMuse",
    env: {
      hostname: "muse.ai",
      fetchResponse: { ok: true, status: 200, body: { ok: true } },
    },
  },
  {
    name: "muse_auth_unauth",
    script: "museCheckAuthJS",
    handler: "agentWidgetMuse",
    env: {
      hostname: "muse.ai",
      fetchResponse: { ok: false, status: 401, body: "" },
    },
  },
  {
    name: "muse_auth_wrong_host",
    script: "museCheckAuthJS",
    handler: "agentWidgetMuse",
    env: {
      hostname: "other.example.com",
      fetchResponse: { ok: true, status: 200, body: { access_token: "fake-muse-token-1234567890" } },
    },
  },
  {
    name: "muse_auth_fetch_err",
    script: "museCheckAuthJS",
    handler: "agentWidgetMuse",
    env: {
      hostname: "muse.ai",
      fetchReject: "network offline",
    },
  },
  {
    name: "muse_sub_next_f",
    script: "museScanSubPageJS",
    handler: "agentWidgetMuse",
    env: {
      hostname: "muse.ai",
      pathname: "/subscriptions",
      nextF: [[1, '5:{"subscription":{"tier":{"name":"Muse Pro"},"usage":{"state":"METERED","percent_used":34}}}']],
    },
  },
  {
    name: "muse_sub_script_tag",
    script: "museScanSubPageJS",
    handler: "agentWidgetMuse",
    env: {
      hostname: "muse.ai",
      pathname: "/subscriptions",
      scripts: ['window.__data = {"percentUsed":48,"quotaStatus":"NORMAL","resetsAt":1800086400};'],
    },
  },
  {
    name: "muse_sub_dom_zh",
    script: "museScanSubPageJS",
    handler: "agentWidgetMuse",
    env: {
      hostname: "muse.ai",
      pathname: "/subscriptions",
      innerText: "当前订阅用量\n本月已用 42% 额度",
    },
  },
  {
    name: "muse_sub_dom_en",
    script: "museScanSubPageJS",
    handler: "agentWidgetMuse",
    env: {
      hostname: "muse.ai",
      pathname: "/subscriptions",
      innerText: "Subscription Usage\n61% used this period",
    },
  },
  {
    name: "muse_sub_no_quota",
    script: "museScanSubPageJS",
    handler: "agentWidgetMuse",
    env: {
      hostname: "muse.ai",
      pathname: "/subscriptions",
      innerText: "Manage your Muse subscription settings here.",
    },
  },
  {
    name: "muse_sub_abnormal",
    script: "museScanSubPageJS",
    handler: "agentWidgetMuse",
    env: {
      hostname: "muse.ai",
      pathname: "/subscriptions",
      innerText: "Subscription Usage\n155% used\n已用 999%",
    },
  },
];

async function runAllCases(scripts) {
  const results = {};
  for (const c of CASES) {
    results[c.name] = await runInSandbox(scripts[c.script], c.handler, c.env);
  }
  return results;
}

if (process.env.RECORD_JS_BASELINE === "1") {
  const raw = JSON.parse(fs.readFileSync(RAW_BASELINE, "utf8"));
  const results = await runAllCases(raw);
  fs.writeFileSync(RUN_BASELINE, JSON.stringify(results, null, 2) + "\n", "utf8");
  console.log("Recorded", Object.keys(results).length, "JS baseline cases to", RUN_BASELINE);
} else {
  const rawExpected = JSON.parse(fs.readFileSync(RAW_BASELINE, "utf8"));
  const runExpected = JSON.parse(fs.readFileSync(RUN_BASELINE, "utf8"));
  const extracted = extractSwiftRawStrings(fs.readFileSync(SCRIPTS_SWIFT, "utf8"));

  test("8 段网页脚本搬家前后逐字完全一致", () => {
    for (const key of SCRIPT_KEYS) {
      assert.strictEqual(extracted[key], rawExpected[key], `${key} 与搬家前原文不一致`);
    }
  });

  test("8 段网页脚本在 Node 沙箱中与搬家前基线一致", async () => {
    const actual = await runAllCases(extracted);
    assert.deepStrictEqual(actual, runExpected);
  });
}
