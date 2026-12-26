// 打开登录窗口、模型管理设置窗口与任务助手窗口的快捷入口。
import AppKit

func openMuseLoginWindow() {
    controller()?.openHelper(args: [])
}

func openWorkBuddyLoginWindow() {
    controller()?.openHelper(args: ["--workbuddy"])
}

func openGrokBotLoginWindow() {
    controller()?.openHelper(args: ["--grokbot"])
}

func openGeminiAppLoginWindow() {
    controller()?.openHelper(args: ["--geminiapp"])
}

func openCursorLoginWindow() {
    controller()?.openHelper(args: ["--cursor"])
}

func openWindsurfLoginWindow() {
    controller()?.openHelper(args: ["--windsurf"])
}

func openTraeLoginWindow() {
    controller()?.openHelper(args: ["--trae"])
}

func openProvidersManager() {
    controller()?.openHelper(args: ["--settings"])
}

func openOrchestratorWindow() {
    controller()?.popover.performClose(nil)
    controller()?.openHelper(args: ["--orchestrator"])
}
