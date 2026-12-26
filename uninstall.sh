#!/bin/bash
# Agent 额度小组件 卸载脚本
# 界面语言：系统首选语言是中文就显示中文，否则显示英文
_aw_lang=$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2p' | tr -d ' ",')
case "$_aw_lang" in zh*) AW_ZH=1 ;; *) AW_ZH=0 ;; esac
t() { if [ "$AW_ZH" = 1 ]; then echo "$1"; else echo "$2"; fi; }
cd "$(dirname "$0")"
LABEL=io.github.eros69991-beep.agentwidget
for P in "$HOME/Library/LaunchAgents/$LABEL.plist" "$HOME/Library/LaunchAgents/com.eros.agentwidget.plist"; do
  launchctl bootout "gui/$(id -u)" "$P" 2>/dev/null || true
  rm -f "$P"
done
pkill -x AgentWidget 2>/dev/null || true
pkill -x MuseLogin 2>/dev/null || true   # 登录窗口还开着的话，会把刚删的网页数据又写回来
rm -rf "$HOME/Applications/AgentWidget.app"
# 只改回状态栏，其他设置不动。要在删 .agent-widget 之前做，原来的命令存在里面
restore() {
  python3 scripts/configure.py --restore "$1" "$HOME/.agent-widget/$2" ||
    t "没能改回状态栏。请打开 $1，删掉 statusLine 那一段，不然状态栏会报错。" "Couldn't restore the status line. Open $1 and delete the statusLine section, or the status line will show an error."
}
restore "$HOME/.claude/settings.json" prev_claude.txt
restore "$HOME/.gemini/antigravity-cli/settings.json" prev_gemini.txt
# 也要在删 .agent-widget 之前做，附加账号的清单存在里面
python3 scripts/forget_logins.py ||
  t "没能删掉小组件存的登录。请打开“钥匙串访问”，搜 AgentWidget，自己删掉。" "Couldn't remove the sign-ins the widget saved. Open Keychain Access, search for AgentWidget and delete them."
rm -rf "$HOME/.claude/skills/agent-widget-quota"
rm -rf "$HOME/.agent-widget"
t "已卸载。" "Uninstalled."
