import Foundation

/// Local integration test. Only process-scoped assertions are changed.
@main
enum DisplaySleepTests {
    static func verify(_ mode: AwakeLevel, file: StaticString = #file, line: UInt = #line) {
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
        precondition(display == (mode == .off ? 0 : 1), file: file, line: line)
        precondition(system == (mode == .awake ? 1 : 0), file: file, line: line)
    }

    static func main() {
        let awake = KeepAwake()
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
        awake.deactivate()
        awake.deactivate()
        verify(.off)
    }
}
