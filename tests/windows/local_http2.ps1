# 测 windows/LocalHttp2.cs：小组件能不能从只收 HTTP/2 的本地服务读到额度；对方不正常时，会不会卡死、有没有写原因。
# 用法：pwsh tests/windows/local_http2.ps1 -Exe 编译好的程序。只在 CI 上跑，要有 Node
param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference = 'Stop'

# 这个测试会在用户文件夹里放假的 Antigravity 文件，还会重写额度数据，不能在真的在用的电脑上跑
if (-not $env:CI) { Write-Output '只能在 CI 上跑，会动到真实数据'; exit 1 }

$FakeToken = 'fake-token-for-tests'   # 和 fake_hub.js 里的一样
$FirstPort = 51000
$TimeoutMs = 30000                    # 每种情况最多等这么久。http 和 https 各 5 秒，正常远远用不到

# 每种情况，日志里 http 那一行应该写什么（英文 | 中文）。替身怎么做见 fake_hub.js；closed 是根本没有服务
$expected = [ordered]@{
    good      = '-> ok'
    fussy     = '-> ok'
    forbidden = 'HTTP 403'
    notJson   = 'could not read the response|看不懂返回的内容'
    noQuota   = 'no quota in the response|返回里没有额度'
    http1     = 'speaks HTTP/1|说的是 HTTP/1'
    garbage   = 'may not be HTTP/2|可能不是 HTTP/2'
    hangUp    = 'closed|aborted|断开'
    silent    = 'timed out|超时'
    drip      = 'timed out|超时'
    closed    = 'refused|拒绝'
}

$userHome = [Environment]::GetFolderPath('UserProfile')
$daemon = Join-Path $userHome '.gemini/antigravity/daemon'
$data = Join-Path $userHome '.agent-widget'
New-Item -ItemType Directory -Force $daemon | Out-Null

function Wait-Port($port) {
    foreach ($i in 1..50) {
        $client = [Net.Sockets.TcpClient]::new()
        try { $client.Connect('127.0.0.1', $port); return } catch { Start-Sleep -Milliseconds 100 } finally { $client.Dispose() }
    }
    throw "替身没跑起来，端口 $port"
}

$problems = @()
$port = $FirstPort
foreach ($name in $expected.Keys) {
    $port++
    Remove-Item (Join-Path $daemon 'hub_*.json'), (Join-Path $data 'gemini.json') -ErrorAction SilentlyContinue
    # 小组件只认还活着的进程，所以填这个脚本自己的编号
    @{ pid = $PID; csrfToken = $FakeToken } | ConvertTo-Json | Set-Content (Join-Path $daemon "hub_$port.json")

    $hub = $null
    try {
        if ($name -ne 'closed') {
            $hub = Start-Process node -ArgumentList "`"$PSScriptRoot/fake_hub.js`"", $name, $port -PassThru
            Wait-Port $port
        }
        $widget = Start-Process $Exe -ArgumentList '--debug' -PassThru
        if (-not $widget.WaitForExit($TimeoutMs)) { $widget.Kill(); $problems += "${name}：卡住了，$TimeoutMs 毫秒还没退出"; continue }
    } finally {
        if ($hub) { Stop-Process -Id $hub.Id -ErrorAction SilentlyContinue }
        Get-Process notepad -ErrorAction SilentlyContinue | Stop-Process   # --debug 会顺手打开记事本
    }

    $lines = Get-Content (Join-Path $data 'debug.log') -Encoding utf8
    $line = @($lines | Where-Object { $_ -match "gemini: pid $PID .*$port http " })[0]
    Write-Output ("{0,-10} {1}" -f $name, $line)
    if ($line -notmatch $expected[$name]) { $problems += "${name}：日志不对，应该有 $($expected[$name])" }
    if ($lines -match $FakeToken) { $problems += "${name}：令牌漏进日志了" }

    # 该读到的要读对，不该读到的不能留下数据
    $file = Join-Path $data 'gemini.json'
    $remaining = if (Test-Path $file) { (Get-Content $file -Raw -Encoding utf8 | ConvertFrom-Json).quota.'gemini-5h'.remaining_fraction }
    $want = if ($expected[$name] -eq '-> ok') { 0.25 }
    if ($remaining -ne $want) { $problems += "${name}：额度应该是 '$want'，读到的是 '$remaining'" }
}

if ($problems) { Write-Output '' '没通过：' $problems; exit 1 }
Write-Output '' "通过：$($expected.Count) 种情况都对"
exit 0
