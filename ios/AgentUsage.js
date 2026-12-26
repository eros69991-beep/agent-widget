// Agent 额度小组件（iPhone · Scriptable）
// 数据来源：电脑（Mac 或 Windows）同步到 iCloud 云盘的 agent-usage.json；也可以开启“手机直连”，不靠电脑直接查 Codex / Claude
// 画成苹果电量风格的圆环
// 用法见 README 的「iPhone 小组件」一节：在 Scriptable 里新建脚本，粘贴本文件全部内容 → 主屏幕添加 Scriptable 小组件 → 选这个脚本

// 界面语言：手机语言是中文就显示中文，否则显示英文
const IS_ZH = (() => { try { return String((Device.preferredLanguages() || [])[0] || Device.language() || "").toLowerCase().startsWith("zh") } catch (e) { return true } })()
function i18n(zh, en) { return IS_ZH ? zh : en }

// ===================== 欢迎语（想改就改引号里的字） =====================
// medium：中号小组件底部那一行，每家一句，只显示出现在小组件里的那几家
// lock  ：锁屏日期那一行，几句每小时轮换一次（锁屏地方小，尽量短）
// 不想要哪句，把引号里清空就行，比如  medium: ""
// 注意：引号要用英文的 " "，每行末尾的逗号不要删
const GREETINGS = {
  claude: { medium: "今天上班辛苦了，要不要泡一下脚？", lock: "✳ 上班辛苦了，泡个脚？" },
  gemini: { medium: "恭迎神临", lock: "✦ 恭迎神临" },
  codex:  { medium: "代码交给我", lock: "◈ 代码交给我" },
}

// English greetings (used when your iPhone language isn't Chinese). Change the text inside the quotes if you like.
const GREETINGS_EN = {
  claude: { medium: "Long day? Time to put your feet up.", lock: "✳ Long day? Feet up." },
  gemini: { medium: "Welcome back", lock: "✦ Welcome back" },
  codex:  { medium: "Leave the code to me", lock: "◈ Code's on me" },
}
const SAY = IS_ZH ? GREETINGS : GREETINGS_EN

let data = {}
try {
  // 优先读文件书签 AgentWidget（iCloud 云盘/AgentWidget）
  const lm = FileManager.local()
  let path = null
  try { path = lm.joinPath(lm.bookmarkedPath("AgentWidget"), "agent-usage.json") } catch (e) {}
  let fm = lm
  if (!path || !lm.fileExists(path)) {
    fm = FileManager.iCloud()
    path = fm.joinPath(fm.documentsDirectory(), "agent-usage.json")
  }
  if (fm.fileExists(path)) {
    try { await fm.downloadFileFromiCloud(path) } catch (e) {}
    data = JSON.parse(fm.readString(path) || "{}") || {}
  }
} catch (e) {}
if (!data) data = {}

// 小组件在后台可能读不到书签文件夹：在 App 里运行、读到数据时，顺手存一份到 Scriptable 自己的 iCloud 文件夹，
// 小组件读不到书签时就读这份（电脑端如果能看到 Scriptable 文件夹，也会直接往这里写最新数据）
try {
  if (!config.runsInWidget && Object.keys(data).length > 0) {
    const cf = FileManager.iCloud()
    cf.writeString(cf.joinPath(cf.documentsDirectory(), "agent-usage.json"), JSON.stringify(data))
  }
} catch (e) {}

// ===================== 手机直连（不靠电脑） =====================
// Codex ：在 App 里登录一次 ChatGPT，网页的访问令牌会存进这台手机的钥匙串（只在本机，不发到别处），
//         小组件在后台用它直接查额度。令牌大约 10 天过期，过期后打开 Scriptable 运行一次本脚本就会续上。
// Claude：claude.ai 的登录凭证网页脚本读不到，所以只在 App 里运行本脚本时，通过已登录的网页查一次，存下来给小组件用。
// Gemini：数据在电脑上开着的 Antigravity 里，手机拿不到，只能靠电脑同步。
// 电脑同步的数据和手机自己查到的数据，哪份更新就用哪份。
const KEY_TOKEN = "agentwidget.codex.token"
const KEY_ACCOUNT = "agentwidget.codex.account"
const KEY_CLAUDE_ON = "agentwidget.claude.on"
const phoneFM = FileManager.iCloud()
const phonePath = phoneFM.joinPath(phoneFM.documentsDirectory(), "agent-usage-phone.json")
const prefsPath = phoneFM.joinPath(phoneFM.documentsDirectory(), "agent-prefs.json")

function loadPrefs() {
  try {
    if (phoneFM.fileExists(prefsPath)) return JSON.parse(phoneFM.readString(prefsPath)) || {}
  } catch (e) {}
  return {}
}
function savePrefs(p) {
  try { phoneFM.writeString(prefsPath, JSON.stringify(p)) } catch (e) {}
}
let prefs = loadPrefs()

function loadPhone() {
  try {
    if (phoneFM.fileExists(phonePath)) return JSON.parse(phoneFM.readString(phonePath)) || {}
  } catch (e) {}
  return {}
}
function savePhone(p) {
  try { phoneFM.writeString(phonePath, JSON.stringify(p)) } catch (e) {}
}

// 读 JWT 里的过期时间（只看有效期，不显示令牌本身）
function tokenExpiry(token) {
  try {
    let b = token.split(".")[1].replace(/-/g, "+").replace(/_/g, "/")
    while (b.length % 4) b += "="
    const p = JSON.parse(Data.fromBase64String(b).toRawString())
    return p.exp || null
  } catch (e) { return null }
}

// Codex 返回 → 和电脑版一样的格式：按窗口长度归类，一天以内算 5 小时，更长的算每周
function codexWindows(d) {
  const out = {}
  const rl = (d && d.rate_limit) || {}
  for (const k of ["primary_window", "secondary_window"]) {
    const w = rl[k]
    if (!w || num(w.used_percent) == null) continue
    const secs = num(w.limit_window_seconds) || 0
    let reset = num(w.reset_at)
    if (reset == null && num(w.reset_after_seconds) != null) reset = Date.now() / 1000 + num(w.reset_after_seconds)
    if (reset != null && reset > 1e12) reset = reset / 1000
    out[secs && 86400 >= secs ? "five_hour" : "weekly"] = { used_percentage: num(w.used_percent), resets_at: reset }
  }
  return out
}

// Claude 返回 → 和电脑版一样的格式
function claudeWindows(d) {
  const out = {}
  for (const k of ["five_hour", "seven_day"]) {
    const w = d && d[k]
    if (!w || num(w.utilization) == null) continue
    const t = w.resets_at ? Date.parse(w.resets_at) : NaN
    out[k] = { used_percentage: num(w.utilization), resets_at: isNaN(t) ? null : t / 1000 }
  }
  return out
}

// 在已登录的网页里执行的查询代码：结果写进 window.__agentResult，脚本每半秒读一次
const CLAUDE_JS = `
(function () {
  window.__agentResult = null
  const done = function (s) { window.__agentResult = s }
  const i18n = function (zh, en) { return ${IS_ZH} ? zh : en }   // 网页里用不了外面的 i18n，要自带一个
  ;(async function () {
    try {
      const r = await fetch('/api/organizations', { credentials: 'include' })
      if (r.status !== 200) { done(JSON.stringify({ err: i18n('没有登录 Claude（', 'Not signed in to Claude (') + r.status + i18n('）', ')') })); return }
      const orgs = await r.json()
      for (const o of orgs) {
        const u = await fetch('/api/organizations/' + o.uuid + '/usage', { credentials: 'include' })
        if (u.status === 200) { done(JSON.stringify({ ok: true, usage: await u.json() })); return }
      }
      done(JSON.stringify({ err: i18n('没有找到额度（需要 Pro / Max 订阅）', 'No quota found (needs a Pro or Max plan)') }))
    } catch (e) { done(JSON.stringify({ err: String(e) })) }
  })()
  return 'started'
})()
`

const CODEX_JS = `
(function () {
  window.__agentResult = null
  const done = function (s) { window.__agentResult = s }
  const i18n = function (zh, en) { return ${IS_ZH} ? zh : en }   // 网页里用不了外面的 i18n，要自带一个
  ;(async function () {
    try {
      const s = await fetch('/api/auth/session', { credentials: 'include' })
      const sj = await s.json()
      if (!sj || !sj.accessToken) { done(JSON.stringify({ err: i18n('没有登录 ChatGPT', 'Not signed in to ChatGPT') })); return }
      const h = { Authorization: 'Bearer ' + sj.accessToken, Accept: 'application/json' }
      if (sj.account && sj.account.id) h['ChatGPT-Account-Id'] = sj.account.id
      const u = await fetch('/backend-api/wham/usage', { headers: h, credentials: 'include' })
      if (u.status !== 200) { done(JSON.stringify({ err: i18n('额度接口 ', 'Usage API ') + u.status })); return }
      const d = await u.json()
      done(JSON.stringify({ ok: true, plan: d.plan_type, rate_limit: d.rate_limit, token: sj.accessToken, account: (sj.account && sj.account.id) || '' }))
    } catch (e) { done(JSON.stringify({ err: String(e) })) }
  })()
  return 'started'
})()
`

async function webQuery(url, js) {
  const wv = new WebView()
  try {
    await wv.loadURL(url)
    await wv.evaluateJavaScript(js, false)
    for (let i = 0; 30 > i; i++) {   // 最多等 15 秒
      await new Promise(function (r) { Timer.schedule(500, false, r) })
      const out = await wv.evaluateJavaScript("window.__agentResult || ''", false)
      if (out) return JSON.parse(out)
    }
    return { err: i18n("等了 15 秒没有结果", "No result after 15 seconds") }
  } catch (e) {
    return { err: i18n("网页打不开：", "Couldn't open the page: ") + e }
  }
}

// 不开网页，用钥匙串里的令牌直接查 Codex（小组件在后台用这个）
async function codexDirect() {
  if (!Keychain.contains(KEY_TOKEN)) return null
  const token = Keychain.get(KEY_TOKEN)
  const exp = tokenExpiry(token)
  if (exp && Date.now() / 1000 > exp) return { expired: true }
  const r = new Request("https://chatgpt.com/backend-api/wham/usage")
  r.timeoutInterval = 10
  r.headers = { Authorization: "Bearer " + token, Accept: "application/json", "User-Agent": "codex-cli" }
  const acc = Keychain.contains(KEY_ACCOUNT) ? Keychain.get(KEY_ACCOUNT) : ""
  if (acc) r.headers["ChatGPT-Account-Id"] = acc
  try {
    const d = await r.loadJSON()
    const code = r.response ? r.response.statusCode : 0
    if (code === 401) return { expired: true }
    if (code !== 200) return { err: i18n("直连 ", "Direct ") + code }
    const w = codexWindows(d)
    return Object.keys(w).length ? { ok: true, plan: d.plan_type, windows: w } : { err: i18n("返回里没有额度", "No quota in the response") }
  } catch (e) { return { err: String(e) } }
}

async function refreshCodexWeb(phone) {
  const x = await webQuery("https://chatgpt.com/", CODEX_JS)
  if (x && x.token) {
    Keychain.set(KEY_TOKEN, x.token)
    Keychain.set(KEY_ACCOUNT, x.account || "")
    delete x.token
  }
  if (x && x.ok) {
    const w = codexWindows(x)
    if (Object.keys(w).length) phone.codex = Object.assign({ updated: Date.now() / 1000, source: "phone", plan: x.plan }, w)
  }
  return x
}

async function refreshClaudeWeb(phone) {
  const c = await webQuery("https://claude.ai/", CLAUDE_JS)
  if (c && c.ok) {
    const w = claudeWindows(c.usage)
    if (Object.keys(w).length) phone.claude = Object.assign({ updated: Date.now() / 1000, source: "phone" }, w)
  }
  return c
}

async function showLogin(url) {
  const wv = new WebView()
  await wv.loadURL(url)
  await wv.present(true)   // 全屏打开，登录完点左上角关掉
}

async function tell(title, msg) {
  const a = new Alert()
  a.title = title
  a.message = msg
  a.addAction(i18n("好", "OK"))
  await a.present()
}

let phone = loadPhone()
let phoneNotice = ""
if (config.runsInWidget) {
  // 小组件在后台：只能用令牌直连 Codex（Claude 的网页登录在小组件里拿不到）
  const r = await codexDirect()
  if (r && r.ok) {
    phone.codex = Object.assign({ updated: Date.now() / 1000, source: "phone", plan: r.plan }, r.windows)
    savePhone(phone)
  } else if (r && r.expired) {
    phoneNotice = i18n("Codex 登录过期了：打开 Scriptable 运行一次 AgentUsage 就会续上", "Codex sign-in expired: open Scriptable and run AgentUsage once to renew it")
  }
} else {
  // 在 App 里运行：先选要做什么
  const codexOn = Keychain.contains(KEY_TOKEN)
  const claudeOn = Keychain.contains(KEY_CLAUDE_ON)
  const isCompactNow = prefs.layout === "compact"
  const a = new Alert()
  a.title = i18n("Agent 额度小组件", "Agent Widget")
  a.message = i18n("排版：", "Layout: ") + (isCompactNow ? i18n("紧凑嵌套双环（每家 1 环）", "Compact (one ring per service)") : i18n("展开分组（自动折行）", "Grouped (wraps automatically)"))
    + i18n("\n手机直连：Codex ", "\nPhone-only: Codex ") + (codexOn ? i18n("已开启", "on") : i18n("未开启", "off")) + i18n("，Claude ", ", Claude ") + (claudeOn ? i18n("已开启", "on") : i18n("未开启", "off"))
  a.addAction(i18n("刷新并预览", "Refresh & Preview"))
  a.addAction(i18n("查看详细刷新时间与省额建议", "Details & Tips"))
  a.addAction(isCompactNow ? i18n("切换排版 → 展开分组（每家 2 环）", "Switch Layout → Grouped (2 rings per service)") : i18n("切换排版 → 紧凑嵌套双环（每家 1 环）", "Switch Layout → Compact (1 ring per service)"))
  a.addAction(i18n("开启 Codex 手机直连（登录 ChatGPT）", "Connect Codex on This Phone (sign in to ChatGPT)"))
  a.addAction(i18n("开启 Claude 手机直连（登录 Claude）", "Connect Claude on This Phone (sign in to Claude)"))
  if (codexOn || claudeOn) a.addDestructiveAction(i18n("关闭手机直连", "Disconnect"))
  a.addCancelAction(i18n("只预览", "Preview Only"))
  const choice = await a.presentSheet()

  if (choice === 1) {
    // 稍后在构建完 PROVIDERS 后展示详情列表
    prefs.__showDetail = true
  }
  if (choice === 2) {
    prefs.layout = isCompactNow ? "grouped" : "compact"
    savePrefs(prefs)
  }
  if (choice === 3) await showLogin("https://chatgpt.com/auth/login")
  if (choice === 4) await showLogin("https://claude.ai/login")
  if (choice === 5) {
    if (Keychain.contains(KEY_TOKEN)) Keychain.remove(KEY_TOKEN)
    if (Keychain.contains(KEY_ACCOUNT)) Keychain.remove(KEY_ACCOUNT)
    if (Keychain.contains(KEY_CLAUDE_ON)) Keychain.remove(KEY_CLAUDE_ON)
    phone = {}
    savePhone(phone)
    await tell(i18n("已关闭手机直连", "Disconnected"), i18n("已删除本机钥匙串里的 Codex 令牌和手机查到的数据。以后只显示电脑同步的数据。", "Deleted the Codex token from this phone's Keychain and the data it fetched. Only data synced from your computer will show from now on."))
  }
  if (choice === 0 || choice === 3 || choice === 4) {
    if (codexOn || choice === 3) {
      const x = await refreshCodexWeb(phone)
      if (choice === 3) {
        if (x && x.ok) {
          const exp = tokenExpiry(Keychain.get(KEY_TOKEN))
          await tell(i18n("Codex 手机直连已开启", "Codex connected on this phone"), i18n("小组件会在后台自己刷新 Codex。", "The widget will refresh Codex in the background.") + (exp ? i18n("\n登录大约在 ", "\nYour sign-in expires around ") + new Date(exp * 1000).toLocaleString() + i18n(" 过期，到时候打开一次 Scriptable 运行 AgentUsage 就会续上。", ". When it does, open Scriptable and run AgentUsage once to renew it.") : ""))
        } else {
          await tell(i18n("没有开启成功", "Couldn't connect"), ((x && x.err) || i18n("未知原因", "Unknown reason")) + i18n("\n请用邮箱登录 ChatGPT 后再试一次。", "\nSign in to ChatGPT with your email and try again."))
        }
      }
    }
    if (claudeOn || choice === 4) {
      const c = await refreshClaudeWeb(phone)
      if (choice === 4) {
        if (c && c.ok) {
          Keychain.set(KEY_CLAUDE_ON, "1")
          await tell(i18n("Claude 手机直连已开启", "Claude connected on this phone"), i18n("Claude 只在打开 Scriptable 运行 AgentUsage 时刷新，小组件显示最近一次的结果。", "Claude only refreshes when you run AgentUsage in Scriptable. The widget shows the latest result."))
        } else {
          await tell(i18n("没有开启成功", "Couldn't connect"), ((c && c.err) || i18n("未知原因", "Unknown reason")) + i18n("\n请用邮箱登录 Claude 后再试一次。", "\nSign in to Claude with your email and try again."))
        }
      }
    }
    savePhone(phone)
  }
}

// 合并：电脑同步的数据和手机查到的数据，哪份更新用哪份
for (const k of ["claude", "codex"]) {
  const p = phone[k], c = data[k]
  if (p && Object.keys(p).length && (!c || !Object.keys(c).length || (num(p.updated) || 0) > (num(c.updated) || 0))) data[k] = p
}

const CLAY = new Color("#D97757")
const BLUE = new Color("#4C8DF6")
const PURPLE = new Color("#9E73FA")     // Antigravity 3P（第三方模型独立桶）
const GAPP_C = new Color("#DB80DB")     // Gemini App（网页 / 桌面）
const GREEN = new Color("#30D158")
const SILVER = new Color("#DCE0EA")     // Codex（ChatGPT）用浅银灰
const RED = new Color("#FF453A")
const TEAL = new Color("#38C7BF")       // Muse
const CURSOR_C = new Color("#8FB8FF")   // Cursor
const WINDSURF_C = new Color("#14CCB8") // Windsurf
const TRAE_C = new Color("#FC5770")     // Trae
const GROK_C = new Color("#F29E40")     // GrokBot
const KIMI_C = new Color("#40B8FF")     // Kimi
const MINIMAX_C = new Color("#FA6B85")  // MiniMax
const GLM_C = new Color("#5C80FA")      // 智谱 GLM
const DEEPSEEK_C = new Color("#4D9EFA") // DeepSeek
const SILICON_C = new Color("#9470FA")  // 硅基流动
const WB_C = new Color("#1FC78F")       // WorkBuddy
const COPILOT_C = new Color("#73DBAD")  // Copilot
const OR_C = new Color("#F5AD3D")       // OpenRouter
const now = Date.now() / 1000

function fmtMoney(v, cur) {
  if (v == null) return ""
  const sym = String(cur || "CNY").toUpperCase() === "CNY" ? "¥" : "$"
  return v >= 100 ? `${sym}${Math.round(v)}` : `${sym}${v.toFixed(1)}`
}

const RESET_GRACE = 30 * 60   // 过了重置时间后，等新数字的时间

// 算一个额度窗口还剩百分之几；null 是不知道，显示"—"。四个端的规则一样，测试都读 tests/quota_window_cases.tsv
function remainingPercent(used, resetAt, updated, nowSec) {
  if (resetAt == null || nowSec <= resetAt) return Math.max(0, Math.min(100, 100 - used))
  // 重置之后查到过，只是没给这个窗口的新数字：说明还没开始用，是满的
  if (updated != null && updated > resetAt) return 100
  // 重置之后一直没查到，时间短就先当作满的，时间长了就不能再猜
  return nowSec - resetAt <= RESET_GRACE ? 100 : null
}

// 数字是不是重置之前查到的：重置过了，之后又没再查到。这时旧的剩余、积分、次数都不能再用
function isFromBeforeReset(resetAt, updated, nowSec) {
  return resetAt != null && nowSec > resetAt && (updated == null || updated <= resetAt)
}

// 有的服务直接给"还剩多少"。重置之后查到过，数字就是真的，照原样用（情况表 tests/quota_left_cases.tsv）
function leftPercent(left, resetAt, updated, nowSec) {
  if (!isFromBeforeReset(resetAt, updated, nowSec)) return left
  return nowSec - resetAt <= RESET_GRACE ? 100 : null
}

// 太久没查到新数字时，note 写多久前更新的，代替倒计时
function windowRing(used, reset, updated) {
  const pct = remainingPercent(used, reset, updated, now)
  return { pct, reset, note: pct == null ? updatedAgo(updated) : null }
}

// 直接给剩余的圆环。valueText 是积分、次数这类文字，重置之前的不能再显示
function leftRing(left, reset, updated, valueText) {
  const pct = left == null ? null : leftPercent(left, reset, updated, now)
  const old = isFromBeforeReset(reset, updated, now)
  return { pct, reset, note: left != null && pct == null ? updatedAgo(updated) : null, valueText: old ? null : (valueText || null) }
}

// 多账号里剩得最多的那个。有文字的（钱、不限、积分）照旧显示：汇总里分不出哪些会重置
function bestRing(best, updated) {
  if (best.value_text) return { pct: num(best.primary_pct), reset: num(best.reset_at), valueText: best.value_text }
  return leftRing(num(best.primary_pct), num(best.reset_at), updated)
}

function updatedAgo(t) {
  if (t == null) return ""
  const m = Math.floor(Math.max(0, now - t) / 60)
  if (m >= 48 * 60) return i18n(`${Math.floor(m / 1440)}天前更新`, `${Math.floor(m / 1440)}d ago`)
  if (m >= 60) return i18n(`${Math.floor(m / 60)}小时前更新`, `${Math.floor(m / 60)}h ago`)
  return i18n(`${m}分钟前更新`, `${m}m ago`)
}

function winObj(d, key) {
  const w = (d || {})[key]
  if (!w || num(w.used_percentage) == null) return null
  const reset = num(w.resets_at)
  const used = num(w.used_percentage)
  return windowRing(used, reset, num(d.updated))
}

function formatExactReset(t) {
  if (t == null) return i18n("暂无重置时间", "No reset time yet")
  if (now >= t) return i18n("已重置", "Reset")
  const d = new Date(t * 1000)
  const today = new Date()
  const pad = n => (n < 10 ? "0" : "") + n
  const hm = `${pad(d.getHours())}:${pad(d.getMinutes())}`
  const sameDay = (a, b) => a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate()
  if (sameDay(d, today)) return i18n(`今天 ${hm}`, `Today ${hm}`)
  const tmr = new Date(today.getTime() + 86400000)
  if (sameDay(d, tmr)) return i18n(`明天 ${hm}`, `Tomorrow ${hm}`)
  return i18n(`${d.getMonth() + 1}月${d.getDate()}日 ${hm}`, `${d.toLocaleDateString('en-US', { month: 'short', day: 'numeric' })}, ${hm}`)
}

function num(v) {
  if (v === null || v === undefined) return null
  const n = Number(v)
  return isNaN(n) ? null : n
}

function countdown(t) {
  if (t == null) return ""
  const s = Math.floor(t - now)
  if (0 >= s) return i18n("已重置", "Reset")
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60)
  if (h >= 24) return i18n(`${Math.floor(h / 24)}天${h % 24}时后`, `${Math.floor(h / 24)}d ${h % 24}h`)
  if (h > 0) return i18n(`${h}时${m}分后`, `${h}h ${m}m`)
  return i18n(`${m}分后`, `${m}m`)
}

function claude(key) {
  const w = (data.claude || {})[key]
  if (!w) return { pct: null, reset: null }
  const reset = num(w.resets_at)
  const used = num(w.used_percentage)
  if (used == null) return { pct: null, reset }
  return windowRing(used, reset, num(data.claude.updated))
}

// Codex：格式同 Claude；免费账号可能只有一个窗口，没有的窗口返回 null（不显示）
function codex(key) {
  const w = (data.codex || {})[key]
  if (!w || num(w.used_percentage) == null) return null
  const reset = num(w.resets_at)
  return windowRing(num(w.used_percentage), reset, num(data.codex.updated))
}

function agBucket(prefix, match) {
  const g = data.gemini || {}
  const q = g.quota || {}
  const updated = num(g.updated)
  const keys = Object.keys(q).sort()
  const k = keys.find(key => {
    const l = key.toLowerCase()
    return l.includes(prefix) && match.some(m => l.includes(m))
  })
  if (!k) return null
  const b = q[k]
  let pct = num(b.remaining_fraction)
  pct = pct == null ? null : pct * 100
  let reset = null
  if (num(b.reset_epoch) != null) {
    reset = num(b.reset_epoch)
  } else if (typeof b.reset_time === "string") {
    const d = Date.parse(b.reset_time)
    if (!isNaN(d)) reset = d / 1000
  } else if (num(b.reset_in_seconds) != null) {
    reset = (updated || 0) + num(b.reset_in_seconds)
  }
  // 重置之后查到过：数字是真的，只是没给新的重置时间
  if (reset != null && now > reset && (pct == null || !isFromBeforeReset(reset, updated, now))) reset = null
  return leftRing(pct, reset, updated)
}

// 画圆环（Scriptable 没有圆弧 API，用折线拼出来，两端补圆头）
function ringImage(pct, color, track) {
  const S = 120, lw = 12, r = (S - lw) / 2 - 1, c = S / 2
  const ctx = new DrawContext()
  ctx.size = new Size(S, S)
  ctx.opaque = false
  ctx.respectScreenScale = true
  const arc = (to, col) => {
    const pts = []
    const n = Math.max(2, Math.ceil(to * 160))
    for (let i = 0; n >= i; i++) {
      const a = -Math.PI / 2 + 2 * Math.PI * (to * i / n)
      pts.push(new Point(c + r * Math.cos(a), c + r * Math.sin(a)))
    }
    const p = new Path()
    p.addLines(pts)
    ctx.addPath(p)
    ctx.setStrokeColor(col)
    ctx.setLineWidth(lw)
    ctx.strokePath()
  }
  arc(1, new Color("#ffffff", track == null ? 0.13 : track))
  if (pct != null && pct > 0) {
    const f = Math.min(1, pct / 100)
    const col = 20 >= pct ? RED : color
    arc(f, col)
    ctx.setFillColor(col)
    for (const t of [0, f]) {
      const a = -Math.PI / 2 + 2 * Math.PI * t
      ctx.fillEllipse(new Rect(c + r * Math.cos(a) - lw / 2, c + r * Math.sin(a) - lw / 2, lw, lw))
    }
  }
  return ctx.getImage()
}

// 画嵌套双环（Apple Watch 健身环风：外环 5h + 内环 周）
function nestedRingImage(outerPct, innerPct, color, track) {
  const S = 120, c = S / 2
  const outerW = 11.5, outerR = (S - outerW) / 2 - 1
  const innerW = 9.0, innerR = outerR - outerW / 2 - innerW / 2 - 5
  const ctx = new DrawContext()
  ctx.size = new Size(S, S)
  ctx.opaque = false
  ctx.respectScreenScale = true

  const drawArc = (radius, lw, to, col, caps) => {
    const pts = []
    const n = Math.max(2, Math.ceil(to * 150))
    for (let i = 0; n >= i; i++) {
      const a = -Math.PI / 2 + 2 * Math.PI * (to * i / n)
      pts.push(new Point(c + radius * Math.cos(a), c + radius * Math.sin(a)))
    }
    const p = new Path()
    p.addLines(pts)
    ctx.addPath(p)
    ctx.setStrokeColor(col)
    ctx.setLineWidth(lw)
    ctx.strokePath()
    if (caps) {
      ctx.setFillColor(col)
      for (const t of [0, to]) {
        const a = -Math.PI / 2 + 2 * Math.PI * t
        ctx.fillEllipse(new Rect(c + radius * Math.cos(a) - lw / 2, c + radius * Math.sin(a) - lw / 2, lw, lw))
      }
    }
  }

  drawArc(outerR, outerW, 1, new Color("#ffffff", track == null ? 0.12 : track), false)
  if (outerPct != null && outerPct > 0) {
    const f = Math.min(1, outerPct / 100)
    drawArc(outerR, outerW, f, 20 >= outerPct ? RED : color, true)
  }

  drawArc(innerR, innerW, 1, new Color("#ffffff", 0.09), false)
  if (innerPct != null && innerPct > 0) {
    const f = Math.min(1, innerPct / 100)
    const innerCol = 20 >= innerPct ? RED : new Color(color.hex, 0.70)
    drawArc(innerR, innerW, f, innerCol, true)
  }
  return ctx.getImage()
}

const charging = Device.isCharging()
const c5 = claude("five_hour"), c7 = claude("seven_day")
const NONE = { pct: null, reset: null }
const g5 = agBucket("gemini", ["5h", "five"]) || NONE, gw = agBucket("gemini", ["week", "7d"]) || NONE
const a5 = agBucket("3p", ["5h", "five"]), aw = agBucket("3p", ["week", "7d"])
const CODE = "chevron.left.forwardslash.chevron.right"
const x5 = codex("five_hour"), xw = codex("weekly")

function buildExtraProvider(k) {
  const d = data[k] || {}
  const rings = []
  if (k === "muse") {
    const u = d.usage || {}
    const st = String(u.state || "").toUpperCase()
    const w = winObj(d, "usage")
    if (st === "UNLIMITED") rings.push([i18n("额度", "Quota"), { pct: 100, reset: num(u.resets_at), valueText: i18n("不限", "∞") }])
    else if (w) rings.push([i18n("额度", "Quota"), w])
  } else if (k === "cursor") {
    const m = winObj(d, "monthly")
    if (d.is_unlimited === true) rings.push([i18n("套餐", "Plan"), { pct: 100, reset: num(d.resets_at), valueText: i18n("不限", "∞") }])
    else if (m) rings.push([i18n("月额", "Monthly"), m])
    else if (num(d.remaining_pct) != null) rings.push([i18n("月额", "Monthly"), leftRing(num(d.remaining_pct), num(d.resets_at), num(d.updated))])
    const od = d.on_demand || {}
    if (od.enabled === true && num(od.used_usd) != null && (num(od.used_usd) > 0 || num(od.limit_usd) > 0)) {
      const lim = num(od.limit_usd), used = num(od.used_usd)
      const pct = lim && lim > 0 ? Math.max(0, Math.min(100, (1 - used / lim) * 100)) : 100
      const rem = num(od.remaining_usd) != null ? num(od.remaining_usd) : (lim ? Math.max(0, lim - used) : used)
      rings.push([i18n("按量", "On-Demand"), { pct, reset: null, valueText: fmtMoney(rem, "USD") }])
    }
  } else if (k === "windsurf") {
    const day = winObj(d, "daily"), wk = winObj(d, "weekly")
    if (day) rings.push([i18n("日额", "Daily"), day])
    if (wk) rings.push([i18n("周额", "Weekly"), wk])
    if (!rings.length && num(d.remaining_pct) != null) rings.push([i18n("额度", "Quota"), leftRing(num(d.remaining_pct), num(d.resets_at), num(d.updated))])
  } else if (k === "trae") {
    const m = winObj(d, "monthly")
    if (m) rings.push([i18n("月额", "Monthly"), m])
    else if (num(d.remaining_requests) != null) {
      const rem = num(d.remaining_requests), tot = num(d.total_requests)
      const pct = num(d.remaining_pct) != null ? num(d.remaining_pct) : (tot && tot > 0 ? Math.max(0, Math.min(100, rem / tot * 100)) : 100)
      rings.push([i18n("快请", "Fast"), leftRing(pct, num(d.resets_at), num(d.updated), `${Math.round(rem)}`)])
    } else if (num(d.remaining_pct) != null) rings.push([i18n("月额", "Monthly"), leftRing(num(d.remaining_pct), num(d.resets_at), num(d.updated))])
    if (num(d.balance) != null) rings.push([rings.length ? i18n("余额", "Balance") : i18n("月额", "Monthly"), { pct: num(d.remaining_pct) != null ? num(d.remaining_pct) : 100, reset: num(d.resets_at), valueText: fmtMoney(num(d.balance), d.currency || "USD") }])
  } else if (k === "geminiapp") {
    const f5 = winObj(d, "five_hour"), wk = winObj(d, "weekly")
    if (f5) rings.push(["5h", f5])
    if (wk) rings.push([i18n("周", "Week"), wk])
  } else if (k === "grokbot") {
    const wk = winObj(d, "weekly")
    if (wk) rings.push([i18n("周池", "Weekly"), wk])
    else if (num(d.remaining_pct) != null && num(d.balance) == null) rings.push([i18n("周池", "Weekly"), leftRing(num(d.remaining_pct), num(d.resets_at), num(d.updated))])
    if (num(d.balance) != null) rings.push([rings.length ? i18n("加量", "Top-up") : i18n("余额", "Balance"), { pct: num(d.remaining_pct) != null ? num(d.remaining_pct) : 100, reset: null, valueText: fmtMoney(num(d.balance), d.currency || "USD") }])
  } else if (k === "workbuddy") {
    if (num(d.remaining_credits) != null || num(d.remaining_pct) != null) {
      const rem = num(d.remaining_credits), pct = num(d.remaining_pct) != null ? num(d.remaining_pct) : 100
      rings.push([i18n("积分", "Credits"), leftRing(pct, num(d.resets_at), num(d.updated), rem != null ? `${Math.round(rem)}` : null)])
    }
  } else if (k === "kimi" || k === "minimax" || k === "glm") {
    const w5 = winObj(d, "five_hour"), ww = winObj(d, "weekly") || winObj(d, "secondary")
    if (w5) rings.push(["5h", w5])
    if (ww) rings.push([i18n("周", "Week"), ww])
    if (!rings.length && num(d.balance) != null) {
      rings.push([i18n("余额", "Balance"), { pct: num(d.remaining_pct) != null ? num(d.remaining_pct) : 100, reset: null, valueText: fmtMoney(num(d.balance), d.currency || "CNY") }])
    }
  } else if (k === "deepseek" || k === "siliconflow" || k === "openrouter") {
    if (num(d.balance) != null) {
      const cur = d.currency || (k === "openrouter" ? "USD" : "CNY")
      rings.push([i18n("余额", "Balance"), { pct: num(d.remaining_pct) != null ? num(d.remaining_pct) : 100, reset: null, valueText: fmtMoney(num(d.balance), cur) }])
    }
  } else if (k === "copilot") {
    const p = winObj(d, "premium"), ch = winObj(d, "chat")
    if (p) rings.push([i18n("高级", "Premium"), p])
    if (ch) rings.push([i18n("对话", "Chat"), ch])
  }
  return rings
}

const PROVIDERS = {
  claude:      { name: "Claude",     short: "Cl", color: CLAY,       sym: "asterisk",                    say: SAY.claude.medium, inline: SAY.claude.lock, has: [c5, c7].some(w => w.pct != null || w.reset != null), rings: [["5h", c5], [i18n("7天", "7d"), c7]] },
  gemini:      { name: "AG Gemini",  short: "Ge", color: BLUE,       sym: "sparkle",                     say: SAY.gemini.medium, inline: SAY.gemini.lock, has: [g5, gw].some(w => w.pct != null || w.reset != null), rings: [["5h", g5], [i18n("周", "Week"), gw]] },
  ag3p:        { name: "AG Claude/GPT", short: "CG", color: PURPLE,     sym: "sparkles",                    say: "", inline: "", has: !!(a5 || aw), rings: (a5 || aw) ? [["5h", a5], [i18n("周", "Week"), aw]].filter(r => r[1]) : [["5h", NONE], [i18n("周", "Week"), NONE]] },
  codex:       { name: "Codex",      short: "Cx", color: SILVER,     sym: CODE,                          say: SAY.codex.medium, inline: SAY.codex.lock, has: !!(x5 || xw), rings: (x5 || xw) ? [["5h", x5], [i18n("周", "Week"), xw]].filter(r => r[1]) : [["5h", NONE], [i18n("周", "Week"), NONE]] },
  muse:        { name: "Muse",       short: "Mu", color: TEAL,       sym: "wand.and.stars",              say: "", inline: "", rings: buildExtraProvider("muse") },
  cursor:      { name: "Cursor",     short: "Cu", color: CURSOR_C,   sym: "cursorarrow.rays",            say: "", inline: "", rings: buildExtraProvider("cursor") },
  windsurf:    { name: "Windsurf",   short: "Ws", color: WINDSURF_C, sym: "wind",                        say: "", inline: "", rings: buildExtraProvider("windsurf") },
  trae:        { name: "Trae",       short: "Tr", color: TRAE_C,     sym: "bolt.horizontal.fill",        say: "", inline: "", rings: buildExtraProvider("trae") },
  grokbot:     { name: "GrokBot",    short: "Gk", color: GROK_C,     sym: "atom",                        say: "", inline: "", rings: buildExtraProvider("grokbot") },
  kimi:        { name: "Kimi",       short: "Km", color: KIMI_C,     sym: "moon.stars.fill",             say: "", inline: "", rings: buildExtraProvider("kimi") },
  minimax:     { name: "MiniMax",    short: "MM", color: MINIMAX_C,  sym: "waveform.circle.fill",        say: "", inline: "", rings: buildExtraProvider("minimax") },
  glm:         { name: i18n("智谱GLM", "Zhipu GLM"),    short: "GL", color: GLM_C,      sym: "cube.fill",                   say: "", inline: "", rings: buildExtraProvider("glm") },
  deepseek:    { name: "DeepSeek",   short: "DS", color: DEEPSEEK_C, sym: "magnifyingglass.circle.fill", say: "", inline: "", rings: buildExtraProvider("deepseek") },
  siliconflow: { name: i18n("硅基流动", "SiliconFlow"),   short: "SF", color: SILICON_C,  sym: "cpu.fill",                    say: "", inline: "", rings: buildExtraProvider("siliconflow") },
  geminiapp:   { name: "Gemini App", short: "GA", color: GAPP_C,     sym: "text.bubble.fill",            say: "", inline: "", rings: buildExtraProvider("geminiapp") },
  workbuddy:   { name: "WorkBuddy",  short: "WB", color: WB_C,       sym: "briefcase.fill",              say: "", inline: "", rings: buildExtraProvider("workbuddy") },
  copilot:     { name: "Copilot",    short: "CP", color: COPILOT_C,  sym: "cpu",                         say: "", inline: "", rings: buildExtraProvider("copilot") },
  openrouter:  { name: "OpenRouter", short: "OR", color: OR_C,       sym: "arrow.triangle.branch",       say: "", inline: "", rings: buildExtraProvider("openrouter") },
}
const ALL = ["claude", "geminiapp", "gemini", "ag3p", "codex", "muse", "cursor", "windsurf", "trae", "grokbot", "kimi", "minimax", "glm", "deepseek", "siliconflow", "workbuddy", "copilot", "openrouter"]
ALL.forEach(k => {
  const pv = PROVIDERS[k]
  if (pv.has === undefined) pv.has = pv.rings.length > 0
  pv.accountCount = 1
})

// 多账号汇总：角标显示 ×N，主环自动展示余量最足的账号
const insAllGlobal = (data.insights && data.insights.providers) || {}
ALL.forEach(k => {
  const ins = insAllGlobal[k]
  if (!ins || !Array.isArray(ins.accounts) || !ins.accounts.length) return
  const pv = PROVIDERS[k]
  pv.accountCount = Math.max(1, num(ins.account_count) || ins.accounts.filter(a => a.primary_pct != null || a.secondary_pct != null).length)
  const best = ins.best_account
  if (best) {
    pv.has = true
    if (best.id !== "default" || !pv.rings.length || pv.rings.every(r => r[1].pct == null)) {
      const promoted = [[best.primary_label || i18n("额度", "Quota"), bestRing(best, num(data.insights.updated))]]
      if (num(best.secondary_pct) != null && best.secondary_label) {
        promoted.push([best.secondary_label, { pct: num(best.secondary_pct), reset: num(best.reset_at) }])
      }
      pv.rings = promoted
    }
  }
})

// 如果用户刚才点了「查看详细刷新时间与省额建议」，弹出可选择的各家详情
if (!config.runsInWidget && prefs.__showDetail) {
  delete prefs.__showDetail
  const insAll = (data.insights && data.insights.providers) || {}
  const pick = new Alert()
  pick.title = i18n("选择要查看的 AI", "Choose a service")
  const keys = ALL.filter(k => PROVIDERS[k].has)
  const list = keys.length ? keys : ALL
  list.forEach(k => pick.addAction(PROVIDERS[k].name))
  pick.addCancelAction(i18n("返回", "Back"))
  const idx = await pick.presentSheet()
  if (idx >= 0 && idx < list.length) {
    const k = list[idx], pv = PROVIDERS[k], ins = insAll[k] || {}
    const lines = []
    pv.rings.forEach(r => {
      const p = r[1].valueText ? r[1].valueText : (r[1].pct == null ? i18n("暂无", "No data") : i18n(`剩 ${Math.round(r[1].pct)}%`, `${Math.round(r[1].pct)}% left`))
      const cd = r[1].note || countdown(r[1].reset)
      const isAhead = r[1].reset != null && r[1].reset > now
      lines.push(i18n(`• ${r[0]}：${p}\n  重置：${formatExactReset(r[1].reset)}${cd ? "（" + cd + "）" : ""}`, `• ${r[0]}: ${p}\n  Resets: ${formatExactReset(r[1].reset)}${cd ? (isAhead ? " (in " : " (") + cd + ")" : ""}`))
    })
    if (ins.accounts && ins.accounts.length >= 2) {
      lines.push(i18n(`\n【多账号明细（共 ${ins.accounts.length} 个号）】`, `\n[Accounts (${ins.accounts.length})]`))
      ins.accounts.forEach(a => {
        const tag = a.is_best ? i18n(" [最优]", " [best]") : ""
        const val = a.value_text ? a.value_text : (a.primary_pct != null ? i18n(`${a.primary_label} 剩 ${Math.round(a.primary_pct)}%`, `${a.primary_label} ${Math.round(a.primary_pct)}% left`) : i18n("待同步", "Syncing"))
        lines.push(i18n(`• ${a.label}${tag}：${val}`, `• ${a.label}${tag}: ${val}`))
      })
    }
    if (ins.surfaces && ins.surfaces.length) {
      lines.push(i18n("\n【近 7 天端别占比（含 Claude Duet）】", "\n[Usage by app, last 7 days (incl. Claude Duet)]"))
      ins.surfaces.forEach(s => lines.push(i18n(`• ${s.label}：${s.pct}%${s.detail ? " (" + s.detail + ")" : ""}`, `• ${s.label}: ${s.pct}%${s.detail ? " (" + s.detail + ")" : ""}`)))
    }
    if (ins.breakdown && ins.breakdown.length) {
      lines.push(i18n("\n【近 7 天消耗分布】", "\n[Where your quota went, last 7 days]"))
      ins.breakdown.forEach(b => lines.push(i18n(`• ${b.label}：${b.pct}%${b.detail ? " (" + b.detail + ")" : ""}`, `• ${b.label}: ${b.pct}%${b.detail ? " (" + b.detail + ")" : ""}`)))
    }
    if (ins.models && ins.models.length) {
      lines.push(i18n("• 模型：", "• Models: ") + ins.models.map(m => `${m.label} ${m.pct}%`).join(" / "))
    }
    if (ins.tips && ins.tips.length) {
      lines.push(i18n("\n【省额度建议】", "\n[Tips to save quota]"))
      ins.tips.forEach(t => lines.push("• " + t))
    }
    await tell(i18n(`${pv.name} 额度详情`, `${pv.name} Details`), lines.join("\n"))
  }
}

// 想自己选显示哪几家或排版：长按小组件 → 编辑小组件 → Parameter，填名字，用空格或逗号隔开。
// 例如 “compact iphone claude codex” 或只填 “codex”。写 compact 用嵌套双环，写 grouped 用展开分组。
const param = String((typeof args !== "undefined" && args.widgetParameter) || "").toLowerCase()
const want = param.split(/[^a-z0-9]+/).filter(Boolean).map(k => k === "3p" ? "ag3p" : k)
const isCompact = want.includes("compact") ? true : (want.includes("grouped") ? false : prefs.layout === "compact")
let order = want.filter(k => PROVIDERS[k])
let showPhone = want.includes("iphone")
if (!order.length && !showPhone) {
  showPhone = true
  order = ALL.filter(k => PROVIDERS[k].has)
  if (!order.length) order = ["claude", "gemini", "codex"]
}

// 按家分组：组名只写一次（彩色），每个圆环下面只写窗口（5h / 7天 / 周）
const groups = []
if (showPhone) groups.push({ name: "iPhone", color: GREEN, isDevice: true, sym: charging ? "bolt.fill" : "iphone",
  rings: [{ label: charging ? i18n("充电中", "Charging") : i18n("电量", "Battery"), sym: charging ? "bolt.fill" : "iphone", pct: Device.batteryLevel() * 100, reset: null }] })
order.forEach(k => {
  const pv = PROVIDERS[k]
  groups.push({ name: pv.name, color: pv.color, isDevice: false, sym: pv.sym, accountCount: pv.accountCount || 1,
    rings: pv.rings.map(r => ({ label: r[0], sym: pv.sym, pct: r[1].pct, reset: r[1].reset, note: r[1].note || null, valueText: r[1].valueText || null })) })
})
// 底部欢迎语和锁屏文字行：只说显示出来的那几家
const TALK = ["gemini", "claude", "codex"].filter(k => order.includes(k))
// 按小组件实际宽度算圆环大小：小号/中号/大号自适应，多 AI 自动折行
const wf = config.widgetFamily || ""
const isSmall = wf === "small"
const isLarge = wf === "large"
if (isSmall) {
  if (isCompact) {
    groups.splice(3)   // 嵌套双环模式：小号可以完整放 3 家（含 5h+周）
  } else {
    let left = 3
    groups.forEach(g => { g.rings = g.rings.slice(0, Math.max(0, left)); left -= g.rings.length })
    for (let i = groups.length - 1; i >= 0; i--) if (!groups[i].rings.length) groups.splice(i, 1)
  }
}

function splitRows(list, maxUnits, countFn) {
  const tot = list.reduce((n, g) => n + countFn(g), 0)
  if (tot <= maxUnits || list.length <= 1) return [list]
  const half = Math.ceil(tot / 2)
  let best = 1, bestDiff = 999, acc = 0
  for (let i = 0; i < list.length - 1; i++) {
    acc += countFn(list[i])
    const diff = Math.abs(acc - half)
    if (diff < bestDiff) { bestDiff = diff; best = i + 1 }
  }
  return [list.slice(0, best), list.slice(best)]
}

const SW = Device.screenSize().width
const WIDGET_W = SW >= 414 ? (isSmall ? 169 : 360)
  : SW >= 390 ? (isSmall ? 158 : 338)
  : SW >= 375 ? (isSmall ? 155 : 329)
  : (isSmall ? 141 : 292)

const unitFn = g => isCompact ? 1 : g.rings.length
const maxPerRow = isSmall ? 3 : (isLarge ? 5 : (isCompact ? 6 : 7))
const rows = isSmall ? [groups] : splitRows(groups, maxPerRow, unitFn)
const maxRowUnits = Math.max(1, ...rows.map(r => r.reduce((n, g) => n + unitFn(g), 0)))
const maxRowGroups = Math.max(1, ...rows.map(r => r.length))
const twoRows = rows.length > 1

const PAD = 6
const INNER = 2
const MIN_GAP = isSmall ? 4 : (isCompact ? 6 : 8)
const innerGapsEst = isCompact ? 0 : Math.max(0, maxRowUnits - maxRowGroups) * INNER
const avail = WIDGET_W - PAD * 2 - innerGapsEst - MIN_GAP * Math.max(0, maxRowGroups - 1)
const COL_W = Math.max(30, Math.min(isCompact ? 68 : 66, Math.floor(avail / maxRowUnits)))
const RING = Math.max(28, Math.min(twoRows && !isLarge ? 38 : 52, COL_W - 6))
const ICON = Math.round(RING * (isCompact ? 0.28 : 0.38))
const many = 50 > COL_W

function centeredText(parent, text, font, color) {
  const s = parent.addStack()
  s.addSpacer()
  const t = s.addText(text)
  t.font = font
  t.textColor = color
  t.lineLimit = 1
  t.minimumScaleFactor = 0.7
  s.addSpacer()
}

const w = new ListWidget()
w.backgroundColor = new Color("#1C1C1E")
w.setPadding(twoRows && !isLarge ? 8 : 12, PAD, twoRows && !isLarge ? 8 : 12, PAD)
w.refreshAfterDate = new Date(Date.now() + 10 * 60 * 1000)

rows.forEach((rowGroups, rIdx) => {
  if (rIdx > 0) w.addSpacer(isLarge ? 16 : 6)
  const rowUnits = rowGroups.reduce((n, g) => n + unitFn(g), 0)
  const rowInner = isCompact ? 0 : rowGroups.reduce((n, g) => n + Math.max(0, g.rings.length - 1) * INNER, 0)
  const spare = Math.max(0, WIDGET_W - PAD * 2 - rowInner - COL_W * rowUnits - MIN_GAP * Math.max(0, rowGroups.length - 1))
  const GAP = MIN_GAP + Math.floor(spare / (rowGroups.length + 1))

  const row = w.addStack()
  row.layoutHorizontally()
  row.topAlignContent()
  row.addSpacer()

  if (isCompact) {
    rowGroups.forEach((g, gi) => {
      if (gi > 0) row.addSpacer(GAP)
      const col = row.addStack()
      col.layoutVertically()
      col.size = new Size(COL_W, 0)
      col.centerAlignContent()

      const p1 = g.rings[0]
      const p2 = g.rings.length >= 2 ? g.rings[1] : null
      const ring = col.addStack()
      ring.size = new Size(RING, RING)
      ring.backgroundImage = p2
        ? nestedRingImage(p1.pct, p2.pct, g.color)
        : ringImage(p1.pct, g.color)
      ring.centerAlignContent()
      ring.addSpacer()
      const sf = SFSymbol.named(g.sym) || SFSymbol.named("circle")
      sf.applyMediumWeight()
      const img = ring.addImage(sf.image)
      const isz = p2 ? ICON : Math.round(RING * 0.38)
      img.imageSize = new Size(isz, isz)
      img.tintColor = Color.white()
      ring.addSpacer()

      col.addSpacer(3)
      centeredText(col, p1.valueText || (p1.pct == null ? "—" : `${Math.round(p1.pct)}%`), Font.semiboldRoundedSystemFont(many ? 12 : 13), Color.white())
      const titleTxt = (g.accountCount && g.accountCount > 1) ? `${g.name} ×${g.accountCount}` : g.name
      centeredText(col, titleTxt, Font.semiboldSystemFont(9.5), g.color)
      let subTxt = g.isDevice ? p1.label : (p1.note || countdown(p1.reset) || " ")
      let subCol = new Color("#ffffff", 0.45)
      if (!g.isDevice && p2) {
        subTxt = p2.label + (IS_ZH ? "" : " ") + (p2.pct == null ? "—" : `${Math.round(p2.pct)}%`)
        if (p2.pct != null && 20 >= p2.pct) subCol = RED
      }
      centeredText(col, subTxt, Font.systemFont(8.5), subCol)
    })
  } else {
    rowGroups.forEach((g, gi) => {
      if (gi > 0) row.addSpacer(GAP)
      const n = g.rings.length
      const gs = row.addStack()
      gs.layoutVertically()

      const head = gs.addStack()
      head.size = new Size(n * COL_W + (n - 1) * INNER, 0)
      head.addSpacer()
      const ht = head.addText((g.accountCount && g.accountCount > 1) ? `${g.name} ×${g.accountCount}` : g.name)
      ht.font = Font.semiboldSystemFont(10)
      ht.textColor = g.color
      ht.lineLimit = 1
      ht.minimumScaleFactor = 0.6
      head.addSpacer()
      gs.addSpacer(twoRows && !isLarge ? 3 : 5)

      const rr = gs.addStack()
      rr.layoutHorizontally()
      g.rings.forEach((it, i) => {
        if (i > 0) rr.addSpacer(INNER)
        const col = rr.addStack()
        col.layoutVertically()
        col.size = new Size(COL_W, 0)
        col.centerAlignContent()

        const ring = col.addStack()
        ring.size = new Size(RING, RING)
        ring.backgroundImage = ringImage(it.pct, g.color)
        ring.centerAlignContent()
        ring.addSpacer()
        const sf = SFSymbol.named(it.sym) || SFSymbol.named("circle")
        sf.applyMediumWeight()
        const img = ring.addImage(sf.image)
        img.imageSize = new Size(ICON, ICON)
        img.tintColor = Color.white()
        ring.addSpacer()

        col.addSpacer(twoRows && !isLarge ? 2 : 4)
        const cd = it.note || countdown(it.reset)
        centeredText(col, it.valueText || (it.pct == null ? "—" : `${Math.round(it.pct)}%`), Font.semiboldRoundedSystemFont(many ? 11.5 : 13), Color.white())
        centeredText(col, it.label, Font.mediumSystemFont(9), new Color("#ffffff", 0.62))
        centeredText(col, (many ? cd.replace("后", "") : cd) || " ", Font.systemFont(8), new Color("#ffffff", 0.42))
      })
    })
  }
  row.addSpacer()
})

// 底部一行：两个 AI 各说一句；还没收到 Mac 的数据时显示同步提示
const hasData = ALL.some(k => PROVIDERS[k].has)
w.addSpacer(6)
const talk = w.addStack()
talk.layoutHorizontally()
talk.centerAlignContent()
talk.addSpacer()
if (phoneNotice) {
  const t = talk.addText(phoneNotice)
  t.font = Font.mediumSystemFont(9)
  t.textColor = RED
  t.lineLimit = 1
  t.minimumScaleFactor = 0.6
} else if (hasData) {
  const say = (who, text, color) => {
    const t = talk.addText(i18n(`${who}：${text}`, `${who}: ${text}`))
    t.font = Font.mediumSystemFont(9)
    t.textColor = color
    t.lineLimit = 1
    t.minimumScaleFactor = 0.6
  }
  TALK.filter(k => PROVIDERS[k].say).forEach((k, i) => {
    if (i > 0) talk.addSpacer(10)
    say(PROVIDERS[k].name, PROVIDERS[k].say, PROVIDERS[k].color)
  })
} else {
  const t = talk.addText(i18n("还没有数据：等电脑同步，或在 App 里开启手机直连", "No data yet: wait for your computer to sync, or connect on this phone in the app"))
  t.lineLimit = 1
  t.minimumScaleFactor = 0.6
  t.font = Font.systemFont(9)
  t.textColor = new Color("#ffffff", 0.35)
}
talk.addSpacer()

// ===== 锁屏小组件（黑白显示，空间小）：长方形放前 4 个额度，圆形放第一个，顺序同上 =====
function pctText(p) { return p == null ? "—" : `${Math.round(p)}%` }

function miniRing(parent, pct, sym, size) {
  const st = parent.addStack()
  st.size = new Size(size, size)
  st.backgroundImage = ringImage(pct, Color.white())
  st.centerAlignContent()
  st.addSpacer()
  const sf = SFSymbol.named(sym)
  const im = st.addImage(sf.image)
  im.imageSize = new Size(size * 0.36, size * 0.36)
  im.tintColor = Color.white()
  st.addSpacer()
}

function accessoryWidget(fam) {
  const lw = new ListWidget()
  lw.refreshAfterDate = new Date(Date.now() + 10 * 60 * 1000)
  if (fam === "accessoryInline") {
    const lines = TALK.map(k => PROVIDERS[k].inline).filter(t => t)
    lw.addText(lines.length ? lines[new Date().getHours() % lines.length] : "")
    return lw
  }
  if (fam === "accessoryCircular") {
    // 圆形：排在第一的那家的第一个额度
    const first = order.length ? PROVIDERS[order[0]].rings[0][1] : NONE
    try { lw.addAccessoryWidgetBackground = true } catch (e) {}
    const st = lw.addStack()
    st.size = new Size(56, 56)
    st.backgroundImage = ringImage(first.pct, Color.white())
    st.centerAlignContent()
    st.addSpacer()
    const t = st.addText(first.pct == null ? "—" : `${Math.round(first.pct)}`)
    t.font = Font.semiboldRoundedSystemFont(16)
    t.textColor = Color.white()
    st.addSpacer()
    return lw
  }
  // 长方形：四个圆环，数字在环里，名字在环下
  const items = []
  order.forEach(k => PROVIDERS[k].rings.forEach(r => items.push([r[1].pct, PROVIDERS[k].short, r[0]])))
  items.splice(4)
  const r = lw.addStack()
  r.layoutHorizontally()
  r.centerAlignContent()
  items.forEach((it, i) => {
    if (i > 0) r.addSpacer()
    const col = r.addStack()
    col.layoutVertically()
    col.centerAlignContent()
    const ring = col.addStack()
    ring.size = new Size(36, 36)
    ring.backgroundImage = ringImage(it[0], Color.white(), 0.3)
    ring.centerAlignContent()
    ring.addSpacer()
    const t = ring.addText(it[0] == null ? "—" : String(Math.round(it[0])))
    t.font = Font.boldRoundedSystemFont(12)
    t.textColor = Color.white()
    t.lineLimit = 1
    t.minimumScaleFactor = 0.7
    ring.addSpacer()
    col.addSpacer(2)
    const lb = col.addStack()
    lb.size = new Size(40, 0)
    lb.centerAlignContent()
    lb.addSpacer()
    const l = lb.addText(it[1] + " " + it[2])
    l.font = Font.semiboldRoundedSystemFont(10)
    l.textColor = Color.white()
    l.lineLimit = 1
    l.minimumScaleFactor = 0.7
    lb.addSpacer()
  })
  return lw
}

const fam = config.widgetFamily || ""
const isAccessory = fam.indexOf("accessory") === 0

if (config.runsInWidget) {
  Script.setWidget(isAccessory ? accessoryWidget(fam) : w)
} else {
  await w.presentMedium()
}
Script.complete()
