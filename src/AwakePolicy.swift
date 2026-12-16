/// A failed read must neither confirm normal sleep nor erase a pending restore.
struct SleepStatus {
    enum Reading { case enabled, disabled, unknown }

    private(set) var reading: Reading = .unknown
    private(set) var needsRestore = false

    mutating func record(_ value: Reading) {
        reading = value
        if value != .unknown { needsRestore = value == .disabled }
    }

    /// Never discard a recovery mechanism on a stale or failed read.
    var allowsCleanup: Bool { reading == .enabled }

    static func parse(_ output: String, onMissing: () -> Reading = { .unknown }) -> Reading {
        var result: Reading?
        var inCurrentSettings = false
        var hasSleepTimer = false
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard let key = fields.first?.lowercased() else { continue }
            if fields == ["Currently", "in", "use:"] { inCurrentSettings = true }
            if inCurrentSettings, key == "sleep", fields.count >= 2, UInt(fields[1]) != nil {
                hasSleepTimer = true
            }
            guard key.hasPrefix("sleepdisabled") || key.hasPrefix("disablesleep") else { continue }
            guard key == "sleepdisabled" || key == "disablesleep" else { return .unknown }
            guard fields.count == 2, result == nil else { return .unknown }
            switch fields[1] {
            case "0": result = .enabled
            case "1": result = .disabled
            default: return .unknown
            }
        }
        if let result { return result }
        // Some Macs omit the system-wide key. The timer identifies a valid report,
        // but its numeric value says nothing about the system-wide override.
        return hasSleepTimer ? onMissing() : .unknown
    }
}

/// Pure decisions shared by manual changes, adapter events and power protection.
enum AwakePolicy {
    static func level(status: SleepStatus, assertionActive: Bool) -> AwakeLevel {
        if status.needsRestore { return .lidClosed }
        return assertionActive ? .awake : .off
    }

    static func shouldRaise(current: AwakeLevel, target: AwakeLevel,
                            reading: SleepStatus.Reading, paused: Bool) -> Bool {
        reading != .unknown && !paused && current.rawValue < target.rawValue
    }

    /// nil means leave the current level and its timer untouched.
    static func guardTarget(current: AwakeLevel, limit: AwakeLevel,
                            owned: Bool, paused: Bool) -> AwakeLevel? {
        guard current.rawValue > limit.rawValue else { return nil }
        return owned && !paused ? limit : .off
    }

    static func afterCleanup(plugInLevel: AwakeLevel) -> AwakeLevel {
        plugInLevel == .lidClosed ? .off : plugInLevel
    }

    static func pauseAdapter(after target: AwakeLevel, onAdapter: Bool) -> Bool {
        target == .off && onAdapter
    }
}
