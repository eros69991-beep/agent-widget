// Claude Code 插件：每聊完一轮，把额度交给小组件的 collector.py。
// 状态栏只有终端版才有，这个插件让 Claude 应用的 Code 页也能实时更新。
// 额度是 Claude 回复时自带的，这里不联网，也不读令牌。

// 安装小组件必须先有苹果命令行工具，所以这个 Python 一定在。应用里的 PATH 不一定有 python3，写全路径才稳
const PYTHON = '/usr/bin/python3'
const WINDOWS = ['five_hour', 'seven_day']
const TIMEOUT_MS = 5000

// 换成和状态栏一样的格式，这样 collector.py 用同一段代码保存。没有可用的数字就返回 null
export function toStatusline(rateLimits) {
  const out = {}
  for (const limit of Array.isArray(rateLimits) ? rateLimits : []) {
    if (!WINDOWS.includes(limit?.kind) || !Number.isFinite(limit.percentUsed)) continue
    const resetMs = Date.parse(limit.resetsAt)
    out[limit.kind] = {
      used_percentage: limit.percentUsed,
      resets_at: Number.isFinite(resetMs) ? Math.floor(resetMs / 1000) : null,
    }
  }
  return Object.keys(out).length ? { rate_limits: out } : null
}

async function send($, rateLimits) {
  const payload = toStatusline(rateLimits)
  const home = await $.env.get('HOME')
  if (!payload || !home) return
  const result = await $.process.run(
    [PYTHON, `${home}/.agent-widget/collector.py`, 'claude-mod'],
    { stdin: JSON.stringify(payload), timeoutMs: TIMEOUT_MS },
  )
  if (result.exitCode !== 0) throw new Error(result.stderr.trim() || `exit ${result.exitCode}`)
}

export function register(on) {
  on('session.measure', async ($, e, next) => {
    const result = await next(e)
    // 小组件出问题不能影响用户用 Claude Code，所以只写进调试日志
    try {
      await send($, e.rateLimits)
    } catch (error) {
      $.ui.log(`额度没交给小组件: ${error?.message ?? error}`, { to: 'debug' })
    }
    return result
  })
}
