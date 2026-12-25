import Foundation
import Observation

enum PomodoroState: Equatable {
    case idle, running, paused, completed, shortBreak, longBreak
}

@MainActor @Observable
class PomodoroTimer {
    private(set) var state: PomodoroState = .idle
    private(set) var duration: TimeInterval = 25 * 60
    private(set) var timeRemaining: TimeInterval = 25 * 60
    private(set) var sessionCount: Int = 0

    let shortBreakDuration: TimeInterval = 5 * 60
    let longBreakDuration: TimeInterval = 15 * 60

    var displayTime: String {
        let totalSeconds = max(0, Int(ceil(timeRemaining)))
        let m = totalSeconds / 60
        let s = totalSeconds % 60
        return String(format: "%02d:%02d", m, s)
    }

    var onComplete: (() -> Void)?
    var breakComplete: (() -> Void)?

    private var timer: Timer?
    private var endDate: Date?

    func start() {
        guard state == .idle else { return }
        state = .running
        endDate = Date().addingTimeInterval(timeRemaining)
        scheduleFocusTimer()
    }

    func pause() {
        guard state == .running else { return }
        if let endDate {
            timeRemaining = max(0, endDate.timeIntervalSinceNow)
        }
        state = .paused
        endDate = nil
        timer?.invalidate()
        timer = nil
    }

    func resume() {
        guard state == .paused else { return }
        state = .running
        endDate = Date().addingTimeInterval(timeRemaining)
        scheduleFocusTimer()
    }

    func reset() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        state = .idle
        timeRemaining = duration
        sessionCount = 0
    }

    func setDuration(_ minutes: Int) {
        duration = TimeInterval(minutes * 60)
        timer?.invalidate()
        timer = nil
        endDate = nil
        state = .idle
        timeRemaining = duration
    }

    func startBreak() {
        guard state == .completed else { return }
        if sessionCount > 0 && sessionCount % 4 == 0 {
            timeRemaining = longBreakDuration
            state = .longBreak
        } else {
            timeRemaining = shortBreakDuration
            state = .shortBreak
        }
        endDate = Date().addingTimeInterval(timeRemaining)
        scheduleBreakTimer()
    }

    func skipBreak() {
        guard state == .shortBreak || state == .longBreak else { return }
        timer?.invalidate()
        timer = nil
        endDate = nil
        state = .idle
        timeRemaining = duration
    }

    // For unit testing — simulates the focus countdown reaching zero.
    #if DEBUG
    func completeForTesting() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        sessionCount += 1
        state = .completed
        onComplete?()
    }
    #endif

    @MainActor
    private func scheduleFocusTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, let endDate = self.endDate else { return }
            let remaining = endDate.timeIntervalSinceNow
            if remaining > 0 {
                self.timeRemaining = remaining
            } else {
                self.timer?.invalidate()
                self.timer = nil
                self.endDate = nil
                self.timeRemaining = 0
                self.sessionCount += 1
                self.state = .completed
                self.onComplete?()
            }
        }
    }

    @MainActor
    private func scheduleBreakTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, let endDate = self.endDate else { return }
            let remaining = endDate.timeIntervalSinceNow
            if remaining > 0 {
                self.timeRemaining = remaining
            } else {
                self.timer?.invalidate()
                self.timer = nil
                self.endDate = nil
                self.state = .idle
                self.timeRemaining = self.duration
                self.breakComplete?()
            }
        }
    }
}
