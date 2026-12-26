// ios/AgentUsage.js 送进网页里运行的两段代码的测试，由 tests/test_ios_web_query.py 运行。
// 网页里没有 Scriptable 的东西，所以放进一个空环境里跑，只给它 window 和假的 fetch。
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import vm from 'node:vm'

const source = readFileSync(new URL('../ios/AgentUsage.js', import.meta.url), 'utf8')

function webCode(name, isZh) {
  const code = source.match(new RegExp(`^const ${name} = \`\n.*?^\`$`, 'ms'))
  assert.ok(code, `找不到 ${name}`)
  return new Function('IS_ZH', `${code[0]}\nreturn ${name}`)(isZh)
}

/** pages：网址 → [状态码, 内容]。没写的网址当成断网 */
async function run(name, isZh, pages) {
  const window = {}
  const asked = []
  const fetch = async (url, options) => {
    asked.push({ url, headers: options.headers })
    if (!pages[url]) throw new Error('offline')
    const [status, body] = pages[url]
    return { status, json: async () => body }
  }
  const started = vm.runInNewContext(webCode(name, isZh), { window, fetch })
  assert.equal(started, 'started')
  assert.equal(window.__agentResult, null)
  for (let i = 0; i < 50 && !window.__agentResult; i++) await new Promise(setImmediate)
  return { result: JSON.parse(window.__agentResult), asked }
}

const ORGS = '/api/organizations'
const SESSION = '/api/auth/session'
const USAGE = '/backend-api/wham/usage'
const signedIn = { accessToken: 'fake-token', account: { id: 'fake-account' } }

const errors = [
  ['Claude 没登录', 'CLAUDE_JS', { [ORGS]: [403, {}] }, '没有登录 Claude（403）', 'Not signed in to Claude (403)'],
  ['Claude 没有订阅', 'CLAUDE_JS', { [ORGS]: [200, [{ uuid: 'a' }]], [`${ORGS}/a/usage`]: [404, {}] },
    '没有找到额度（需要 Pro / Max 订阅）', 'No quota found (needs a Pro or Max plan)'],
  ['Claude 断网', 'CLAUDE_JS', {}, 'Error: offline', 'Error: offline'],
  ['ChatGPT 没登录', 'CODEX_JS', { [SESSION]: [200, {}] }, '没有登录 ChatGPT', 'Not signed in to ChatGPT'],
  ['ChatGPT 额度接口出错', 'CODEX_JS', { [SESSION]: [200, signedIn], [USAGE]: [500, {}] }, '额度接口 500', 'Usage API 500'],
  ['ChatGPT 断网', 'CODEX_JS', {}, 'Error: offline', 'Error: offline'],
]
for (const [what, name, pages, zh, en] of errors) {
  assert.deepEqual((await run(name, true, pages)).result, { err: zh }, `${what}，中文`)
  assert.deepEqual((await run(name, false, pages)).result, { err: en }, `${what}，英文`)
}

// 正常登录：第一个组织没有额度就看下一个
const usage = { five_hour: { utilization: 40 } }
const claude = await run('CLAUDE_JS', true, {
  [ORGS]: [200, [{ uuid: 'a' }, { uuid: 'b' }]], [`${ORGS}/a/usage`]: [403, {}], [`${ORGS}/b/usage`]: [200, usage] })
assert.deepEqual(claude.result, { ok: true, usage })

const codex = await run('CODEX_JS', true, {
  [SESSION]: [200, signedIn], [USAGE]: [200, { plan_type: 'plus', rate_limit: { primary_window: null } }] })
assert.deepEqual(codex.result, { ok: true, plan: 'plus', rate_limit: { primary_window: null }, token: 'fake-token', account: 'fake-account' })
assert.equal(codex.asked[1].headers.Authorization, 'Bearer fake-token')
assert.equal(codex.asked[1].headers['ChatGPT-Account-Id'], 'fake-account')
