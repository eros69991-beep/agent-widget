#!/bin/bash
# Agent 额度小组件 卸载脚本
# 界面语言：系统首选语言是中文就显示中文，否则显示英文
_aw_lang=$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2p' | tr -d ' ",')
case "$_aw_lang" in zh*) AW_ZH=1 ;; *) AW_ZH=0 ;; esac
t() { if [ "$AW_ZH" = 1 ]; then echo "$1"; else echo "$2"; fi; }
LABEL=io.github.eros69991-beep.agentwidget
for P in "$HOME/Library/LaunchAgents/$LABEL.plist" "$HOME/Library/LaunchAgents/com.eros.agentwidget.plist"; do
  launchctl bootout "gui/$(id -u)" "$P" 2>/dev/null || true
  rm -f "$P"
done
pkill -x AgentWidget 2>/dev/null || true
rm -rf "$HOME/Applications/AgentWidget.app"
for f in "$HOME/.claude/settings.json" "$HOME/.gemini/antigravity-cli/settings.json"; do
  [ -f "$f.bak-agent-widget" ] && mv "$f.bak-agent-widget" "$f" && t "已还原 $f" "Restored $f"
done
rm -rf "$HOME/.claude/skills/agent-widget-quota"
rm -rf "$HOME/.agent-widget"
t "已卸载。" "Uninstalled."
