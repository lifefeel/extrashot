import Foundation
import IOKit.pwr_mgt

/// How awake ExtraShot keeps the Mac.
enum AwakeLevel: Int {
    /// The Mac sleeps as usual.
    case off = 0
    /// No idle sleep while the lid is open (a power assertion, no password needed).
    case awake = 1
    /// No sleep at all, even with the lid closed (`pmset disablesleep`, needs sudo).
    case lidClosed = 2
}

/// Both modes prevent idle display sleep. A deliberate lock can still turn the
/// screen off. Only the open-lid mode needs a separate idle system assertion.
final class KeepAwake {
    private var displayID: IOPMAssertionID?
    private var systemID: IOPMAssertionID?

    // A display-only assertion must never turn a cleared pmset flag into .awake.
    var preventsIdleSystemSleep: Bool { systemID != nil }
    var keepsDisplayAwake: Bool { displayID != nil }

    private func acquire(_ type: String) -> IOPMAssertionID? {
        var id: IOPMAssertionID = 0
        guard IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                          "ExtraShot: Keep Awake" as CFString, &id) == kIOReturnSuccess
        else { return nil }
        return id
    }

    @discardableResult
    func activate() -> Bool {
        if systemID == nil { systemID = acquire(kIOPMAssertionTypePreventUserIdleSystemSleep) }
        guard systemID != nil else { return false }
        if displayID == nil { displayID = acquire(kIOPMAssertionTypePreventUserIdleDisplaySleep) }
        guard displayID != nil else {
            deactivate()
            return false
        }
        return true
    }

    /// Call after pmset succeeds. Keep the display assertion across mode changes.
    @discardableResult
    func activateForLidClosed() -> Bool {
        if displayID == nil { displayID = acquire(kIOPMAssertionTypePreventUserIdleDisplaySleep) }
        if let systemID { IOPMAssertionRelease(systemID) }
        systemID = nil
        return keepsDisplayAwake
    }

    func deactivate() {
        if let displayID { IOPMAssertionRelease(displayID) }
        if let systemID { IOPMAssertionRelease(systemID) }
        displayID = nil
        systemID = nil
    }

    deinit { deactivate() }
}
