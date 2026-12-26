// 保存文件、启动外部程序失败时，往 errors.log 记一行。格式和 scripts/common.py 的 log_problem 一样，两边写同一个文件。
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

/// 往 dir/errors.log 记一行：本地时间 + who + what。
/// 同一个问题（时间后面的内容相同）只留一行、更新时间并放到最后，最多保留 200 行；日志写不了时静默忽略，绝不闪退。
func logProblem(_ who: String, _ what: String, in dir: URL) {
    let path = dir.appendingPathComponent(errorLogFileName)
    let old = (try? String(contentsOf: path, encoding: .utf8)) ?? ""   // 第一次记，还没有这个文件
    var lines = old.split(separator: "\n").map(String.init)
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

/// 只留错误类型和编号：错误内容里可能有文件夹名和账号
func logFailure(_ who: String, _ name: String, _ error: Error, in dir: URL) {
    let e = error as NSError
    logProblem(who, "\(name) \(e.domain) \(e.code)", in: dir)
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
        logFailure("save", name, error, in: dir)
        return false
    }
    do {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    } catch {
        logFailure("save", name, error, in: dir)
        return false
    }
    do {
        try data.write(to: url, options: .atomic)
    } catch {
        logFailure("save", name, error, in: dir)
        return false
    }
    if ownerOnly {
        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            logFailure("save", name, error, in: dir)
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
        logFailure("run", name, error, in: dir)
        return false
    }
    p.waitUntilExit()
    if p.terminationStatus != 0 {
        logProblem("run", "\(name) exit \(p.terminationStatus)", in: dir)
        return false
    }
    return true
}
