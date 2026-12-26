// ios/AgentUsage.js 的额度窗口测试，由 tests/test_quota_window.py 运行。参数是情况表的路径。
// 那个文件只能在 Scriptable 里整个运行，所以这里只取出要测的几个函数。
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

const NOW = 1_800_000_000
const source = readFileSync(new URL('../ios/AgentUsage.js', import.meta.url), 'utf8')

function take(name) {
  const code = source.match(new RegExp(`^function ${name}\\(.*?^}$`, 'ms'))
  assert.ok(code, `找不到 ${name}`)
  return code[0]
}

const build = new Function('now', 'i18n', 'data', `
  ${['num', 'remainingPercent', 'windowRing', 'updatedAgo', 'winObj', 'claude', 'codex'].map(take).join('\n')}
  return { remainingPercent, updatedAgo, winObj, claude, codex }`)
const zh = (chinese) => chinese
const value = text => (text === '-' ? null : Number(text))
const at = text => (text === '-' ? null : NOW + Number(text))

const rows = readFileSync(process.argv[2], 'utf8').split('\n').filter(line => line && !line.startsWith('#'))
assert.ok(rows.length > 0, '情况表是空的')
for (const row of rows) {
  const [name, used, reset, updated, expected] = row.split('\t')
  const window = { used_percentage: Number(used), resets_at: at(reset) }
  const d = { updated: at(updated), five_hour: window }
  const ios = build(NOW, zh, { claude: d, codex: d })
  assert.equal(ios.remainingPercent(Number(used), at(reset), at(updated), NOW), value(expected), name)
  // 三个显示的地方都要用同一条规则
  for (const ring of [ios.winObj(d, 'five_hour'), ios.claude('five_hour'), ios.codex('five_hour')]) {
    assert.equal(ring.pct, value(expected), name)
    assert.equal(ring.reset, at(reset), name)
    assert.equal(ring.note === null, value(expected) !== null, name)
  }
}

const { updatedAgo, claude } = build(NOW, zh, { claude: {} })
assert.equal(updatedAgo(NOW - 59 * 60), '59分钟前更新')
assert.equal(updatedAgo(NOW - 3 * 3600), '3小时前更新')
assert.equal(updatedAgo(NOW - 47 * 3600), '47小时前更新')
assert.equal(updatedAgo(NOW - 48 * 3600), '2天前更新')
assert.equal(updatedAgo(null), '')
assert.deepEqual(claude('five_hour'), { pct: null, reset: null })
