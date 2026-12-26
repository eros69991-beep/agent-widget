// Sources/ErrorLog.swift 的单元测试，由 tests/test_error_log_swift.py 编译运行。
// 支持两种模式：无参数跑全套 Swift 单元测试；传入 `log <dir> <who> <what>` 供跨语言测试调用 logProblem。
import Foundation

private var failures = 0

private func check(_ cond: Bool, _ msg: String) {
    if !cond {
        fputs("FAIL: \(msg)\n", stderr)
        failures += 1
    }
}

private func withTempDir(_ body: (URL) throws -> Void) throws {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("agent_widget_errlog_test_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer {
        // 确保测试结束后可删除（即使测试里改过权限）
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        try? FileManager.default.removeItem(at: dir)
    }
    try body(dir)
}

private func readLines(_ dir: URL) -> [String] {
    let path = dir.appendingPathComponent("errors.log")
    guard let s = try? String(contentsOf: path, encoding: .utf8) else { return [] }
    return s.split(separator: "\n", omittingEmptySubsequences: false)
        .dropLast(s.hasSuffix("\n") ? 1 : 0)
        .map(String.init)
}

private func runAllTests() throws {
    let tsPattern = #"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} "#

    // 1. 格式 + 同一问题只留一行并移到最后 + 原来的行原样保留
    try withTempDir { dir in
        let existing = "short line\n2025-01-01 00:00:00 keep 原样保留\n"
        try existing.write(to: dir.appendingPathComponent("errors.log"), atomically: true, encoding: .utf8)

        logProblem("claude", "http 429", in: dir)
        logProblem("codex", "timeout", in: dir)
        logProblem("claude", "http 429", in: dir)

        let lines = readLines(dir)
        check(lines.count == 4, "expected 4 lines after dedup, got \(lines.count): \(lines)")
        check(lines[0] == "short line", "short original line preserved")
        check(lines[1] == "2025-01-01 00:00:00 keep 原样保留", "original UTF-8 line preserved")
        check(lines[2].hasSuffix(" codex timeout"), "second line should be codex timeout, got \(lines[2])")
        check(lines[3].hasSuffix(" claude http 429"), "last line should be deduped claude http 429, got \(lines[3])")
        check(lines[2].range(of: tsPattern, options: .regularExpression) != nil, "timestamp format valid on line 2: \(lines[2])")
        check(lines[3].range(of: tsPattern, options: .regularExpression) != nil, "timestamp format valid on line 3: \(lines[3])")
        check(String(lines[3].dropFirst(errorLogTimeLength)) == " claude http 429", "exact 19-char timestamp prefix")
    }

    // 2. 200 行上限，丢最旧的
    try withTempDir { dir in
        for i in 0..<215 {
            logProblem("src", "p\(i)", in: dir)
        }
        let lines = readLines(dir)
        check(lines.count == 200, "expected 200 lines max, got \(lines.count)")
        check(lines.first?.hasSuffix(" src p15") == true, "oldest kept should be p15, got \(lines.first ?? "nil")")
        check(lines.last?.hasSuffix(" src p214") == true, "newest kept should be p214, got \(lines.last ?? "nil")")
    }

    // 3. errors.log 是个文件夹（写不了）时不闪退
    try withTempDir { dir in
        let logAsDir = dir.appendingPathComponent("errors.log")
        try FileManager.default.createDirectory(at: logAsDir, withIntermediateDirectories: true)
        logProblem("save", "test_dir_block", in: dir)
        var isDir: ObjCBool = false
        check(FileManager.default.fileExists(atPath: logAsDir.path, isDirectory: &isDir) && isDir.boolValue,
              "directory blocking errors.log should remain untouched without crash")
    }

    // 4. saveJSON 正常写入（普通权限 & ownerOnly=true 0600），正常时什么都不记
    try withTempDir { dir in
        let plainURL = dir.appendingPathComponent("config.json")
        let ok1 = saveJSON(["b": 2, "a": 1], to: plainURL, name: "config.json", options: [.prettyPrinted, .sortedKeys], ownerOnly: false, logIn: dir)
        check(ok1, "saveJSON normal should return true")
        let content = try String(contentsOf: plainURL, encoding: .utf8)
        check(content.contains("\"a\" : 1") && content.contains("\"b\" : 2"), "saved JSON content matches")

        let secretURL = dir.appendingPathComponent("providers_auth.json")
        let ok2 = saveJSON(["kimi": ["api_key": "dummy"]], to: secretURL, name: "providers_auth.json", options: [.prettyPrinted, .sortedKeys], ownerOnly: true, logIn: dir)
        check(ok2, "saveJSON ownerOnly should return true")
        let attrs = try FileManager.default.attributesOfItem(atPath: secretURL.path)
        let perm = (attrs[.posixPermissions] as? NSNumber)?.intValue
        check(perm == 0o600, "ownerOnly should set 0600, got \(String(describing: perm))")

        check(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("errors.log").path),
              "successful saveJSON should not create errors.log")
    }

    // 5. 只读文件夹里保存失败会记日志，且不含完整路径
    try withTempDir { dir in
        let roDir = dir.appendingPathComponent("readonly_box")
        let logDir = dir.appendingPathComponent("logs")
        try FileManager.default.createDirectory(at: roDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: roDir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: roDir.path) }

        let target = roDir.appendingPathComponent("config.json")
        let ok = saveJSON(["x": 1], to: target, name: "config.json", options: [.sortedKeys], logIn: logDir)
        check(!ok, "saveJSON into read-only dir should return false")
        let lines = readLines(logDir)
        check(lines.count == 1, "expected 1 error line for read-only save, got \(lines)")
        let line = lines.first ?? ""
        check(line.contains(" save config.json "), "expected ' save config.json ' in \(line)")
        check(!line.contains(roDir.path) && !line.contains("readonly_box"), "log must not contain full path: \(line)")
    }

    // 6. 不认识的内容（Date / NaN）不闪退、返回 false 并记日志
    try withTempDir { dir in
        let badURL = dir.appendingPathComponent("bad.json")
        let okDate = saveJSON(["when": Date()], to: badURL, name: "bad.json", options: [.sortedKeys], logIn: dir)
        check(!okDate, "saveJSON with Date should return false without crashing")
        check(!FileManager.default.fileExists(atPath: badURL.path), "invalid JSON should not write file")

        let okNaN = saveJSON(["num": Double.nan], to: badURL, name: "nan.json", options: [.sortedKeys], logIn: dir)
        check(!okNaN, "saveJSON with NaN should return false without crashing")

        let lines = readLines(dir)
        check(lines.count == 2, "expected 2 invalid_json lines, got \(lines)")
        check(lines[0].hasSuffix(" save bad.json invalid_json"), "unexpected line: \(lines[0])")
        check(lines[1].hasSuffix(" save nan.json invalid_json"), "unexpected line: \(lines[1])")
    }

    // 7. runAndWait：程序不存在时不闪退（不调 waitUntilExit）、返回 false、记日志且不含路径
    try withTempDir { dir in
        let p = Process()
        let missingPath = "/nonexistent_agent_widget_path/definitely_missing_binary"
        p.executableURL = URL(fileURLWithPath: missingPath)
        let ok = runAndWait(p, name: "missing_tool", logIn: dir)
        check(!ok, "runAndWait on missing binary should return false")
        let lines = readLines(dir)
        check(lines.count == 1, "expected 1 line for missing binary, got \(lines)")
        let line = lines.first ?? ""
        check(line.contains(" run missing_tool "), "expected ' run missing_tool ' in \(line)")
        check(!line.contains(missingPath) && !line.contains("nonexistent_agent_widget_path"),
              "log must not contain executable path: \(line)")
    }

    // 8. runAndWait：退出码不是 0 -> 返回 false 并记 "run <name> exit <code>"
    try withTempDir { dir in
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "exit 7"]
        let ok = runAndWait(p, name: "fetcher.py", logIn: dir)
        check(!ok, "runAndWait on exit 7 should return false")
        let lines = readLines(dir)
        check(lines.count == 1, "expected 1 line for non-zero exit, got \(lines)")
        check(lines[0].hasSuffix(" run fetcher.py exit 7"), "expected exit 7 line, got \(lines[0])")
    }

    // 9. runAndWait：正常退出 0 -> 返回 true，不写日志
    try withTempDir { dir in
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        let ok = runAndWait(p, name: "ok_cmd", logIn: dir)
        check(ok, "runAndWait on /usr/bin/true should return true")
        check(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("errors.log").path),
              "successful runAndWait should not create errors.log")
    }
}

@main
enum ErrorLogTestMain {
    static func main() {
        let args = CommandLine.arguments
        if args.count == 5 && args[1] == "log" {
            logProblem(args[3], args[4], in: URL(fileURLWithPath: args[2]))
            exit(0)
        }
        do {
            try runAllTests()
        } catch {
            fputs("ERROR: \(error)\n", stderr)
            exit(1)
        }
        if failures > 0 {
            fputs("Total failures: \(failures)\n", stderr)
            exit(1)
        }
        print("PASS: all ErrorLog assertions passed.")
    }
}
