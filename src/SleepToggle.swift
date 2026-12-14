import Foundation

class SleepToggle {
    private(set) var isDisableSleep: Bool = false

    init() {
        refresh()
    }

    func refresh() {
        isDisableSleep = currentStatus()
    }

    func currentStatus() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return false
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8) else { return false }

        for line in output.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("sleepdisabled") ||
               trimmed.lowercased().hasPrefix("disablesleep") {
                return trimmed.hasSuffix("1")
            }
        }
        return false
    }

    enum ToggleResult {
        case success
        case wrongPassword
        case failed(String)
    }

    func toggle(password: String) -> ToggleResult {
        setDisableSleep(!isDisableSleep, password: password)
    }

    func setDisableSleep(_ disable: Bool, password: String) -> ToggleResult {
        let result = SleepToggle.runSudo(["/usr/bin/pmset", "-a", "disablesleep", disable ? "1" : "0"],
                                         password: password)
        if case .success = result {
            isDisableSleep = disable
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
