# Agent 额度小组件 · Windows 卸载脚本
$AwZh = (Get-UICulture).TwoLetterISOLanguageName -eq 'zh'
$ErrorActionPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

Get-Process -Name AgentWidget | Stop-Process -Force
Start-Sleep -Milliseconds 600
Remove-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'AgentWidget'
Remove-Item -Recurse -Force (Join-Path $env:LOCALAPPDATA 'AgentWidget')
Remove-Item -Recurse -Force (Join-Path $env:USERPROFILE '.agent-widget')
$claude = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $env:USERPROFILE '.claude' }
Remove-Item -Recurse -Force (Join-Path $claude 'skills\agent-widget-quota')

Write-Host $(if ($AwZh) { '已卸载：删除了小组件、开机启动项、Claude Code 里的额度插件和 .agent-widget 数据文件夹。' } else { 'Uninstalled: removed the widget, its startup entry, the Claude Code quota plugin and the .agent-widget folder.' }) -ForegroundColor Green
Write-Host $(if ($AwZh) { '（iCloud 云盘里的 AgentWidget 文件夹没有动，iPhone 小组件不需要的话可以自己删掉。）' } else { '(The AgentWidget folder in iCloud Drive was left alone. Delete it yourself if you don''t need it for the iPhone widget.)' })
