// 8 段网页脚本的专项行为测试（所有期望值均手工推算，不依赖录制基线）。
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import vm from "node:vm";

const TESTS_DIR = path.dirname(new URL(import.meta.url).pathname);
const ROOT = path.resolve(TESTS_DIR, "..");
const SCRIPTS_SWIFT = path.join(ROOT, "Sources", "WebQuotaScripts.swift");

// 固定 UTC 时间：2027-01-15T08:00:00Z（星期五）
const FIXED_NOW_MS = 1_800_000_000_000;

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
    out[key] = body
      .split("\n")
      .map((ln) => (ln === "" ? "" : ln.slice(indent.length)))
      .join("\n");
  }
  return out;
}

function makeFixedDateClass(nowMs) {
  const RealDate = Date;
  return class FixedDate extends RealDate {
    constructor(...args) {
      if (args.length === 0) super(nowMs);
      else super(...args);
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
    if (env.fetchReject) throw new Error(env.fetchReject);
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
  for (let i = 0; i < 6; i += 1) {
    await new Promise((resolve) => setImmediate(resolve));
  }
  return messages;
}

const scripts = extractSwiftRawStrings(fs.readFileSync(SCRIPTS_SWIFT, "utf8"));

// ── 1. Gemini App：PM、中午/半夜 12 点、tomorrow、星期几、跨年、Free 套餐、Upgrade 旁边的套餐名 ──

test("1a. Gemini App: PM 与中午 12 点（12:00 PM）", async () => {
  const msgs = await runInSandbox(scripts.geminiAppScanJS, "agentWidgetGA", {
    host: "gemini.google.com",
    innerText: "Current usage\n20% used\nResets 3:30 PM\nWeekly limit\n10% used\nResets 12:00 PM",
  });
  assert.deepStrictEqual(msgs, [
    {
      type: "ga_usage",
      payload: {
        five_used: 20,
        five_reset: 1800027000, // 2027-01-15 15:30:00Z
        week_used: 10,
        week_reset: 1800014400, // 2027-01-15 12:00:00Z
        plan: "",
      },
    },
  ]);
});

test("1b. Gemini App: 半夜 12 点（12:00 AM -> 次日 00:00）与 tomorrow", async () => {
  const msgs = await runInSandbox(scripts.geminiAppScanJS, "agentWidgetGA", {
    host: "gemini.google.com",
    innerText: "Current usage\n35% used\nResets 12:00 AM\nWeekly limit\n15% used\nResets tomorrow at 9:15 AM",
  });
  assert.deepStrictEqual(msgs, [
    {
      type: "ga_usage",
      payload: {
        five_used: 35,
        five_reset: 1800057600, // 2027-01-16 00:00:00Z
        week_used: 15,
        week_reset: 1800090900, // 2027-01-16 09:15:00Z
        plan: "",
      },
    },
  ]);
});

test("1c. Gemini App: 星期几（未来周一 & 当天已过时刻的周五顺延 7 天）", async () => {
  const msgs = await runInSandbox(scripts.geminiAppScanJS, "agentWidgetGA", {
    host: "gemini.google.com",
    innerText: "Current usage\n50% used\nResets Mon at 10:00 AM\nWeekly limit\n25% used\nResets Fri at 7:00 AM",
  });
  assert.deepStrictEqual(msgs, [
    {
      type: "ga_usage",
      payload: {
        five_used: 50,
        five_reset: 1800266400, // 2027-01-18 10:00:00Z
        week_used: 25,
        week_reset: 1800601200, // 2027-01-22 07:00:00Z
        plan: "",
      },
    },
  ]);
});

test("1d. Gemini App: 跨年日期（当前 2027-01-15，Jan 5 推算到 2028-01-05）", async () => {
  const msgs = await runInSandbox(scripts.geminiAppScanJS, "agentWidgetGA", {
    host: "gemini.google.com",
    innerText: "Current usage\n60% used\nResets Jan 5, 2:00 PM",
  });
  assert.deepStrictEqual(msgs, [
    {
      type: "ga_usage",
      payload: {
        five_used: 60,
        five_reset: 1830693600, // 2028-01-05 14:00:00Z
        week_used: null,
        week_reset: null,
        plan: "",
      },
    },
  ]);
});

test("1e. Gemini App: Free 套餐与 Upgrade 旁边的套餐名不误判", async () => {
  const freeMsgs = await runInSandbox(scripts.geminiAppScanJS, "agentWidgetGA", {
    host: "gemini.google.com",
    innerText: "Get 5x more usage with AI Plus\nCurrent usage\n10% used",
  });
  assert.deepStrictEqual(freeMsgs, [
    {
      type: "ga_usage",
      payload: { five_used: 10, five_reset: null, week_used: null, week_reset: null, plan: "Gemini · Free" },
    },
  ]);

  const upgradeMsgs = await runInSandbox(scripts.geminiAppScanJS, "agentWidgetGA", {
    host: "gemini.google.com",
    innerText: "Upgrade to Google AI Ultra for higher limits\nCurrent usage\n25% used",
  });
  assert.deepStrictEqual(upgradeMsgs, [
    {
      type: "ga_usage",
      payload: { five_used: 25, five_reset: null, week_used: null, week_reset: null, plan: "" },
    },
  ]);
});

// ── 2. Windsurf：Daily 写 left/remaining、只有一个总百分比、已用大于上限 ──

test("2a. Windsurf: Daily 写 left 和 remaining 换算为已用", async () => {
  const leftMsgs = await runInSandbox(scripts.windsurfScanJS, "agentWidgetWS", {
    href: "https://windsurf.com/subscription/usage",
    innerText: "Windsurf Pro Account\nDaily Quota: 25% left",
  });
  assert.deepStrictEqual(leftMsgs, [
    {
      type: "ws_usage",
      payload: { day_used: 75, week_used: null, gen_used: null, balance: null, plan: "Windsurf Pro", url: "https://windsurf.com/subscription/usage" },
    },
  ]);

  const remMsgs = await runInSandbox(scripts.windsurfScanJS, "agentWidgetWS", {
    href: "https://windsurf.com/subscription/usage",
    innerText: "Windsurf Pro Account\nDaily Limit 35% remaining",
  });
  assert.deepStrictEqual(remMsgs, [
    {
      type: "ws_usage",
      payload: { day_used: 65, week_used: null, gen_used: null, balance: null, plan: "Windsurf Pro", url: "https://windsurf.com/subscription/usage" },
    },
  ]);
});

test("2b. Windsurf: 只有一个总百分比（used 与 remaining）", async () => {
  const usedMsgs = await runInSandbox(scripts.windsurfScanJS, "agentWidgetWS", {
    href: "https://windsurf.com/subscription/usage",
    innerText: "Windsurf Pro Plan\nMonthly summary: 40% used",
  });
  assert.deepStrictEqual(usedMsgs, [
    {
      type: "ws_usage",
      payload: { day_used: null, week_used: null, gen_used: 40, balance: null, plan: "Windsurf Pro", url: "https://windsurf.com/subscription/usage" },
    },
  ]);

  const remMsgs = await runInSandbox(scripts.windsurfScanJS, "agentWidgetWS", {
    href: "https://windsurf.com/subscription/usage",
    innerText: "Windsurf Pro Plan\nMonthly summary: 70% remaining",
  });
  assert.deepStrictEqual(remMsgs, [
    {
      type: "ws_usage",
      payload: { day_used: null, week_used: null, gen_used: 30, balance: null, plan: "Windsurf Pro", url: "https://windsurf.com/subscription/usage" },
    },
  ]);
});

test("2c. Windsurf: 积分已用大于上限时不发消息", async () => {
  const msgs = await runInSandbox(scripts.windsurfScanJS, "agentWidgetWS", {
    href: "https://windsurf.com/subscription/usage",
    innerText: "Windsurf Pro Plan\n1,200 / 1,000 prompt credits",
  });
  assert.deepStrictEqual(msgs, []);
});

// ── 3. 带逗号的数字（≥ 1,000）：WorkBuddy、GrokBot、Windsurf 余额、Trae 美元和次数 ──

test("3a. 带逗号数字: WorkBuddy 四种匹配分支（≥ 1,000）", async () => {
  const m1 = await runInSandbox(scripts.workBuddyScanJS, "agentWidgetWB", {
    href: "https://www.codebuddy.cn/usage",
    innerText: "WorkBuddy 账号概览\n剩余 1,250 / 5,000 积分",
  });
  assert.deepStrictEqual(m1, [
    { type: "credits", payload: { remaining: 1250, total: 5000, remaining_pct: null, url: "https://www.codebuddy.cn/usage" } },
  ]);

  const m2 = await runInSandbox(scripts.workBuddyScanJS, "agentWidgetWB", {
    href: "https://www.codebuddy.cn/usage",
    innerText: "WorkBuddy 账号概览\n已使用 1,200 / 4,500 积分",
  });
  assert.deepStrictEqual(m2, [
    { type: "credits", payload: { remaining: 3300, total: 4500, remaining_pct: null, url: "https://www.codebuddy.cn/usage" } },
  ]);

  const m3 = await runInSandbox(scripts.workBuddyScanJS, "agentWidgetWB", {
    href: "https://www.codebuddy.cn/usage",
    innerText: "WorkBuddy 账号概览\n剩余积分 2,345.5",
  });
  assert.deepStrictEqual(m3, [
    { type: "credits", payload: { remaining: 2345.5, total: null, remaining_pct: null, url: "https://www.codebuddy.cn/usage" } },
  ]);

  const m4 = await runInSandbox(scripts.workBuddyScanJS, "agentWidgetWB", {
    href: "https://www.codebuddy.cn/usage",
    innerText: "WorkBuddy 账号概览\n1,500 积分 / 3,000",
  });
  assert.deepStrictEqual(m4, [
    { type: "credits", payload: { remaining: 1500, total: 3000, remaining_pct: null, url: "https://www.codebuddy.cn/usage" } },
  ]);
});

test("3b. 带逗号数字: GrokBot 与 Windsurf 余额（≥ 1,000）", async () => {
  const gbMsgs = await runInSandbox(scripts.grokBotScanJS, "agentWidgetGB", {
    href: "https://grok.com/dashboard",
    innerText: "Grok Plus Dashboard\nAdditional Usage $1,250.75",
  });
  assert.deepStrictEqual(gbMsgs, [
    {
      type: "grok_usage",
      payload: { used_pct: null, remaining_pct: null, balance: 1250.75, plan: "Grok Plus", url: "https://grok.com/dashboard" },
    },
  ]);

  const wsMsgs = await runInSandbox(scripts.windsurfScanJS, "agentWidgetWS", {
    href: "https://windsurf.com/subscription/usage",
    innerText: "Windsurf Max Plan\nExtra Usage $1,420.50",
  });
  assert.deepStrictEqual(wsMsgs, [
    {
      type: "ws_usage",
      payload: { day_used: null, week_used: null, gen_used: null, balance: 1420.5, plan: "Windsurf Max", url: "https://windsurf.com/subscription/usage" },
    },
  ]);
});

test("3c. 带逗号数字: Trae 美元和次数（均 ≥ 1,000）", async () => {
  const msgs = await runInSandbox(scripts.traeScanJS, "agentWidgetTrae", {
    href: "https://www.trae.ai/account-setting#usage",
    innerText: "Trae Pro Billing\n$1,250.00 / $2,000.00\n1,200 / 3,000 Fast Requests",
  });
  assert.deepStrictEqual(msgs, [
    {
      type: "trae_usage",
      payload: {
        used_pct: 62.5,
        rem_req: 1800,
        tot_req: 3000,
        balance: 750,
        plan: "Trae Pro",
        url: "https://www.trae.ai/account-setting#usage",
      },
    },
  ]);
});

// ── 4. GrokBot：只有 remaining，没有 used ──

test("4. GrokBot: 只有 remaining 没有 used（英文 & 中文）", async () => {
  const enMsgs = await runInSandbox(scripts.grokBotScanJS, "agentWidgetGB", {
    href: "https://grok.com/dashboard",
    innerText: "Grok Premium Dashboard\nSummary: 72.5% remaining\nCycle active",
  });
  assert.deepStrictEqual(enMsgs, [
    {
      type: "grok_usage",
      payload: { used_pct: 27.5, remaining_pct: 72.5, balance: null, plan: "Grok Premium", url: "https://grok.com/dashboard" },
    },
  ]);

  const zhMsgs = await runInSandbox(scripts.grokBotScanJS, "agentWidgetGB", {
    href: "https://grok.com/dashboard",
    innerText: "Grok 面板概览\n当前剩余 65%\n周期正常",
  });
  assert.deepStrictEqual(zhMsgs, [
    {
      type: "grok_usage",
      payload: { used_pct: 35, remaining_pct: 65, balance: null, plan: "", url: "https://grok.com/dashboard" },
    },
  ]);
});

// ── 5. Cursor：接口只返回 individualUsage ──

test("5. Cursor: 接口只返回 individualUsage 也能发 cursor_summary", async () => {
  const body = { individualUsage: { plan: { used: 400, limit: 1000 } } };
  const msgs = await runInSandbox(scripts.cursorFetchSummaryJS, "agentWidgetCursor", {
    host: "cursor.com",
    fetchResponse: { ok: true, status: 200, body },
  });
  assert.deepStrictEqual(msgs, [{ type: "cursor_summary", payload: body }]);
});

// ── 6. Muse：令牌太短、scanSubPageJS 在别的网站上运行 ──

test("6a. Muse: 令牌长度不超过 16 时不发 token，回退 auth_state", async () => {
  const msgs = await runInSandbox(scripts.museCheckAuthJS, "agentWidgetMuse", {
    hostname: "muse.ai",
    fetchResponse: { ok: true, status: 200, body: { access_token: "short-tok-16char" } },
  });
  assert.deepStrictEqual(msgs, [{ type: "auth_state", payload: { authenticated: true, status: 200 } }]);
});

test("6b. Muse: scanSubPageJS 在非 muse.ai 网站上运行不发任何消息", async () => {
  const msgs = await runInSandbox(scripts.museScanSubPageJS, "agentWidgetMuse", {
    hostname: "other.example.com",
    pathname: "/subscriptions",
    nextF: [[1, '5:{"subscription":{"usage":{"state":"METERED","percent_used":34}}}']],
    scripts: ['{"percentUsed":48,"quotaStatus":"NORMAL"}'],
    innerText: "Subscription Usage\n45% used",
  });
  assert.deepStrictEqual(msgs, []);
});

// ── 7. Trae：已用超过上限但不到 1.5 倍，余额应该是 0 ──

test("7. Trae: 已用超过上限但不到 1.5 倍时，used_pct=100 且 balance=0", async () => {
  const msgs = await runInSandbox(scripts.traeScanJS, "agentWidgetTrae", {
    href: "https://www.trae.ai/account-setting#usage",
    innerText: "Trae Pro Billing\n$25.00 / $20.00",
  });
  assert.deepStrictEqual(msgs, [
    {
      type: "trae_usage",
      payload: {
        used_pct: 100,
        rem_req: null,
        tot_req: null,
        balance: 0,
        plan: "Trae Pro",
        url: "https://www.trae.ai/account-setting#usage",
      },
    },
  ]);
});
