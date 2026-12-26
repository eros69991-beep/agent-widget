// 把登录令牌存进 Mac 钥匙串、从钥匙串删掉，统一用系统自带的 security 命令。
// 令牌从输入通道递给它，不写在命令里，不然同一台电脑上的其他程序能从进程列表看到。
// 不用系统的钥匙串接口直接存：scripts/fetcher.py 是用 security 读的，换个程序存，读的时候可能会弹窗要密码。
import Foundation

/// security -i 一行最多读这么多字节（算上换行），再长会被从中间切断
let securityLineLimit = 4095

struct SecurityCall: Equatable {
    let arguments: [String]
    let input: String?
}

/// 给 security -i 用的写法：两边加双引号，里面的反斜杠和双引号前面加反斜杠
private func securityQuoted(_ text: String) -> String {
    "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}

/// 太长或者带换行的，输入通道递不了，还用老办法写在命令里，保证登录能用
func keychainSaveCall(service: String, account: String, secret: String) -> SecurityCall {
    let line = "add-generic-password -U -s \(securityQuoted(service)) -a \(securityQuoted(account)) -w \(securityQuoted(secret))\n"
    if line.utf8.count > securityLineLimit || line.dropLast().contains(where: \.isNewline) {
        return SecurityCall(arguments: ["add-generic-password", "-U", "-s", service, "-a", account, "-w", secret], input: nil)
    }
    return SecurityCall(arguments: ["-i"], input: line)
}

/// 返回要记进日志的话，一切正常就返回 nil。话里只有长度和错误码，没有令牌
func saveToKeychain(service: String, account: String, secret: String) -> String? {
    let call = keychainSaveCall(service: service, account: account, secret: secret)
    let status = runSecurity(call)
    if status != 0 { return "keychain save failed: \(service), code \(status)" }
    if call.input == nil { return "keychain save: \(service), \(secret.utf8.count) bytes, too long or multi-line for stdin, passed as argument" }
    return nil
}

func deleteFromKeychain(service: String, account: String) {
    _ = runSecurity(SecurityCall(arguments: ["delete-generic-password", "-s", service, "-a", account], input: nil))
}

private func runSecurity(_ call: SecurityCall) -> Int32 {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    p.arguments = call.arguments
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do {
        if let input = call.input {
            // 启动之前就写好并关上：security 万一没启动起来，也不会写到一半出错
            let pipe = Pipe()
            try pipe.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            try pipe.fileHandleForWriting.close()
            p.standardInput = pipe
        }
        try p.run()
    } catch {
        return -1
    }
    p.waitUntilExit()
    return p.terminationStatus
}
