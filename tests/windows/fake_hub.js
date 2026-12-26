// 假的 Antigravity 本地服务，给 local_http2.ps1 用。数据全是编的。
// 用法：node fake_hub.js 情况 端口。情况见最下面的表
const http2 = require('node:http2')
const http = require('node:http')
const net = require('node:net')

const TOKEN = 'fake-token-for-tests'
const PATH = '/exa.language_server_pb.LanguageServerService/RetrieveUserQuotaSummary'
const QUOTA = { response: { groups: [{ buckets: [{ bucketId: 'gemini-5h', remainingFraction: 0.25 }] }] } }

// 和真的一样挑剔：请求有一处不对就不给数据，这样才测得出请求发得对不对
function check(req, body) {
  if (req.httpVersion !== '2.0') return 505
  if (req.method !== 'POST' || req.url !== PATH) return 404
  if (req.headers['content-type'] !== 'application/json' || req.headers['connect-protocol-version'] !== '1') return 415
  if (req.headers['x-codeium-csrf-token'] !== TOKEN) return 403
  try { return JSON.parse(body).metadata.ideName === 'antigravity' ? 200 : 400 } catch { return 400 }
}

function hub(reply, options = {}) {
  return http2.createServer(options, (req, res) => {
    let body = ''
    req.on('data', chunk => { body += chunk })
    req.on('end', () => reply(res, check(req, body), req))
  })
}

function send(res, status, body) {
  res.writeHead(status, { 'content-type': 'application/json' })
  res.end(body)
}

// 协议允许、但不常见的写法全用上：先说“稍等”，中途问“还在吗”，垫没用的字节，正文 200 KB 分很多次发，最后再补一段头
function sendFussy(res, status, req) {
  if (status !== 200) return send(res, status, '')
  const session = req.stream.session
  req.stream.additionalHeaders({ ':status': 103 })
  // 对方没回 PING 或没确认 SETTINGS，就一直不给结果
  session.ping(() => {
    if (session.pendingSettingsAck) return
    res.writeHead(200, { 'x-long': 'x'.repeat(30000) })
    res.addTrailers({ 'x-done': 'yes' })
    res.end(JSON.stringify({ ...QUOTA, filler: '额'.repeat(70000) }))
  })
}

const SCENARIOS = {
  good: () => hub((res, status) => send(res, status, JSON.stringify(QUOTA))),
  fussy: () => hub(sendFussy, { paddingStrategy: http2.constants.PADDING_STRATEGY_MAX, maxSendHeaderBlockLength: 65536 }),
  forbidden: () => hub(res => send(res, 403, '{}')),
  notJson: () => hub((res, status) => send(res, status, '<html>')),
  noQuota: () => hub((res, status) => send(res, status, '{}')),
  http1: () => http.createServer((req, res) => res.end('{}')),
  garbage: () => net.createServer(socket => { socket.on('error', () => {}); socket.write(Buffer.alloc(64, 0xee)) }),
  hangUp: () => net.createServer(socket => { socket.on('error', () => {}); socket.end() }),
  silent: () => net.createServer(socket => { socket.on('error', () => {}) }),
  // 一直有动静，就是不给结果：每 0.3 秒发一个合法的 PING
  drip: () => net.createServer(socket => {
    const timer = setInterval(() => socket.write(Buffer.from('0000080600000000000000000000000000', 'hex')), 300)
    socket.on('error', () => {})
    socket.on('close', () => clearInterval(timer))
  }),
}

const [scenario, port] = process.argv.slice(2)
SCENARIOS[scenario]().listen(Number(port), '127.0.0.1')
