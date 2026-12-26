// 把保存文件、启动外部程序时的失败记进 errors.log，格式与 scripts/common.py 的 log_problem 完全一致。
import Foundation

let errorLogFileName = "errors.log"
let errorLogMaxLines = 200
let errorLogTimeLength = 19 // "yyyy-MM-dd HH:mm:ss" 固定 19 个 ASCII 字符

private func formatErrorLogTime(_ date: Date = Date()) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.calendar = Calendar(identifier: .gregorian)
    f.timeZone = TimeZone.current
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f.string(from: date)
}

private func splitLinesPreservingContent(_ text: String) -> [String] {
    guard !text.isEmpty else { return [] }
    var s = text
    if s.hasSuffix("\r\n") {
        s.removeLast(2)
    } else if s.hasSuffix("\n") || s.hasSuffix("\r") {
        s.removeLast()
    }
    if s.isEmpty && text.count <= 2 { return [""] }
    return s.split(separator: "\n", omittingEmptySubsequences: false).map { line in
        line.hasSuffix("\r") ? String(line.dropLast()) : String(line)
    }
}

private func errorTag(_ error: Error) -> String {
    let ns = error as NSError
    return "\(ns.domain) \(ns.code)"
}

/// 往 dir/errors.log 记一行：本地时间 + who + what。
/// 同一个问题（时间后面的内容相同）只留一行、更新时间并放到最后，最多保留 200 行；日志写不了时静默忽略，绝不闪退。
func logProblem(_ who: String, _ what: String, in dir: URL) {
    let path = dir.appendingPathComponent(errorLogFileName)
    var lines: [String]
    if let text = try? String(contentsOf: path, encoding: .utf8) {
        lines = splitLinesPreservingContent(text)
    } else {
        lines = []
    }
    let problem = " \(who) \(what)"
    lines.removeAll { line in
        line.count >= errorLogTimeLength && String(line.dropFirst(errorLogTimeLength)) == problem
    }
    lines.append(formatErrorLogTime() + problem)
    if lines.count > errorLogMaxLines {
        lines = Array(lines.suffix(errorLogMaxLines))
    }
    let payload = lines.joined(separator: "\n") + "\n"
    // 日志目录本身建不了或 errors.log 写不了（如磁盘满、只读、被同名目录占了）时不能再抛错影响主流程
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try? Data(payload.utf8).write(to: path)
}

/// 建目录、校验并序列化 JSON、原子写入；ownerOnly 为 true 时设 0600 权限。
/// 任意一步失败都记进 errors.log 并返回 false，name 只能是固定文件名（附加账号用 "acc_data"），不含路径或账号 id。
@discardableResult
func saveJSON(
    _ obj: [String: Any],
    to url: URL,
    name: String,
    options: JSONSerialization.WritingOptions,
    ownerOnly: Bool = false,
    logIn dir: URL
) -> Bool {
    guard JSONSerialization.isValidJSONObject(obj) else {
        logProblem("save", "\(name) invalid_json", in: dir)
        return false
    }
    let data: Data
    do {
        data = try JSONSerialization.data(withJSONObject: obj, options: options)
    } catch {
        logProblem("save", "\(name) \(errorTag(error))", in: dir)
        return false
    }
    do {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    } catch {
        logProblem("save", "\(name) \(errorTag(error))", in: dir)
        return false
    }
    do {
        try data.write(to: url, options: .atomic)
    } catch {
        logProblem("save", "\(name) \(errorTag(error))", in: dir)
        return false
    }
    if ownerOnly {
        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            logProblem("save", "\(name) \(errorTag(error))", in: dir)
            return false
        }
    }
    return true
}

/// 启动外部进程并等待结束。启动失败直接记日志并返回 false，绝不调用 waitUntilExit()；非零退出码同样记日志。
@discardableResult
func runAndWait(_ p: Process, name: String, logIn dir: URL) -> Bool {
    do {
        try p.run()
    } catch {
        logProblem("run", "\(name) \(errorTag(error))", in: dir)
        return false
    }
    p.waitUntilExit()
    if p.terminationStatus != 0 {
        logProblem("run", "\(name) exit \(p.terminationStatus)", in: dir)
        return false
    }
    return true
}
