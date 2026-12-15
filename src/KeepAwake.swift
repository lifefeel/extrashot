import Foundation
import IOKit.pwr_mgt

/// How awake Extra Shot keeps the Mac.
enum AwakeLevel: Int {
    /// The Mac sleeps as usual.
    case off = 0
    /// No idle sleep while the lid is open (a power assertion, no password needed).
    case awake = 1
    /// No sleep at all, even with the lid closed (`pmset disablesleep`, needs sudo).
    case lidClosed = 2
}

/// Keeps the Mac and its display from sleeping when idle, like `caffeinate -di`: one
/// assertion for the display and one for the system, so the Mac stays awake even if
/// the display is put to sleep some other way (hot corner, locking the screen).
/// macOS drops the assertion by itself when the app quits or crashes, so unlike
/// `pmset disablesleep` it can never be left behind. It does not stop sleep when
/// the lid is closed.
final class KeepAwake {
    private var assertionIDs: [IOPMAssertionID] = []
    var isActive: Bool { !assertionIDs.isEmpty }

    /// Returns false if macOS refused an assertion.
    @discardableResult
    func activate() -> Bool {
        guard !isActive else { return true }
        for type in [kIOPMAssertionTypePreventUserIdleDisplaySleep, kIOPMAssertionTypePreventUserIdleSystemSleep] {
            var id: IOPMAssertionID = 0
            guard IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                              "Extra Shot: Keep Awake" as CFString, &id) == kIOReturnSuccess else {
                deactivate()
                return false
            }
            assertionIDs.append(id)
        }
        return true
    }

    func deactivate() {
        assertionIDs.forEach { IOPMAssertionRelease($0) }
        assertionIDs = []
    }
}
