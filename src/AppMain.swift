import Cocoa
import ServiceManagement

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    let sleepToggle = SleepToggle()

    // Menu items that need updating
    private var statusMenuItem: NSMenuItem!
    private var toggleMenuItem: NSMenuItem!
    private var scheduledMenuItem: NSMenuItem!
    private var loginItemMenuItem: NSMenuItem!
    private var batteryGuardItems: [NSMenuItem] = []
    private var plugInMenuItem: NSMenuItem!
    private var unplugMenuItem: NSMenuItem!

    /// Who disabled sleep, shown in the status line. nil when unknown (left over, another tool).
    private enum DisabledBy { case user, adapter }
    private var disabledBy: DisabledBy?

    // Disable sleep when the power adapter is connected (see PowerGuard.AdapterTracker).
    private var adapterTracker = PowerGuard.AdapterTracker()
    private var adapterSettleTimer: Timer?
    private var isPlugInPending = false

    // Watches battery, power adapter and temperature while the app runs.
    private var powerMonitor: PowerMonitor?
    // Keeps App Nap from delaying power notifications and timers while sleep is disabled.
    private var awakeActivity: NSObjectProtocol?
    // Waiting on sudo/pmset and modal alerts keep the run loop running, so power events
    // can arrive in the middle of a guard run. These keep one run at a time and one alert.
    private var isEnforcing = false
    private var needsRecheck = false
    private var isCheckQueued = false
    private var isGuardAlertShown = false

    // Scheduled sleep timer
    private var sleepTimer: Timer?
    private var timerEndDate: Date?
    private var countdownTimer: Timer?

    // Show the boot-reset install error once per launch, not on every attempt.
    private var didReportBootResetFailure = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        PowerGuard.registerDefaults()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        setupMenu()
        updateIcon()

        if KeychainHelper.load() == nil {
            promptPassword()
        }
        ensureBootReset()
        offerToRestoreLeftoverSetting()

        powerMonitor = PowerMonitor { [weak self] in self?.powerChanged() }
        powerChanged()  // starting on the adapter counts as connecting it
    }

    private func powerChanged() {
        trackAdapter()
        requestPowerGuardCheck()
    }

    /// Waits until a change of the power adapter has held for a few seconds, so a loose
    /// plug counts once. Battery level events that do not change the adapter keep the wait.
    private func trackAdapter() {
        let onAdapter = !PowerGuard.currentStatus().onBattery
        guard adapterTracker.isUnsettled(onAdapter: onAdapter) else {
            adapterSettleTimer?.invalidate()
            adapterSettleTimer = nil
            return
        }
        guard adapterSettleTimer == nil else { return }
        let timer = Timer(timeInterval: PowerGuard.AdapterTracker.settleDelay, repeats: false) { [weak self] _ in
            self?.adapterSettled()
        }
        RunLoop.main.add(timer, forMode: .common)
        adapterSettleTimer = timer
    }

    /// The user just chose a sleep setting: a plug-in that has not settled yet must not undo it.
    private func settleAdapterQuietly() {
        adapterSettleTimer?.invalidate()
        adapterSettleTimer = nil
        _ = adapterTracker.settle(onAdapter: !PowerGuard.currentStatus().onBattery)
        isPlugInPending = false
    }

    private func adapterSettled() {
        adapterSettleTimer = nil
        let onAdapter = !PowerGuard.currentStatus().onBattery
        if adapterTracker.settle(onAdapter: onAdapter) {
            isPlugInPending = true
            requestPowerGuardCheck()
        }
    }

    /// Merges bursts of power events into one check, run outside menu tracking
    /// so no alert opens while the status menu is open.
    private func requestPowerGuardCheck() {
        guard !isCheckQueued else { return }
        isCheckQueued = true
        RunLoop.main.perform(inModes: [.default, .modalPanel]) { [weak self] in
            self?.isCheckQueued = false
            self?.enforcePowerGuard()
        }
    }

    /// Re-enables sleep when the battery is low, the adapter is unplugged (if the user
    /// asked for that) or the Mac is overheating. With the lid closed and no external
    /// display it also puts the Mac to sleep at once, since a closed Mac does not go to
    /// sleep just because sleep is allowed again.
    private func enforcePowerGuard() {
        if isEnforcing {
            needsRecheck = true
            return
        }
        isEnforcing = true
        let outcome = runPowerGuard()
        isEnforcing = false
        if needsRecheck {
            needsRecheck = false
            requestPowerGuardCheck()
        }
        updateMenu()

        guard let (title, message) = outcome else { return }
        guard !isGuardAlertShown else {
            NSLog("SteamPack: alert not shown, another one is open: %@", message)
            return
        }
        isGuardAlertShown = true
        if title == nil {
            showError(message)
        } else {
            showInfo(title: title!, message: message)
        }
        isGuardAlertShown = false
    }

    /// One guard pass without any alert. Returns the alert to show: a nil title means an error.
    private func runPowerGuard() -> (String?, String)? {
        sleepToggle.refresh()
        var plugInError: String?
        if isPlugInPending {
            isPlugInPending = false
            plugInError = disableSleepForAdapter()
        }
        if let outcome = restoreSleepIfNeeded() {
            return outcome
        }
        return plugInError.map { (nil, $0) }
    }

    /// Disables sleep because the power adapter was connected, if the user asked for that.
    /// It never asks for the password: that would open a dialog out of nowhere, maybe with
    /// nobody looking. Returns an error message if sleep could not be disabled.
    private func disableSleepForAdapter() -> String? {
        guard PowerGuard.disableOnPlugIn, PowerGuard.hasBattery,
              !sleepToggle.isDisableSleep, PowerGuard.currentReason() == nil else { return nil }
        let failure = "The power adapter was connected, but SteamPack could not disable sleep"
        guard let password = KeychainHelper.load() else {
            return "\(failure): no password is saved. Use Change Password, then disable sleep from the menu."
        }
        let bootResetError = installBootResetIfNeeded()  // no alert inside a guard pass
        switch sleepToggle.setDisableSleep(true, password: password) {
        case .success:
            disabledBy = .adapter
            return bootResetError
        case .wrongPassword:
            return joined("\(failure): the saved password is incorrect. Use Change Password, then disable sleep from the menu.", bootResetError)
        case .failed(let error):
            return joined("\(failure).\n\npmset failed: \(error)", bootResetError)
        }
    }

    private func joined(_ message: String, _ extra: String?) -> String {
        extra.map { "\(message)\n\n\($0)" } ?? message
    }

    /// Re-enables sleep if a PowerGuard reason applies. Returns the alert to show.
    private func restoreSleepIfNeeded() -> (String?, String)? {
        guard sleepToggle.isDisableSleep, let reason = PowerGuard.currentReason() else { return nil }
        let lidClosed = PowerGuard.isLidClosed

        // No password prompt while the lid is closed: nobody may be looking.
        var restored = false
        if let password = KeychainHelper.load(),
           case .success = sleepToggle.setDisableSleep(false, password: password) {
            restored = true
        } else if !lidClosed {
            restored = setSleepDisabled(false)  // asks for the password, reports its own errors
            if !restored { return nil }
        }
        guard restored else {
            return (nil, "\(reason.message)\n\nSteamPack could not re-enable sleep. Enable it from the menu, or your Mac may run until the battery is empty.")
        }

        cancelScheduledSleep()
        if case .unplugged = reason {
            // A loose plug may come back before the unplug settles: count that as connecting.
            adapterTracker.noteUnplugged()
            trackAdapter()  // it may already be back, plugged in during the sudo call
        }
        if lidClosed && !PowerGuard.hasExternalDisplay {
            PowerGuard.sleepNow()
        }
        // With both Power Adapter options on, sleep simply follows the adapter: unplugging
        // is expected to re-enable it, so the menu bar icon is enough.
        if case .unplugged = reason, PowerGuard.disableOnPlugIn {
            return nil
        }
        // pmset sleepnow returns at once, so the alert usually opens just before sleep
        // and is there on wake.
        return ("Sleep re-enabled", "\(reason.message) Sleep was re-enabled to protect your Mac.")
    }

    /// Installs the boot-time reset (see BootReset) if it is missing or outdated.
    private func ensureBootReset() {
        if let message = installBootResetIfNeeded() {
            showError(message)
        }
    }

    /// Like ensureBootReset, but returns the error to show instead of showing it.
    private func installBootResetIfNeeded() -> String? {
        guard !BootReset.isInstalled, let password = KeychainHelper.load() else { return nil }
        if case .failed(let error) = BootReset.install(password: password), !didReportBootResetFailure {
            didReportBootResetFailure = true
            return "Could not install the boot-time sleep reset. If your Mac shuts down while sleep is disabled, it will stay awake after restarting.\n\n\(error)"
        }
        return nil
    }

    /// Sleep disabled at launch means no running SteamPack owns the setting:
    /// it was left behind by a crash, a forced quit, or another tool.
    private func offerToRestoreLeftoverSetting() {
        // If the power guard applies, it re-enables sleep right after launch and says why.
        guard sleepToggle.isDisableSleep, PowerGuard.currentReason() == nil else { return }
        // On the adapter with "Disable Sleep When Plugged In", disabled is what the user wants.
        if PowerGuard.disableOnPlugIn && PowerGuard.hasBattery && !PowerGuard.currentStatus().onBattery {
            disabledBy = .adapter
            updateMenu()
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Sleep is still disabled"
        alert.informativeText = "System sleep was left disabled, by SteamPack (if it did not quit normally) or by another tool. Your Mac will not sleep, even with the lid closed."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Enable Sleep")
        alert.addButton(withTitle: "Keep Disabled")
        if alert.runModal() == .alertFirstButtonReturn {
            setSleepDisabled(false)
        }
        updateMenu()
    }

    /// Changes disablesleep with the Keychain password, asking for the password once
    /// if it is missing or wrong. Returns true on success. On failure it shows an error,
    /// unless reportErrors is false because the caller reports the failure itself.
    @discardableResult
    private func setSleepDisabled(_ disable: Bool, reportErrors: Bool = true) -> Bool {
        if disable {
            // The power guard would undo it at once, so explain instead.
            if let reason = PowerGuard.currentReason() {
                var message = "\(reason.message) Sleep stays enabled to protect your Mac."
                switch reason {
                case .lowBattery: message += " You can change this under Battery Guard."
                case .unplugged: message += " You can change this under Power Adapter."
                case .overheated: break
                }
                showInfo(title: "Sleep was not disabled", message: message)
                return false
            }
            ensureBootReset()
        }
        for attempt in 0..<2 {
            let canRetry = attempt == 0
            guard let password = KeychainHelper.load() else {
                if canRetry && promptPassword() { continue }
                return false
            }
            switch sleepToggle.setDisableSleep(disable, password: password) {
            case .success:
                if disable {
                    // A power event during the sudo call may have been missed: check once more.
                    requestPowerGuardCheck()
                }
                return true
            case .wrongPassword:
                KeychainHelper.delete()
                if canRetry && promptPassword(message: "Incorrect password. Please try again.") { continue }
                if !canRetry && reportErrors {
                    showError("Incorrect password. Sleep setting was not changed.")
                }
                return false
            case .failed(let message):
                if reportErrors {
                    showError("pmset failed: \(message)")
                }
                return false
            }
        }
        return false
    }

    private func setupMenu() {
        let menu = NSMenu()

        statusMenuItem = NSMenuItem(title: statusText(), action: nil, keyEquivalent: "")
        statusMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)

        menu.addItem(NSMenuItem.separator())

        toggleMenuItem = NSMenuItem(title: toggleText(), action: #selector(toggleSleep), keyEquivalent: "t")
        toggleMenuItem.target = self
        menu.addItem(toggleMenuItem)

        // Scheduled sleep submenu
        scheduledMenuItem = NSMenuItem(title: "Scheduled Sleep", action: nil, keyEquivalent: "")
        let scheduledSubmenu = NSMenu()
        let durations: [(String, TimeInterval)] = [
            ("10 Minutes", 10 * 60),
            ("30 Minutes", 30 * 60),
            ("1 Hour", 60 * 60),
            ("2 Hours", 2 * 60 * 60),
            ("4 Hours", 4 * 60 * 60),
        ]
        for (title, seconds) in durations {
            let item = NSMenuItem(title: title, action: #selector(scheduleSleep(_:)), keyEquivalent: "")
            item.target = self
            item.tag = Int(seconds)
            scheduledSubmenu.addItem(item)
        }
        scheduledSubmenu.addItem(NSMenuItem.separator())
        let cancelItem = NSMenuItem(title: "Cancel Timer", action: #selector(cancelScheduledSleep), keyEquivalent: "")
        cancelItem.target = self
        scheduledSubmenu.addItem(cancelItem)
        scheduledMenuItem.submenu = scheduledSubmenu
        menu.addItem(scheduledMenuItem)

        menu.addItem(NSMenuItem.separator())

        // Power Adapter submenu: what to do when the adapter is connected or disconnected
        let adapterMenuItem = NSMenuItem(title: "Power Adapter", action: nil, keyEquivalent: "")
        let adapterSubmenu = NSMenu()
        adapterSubmenu.autoenablesItems = false  // Macs without a battery get them greyed out
        plugInMenuItem = NSMenuItem(title: "Disable Sleep When Plugged In", action: #selector(toggleDisableOnPlugIn), keyEquivalent: "")
        plugInMenuItem.target = self
        adapterSubmenu.addItem(plugInMenuItem)
        unplugMenuItem = NSMenuItem(title: "Enable Sleep When Unplugged", action: #selector(toggleOnlyWhilePluggedIn), keyEquivalent: "")
        unplugMenuItem.target = self
        adapterSubmenu.addItem(unplugMenuItem)
        plugInMenuItem.isEnabled = PowerGuard.hasBattery
        adapterMenuItem.submenu = adapterSubmenu
        menu.addItem(adapterMenuItem)

        // Battery Guard submenu: battery level only
        let guardMenuItem = NSMenuItem(title: "Battery Guard", action: nil, keyEquivalent: "")
        let guardSubmenu = NSMenu()
        for threshold in [0] + PowerGuard.thresholdOptions {
            let title = threshold == 0 ? "Off" : "At \(threshold)% or Lower"
            let item = NSMenuItem(title: title, action: #selector(setBatteryThreshold(_:)), keyEquivalent: "")
            item.target = self
            item.tag = threshold
            guardSubmenu.addItem(item)
            batteryGuardItems.append(item)
        }
        guardMenuItem.submenu = guardSubmenu
        menu.addItem(guardMenuItem)

        menu.addItem(NSMenuItem.separator())

        loginItemMenuItem = NSMenuItem(title: loginItemText(), action: #selector(toggleLoginItem), keyEquivalent: "")
        loginItemMenuItem.target = self
        menu.addItem(loginItemMenuItem)

        let changePwItem = NSMenuItem(title: "Change Password", action: #selector(changePassword), keyEquivalent: "")
        changePwItem.target = self
        menu.addItem(changePwItem)

        let quitItem = NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func updateIcon() {
        let name: String
        if sleepTimer != nil {
            name = "hourglass.badge.eye"
        } else if sleepToggle.isDisableSleep {
            name = "eye.fill"
        } else {
            name = "eye.half.closed.fill"
        }
        if let image = NSImage(systemSymbolName: name, accessibilityDescription: "Sleep Toggle") {
            image.isTemplate = true
            statusItem.button?.image = image
        }

        // Show countdown next to icon
        if let endDate = timerEndDate {
            let remaining = max(0, Int(endDate.timeIntervalSinceNow))
            let hours = remaining / 3600
            let minutes = (remaining % 3600) / 60
            let seconds = remaining % 60
            if hours > 0 {
                statusItem.button?.title = String(format: " %d:%02d:%02d", hours, minutes, seconds)
            } else {
                statusItem.button?.title = String(format: " %02d:%02d", minutes, seconds)
            }
        } else {
            statusItem.button?.title = ""
        }
    }

    private func updateMenu() {
        if !sleepToggle.isDisableSleep {
            disabledBy = nil
        }
        statusMenuItem.title = statusText()
        toggleMenuItem.title = toggleText()
        loginItemMenuItem.title = loginItemText()
        for item in batteryGuardItems {
            item.state = item.tag == PowerGuard.batteryThreshold ? .on : .off
        }
        plugInMenuItem.state = PowerGuard.disableOnPlugIn ? .on : .off
        unplugMenuItem.state = PowerGuard.onlyWhilePluggedIn ? .on : .off
        // Without a battery it does nothing, but a check left from before must still be removable.
        unplugMenuItem.isEnabled = PowerGuard.hasBattery || PowerGuard.onlyWhilePluggedIn
        updateAwakeActivity()
        updateIcon()
    }

    private func updateAwakeActivity() {
        if sleepToggle.isDisableSleep && awakeActivity == nil {
            awakeActivity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep,
                reason: "Watching battery and temperature while sleep is disabled")
        } else if !sleepToggle.isDisableSleep, let activity = awakeActivity {
            ProcessInfo.processInfo.endActivity(activity)
            awakeActivity = nil
        }
    }

    @objc private func setBatteryThreshold(_ sender: NSMenuItem) {
        PowerGuard.batteryThreshold = sender.tag
        updateMenu()
        requestPowerGuardCheck()
    }

    @objc private func toggleDisableOnPlugIn() {
        PowerGuard.disableOnPlugIn.toggle()
        if PowerGuard.disableOnPlugIn {
            // Turning it on while plugged in counts as connecting the adapter.
            adapterTracker.reset()
            trackAdapter()
        }
        updateMenu()
    }

    @objc private func toggleOnlyWhilePluggedIn() {
        PowerGuard.onlyWhilePluggedIn.toggle()
        updateMenu()
        requestPowerGuardCheck()
    }

    private func statusText() -> String {
        if let endDate = timerEndDate {
            let remaining = max(0, endDate.timeIntervalSinceNow)
            let hours = Int(remaining) / 3600
            let minutes = (Int(remaining) % 3600) / 60
            if hours > 0 {
                return "Sleep in \(hours)h \(minutes)m"
            } else {
                return "Sleep in \(minutes)m"
            }
        }
        guard sleepToggle.isDisableSleep else { return "Sleep Enabled" }
        return disabledBy == .adapter ? "Sleep Disabled \u{00B7} Power Adapter" : "Sleep Disabled"
    }

    private func toggleText() -> String {
        sleepToggle.isDisableSleep ? "Enable Sleep" : "Disable Sleep"
    }

    private var isLoginItemEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    private func loginItemText() -> String {
        isLoginItemEnabled ? "✓ Start at Login" : "  Start at Login"
    }

    @objc private func toggleLoginItem() {
        do {
            if isLoginItemEnabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Login Item"
            alert.informativeText = "Failed to update login item: \(error.localizedDescription)"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
        updateMenu()
    }

    @objc private func scheduleSleep(_ sender: NSMenuItem) {
        let seconds = TimeInterval(sender.tag)
        settleAdapterQuietly()

        // If sleep is currently enabled, disable it first
        if !sleepToggle.isDisableSleep {
            guard setSleepDisabled(true) else { return }
        }
        disabledBy = .user

        // Cancel any existing timer
        sleepTimer?.invalidate()
        countdownTimer?.invalidate()

        // Set the end date and start timers
        timerEndDate = Date().addingTimeInterval(seconds)

        sleepTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.timerFired()
        }

        // Update the countdown display every second
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.updateIcon()
        }

        updateMenu()
    }

    @objc private func cancelScheduledSleep() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        countdownTimer?.invalidate()
        countdownTimer = nil
        timerEndDate = nil
        updateMenu()
    }

    private func timerFired() {
        sleepTimer = nil
        countdownTimer?.invalidate()
        countdownTimer = nil
        timerEndDate = nil

        // Re-enable sleep. If this fails the Mac stays awake, so never fail silently.
        if sleepToggle.isDisableSleep {
            reenableSleepAfterTimer()
        }
        sleepToggle.refresh()
        updateMenu()
    }

    private func reenableSleepAfterTimer() {
        let result: SleepToggle.ToggleResult
        if let password = KeychainHelper.load() {
            result = sleepToggle.toggle(password: password)
        } else {
            result = .wrongPassword
        }

        switch result {
        case .success:
            return
        case .wrongPassword:
            KeychainHelper.delete()
            let message = "The timer ended, but sleep could not be re-enabled. Enter your sudo password to re-enable sleep."
            if promptPassword(message: message), let password = KeychainHelper.load(),
               case .failed(let error) = sleepToggle.toggle(password: password) {
                showError("pmset failed: \(error)")
            }
        case .failed(let error):
            showError("The timer ended, but sleep could not be re-enabled.\n\npmset failed: \(error)")
        }
    }

    @objc private func toggleSleep() {
        settleAdapterQuietly()
        let disable = !sleepToggle.isDisableSleep
        if setSleepDisabled(disable) {
            disabledBy = disable ? .user : nil
            // Cancel any scheduled timer on manual toggle (also refreshes the menu)
            cancelScheduledSleep()
        }
    }

    @objc private func changePassword() {
        promptPassword(message: "Enter new sudo password")
    }

    /// disablesleep outlives the app, so quitting re-enables sleep first.
    @objc private func quitApp() {
        sleepToggle.refresh()
        if sleepToggle.isDisableSleep && !setSleepDisabled(false, reportErrors: false) {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Sleep could not be re-enabled"
            alert.informativeText = "If you quit now, your Mac will not sleep, even with the lid closed."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Quit Anyway")
            guard alert.runModal() == .alertSecondButtonReturn else {
                updateMenu()
                return
            }
        }
        NSApp.terminate(nil)
    }

    /// Asks for the sudo password until a correct one is entered or the user cancels.
    /// The password is checked with `sudo -v` before it is saved to the Keychain.
    /// Returns true when a verified password was saved.
    @discardableResult
    private func promptPassword(message: String = "Enter your sudo password") -> Bool {
        // Menu bar (accessory) apps are not frontmost, so the dialog would open behind other windows.
        NSApp.activate(ignoringOtherApps: true)
        var message = message
        while let pw = PasswordPrompt.show(message: message) {
            switch sleepToggle.verifyPassword(pw) {
            case .success:
                KeychainHelper.save(password: pw)
                ensureBootReset()
                return true
            case .wrongPassword:
                message = "Incorrect password. Please try again."
            case .failed(let error):
                showError("sudo failed: \(error)")
                return false
            }
        }
        return false
    }

    private func showInfo(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func showError(_ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Error"
        alert.informativeText = message
        alert.alertStyle = .critical
        alert.addButton(withTitle: "확인")
        alert.runModal()
    }
}

@main
enum Main {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
