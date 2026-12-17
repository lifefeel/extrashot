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
        let lid = LidDisplay(state: { screen }, read: { id in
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
        print("Host display state:", LidDisplay.State.current() as Any)
        verify(.off)
    }
}
