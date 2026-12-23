import Foundation
import IOKit
import CIOAV

/// MCCS VCP codes we care about.
enum VCP: UInt8, CaseIterable {
    case brightness = 0x10
    case contrast = 0x12
    case volume = 0x62

    var title: String {
        switch self {
        case .brightness: return "Brightness"
        case .contrast: return "Contrast"
        case .volume: return "Volume"
        }
    }

    func symbol(fraction: Double) -> String {
        switch self {
        case .brightness: return fraction < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .contrast: return "circle.lefthalf.filled"
        case .volume:
            if fraction <= 0 { return "speaker.slash.fill" }
            if fraction < 0.34 { return "speaker.wave.1.fill" }
            if fraction < 0.67 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        }
    }
}

/// What the display reports about itself (from its EDID, as parsed by macOS).
struct DisplayIdentity {
    var name: String?
    var vendor: UInt32 = 0   // matches CGDisplayVendorNumber
    var product: UInt32 = 0  // matches CGDisplayModelNumber
    var serial: UInt32 = 0   // matches CGDisplaySerialNumber (often 0)
}

/// One external display reachable over DDC/CI via Apple Silicon's IOAVService.
/// All I2C traffic for a display goes through `queue` so reads and writes never interleave.
final class DDCService: @unchecked Sendable {
    private let service: IOAVService
    let queue: DispatchQueue
    let identity: DisplayIdentity

    private let lock = NSLock()
    private var pending: [UInt8: UInt16] = [:]
    private var flushing = false

    private static let chipAddress: UInt32 = 0x37   // DDC/CI 7-bit address
    private static let dataAddress: UInt32 = 0x51   // host "source" address
    private static let destAddress: UInt8 = 0x6E    // 0x37 << 1, used in checksum

    private init(service: IOAVService, identity: DisplayIdentity, index: Int) {
        self.service = service
        self.identity = identity
        self.queue = DispatchQueue(label: "ddc.display.\(index)")
    }

    /// Finds every external display exposed as a DCPAVServiceProxy.
    static func externalServices() -> [DDCService] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var result: [DDCService] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            guard location == "External", let av = IOAVServiceCreateWithService(kCFAllocatorDefault, entry) else { continue }
            result.append(DDCService(service: av, identity: identity(of: entry), index: result.count))
        }
        return result
    }

    /// The proxy's parent is named after its display port (e.g. "dispext0:dcpav-service-epic:0").
    /// The port node of that name ("dispext0") hosts the framebuffer, which publishes "DisplayAttributes"
    /// parsed from the attached monitor's EDID.
    private static func identity(of proxy: io_registry_entry_t) -> DisplayIdentity {
        var identity = DisplayIdentity()
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(proxy, kIOServicePlane, &parent) == KERN_SUCCESS else { return identity }
        var nameBuffer = [CChar](repeating: 0, count: 128)
        IORegistryEntryGetName(parent, &nameBuffer)
        IOObjectRelease(parent)
        guard let port = String(cString: nameBuffer).split(separator: ":").first.map(String.init), !port.isEmpty else {
            return identity
        }
        let node = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching(port))
        guard node != 0 else { return identity }
        defer { IOObjectRelease(node) }

        guard let attributes = IORegistryEntrySearchCFProperty(
                node, kIOServicePlane, "DisplayAttributes" as CFString, kCFAllocatorDefault,
                IOOptionBits(kIORegistryIterateRecursively)) as? [String: Any],
              let product = attributes["ProductAttributes"] as? [String: Any] else {
            return identity
        }
        identity.name = product["ProductName"] as? String
        identity.vendor = (product["LegacyManufacturerID"] as? NSNumber)?.uint32Value ?? 0
        identity.product = (product["ProductID"] as? NSNumber)?.uint32Value ?? 0
        identity.serial = (product["SerialNumber"] as? NSNumber)?.uint32Value ?? 0
        return identity
    }

    // MARK: Reads (call on `queue`)

    /// Returns (current, max) or nil if the display didn't answer.
    func read(_ vcp: UInt8, attempts: Int = 4) -> (current: UInt16, max: UInt16)? {
        dispatchPrecondition(condition: .onQueue(queue))
        for _ in 0..<attempts {
            var request: [UInt8] = [0x82, 0x01, vcp, 0]
            request[3] = Self.destAddress ^ UInt8(Self.dataAddress) ^ request[0] ^ request[1] ^ request[2]
            let w = request.withUnsafeMutableBytes {
                IOAVServiceWriteI2C(service, Self.chipAddress, Self.dataAddress, $0.baseAddress!, UInt32($0.count))
            }
            usleep(40_000)
            var reply = [UInt8](repeating: 0, count: 12)
            let r = reply.withUnsafeMutableBytes {
                IOAVServiceReadI2C(service, Self.chipAddress, Self.dataAddress, $0.baseAddress!, UInt32($0.count))
            }
            // Reply: 6E 88 02 <result> <vcp> <type> <maxH> <maxL> <curH> <curL> <chk>
            if w == kIOReturnSuccess, r == kIOReturnSuccess,
               reply[2] == 0x02, reply[3] == 0x00, reply[4] == vcp {
                let max = UInt16(reply[6]) << 8 | UInt16(reply[7])
                let cur = UInt16(reply[8]) << 8 | UInt16(reply[9])
                if max > 0 { return (cur, max) }
            }
            usleep(30_000)
        }
        return nil
    }

    // MARK: Writes (coalesced; safe from any thread)

    /// Queues a write. Rapid calls (e.g. slider drags) collapse so only the latest value per VCP is sent.
    func write(_ vcp: UInt8, _ value: UInt16) {
        lock.lock()
        pending[vcp] = value
        let startFlush = !flushing
        flushing = true
        lock.unlock()
        if startFlush { queue.async { self.flush() } }
    }

    private func flush() {
        while true {
            lock.lock()
            guard let (vcp, value) = pending.first else {
                flushing = false
                lock.unlock()
                return
            }
            pending.removeValue(forKey: vcp)
            lock.unlock()
            sendSet(vcp, value)
            usleep(25_000) // give the monitor's DDC controller a breather
        }
    }

    private func sendSet(_ vcp: UInt8, _ value: UInt16) {
        var packet: [UInt8] = [0x84, 0x03, vcp, UInt8(value >> 8), UInt8(value & 0xFF), 0]
        packet[5] = packet[0..<5].reduce(Self.destAddress ^ UInt8(Self.dataAddress), ^)
        for _ in 0..<3 {
            let status = packet.withUnsafeMutableBytes {
                IOAVServiceWriteI2C(service, Self.chipAddress, Self.dataAddress, $0.baseAddress!, UInt32($0.count))
            }
            if status == kIOReturnSuccess { return }
            usleep(20_000)
        }
    }
}
