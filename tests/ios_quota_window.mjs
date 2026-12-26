// ios/AgentUsage.js 的额度窗口测试，由 tests/test_quota_window.py 运行。参数是两张情况表的路径。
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

const grace = source.match(/^const RESET_GRACE = .*$/m)
assert.ok(grace, '找不到 RESET_GRACE')
const names = ['num', 'remainingPercent', 'windowRing', 'updatedAgo', 'winObj', 'claude', 'codex',
  'isFromBeforeReset', 'leftPercent', 'leftRing', 'bestRing', 'agBucket', 'fmtMoney', 'buildExtraProvider']
const build = new Function('now', 'i18n', 'data', `
  ${grace[0]}
  ${names.map(take).join('\n')}
  return { ${names.join(', ')} }`)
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

// 直接给"还剩多少"的几家
const leftRows = readFileSync(process.argv[3], 'utf8').split('\n').filter(line => line && !line.startsWith('#'))
assert.ok(leftRows.length > 0, '第二张情况表是空的')
for (const row of leftRows) {
  const [name, left, reset, updated, expected] = row.split('\t')
  const total = { remaining_pct: Number(left), resets_at: at(reset), updated: at(updated) }
  const bucket = { remaining_fraction: Number(left) / 100, reset_epoch: at(reset) }
  const data = { gemini: { updated: at(updated), quota: { 'gemini-5h': bucket } } }
  const services = { cursor: total, windsurf: total, trae: total, grokbot: total, workbuddy: total }
  const ios = build(NOW, zh, { ...data, ...services })
  const rings = Object.keys(services).map(k => ios.buildExtraProvider(k)[0][1])
  rings.push(ios.agBucket('gemini', ['5h']), ios.bestRing({ primary_pct: Number(left), reset_at: at(reset) }, at(updated)))
  assert.equal(ios.leftPercent(Number(left), at(reset), at(updated), NOW), value(expected), name)
  for (const ring of rings) {
    assert.equal(ring.pct === null ? null : Math.round(ring.pct * 1e6) / 1e6, value(expected), name)
    assert.equal(ring.note === null, value(expected) !== null, name)
    if (value(expected) === null) assert.notEqual(ring.reset, null, `${name}：要留着重置时间，不然圆环会消失`)
  }
}

// 积分和次数是重置之前的就不显示，钱照旧
const old = { updated: NOW - 9000, resets_at: NOW - 7200, remaining_pct: 41 }
const texts = (more) => {
  const d = { ...old, ...more }
  const ios = build(NOW, zh, { workbuddy: d, trae: d })
  return [ios.buildExtraProvider('workbuddy')[0]?.[1].valueText, ios.buildExtraProvider('trae').map(r => r[1].valueText)]
}
assert.deepEqual(texts({ remaining_credits: 123, remaining_requests: 45 }), [null, [null]])
assert.deepEqual(texts({ remaining_credits: 123, remaining_requests: 45, updated: NOW - 60 }), ['123', ['45']])
assert.deepEqual(texts({ balance: 12.5 })[1], [null, '$12.5'])
const kept = build(NOW, zh, {}).bestRing({ primary_pct: 41, reset_at: NOW - 7200, value_text: '¥12' }, NOW - 9000)
assert.deepEqual([kept.pct, kept.valueText], [41, '¥12'])
