# 测 Claude Code 插件在 Windows 上能不能把额度交给真的 AgentWidget.exe。
# 用法：pwsh tests/windows/claude_mod.ps1 -Exe 编译好的程序。只在 CI 上跑，要有 Node
param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference = 'Stop'

# 这个测试会重写额度数据，不能在真的在用的电脑上跑
if (-not $env:CI) { Write-Output '只能在 CI 上跑，会动到真实数据'; exit 1 }

# 按安装后的位置放好，路径里故意带空格：很多人的用户名有空格
$localAppData = Join-Path (Split-Path $Exe) 'Local App Data'
New-Item -ItemType Directory -Force (Join-Path $localAppData 'AgentWidget') | Out-Null
Copy-Item $Exe (Join-Path $localAppData 'AgentWidget\AgentWidget.exe') -Force
$file = Join-Path $env:USERPROFILE '.agent-widget\claude.json'
Remove-Item $file -ErrorAction SilentlyContinue

$env:MOD_TEST_LOCALAPPDATA = $localAppData
node --test "$PSScriptRoot/../claude_mod.test.mjs"
if ($LASTEXITCODE -ne 0) { exit 1 }

if (-not (Test-Path $file)) { Write-Output '没通过：没有存下 claude.json'; exit 1 }
$saved = Get-Content $file -Raw -Encoding utf8 | ConvertFrom-Json
$got = '{0} {1} {2} {3} {4}' -f $saved.source, $saved.five_hour.used_percentage, $saved.five_hour.resets_at, $saved.seven_day.used_percentage, $saved.seven_day.resets_at
$want = 'mod 61 1800007200 12.5 1800259200'
if ($got -ne $want) { Write-Output "没通过：应该存成 '$want'，存的是 '$got'"; exit 1 }
Write-Output "通过：$got"
exit 0
