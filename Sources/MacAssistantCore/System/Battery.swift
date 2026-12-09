import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import Combine

public struct BatteryInfo: Equatable, Sendable {
    public let chargePercent: Int
    public let isCharging: Bool
    public let onPower: Bool
    public let cycleCount: Int
    /// Current full-charge capacity vs. design capacity, 0–100+.
    public let healthPercent: Int?
    public let designCapacity: Int?
    public let maxCapacity: Int?
    public let temperatureC: Double?
    public let condition: String

    /// Parses an `AppleSmartBattery` IORegistry dictionary. Returns nil when no battery is installed (desktops).
    public static func parse(_ props: [String: Any]) -> BatteryInfo? {
        if let installed = props["BatteryInstalled"] as? Bool, !installed { return nil }
        let int: (String) -> Int? = { (props[$0] as? NSNumber)?.intValue }

        let design = int("DesignCapacity")
        // Apple silicon reports MaxCapacity/CurrentCapacity as percent and the mAh values as AppleRaw*.
        let rawMax = int("AppleRawMaxCapacity") ?? int("NominalChargeCapacity")
        let rawCurrent = int("AppleRawCurrentCapacity")
        let maxCap = int("MaxCapacity")
        let current = int("CurrentCapacity") ?? 0

        let charge: Int
        if let rawCurrent = rawCurrent, let rawMax = rawMax, rawMax > 0 {
            charge = Int((Double(rawCurrent) / Double(rawMax) * 100).rounded())
        } else if let maxCap = maxCap, maxCap > 0 {
            charge = maxCap == 100 ? current : Int((Double(current) / Double(maxCap) * 100).rounded())
        } else {
            charge = current
        }

        var health: Int?
        if let design = design, design > 0 {
            if let rawMax = rawMax, rawMax > 0 {
                health = Int((Double(rawMax) / Double(design) * 100).rounded())
            } else if let maxCap = maxCap, maxCap > 100 {
                health = Int((Double(maxCap) / Double(design) * 100).rounded())
            }
        }

        let temperature = int("Temperature").map { Double($0) / 100 }
        let condition: String
        switch health {
        case .some(let h) where h >= 80: condition = "Normal"
        case .some(let h) where h >= 60: condition = "Service Recommended"
        case .some: condition = "Service Battery"
        case .none: condition = "Unknown"
        }

        return BatteryInfo(chargePercent: max(0, min(100, charge)),
                           isCharging: props["IsCharging"] as? Bool ?? false,
                           onPower: props["ExternalConnected"] as? Bool ?? false,
                           cycleCount: int("CycleCount") ?? 0,
                           healthPercent: health, designCapacity: design, maxCapacity: rawMax,
                           temperatureC: temperature, condition: condition)
    }

    public static func current() -> BatteryInfo? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else { return nil }
        return parse(dict)
    }
}

/// Amphetamine-style "keep the Mac awake", via a power-management assertion that macOS releases if we quit.
public final class KeepAwake: ObservableObject {
    public static let shared = KeepAwake()

    @Published public private(set) var isActive = false
    @Published public private(set) var until: Date?
    @Published public private(set) var keepDisplayOn = true

    private var assertionID: IOPMAssertionID = 0
    private var timer: Timer?

    public init() {}

    /// - Parameter duration: nil = until turned off.
    public func start(duration: TimeInterval?, keepDisplayOn: Bool = true) {
        stop()
        let type = (keepDisplayOn ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep) as CFString
        let result = IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "Mac Assistant: Keep Awake" as CFString, &assertionID)
        guard result == kIOReturnSuccess else { return }
        isActive = true
        self.keepDisplayOn = keepDisplayOn
        if let duration = duration {
            until = Date().addingTimeInterval(duration)
            timer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in self?.stop() }
        } else {
            until = nil
        }
        OperationLog.shared.record("keep-awake-on", duration.map { "\(Int($0 / 60)) min" } ?? "indefinitely")
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        if isActive {
            IOPMAssertionRelease(assertionID)
            OperationLog.shared.record("keep-awake-off")
        }
        assertionID = 0
        isActive = false
        until = nil
    }
}
