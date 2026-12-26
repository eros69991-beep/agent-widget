// 主程序（AgentWidget）与 Helper 程序（MuseLogin / Orchestrator）共用的界面语言检测与中英文文案切换。
import Foundation

enum AppLang {
    static var isChinese: Bool = (Locale.preferredLanguages.first ?? "").hasPrefix("zh")
}

func loc(_ zh: String, _ en: String) -> String { AppLang.isChinese ? zh : en }
