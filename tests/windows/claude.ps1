# 编译并运行 ClaudeTest.cs：Windows 的 Claude 额度什么时候该查、查完记了什么、存得对不对。
# 用法：pwsh tests/windows/claude.ps1 -Exe 编译好的程序。只在 CI 上跑
param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference = 'Stop'

# 这个测试会在用户文件夹里放假的 Claude 登录文件，还会重写额度数据，不能在真的在用的电脑上跑
if (-not $env:CI) { Write-Output '只能在 CI 上跑，会动到真实数据'; exit 1 }

[Console]::OutputEncoding = [Text.Encoding]::UTF8
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$root = Split-Path (Split-Path $PSScriptRoot)
$test = Join-Path (Split-Path $Exe) 'ClaudeTest.exe'
& $csc /nologo /target:exe /codepage:65001 /main:AgentWidget.ClaudeTest "/out:$test" `
    /reference:System.Management.dll /reference:System.Windows.Forms.dll /reference:System.Drawing.dll `
    "$root\windows\*.cs" "$PSScriptRoot\ClaudeTest.cs"
if ($LASTEXITCODE -ne 0) { exit 1 }

New-Item -ItemType Directory -Force (Join-Path $env:USERPROFILE '.agent-widget') | Out-Null
& $test
exit $LASTEXITCODE
