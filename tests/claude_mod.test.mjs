// Claude Code 插件的测试，由 tests/test_claude_mod.py 运行。数据全是编的。
// 单独跑：node --test tests/claude_mod.test.mjs
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import test from 'node:test'
import { register, toStatusline } from '../claude-mod/hooks/register.mjs'

const FIVE = { kind: 'five_hour', percentUsed: 61, resetsAt: '2027-01-15T10:00:00.000Z' }
const SEVEN = { kind: 'seven_day', percentUsed: 12.5, resetsAt: '2027-01-18T08:00:00.000Z' }
const EXPECTED = {
  rate_limits: {
    five_hour: { used_percentage: 61, resets_at: 1800007200 },
    seven_day: { used_percentage: 12.5, resets_at: 1800259200 },
  },
}

// 装成 Claude Code：记下插件调用了什么，run 决定启动 collector 的结果
function fakeClaude({ home = '/fake/home', localAppData, run = () => ({ exitCode: 0, stderr: '' }) } = {}) {
  const calls = []
  const logs = []
  const $ = {
    env: { get: async name => ({ HOME: home, LOCALAPPDATA: localAppData })[name] },
    process: { run: async (argv, init) => { calls.push({ argv, init }); return run(argv, init) } },
    ui: { log: (text, options) => logs.push({ text, options }) },
  }
  const hooks = {}
  register((name, hook) => { hooks[name] = hook })
  return { calls, logs, hooks, fire: e => hooks['session.measure']($, e, async () => 'next 的结果') }
}

test('换成状态栏的格式', () => {
  assert.deepEqual(toStatusline([FIVE, SEVEN]), EXPECTED)
})

test('用了 0% 也算有数据', () => {
  assert.equal(toStatusline([{ ...FIVE, percentUsed: 0 }]).rate_limits.five_hour.used_percentage, 0)
})

test('只有一个窗口就只交一个', () => {
  assert.deepEqual(Object.keys(toStatusline([SEVEN]).rate_limits), ['seven_day'])
})

test('没有重置时间或格式不对，重置时间留空', () => {
  for (const resetsAt of [undefined, '乱写的']) {
    assert.equal(toStatusline([{ ...FIVE, resetsAt }]).rate_limits.five_hour.resets_at, null)
  }
})

test('没有能用的额度就返回 null', () => {
  for (const limits of [undefined, null, 'x', [], [null], [{ kind: 'spend_limit', percentUsed: 5 }],
    [{ kind: 'five_hour' }], [{ kind: 'five_hour', percentUsed: '61' }]]) {
    assert.equal(toStatusline(limits), null)
  }
})

test('把额度交给 collector.py，并原样返回 next 的结果', async () => {
  const claude = fakeClaude()
  assert.deepEqual(Object.keys(claude.hooks), ['session.measure'])
  assert.equal(await claude.fire({ rateLimits: [FIVE, SEVEN] }), 'next 的结果')
  assert.equal(claude.calls.length, 1)
  const [{ argv, init }] = claude.calls
  assert.deepEqual(argv, ['/usr/bin/python3', '/fake/home/.agent-widget/collector.py', 'claude-mod'])
  assert.deepEqual(JSON.parse(init.stdin), EXPECTED)
  assert.equal(init.timeoutMs, 5000)
  assert.deepEqual(claude.logs, [])
})

test('Windows 上交给 AgentWidget.exe，就算设了 HOME', async () => {
  const claude = fakeClaude({ localAppData: 'C:\\Users\\Kai Xie\\AppData\\Local' })
  await claude.fire({ rateLimits: [FIVE, SEVEN] })
  const [{ argv, init }] = claude.calls
  assert.deepEqual(argv, ['C:\\Users\\Kai Xie\\AppData\\Local\\AgentWidget\\AgentWidget.exe', '--claude-mod'])
  assert.deepEqual(JSON.parse(init.stdin), EXPECTED)
})

test('没有额度，或找不到用户文件夹，就不启动 collector', async () => {
  for (const [home, limits] of [['/fake/home', []], ['', [FIVE]]]) {
    const claude = fakeClaude({ home })
    assert.equal(await claude.fire({ rateLimits: limits }), 'next 的结果')
    assert.equal(claude.calls.length, 0)
  }
})

test('collector 出错时，Claude Code 照常用，原因写进调试日志', async () => {
  const failures = {
    '启动不了': () => { throw new Error('启动不了') },
    '磁盘满了': () => ({ exitCode: 1, stderr: '磁盘满了\n' }),
    'exit 3': () => ({ exitCode: 3, stderr: '' }),
  }
  for (const [reason, run] of Object.entries(failures)) {
    const claude = fakeClaude({ run })
    assert.equal(await claude.fire({ rateLimits: [FIVE] }), 'next 的结果')
    assert.deepEqual(claude.logs, [{ text: `额度没交给小组件: ${reason}`, options: { to: 'debug' } }])
  }
})

// 走一遍真的流程。Mac 由 test_claude_mod.py 准备好装着 collector.py 的临时文件夹；
// Windows 由 tests/windows/claude_mod.ps1 准备好 AgentWidget.exe。存得对不对由它们检查
test('连上真的小组件', { skip: !process.env.MOD_TEST_HOME && !process.env.MOD_TEST_LOCALAPPDATA }, async () => {
  const home = process.env.MOD_TEST_HOME ?? process.env.HOME
  const claude = fakeClaude({
    home,
    localAppData: process.env.MOD_TEST_LOCALAPPDATA,
    run: (argv, init) => {
      const r = spawnSync(argv[0], argv.slice(1), {
        input: init.stdin, encoding: 'utf8', env: { ...process.env, HOME: home },
      })
      if (r.error) throw r.error
      return { exitCode: r.status, stderr: r.stderr }
    },
  })
  await claude.fire({ rateLimits: [FIVE, SEVEN] })
  assert.deepEqual(claude.logs, [])
})
