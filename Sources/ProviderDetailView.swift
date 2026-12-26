// 点击某家图标后展开的详情面板：刷新时间、多账号明细、消耗构成与省额度建议。
import SwiftUI

// ───────── 点击对应图标后的详情面板：精确刷新时间 + 消耗构成 + 省额度建议 ─────────

struct ProviderDetailView: View {
    let group: ProviderGroup
    let insight: ProviderInsight?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 标题栏
            HStack(spacing: 8) {
                Image(systemName: group.symbol)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(group.color)
                    .frame(width: 26, height: 26)
                    .background(group.color.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(group.name)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                        if let m = insight?.activeModel, !m.isEmpty {
                            Text(m)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.75))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.white.opacity(0.10), in: Capsule())
                        }
                    }
                    if group.id == "ag3p" {
                        Text(loc("Antigravity 第三方模型独立额度（Claude 等）", "Antigravity's separate limit for third-party models (like Claude)"))
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.48))
                    } else if group.id == "gemini" {
                        Text(loc("Antigravity Gemini 独立额度", "Antigravity's Gemini limit"))
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.48))
                    } else if group.id == "claude" {
                        let hasDuet = (insight?.duet?.installed == true) || !(insight?.surfaces.isEmpty ?? true)
                        let codeNote = (insight?.turns7d ?? 0) > 0 ? loc(" · Code \(insight!.turns7d) 轮", " · \(insight!.turns7d) Code turns") : ""
                        Text(hasDuet ? loc("与 Claude Duet 共享 5h / 7天 额度\(codeNote)", "Shares the 5h / 7d limits with Claude Duet\(codeNote)") : loc("近 7 天本地记录 \(insight?.turns7d ?? 0) 次推理请求", "\(insight?.turns7d ?? 0) requests on this Mac in the last 7 days"))
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.48))
                    } else if group.id == "muse" {
                        if let f = insight?.usageFooter, !f.isEmpty {
                            Text(f)
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.48))
                        } else if let turns = insight?.turns7d, turns > 0 {
                            Text(loc("Meta Muse · 近 7 天本机缓存 \(turns) 条回复（24h \(insight?.turns24h ?? 0) 条）", "Meta Muse · \(turns) replies on this Mac in 7 days (\(insight?.turns24h ?? 0) in 24h)"))
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.48))
                        } else {
                            Text(loc("Meta Muse（点击下方登录自动同步额度）", "Meta Muse (sign in below to sync automatically)"))
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.48))
                        }
                    } else if let turns = insight?.turns7d, turns > 0 {
                        Text(loc("近 7 天本地记录 \(turns) 次推理请求", "\(turns) requests on this Mac in the last 7 days"))
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.48))
                    }
                }
                Spacer()
            }

            // 1. 详细刷新时间
            VStack(alignment: .leading, spacing: 8) {
                Text(group.id == "muse" && group.rings.allSatisfy({ $0.pct == nil }) ? loc("额度与登录状态", "Quota & Sign-in") : loc("详细刷新时间", "Reset Times"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                ForEach(group.rings) { r in
                    let pctVal = r.pct ?? 0
                    let barCol = (r.pct != nil && pctVal <= 20) ? lowRed : r.color
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(group.isDevice ? r.label : (group.id == "muse" ? "Muse \(r.label)" : loc("\(r.label) 窗口", "\(r.label) window")))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                            Spacer()
                            if group.id == "muse" && r.pct == nil {
                                Text(insight?.authConfigured == true ? loc("登录已过期或等待同步", "Sign-in expired or waiting to sync") : loc("未登录 Muse", "Not signed in to Muse"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.65))
                            } else {
                                Text(r.valueText ?? (r.pct.map { loc("剩 \(Int($0.rounded()))%", "\(Int($0.rounded()))% left") } ?? loc("暂无数据", "No data yet")))
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(barCol)
                            }
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.10))
                                Capsule().fill(barCol)
                                    .frame(width: max(0, geo.size.width * CGFloat(pctVal / 100.0)))
                            }
                        }
                        .frame(height: 5)
                        if group.id == "muse" && r.pct == nil {
                            HStack(spacing: 8) {
                                Text(loc("登录一次 muse.ai 即可自动同步", "Sign in to muse.ai once to sync automatically"))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.white.opacity(0.55))
                                    .lineLimit(1)
                                Spacer()
                                Button(loc("登录 Muse", "Sign In to Muse")) { openMuseLoginWindow() }
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3)
                                    .background(museTeal, in: Capsule())
                                    .buttonStyle(.plain)
                            }
                        } else if !group.isDevice {
                            HStack {
                                Image(systemName: "clock")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.white.opacity(0.45))
                                Text(resetLine(r))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.62))
                                if group.id == "muse" {
                                    Spacer()
                                    Button(loc("重新登录", "Sign In Again")) { openMuseLoginWindow() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(museTeal.opacity(0.9))
                                        .buttonStyle(.plain)
                                } else if group.id == "workbuddy" {
                                    Spacer()
                                    Button(loc("重新登录", "Sign In Again")) { openWorkBuddyLoginWindow() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(workbuddyGreen.opacity(0.9))
                                        .buttonStyle(.plain)
                                } else if group.id == "grokbot" {
                                    Spacer()
                                    Button(loc("重新登录", "Sign In Again")) { openGrokBotLoginWindow() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(grokGold.opacity(0.9))
                                        .buttonStyle(.plain)
                                } else if group.id == "geminiapp" {
                                    Spacer()
                                    Button(loc("重新登录", "Sign In Again")) { openGeminiAppLoginWindow() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(geminiAppOrchid.opacity(0.9))
                                        .buttonStyle(.plain)
                                } else if group.id == "cursor" {
                                    Spacer()
                                    Button(loc("重新登录", "Sign In Again")) { openCursorLoginWindow() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(cursorTint.opacity(0.9))
                                        .buttonStyle(.plain)
                                } else if group.id == "windsurf" {
                                    Spacer()
                                    Button(loc("重新登录", "Sign In Again")) { openWindsurfLoginWindow() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(windsurfAqua.opacity(0.9))
                                        .buttonStyle(.plain)
                                } else if group.id == "trae" {
                                    Spacer()
                                    Button(loc("重新登录", "Sign In Again")) { openTraeLoginWindow() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(traeCoral.opacity(0.9))
                                        .buttonStyle(.plain)
                                } else if ["kimi", "minimax", "glm", "deepseek", "siliconflow", "copilot", "openrouter"].contains(group.id) {
                                    Spacer()
                                    Button(loc("管理接入", "Manage")) { openProvidersManager() }
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(group.color.opacity(0.9))
                                        .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(8)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            // 1.4. 多账号明细（点开看各号）
            if let ins = insight, ins.accounts.count >= 2 {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(loc("多账号明细（共 \(ins.accounts.count) 个号）", "Accounts (\(ins.accounts.count))"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                        Spacer()
                        Button(loc("+ 管理账号", "+ Manage Accounts")) { openProvidersManager() }
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(group.color)
                            .buttonStyle(.plain)
                    }
                    ForEach(ins.accounts) { acc in
                        let pct = acc.primaryPct ?? acc.secondaryPct ?? 0
                        let barCol: Color = (acc.primaryPct == nil && acc.secondaryPct == nil) ? .white.opacity(0.25) : (pct <= 20 ? lowRed : group.color)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(acc.label)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                if acc.isBest {
                                    Text(loc("最优", "Best"))
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(appleGreen, in: Capsule())
                                }
                                Spacer()
                                if !acc.valueText.isEmpty {
                                    Text(acc.valueText)
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(barCol)
                                } else if let p = acc.primaryPct {
                                    let secStr = acc.secondaryPct.map { " · \(acc.secondaryLabel)\(Int($0.rounded()))%" } ?? ""
                                    Text(loc("\(acc.primaryLabel) 剩 \(Int(p.rounded()))%\(secStr)", "\(acc.primaryLabel) \(Int(p.rounded()))% left\(secStr)"))
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(barCol)
                                } else {
                                    Text(loc("待登录", "Not signed in"))
                                        .font(.system(size: 10))
                                        .foregroundStyle(.white.opacity(0.45))
                                }
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.10))
                                    Capsule().fill(barCol)
                                        .frame(width: max(0, geo.size.width * CGFloat(max(0, min(100, pct)) / 100.0)))
                                }
                            }
                            .frame(height: 4)
                        }
                        .padding(7)
                        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            // 1.5. Claude 官方端别占比（含 Claude Duet）与 Duet 本机活跃统计
            if group.id == "claude", let ins = insight, (!ins.surfaces.isEmpty || ins.duet?.installed == true) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(loc("各端消耗占比 · 含 Claude Duet（官方 7 天）", "Usage by app · incl. Claude Duet (official, 7 days)"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))

                    ForEach(ins.surfaces) { s in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(s.label)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.88))
                                Spacer()
                                Text(s.detail.isEmpty ? "\(s.pct)%" : "\(s.pct)% · \(s.detail)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.65))
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.08))
                                    Capsule().fill(clay.opacity(0.85))
                                        .frame(width: max(4, geo.size.width * CGFloat(s.pct) / 100.0))
                                }
                            }
                            .frame(height: 4)
                        }
                    }

                    if let duet = ins.duet, duet.installed || duet.turns7d > 0 {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Image(systemName: "bubble.left.and.bubble.right.fill")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(clay)
                                Text(loc("Claude Duet 本机：近 7 天 \(duet.turns7d) 条回复（24h \(duet.turns24h) 条）", "Claude Duet on this Mac: \(duet.turns7d) replies in 7 days (\(duet.turns24h) in 24h)"))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.82))
                            }
                            let duetDesc = !duet.headline.isEmpty
                                ? duet.headline
                                : (duet.state == "off" ? loc("独立计量暂未开启（与 Claude Code 共用总池）", "Not metered separately yet (shares the pool with Claude Code)") : loc("独立计量状态：\(duet.state)", "Separate metering: \(duet.state)"))
                            Text(duetDesc)
                                .font(.system(size: 9.5))
                                .foregroundStyle(.white.opacity(0.52))
                        }
                        .padding(7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            // 2. 额度耗在哪些部分了
            if let ins = insight, (!ins.breakdown.isEmpty || !ins.models.isEmpty || !ins.projects.isEmpty) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(group.id == "claude" ? loc("Claude Code 本机 Token 构成（近 7 天）", "Claude Code tokens on this Mac (7 days)")
                             : (group.id == "muse" ? loc("Muse 本机活跃分布（近 7 天）", "Muse activity on this Mac (7 days)") : loc("额度耗在哪些部分（近 7 天）", "Where your quota went (7 days)")))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                        Spacer()
                        if ins.drop1h > 0 {
                            Text(loc("近1h -\(Int(ins.drop1h.rounded()))%", "Last 1h -\(Int(ins.drop1h.rounded()))%"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(lowRed.opacity(0.9))
                        }
                    }

                    ForEach(ins.breakdown) { b in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(b.label)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.86))
                                Spacer()
                                Text(b.detail.isEmpty ? "\(b.pct)%" : "\(b.pct)% · \(b.detail)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.62))
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.08))
                                    Capsule().fill(group.color.opacity(0.85))
                                        .frame(width: max(4, geo.size.width * CGFloat(b.pct) / 100.0))
                                }
                            }
                            .frame(height: 4)
                        }
                    }

                    if !ins.models.isEmpty {
                        HStack(spacing: 5) {
                            Text(loc("模型:", "Models:"))
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.45))
                            ForEach(ins.models.prefix(2)) { m in
                                Text("\(m.label) \(m.pct)%")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .lineLimit(1)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(group.color.opacity(0.20), in: Capsule())
                            }
                        }
                        .padding(.top, 2)
                    }

                    if !ins.projects.isEmpty {
                        HStack(spacing: 5) {
                            Text(loc("去向:", "Projects:"))
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.45))
                            ForEach(ins.projects.prefix(2)) { p in
                                Text("\(p.label) \(p.pct)%")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.white.opacity(0.76))
                                    .lineLimit(1)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.white.opacity(0.08), in: Capsule())
                            }
                        }
                    }
                }
            }

            // 3. 省额度建议
            if let ins = insight, !ins.tips.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(loc("省额度建议", "Tips to Save Quota"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                    ForEach(Array(ins.tips.enumerated()), id: \.offset) { _, tip in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "lightbulb.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(Color.yellow.opacity(0.88))
                                .padding(.top, 2)
                            Text(tip)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.86))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(14)
        .frame(width: 316)
    }
}
