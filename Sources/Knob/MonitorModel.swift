import Foundation
import Combine
import CoreGraphics

/// UI-facing state for one external display.
@MainActor
final class MonitorModel: ObservableObject, Identifiable {
    let id = UUID()
    let name: String
    let ddc: DDCService
    /// The macOS screen this monitor was matched to, if any.
    let displayID: CGDirectDisplayID?

    @Published private(set) var values: [VCP: Double] = [:]
    @Published private(set) var maxes: [VCP: Double] = [:]
    /// VCPs that answered a read. Unanswered ones still accept writes (some monitors are write-only).
    @Published private(set) var readable: Set<VCP> = []

    private var lastWrite = Date.distantPast
    private var volumeBeforeMute: Double?

    init(name: String, ddc: DDCService, displayID: CGDirectDisplayID?) {
        self.name = name
        self.ddc = ddc
        self.displayID = displayID
        for vcp in VCP.allCases {
            values[vcp] = 50
            maxes[vcp] = 100
        }
    }

    func value(_ vcp: VCP) -> Double { values[vcp] ?? 0 }
    func max(_ vcp: VCP) -> Double { maxes[vcp] ?? 100 }
    func fraction(_ vcp: VCP) -> Double { max(vcp) > 0 ? value(vcp) / max(vcp) : 0 }
    var isMuted: Bool { value(.volume) <= 0 }

    /// Reads current values from the monitor (skipped if the user is actively changing something).
    func refresh() {
        guard Date().timeIntervalSince(lastWrite) > 1.5 else { return }
        let ddc = self.ddc
        ddc.queue.async {
            var results: [VCP: (UInt16, UInt16)] = [:]
            for vcp in VCP.allCases {
                if let r = ddc.read(vcp.rawValue) { results[vcp] = (r.current, r.max) }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.apply(results) }
            }
        }
    }

    private func apply(_ results: [VCP: (UInt16, UInt16)]) {
        guard Date().timeIntervalSince(lastWrite) > 1.5 else { return }
        for (vcp, r) in results {
            maxes[vcp] = Double(r.1)
            values[vcp] = Double(Swift.min(r.0, r.1))
            readable.insert(vcp)
        }
    }

    func set(_ vcp: VCP, _ newValue: Double) {
        let clamped = Swift.max(0, Swift.min(max(vcp), newValue.rounded()))
        lastWrite = Date()
        if vcp == .volume, clamped > 0 { volumeBeforeMute = nil }
        guard clamped != values[vcp] else { return }
        values[vcp] = clamped
        ddc.write(vcp.rawValue, UInt16(clamped))
    }

    func step(_ vcp: VCP, percent: Int) {
        // Snap to the step grid so repeated presses land on clean numbers (55, 60, 65 ...).
        let stepSize = max(vcp) * Double(abs(percent)) / 100
        guard stepSize > 0 else { return }
        let current = value(vcp) / stepSize
        let target = percent > 0 ? (current + 0.001).rounded(.down) + 1 : (current - 0.001).rounded(.up) - 1
        set(vcp, target * stepSize)
    }

    func toggleMute() {
        if isMuted {
            set(.volume, volumeBeforeMute ?? max(.volume) * 0.2)
        } else {
            let previous = value(.volume)
            set(.volume, 0)
            volumeBeforeMute = previous
        }
    }
}
