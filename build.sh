#!/bin/bash
# 只用命令行工具编译，不需要 Xcode
set -e
# 界面语言：系统首选语言是中文就显示中文，否则显示英文
_aw_lang=$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2p' | tr -d ' ",')
case "$_aw_lang" in zh*) AW_ZH=1 ;; *) AW_ZH=0 ;; esac
t() { if [ "$AW_ZH" = 1 ]; then echo "$1"; else echo "$2"; fi; }
cd "$(dirname "$0")"
APP=build/AgentWidget.app
HELPER="$APP/Contents/Helpers/MuseLogin.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$HELPER/Contents/MacOS"
cp Info.plist "$APP/Contents/"
cat > "$HELPER/Contents/Info.plist" <<'PL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>MuseLogin</string>
  <key>CFBundleDisplayName</key><string>Agent Widget</string>
  <key>CFBundleIdentifier</key><string>io.github.eros69991-beep.agentwidget.muselogin</string>
  <key>CFBundleExecutable</key><string>MuseLogin</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PL
# -j4：同时用 4 个核编译，快一半左右
swiftc -j4 -O -swift-version 5 Sources/main.swift Sources/AppLang.swift Sources/ErrorLog.swift Sources/MenuBarTip.swift Sources/IslandScreenPlan.swift Sources/WidgetTypes.swift Sources/OpenWindows.swift Sources/WidgetModel.swift Sources/WidgetViews.swift Sources/ProviderDetailView.swift Sources/IslandView.swift Sources/IslandHover.swift Sources/QuotaWindow.swift Sources/RingPick.swift -o "$APP/Contents/MacOS/AgentWidget"
swiftc -j4 -O -swift-version 5 Sources/MuseLogin.swift Sources/KeychainStore.swift Sources/Orchestrator.swift Sources/AppLang.swift Sources/ErrorLog.swift Sources/QuotaWindow.swift Sources/SettingsStatus.swift Sources/WebQuotaScripts.swift Sources/WebQuotaParsers.swift Sources/WebLoginConfig.swift Sources/WebLoginWindow.swift Sources/GeminiAppLoginHook.swift Sources/CursorLoginHook.swift Sources/MuseLoginHook.swift Sources/ProvidersSettingsModel.swift Sources/ProvidersSettingsView.swift -o "$HELPER/Contents/MacOS/MuseLogin"
codesign --force --sign - "$HELPER" >/dev/null 2>&1 || true
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
t "编译完成：$APP" "Build finished: $APP"
