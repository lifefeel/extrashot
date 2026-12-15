import Foundation

/// A LaunchDaemon that runs `pmset -a disablesleep 0` at every boot.
///
/// `disablesleep` is stored persistently. Without this, a power loss or crash while
/// sleep is disabled leaves the Mac unable to sleep after restart, with no menu bar
/// icon to show it.
enum BootReset {
    static let label = "com.lifefeel.extrashot.reset-sleep"
    static let plistPath = "/Library/LaunchDaemons/\(label).plist"

    static let plistData: Data = {
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": ["/usr/bin/pmset", "-a", "disablesleep", "0"],
            "RunAtLoad": true,
        ]
        // Serializing a fixed dictionary cannot fail.
        return try! PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }()

    static var isInstalled: Bool {
        FileManager.default.contents(atPath: plistPath) == plistData
    }

    static var exists: Bool { FileManager.default.fileExists(atPath: plistPath) }

    /// The job only runs once at boot. Removing the plist prevents future runs.
    static func remove(password: String) -> SleepToggle.ToggleResult {
        guard isInstalled else {
            return .failed("The boot reset file is missing or has unexpected contents.")
        }
        return SleepToggle.runSudo(["/bin/rm", plistPath], password: password)
    }

    /// Writes the plist into /Library/LaunchDaemons. launchd loads it at the next boot.
    /// It is deliberately not loaded now: RunAtLoad would re-enable sleep immediately.
    ///
    /// Root writes the content straight from an argument. Going through a user-writable
    /// temp file would let another process swap it before it is installed as a root daemon.
    static func install(password: String) -> SleepToggle.ToggleResult {
        let script = "umask 022 && printf '%s' \"$1\" > \"$2\" && chown root:wheel \"$2\" && chmod 644 \"$2\""
        return SleepToggle.runSudo(
            ["/bin/sh", "-c", script, "sh", String(decoding: plistData, as: UTF8.self), plistPath],
            password: password)
    }
}
