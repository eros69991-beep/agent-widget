import Cocoa
import SwiftUI

// ───────── 液态玻璃（Liquid Glass）通用组件 ─────────

struct VisualEffectBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = blendingMode
        v.state = .active
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

struct LiquidGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 18
    var tint: Color = .clear
    var borderTint: Color = .white

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            content
                .background(
                    shape.fill(tint.opacity(tint == .clear ? 0 : 0.10))
                )
                .glassEffect(.regular, in: shape)
                .overlay(
                    shape.stroke(
                        LinearGradient(
                            colors: [
                                borderTint.opacity(0.42),
                                borderTint.opacity(0.10),
                                borderTint.opacity(0.22),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                )
                .shadow(color: .black.opacity(0.22), radius: 14, x: 0, y: 6)
        } else {
            content
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        if tint != .clear {
                            shape.fill(tint.opacity(0.10))
                        }
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.14), Color.white.opacity(0.02), Color.clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
                .overlay(
                    shape.stroke(
                        LinearGradient(
                            colors: [borderTint.opacity(0.38), borderTint.opacity(0.08), borderTint.opacity(0.20)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                )
                .shadow(color: .black.opacity(0.24), radius: 14, x: 0, y: 6)
        }
    }
}

struct LiquidGlassCapsuleModifier: ViewModifier {
    var tint: Color = .clear
    var interactive: Bool = false

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .background(Capsule().fill(tint.opacity(tint == .clear ? 0 : 0.22)))
                .glassEffect(interactive ? .regular.interactive() : .regular, in: Capsule())
                .overlay(
                    Capsule().stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.45), Color.white.opacity(0.10), Color.white.opacity(0.25)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
                )
        } else {
            content
                .background {
                    ZStack {
                        Capsule().fill(.ultraThinMaterial)
                        if tint != .clear { Capsule().fill(tint.opacity(0.20)) }
                    }
                }
                .overlay(
                    Capsule().stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.40), Color.white.opacity(0.10), Color.white.opacity(0.22)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
                )
        }
    }
}

extension View {
    func liquidGlassCard(cornerRadius: CGFloat = 18, tint: Color = .clear, borderTint: Color = .white) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, tint: tint, borderTint: borderTint))
    }

    func liquidGlassCapsule(tint: Color = .clear, interactive: Bool = false) -> some View {
        modifier(LiquidGlassCapsuleModifier(tint: tint, interactive: interactive))
    }
}

// ───────── 数据模型 ─────────

enum RouteDifficulty: String, CaseIterable, Identifiable {
    case low, medium, high, max
    var id: String { rawValue }

    var shortName: String {
        switch self {
        case .low: return loc("轻档 · 省额", "Light · saves quota")
        case .medium: return loc("中档 · 均衡", "Medium · balanced")
        case .high: return loc("高档 · 深度", "High · deep")
        case .max: return loc("满档 · 攻坚", "Max · hardest")
        }
    }

    var badgeText: String {
        switch self {
        case .low: return loc("轻档 (Haiku/Low)", "Light (Haiku/Low)")
        case .medium: return loc("中档 (Sonnet/Med)", "Medium (Sonnet/Med)")
        case .high: return loc("高档 (Opus/High)", "High (Opus/High)")
        case .max: return loc("满档 (Opus/Max)", "Max (Opus/Max)")
        }
    }

    func modelTag(engine: String) -> String {
        switch engine {
        case "agy":
            switch self {
            case .low: return "Gemini 4 Hydrogen · low"
            case .medium: return "Gemini 4 Neon · medium"
            case .high: return "Gemini 4 Neon · high"
            case .max: return "Gemini 4 Neon · xhigh"
            }
        case "codex":
            switch self {
            case .low: return "Codex · effort=low"
            case .medium: return "Codex · effort=medium"
            case .high: return "Codex · effort=high"
            case .max: return "Codex · effort=high"
            }
        default:
            switch self {
            case .low: return "Claude Haiku · low"
            case .medium: return "Claude Sonnet · medium"
            case .high: return "Claude Opus · high"
            case .max: return "Claude Opus · max"
            }
        }
    }

    var color: Color {
        switch self {
        case .low: return Color(red: 0.24, green: 0.90, blue: 0.56)
        case .medium: return Color(red: 0.36, green: 0.72, blue: 1.00)
        case .high: return Color(red: 1.00, green: 0.62, blue: 0.28)
        case .max: return Color(red: 0.78, green: 0.52, blue: 1.00)
        }
    }

    var weight: Double {
        switch self {
        case .low: return 1.0
        case .medium: return 3.5
        case .high: return 11.0
        case .max: return 15.0
        }
    }

    var nextHigher: RouteDifficulty? {
        switch self {
        case .low: return .medium
        case .medium: return .high
        case .high: return .max
        case .max: return nil
        }
    }
}

enum StepRunState: Equatable {
    case pending
    case running(String)
    case done
    case failed(String)
}

struct CLIAccountOption: Identifiable, Equatable {
    let id: String         // "claude:default", "claude:claude_xxx", "codex:default"
    let engine: String     // "claude" | "codex"
    let label: String
    let installed: Bool
    let loggedIn: Bool
    let fiveHourRem: Double?
    let weeklyRem: Double?

    var shortDisplay: String {
        if let r = fiveHourRem { return loc("\(label) (5h剩\(Int(r.rounded()))%)", "\(label) (5h: \(Int(r.rounded()))% left)") }
        return label
    }
}

struct OrchestratorStep: Identifiable {
    let id: Int
    var title: String
    var prompt: String
    var difficulty: RouteDifficulty
    var engine: String
    var accountId: String
    var accountLabel: String
    var reason: String
    var state: StepRunState = .pending
    var output: String = ""
    var upgraded: Bool = false
    var switchedAccount: Bool = false
    var durationS: Double = 0
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    var costUSD: Double = 0
    var weightUsed: Double = 3.5
    var expanded: Bool = false
}

struct EngineStatusInfo {
    var installed: Bool = false
    var loggedIn: Bool = false
    var fiveHourRem: Double? = nil
    var weeklyRem: Double? = nil
    var count: Int = 0
}

final class OrchestratorViewModel: ObservableObject {
    @Published var claude = EngineStatusInfo()
    @Published var agy = EngineStatusInfo()
    @Published var codex = EngineStatusInfo()
    @Published var cliAccounts: [CLIAccountOption] = []
    @Published var recommendedEngine = "claude"
    @Published var recommendedAccount = "claude:default"
    @Published var statusNotice = ""

    @Published var taskInput = ""
    @Published var selectedFolder = ""
    @Published var allowEdits = false
    @Published var autoUpgrade = true
    @Published var allowSplit = false  // 默认整单选档吃满缓存，不强拆
    @Published var preferredAccount = "auto" // "auto" or CLIAccountOption.id

    @Published var isPlanning = false
    @Published var isRunning = false
    @Published var isSynthesizing = false
    @Published var planMode = ""
    @Published var planSummary = ""
    @Published var planWarning = ""
    @Published var steps: [OrchestratorStep] = []
    @Published var finalResult = ""
    @Published var bannerError = ""
    @Published var copiedToast = false

    @Published var preClaude5h: Double? = nil
    @Published var postClaude5h: Double? = nil
    @Published var plannerInputTokens = 0
    @Published var plannerOutputTokens = 0
    @Published var plannerCostUSD = 0.0
    @Published var totalDurationS = 0.0
    @Published var estimatedSavedPct: Int? = nil

    private var activeProcess: Process?
    private var cancelled = false

    private var scriptPath: String {
        let runtime = dataDir.appendingPathComponent("orchestrator.py").path
        if FileManager.default.fileExists(atPath: runtime) { return runtime }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("code/agent-widget/scripts/orchestrator.py").path
    }

    var loggedInAccounts: [CLIAccountOption] {
        cliAccounts.filter { $0.loggedIn }
    }

    init() {
        refreshStatus()
    }

    func labelForAccount(_ id: String) -> String {
        if id == "auto" { return loc("自动挑最足号", "Auto (most quota left)") }
        return cliAccounts.first(where: { $0.id == id })?.label ?? id
    }

    func engineForAccount(_ id: String) -> String {
        if id.hasPrefix("agy:") { return "agy" }
        if id.hasPrefix("codex:") { return "codex" }
        if id.hasPrefix("claude:") { return "claude" }
        return recommendedEngine
    }

    func refreshStatus() {
        runPython(args: ["--status"], stdinObj: nil) { [weak self] lines, _ in
            guard let self, let first = lines.first,
                  let data = first.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            func parseEng(_ k: String) -> EngineStatusInfo {
                let d = (json[k] as? [String: Any]) ?? [:]
                return EngineStatusInfo(
                    installed: (d["installed"] as? Bool) ?? false,
                    loggedIn: (d["logged_in"] as? Bool) ?? false,
                    fiveHourRem: (d["five_hour_rem"] as? NSNumber)?.doubleValue,
                    weeklyRem: (d["weekly_rem"] as? NSNumber)?.doubleValue,
                    count: (d["count"] as? NSNumber)?.intValue ?? 0
                )
            }
            self.claude = parseEng("claude")
            self.agy = parseEng("agy")
            self.codex = parseEng("codex")
            self.recommendedEngine = (json["recommended_engine"] as? String) ?? "claude"
            self.recommendedAccount = (json["recommended_account"] as? String) ?? "claude:default"
            self.statusNotice = (json["notice"] as? String) ?? ""

            if let arr = json["accounts"] as? [[String: Any]] {
                self.cliAccounts = arr.compactMap { a in
                    guard let id = a["id"] as? String else { return nil }
                    return CLIAccountOption(
                        id: id,
                        engine: (a["engine"] as? String) ?? "claude",
                        label: (a["label"] as? String) ?? id,
                        installed: (a["installed"] as? Bool) ?? false,
                        loggedIn: (a["logged_in"] as? Bool) ?? false,
                        fiveHourRem: (a["five_hour_rem"] as? NSNumber)?.doubleValue,
                        weeklyRem: (a["weekly_rem"] as? NSNumber)?.doubleValue
                    )
                }
            }
        }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = loc("选择项目目录", "Choose Project Folder")
        if panel.runModal() == .OK, let url = panel.url {
            selectedFolder = url.path
        }
    }

    func stopAll() {
        cancelled = true
        activeProcess?.terminate()
        activeProcess = nil
        isPlanning = false
        isRunning = false
        isSynthesizing = false
        for i in steps.indices {
            if case .running = steps[i].state {
                steps[i].state = .failed(loc("已手动停止", "Stopped"))
            }
        }
    }

    func planTask() {
        let t = taskInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        cancelled = false
        bannerError = ""
        planWarning = ""
        finalResult = ""
        estimatedSavedPct = nil
        postClaude5h = nil
        steps = []
        isPlanning = true

        let prefEng = preferredAccount == "auto" ? "auto" : engineForAccount(preferredAccount)
        let req: [String: Any] = [
            "task": t,
            "cwd": selectedFolder,
            "preferred_engine": prefEng,
            "preferred_account": preferredAccount,
            "allow_edits": allowEdits,
            "allow_split": allowSplit,
        ]
        runPython(args: ["--plan"], stdinObj: req) { [weak self] lines, errStr in
            guard let self else { return }
            self.isPlanning = false
            if self.cancelled { return }
            guard let last = lines.last,
                  let data = last.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                self.bannerError = errStr.isEmpty ? loc("拆解失败，请确认本机已登录 Claude Code 或 Codex。", "Couldn't plan the task. Make sure Claude Code or Codex is signed in on this Mac.") : errStr
                return
            }
            if (json["ok"] as? Bool) != true {
                self.bannerError = (json["error"] as? String) ?? loc("拆解失败", "Couldn't plan the task")
                return
            }
            if let pu = json["planner_usage"] as? [String: Any] {
                self.plannerInputTokens = (pu["input_tokens"] as? NSNumber)?.intValue ?? 0
                self.plannerOutputTokens = (pu["output_tokens"] as? NSNumber)?.intValue ?? 0
                self.plannerCostUSD = (pu["cost_usd"] as? NSNumber)?.doubleValue ?? 0
            }
            guard let plan = json["plan"] as? [String: Any],
                  let rawSteps = plan["steps"] as? [[String: Any]] else {
                self.bannerError = loc("未解析到有效步骤", "No valid steps found")
                return
            }
            self.planMode = (plan["mode"] as? String) ?? "direct"
            self.planSummary = (plan["summary"] as? String) ?? ""
            self.planWarning = (plan["warning"] as? String) ?? ""
            self.steps = rawSteps.enumerated().map { idx, s in
                let dStr = (s["difficulty"] as? String) ?? "medium"
                let diff = RouteDifficulty(rawValue: dStr) ?? .medium
                let aid = (s["account_id"] as? String) ?? (self.preferredAccount == "auto" ? self.recommendedAccount : self.preferredAccount)
                let eng = (s["engine"] as? String) ?? self.engineForAccount(aid)
                return OrchestratorStep(
                    id: (s["id"] as? Int) ?? (idx + 1),
                    title: (s["title"] as? String) ?? loc("步骤 \(idx + 1)", "Step \(idx + 1)"),
                    prompt: (s["prompt"] as? String) ?? t,
                    difficulty: diff,
                    engine: eng,
                    accountId: aid,
                    accountLabel: self.labelForAccount(aid),
                    reason: (s["reason"] as? String) ?? ""
                )
            }
        }
    }

    func directRunWithoutPlan() {
        let t = taskInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let aid = preferredAccount == "auto" ? recommendedAccount : preferredAccount
        let eng = engineForAccount(aid)
        planMode = "direct"
        planSummary = loc("跳过拆解，直接按中档单步执行（省去拆解调用）。", "Skipping planning: running in one step at Medium (saves the planning call).")
        planWarning = ""
        plannerInputTokens = 0
        plannerOutputTokens = 0
        plannerCostUSD = 0
        steps = [
            OrchestratorStep(
                id: 1,
                title: loc("直接执行任务", "Run task"),
                prompt: t,
                difficulty: .medium,
                engine: eng,
                accountId: aid,
                accountLabel: labelForAccount(aid),
                reason: loc("跳过拆解，由「\(labelForAccount(aid))」均衡中档一步直出；若不满意可一键升档重跑。", "Skipped planning. \(labelForAccount(aid)) runs it in one step at Medium. Not happy? Retry one level up with one click.")
            )
        ]
        executeAllSteps()
    }

    func executeAllSteps() {
        guard !steps.isEmpty, !isRunning else { return }
        cancelled = false
        bannerError = ""
        finalResult = ""
        estimatedSavedPct = nil
        preClaude5h = claude.fiveHourRem
        postClaude5h = nil
        totalDurationS = 0
        isRunning = true
        for i in steps.indices {
            steps[i].state = .pending
            steps[i].output = ""
            steps[i].upgraded = false
            steps[i].switchedAccount = false
        }
        runStepAt(index: 0, prevSummary: "")
    }

    func rerunStepUpgraded(index: Int) {
        guard index < steps.count, !isRunning else { return }
        if let nxt = steps[index].difficulty.nextHigher {
            steps[index].difficulty = nxt
        }
        cancelled = false
        bannerError = ""
        isRunning = true
        let prevCtx = steps.prefix(index).compactMap { s -> String? in
            guard !s.output.isEmpty else { return nil }
            return "【\(s.title)】\n\(s.output.prefix(1500))"
        }.joined(separator: "\n\n")
        runSingleStep(index: index, prevSummary: prevCtx) { [weak self] _ in
            guard let self else { return }
            self.isRunning = false
            self.computeSavings()
            if self.steps.count == 1 {
                self.finalResult = self.steps[0].output
            } else {
                self.synthesizeAll()
            }
        }
    }

    private func runStepAt(index: Int, prevSummary: String) {
        if cancelled { isRunning = false; return }
        if index >= steps.count {
            isRunning = false
            computeSavings()
            if steps.count == 1 {
                finalResult = steps[0].output
                refreshQuotaAfterRun()
            } else {
                synthesizeAll()
            }
            return
        }
        runSingleStep(index: index, prevSummary: prevSummary) { [weak self] ok in
            guard let self else { return }
            if self.cancelled { self.isRunning = false; return }
            if !ok {
                self.isRunning = false
                self.computeSavings()
                return
            }
            let added = loc("【步骤 \(index + 1)：\(self.steps[index].title)】\n\(self.steps[index].output.prefix(1800))", "[Step \(index + 1): \(self.steps[index].title)]\n\(self.steps[index].output.prefix(1800))")
            let nextCtx = prevSummary.isEmpty ? added : (prevSummary + "\n\n" + added)
            self.runStepAt(index: index + 1, prevSummary: nextCtx)
        }
    }

    private func runSingleStep(index: Int, prevSummary: String, completion: @escaping (Bool) -> Void) {
        let st = steps[index]
        let lbl = labelForAccount(st.accountId)
        steps[index].accountLabel = lbl
        steps[index].state = .running(loc("正在由 \(lbl) · \(st.difficulty.shortName) 执行…", "Running on \(lbl) · \(st.difficulty.shortName)…"))
        let req: [String: Any] = [
            "task": taskInput,
            "cwd": selectedFolder,
            "allow_edits": allowEdits,
            "auto_upgrade": autoUpgrade,
            "prev_context": prevSummary,
            "step": [
                "id": st.id,
                "title": st.title,
                "prompt": st.prompt,
                "difficulty": st.difficulty.rawValue,
                "engine": engineForAccount(st.accountId),
                "account_id": st.accountId,
            ],
        ]

        runPythonStreaming(args: ["--run-step"], stdinObj: req, onEvent: { [weak self] ev in
            guard let self, index < self.steps.count else { return }
            let kind = (ev["event"] as? String) ?? ""
            if kind == "switching_account" {
                let why = (ev["why"] as? String) ?? loc("触发限流，已自动切换备用号…", "Hit a usage limit. Switched to your backup account…")
                if let newId = ev["account_id"] as? String {
                    self.steps[index].accountId = newId
                    self.steps[index].accountLabel = (ev["to"] as? String) ?? self.labelForAccount(newId)
                }
                self.steps[index].switchedAccount = true
                self.steps[index].state = .running("🔀 \(why)")
            } else if kind == "upgrading" {
                let why = (ev["why"] as? String) ?? loc("正在自动升档重跑…", "Retrying one level up…")
                if let toStr = ev["to"] as? String, let td = RouteDifficulty(rawValue: toStr) {
                    self.steps[index].difficulty = td
                }
                self.steps[index].upgraded = true
                self.steps[index].state = .running("⬆ \(why)")
            } else if kind == "done" {
                let ok = (ev["ok"] as? Bool) ?? false
                self.steps[index].durationS = (ev["duration_s"] as? NSNumber)?.doubleValue ?? 0
                self.steps[index].inputTokens = (ev["input_tokens"] as? NSNumber)?.intValue ?? 0
                self.steps[index].outputTokens = (ev["output_tokens"] as? NSNumber)?.intValue ?? 0
                self.steps[index].costUSD = (ev["cost_usd"] as? NSNumber)?.doubleValue ?? 0
                self.steps[index].weightUsed = (ev["weight"] as? NSNumber)?.doubleValue ?? self.steps[index].difficulty.weight
                if (ev["upgraded"] as? Bool) == true { self.steps[index].upgraded = true }
                if (ev["switched_account"] as? Bool) == true { self.steps[index].switchedAccount = true }
                if let aid = ev["account_id"] as? String { self.steps[index].accountId = aid }
                if let al = ev["account_label"] as? String { self.steps[index].accountLabel = al }
                if let dStr = ev["difficulty"] as? String, let td = RouteDifficulty(rawValue: dStr) {
                    self.steps[index].difficulty = td
                }
                if ok {
                    self.steps[index].output = (ev["text"] as? String) ?? ""
                    self.steps[index].state = .done
                    if self.steps.count == 1 { self.steps[index].expanded = true }
                } else {
                    let err = (ev["error"] as? String) ?? loc("执行失败", "Failed")
                    self.steps[index].state = .failed(err)
                }
            }
        }, onFinish: { [weak self] in
            guard let self, index < self.steps.count else { completion(false); return }
            if case .done = self.steps[index].state {
                completion(true)
            } else {
                if case .running = self.steps[index].state {
                    self.steps[index].state = .failed(loc("进程意外退出", "The process quit unexpectedly"))
                }
                completion(false)
            }
        })
    }

    private func synthesizeAll() {
        // 本地零消耗直接合并各步结果，不再多发一次 LLM 汇总调用浪费额度
        let doneSteps = steps.filter { if case .done = $0.state { return true }; return false }
        guard !doneSteps.isEmpty else { return }
        if doneSteps.count == 1 {
            finalResult = doneSteps[0].output
        } else {
            finalResult = doneSteps.enumerated().map { idx, s in
                let eng = engineForAccount(s.accountId)
                return loc("### 第 \(idx + 1) 步 · \(s.title)（\(s.difficulty.modelTag(engine: eng))）\n\(s.output)", "### Step \(idx + 1) · \(s.title) (\(s.difficulty.modelTag(engine: eng)))\n\(s.output)")
            }.joined(separator: "\n\n---\n\n")
        }
        refreshQuotaAfterRun()
    }

    private func computeSavings() {
        let baselineW = 11.0
        var actualU = 0.0
        var baseU = 0.0
        var dur = 0.0
        if plannerOutputTokens > 0 || plannerInputTokens > 0 {
            let pScale = Double(max(300, plannerOutputTokens + plannerInputTokens / 4)) / 1000.0
            actualU += pScale * 1.0
        }
        for s in steps {
            dur += s.durationS
            if case .done = s.state {
                let scale = Double(max(500, s.outputTokens + s.inputTokens / 4)) / 1000.0
                actualU += scale * s.weightUsed
                baseU += scale * baselineW
            }
        }
        totalDurationS = (dur * 10).rounded() / 10
        if baseU > 0 {
            estimatedSavedPct = max(0, min(95, Int(((1.0 - actualU / baseU) * 100.0).rounded())))
        }
    }

    private func refreshQuotaAfterRun() {
        runFetcherForce { [weak self] in
            self?.refreshStatus()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self?.postClaude5h = self?.claude.fiveHourRem
            }
        }
    }

    func copyFinalResult() {
        let txt = finalResult.isEmpty ? steps.map { $0.output }.joined(separator: "\n\n") : finalResult
        guard !txt.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(txt, forType: .string)
        copiedToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            self?.copiedToast = false
        }
    }

    private func runPython(args: [String], stdinObj: [String: Any]?, completion: @escaping ([String], String) -> Void) {
        let sp = scriptPath
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            p.environment = ProcessInfo.processInfo.environment.merging(["AGENT_WIDGET_LANG": AppLang.isChinese ? "zh" : "en"]) { $1 }
            p.arguments = [sp] + args
            let outPipe = Pipe()
            let errPipe = Pipe()
            p.standardOutput = outPipe
            p.standardError = errPipe
            if let stdinObj, let d = try? JSONSerialization.data(withJSONObject: stdinObj) {
                let inPipe = Pipe()
                p.standardInput = inPipe
                DispatchQueue.main.async { self.activeProcess = p }
                do {
                    try p.run()
                    inPipe.fileHandleForWriting.write(d)
                    try? inPipe.fileHandleForWriting.close()
                } catch {
                    DispatchQueue.main.async { completion([], error.localizedDescription) }
                    return
                }
            } else {
                DispatchQueue.main.async { self.activeProcess = p }
                do { try p.run() } catch {
                    DispatchQueue.main.async { completion([], error.localizedDescription) }
                    return
                }
            }
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let outStr = String(data: outData, encoding: .utf8) ?? ""
            let errStr = String(data: errData, encoding: .utf8) ?? ""
            let lines = outStr.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
            DispatchQueue.main.async {
                if self.activeProcess === p { self.activeProcess = nil }
                completion(lines, errStr)
            }
        }
    }

    private func runPythonStreaming(args: [String], stdinObj: [String: Any], onEvent: @escaping ([String: Any]) -> Void, onFinish: @escaping () -> Void) {
        let sp = scriptPath
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            p.environment = ProcessInfo.processInfo.environment.merging(["AGENT_WIDGET_LANG": AppLang.isChinese ? "zh" : "en"]) { $1 }
            p.arguments = [sp] + args
            let outPipe = Pipe()
            let errPipe = Pipe()
            let inPipe = Pipe()
            p.standardOutput = outPipe
            p.standardError = errPipe
            p.standardInput = inPipe

            var buffer = Data()
            outPipe.fileHandleForReading.readabilityHandler = { fh in
                let chunk = fh.availableData
                if chunk.isEmpty { return }
                buffer.append(chunk)
                while let nl = buffer.firstIndex(of: 0x0A) {
                    let lineData = buffer.subdata(in: 0..<nl)
                    buffer.removeSubrange(0...nl)
                    if let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] {
                        DispatchQueue.main.async { onEvent(obj) }
                    }
                }
            }

            DispatchQueue.main.async { self.activeProcess = p }
            do {
                try p.run()
                if let d = try? JSONSerialization.data(withJSONObject: stdinObj) {
                    inPipe.fileHandleForWriting.write(d)
                }
                try? inPipe.fileHandleForWriting.close()
            } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
                DispatchQueue.main.async { onFinish() }
                return
            }
            p.waitUntilExit()
            outPipe.fileHandleForReading.readabilityHandler = nil
            if !buffer.isEmpty, let obj = try? JSONSerialization.jsonObject(with: buffer) as? [String: Any] {
                DispatchQueue.main.async { onEvent(obj) }
            }
            DispatchQueue.main.async {
                if self.activeProcess === p { self.activeProcess = nil }
                onFinish()
            }
        }
    }
}

// ───────── 液态玻璃（Liquid Glass）编排器界面 ─────────

struct OrchestratorView: View {
    @ObservedObject var vm: OrchestratorViewModel

    var body: some View {
        ZStack {
            // 1. 透射系统壁纸的实时液态毛玻璃底层
            VisualEffectBackdrop(material: .hudWindow, blendingMode: .behindWindow)
                .ignoresSafeArea()

            // 2. 柔和流光环境折射层（赋予液态玻璃立体通透感）
            ZStack {
                Circle()
                    .fill(Color(red: 0.28, green: 0.62, blue: 1.00).opacity(0.20))
                    .frame(width: 420, height: 420)
                    .blur(radius: 95)
                    .offset(x: -240, y: -210)
                Circle()
                    .fill(Color(red: 0.72, green: 0.42, blue: 0.98).opacity(0.16))
                    .frame(width: 380, height: 380)
                    .blur(radius: 95)
                    .offset(x: 260, y: -150)
                Circle()
                    .fill(Color(red: 0.16, green: 0.84, blue: 0.72).opacity(0.14))
                    .frame(width: 360, height: 360)
                    .blur(radius: 90)
                    .offset(x: 120, y: 260)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // 3. 前景悬浮玻璃内容
            VStack(spacing: 0) {
                headerBar
                    .padding(.top, 26)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 10)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !vm.statusNotice.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: "lightbulb.max.fill")
                                    .foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.30))
                                Text(vm.statusNotice)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.92))
                                Spacer()
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 9)
                            .liquidGlassCard(cornerRadius: 14, tint: Color.orange, borderTint: Color.orange)
                        }

                        inputCard

                        if !vm.bannerError.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Color(red: 1.0, green: 0.40, blue: 0.36))
                                Text(vm.bannerError)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.white.opacity(0.95))
                                    .textSelection(.enabled)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .liquidGlassCard(cornerRadius: 14, tint: Color.red, borderTint: Color.red)
                        }

                        if !vm.steps.isEmpty {
                            planSection
                        }

                        if !vm.finalResult.isEmpty || vm.estimatedSavedPct != nil {
                            resultSection
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 20)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.42, green: 0.78, blue: 1.0), Color(red: 0.68, green: 0.45, blue: 1.0)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 34, height: 34)
                    .shadow(color: Color(red: 0.42, green: 0.78, blue: 1.0).opacity(0.45), radius: 8)
                Image(systemName: "sparkles")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(loc("省额度任务助手", "Task Assistant"))
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text(loc("按难度自动挑模型 · 没做好自动升档", "Picks the right model for the job · retries one level up if needed"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.62))
            }

            Spacer()

            HStack(spacing: 7) {
                engineGlassPill(name: "Claude", info: vm.claude, accent: Color(red: 0.92, green: 0.56, blue: 0.42))
                engineGlassPill(name: "AGY", info: vm.agy, accent: Color(red: 0.40, green: 0.68, blue: 1.00))
                engineGlassPill(name: "Codex", info: vm.codex, accent: Color(red: 0.85, green: 0.90, blue: 0.98))

                Button {
                    launchSelf(args: ["--settings"])
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "person.badge.plus")
                        Text(loc("添号", "Add"))
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .liquidGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
                .help(loc("添加或管理多账号", "Add or manage accounts"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .liquidGlassCard(cornerRadius: 18)
    }

    private func engineGlassPill(name: String, info: EngineStatusInfo, accent: Color) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(info.loggedIn ? Color(red: 0.24, green: 0.92, blue: 0.56) : Color.white.opacity(0.28))
                .frame(width: 6, height: 6)
                .shadow(color: info.loggedIn ? Color.green.opacity(0.6) : .clear, radius: 3)
            Text(info.count > 1 ? "\(name) ×\(info.count)" : name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(info.loggedIn ? .white : .white.opacity(0.48))
            if info.loggedIn, let rem = info.fiveHourRem {
                Text(loc("5h剩\(Int(rem.rounded()))%", "5h \(Int(rem.rounded()))%"))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(rem <= 20 ? Color(red: 1.0, green: 0.42, blue: 0.38) : accent)
            } else if !info.loggedIn {
                Text(info.installed ? loc("未登录", "Signed out") : loc("未装", "Not set up"))
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.42))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .liquidGlassCapsule(tint: info.loggedIn ? accent.opacity(0.35) : .clear)
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(loc("直接用大白话写任务", "Describe your task in plain English"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.90))
                Spacer()
                if !vm.selectedFolder.isEmpty {
                    Button {
                        vm.selectedFolder = ""
                        vm.allowEdits = false
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "folder.fill")
                            Text((vm.selectedFolder as NSString).lastPathComponent)
                            Image(systemName: "xmark.circle.fill").opacity(0.7)
                        }
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color(red: 0.52, green: 0.84, blue: 1.0))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .liquidGlassCapsule(tint: Color.blue, interactive: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        vm.chooseFolder()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "folder.badge.plus")
                            Text(loc("关联项目目录（可选）", "Project folder (optional)"))
                        }
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .liquidGlassCapsule(interactive: true)
                    }
                    .buttonStyle(.plain)
                }
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $vm.taskInput)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(minHeight: 78, maxHeight: 120)
                    .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.16), lineWidth: 0.9)
                    )
                if vm.taskInput.isEmpty {
                    Text(loc("例：帮我梳理这个项目的目录结构，排查登录卡死原因，并写一份新手排错指南…", "e.g. Walk me through this project's folders, find out why sign-in hangs, and write a beginner's troubleshooting guide…"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.36))
                        .padding(.horizontal, 15)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }
            }

            HStack(spacing: 12) {
                // 多账号选择器（自动挑最足号 / 指定任意主号或备用号）
                HStack(spacing: 5) {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.6))
                    Picker("", selection: $vm.preferredAccount) {
                        Text(loc("自动挑最足号", "Auto (most quota left)")).tag("auto")
                        ForEach(vm.loggedInAccounts) { acc in
                            Text(acc.shortDisplay).tag(acc.id)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 175)
                }

                Toggle(loc("失败自动升档", "Retry one level up if it fails"), isOn: $vm.autoUpgrade)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.84))

                Toggle(loc("允许拆多步", "Allow multiple steps"), isOn: $vm.allowSplit)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.84))
                    .help(loc("默认关闭：整单选一个最合适模型一口气干完，完整吃满上下文缓存更省额度；仅超大型复合任务建议开启", "Off by default: one model does the whole task in one go, which reuses its context cache and uses less quota. Turn on only for very large, multi-part tasks."))

                if !vm.selectedFolder.isEmpty {
                    Toggle(loc("允许改文件", "Allow editing files"), isOn: $vm.allowEdits)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))
                        .foregroundStyle(vm.allowEdits ? Color.orange : .white.opacity(0.84))
                }

                Spacer()

                if vm.isPlanning || vm.isRunning || vm.isSynthesizing {
                    Button {
                        vm.stopAll()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "stop.fill")
                            Text(loc("停止", "Stop"))
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .liquidGlassCapsule(tint: Color.red, interactive: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    let empty = vm.taskInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Button {
                        vm.directRunWithoutPlan()
                    } label: {
                        Text(loc("跳过拆解直跑", "Run Now"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(empty ? 0.35 : 0.88))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .liquidGlassCapsule(interactive: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(empty)

                    Button {
                        vm.planTask()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "wand.and.stars")
                            Text(vm.allowSplit ? loc("智能拆解评估", "Plan Steps") : loc("智能选档评估", "Pick Model"))
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(empty ? 0.45 : 1.0))
                        .padding(.horizontal, 15)
                        .padding(.vertical, 7)
                        .liquidGlassCapsule(tint: Color(red: 0.25, green: 0.58, blue: 1.0), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(empty)
                }
            }
        }
        .padding(15)
        .liquidGlassCard(cornerRadius: 18)
    }

    private var planSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(vm.planMode == "direct" ? loc("⚡ 整单直通方案（单模型吃满缓存，最省额度）", "⚡ One-step plan (one model, reuses its cache, uses the least quota)") : loc("🧩 多步拆解方案（共 \(vm.steps.count) 步 · 本地零耗合并）", "🧩 Multi-step plan (\(vm.steps.count) steps · results combined locally for free)"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                if !vm.planSummary.isEmpty {
                    Text("· \(vm.planSummary)")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }
                Spacer()
                if !vm.isRunning && !vm.isSynthesizing {
                    Button {
                        vm.executeAllSteps()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "play.fill")
                            Text(loc("按此方案执行", "Run This Plan"))
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .liquidGlassCapsule(tint: Color(red: 0.18, green: 0.80, blue: 0.48), interactive: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    HStack(spacing: 6) {
                        ProgressView().scaleEffect(0.6)
                        Text(vm.isSynthesizing ? loc("正在汇总最终结果…", "Putting the final result together…") : loc("正在按档位执行…", "Running…"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .liquidGlassCapsule()
                }
            }

            if !vm.planWarning.isEmpty {
                Text(vm.planWarning)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.orange.opacity(0.95))
            }

            ForEach(vm.steps.indices, id: \.self) { idx in
                stepCard(index: idx)
            }
        }
    }

    private func stepCard(index: Int) -> some View {
        let s = vm.steps[index]
        let curEng = vm.engineForAccount(s.accountId)
        let modelTag = s.difficulty.modelTag(engine: curEng)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                stepIcon(s.state)
                Text(vm.steps.count == 1 ? s.title : loc("第 \(index + 1) 步 · \(s.title)", "Step \(index + 1) · \(s.title)"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)

                // 直接标出实际调用的具体模型与思考深度
                Text(modelTag)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(s.difficulty.color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .liquidGlassCapsule(tint: s.difficulty.color)

                if s.switchedAccount {
                    Text(loc("🔀 已自动切号", "🔀 Switched account"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color(red: 0.45, green: 0.85, blue: 1.0))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .liquidGlassCapsule(tint: Color.cyan)
                }
                if s.upgraded {
                    Text(loc("⬆ 已自动升档", "⬆ Moved up a level"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .liquidGlassCapsule(tint: Color.orange)
                }

                Spacer()

                Picker("", selection: $vm.steps[index].accountId) {
                    Text(loc("自动切号", "Auto-switch account")).tag("auto")
                    ForEach(vm.loggedInAccounts) { acc in
                        Text(acc.label).tag(acc.id)
                    }
                }
                .labelsHidden()
                .frame(width: 118)
                .disabled(vm.isRunning)

                Picker("", selection: $vm.steps[index].difficulty) {
                    ForEach(RouteDifficulty.allCases) { d in
                        Text(d.shortName).tag(d)
                    }
                }
                .labelsHidden()
                .frame(width: 112)
                .disabled(vm.isRunning)
            }

            HStack(spacing: 6) {
                Circle()
                    .fill(s.difficulty.color)
                    .frame(width: 7, height: 7)
                    .shadow(color: s.difficulty.color.opacity(0.7), radius: 3)
                Text(loc("为什么这么分：\(s.reason)", "Why this level: \(s.reason)"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.78))
                Spacer()
                if s.durationS > 0 {
                    Text(String(format: "%.1fs", s.durationS))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }

            switch s.state {
            case .pending:
                EmptyView()
            case .running(let msg):
                HStack(spacing: 6) {
                    ProgressView().scaleEffect(0.55)
                    Text(msg)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(s.difficulty.color)
                }
            case .failed(let err):
                HStack(spacing: 8) {
                    Text(loc("失败：\(err)", "Failed: \(err)"))
                        .font(.system(size: 11))
                        .foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.42))
                        .lineLimit(2)
                    Spacer()
                    if s.difficulty.nextHigher != nil && !vm.isRunning {
                        Button(loc("升一档重跑", "Retry One Level Up")) { vm.rerunStepUpgraded(index: index) }
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .liquidGlassCapsule(tint: Color.orange, interactive: true)
                            .buttonStyle(.plain)
                    }
                }
            case .done:
                HStack(spacing: 8) {
                    Button(s.expanded ? loc("收起本步输出 ▴", "Hide Output ▴") : loc("查看本步输出 ▾", "Show Output ▾")) {
                        vm.steps[index].expanded.toggle()
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(red: 0.55, green: 0.84, blue: 1.0))
                    .buttonStyle(.plain)

                    Text("· \(s.accountLabel)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.55))

                    if s.inputTokens > 0 || s.outputTokens > 0 {
                        Text("· \(s.inputTokens + s.outputTokens) tok")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    Spacer()
                    if s.difficulty.nextHigher != nil && !vm.isRunning {
                        Button(loc("不满？升到\(s.difficulty.nextHigher!.shortName)重跑", "Not happy? Retry at \(s.difficulty.nextHigher!.shortName)")) {
                            vm.rerunStepUpgraded(index: index)
                        }
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.88))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .liquidGlassCapsule(interactive: true)
                        .buttonStyle(.plain)
                    }
                }
                if s.expanded && !s.output.isEmpty {
                    Text(s.output)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.90))
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.26), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .padding(13)
        .liquidGlassCard(cornerRadius: 16, tint: s.difficulty.color.opacity(0.45), borderTint: s.difficulty.color)
    }

    @ViewBuilder
    private func stepIcon(_ state: StepRunState) -> some View {
        switch state {
        case .pending:
            Image(systemName: "circle.dashed").foregroundStyle(.white.opacity(0.45))
        case .running:
            Image(systemName: "bolt.circle.fill").foregroundStyle(Color(red: 0.48, green: 0.82, blue: 1.0))
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(red: 0.24, green: 0.90, blue: 0.56))
        case .failed:
            Image(systemName: "xmark.circle.fill").foregroundStyle(Color(red: 1.0, green: 0.40, blue: 0.36))
        }
    }

    private var resultSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(loc("💰 本次省额账单", "💰 Quota saved this run"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(savingsSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.75))
                }
                Spacer()
                if let saved = vm.estimatedSavedPct {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(saved > 0 ? loc("约省 \(saved)%", "About \(saved)% saved") : loc("高档保质", "High level for quality"))
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(saved > 0 ? Color(red: 0.24, green: 0.92, blue: 0.56) : Color.orange)
                        Text(loc("对比全程 Opus 高档", "vs. using Opus High for everything"))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.52))
                    }
                }
            }
            .padding(13)
            .liquidGlassCard(cornerRadius: 16, tint: Color(red: 0.20, green: 0.85, blue: 0.52), borderTint: Color(red: 0.24, green: 0.92, blue: 0.56))

            if !vm.finalResult.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text(loc("最终汇总结果", "Final Result"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            vm.copyFinalResult()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: vm.copiedToast ? "checkmark" : "doc.on.doc")
                                Text(vm.copiedToast ? loc("已复制", "Copied") : loc("一键复制结果", "Copy Result"))
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .liquidGlassCapsule(tint: vm.copiedToast ? Color.green : Color.blue, interactive: true)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(vm.finalResult)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.94))
                        .textSelection(.enabled)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(14)
                .liquidGlassCard(cornerRadius: 18)
            }
        }
    }

    private var savingsSubtitle: String {
        let lowC = vm.steps.filter { $0.difficulty == .low }.count
        let medC = vm.steps.filter { $0.difficulty == .medium }.count
        let hiC = vm.steps.filter { $0.difficulty == .high || $0.difficulty == .max }.count
        var parts: [String] = []
        if lowC > 0 { parts.append(loc("\(lowC) 步轻档", "\(lowC) Light")) }
        if medC > 0 { parts.append(loc("\(medC) 步中档", "\(medC) Medium")) }
        if hiC > 0 { parts.append(loc("\(hiC) 步高档", "\(hiC) High")) }
        let joinedParts = parts.joined(separator: " · ")
        let durText = String(format: "%.1fs", vm.totalDurationS)
        var s = loc("分配：\(joinedParts) · 总耗时 \(durText)", "Split: \(joinedParts) · total time \(durText)")
        if let pre = vm.preClaude5h, let post = vm.postClaude5h {
            let delta = max(0, pre - post)
            s += String(format: loc(" · Claude 5h 实耗 %.1f%%", " · Claude 5h used %.1f%%"), delta)
        }
        return s
    }
}

final class OrchestratorAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow?
    let vm = OrchestratorViewModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        installStandardMenus(appTitle: loc("智能任务编排", "Task Assistant"))

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 940, height: 720),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        win.title = loc("AgentWidget · 智能任务编排", "Agent Widget · Task Assistant")
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.isOpaque = false
        win.backgroundColor = .clear
        win.isMovableByWindowBackground = true
        win.appearance = NSAppearance(named: .darkAqua)
        win.minSize = NSSize(width: 760, height: 540)
        win.delegate = self
        win.center()

        let host = NSHostingView(rootView: OrchestratorView(vm: vm))
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        win.contentView = host
        self.window = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        vm.stopAll()
        NSApp.terminate(nil)
    }
}
