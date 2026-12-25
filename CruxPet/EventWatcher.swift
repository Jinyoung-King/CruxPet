import Foundation
import Observation
import UserNotifications

struct PetEvent {
    let type: String
    let timestamp: Double
}

@MainActor @Observable
class EventWatcher {
    private var pollTimer: Timer?
    private let eventsURL = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent(".cruxpet/events.json")
    var onCommit: (() -> Void)?
    var pendingCommit = false

    func start() {
        guard pollTimer == nil else { return }
        createEventsFileIfNeeded()
        poll()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.poll()
            }
        }
    }

    func pollNow() {
        poll()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    func appendPomodoro() {
        createEventsFileIfNeeded()
        let timestamp = Int(Date().timeIntervalSince1970)
        let needsNewline: Bool = {
            guard let existing = try? Data(contentsOf: eventsURL), let last = existing.last else {
                return false
            }
            return last != 0x0A
        }()
        let prefix = needsNewline ? "\n" : ""
        let entry = "\(prefix){\"type\":\"pomodoro\",\"timestamp\":\(timestamp)}\n"
        if let data = entry.data(using: .utf8),
           let handle = try? FileHandle(forWritingTo: eventsURL) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        }
    }

    // MARK: - Pure static logic (테스트 가능)

    nonisolated static func parseLines(_ content: String) -> [PetEvent] {
        content.split(separator: "\n", omittingEmptySubsequences: true)
            .compactMap { line -> PetEvent? in
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let type = obj["type"] as? String,
                      let ts = obj["timestamp"] as? Double else { return nil }
                return PetEvent(type: type, timestamp: ts)
            }
    }

    nonisolated static func filterNew(
        events: [PetEvent],
        after lastProcessed: Double,
        seenAtLastTimestamp: Int = 0
    ) -> [PetEvent] {
        var seen = 0
        return events.filter { event in
            if event.timestamp > lastProcessed { return true }
            if event.timestamp == lastProcessed {
                seen += 1
                return seen > seenAtLastTimestamp
            }
            return false
        }
    }

    nonisolated static func activityDays(from content: String, last n: Int, relativeTo date: Date = Date()) -> Set<String> {
        let calendar = Calendar.current
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = calendar.timeZone

        var validDays = Set<String>()
        for i in 0..<n {
            if let d = calendar.date(byAdding: .day, value: -i, to: date) {
                validDays.insert(fmt.string(from: d))
            }
        }

        let events = parseLines(content)
        return Set(events.compactMap { event -> String? in
            let dateStr = fmt.string(from: Date(timeIntervalSince1970: event.timestamp))
            return validDays.contains(dateStr) ? dateStr : nil
        })
    }

    nonisolated func activityDays(last n: Int) -> Set<String> {
        guard let content = try? String(contentsOf: eventsURL, encoding: .utf8) else { return [] }
        return EventWatcher.activityDays(from: content, last: n)
    }

    // MARK: - Private

    private func poll() {
        guard let content = try? String(contentsOf: eventsURL, encoding: .utf8) else { return }
        let allEvents = EventWatcher.parseLines(content)
        let lastProcessed = UserDefaults.standard.double(forKey: "cruxpet.lastProcessed")
        let seenAtLast: Int
        if UserDefaults.standard.object(forKey: "cruxpet.lastProcessedCount") == nil && lastProcessed > 0 {
            let initialCount = allEvents.filter { $0.timestamp == lastProcessed }.count
            UserDefaults.standard.set(initialCount, forKey: "cruxpet.lastProcessedCount")
            seenAtLast = initialCount
        } else {
            seenAtLast = UserDefaults.standard.integer(forKey: "cruxpet.lastProcessedCount")
        }
        let newEvents = EventWatcher.filterNew(
            events: allEvents,
            after: lastProcessed,
            seenAtLastTimestamp: seenAtLast
        )
        guard !newEvents.isEmpty else { return }

        let maxTs = max(lastProcessed, allEvents.map(\.timestamp).max() ?? lastProcessed)
        let countAtMax = allEvents.filter { $0.timestamp == maxTs }.count
        UserDefaults.standard.set(maxTs, forKey: "cruxpet.lastProcessed")
        UserDefaults.standard.set(countAtMax, forKey: "cruxpet.lastProcessedCount")

        for event in newEvents where event.type == "commit" {
            pendingCommit = true
            sendCommitNotification()
            onCommit?()
        }
        trimEventsFile(snapshot: content)
    }

    private func trimEventsFile(snapshot: String) {
        let cutoff = Date().timeIntervalSince1970 - 30 * 24 * 3600
        let lines = snapshot.split(separator: "\n", omittingEmptySubsequences: true)
        let kept = lines.filter { line -> Bool in
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ts = obj["timestamp"] as? Double else { return false }
            return ts >= cutoff
        }
        guard kept.count < lines.count else { return }
        // 폴링 중 새 이벤트가 추가됐으면 덮어쓰지 않고 다음 주기에 정리
        guard let current = try? String(contentsOf: eventsURL, encoding: .utf8),
              current == snapshot else { return }
        let output = kept.isEmpty ? "" : kept.map(String.init).joined(separator: "\n") + "\n"
        try? output.write(to: eventsURL, atomically: true, encoding: .utf8)
    }

    private func sendCommitNotification() {
        let content = UNMutableNotificationContent()
        content.title = "커밋 감지! ⚡️"
        content.body = "EXP를 획득했어요."
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private func createEventsFileIfNeeded() {
        let dir = eventsURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: eventsURL.path) {
            FileManager.default.createFile(atPath: eventsURL.path, contents: nil)
        }
    }
}
