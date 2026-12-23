import AppKit
import Combine

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published private(set) var monitors: [MonitorModel] = []
    @Published private(set) var scanned = false

    @Published var stepPercent: Int {
        didSet { UserDefaults.standard.set(stepPercent, forKey: "stepPercent") }
    }
    @Published var showOSD: Bool {
        didSet { UserDefaults.standard.set(showOSD, forKey: "showOSD") }
    }
    /// true: shortcuts adjust only the monitor under the mouse pointer. false: every external monitor.
    @Published var targetMonitorUnderPointer: Bool {
        didSet { UserDefaults.standard.set(targetMonitorUnderPointer, forKey: "targetMonitorUnderPointer") }
    }

    private var observers: [NSObjectProtocol] = []
    private var rescanWork: DispatchWorkItem?

    private init() {
        let defaults = UserDefaults.standard
        stepPercent = defaults.object(forKey: "stepPercent") as? Int ?? 5
        showOSD = defaults.object(forKey: "showOSD") as? Bool ?? true
        targetMonitorUnderPointer = defaults.object(forKey: "targetMonitorUnderPointer") as? Bool ?? true
    }

    func start() {
        rescan()
        let reschedule: @Sendable (Notification) -> Void = { _ in
            MainActor.assumeIsolated { AppState.shared.scheduleRescan() }
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: reschedule))
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: reschedule))
    }

    /// Displays take a moment to bring DDC up after a hot-plug or wake.
    func scheduleRescan() {
        rescanWork?.cancel()
        let work = DispatchWorkItem { MainActor.assumeIsolated { AppState.shared.rescan() } }
        rescanWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    func rescan() {
        let services = DDCService.externalServices()
        var unmatched = NSScreen.screens.filter { !$0.isBuiltin }

        monitors = services.enumerated().map { index, ddc in
            let id = ddc.identity
            // Match on the EDID vendor/model (and serial when the monitor reports one).
            // Identical monitors without serials can't be told apart, so those fall back to order.
            let match = unmatched.firstIndex { screen in
                let d = screen.displayID
                return CGDisplayVendorNumber(d) == id.vendor && CGDisplayModelNumber(d) == id.product
                    && (id.serial == 0 || CGDisplaySerialNumber(d) == id.serial)
            }
            let screen = match.map { unmatched.remove(at: $0) }
            let name = id.name ?? screen?.localizedName
                ?? (services.count == 1 ? "External Display" : "External Display \(index + 1)")
            return MonitorModel(name: name, ddc: ddc, displayID: screen?.displayID)
        }
        disambiguateNames()
        scanned = true
        refreshValues()
    }

    /// Two "L27h-4A"s become "L27h-4A (1)" and "L27h-4A (2)".
    private func disambiguateNames() {
        let counts = Dictionary(grouping: monitors, by: \.name).mapValues(\.count)
        var seen: [String: Int] = [:]
        monitors = monitors.map { m in
            guard counts[m.name, default: 0] > 1 else { return m }
            seen[m.name, default: 0] += 1
            return MonitorModel(name: "\(m.name) (\(seen[m.name]!))", ddc: m.ddc, displayID: m.displayID)
        }
    }

    /// The monitors a shortcut should act on.
    private func hotkeyTargets() -> [MonitorModel] {
        guard targetMonitorUnderPointer, monitors.count > 1 else { return monitors }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }),
              let monitor = monitors.first(where: { $0.displayID == screen.displayID }) else {
            return monitors // pointer is on the built-in display: adjust all externals
        }
        return [monitor]
    }

    func printDisplays() {
        rescan()
        if monitors.isEmpty { print("No DDC-capable external displays found.") }
        for m in monitors {
            let id = m.ddc.identity
            let screen = NSScreen.screens.first { $0.displayID == m.displayID }
            print("\(m.name): vendor \(id.vendor), model \(id.product), serial \(id.serial) -> "
                  + (screen.map { "screen \"\($0.localizedName)\" (id \($0.displayID))" } ?? "no matching screen"))
        }
    }

    func refreshValues() {
        monitors.forEach { $0.refresh() }
    }

    func perform(_ action: HotkeyAction) {
        let targets = hotkeyTargets()
        guard let first = targets.first else {
            NSSound.beep()
            return
        }
        let vcp: VCP
        switch action {
        case .brightnessUp, .brightnessDown: vcp = .brightness
        case .contrastUp, .contrastDown: vcp = .contrast
        case .volumeUp, .volumeDown, .volumeMute: vcp = .volume
        }
        for monitor in targets {
            switch action {
            case .volumeMute: monitor.toggleMute()
            case .brightnessUp, .contrastUp, .volumeUp: monitor.step(vcp, percent: stepPercent)
            case .brightnessDown, .contrastDown, .volumeDown: monitor.step(vcp, percent: -stepPercent)
            }
        }
        if showOSD {
            let screen = NSScreen.screens.first { $0.displayID == first.displayID }
            OSDController.shared.show(vcp: vcp, fraction: first.fraction(vcp), on: targets.count == 1 ? screen : nil)
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
    var isBuiltin: Bool { CGDisplayIsBuiltin(displayID) != 0 }
}
