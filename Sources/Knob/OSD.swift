import AppKit
import SwiftUI

/// A small HUD (like the system volume/brightness overlay) shown when a hotkey is used.
@MainActor
final class OSDController {
    static let shared = OSDController()

    private let model = OSDModel()
    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 220, height: 180),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = NSHostingView(rootView: OSDView(model: model))
        host.frame = panel.contentRect(forFrameRect: panel.frame)
        panel.contentView = host
        return panel
    }()
    private var hideWork: DispatchWorkItem?

    /// Shows the HUD on `screen`, or on the first external screen when nil.
    func show(vcp: VCP, fraction: Double, on target: NSScreen? = nil) {
        model.vcp = vcp
        model.fraction = fraction

        let screen = target ?? NSScreen.screens.first(where: { !$0.isBuiltin }) ?? NSScreen.main ?? NSScreen.screens[0]
        let frame = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.minY + 120))
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.3
                self.panel.animator().alphaValue = 0
            }, completionHandler: {
                MainActor.assumeIsolated {
                    if self.panel.alphaValue == 0 { self.panel.orderOut(nil) }
                }
            })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }
}

@MainActor
final class OSDModel: ObservableObject {
    @Published var vcp: VCP = .brightness
    @Published var fraction: Double = 0
}

struct OSDView: View {
    @ObservedObject var model: OSDModel

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: model.vcp.symbol(fraction: model.fraction))
                .font(.system(size: 44, weight: .regular))
                .frame(height: 52)
                .contentTransition(.symbolEffect(.replace))
            Text(model.vcp.title)
                .font(.system(size: 15, weight: .semibold))
            HStack(spacing: 10) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.15))
                        Capsule().fill(.primary)
                            .frame(width: max(0, geo.size.width * model.fraction))
                    }
                }
                .frame(height: 6)
                Text("\(Int((model.fraction * 100).rounded()))")
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .frame(width: 28, alignment: .trailing)
            }
            .padding(.horizontal, 22)
        }
        .foregroundStyle(.primary)
        .frame(width: 220, height: 180)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .animation(.easeOut(duration: 0.12), value: model.fraction)
    }
}
