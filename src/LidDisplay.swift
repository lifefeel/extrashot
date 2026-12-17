import CoreGraphics
import Foundation

/// Leave the desktop layout and external displays entirely under macOS control.
struct LidDisplay {
    struct State {
        let closed: Bool
        let external: Bool
        let panel: CGDirectDisplayID?

        static func current() -> State? {
            guard let closed = PowerGuard.lidClosedState else { return nil }
            var count: UInt32 = 0
            var ids = [CGDirectDisplayID](repeating: 0, count: 32)
            // Include mirrors and sleeping externals when deciding whether to keep the assertion.
            guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success,
                  count < ids.count else { return nil }
            let online = ids.prefix(Int(count))
            return State(closed: closed, external: online.contains { CGDisplayIsBuiltin($0) == 0 },
                         panel: online.first { CGDisplayIsBuiltin($0) != 0 &&
                             CGDisplayIsActive($0) != 0 && CGDisplayIsAsleep($0) == 0 })
        }
    }

    var state: () -> State? = State.current
    var read: (CGDirectDisplayID) -> Float? = Backlight.read
    var write: (CGDirectDisplayID, Float) -> Bool = Backlight.write
    var defaults: UserDefaults = .standard

    // A MacBook has one built-in panel. Its numeric display ID may change on reconnect.
    private let key = "ExtraShotSavedPanelBrightness"
    var needsRestore: Bool { defaults.object(forKey: key) != nil }

    /// Returns whether to hold the process-wide idle display assertion.
    func update(enabled: Bool) -> Bool? {
        guard let screen = state() else { return nil }
        let dark = enabled && screen.closed
        if let id = screen.panel, dark || needsRestore,
           let current = read(id), (0...1).contains(current) {
            if dark && current > 0 {
                // Persist before writing so a restart can recover a dark panel.
                let saved = needsRestore
                if !saved { defaults.set(current, forKey: key) }
                if !write(id, 0) && !saved { defaults.removeObject(forKey: key) }
            } else if !dark && needsRestore {
                // Respect a manual or macOS brightness change on reopen.
                if current > 0 || write(id, defaults.float(forKey: key)) {
                    defaults.removeObject(forKey: key)
                }
            }
        }
        return !dark || screen.external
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
        guard CGDisplayIsBuiltin(id) != 0, get?(id, &value) == 0 else { return nil }
        return value
    }

    static func write(_ id: CGDirectDisplayID, _ value: Float) -> Bool {
        CGDisplayIsBuiltin(id) != 0 && CGDisplayIsOnline(id) != 0 && set?(id, value) == 0
    }
}
