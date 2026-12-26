// 桌面小组件、圆环排版视图、右键菜单与菜单栏弹窗。
import AppKit
import SwiftUI

// ───────── 精准点击命中框收集（桌面/灵动岛共用） ─────────

struct GroupFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, n in n })
    }
}

// ───────── 排版视图（双模式：展开分组自动折行 / 紧凑嵌套双环） ─────────

func splitIntoRows(_ groups: [ProviderGroup], maxUnitsPerRow: Int, countOf: (ProviderGroup) -> Int) -> [[ProviderGroup]] {
    let total = groups.reduce(0) { $0 + countOf($1) }
    guard total > maxUnitsPerRow, groups.count > 1 else { return [groups] }
    let half = (total + 1) / 2
    var bestIdx = 1
    var bestDiff = Int.max
    var acc = 0
    for i in 0..<(groups.count - 1) {
        acc += countOf(groups[i])
        let diff = abs(acc - half)
        if diff < bestDiff {
            bestDiff = diff
            bestIdx = i + 1
        }
    }
    return [Array(groups[..<bestIdx]), Array(groups[bestIdx...])]
}

struct RingView: View {
    let r: Ring
    var tint: Color {
        guard let p = r.pct else { return .clear }
        return p <= 20 ? lowRed : r.color
    }
    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.13), lineWidth: 5.5)
                Circle()
                    .trim(from: 0, to: CGFloat((r.pct ?? 0) / 100))
                    .stroke(tint, style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.6), value: r.pct)
                Image(systemName: r.symbol)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(width: 50, height: 50)
            Text(r.valueText ?? (r.pct.map { "\(Int($0.rounded()))%" } ?? "—"))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(r.label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.60))
                .lineLimit(1)
            Text(r.sub.isEmpty ? " " : r.sub)
                .font(.system(size: 8.5))
                .foregroundStyle(.white.opacity(0.42))
                .lineLimit(1)
                .frame(height: 11)
        }
        .frame(width: 60)
    }
}

struct GroupBlockView: View {
    let g: ProviderGroup
    let selected: Bool
    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                Text(g.name)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(g.color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if g.accountCount > 1 {
                    Text("×\(g.accountCount)")
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 0.5)
                        .background(g.color.opacity(0.85), in: Capsule())
                }
            }
            HStack(spacing: 5) {
                ForEach(g.rings) { r in RingView(r: r) }
            }
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? Color.white.opacity(0.08) : Color.clear)
        )
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: GroupFramesKey.self, value: [g.id: geo.frame(in: .named("board"))])
            }
        )
    }
}

struct CompactRingView: View {
    let g: ProviderGroup
    let selected: Bool

    var primary: Ring? { g.rings.first }
    var secondary: Ring? { g.rings.count >= 2 ? g.rings[1] : nil }

    func ringTint(_ r: Ring?, inner: Bool) -> Color {
        guard let r, let p = r.pct else { return .clear }
        if p <= 20 { return lowRed }
        return inner ? r.color.opacity(0.68) : r.color
    }

    var shortSub: String {
        if g.isDevice { return primary?.label ?? loc("电量", "Battery") }
        if let s = secondary {
            let gap = AppLang.isChinese ? "" : " "
            return s.pct.map { "\(s.label)\(gap)\(Int($0.rounded()))%" } ?? "\(s.label)\(gap)—"
        }
        return primary?.sub ?? ""
    }

    var subIsLow: Bool {
        guard let p = secondary?.pct else { return false }
        return p <= 20
    }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                if let sec = secondary {
                    Circle().stroke(Color.white.opacity(0.12), lineWidth: 5.2)
                        .frame(width: 52, height: 52)
                    Circle()
                        .trim(from: 0, to: CGFloat((primary?.pct ?? 0) / 100))
                        .stroke(ringTint(primary, inner: false), style: StrokeStyle(lineWidth: 5.2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 52, height: 52)
                        .animation(.easeOut(duration: 0.6), value: primary?.pct)

                    Circle().stroke(Color.white.opacity(0.10), lineWidth: 4.0)
                        .frame(width: 37, height: 37)
                    Circle()
                        .trim(from: 0, to: CGFloat((sec.pct ?? 0) / 100))
                        .stroke(ringTint(sec, inner: true), style: StrokeStyle(lineWidth: 4.0, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 37, height: 37)
                        .animation(.easeOut(duration: 0.6), value: sec.pct)

                    Image(systemName: g.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                } else {
                    Circle().stroke(Color.white.opacity(0.13), lineWidth: 5.5)
                        .frame(width: 52, height: 52)
                    Circle()
                        .trim(from: 0, to: CGFloat((primary?.pct ?? 0) / 100))
                        .stroke(ringTint(primary, inner: false), style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 52, height: 52)
                        .animation(.easeOut(duration: 0.6), value: primary?.pct)
                    Image(systemName: g.symbol)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 54, height: 54)
            .overlay(alignment: .topTrailing) {
                if g.accountCount > 1 {
                    Text("×\(g.accountCount)")
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(g.color.opacity(0.95), in: Capsule())
                        .overlay(Capsule().stroke(Color.black.opacity(0.6), lineWidth: 1))
                        .offset(x: 5, y: -2)
                }
            }

            Text(primary?.valueText ?? (primary?.pct.map { "\(Int($0.rounded()))%" } ?? "—"))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(g.name)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(g.color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(shortSub.isEmpty ? " " : shortSub)
                .font(.system(size: 8.5, weight: subIsLow ? .semibold : .regular))
                .foregroundStyle(subIsLow ? lowRed.opacity(0.92) : Color.white.opacity(0.48))
                .lineLimit(1)
                .frame(height: 11)
        }
        .frame(width: 64)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? Color.white.opacity(0.08) : Color.clear)
        )
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: GroupFramesKey.self, value: [g.id: geo.frame(in: .named("board"))])
            }
        )
    }
}

struct ReorderLift: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(active ? 0.12 : 0))
            )
            .scaleEffect(active ? 1.12 : 1)
            .shadow(color: .black.opacity(active ? 0.45 : 0), radius: active ? 10 : 0, y: active ? 4 : 0)
            .zIndex(active ? 1 : 0)
    }
}

struct RingsRow: View {
    @ObservedObject var model: WidgetModel
    var selectedId: String? = nil
    var allowReorder: Bool = false
    var onTapGroup: ((ProviderGroup) -> Void)? = nil
    @State var frames: [String: CGRect] = [:]

    func tap(_ g: ProviderGroup) {
        if model.suppressTap { return }
        onTapGroup?(g)
    }

    func reorderGesture(_ g: ProviderGroup) -> some Gesture {
        LongPressGesture(minimumDuration: 0.4)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("board")))
            .onChanged { value in
                guard case .second(true, let drag) = value, !g.isDevice else { return }
                if model.reorderingId == nil { model.beginReorder(g.id) }
                if let drag { model.reorderDrag(at: drag.location, rects: frames) }
            }
            .onEnded { _ in model.endReorder() }
    }

    var body: some View {
        Group {
            if model.layout == .compact {
                let rows = splitIntoRows(model.groups, maxUnitsPerRow: 7) { _ in 1 }
                VStack(spacing: 10) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, rowGroups in
                        if rIdx > 0 {
                            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
                        }
                        HStack(alignment: .top, spacing: 8) {
                            ForEach(Array(rowGroups.enumerated()), id: \.element.id) { gIdx, g in
                                CompactRingView(g: g, selected: selectedId == g.id)
                                    .modifier(ReorderLift(active: model.reorderingId == g.id))
                                    .contentShape(Rectangle())
                                    .onTapGesture { tap(g) }
                                    .simultaneousGesture(reorderGesture(g), including: allowReorder ? .all : .subviews)
                                if g.isDevice && gIdx < rowGroups.count - 1 {
                                    Rectangle().fill(Color.white.opacity(0.11)).frame(width: 0.5, height: 74)
                                        .padding(.top, 4)
                                }
                            }
                        }
                    }
                }
            } else {
                let rows = splitIntoRows(model.groups, maxUnitsPerRow: 7) { $0.rings.count }
                VStack(spacing: 12) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, rowGroups in
                        if rIdx > 0 {
                            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
                        }
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(Array(rowGroups.enumerated()), id: \.element.id) { gIdx, g in
                                if gIdx > 0 {
                                    Rectangle().fill(Color.white.opacity(0.10)).frame(width: 0.5, height: 76)
                                        .padding(.top, 14)
                                }
                                GroupBlockView(g: g, selected: selectedId == g.id)
                                    .modifier(ReorderLift(active: model.reorderingId == g.id))
                                    .contentShape(Rectangle())
                                    .onTapGesture { tap(g) }
                                    .simultaneousGesture(reorderGesture(g), including: allowReorder ? .all : .subviews)
                            }
                        }
                    }
                }
            }
        }
        .onPreferenceChange(GroupFramesKey.self) { frames = $0 }
    }
}

struct ModeMenuItems: View {
    @ObservedObject var model: WidgetModel
    var body: some View {
        Button(loc("✨ 智能任务编排（省额路由）…", "✨ Task Assistant…")) { openOrchestratorWindow() }
        Divider()
        Button(loc("立即刷新", "Refresh Now")) { model.runFetcher(force: true) }
        Button(loc("管理更多模型（国产 / 海外）…", "Accounts & API Keys…")) { openProvidersManager() }
        Menu(loc("网页登录接入（免找 Key）", "Sign In with Browser")) {
            Button(loc("登录 Gemini App…", "Sign In to Gemini App…")) { openGeminiAppLoginWindow() }
            Button(loc("登录 Muse…", "Sign In to Muse…")) { openMuseLoginWindow() }
            Button(loc("登录 Cursor…", "Sign In to Cursor…")) { openCursorLoginWindow() }
            Button(loc("登录 Windsurf…", "Sign In to Windsurf…")) { openWindsurfLoginWindow() }
            Button(loc("登录 Trae…", "Sign In to Trae…")) { openTraeLoginWindow() }
            Button(loc("登录 GrokBot…", "Sign In to GrokBot…")) { openGrokBotLoginWindow() }
            Button(loc("登录 WorkBuddy…", "Sign In to WorkBuddy…")) { openWorkBuddyLoginWindow() }
        }
        Divider()
        Button(model.layout == .grouped ? loc("✓ 展开分组排版", "✓ Grouped Layout") : loc("展开分组排版", "Grouped Layout")) { controller()?.setLayout(.grouped) }
        Button(model.layout == .compact ? loc("✓ 紧凑嵌套双环（每家 1 环）", "✓ Compact Layout (one ring per service)") : loc("紧凑嵌套双环（每家 1 环）", "Compact Layout (one ring per service)")) { controller()?.setLayout(.compact) }
        Divider()
        if model.mode != .desktop { Button(loc("显示桌面小组件", "Show Desktop Widget")) { controller()?.setMode(.desktop) } }
        if model.mode != .island { Button(loc("灵动岛模式", "Dynamic Island Mode")) { controller()?.setMode(.island) } }
        if model.mode != .menubar { Button(loc("只用菜单栏（隐藏桌面小组件）", "Menu Bar Only (hide desktop widget)")) { controller()?.setMode(.menubar) } }
        Divider()
        Button(loc("退出小组件", "Quit Agent Widget")) { NSApp.terminate(nil) }
    }
}

struct WidgetView: View {
    @ObservedObject var model: WidgetModel
    var onFrames: (([String: CGRect]) -> Void)? = nil

    var body: some View {
        RingsRow(model: model)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .coordinateSpace(name: "board")
            .onPreferenceChange(GroupFramesKey.self) { onFrames?($0) }
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(white: 0.11).opacity(0.94))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
            )
            .contextMenu { ModeMenuItems(model: model) }
    }
}

// ───────── 菜单栏弹窗（支持直接点图标就地展开详情） ─────────

struct PopoverView: View {
    @ObservedObject var model: WidgetModel
    @State private var selectedGroupId: String? = nil

    var selectedGroup: ProviderGroup? {
        model.groups.first { $0.id == selectedGroupId }
    }

    var body: some View {
        VStack(spacing: 12) {
            RingsRow(model: model, selectedId: selectedGroupId, allowReorder: true) { g in
                selectedGroupId = (selectedGroupId == g.id) ? nil : g.id
                controller()?.resizeMenuPopover()
            }
            .coordinateSpace(name: "board")

            if let g = selectedGroup {
                Divider().opacity(0.25)
                ProviderDetailView(group: g, insight: model.insights[g.id])
                    .padding(.vertical, -8)
            } else {
                HStack(spacing: 8) {
                    Text(loc("点击图标看详情 · 长按拖动调整顺序", "Click for details · long-press & drag to reorder"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.white.opacity(0.38))
                    Spacer()
                    Button { openOrchestratorWindow() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10))
                            Text(loc("智能任务编排 · 省额派单", "Task Assistant"))
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color(red: 0.30, green: 0.55, blue: 0.96).opacity(0.35), in: Capsule())
                        .overlay(Capsule().stroke(Color(red: 0.45, green: 0.78, blue: 1.0).opacity(0.45), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                Picker("", selection: Binding(get: { model.mode }, set: { controller()?.setMode($0) })) {
                    Text(loc("桌面", "Desktop")).tag(Mode.desktop)
                    Text(loc("灵动岛", "Island")).tag(Mode.island)
                    Text(loc("菜单栏", "Menu Bar")).tag(Mode.menubar)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                Picker("", selection: Binding(get: { model.layout }, set: { controller()?.setLayout($0) })) {
                    Text(loc("展开", "Grouped")).tag(LayoutStyle.grouped)
                    Text(loc("嵌套", "Compact")).tag(LayoutStyle.compact)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                Spacer(minLength: 4)
                Button { openProvidersManager() } label: { Image(systemName: "plus.circle") }
                    .help(loc("管理更多模型（国产 / 海外）", "Accounts & API Keys"))
                Button { model.runFetcher(force: true) } label: { Image(systemName: "arrow.clockwise") }
                    .help(loc("立即刷新", "Refresh Now"))
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .help(loc("退出小组件", "Quit Agent Widget"))
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
    }
}
