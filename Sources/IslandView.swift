// 灵动岛视图、屏幕刘海几何计算与悬浮面板。
import AppKit
import Combine
import SwiftUI

// ───────── 灵动岛 ─────────

struct TopGeo {
    var notchWidth: CGFloat
    var barHeight: CGFloat
    var centerX: CGFloat
    var top: CGFloat
}

func topGeo(_ s: NSScreen) -> TopGeo {
    let f = s.frame
    if s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
        let notch = max(0, f.width - l.width - r.width)
        return TopGeo(notchWidth: notch, barHeight: s.safeAreaInsets.top,
                      centerX: f.minX + l.width + notch / 2, top: f.maxY)
    }
    var bar = f.maxY - s.visibleFrame.maxY
    if bar < 20 || bar > 44 { bar = max(24, NSStatusBar.system.thickness) }
    return TopGeo(notchWidth: 0, barHeight: bar, centerX: f.midX, top: f.maxY)
}

func displayID(_ s: NSScreen) -> UInt32? {
    (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
}

final class IslandState: ObservableObject {
    @Published var expanded = false
    @Published var notchWidth: CGFloat = 0
    @Published var barHeight: CGFloat = 30
    @Published var rowSize: CGSize = .zero

    var collapsedSize: CGSize {
        notchWidth > 0 ? CGSize(width: notchWidth + 2 * 62, height: barHeight)
                       : CGSize(width: 116, height: barHeight)
    }
    var expandedSize: CGSize {
        CGSize(width: max(rowSize.width + 36, collapsedSize.width),
               height: barHeight + rowSize.height + 20)
    }
}

struct MiniRing: View {
    let r: Ring?
    var body: some View {
        let p = r?.pct ?? 0
        let tint: Color = (r?.pct ?? 100) <= 20 ? lowRed : (r?.color ?? .white)
        ZStack {
            Circle().stroke(Color.white.opacity(0.2), lineWidth: 2.5)
            Circle().trim(from: 0, to: CGFloat(p / 100))
                .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: r?.symbol ?? "circle").font(.system(size: 7, weight: .bold)).foregroundStyle(.white)
        }
        .frame(width: 16, height: 16)
    }
}

struct IslandView: View {
    @ObservedObject var model: WidgetModel
    @ObservedObject var st: IslandState
    var onFrames: (([String: CGRect]) -> Void)? = nil

    var pctText: String { model.primary?.pct.map { "\(Int($0.rounded()))%" } ?? "—" }

    var body: some View {
        let size = st.expanded ? st.expandedSize : st.collapsedSize
        let radius: CGFloat = st.expanded ? 26 : min(14, st.barHeight / 2)
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius, style: .continuous)
        ZStack(alignment: .top) {
            shape.fill(Color.black)
            if st.expanded {
                VStack(spacing: 0) {
                    Color.clear.frame(height: st.barHeight)
                    RingsRow(model: model).padding(.top, 6)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .top)))
            } else {
                collapsed.transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .coordinateSpace(name: "board")
        .onPreferenceChange(GroupFramesKey.self) { onFrames?($0) }
        .contextMenu { ModeMenuItems(model: model) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.38, dampingFraction: 0.72), value: st.expanded)
    }

    @ViewBuilder var collapsed: some View {
        let text = Text(pctText)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
        if st.notchWidth > 0 {
            HStack(spacing: 0) {
                MiniRing(r: model.primary).frame(width: 62)
                Spacer(minLength: st.notchWidth)
                text.frame(width: 62)
            }
            .frame(height: st.barHeight)
        } else {
            HStack(spacing: 7) { MiniRing(r: model.primary); text }
                .frame(height: st.barHeight)
        }
    }
}

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
