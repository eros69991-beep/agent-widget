# Agent 额度小组件 · Windows 安装脚本
$AwZh = (Get-UICulture).TwoLetterISOLanguageName -eq 'zh'
# 用 Windows 自带的 .NET Framework 编译器编译，不需要装任何东西。
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

$src = Join-Path $PSScriptRoot '*.cs'   # 这个文件夹里的 .cs 一起编译，以后再拆文件不用改这里
$fw = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
if (-not (Test-Path (Join-Path $fw 'csc.exe'))) { $fw = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319' }
$csc = Join-Path $fw 'csc.exe'
if (-not (Test-Path $csc)) {
    Write-Host $(if ($AwZh) { '没有找到 .NET Framework 4 的编译器（csc.exe）。' } else { 'Couldn''t find the .NET Framework 4 compiler (csc.exe).' }) -ForegroundColor Red
    Write-Host $(if ($AwZh) { 'Windows 10 / 11 一般都自带。请在“启用或关闭 Windows 功能”里打开 .NET Framework 4.8 后重试。' } else { 'Windows 10 / 11 usually include it. Turn on .NET Framework 4.8 in "Turn Windows features on or off" and try again.' })
    exit 1
}

$dest = Join-Path $env:LOCALAPPDATA 'AgentWidget'
$exe = Join-Path $dest 'AgentWidget.exe'
New-Item -ItemType Directory -Force -Path $dest | Out-Null

Write-Host $(if ($AwZh) { '1/3 编译小组件…' } else { '1/3 Building the widget…' })
Get-Process -Name AgentWidget -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 600
& $csc /nologo /target:winexe /optimize+ /codepage:65001 "/out:$exe" `
    /reference:System.Management.dll /reference:System.Windows.Forms.dll /reference:System.Drawing.dll `
    $src
if ($LASTEXITCODE -ne 0) {
    Write-Host ''
    Write-Host $(if ($AwZh) { '编译失败。请把上面的报错截图发到 GitHub Issues。' } else { 'Build failed. Please post a screenshot of the error above in GitHub Issues.' }) -ForegroundColor Red
    exit 1
}

Write-Host $(if ($AwZh) { '2/3 设置开机启动…' } else { '2/3 Setting it to start with Windows…' })
$run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
Set-ItemProperty -Path $run -Name 'AgentWidget' -Value ('"' + $exe + '"')

# 给 Claude Code 装上额度插件。放在这个文件夹里它会自动加载，不用改它的设置
$claude = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $env:USERPROFILE '.claude' }
$mod = Join-Path $PSScriptRoot '..\claude-mod'
if ((Test-Path $claude) -and (Test-Path $mod)) {
    try {
        $modDest = Join-Path $claude 'skills\agent-widget-quota'
        New-Item -ItemType Directory -Force -Path $modDest | Out-Null
        Copy-Item -Path (Join-Path $mod '*') -Destination $modDest -Recurse -Force
        Write-Host $(if ($AwZh) { '  已给 Claude Code 装上额度插件，新开的会话会自动用上' } else { '  Added a quota plugin to Claude Code; new sessions pick it up automatically' })
    } catch {
        # 插件只是让数字更新得更快，装不上也不能挡住小组件
        Write-Host $(if ($AwZh) { "  额度插件没装上，不影响使用：$($_.Exception.Message)" } else { "  Couldn't add the quota plugin; the widget still works: $($_.Exception.Message)" }) -ForegroundColor Yellow
    }
}

Write-Host $(if ($AwZh) { '3/3 启动小组件…' } else { '3/3 Starting the widget…' })
Start-Process -FilePath $exe

Write-Host ''
Write-Host $(if ($AwZh) { '安装完成。桌面右上角会出现小组件：按住可以拖动，右键可以刷新或退出。' } else { 'Done! The widget is in the top-right corner of your desktop. Drag to move it; right-click to refresh or quit.' }) -ForegroundColor Green
Write-Host $(if ($AwZh) { '没装任何 agent、只想看效果：双击“演示数据.bat”。' } else { 'No AI tools yet? Double-click Demo.bat to see sample data.' })
Write-Host $(if ($AwZh) { '圆环一直显示“—”的话，双击文件夹里的“排查问题.bat”，把弹出的日志发到 GitHub Issues。' } else { 'Rings stuck on "—"? Double-click Troubleshoot.bat and post the log in GitHub Issues.' })
