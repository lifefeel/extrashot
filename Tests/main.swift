import Foundation

// Pure tests only. Never start AppKit, change pmset, or access the Keychain.
var checks = 0
func check(_ condition: Bool, line: UInt = #line) {
    if !condition { fatalError("Check failed at Tests/main.swift line \(line)") }
    checks += 1
}

check(SleepStatus.parse("System-wide power settings:\n SleepDisabled\t0\n sleep 1") == .enabled)
check(SleepStatus.parse("  disableSleep  1  \r\n") == .disabled)
for invalid in ["", "sleep 1", "SleepDisabled", "SleepDisabled 11", "SleepDisabled 0 extra",
                "SleepDisabledExtra 1", "SleepDisabled 0\ndisablesleep 1"] {
    check(SleepStatus.parse(invalid) == .unknown)
}

var status = SleepStatus()
check(status.reading == .unknown && !status.needsRestore)
status.record(.disabled)
status.record(.unknown)
check(status.reading == .unknown && status.needsRestore)
check(AwakePolicy.level(status: status, assertionActive: true) == .lidClosed)
status.record(.enabled)
check(!status.needsRestore)
check(AwakePolicy.level(status: status, assertionActive: true) == .awake)
status.record(.unknown)
check(!status.needsRestore)

var tracker = PowerGuard.AdapterTracker()
check(tracker.settle(onAdapter: true))
check(!tracker.settle(onAdapter: true))
tracker.noteUnplugged()
check(tracker.settle(onAdapter: true))
check(!tracker.settle(onAdapter: false))
check(tracker.settle(onAdapter: true))

// An equal or lower adapter preference must not take over a running timer.
check(AwakePolicy.shouldRaise(current: .awake, target: .lidClosed, reading: .enabled, paused: false))
check(!AwakePolicy.shouldRaise(current: .awake, target: .awake, reading: .enabled, paused: false))
check(!AwakePolicy.shouldRaise(current: .lidClosed, target: .awake, reading: .disabled, paused: false))
check(!AwakePolicy.shouldRaise(current: .off, target: .awake, reading: .enabled, paused: true))
check(!AwakePolicy.shouldRaise(current: .off, target: .lidClosed, reading: .unknown, paused: false))
check(AwakePolicy.pauseAdapter(after: .off, onAdapter: true))
check(!AwakePolicy.pauseAdapter(after: .off, onAdapter: false))
check(!AwakePolicy.pauseAdapter(after: .awake, onAdapter: true))

func limit(_ battery: Bool, _ percent: Int?, _ heat: ProcessInfo.ThermalState) -> AwakeLevel? {
    PowerGuard.reasonToRestore(status: .init(onBattery: battery, batteryPercent: percent),
                               threshold: 20, onlyWhilePluggedIn: true,
                               thermalState: heat)?.highestAllowedLevel
}
check(limit(true, 20, .nominal) == .off)
check(limit(true, 21, .nominal) == .awake)
check(limit(false, 10, .nominal) == nil)
check(limit(false, nil, .serious) == .off)
check(limit(true, 80, .critical) == .off)
check(AwakePolicy.guardTarget(current: .lidClosed, limit: .awake, owned: true, paused: false) == .awake)
check(AwakePolicy.guardTarget(current: .lidClosed, limit: .awake, owned: false, paused: false) == .off)
check(AwakePolicy.guardTarget(current: .lidClosed, limit: .awake, owned: true, paused: true) == .off)
check(AwakePolicy.guardTarget(current: .awake, limit: .awake, owned: true, paused: false) == nil)
check(AwakePolicy.guardTarget(current: .awake, limit: .off, owned: true, paused: false) == .off)
var cleanup = SleepStatus()
check(!cleanup.allowsCleanup)
cleanup.record(.enabled)
check(cleanup.allowsCleanup)
cleanup.record(.unknown)
check(!cleanup.allowsCleanup)
cleanup.record(.disabled)
check(!cleanup.allowsCleanup)
cleanup.record(.unknown)
check(!cleanup.allowsCleanup && cleanup.needsRestore)
check(AwakePolicy.afterCleanup(plugInLevel: .lidClosed) == .off)
check(AwakePolicy.afterCleanup(plugInLevel: .awake) == .awake)
check(AwakePolicy.afterCleanup(plugInLevel: .off) == .off)

print("Passed \(checks) checks")
