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

/// Only the open-lid mode needs a separate idle system assertion.
final class KeepAwake {
    private var displayID: IOPMAssertionID?
    private var systemID: IOPMAssertionID?

    private let lid: LidDisplay
    private var monitoringLid = false
    private var timer: Timer?

    init(lid: LidDisplay = LidDisplay()) {
        self.lid = lid
        if lid.needsRestore { stopMonitoring() }
    }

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
        stopMonitoring()
        guard displayID != nil else {
            deactivate()
            return false
        }
        return true
    }

    /// pmset keeps the system running independently of the display assertion.
    @discardableResult
    func activateForLidClosed() -> Bool {
        if let systemID { IOPMAssertionRelease(systemID) }
        systemID = nil
        monitoringLid = true
        scheduleRefresh()
        return refreshDisplay()
    }

    // Sample in common modes so opening the menu cannot delay restoration.
    private func scheduleRefresh() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.refreshDisplay()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @discardableResult
    func refreshDisplay() -> Bool {
        guard monitoringLid else {
            if lid.needsRestore { _ = lid.update(enabled: false) }
            if !lid.needsRestore {
                timer?.invalidate()
                timer = nil
            }
            return true
        }
        if lid.update(enabled: true) ?? true {
            if displayID == nil { displayID = acquire(kIOPMAssertionTypePreventUserIdleDisplaySleep) }
            return keepsDisplayAwake
        }
        if let displayID { IOPMAssertionRelease(displayID) }
        displayID = nil
        return true
    }

    private func stopMonitoring() {
        monitoringLid = false
        lid.restore()
        refreshDisplay()
        if lid.needsRestore { scheduleRefresh() }
    }

    func deactivate() {
        stopMonitoring()
        if let displayID { IOPMAssertionRelease(displayID) }
        if let systemID { IOPMAssertionRelease(systemID) }
        displayID = nil
        systemID = nil
    }

    deinit {
        deactivate()
        timer?.invalidate()
    }
}
