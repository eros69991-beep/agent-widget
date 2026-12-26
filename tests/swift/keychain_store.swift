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
        exit(failures == 0 ? 0 : 1)
    }
}
