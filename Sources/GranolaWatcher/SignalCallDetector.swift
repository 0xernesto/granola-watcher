/// Detects Signal call boundaries and decides when to prompt for recording.
import Foundation

enum CallTransition: Equatable {
    case none, promptToRecord, callEnded
}

struct SignalCallDetector {
    private(set) var isCallActive = false
    private var changeStartedAt: Date?

    mutating func evaluate(processes: [AudioProcess], at now: Date) -> CallTransition {
        // Voice notes use a different helper. Both streams must belong to one renderer.
        let hasCallAudio = processes.contains {
            $0.bundleID == "org.whispersystems.signal-desktop.helper.Renderer"
                && $0.isRunningInput && $0.isRunningOutput
        }

        guard hasCallAudio != isCallActive else {
            changeStartedAt = nil
            return .none
        }
        guard let start = changeStartedAt else {
            changeStartedAt = now
            return .none
        }

        // Allow audio devices to switch without starting a second call.
        let delay: TimeInterval = hasCallAudio ? 2 : 6
        guard now.timeIntervalSince(start) >= delay else { return .none }

        changeStartedAt = nil
        isCallActive = hasCallAudio
        guard isCallActive else { return .callEnded }

        let isRecording = processes.contains {
            $0.isRunningInput && ($0.bundleID == "com.granola.app" || $0.bundleID.hasPrefix("com.granola.app."))
        }
        return isRecording ? .none : .promptToRecord
    }

    // A failed poll breaks continuity but cannot tell us whether the call ended.
    mutating func cancelPendingTransition() {
        changeStartedAt = nil
    }

    mutating func reset() {
        self = SignalCallDetector()
    }
}
