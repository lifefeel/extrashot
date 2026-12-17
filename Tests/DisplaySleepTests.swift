import Foundation

/// Local integration test. Only process-scoped assertions are changed.
@main
enum DisplaySleepTests {
    static func verify(_ mode: AwakeLevel, displayExpected: Bool = true, file: StaticString = #file, line: UInt = #line) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g", "assertions"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try! process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        precondition(process.terminationStatus == 0)
        let pid = "pid \(ProcessInfo.processInfo.processIdentifier)("
        let rows = String(decoding: data, as: UTF8.self).split(separator: "\n")
            .filter { $0.contains(pid) && $0.contains("ExtraShot: Keep Awake") }
        let display = rows.filter { $0.contains("PreventUserIdleDisplaySleep") }.count
        let system = rows.filter { $0.contains("PreventUserIdleSystemSleep") }.count
        print("\(mode) — display \(display), system \(system)")
        precondition(display == (mode == .off || !displayExpected ? 0 : 1), file: file, line: line)
        precondition(system == (mode == .awake ? 1 : 0), file: file, line: line)
    }

    static func main() {
        typealias State = LidDisplay.State
        let suite = "ExtraShotTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let open = State(closed: false, external: false, panel: 1)
        let closed = State(closed: true, external: false, panel: 1)
        var screen: State? = open
        var brightness: Float = 0.65
        var writes: [Float] = []
        var fail = false
        let lid = LidDisplay(configure: { _, _ in false }, state: { screen }, read: { id in
            precondition(id == 1)
            return brightness
        }, write: { id, value in
            precondition(id == 1)
            guard !fail else { return false }
            brightness = value
            writes.append(value)
            return true
        }, defaults: defaults)
        let awake = KeepAwake(lid: lid)
        defer { awake.deactivate() }
        verify(.off)
        precondition(awake.activateForLidClosed())
        precondition(awake.activateForLidClosed())
        verify(.lidClosed)
        precondition(!awake.preventsIdleSystemSleep && awake.keepsDisplayAwake)
        precondition(awake.activate())
        verify(.awake)
        precondition(awake.activateForLidClosed())
        verify(.lidClosed)
        screen = closed
        awake.refreshDisplay()
        awake.refreshDisplay()
        verify(.lidClosed, displayExpected: false)
        precondition(writes == [0])
        screen = State(closed: true, external: true, panel: nil)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.3))
        verify(.lidClosed)
        screen = nil
        awake.refreshDisplay()
        precondition(writes == [0])
        screen = open
        fail = true
        awake.refreshDisplay()
        precondition(lid.needsRestore)
        fail = false
        awake.refreshDisplay()
        precondition(writes == [0, 0.65] && !lid.needsRestore)
        verify(.lidClosed)

        screen = State(closed: true, external: true, panel: 1)
        awake.refreshDisplay()
        verify(.lidClosed)
        precondition(brightness == 0)
        precondition(awake.activate())
        verify(.awake)
        precondition(brightness == 0.65)
        precondition(awake.activateForLidClosed())
        brightness = 0.4
        screen = open
        awake.refreshDisplay()
        precondition(brightness == 0.4 && !lid.needsRestore)

        screen = closed
        fail = true
        awake.refreshDisplay()
        precondition(!lid.needsRestore && brightness == 0.4)
        fail = false
        awake.refreshDisplay()
        precondition(brightness == 0)
        awake.deactivate()
        awake.deactivate()
        precondition(brightness == 0.4 && !lid.needsRestore)

        // Simulate a restart before the previous brightness could be restored.
        _ = lid.update(enabled: true)
        screen = open
        let restarted = KeepAwake(lid: lid)
        precondition(brightness == 0.4 && !lid.needsRestore)
        restarted.deactivate()
        // Never create a physical or virtual display in automated tests.
        var attempts = 0
        weak var owned: NSObject?
        var allowCreation = true
        var virtual = lid
        virtual.create = { width, height in
            precondition(width == 1728 && height == 1117)
            attempts += 1
            guard allowCreation else { return nil }
            let display = NSObject()
            owned = display
            return display
        }
        let controller = KeepAwake(lid: virtual)
        let laptop = State(closed: true, external: false, panel: 1,
                           size: CGSize(width: 1728, height: 1117))
        let remote = State(closed: true, external: false, panel: nil, virtualOnline: true)
        let originalWrites = writes
        screen = laptop
        precondition(controller.activateForLidClosed())
        precondition(owned != nil && attempts == 1)
        screen = remote
        controller.refreshDisplay()
        controller.refreshDisplay()
        verify(.lidClosed)
        precondition(owned != nil && writes == originalWrites && attempts == 1)
        screen = open
        controller.refreshDisplay()
        precondition(owned == nil && brightness == 0.4)
        screen = laptop
        controller.refreshDisplay()
        precondition(owned != nil && attempts == 2)
        screen = State(closed: true, external: true, panel: nil, virtualOnline: true)
        controller.refreshDisplay()
        controller.refreshDisplay()
        precondition(owned == nil && attempts == 2)
        screen = laptop
        controller.refreshDisplay()
        precondition(owned != nil)
        screen = nil
        controller.deactivate()
        precondition(owned == nil && writes == originalWrites)
        screen = laptop
        allowCreation = false
        precondition(controller.activateForLidClosed())
        controller.refreshDisplay()
        precondition(attempts == 4 && brightness == 0)
        controller.deactivate()
        precondition(brightness == 0.4)
        allowCreation = true
        var changes: [Bool] = []
        var restoreFails = false
        var connected = virtual
        connected.configure = { id, enabled in
            precondition(id == 1)
            changes.append(enabled)
            return !enabled || !restoreFails
        }
        let live = KeepAwake(lid: connected)
        screen = laptop
        let before = writes
        precondition(live.activateForLidClosed())
        screen = State(closed: true, external: false, panel: 1, virtualOnline: true)
        live.refreshDisplay()
        live.refreshDisplay()
        precondition(changes == [false] && writes == before && connected.needsRestore)
        screen = remote
        live.refreshDisplay()
        verify(.lidClosed)
        screen = open
        restoreFails = true
        live.refreshDisplay()
        precondition(owned != nil && connected.needsRestore)
        restoreFails = false
        live.refreshDisplay()
        precondition(owned == nil && !connected.needsRestore && changes == [false, true, true])
        screen = State(closed: true, external: true, panel: 1)
        live.refreshDisplay()
        precondition(owned == nil && changes.last == false)
        screen = nil
        live.deactivate()
        precondition(changes.last == true && !connected.needsRestore && writes == before)
        print("Virtual display lifecycle, panel disable/restore and fallback passed")
        print("Host display state:", LidDisplay.State.current() as Any)
        verify(.off)
    }
}
