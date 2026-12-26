#!/bin/bash
# Agent 额度小组件 安装脚本
set -e
# 界面语言：系统首选语言是中文就显示中文，否则显示英文
_aw_lang=$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2p' | tr -d ' ",')
case "$_aw_lang" in zh*) AW_ZH=1 ;; *) AW_ZH=0 ;; esac
t() { if [ "$AW_ZH" = 1 ]; then echo "$1"; else echo "$2"; fi; }
cd "$(dirname "$0")"

if ! command -v swiftc >/dev/null || ! command -v python3 >/dev/null; then
  t "缺少苹果命令行工具。请先在终端运行下面这条命令，装好后再重新安装：" "Apple's command line tools are missing. Run this command in Terminal, then run the installer again:"
  echo "    xcode-select --install"
  exit 1
fi

t "1/5 编译小组件…" "1/5 Building the widget…"
bash build.sh

t "2/5 安装查询脚本…" "2/5 Installing the scripts…"
mkdir -p "$HOME/.agent-widget"
cp scripts/common.py scripts/collector.py scripts/fetcher.py scripts/fetch_common.py scripts/fetch_local.py scripts/fetch_keys.py scripts/fetch_web.py scripts/fetch_accounts.py scripts/claude_schedule.py scripts/analyzer.py scripts/analyzer_metrics.py scripts/analyzer_logs.py scripts/analyzer_tips.py scripts/analyzer_accounts.py scripts/orchestrator.py "$HOME/.agent-widget/"
chmod +x "$HOME/.agent-widget/collector.py" "$HOME/.agent-widget/fetcher.py" "$HOME/.agent-widget/analyzer.py" "$HOME/.agent-widget/orchestrator.py"

t "3/5 配置状态栏（备用数据来源）…" "3/5 Setting up the status line (backup data source)…"
if [ -d "$HOME/.claude" ]; then
  python3 scripts/configure.py "$HOME/.claude/settings.json" \
    "python3 $HOME/.agent-widget/collector.py claude" "$HOME/.agent-widget/prev_claude.txt"
  # 放在这个文件夹里，Claude Code 会自动加载，不用改它的设置
  MOD_DIR="$HOME/.claude/skills/agent-widget-quota"
  mkdir -p "$MOD_DIR"
  cp -R claude-mod/. "$MOD_DIR/"
  t "  已给 Claude Code 装上额度插件，新开的会话会自动用上" "  Added a quota plugin to Claude Code; new sessions pick it up automatically"
else
  t "  没有检测到 Claude Code，跳过" "  Claude Code not found, skipping"
fi
if [ -d "$HOME/.gemini/antigravity-cli" ]; then
  python3 scripts/configure.py "$HOME/.gemini/antigravity-cli/settings.json" \
    "python3 $HOME/.agent-widget/collector.py gemini" "$HOME/.agent-widget/prev_gemini.txt"
else
  t "  没有检测到 Antigravity 命令行版（agy），跳过（不影响使用）" "  Antigravity CLI (agy) not found, skipping (that's fine)"
fi

t "4/5 安装应用并设置开机启动…" "4/5 Installing the app and setting it to open at login…"
mkdir -p "$HOME/Applications"
pkill -x AgentWidget 2>/dev/null || true
rm -rf "$HOME/Applications/AgentWidget.app"
cp -R build/AgentWidget.app "$HOME/Applications/"
LABEL=io.github.eros69991-beep.agentwidget
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$HOME/Applications/AgentWidget.app/Contents/MacOS/AgentWidget</string></array>
  <key>RunAtLoad</key><true/>
</dict></plist>
PL
# 清理早期版本留下的启动项
OLD="$HOME/Library/LaunchAgents/com.eros.agentwidget.plist"
[ -f "$OLD" ] && { launchctl bootout "gui/$(id -u)" "$OLD" 2>/dev/null || true; rm -f "$OLD"; }

t "5/5 第一次查询额度…" "5/5 Checking your quota for the first time…"
t "  如果弹出“security 想要访问钥匙串中的 Claude Code-credentials”，请点【始终允许】。" "  If you see \"security wants to access Claude Code-credentials in your keychain\", click Always Allow."
t "  这是读取 Claude Code 的登录令牌，只在本机使用，详见 README 的「隐私」一节。" "  This reads Claude Code's sign-in token. It stays on this Mac; see Privacy in the README."
python3 "$HOME/.agent-widget/fetcher.py" --force || true

launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo ""
t "安装完成。桌面右上角会出现小组件：拖动可以移动位置，右键可以刷新或退出。" "Done! The widget is in the top-right corner of your desktop. Drag to move it; right-click to refresh or quit."
t "菜单栏里也有一个小图标；把小组件拖到屏幕顶部正中松手，会变成灵动岛。" "There's also an icon in the menu bar. Drag the widget to the top center of the screen to turn it into a Dynamic Island."
