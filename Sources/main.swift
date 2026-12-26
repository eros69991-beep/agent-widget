// 主程序控制器（桌面小组件、灵动岛与菜单栏状态管理）及应用启动入口。
import AppKit
import Combine
import SwiftUI

func controller() -> AppDelegate? { NSApp.delegate as? AppDelegate }

// ───────── 应用 ─────────

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var host: NSHostingView<WidgetView>!
    var island: IslandPanel!
    var islandHost: NSHostingView<IslandView>!
    let islandState = IslandState()
    var islandHover = IslandHover()
    var islandScreenID: UInt32?
    var islandHiddenForFullscreen = false
    var collapseWork: DispatchWorkItem?
    var shrinkGen = 0
    var trackingArea: NSTrackingArea?
    var statusItem: NSStatusItem!
    let popover = NSPopover()
    let detailPopover = NSPopover()
    var detailGroupId: String? = nil
    var deskHitRects: [String: CGRect] = [:]
    var islandHitRects: [String: CGRect] = [:]
    var subs = Set<AnyCancellable>()
    var dragMonitor: Any?
    var islandTimer: Timer?
    var dragging = false
    let model = WidgetModel()

    func openHelper(args: [String]) {
        popover.performClose(nil)
        detailPopover.performClose(nil)
        let helperURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/MuseLogin.app")
        let fallbackURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications/AgentWidget.app/Contents/Helpers/MuseLogin.app")
        let target = FileManager.default.fileExists(atPath: helperURL.path) ? helperURL : fallbackURL
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        cfg.arguments = args
        cfg.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: target, configuration: cfg, completionHandler: nil)
    }

    func fitWindow() {
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        var f = window.frame
        guard abs(f.width - size.width) > 0.5 || abs(f.height - size.height) > 0.5 else { return }
        f.origin.x = f.maxX - size.width
        f.origin.y = f.maxY - size.height
        f.size = size
        window.setFrame(f, display: true)
    }

    func resizeMenuPopover() {
        DispatchQueue.main.async {
            if self.popover.isShown, let v = self.popover.contentViewController?.view {
                v.layoutSubtreeIfNeeded()
                self.popover.contentSize = v.fittingSize
            }
        }
    }

    func showDetail(for group: ProviderGroup, anchorSwiftUIRect: CGRect, in view: NSView) {
        if detailPopover.isShown && detailGroupId == group.id {
            detailPopover.performClose(nil)
            detailGroupId = nil
            return
        }
        detailGroupId = group.id
        let detail = ProviderDetailView(group: group, insight: model.insights[group.id])
        let vc = NSHostingController(rootView: detail)
        detailPopover.contentViewController = vc
        vc.view.layoutSubtreeIfNeeded()
        detailPopover.contentSize = vc.view.fittingSize

        // SwiftUI 坐标原点在左上角，AppKit NSView 默认原点在左下角
        let h = view.bounds.height
        let nsRect = NSRect(
            x: anchorSwiftUIRect.minX,
            y: max(0, h - anchorSwiftUIRect.maxY),
            width: max(20, anchorSwiftUIRect.width),
            height: max(20, anchorSwiftUIRect.height)
        )
        NSApp.activate(ignoringOtherApps: true)
        detailPopover.show(relativeTo: nsRect, of: view, preferredEdge: .minY)
    }

    func hitTestAndOpenDetail(at windowPoint: NSPoint, in view: NSView, rects: [String: CGRect]) {
        // 将 AppKit 左下角坐标转为 SwiftUI 左上角坐标
        let pt = CGPoint(x: windowPoint.x, y: view.bounds.height - windowPoint.y)
        for (gid, rect) in rects {
            if rect.insetBy(dx: -4, dy: -4).contains(pt),
               let group = model.groups.first(where: { $0.id == gid }) {
                showDetail(for: group, anchorSwiftUIRect: rect, in: view)
                return
            }
        }
        if detailPopover.isShown {
            detailPopover.performClose(nil)
            detailGroupId = nil
        }
    }

    func savePrefs() {
        var p = Prefs()
        p.mode = model.mode
        p.layout = model.layout
        p.x = Double(window.frame.minX)
        p.y = Double(window.frame.maxY)
        p.screen = islandScreenID
        p.save()
    }

    func clampDesk(_ f: NSRect) -> NSRect {
        let center = NSPoint(x: f.midX, y: f.midY)
        let s = NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) }
            ?? NSScreen.screens.max { $0.frame.intersection(f).width * $0.frame.intersection(f).height
                                      < $1.frame.intersection(f).width * $1.frame.intersection(f).height }
            ?? NSScreen.main
        guard let v = s?.visibleFrame else { return f }
        var r = f
        r.origin.x = min(max(r.minX, v.minX), v.maxX - r.width)
        r.origin.y = min(max(r.minY, v.minY), v.maxY - r.height)
        return r
    }

    // ── 灵动岛 ──

    func islandScreen() -> NSScreen? {
        NSScreen.screens.first { displayID($0) == islandScreenID } ?? NSScreen.main ?? NSScreen.screens.first
    }

    func measureRow() -> CGSize {
        let h = NSHostingView(rootView: RingsRow(model: model))
        return h.fittingSize
    }

    func islandRect(expanded: Bool) -> NSRect? {
        guard let s = islandScreen() else { return nil }
        let g = topGeo(s)
        let size = expanded ? islandState.expandedSize : islandState.collapsedSize
        return NSRect(x: (g.centerX - size.width / 2).rounded(), y: g.top - size.height,
                      width: size.width.rounded(), height: size.height)
    }

    func layoutIsland() {
        guard let s = islandScreen() else { return }
        let g = topGeo(s)
        islandState.notchWidth = g.notchWidth
        islandState.barHeight = g.barHeight
        islandState.rowSize = measureRow()
        if let r = islandRect(expanded: islandState.expanded) { island.setFrame(r, display: true) }
    }

    func mouseOnIsland() -> Bool {
        isTouchingIsland(mouse: NSEvent.mouseLocation, window: island.frame,
                         collapsed: islandRect(expanded: false) ?? island.frame, isExpanded: islandState.expanded)
    }

    func expandIsland() {
        collapseWork?.cancel(); collapseWork = nil
        guard !islandState.expanded, !dragging else { return }
        shrinkGen += 1
        if let r = islandRect(expanded: true) { island.setFrame(r, display: true) }
        DispatchQueue.main.async { self.islandState.expanded = true }
        model.runFetcher(opened: true)
    }

    /// 鼠标进来时、停够时间后和每次定时检查都走这里，停够了才展开
    func checkHover() {
        guard model.mode == .island, !islandState.expanded, !dragging else { islandHover = IslandHover(); return }
        let wasWaiting = islandHover.isWaiting
        if islandHover.shouldExpand(isTouching: mouseOnIsland(), now: ProcessInfo.processInfo.systemUptime) {
            expandIsland()
        } else if !wasWaiting, islandHover.isWaiting {
            // 刚开始等：到时间马上再看一次，不用等下一次定时检查
            DispatchQueue.main.asyncAfter(deadline: .now() + islandHoverSeconds) { [weak self] in self?.checkHover() }
        }
    }

    func scheduleCollapse() {
        guard islandState.expanded, collapseWork == nil, !dragging, !detailPopover.isShown else { return }
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.collapseWork = nil
            if NSMouseInRect(NSEvent.mouseLocation, self.island.frame, false) || self.dragging || self.detailPopover.isShown { return }
            self.islandState.expanded = false
            self.shrinkGen += 1
            let gen = self.shrinkGen
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                guard gen == self.shrinkGen, !self.islandState.expanded, self.model.mode == .island,
                      let r = self.islandRect(expanded: false) else { return }
                self.island.setFrame(r, display: true)
            }
        }
        collapseWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }

    func installTracking() {
        if let t = trackingArea { islandHost.removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        islandHost.addTrackingArea(t)
        trackingArea = t
    }
    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) { checkHover() }
    @objc(mouseExited:) func mouseExited(with event: NSEvent) {
        islandHover = IslandHover()
        if model.mode == .island { scheduleCollapse() }
    }

    func screenHasFullscreenApp(_ s: NSScreen) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]],
              let primaryH = NSScreen.screens.first?.frame.height else { return false }
        let f = s.frame
        let cg = CGRect(x: f.minX, y: primaryH - f.maxY, width: f.width, height: f.height)
        let me = ProcessInfo.processInfo.processIdentifier
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowOwnerPID as String] as? Int32) != me,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
            if abs(r.minX - cg.minX) < 1, abs(r.minY - cg.minY) < 1,
               abs(r.width - cg.width) < 1, abs(r.height - cg.height) < 1 { return true }
        }
        return false
    }

    func islandTick() {
        guard model.mode == .island, let s = islandScreen() else { return }
        let full = screenHasFullscreenApp(s)
        if full != islandHiddenForFullscreen {
            islandHiddenForFullscreen = full
            if full { island.orderOut(nil) } else { layoutIsland(); island.orderFrontRegardless() }
        }
        guard !full, !dragging else { islandHover = IslandHover(); return }
        let inside = mouseOnIsland()
        checkHover()
        if !inside && islandState.expanded && !detailPopover.isShown { scheduleCollapse() }
        if inside { collapseWork?.cancel(); collapseWork = nil }
    }

    func showIsland() {
        islandHiddenForFullscreen = false
        islandState.expanded = false
        islandHover = IslandHover()
        layoutIsland()
        island.alphaValue = 0
        island.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; island.animator().alphaValue = 1 }
        islandTimer?.invalidate()
        islandTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in self?.islandTick() }
        islandTick()
    }

    func hideIsland() {
        detailPopover.performClose(nil)
        islandTimer?.invalidate(); islandTimer = nil
        collapseWork?.cancel(); collapseWork = nil
        island.orderOut(nil)
        islandState.expanded = false
    }

    func enterIsland(on s: NSScreen, animated: Bool, restore: NSRect? = nil) {
        let deskFrame = restore ?? window.frame
        islandScreenID = displayID(s)
        model.mode = .island
        detailPopover.performClose(nil)
        if animated && window.isVisible {
            let g = topGeo(s)
            let small = NSRect(x: g.centerX - 60, y: g.top - g.barHeight, width: 120, height: g.barHeight)
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                window.animator().setFrame(small, display: true)
                window.animator().alphaValue = 0
            }, completionHandler: {
                self.window.orderOut(nil)
                self.window.setFrame(deskFrame, display: false)
                self.window.alphaValue = 1
                if self.model.mode == .island { self.showIsland() }
            })
        } else {
            window.orderOut(nil)
            window.setFrame(deskFrame, display: false)
            showIsland()
        }
        var p = Prefs()
        p.mode = .island
        p.layout = model.layout
        p.x = Double(deskFrame.minX); p.y = Double(deskFrame.maxY)
        p.screen = islandScreenID
        p.save()
    }

    func setMode(_ m: Mode) {
        popover.performClose(nil)
        detailPopover.performClose(nil)
        switch m {
        case .island:
            guard model.mode != .island else { return }
            let s = window.isVisible ? (window.screen ?? NSScreen.main) : (islandScreen() ?? NSScreen.main)
            if let s { enterIsland(on: s, animated: window.isVisible) }
            return
        case .desktop:
            hideIsland()
            window.setFrame(clampDesk(window.frame), display: false)
            window.alphaValue = 1
            window.orderFront(nil)
        case .menubar:
            hideIsland()
            window.orderOut(nil)
        }
        model.mode = m
        savePrefs()
    }

    func setLayout(_ style: LayoutStyle) {
        guard model.layout != style else { return }
        detailPopover.performClose(nil)
        model.layout = style
        savePrefs()
        DispatchQueue.main.async {
            self.fitWindow()
            if self.model.mode == .island { self.layoutIsland() }
            self.resizeMenuPopover()
        }
    }

    // ── 拖动 & 点图标看详情 ──

    func whenMouseUp(_ f: @escaping () -> Void) {
        if NSEvent.pressedMouseButtons & 1 == 0 { f(); return }
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { t in
            if NSEvent.pressedMouseButtons & 1 == 0 { t.invalidate(); f() }
        }
    }

    func snapScreen(for f: NSRect) -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        guard let s = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? window.screen
        else { return nil }
        let g = topGeo(s)
        let dx = abs(f.midX - g.centerX)
        let dy = s.visibleFrame.maxY - f.maxY
        return (dx <= 100 && dy <= 80) ? s : nil
    }

    func dragDesk(_ e: NSEvent) {
        let start = window.frame
        let clickPt = e.locationInWindow
        if let gid = groupId(at: clickPt, in: host, rects: deskHitRects),
           model.groups.first(where: { $0.id == gid })?.isDevice == false,
           trackLongPress(e, gid: gid, win: window, view: host, rects: { [unowned self] in self.deskHitRects }) { return }
        window.performDrag(with: e)
        whenMouseUp { [weak self] in
            guard let self else { return }
            let f = self.window.frame
            if hypot(f.minX - start.minX, f.minY - start.minY) <= 3 {
                // 单击：弹出被点图标对应的详情卡片
                self.hitTestAndOpenDetail(at: clickPt, in: self.host, rects: self.deskHitRects)
                return
            }
            self.detailPopover.performClose(nil)
            if let s = self.snapScreen(for: f) {
                self.enterIsland(on: s, animated: true, restore: start)
            } else {
                self.savePrefs()
            }
        }
    }

    func groupId(at windowPoint: NSPoint, in view: NSView, rects: [String: CGRect]) -> String? {
        let pt = CGPoint(x: windowPoint.x, y: view.bounds.height - windowPoint.y)
        return rects.first(where: { $0.value.insetBy(dx: -4, dy: -4).contains(pt) })?.key
    }

    /// 按住某家的圆环（桌面小组件 / 灵动岛共用）：0.4 秒内松手 = 单击看详情；移动超过 4 像素 = 原来的拖动；
    /// 按满 0.4 秒 = 拖动排序。返回 true 表示已经处理完（单击或排序），false 表示交回原来的拖动逻辑。
    func trackLongPress(_ down: NSEvent, gid: String, win: NSWindow, view: NSView, rects: @escaping () -> [String: CGRect]) -> Bool {
        let start = down.locationInWindow
        let deadline = Date().addingTimeInterval(0.4)
        while let ev = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: deadline,
                                       inMode: .eventTracking, dequeue: true) {
            if ev.type == .leftMouseUp {
                hitTestAndOpenDetail(at: start, in: view, rects: rects())
                return true
            }
            let p = ev.locationInWindow
            if hypot(p.x - start.x, p.y - start.y) > 4 { return false }
        }
        dragging = true
        collapseWork?.cancel(); collapseWork = nil
        detailPopover.performClose(nil)
        // 排序期间锁住窗口：桌面小组件开着「拖背景移动窗口」，那是窗口服务器直接处理的，不锁的话整个小组件会跟着走
        let wasMovable = win.isMovable
        let wasMovableByBg = win.isMovableByWindowBackground
        win.isMovable = false
        win.isMovableByWindowBackground = false
        model.beginReorder(gid)
        while let ev = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture,
                                       inMode: .eventTracking, dequeue: true) {
            if ev.type == .leftMouseUp { break }
            let wp = win.convertPoint(fromScreen: NSEvent.mouseLocation)
            let pt = CGPoint(x: wp.x, y: view.bounds.height - wp.y)
            model.reorderDrag(at: pt, rects: rects())
        }
        model.endReorder()
        win.isMovable = wasMovable
        win.isMovableByWindowBackground = wasMovableByBg
        dragging = false
        return true
    }

    func dragIsland(_ e: NSEvent) {
        guard let home = islandRect(expanded: islandState.expanded) else { return }
        let clickPt = e.locationInWindow
        if islandState.expanded,
           let gid = groupId(at: clickPt, in: islandHost, rects: islandHitRects),
           model.groups.first(where: { $0.id == gid })?.isDevice == false,
           trackLongPress(e, gid: gid, win: island, view: islandHost, rects: { [unowned self] in self.islandHitRects }) { return }
        dragging = true
        collapseWork?.cancel(); collapseWork = nil
        island.performDrag(with: e)
        whenMouseUp { [weak self] in
            guard let self else { return }
            self.dragging = false
            let f = self.island.frame
            if hypot(f.minX - home.minX, f.minY - home.minY) <= 3 {
                if self.islandState.expanded {
                    self.hitTestAndOpenDetail(at: clickPt, in: self.islandHost, rects: self.islandHitRects)
                } else if self.mouseOnIsland() {
                    self.expandIsland()   // 不想等的话，点一下就展开
                }
                return
            }
            self.detailPopover.performClose(nil)
            if home.maxY - f.maxY > 50 {
                self.hideIsland()
                var d = self.window.frame
                d.origin.x = f.midX - d.width / 2
                d.origin.y = f.maxY - d.height
                self.window.setFrame(self.clampDesk(d), display: false)
                self.window.alphaValue = 1
                self.window.orderFront(nil)
                self.model.mode = .desktop
                self.savePrefs()
            } else if f.origin != home.origin {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.25
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    self.island.animator().setFrame(home, display: true)
                }
            }
        }
    }

    // ── 菜单栏图标 ──

    func updateStatus() {
        guard let b = statusItem.button else { return }
        let r = model.primary
        let img = NSImage(systemSymbolName: r?.symbol ?? "circle.dashed", accessibilityDescription: loc("Agent 额度", "Agent Widget"))?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))
        img?.isTemplate = true
        b.image = img
        b.imagePosition = .imageLeading
        let t = r?.pct.map { " \(Int($0.rounded()))%" } ?? " —"
        b.attributedTitle = NSAttributedString(string: t, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)])
        b.toolTip = r.map {
            menuBarToolTip(
                fullLabel: $0.fullLabel,
                pct: $0.pct,
                sub: $0.sub,
                resetAt: $0.resetAt,
                now: Date().timeIntervalSince1970,
                isChinese: AppLang.isChinese
            )
        }
    }

    func statusMenu() -> NSMenu {
        let m = NSMenu()
        func item(_ title: String, _ sel: Selector, _ on: Bool = false) {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            i.target = self
            i.state = on ? .on : .off
            m.addItem(i)
        }
        item(loc("展开分组排版", "Grouped Layout"), #selector(menuGrouped), model.layout == .grouped)
        item(loc("紧凑嵌套双环（每家 1 环）", "Compact Layout (one ring per service)"), #selector(menuCompact), model.layout == .compact)
        m.addItem(.separator())
        item(loc("显示桌面小组件", "Show Desktop Widget"), #selector(menuDesktop), model.mode == .desktop)
        item(loc("灵动岛模式", "Dynamic Island Mode"), #selector(menuIsland), model.mode == .island)
        item(loc("只用菜单栏（隐藏桌面小组件）", "Menu Bar Only (hide desktop widget)"), #selector(menuBarOnly), model.mode == .menubar)
        m.addItem(.separator())
        item(loc("✨ 智能任务编排（省额路由）…", "✨ Task Assistant…"), #selector(menuOrchestrator))
        item(loc("立即刷新", "Refresh Now"), #selector(menuRefresh))
        item(loc("管理更多模型（国产 / 海外）…", "Accounts & API Keys…"), #selector(menuProviders))
        let webRoot = NSMenuItem(title: loc("网页登录接入（免找 Key）", "Sign In with Browser"), action: nil, keyEquivalent: "")
        let webSub = NSMenu(title: loc("网页登录接入", "Sign In with Browser"))
        for (title, sel) in [
            (loc("登录 Gemini App…", "Sign In to Gemini App…"), #selector(menuGeminiAppLogin)),
            (loc("登录 Muse…", "Sign In to Muse…"), #selector(menuMuseLogin)),
            (loc("登录 Cursor…", "Sign In to Cursor…"), #selector(menuCursorLogin)),
            (loc("登录 Windsurf…", "Sign In to Windsurf…"), #selector(menuWindsurfLogin)),
            (loc("登录 Trae…", "Sign In to Trae…"), #selector(menuTraeLogin)),
            (loc("登录 GrokBot…", "Sign In to GrokBot…"), #selector(menuGrokBotLogin)),
            (loc("登录 WorkBuddy…", "Sign In to WorkBuddy…"), #selector(menuWorkBuddyLogin)),
        ] {
            let mi = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            mi.target = self
            webSub.addItem(mi)
        }
        webRoot.submenu = webSub
        m.addItem(webRoot)
        item(loc("退出小组件", "Quit Agent Widget"), #selector(menuQuit))
        return m
    }
    @objc func menuGrouped() { setLayout(.grouped) }
    @objc func menuCompact() { setLayout(.compact) }
    @objc func menuDesktop() { setMode(.desktop) }
    @objc func menuIsland() { setMode(.island) }
    @objc func menuBarOnly() { setMode(.menubar) }
    @objc func menuRefresh() { model.runFetcher(force: true) }
    @objc func menuOrchestrator() { openOrchestratorWindow() }
    @objc func menuProviders() { openHelper(args: ["--settings"]) }
    @objc func menuMuseLogin() { openHelper(args: []) }
    @objc func menuCursorLogin() { openHelper(args: ["--cursor"]) }
    @objc func menuWindsurfLogin() { openHelper(args: ["--windsurf"]) }
    @objc func menuTraeLogin() { openHelper(args: ["--trae"]) }
    @objc func menuGrokBotLogin() { openHelper(args: ["--grokbot"]) }
    @objc func menuGeminiAppLogin() { openHelper(args: ["--geminiapp"]) }
    @objc func menuWorkBuddyLogin() { openHelper(args: ["--workbuddy"]) }
    @objc func menuQuit() { NSApp.terminate(nil) }

    @objc func statusClicked(_ sender: NSStatusBarButton) {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            statusItem.menu = statusMenu()
            sender.performClick(nil)
            statusItem.menu = nil
            return
        }
        if popover.isShown { popover.performClose(nil); return }
        if let v = popover.contentViewController?.view {
            v.layoutSubtreeIfNeeded()
            popover.contentSize = v.fittingSize
        }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        model.runFetcher(opened: true)
    }

    // ── 启动 ──

    func applicationDidFinishLaunching(_ notification: Notification) {
        let prefs = Prefs.load()
        if let l = prefs?.layout { model.layout = l }

        host = NSHostingView(rootView: WidgetView(model: model, onFrames: { [weak self] r in self?.deskHitRects = r }))
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        // 拖动由 dragDesk 里的 performDrag 负责；这里关掉窗口服务器自带的「拖背景移动」，否则长按排序时整个小组件会跟着走
        window.isMovableByWindowBackground = false

        islandHost = NSHostingView(rootView: IslandView(model: model, st: islandState, onFrames: { [weak self] r in self?.islandHitRects = r }))
        island = IslandPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 32),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        island.contentView = islandHost
        island.isOpaque = false
        island.backgroundColor = .clear
        island.hasShadow = false
        island.isFloatingPanel = true
        island.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        island.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        island.hidesOnDeactivate = false
        island.becomesKeyOnlyIfNeeded = true
        installTracking()

        detailPopover.behavior = .transient
        detailPopover.animates = true
        detailPopover.appearance = NSAppearance(named: .darkAqua)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "AgentWidgetStatus"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked(_:))
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        popover.behavior = .transient
        popover.animates = true
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.contentViewController = NSHostingController(rootView: PopoverView(model: model))
        updateStatus()

        islandScreenID = prefs?.screen
        if let p = prefs, let x = p.x, let y = p.y {
            window.setFrameTopLeftPoint(NSPoint(x: x, y: y))
        } else if !window.setFrameUsingName("AgentWidget"), let s = NSScreen.main?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: s.maxX - size.width - 24, y: s.maxY - size.height - 24))
        }
        fitWindow()
        window.setFrame(clampDesk(window.frame), display: false)
        switch prefs?.mode ?? .desktop {
        case .desktop: model.mode = .desktop; window.orderFront(nil)
        case .island:
            switch islandScreenAction(hasScreen: islandScreen() != nil, isShown: islandTimer != nil) {
            case .show:
                if let s = islandScreen() { enterIsland(on: s, animated: false) }
            case .relayout:
                layoutIsland()
            case .wait:
                // 启动时没有可用屏幕：保留灵动岛模式、不显示桌面窗口、不改写设置，等屏幕回来再显示
                model.mode = .island
            }
        case .menubar: model.mode = .menubar
        }

        dragMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self else { return event }
            if event.window === self.window { self.dragDesk(event); return nil }
            if event.window === self.island { self.dragIsland(event); return nil }
            return event
        }

        model.$groups.receive(on: RunLoop.main).sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.updateStatus()
                self.fitWindow()
                if self.model.mode == .island {
                    let row = self.measureRow()
                    if row != self.islandState.rowSize { self.layoutIsland() }
                }
            }
        }.store(in: &subs)

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            if self.model.mode == .island {
                switch islandScreenAction(hasScreen: self.islandScreen() != nil, isShown: self.islandTimer != nil) {
                case .show: self.showIsland()
                case .relayout: self.layoutIsland()
                case .wait: break
                }
            }
            if self.model.mode == .desktop { self.window.setFrame(self.clampDesk(self.window.frame), display: true) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.islandTick()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if model.mode == .menubar { setMode(.desktop) }
        return false
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
