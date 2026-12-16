import Cocoa
import ServiceManagement

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    private var controlPanel: ControlPanel?
    private var panelShortcut: PanelShortcut?
    let sleepToggle = SleepToggle()
    let keepAwake = KeepAwake()

    // Menu items that need updating
    private var statusMenuItem: NSMenuItem!
    private var turnOffMenuItem: NSMenuItem!
    private var keepAwakeMenuItem: NSMenuItem!
    private var lidClosedMenuItem: NSMenuItem!
    private var scheduledMenuItem: NSMenuItem!
    private var loginItemMenuItem: NSMenuItem!
    private var batteryGuardItems: [NSMenuItem] = []
    private var plugInLevelItems: [NSMenuItem] = []
    private var plugInHeaderItem: NSMenuItem!
    private var unplugMenuItem: NSMenuItem!

    /// The current level. pmset is the truth for .lidClosed: it may also be set by
    /// a crashed ExtraShot or another tool.
    private var level: AwakeLevel {
        AwakePolicy.level(status: sleepToggle.status, assertionActive: keepAwake.preventsIdleSystemSleep)
    }

    /// Who turned the current level on, shown in the status line. nil when unknown (left over, another tool).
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
    // Set while the user's own change (a menu choice, the timer ending) waits on sudo: a guard
    // pass in between would act on the old level, and could turn Keep Awake back on.
    private var userChangeDepth = 0
    private var isUserChangingLevel: Bool { userChangeDepth > 0 }

    // Scheduled sleep timer
    private var sleepTimer: Timer?
    private var timerEndDate: Date?
    private var countdownTimer: Timer?

    // Set by Quit in the menu, which has already restored sleep or been told to quit anyway.
    private var didRestoreSleepForQuit = false

    // Set once quitting starts. The sudo calls made while quitting run the run loop, so
    // timers and power events must not turn sleep off again or open a dialog meanwhile.
    private var isQuitting = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        PowerGuard.registerDefaults()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        setupMenu()
        panelShortcut = PanelShortcut { [weak self] in self?.showControls() }
        updateIcon()

        // A missing reset may be intentional. Install only when enabling lid-closed mode.
        offerToRestoreLeftoverSetting()

        powerMonitor = PowerMonitor { [weak self] in self?.powerChanged() }
        powerChanged()  // starting on the adapter counts as connecting it
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showControls()
        return false
    }

    private func showControls() {
        guard !isQuitting, let menu = statusItem?.menu else { return }
        if let modal = NSApp.modalWindow {
            NSApp.activate(ignoringOtherApps: true)
            modal.makeKeyAndOrderFront(nil)
            return
        }
        menu.cancelTracking()
        sleepToggle.refresh()
        updateMenu()
        if controlPanel == nil {
            controlPanel = ControlPanel(menu: menu, shortcutAvailable: panelShortcut != nil)
        }
        controlPanel?.updateStatus(statusText())
        controlPanel?.present()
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
        guard !isQuitting else { return }
        let onAdapter = !PowerGuard.currentStatus().onBattery
        if adapterTracker.settle(onAdapter: onAdapter) {
            isPlugInPending = true
            requestPowerGuardCheck()
        } else if !onAdapter && disabledBy == .adapter && !isEnforcing {
            // The adapter that turned it on is gone. A lid-closed level stays ExtraShot's, so
            // a later guard pass still steps it down. During a guard pass, leave it to that pass.
            disabledBy = level == .lidClosed ? .user : nil
            updateMenu()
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

    /// Lowers the level when the battery is low, the adapter is unplugged (if the user
    /// asked for that) or the Mac is overheating (see restoreSleepIfNeeded). With the lid
    /// closed and no external display it also puts the Mac to sleep at once, since a closed
    /// Mac does not go to sleep just because sleep is allowed again.
    private func enforcePowerGuard() {
        guard !isQuitting else { return }
        if isEnforcing || isUserChangingLevel {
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
            NSLog("ExtraShot: alert not shown, another one is open: %@", message)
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
            plugInError = applyPlugInLevel()
        }
        if let outcome = restoreSleepIfNeeded() {
            return outcome
        }
        return plugInError.map { (nil, $0) }
    }

    /// Raises the level to the one chosen under Power Adapter, because the adapter was
    /// connected. It never lowers the level and never asks for the password: that would
    /// open a dialog out of nowhere, maybe with nobody looking. It does nothing after the
    /// user turned ExtraShot off (see PowerGuard.adapterPausedByUser). Returns an error
    /// message if it failed.
    private func applyPlugInLevel() -> String? {
        let target = PowerGuard.plugInLevel
        guard PowerGuard.hasBattery,
              AwakePolicy.shouldRaise(current: level, target: target, reading: sleepToggle.status.reading,
                                      paused: PowerGuard.adapterPausedByUser),
              PowerGuard.allows(target) else { return nil }
        if target == .awake {
            guard keepAwake.activate() else {
                return "The power adapter was connected, but macOS refused to keep your Mac awake."
            }
            adapterTookOver()
            return nil
        }
        let failure = "The power adapter was connected, but ExtraShot could not disable sleep"
        guard let password = KeychainHelper.load() else {
            return "\(failure): no password is saved. Use Change Password, then choose Keep Awake With Lid Closed from the menu."
        }
        if let error = bootResetError(password: password) { return error }
        switch sleepToggle.setDisableSleep(true, password: password) {
        case .success:
            let displayActive = keepAwake.activateForLidClosed()
            adapterTookOver()
            return displayActive ? nil : displayWarning
        case .wrongPassword:
            return "\(failure): the saved password is incorrect. Use Change Password, then choose Keep Awake With Lid Closed from the menu."
        case .failed(let error):
            return "\(failure).\n\npmset failed: \(error)"
        }
    }

    /// The adapter now owns the level: a running timer would turn off what it just turned on.
    private func adapterTookOver() {
        disabledBy = .adapter
        cancelScheduledSleep()
    }

    /// Lowers the level to what a PowerGuard reason allows: an unplugged adapter steps Keep
    /// Awake With Lid Closed down to Keep Awake, low battery and overheating turn every
    /// level off. A lid-closed setting ExtraShot did not turn on (left over, another tool),
    /// or one left while the adapter is paused, is turned off instead of stepped down.
    /// Returns the alert to show.
    private func restoreSleepIfNeeded() -> (String?, String)? {
        guard let reason = PowerGuard.currentReason(),
              let target = AwakePolicy.guardTarget(current: level, limit: reason.highestAllowedLevel,
                                                   owned: disabledBy != nil,
                                                   paused: PowerGuard.adapterPausedByUser) else { return nil }
        let wasLidClosedLevel = sleepToggle.status.needsRestore
        let lidClosed = PowerGuard.isLidClosed
        let ownerBefore = disabledBy
        let mayStepDown = target == .awake

        if wasLidClosedLevel {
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
                return (nil, "\(reason.message)\n\nExtraShot could not re-enable sleep. Enable it from the menu, or your Mac may run until the battery is empty.")
            }
        }
        // Stepping down keeps the timer and who turned it on, except the adapter, now gone.
        // The sudo call above ran the run loop: re-check that nothing turned it off meanwhile.
        let stillWanted = mayStepDown && disabledBy != nil && !PowerGuard.adapterPausedByUser
        let keepsAwake = stillWanted && keepAwake.activate()
        let keepAwakeRefused = stillWanted && !keepsAwake
        if keepsAwake {
            if disabledBy == .adapter { disabledBy = nil }
        } else {
            keepAwake.deactivate()
            cancelScheduledSleep()
        }
        if case .unplugged = reason {
            // A loose plug may come back before the unplug settles: count that as connecting.
            adapterTracker.noteUnplugged()
            trackAdapter()  // it may already be back, plugged in during the sudo call
        }
        if wasLidClosedLevel && lidClosed && !PowerGuard.hasExternalDisplay {
            PowerGuard.sleepNow()
        }
        // pmset sleepnow returns at once, so the alert usually opens just before sleep
        // and is there on wake.
        if mayStepDown && !stillWanted {
            return nil  // the user turned it off meanwhile: no alert about their own change
        }
        if keepAwakeRefused {
            return (nil, "\(reason.message) ExtraShot switched to Keep Awake, but macOS refused to keep your Mac awake, so it sleeps as usual.")
        }
        // A level the adapter turned on simply follows it: unplugging is expected to lower
        // it, so the menu bar icon is enough.
        if case .unplugged = reason, ownerBefore == .adapter {
            return nil
        }
        if keepsAwake {
            return ("Switched to Keep Awake", "\(reason.message) Your Mac stays awake while the lid is open, and sleeps when you close it.")
        }
        return ("Sleep re-enabled", "\(reason.message) Sleep was re-enabled to protect your Mac.")
    }

    private func bootResetError(password: String) -> String? {
        if BootReset.isInstalled { return nil }
        if BootReset.exists { return "The boot reset file has unexpected contents. ExtraShot left it unchanged." }
        switch BootReset.install(password: password) {
        case .success:
            return BootReset.isInstalled ? nil : "Could not verify the boot reset service."
        case .wrongPassword:
            return "Could not install the boot reset service. Use Change Password and retry."
        case .failed(let error):
            return "Could not install the boot reset service.\n\n\(error)"
        }
    }

    private let displayWarning = "Lid-closed mode is on, but macOS could not prevent idle display sleep."

    private func keepDisplayAwakeWithLidClosed() {
        if !keepAwake.activateForLidClosed() { showError(displayWarning) }
    }

    /// Sleep disabled at launch means no running ExtraShot owns the setting:
    /// it was left behind by a crash, a forced quit, or another tool.
    private func offerToRestoreLeftoverSetting() {
        // If the power guard applies, it turns sleep back on right after launch and says why.
        guard sleepToggle.status.needsRestore, PowerGuard.allows(.lidClosed) else { return }
        // On the adapter with "When Plugged In: With Lid Closed", disabled is what the user wants.
        if PowerGuard.plugInLevel == .lidClosed && !PowerGuard.adapterPausedByUser
            && PowerGuard.hasBattery && !PowerGuard.currentStatus().onBattery {
            disabledBy = .adapter
            keepDisplayAwakeWithLidClosed()
            updateMenu()
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Sleep is still disabled"
        alert.informativeText = "System sleep was left disabled, by ExtraShot (if it did not quit normally) or by another tool. Your Mac will not sleep, even with the lid closed."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Enable Sleep")
        alert.addButton(withTitle: "Keep Disabled")
        if alert.runModal() == .alertFirstButtonReturn {
            setSleepDisabled(false)
        } else {
            keepDisplayAwakeWithLidClosed()
        }
        updateMenu()
    }

    /// Moves to `target`, asking for the password if .lidClosed needs it. Returns true on
    /// success; reports its own errors. Does not touch the timer or `disabledBy`.
    @discardableResult
    private func setLevel(_ target: AwakeLevel) -> Bool {
        if let reason = PowerGuard.currentReason(), target.rawValue > reason.highestAllowedLevel.rawValue {
            // The power guard would undo it at once, so explain instead.
            var title = "Could not keep your Mac awake"
            var message = "\(reason.message) Sleep stays enabled to protect your Mac."
            switch reason {
            case .lowBattery:
                message += " You can change this under Battery Guard."
            case .unplugged:
                title = "Could not keep your Mac awake with the lid closed"
                message = "\(reason.message) Keep Awake still works while the lid is open. You can change this under Power Adapter."
            case .overheated:
                break
            }
            showInfo(title: title, message: message)
            return false
        }
        switch target {
        case .off:
            keepAwake.deactivate()
            return !sleepToggle.status.needsRestore || setSleepDisabled(false)
        case .awake:
            guard keepAwake.activate() else {
                showError("macOS refused to keep your Mac awake.")
                return false
            }
            if sleepToggle.status.needsRestore && !setSleepDisabled(false) {
                keepAwake.activateForLidClosed()  // pmset still blocks system sleep
                return false
            }
            requestPowerGuardCheck()
            return true
        case .lidClosed:
            guard sleepToggle.status.needsRestore || setSleepDisabled(true) else { return false }
            keepDisplayAwakeWithLidClosed()
            return true
        }
    }

    /// Changes disablesleep with the Keychain password, asking for the password once
    /// if it is missing or wrong. Returns true on success. On failure it shows an error,
    /// unless reportErrors is false because the caller reports the failure itself.
    @discardableResult
    private func setSleepDisabled(_ disable: Bool, reportErrors: Bool = true) -> Bool {
        for attempt in 0..<2 {
            let canRetry = attempt == 0
            guard let password = KeychainHelper.load() else {
                if canRetry && promptPassword() { continue }
                return false
            }
            if disable, let error = bootResetError(password: password) {
                if reportErrors { showError(error) }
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

        // Shown only while awake, so there is a plain way back to normal sleep.
        turnOffMenuItem = NSMenuItem(title: "Turn Off", action: #selector(turnOff), keyEquivalent: "")
        turnOffMenuItem.target = self
        menu.addItem(turnOffMenuItem)

        keepAwakeMenuItem = NSMenuItem(title: "Keep Awake", action: #selector(toggleKeepAwake), keyEquivalent: "k")
        keepAwakeMenuItem.target = self
        menu.addItem(keepAwakeMenuItem)

        lidClosedMenuItem = NSMenuItem(title: "Keep Awake With Lid Closed", action: #selector(toggleLidClosed), keyEquivalent: "t")
        lidClosedMenuItem.target = self
        menu.addItem(lidClosedMenuItem)

        // Timer submenu: keeps the current level (Keep Awake if off) for a while
        scheduledMenuItem = NSMenuItem(title: "Keep Awake For", action: nil, keyEquivalent: "")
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
        plugInHeaderItem = NSMenuItem(title: "When Plugged In", action: nil, keyEquivalent: "")
        plugInHeaderItem.isEnabled = false
        adapterSubmenu.addItem(plugInHeaderItem)
        let hasBattery = PowerGuard.hasBattery
        for (title, plugInLevel) in [("Do Nothing", AwakeLevel.off), ("Keep Awake", .awake),
                                     ("Keep Awake With Lid Closed", .lidClosed)] {
            let item = NSMenuItem(title: title, action: #selector(setPlugInLevel(_:)), keyEquivalent: "")
            item.target = self
            item.tag = plugInLevel.rawValue
            item.indentationLevel = 1
            item.isEnabled = hasBattery
            adapterSubmenu.addItem(item)
            plugInLevelItems.append(item)
        }
        adapterSubmenu.addItem(NSMenuItem.separator())
        unplugMenuItem = NSMenuItem(title: "Enable Sleep When Unplugged", action: #selector(toggleOnlyWhilePluggedIn), keyEquivalent: "")
        unplugMenuItem.target = self
        adapterSubmenu.addItem(unplugMenuItem)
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

        loginItemMenuItem = NSMenuItem(title: "Start at Login", action: #selector(toggleLoginItem), keyEquivalent: "")
        loginItemMenuItem.target = self
        menu.addItem(loginItemMenuItem)

        let changePwItem = NSMenuItem(title: "Change Password", action: #selector(changePassword), keyEquivalent: "")
        changePwItem.target = self
        menu.addItem(changePwItem)

        let recovery = NSMenuItem(title: "Recovery & Privacy", action: nil, keyEquivalent: "")
        let controls = NSMenu()
        for (title, action) in [("Restore System Sleep…", #selector(restoreSystemSleep)),
                                ("Forget Saved Password…", #selector(forgetPassword)),
                                ("Remove Boot Reset Service…", #selector(removeBootReset))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            controls.addItem(item)
        }
        recovery.submenu = controls
        menu.addItem(recovery)

        let quitItem = NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        menu.delegate = self
        statusItem.menu = menu
    }

    /// Shows the current state: pmset may have been changed by another tool.
    func menuWillOpen(_ menu: NSMenu) {
        sleepToggle.refresh()
        updateMenu()
    }

    private func updateIcon() {
        if controlPanel?.isVisible == true { controlPanel?.updateStatus(statusText()) }
        statusItem.button?.image = MenuBarIcon.image(for: level)
        if sleepToggle.status.reading == .unknown {
            statusItem.button?.title = " ?"
            return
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
        if level == .off {
            // Another tool may have restored sleep while we held only the display assertion.
            keepAwake.deactivate()
            disabledBy = nil
        }
        statusMenuItem.title = statusText()
        turnOffMenuItem.isHidden = level == .off
        keepAwakeMenuItem.state = level == .awake ? .on : .off
        lidClosedMenuItem.state = sleepToggle.status.reading == .unknown ? .mixed : (level == .lidClosed ? .on : .off)
        loginItemMenuItem.state = isLoginItemEnabled ? .on : .off
        for item in batteryGuardItems {
            item.state = item.tag == PowerGuard.batteryThreshold ? .on : .off
        }
        for item in plugInLevelItems {
            item.state = item.tag == PowerGuard.plugInLevel.rawValue ? .on : .off
        }
        // Says why plugging in does nothing after the user turned ExtraShot off.
        let isPaused = PowerGuard.adapterPausedByUser && PowerGuard.plugInLevel != .off
        plugInHeaderItem.title = isPaused ? "When Plugged In (Paused)" : "When Plugged In"
        unplugMenuItem.state = PowerGuard.onlyWhilePluggedIn ? .on : .off
        // Without a battery it does nothing, but a check left from before must still be removable.
        unplugMenuItem.isEnabled = PowerGuard.hasBattery || PowerGuard.onlyWhilePluggedIn
        updateAwakeActivity()
        updateIcon()
        if controlPanel?.isVisible == true { controlPanel?.refresh() }
    }

    private func updateAwakeActivity() {
        let isAwake = level != .off
        if isAwake && awakeActivity == nil {
            awakeActivity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep,
                reason: "Watching battery and temperature while keeping the Mac awake")
        } else if !isAwake, let activity = awakeActivity {
            ProcessInfo.processInfo.endActivity(activity)
            awakeActivity = nil
        }
    }

    @objc private func setBatteryThreshold(_ sender: NSMenuItem) {
        PowerGuard.batteryThreshold = sender.tag
        updateMenu()
        requestPowerGuardCheck()
    }

    @objc private func setPlugInLevel(_ sender: NSMenuItem) {
        let chosen = AwakeLevel(rawValue: sender.tag) ?? .off
        // It never asks for the password later, so get it now, while the user is here.
        if chosen == .lidClosed && KeychainHelper.load() == nil && !promptPassword() {
            updateMenu()
            return
        }
        PowerGuard.plugInLevel = chosen
        if PowerGuard.plugInLevel != .off {
            // Choosing a level here asks for it, so it also ends a pause from turning off.
            PowerGuard.adapterPausedByUser = false
            // Choosing a level while plugged in counts as connecting the adapter.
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
        if sleepToggle.status.reading == .unknown { return "Sleep Status Unknown" }
        if let endDate = timerEndDate {
            let remaining = max(0, endDate.timeIntervalSinceNow)
            let hours = Int(remaining) / 3600
            let minutes = (Int(remaining) % 3600) / 60
            if hours > 0 {
                return "\(levelText()) \u{00B7} Sleep in \(hours)h \(minutes)m"
            } else {
                return "\(levelText()) \u{00B7} Sleep in \(minutes)m"
            }
        }
        if disabledBy == .adapter {
            return "\(levelText()) \u{00B7} Power Adapter"
        }
        return levelText()
    }

    private func levelText() -> String {
        switch level {
        case .off: return "Sleep Enabled"
        case .awake: return "Awake"
        case .lidClosed: return "Awake \u{00B7} Lid Closed"
        }
    }

    private var isLoginItemEnabled: Bool {
        SMAppService.mainApp.status == .enabled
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
        guard canStartAwakeSession() else { return }
        let seconds = TimeInterval(sender.tag)
        settleAdapterQuietly()

        // Nothing on yet: keep the Mac awake (lid open) for the duration.
        if level == .off {
            guard setLevel(.awake) else { return }
        }
        disabledBy = .user
        PowerGuard.adapterPausedByUser = false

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
        guard !isQuitting else { return }
        if isEnforcing || isUserChangingLevel {
            // A guard pass or a menu choice is waiting on sudo: end the timer right after it.
            sleepTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
                self?.timerFired()
            }
            return
        }
        userChangeDepth += 1
        defer { userChangeFinished() }
        countdownTimer?.invalidate()
        countdownTimer = nil
        timerEndDate = nil
        // The user asked for it to end: plugging in must not turn it on again.
        PowerGuard.adapterPausedByUser = AwakePolicy.pauseAdapter(after: .off, onAdapter: isOnAdapter)

        sleepToggle.refresh()
        // Re-enable sleep. If this fails the Mac stays awake, so never fail silently.
        keepAwake.deactivate()
        if sleepToggle.status.needsRestore && !setSleepDisabled(false, reportErrors: false) {
            showError("The timer ended, but sleep could not be re-enabled. Use Turn Off to retry.")
        }
        updateMenu()
    }

    @objc private func turnOff() {
        chooseLevel(.off)
    }

    @objc private func toggleKeepAwake() {
        chooseLevel(level == .awake ? .off : .awake)
    }

    @objc private func toggleLidClosed() {
        chooseLevel(level == .lidClosed ? .off : .lidClosed)
    }

    private func canStartAwakeSession() -> Bool {
        guard sleepToggle.status.reading == .unknown else { return true }
        showError("Could not read sleep settings. Reopen the menu to retry.")
        return false
    }

    /// A level the user picked: it wins over a plug-in that has not settled yet and
    /// cancels the timer. Turning off while plugged in pauses the adapter; turning a level
    /// on resumes it.
    private func chooseLevel(_ target: AwakeLevel) {
        guard target == .off || canStartAwakeSession() else { return }
        settleAdapterQuietly()
        userChangeDepth += 1
        defer { userChangeFinished() }
        if setLevel(target) {
            disabledBy = target == .off ? nil : .user
            PowerGuard.adapterPausedByUser = AwakePolicy.pauseAdapter(after: target, onAdapter: isOnAdapter)
            cancelScheduledSleep()  // also refreshes the menu
        } else {
            updateMenu()
        }
    }

    /// Turning off only pauses the adapter while plugged in: off on battery is just the end
    /// of a trip, and plugging in later should still turn the chosen level on.
    private var isOnAdapter: Bool {
        !PowerGuard.currentStatus().onBattery
    }

    /// Runs the guard check that waited for the user's change, if one came in meanwhile.
    private func userChangeFinished() {
        userChangeDepth -= 1
        if needsRecheck && !isUserChangingLevel && !isEnforcing {
            needsRecheck = false
            requestPowerGuardCheck()
        }
    }

    private func confirmRecovery(_ title: String, message: String) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title + "?"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: title)
        return alert.runModal() == .alertSecondButtonReturn
    }

    /// Cleanup can also run after forgetting the password. Never save a one-time entry.
    private func runRecovery(_ operation: (String) -> SleepToggle.ToggleResult) -> Bool {
        var password = KeychainHelper.load()
        while true {
            guard let value = password ?? PasswordPrompt.show(
                message: "Enter your administrator password for this operation only. It will not be saved."
            ) else { return false }
            switch operation(value) {
            case .success: return true
            case .wrongPassword:
                if password == nil { showError("Incorrect password. Please try again.") }
                password = nil
            case .failed(let error):
                showError(error)
                return false
            }
        }
    }

    @objc private func restoreSystemSleep() {
        guard !isEnforcing, !isUserChangingLevel, !isQuitting else { return }
        userChangeDepth += 1
        defer {
            updateMenu()
            userChangeFinished()
        }
        guard confirmRecovery("Restore System Sleep", message:
            "Stop Keep Awake and its timer. If sleep is disabled or cannot be verified, ExtraShot will use sudo to allow system sleep, even if another app disabled it. Your Mac may then sleep.") else { return }
        sleepToggle.refresh()
        if !sleepToggle.status.allowsCleanup {
            guard runRecovery({ sleepToggle.setDisableSleep(false, password: $0) }) else { return }
        }
        chooseLevel(.off)
        sleepToggle.refresh()
        if !sleepToggle.status.allowsCleanup {
            showError("Could not confirm that system sleep is enabled. Reopen the menu to check.")
        }
    }

    @objc private func forgetPassword() { cleanUp(removeService: false) }
    @objc private func removeBootReset() { cleanUp(removeService: true) }

    private func cleanUp(removeService: Bool) {
        guard !isEnforcing, !isUserChangingLevel, !isQuitting else { return }
        userChangeDepth += 1
        defer {
            updateMenu()
            userChangeFinished()
        }
        if removeService && !BootReset.exists {
            showInfo(title: "No boot reset service", message: "The service file is already absent.")
            return
        }
        let title = removeService ? "Remove Boot Reset Service" : "Forget Saved Password"
        let message = removeService
            ? "Use sudo to remove ExtraShot’s system-wide startup reset. This affects all users. Using lid-closed mode again reinstalls it. Your saved password stays in Keychain."
            : "Delete only ExtraShot’s password from your login Keychain. Your Mac password and boot reset service will stay unchanged."
        let note = PowerGuard.plugInLevel == .lidClosed
            ? " Automatic lid-closed mode on power connection will be turned off." : ""
        guard confirmRecovery(title, message: message + note) else { return }
        sleepToggle.refresh()
        guard sleepToggle.status.allowsCleanup else {
            showError("Restore System Sleep first. ExtraShot must confirm that sleep is enabled before continuing.")
            return
        }
        if removeService {
            guard runRecovery(BootReset.remove) else { return }
        } else if !KeychainHelper.delete() {
            showError("Could not remove the saved password from Keychain.")
            return
        }
        PowerGuard.plugInLevel = AwakePolicy.afterCleanup(plugInLevel: PowerGuard.plugInLevel)
        showInfo(title: removeService ? "Boot reset service removed" : "No saved password",
                 message: removeService ? "The service will not run at the next boot." :
                    "ExtraShot will ask for a password next time you enable lid-closed mode.")
    }

    @objc private func changePassword() {
        promptPassword(message: "Enter new sudo password")
    }

    /// disablesleep outlives the app, so quitting re-enables sleep first.
    @objc private func quitApp() {
        isQuitting = true  // timers stay, in case the user cancels below
        sleepToggle.refresh()
        let status = sleepToggle.status
        let unverified = status.reading == .unknown && !status.needsRestore
        if unverified || (status.needsRestore && !setSleepDisabled(false, reportErrors: false)) {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = unverified ? "Sleep status unknown" : "Sleep could not be re-enabled"
            alert.informativeText = "If you quit now, your Mac may stay awake even with the lid closed."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Quit Anyway")
            guard alert.runModal() == .alertSecondButtonReturn else {
                isQuitting = false
                if let end = timerEndDate, end <= Date(), sleepTimer == nil {
                    timerFired()
                }
                updateMenu()
                return
            }
        }
        keepAwake.deactivate()
        stopBackgroundWork()
        didRestoreSleepForQuit = true
        NSApp.terminate(nil)
    }

    /// Every quit through AppKit ends here: Quit in the menu, but also logging out,
    /// restarting, shutting down, Activity Monitor's Quit and AppleScript, which skip
    /// `quitApp()`. Force quit, SIGTERM and crashes do not; the boot-time reset and the
    /// leftover check at the next launch cover those.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if !didRestoreSleepForQuit {
            restoreSleepWithoutAsking()
        }
        return .terminateNow
    }

    /// Stops timers and power monitoring so nothing turns sleep off again while quitting.
    private func stopBackgroundWork() {
        isQuitting = true
        sleepTimer?.invalidate()
        sleepTimer = nil
        countdownTimer?.invalidate()
        countdownTimer = nil
        adapterSettleTimer?.invalidate()
        adapterSettleTimer = nil
    }

    /// Re-enables sleep with the saved password and never shows anything: during logout or
    /// shutdown, a dialog would make macOS report that ExtraShot stopped it. The Keychain is
    /// read without interaction, since after an update it may want to ask for access. If this
    /// fails, sleep stays disabled until the next startup, when the boot-time reset runs.
    private func restoreSleepWithoutAsking() {
        stopBackgroundWork()
        keepAwake.deactivate()  // macOS would release it at exit anyway
        sleepToggle.refresh()
        guard sleepToggle.status.needsRestore else { return }
        SecKeychainSetUserInteractionAllowed(false)
        let password = KeychainHelper.load()
        SecKeychainSetUserInteractionAllowed(true)
        guard let password else {
            NSLog("ExtraShot: no saved password usable while quitting; sleep stays disabled")
            return
        }
        switch sleepToggle.setDisableSleep(false, password: password) {
        case .success:
            break
        case .wrongPassword:
            NSLog("ExtraShot: saved password was rejected while quitting; sleep stays disabled")
        case .failed(let message):
            NSLog("ExtraShot: pmset failed while quitting: \(message)")
        }
    }

    /// Asks for the sudo password until a correct one is entered or the user cancels.
    /// The password is checked with `sudo -v` before it is saved to the Keychain.
    /// Returns true when a verified password was saved.
    @discardableResult
    private func promptPassword(message: String = "Enter your sudo password") -> Bool {
        // Menu bar (accessory) apps are not frontmost, so the dialog would open behind other windows.
        NSApp.activate(ignoringOtherApps: true)
        var message = message
        let notice = "ExtraShot saves this administrator password in your login Keychain. Lid-closed mode uses sudo to change system sleep and install a reset service that runs at every boot. Keep Awake needs no password."
        while let pw = PasswordPrompt.show(message: message + "\n\n" + notice) {
            switch sleepToggle.verifyPassword(pw) {
            case .success:
                guard KeychainHelper.save(password: pw) else {
                    showError("Could not save the password in Keychain.")
                    return false
                }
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
        alert.addButton(withTitle: "OK")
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
