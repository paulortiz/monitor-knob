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

    private var observers: [NSObjectProtocol] = []
    private var rescanWork: DispatchWorkItem?

    private init() {
        let defaults = UserDefaults.standard
        stepPercent = defaults.object(forKey: "stepPercent") as? Int ?? 5
        showOSD = defaults.object(forKey: "showOSD") as? Bool ?? true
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
        let screenNames = NSScreen.screens.filter { !$0.isBuiltin }.map(\.localizedName)
        monitors = services.enumerated().map { index, ddc in
            let name: String
            if services.count == screenNames.count {
                name = screenNames[index]
            } else {
                name = services.count == 1 ? "External Display" : "External Display \(index + 1)"
            }
            return MonitorModel(name: name, ddc: ddc)
        }
        scanned = true
        refreshValues()
    }

    func refreshValues() {
        monitors.forEach { $0.refresh() }
    }

    /// Hotkey actions apply to every connected external display.
    func perform(_ action: HotkeyAction) {
        guard let first = monitors.first else {
            NSSound.beep()
            return
        }
        let vcp: VCP
        switch action {
        case .brightnessUp, .brightnessDown: vcp = .brightness
        case .contrastUp, .contrastDown: vcp = .contrast
        case .volumeUp, .volumeDown, .volumeMute: vcp = .volume
        }
        for monitor in monitors {
            switch action {
            case .volumeMute: monitor.toggleMute()
            case .brightnessUp, .contrastUp, .volumeUp: monitor.step(vcp, percent: stepPercent)
            case .brightnessDown, .contrastDown, .volumeDown: monitor.step(vcp, percent: -stepPercent)
            }
        }
        if showOSD {
            OSDController.shared.show(vcp: vcp, fraction: first.fraction(vcp))
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
    var isBuiltin: Bool { CGDisplayIsBuiltin(displayID) != 0 }
}
