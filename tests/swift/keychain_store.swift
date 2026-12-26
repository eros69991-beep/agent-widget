// 存令牌时，令牌不能出现在命令里。规则在 Sources/KeychainStore.swift，这里只看命令拼得对不对，不碰真的钥匙串。
import Foundation

let head = "add-generic-password -U -s \"AgentWidget-Test\" -a \"token\" -w "

/// 令牌，和递给 security -i 的写法
let quoted: [(secret: String, expected: String)] = [
    ("fake-token_123.abc%3A", "\"fake-token_123.abc%3A\""),
    ("has space", "\"has space\""),
    ("a\"b", "\"a\\\"b\""),
    ("a\\b", "\"a\\\\b\""),
    ("end\\", "\"end\\\\\""),
    ("\\\"", "\"\\\\\\\"\""),
    ("it's", "\"it's\""),
    ("-w", "\"-w\""),
    ("", "\"\""),
]

@main
enum KeychainStoreTest {
    static func main() {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            if !ok { failures += 1; print("失败：\(name)") }
        }
        func call(_ secret: String) -> SecurityCall {
            keychainSaveCall(service: "AgentWidget-Test", account: "token", secret: secret)
        }
        func oldWay(_ secret: String) -> SecurityCall {
            SecurityCall(arguments: ["add-generic-password", "-U", "-s", "AgentWidget-Test", "-a", "token", "-w", secret], input: nil)
        }

        for item in quoted {
            check("令牌 \(item.secret)", call(item.secret) == SecurityCall(arguments: ["-i"], input: head + item.expected + "\n"))
        }
        check("条目名里的双引号", keychainSaveCall(service: "a\"b", account: "c\\d", secret: "x").input
              == "add-generic-password -U -s \"a\\\"b\" -a \"c\\\\d\" -w \"x\"\n")

        // 一行最多 4095 字节，算上两个引号和换行
        let longest = 4095 - head.utf8.count - 3
        check("刚好到上限", call(String(repeating: "x", count: longest)).arguments == ["-i"])
        let tooLong = String(repeating: "x", count: longest + 1)
        check("超过一个字节，用老办法", call(tooLong) == oldWay(tooLong))
        let wide = String(repeating: "中", count: longest / 3 + 1)
        check("按字节算，不按字数算", call(wide) == oldWay(wide))
        let manyQuotes = String(repeating: "\"", count: longest / 2 + 1)
        check("转义以后才超过，也用老办法", call(manyQuotes) == oldWay(manyQuotes))
        for secret in ["a\nb", "a\r\nb", "end\n"] {
            check("带换行，用老办法", call(secret) == oldWay(secret))
        }

        // 删附加账号。这几个名字和 tests/test_forget_logins.py 里的一样
        let dir = URL(fileURLWithPath: "/Users/someone/.agent-widget/accounts/claude_ab12cd34", isDirectory: true)
        check("Claude 附加账号", keychainItem(provider: "claude", accountId: "claude_ab12cd34", cliDir: dir)
              == KeychainItem(service: "Claude Code-credentials-bf7237df", account: nil))
        check("Claude 文件夹没通过检查就不删", keychainItem(provider: "claude", accountId: "claude_ab12cd34", cliDir: nil) == nil)
        check("Muse 附加账号", keychainItem(provider: "muse", accountId: "muse_1", cliDir: nil)
              == KeychainItem(service: "AgentWidget-Muse-muse_1", account: "access_token"))
        check("Cursor 附加账号", keychainItem(provider: "cursor", accountId: "cursor_1", cliDir: nil)
              == KeychainItem(service: "AgentWidget-Cursor-cursor_1", account: "session_token"))
        for provider in ["codex", "gemini", "agy", "kimi", ""] {
            check("\(provider) 没有自己的条目", keychainItem(provider: provider, accountId: "x", cliDir: dir) == nil)
        }
        for provider in ["claude", "muse", "cursor"] {
            check("\(provider) 没有编号就不删，免得碰到主账号", keychainItem(provider: provider, accountId: "", cliDir: dir) == nil)
        }
        check("不限账户名时不带 -a", keychainDeleteCall(KeychainItem(service: "s", account: nil)).arguments
              == ["delete-generic-password", "-s", "s"])
        check("限定账户名", keychainDeleteCall(KeychainItem(service: "s", account: "a")).arguments
              == ["delete-generic-password", "-s", "s", "-a", "a"])
        exit(failures == 0 ? 0 : 1)
    }
}
