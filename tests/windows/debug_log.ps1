# 测 AgentWidget.exe --debug 的日志：连不上 Antigravity 时要写出原因，而且不能带出令牌。
# 用户会把这份日志贴到 GitHub 上，所以令牌漏进去等于公开。
# 用法：pwsh tests/windows/debug_log.ps1 -Exe 编译好的程序。只在 CI 上跑
param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference = 'Stop'

# 这个测试会在用户文件夹里放假的 Antigravity 文件，还会重写额度数据，不能在真的在用的电脑上跑
if (-not $env:CI) { Write-Output '只能在 CI 上跑，会动到真实数据'; exit 1 }

# 故意挑这个词当假令牌：连接被拒绝时，系统的报错里正好有它，这样才测得出有没有换掉。
# 随便编一个的话，报错里本来就不会出现，测试永远是绿的
$FakeToken = 'refused'
$HubPort = 50998          # 没有程序在听，http 和 https 都会失败
$TimeoutMs = 60000

$userHome = [Environment]::GetFolderPath('UserProfile')
$daemon = Join-Path $userHome '.gemini/antigravity/daemon'
$log = Join-Path $userHome '.agent-widget/debug.log'

New-Item -ItemType Directory -Force $daemon | Out-Null
# 小组件只认还活着的进程，所以填这个脚本自己的编号
@{ pid = $PID; csrfToken = $FakeToken } | ConvertTo-Json | Set-Content (Join-Path $daemon "hub_$HubPort.json")

$widget = Start-Process $Exe -ArgumentList '--debug' -PassThru
if (-not $widget.WaitForExit($TimeoutMs)) { $widget.Kill(); Write-Output '小组件超时没退出'; exit 1 }
Get-Process notepad -ErrorAction SilentlyContinue | Stop-Process   # --debug 会顺手打开记事本

$lines = Get-Content $log -Encoding utf8
$lines | Write-Output
$attempts = @($lines | Where-Object { $_ -match "gemini: pid $PID " })

$problems = @()
if ($attempts.Count -lt 2) { $problems += "http 和 https 应该各试一次，日志里只有 $($attempts.Count) 次" }
foreach ($line in $attempts) {
    if ($line -notmatch '(failed: |不行：)\S') { $problems += "没写原因：$line" }
}
if (-not ($attempts -match '\*\*\*')) { $problems += "报错里没有出现过 '$FakeToken'，这次测不出令牌有没有换掉" }
if ($lines -match [regex]::Escape($FakeToken)) { $problems += '令牌漏进日志了' }

if ($problems) { Write-Output '' '没通过：' $problems; exit 1 }
Write-Output '' '通过：写了原因，没有漏令牌'
exit 0
