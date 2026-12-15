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

    static func parse(_ output: String) -> Reading {
        var result: Reading?
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard let key = fields.first?.lowercased(),
                  key == "sleepdisabled" || key == "disablesleep" else { continue }
            guard fields.count == 2, result == nil else { return .unknown }
            switch fields[1] {
            case "0": result = .enabled
            case "1": result = .disabled
            default: return .unknown
            }
        }
        return result ?? .unknown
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
