import Foundation
import IOKit

class SleepToggle {
    private(set) var status = SleepStatus()

    init() {
        refresh()
    }

    func refresh() {
        status.record(currentStatus())
    }

    private func currentStatus() -> SleepStatus.Reading {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return .unknown
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0,
              let output = String(data: data, encoding: .utf8) else { return .unknown }
        return SleepStatus.parse(output, onMissing: Self.registryStatus)
    }

    private static func registryStatus() -> SleepStatus.Reading {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return .unknown }
        defer { IOObjectRelease(root) }
        guard let value = IORegistryEntryCreateCFProperty(root, "SleepDisabled" as CFString,
                                                         kCFAllocatorDefault, 0)?.takeRetainedValue(),
              CFGetTypeID(value) == CFBooleanGetTypeID(), let disabled = value as? Bool
        else { return .unknown }
        return disabled ? .disabled : .enabled
    }

    enum ToggleResult {
        case success
        case wrongPassword
        case failed(String)
    }

    func setDisableSleep(_ disable: Bool, password: String) -> ToggleResult {
        let result = SleepToggle.runSudo(["/usr/bin/pmset", "-a", "disablesleep", disable ? "1" : "0"],
                                         password: password)
        if case .success = result {
            status.record(disable ? .disabled : .enabled)
        }
        return result
    }

    /// Runs a command as root. sudo reads the password from stdin, so it never
    /// appears in any process's arguments (visible to `ps`).
    static func runSudo(_ command: [String], password: String) -> ToggleResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        process.arguments = ["-S", "-p", ""] + command

        let stdinPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = stderrPipe

        do {
            try process.run()
            stdinPipe.fileHandleForWriting.write(Data((password + "\n").utf8))
            try? stdinPipe.fileHandleForWriting.close()
            process.waitUntilExit()
        } catch {
            return .failed(error.localizedDescription)
        }

        if process.terminationStatus == 0 {
            return .success
        }
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrOutput = String(data: stderrData, encoding: .utf8) ?? ""
        if stderrOutput.lowercased().contains("incorrect password") ||
           stderrOutput.lowercased().contains("sorry") {
            return .wrongPassword
        }
        return .failed(stderrOutput)
    }

    /// Checks the password with `sudo -v` without running any command.
    /// The password is written to sudo's stdin, never passed as an argument.
    func verifyPassword(_ password: String) -> ToggleResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        process.arguments = ["-k", "-S", "-p", "", "-v"]

        let stdinPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = stderrPipe

        do {
            try process.run()
            stdinPipe.fileHandleForWriting.write(Data((password + "\n").utf8))
            try? stdinPipe.fileHandleForWriting.close()
            process.waitUntilExit()
        } catch {
            return .failed(error.localizedDescription)
        }

        if process.terminationStatus == 0 {
            return .success
        }
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrOutput = String(data: stderrData, encoding: .utf8) ?? ""
        if stderrOutput.lowercased().contains("incorrect password") ||
           stderrOutput.lowercased().contains("sorry") {
            return .wrongPassword
        }
        return .failed(stderrOutput)
    }
}
