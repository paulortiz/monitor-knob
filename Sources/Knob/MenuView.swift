import SwiftUI

struct MenuView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if state.monitors.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No external display found").font(.headline)
                    Text("Connect a monitor with DDC/CI enabled in its on-screen menu, then click Rescan.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(state.monitors) { monitor in
                MonitorSection(monitor: monitor)
            }
            Divider()
            HStack {
                Button("Rescan") { state.rescan() }
                Spacer()
                Button("Settings…") {
                    NSApp.activate()
                    openSettings()
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
        .padding(16)
        .frame(width: 320)
        .onAppear { state.refreshValues() }
    }
}

private struct MonitorSection: View {
    @ObservedObject var monitor: MonitorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(monitor.name, systemImage: "display")
                .font(.headline)
            ControlRow(monitor: monitor, vcp: .brightness)
            ControlRow(monitor: monitor, vcp: .contrast)
            ControlRow(monitor: monitor, vcp: .volume)
        }
    }
}

private struct ControlRow: View {
    @ObservedObject var monitor: MonitorModel
    let vcp: VCP

    var body: some View {
        HStack(spacing: 10) {
            iconView
                .frame(width: 22)
                .help(vcp.title)
            Slider(
                value: Binding(get: { monitor.value(vcp) }, set: { monitor.set(vcp, $0) }),
                in: 0...max(1, monitor.max(vcp))
            )
            Text("\(Int((monitor.fraction(vcp) * 100).rounded()))")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 30, alignment: .trailing)
        }
    }

    @ViewBuilder private var iconView: some View {
        let image = Image(systemName: vcp.symbol(fraction: monitor.fraction(vcp)))
            .foregroundStyle(.secondary)
        if vcp == .volume {
            Button { monitor.toggleMute() } label: { image }
                .buttonStyle(.borderless)
                .help(monitor.isMuted ? "Unmute" : "Mute")
        } else {
            image
        }
    }
}
