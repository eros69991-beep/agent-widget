# 编译并运行 ErrorLogTest.cs：没查到、没同步、没存下时，errors.log 里要留一行。最后再试一次真的程序。
# 用法：pwsh tests/windows/error_log.ps1 -Exe 编译好的程序。只在 CI 上跑
param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference = 'Stop'

# 这个测试会放假的登录文件，重写额度数据，还会新建再删掉 iCloudDrive 文件夹，不能在真的在用的电脑上跑
if (-not $env:CI) { Write-Output '只能在 CI 上跑，会动到真实数据'; exit 1 }

[Console]::OutputEncoding = [Text.Encoding]::UTF8
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$root = Split-Path (Split-Path $PSScriptRoot)
$test = Join-Path (Split-Path $Exe) 'ErrorLogTest.exe'
& $csc /nologo /target:exe /codepage:65001 /main:AgentWidget.ErrorLogTest "/out:$test" `
    /reference:System.Management.dll /reference:System.Windows.Forms.dll /reference:System.Drawing.dll `
    "$root\windows\*.cs" "$PSScriptRoot\ErrorLogTest.cs"
if ($LASTEXITCODE -ne 0) { exit 1 }

$dir = Join-Path $env:USERPROFILE '.agent-widget'
New-Item -ItemType Directory -Force $dir | Out-Null
& $test
if ($LASTEXITCODE -ne 0) { exit 1 }

# 插件送来看不懂的内容
$log = Join-Path $dir 'errors.log'
$bad = Join-Path (Split-Path $Exe) 'bad.json'
Set-Content $bad '{"rate_limits": '
$widget = Start-Process $Exe -ArgumentList '--claude-mod' -RedirectStandardInput $bad -PassThru -Wait
if ($widget.ExitCode -ne 1) { Write-Output "没通过：看不懂的内容应该算失败，返回了 $($widget.ExitCode)"; exit 1 }
$line = Get-Content $log -Encoding utf8
Remove-Item $log
if ($line -notmatch '^[-\d]{10} [:\d]{8} claude-mod FormatException$') { Write-Output "没通过：插件出错要记，日志是 '$line'"; exit 1 }
Write-Output "通过：$line"
exit 0
