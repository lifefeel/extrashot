import CoreGraphics
import Foundation

/// Let macOS enter closed-display mode without targeting external screens.
struct LidDisplay {
    struct State {
        let closed: Bool
        let external: Bool
        let panel: CGDirectDisplayID?

        var size: CGSize? = nil
        var virtualOnline = false

        static func current() -> State? {
            guard let closed = PowerGuard.lidClosedState else { return nil }
            var count: UInt32 = 0
            var ids = [CGDirectDisplayID](repeating: 0, count: 32)
            // Include mirrors and sleeping externals when deciding whether to keep the assertion.
            guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success,
                  count < ids.count else { return nil }
            let online = ids.prefix(Int(count))
            let builtin = online.first { CGDisplayIsBuiltin($0) == 1 }
            let awake = builtin.flatMap { CGDisplayIsActive($0) == 1 && CGDisplayIsAsleep($0) == 0 ? $0 : nil }
            return State(closed: closed, external: online.contains(where: LidDisplay.isExternal),
                         panel: awake, size: builtin.map { CGDisplayBounds($0).size },
                         virtualOnline: online.contains(where: LidDisplay.isOwnDisplay))
        }
    }

    private static func isOwnDisplay(_ id: CGDirectDisplayID) -> Bool {
        CGDisplayVendorNumber(id) == 0x4558 && CGDisplayModelNumber(id) == 1112
    }

    static func isExternal(_ id: CGDirectDisplayID) -> Bool {
        // macOS can supply a temporary headless display ('unkn' / 'virt') after
        // our display disappears. Neither should suppress battery/thermal sleep.
        CGDisplayIsBuiltin(id) == 0 && !isOwnDisplay(id) &&
            !(CGDisplayVendorNumber(id) == 0x756e6b6e && CGDisplayModelNumber(id) == 0x76697274)
    }

    final class Session {
        var display: NSObject?
        var attempted = false
        var settling = false
        var attemptedDisable = false

        func stop() {
            display = nil
            attempted = false
            settling = false
        }
    }

    let session = Session()
    var configure: (UInt32, Bool) -> Bool = ESSetPanelEnabled
    var create: (UInt32, UInt32) -> NSObject? = ESCreateVirtualDisplay
    var state: () -> State? = State.current
    var read: (CGDirectDisplayID) -> Float? = Backlight.read
    var write: (CGDirectDisplayID, Float) -> Bool = Backlight.write
    var defaults: UserDefaults = .standard

    // A MacBook has one built-in panel. Its numeric display ID may change on reconnect.
    private let key = "ExtraShotSavedPanelBrightness"
    private let panelKey = "ExtraShotDisabledPanelID"
    private var savedBrightness: Bool { defaults.object(forKey: key) != nil }
    private var disabledPanel: UInt32? { (defaults.object(forKey: panelKey) as? NSNumber)?.uint32Value }
    var needsRestore: Bool { savedBrightness || disabledPanel != nil }

    // Restore before removing the temporary desktop. Keep the recovery ID
    // until macOS accepts the request, including across an unexpected exit.
    func restore() {
        if let id = disabledPanel {
            guard configure(id, true) else { return }
            defaults.removeObject(forKey: panelKey)
        }
        session.attemptedDisable = false
        session.stop()
    }

    /// Returns whether to hold the process-wide idle display assertion.
    func update(enabled: Bool) -> Bool? {
        if !enabled { restore() }
        guard let screen = state() else { return nil }
        let dark = enabled && screen.closed
        if !dark {
            restore()
        } else if screen.external {
            session.stop()
        } else if !session.attempted, let size = screen.size,
                  (640...4096).contains(size.width), (480...2560).contains(size.height) {
            // One attempt per closure. The panel can disappear from the online
            // list immediately after creation; retain the display until reopen.
            session.attempted = true
            session.display = create(UInt32(size.width), UInt32(size.height))
            session.settling = session.display != nil
            if session.settling { return true }
        }
        if session.settling {
            session.settling = false
            return true
        }

        if dark && (screen.external || screen.virtualOnline), let id = screen.panel,
           !session.attemptedDisable {
            session.attemptedDisable = true
            defaults.set(id, forKey: panelKey)
            if configure(id, false) { return true }
            defaults.removeObject(forKey: panelKey)
        }

        // Fallback only if the internal panel is still awake after the change.
        if let id = screen.panel, dark || savedBrightness,
           let current = read(id), (0...1).contains(current) {
            if dark && current > 0 {
                // Persist before writing so a restart can recover a dark panel.
                let saved = savedBrightness
                if !saved { defaults.set(current, forKey: key) }
                if !write(id, 0) && !saved { defaults.removeObject(forKey: key) }
            } else if !dark && savedBrightness {
                // Respect a manual or macOS brightness change on reopen.
                if current > 0 || write(id, defaults.float(forKey: key)) {
                    defaults.removeObject(forKey: key)
                }
            }
        }
        return !dark || screen.external || screen.virtualOnline
    }
}

// DisplayServices is private and optional. Never fall back to a global sleep command.
private enum Backlight {
    typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    typealias Set = @convention(c) (UInt32, Float) -> Int32
    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let get = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }
        .map { unsafeBitCast($0, to: Get.self) }
    private static let set = handle.flatMap { dlsym($0, "DisplayServicesSetBrightness") }
        .map { unsafeBitCast($0, to: Set.self) }

    static func read(_ id: CGDirectDisplayID) -> Float? {
        var value: Float = 0
        guard CGDisplayIsBuiltin(id) == 1, get?(id, &value) == 0 else { return nil }
        return value
    }

    static func write(_ id: CGDirectDisplayID, _ value: Float) -> Bool {
        CGDisplayIsBuiltin(id) == 1 && CGDisplayIsOnline(id) == 1 && set?(id, value) == 0
    }
}
