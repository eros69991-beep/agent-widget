# 编译并运行 QuotaWindowTest.cs：额度太久没更新时显示横线，更新时间隔一会儿同步一次。
# 用法：pwsh tests/windows/quota_window.ps1 -Exe 编译好的程序。只在 CI 上跑
param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference = 'Stop'

# 这个测试会重写额度数据，还会新建再删掉 iCloudDrive 文件夹，不能在真的在用的电脑上跑
if (-not $env:CI) { Write-Output '只能在 CI 上跑，会动到真实数据'; exit 1 }

[Console]::OutputEncoding = [Text.Encoding]::UTF8
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$root = Split-Path (Split-Path $PSScriptRoot)
$test = Join-Path (Split-Path $Exe) 'QuotaWindowTest.exe'
& $csc /nologo /target:exe /codepage:65001 /main:AgentWidget.QuotaWindowTest "/out:$test" `
    /reference:System.Management.dll /reference:System.Windows.Forms.dll /reference:System.Drawing.dll `
    "$root\windows\*.cs" "$PSScriptRoot\QuotaWindowTest.cs"
if ($LASTEXITCODE -ne 0) { exit 1 }

New-Item -ItemType Directory -Force (Join-Path $env:USERPROFILE '.agent-widget') | Out-Null
& $test "$root\tests\quota_window_cases.tsv" "$root\tests\quota_left_cases.tsv"
exit $LASTEXITCODE
