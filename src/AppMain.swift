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
    private var pluggedInMenuItem: NSMenuItem!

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

        powerMonitor = PowerMonitor { [weak self] in self?.requestPowerGuardCheck() }
        requestPowerGuardCheck()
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

        guard let (title, message) = outcome, !isGuardAlertShown else { return }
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
        if lidClosed && !PowerGuard.hasExternalDisplay {
            PowerGuard.sleepNow()
        }
        // pmset sleepnow returns at once, so the alert usually opens just before sleep
        // and is there on wake.
        return ("Sleep re-enabled", "\(reason.message) Sleep was re-enabled to protect your Mac.")
    }

    /// Installs the boot-time reset (see BootReset) if it is missing or outdated.
    private func ensureBootReset() {
        guard !BootReset.isInstalled, let password = KeychainHelper.load() else { return }
        if case .failed(let error) = BootReset.install(password: password), !didReportBootResetFailure {
            didReportBootResetFailure = true
            showError("Could not install the boot-time sleep reset. If your Mac shuts down while sleep is disabled, it will stay awake after restarting.\n\n\(error)")
        }
    }

    /// Sleep disabled at launch means no running SteamPack owns the setting:
    /// it was left behind by a crash, a forced quit, or another tool.
    private func offerToRestoreLeftoverSetting() {
        // If the power guard applies, it re-enables sleep right after launch and says why.
        guard sleepToggle.isDisableSleep, PowerGuard.currentReason() == nil else { return }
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
                if case .overheated = reason {} else {
                    message += " You can change this under Battery Guard."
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

        // Battery Guard submenu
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
        guardSubmenu.addItem(NSMenuItem.separator())
        pluggedInMenuItem = NSMenuItem(title: "Only While Plugged In", action: #selector(toggleOnlyWhilePluggedIn), keyEquivalent: "")
        pluggedInMenuItem.target = self
        guardSubmenu.addItem(pluggedInMenuItem)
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
        statusMenuItem.title = statusText()
        toggleMenuItem.title = toggleText()
        loginItemMenuItem.title = loginItemText()
        for item in batteryGuardItems {
            item.state = item.tag == PowerGuard.batteryThreshold ? .on : .off
        }
        pluggedInMenuItem.state = PowerGuard.onlyWhilePluggedIn ? .on : .off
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
        return sleepToggle.isDisableSleep ? "Sleep Disabled" : "Sleep Enabled"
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

        // If sleep is currently enabled, disable it first
        if !sleepToggle.isDisableSleep && !setSleepDisabled(true) {
            return
        }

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
        if setSleepDisabled(!sleepToggle.isDisableSleep) {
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
