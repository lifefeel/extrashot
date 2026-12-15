import Foundation
import IOKit
import IOKit.ps
import CoreGraphics

/// Decides how far the Mac may stay awake right now: low battery and overheating allow
/// no level at all, and an unplugged adapter (if the user asked for that) allows Keep Awake
/// but not Keep Awake With Lid Closed.
enum PowerGuard {
    struct PowerStatus {
        let onBattery: Bool
        /// Internal battery charge in percent, nil on Macs without a battery.
        let batteryPercent: Int?
    }

    enum Reason {
        case lowBattery(percent: Int, threshold: Int)
        case unplugged
        case overheated

        var message: String {
            switch self {
            case .lowBattery(let percent, let threshold):
                return "The battery is at \(percent)%, at or below the Battery Guard level (\(threshold)%)."
            case .unplugged:
                return "The power adapter is disconnected, and \u{201C}Enable Sleep When Unplugged\u{201D} is on."
            case .overheated:
                return "Your Mac is getting too hot."
            }
        }

        /// The highest level that may stay on. Unplugging only rules out the lid-closed
        /// level: Keep Awake still lets the Mac sleep when the lid closes, as in a bag.
        var highestAllowedLevel: AwakeLevel {
            switch self {
            case .unplugged: return .awake
            case .lowBattery, .overheated: return .off
            }
        }
    }

    static let thresholdOptions = [10, 20, 30]

    /// Battery Guard level in percent; 0 means off.
    static var batteryThreshold: Int {
        get { UserDefaults.standard.integer(forKey: "batteryGuardThreshold") }
        set { UserDefaults.standard.set(newValue, forKey: "batteryGuardThreshold") }
    }

    static var onlyWhilePluggedIn: Bool {
        get { UserDefaults.standard.bool(forKey: "onlyWhilePluggedIn") }
        set { UserDefaults.standard.set(newValue, forKey: "onlyWhilePluggedIn") }
    }

    /// Set when the user turns Extra Shot off while plugged in (Turn Off, unchecking the level,
    /// or a Keep Awake For timer ending): connecting the adapter then turns nothing on, until
    /// the user turns a level on again. Kept across launches, so Start at Login does not undo it.
    static var adapterPausedByUser: Bool {
        get { UserDefaults.standard.bool(forKey: "adapterPausedByUser") }
        set { UserDefaults.standard.set(newValue, forKey: "adapterPausedByUser") }
    }

    /// The awake level to turn on when the power adapter is connected (and when the app
    /// starts on it); .off does nothing.
    static var plugInLevel: AwakeLevel {
        get { AwakeLevel(rawValue: UserDefaults.standard.integer(forKey: "plugInLevel")) ?? .off }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "plugInLevel") }
    }

    static func registerDefaults() {
        let defaults = UserDefaults.standard
        migrateLegacyDefaults(defaults)
        defaults.register(defaults: ["batteryGuardThreshold": 20, "onlyWhilePluggedIn": false])
        // 1.5's "Disable Sleep When Plugged In" switch becomes "When Plugged In: With Lid Closed".
        if defaults.object(forKey: "plugInLevel") == nil {
            plugInLevel = defaults.bool(forKey: "disableOnPlugIn") ? .lidClosed : .off
        }
        // The old key is left alone; SteamPack 1.5 still reads it.
    }

    /// Under its old name, SteamPack, the app's identifier was com.lifefeel.steampack, so its
    /// settings live in that domain. Copy them once; the old domain is left as it is for
    /// going back to SteamPack.
    private static func migrateLegacyDefaults(_ defaults: UserDefaults) {
        let doneKey = "migratedLegacyDefaults"
        guard !defaults.bool(forKey: doneKey) else { return }
        let legacy = defaults.persistentDomain(forName: "com.lifefeel.steampack") ?? [:]
        // The status item's position in the menu bar is kept by AppKit under "NSStatusItem …".
        let keys = ["batteryGuardThreshold", "onlyWhilePluggedIn", "plugInLevel", "adapterPausedByUser",
                    "disableOnPlugIn"]
            + legacy.keys.filter { $0.hasPrefix("NSStatusItem") }
        for key in keys where defaults.object(forKey: key) == nil {
            if let value = legacy[key] { defaults.set(value, forKey: key) }
        }
        defaults.set(true, forKey: doneKey)
    }

    /// Follows the power adapter and reports when it has been connected. A change only
    /// counts once it has held for a few seconds (see `settleDelay`), so a loose plug
    /// does not count as several connections. The first state seen counts as a change,
    /// so starting on the adapter counts as connecting it.
    struct AdapterTracker {
        static let settleDelay: TimeInterval = 3

        /// The last settled state: true on the adapter, nil before the first one.
        private(set) var stableOnAdapter: Bool?

        /// True when `onAdapter` differs from the settled state and must be waited out.
        func isUnsettled(onAdapter: Bool) -> Bool {
            stableOnAdapter != onAdapter
        }

        /// Takes the state seen after the delay. Returns true when it means the adapter was connected.
        mutating func settle(onAdapter: Bool) -> Bool {
            guard isUnsettled(onAdapter: onAdapter) else { return false }
            stableOnAdapter = onAdapter
            return onAdapter
        }

        /// Records that the adapter is gone, as when sleep was re-enabled because it was
        /// unplugged. Connecting again then counts, even if the unplug was too short to settle.
        mutating func noteUnplugged() {
            stableOnAdapter = false
        }

        /// Forgets the settled state, so being on the adapter counts as connecting it again.
        mutating func reset() {
            stableOnAdapter = nil
        }
    }

    /// Why sleep must not stay disabled right now, or nil if it may.
    static func reasonToRestore(status: PowerStatus, threshold: Int, onlyWhilePluggedIn: Bool,
                                thermalState: ProcessInfo.ThermalState) -> Reason? {
        if thermalState == .serious || thermalState == .critical {
            return .overheated
        }
        guard status.onBattery else { return nil }
        // Low battery first: it allows less than an unplugged adapter does.
        if threshold > 0, let percent = status.batteryPercent, percent <= threshold {
            return .lowBattery(percent: percent, threshold: threshold)
        }
        if onlyWhilePluggedIn {
            return .unplugged
        }
        return nil
    }

    /// True when `level` may be on right now.
    static func allows(_ level: AwakeLevel) -> Bool {
        guard let reason = currentReason() else { return true }
        return level.rawValue <= reason.highestAllowedLevel.rawValue
    }

    static func currentReason() -> Reason? {
        reasonToRestore(status: currentStatus(), threshold: batteryThreshold,
                        onlyWhilePluggedIn: onlyWhilePluggedIn,
                        thermalState: ProcessInfo.processInfo.thermalState)
    }

    static func currentStatus() -> PowerStatus {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return PowerStatus(onBattery: false, batteryPercent: nil)
        }
        let providing = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String?
        let onBattery = providing == kIOPSBatteryPowerValue

        var percent: Int?
        let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] ?? []
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue()
                    as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let max = info[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            percent = current * 100 / max
        }
        return PowerStatus(onBattery: onBattery, batteryPercent: percent)
    }

    /// False on Macs without a battery, where the power adapter never changes.
    static var hasBattery: Bool {
        currentStatus().batteryPercent != nil
    }

    /// True when a laptop's lid is closed.
    static var isLidClosed: Bool {
        let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard rootDomain != 0 else { return false }
        defer { IOObjectRelease(rootDomain) }
        let value = IORegistryEntryCreateCFProperty(rootDomain, "AppleClamshellState" as CFString,
                                                    kCFAllocatorDefault, 0)?.takeRetainedValue()
        return (value as? Bool) ?? false
    }

    /// True when a display other than the built-in one is active, as when a closed
    /// MacBook drives an external monitor. Forcing sleep then would interrupt the user.
    static var hasExternalDisplay: Bool {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return false }
        return displays.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }

    /// Puts the Mac to sleep. Needed when the lid is already closed: re-enabling sleep
    /// alone does not make a closed Mac go to sleep at once.
    static func sleepNow() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["sleepnow"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }
}

/// Calls `onChange` when the power source, battery level or thermal state changes.
final class PowerMonitor {
    private let onChange: () -> Void
    private var runLoopSource: CFRunLoopSource?
    private var thermalObserver: NSObjectProtocol?

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange

        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue().onChange()
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = source
        }

        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.onChange()
        }
    }

    deinit {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let thermalObserver {
            NotificationCenter.default.removeObserver(thermalObserver)
        }
    }
}
