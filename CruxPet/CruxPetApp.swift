import SwiftUI
import UserNotifications
import Sparkle

class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

class StatusItemRightClickHandler: NSObject {
    private let updaterController: SPUStandardUpdaterController
    private var eventMonitor: Any?

    init(updaterController: SPUStandardUpdaterController) {
        self.updaterController = updaterController
    }

    func install() {
        guard eventMonitor == nil else { return }
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: .rightMouseDown) { [weak self] _ in
            self?.handleGlobalRightClick()
        }
    }

    deinit {
        if let m = eventMonitor { NSEvent.removeMonitor(m) }
    }

    private func handleGlobalRightClick() {
        let loc = NSEvent.mouseLocation
        guard let frame = statusItemFrame(), frame.contains(loc) else { return }
        DispatchQueue.main.async { [weak self] in self?.showContextMenu(at: loc) }
    }

    private func statusItemFrame() -> NSRect? {
        NSApp.windows
            .first { NSStringFromClass(type(of: $0)).contains("StatusBar") }?
            .frame
    }

    private func showContextMenu(at point: NSPoint) {
        let menu = NSMenu()
        let updateItem = NSMenuItem(
            title: "업데이트 확인",
            action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
            keyEquivalent: ""
        )
        updateItem.target = updaterController
        menu.addItem(updateItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(
            title: "CruxPet 종료",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: ""
        ))
        menu.popUp(positioning: nil, at: point, in: nil)
    }
}

private struct CheckForUpdatesKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}
extension EnvironmentValues {
    var checkForUpdates: () -> Void {
        get { self[CheckForUpdatesKey.self] }
        set { self[CheckForUpdatesKey.self] = newValue }
    }
}

@Observable
class SparkleDelegate: NSObject, SPUUpdaterDelegate {
    var updateAvailable = false

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        updateAvailable = true
    }
}


@main
struct CruxPetApp: App {
    private let sparkleDelegate = SparkleDelegate()
    private let updaterController: SPUStandardUpdaterController
    private let notificationDelegate = NotificationDelegate()
    private let rightClickHandler: StatusItemRightClickHandler

    init() {
        updaterController = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: sparkleDelegate, userDriverDelegate: nil
        )
        rightClickHandler = StatusItemRightClickHandler(updaterController: updaterController)
        let center = UNUserNotificationCenter.current()
        center.delegate = notificationDelegate
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        if !UserDefaults.standard.bool(forKey: "cruxpet.hookInstalled") {
            CruxPetApp.installGitHook()
        }
    }
    @State private var history = ActivityHistoryModel()  // pet보다 먼저 — 어제 데이터 캡처 타이밍 보장
    @State private var pet = PetModel()
    @State private var pomodoro = PomodoroTimer()
    @State private var watcher = EventWatcher()
    @State private var interaction = PetInteractionModel()
    @State private var quests = QuestModel()
    @State private var achievements = AchievementModel()
    @State private var companions = CompanionModel()
    @State private var servicesStarted = false

    var body: some Scene {
        MenuBarExtra {
            let updater = updaterController.updater
            ContentView()
                .environment(pet)
                .environment(pomodoro)
                .environment(watcher)
                .environment(interaction)
                .environment(history)
                .environment(quests)
                .environment(achievements)
                .environment(companions)
                .environment(\.checkForUpdates, { updater.checkForUpdates() })
        } label: {
            Group {
                if sparkleDelegate.updateAvailable {
                    Image(systemName: "exclamationmark.circle.fill")
                } else {
                    switch pomodoro.state {
                    case .running:
                        Image(systemName: "timer")
                            .symbolEffect(.variableColor.iterative, options: .repeating)
                    case .paused:
                        Image(systemName: "timer")
                    case .shortBreak, .longBreak:
                        Image(systemName: "cup.and.saucer.fill")
                    default:
                        Image(systemName: pet.emotion == .sleepy ? "zzz" : "pawprint.fill")
                    }
                }
            }
            .onAppear { startServices() }
        }
        .menuBarExtraStyle(.window)
    }

    private func startServices() {
        guard !servicesStarted else { return }
        servicesStarted = true

        pet.onDayRollover = { dateString, commits, pomodoros in
            history.record(commits: commits, pomodoros: pomodoros, for: dateString)
            quests.refreshIfNeeded()
        }
        watcher.onCommit = {
            pet.gainCommitExp()
            Self.cancelStreakReminder()
            self.checkGoalCompletion()
            self.settleProgress()
        }
        pomodoro.onComplete = {
            watcher.appendPomodoro()
            pet.gainPomodoroExp()
            sendPomodoroNotification()
            Self.cancelStreakReminder()
            self.checkGoalCompletion()
            self.settleProgress()
        }
        pomodoro.breakComplete = {
            sendBreakCompleteNotification()
        }
        quests.refreshIfNeeded()
        settleProgress()
        watcher.start()
        updaterController.updater.checkForUpdatesInBackground()
        rightClickHandler.install()
        scheduleStreakReminderIfNeeded()
    }

    private func settleProgress() {
        quests.refreshIfNeeded()
        quests.claimCompleted(pet: pet)
        achievements.claimCompleted(pet: pet)
        companions.checkUnlocks(
            level: pet.level,
            streakDays: pet.streakDays,
            claimedAchievementCount: achievements.claimedCount,
            hasNightOwlCommit: pet.hasNightOwlCommit,
            totalPomodoroCount: pet.totalPomodoroCount
        )
    }

    private func sendBreakCompleteNotification() {
        let content = UNMutableNotificationContent()
        content.title = "CruxPet 🍅"
        content.body = "집중 시작!"
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private func sendPomodoroNotification() {
        let content = UNMutableNotificationContent()
        content.title = "포모도로 완료! 🍅"
        content.body = "EXP 획득! 펫이 기뻐해요."
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private func scheduleStreakReminderIfNeeded() {
        guard pet.todayCommitCount == 0, pet.todayPomodoroCount == 0 else { return }
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: Date())
        components.hour = 20
        components.minute = 0
        guard let fireDate = calendar.date(from: components), fireDate > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = "CruxPet 🐾"
        content.body = "오늘 아직 활동이 없어요. 펫이 기다리고 있어요!"
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate),
            repeats: false
        )
        let request = UNNotificationRequest(identifier: "streak.reminder", content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }

    private static func cancelStreakReminder() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["streak.reminder"])
    }

    private func checkGoalCompletion() {
        let goals = PetCustomization.load()
        guard pet.todayCommitCount >= goals.dailyCommitGoal,
              pet.todayPomodoroCount >= goals.dailyPomodoroGoal,
              !pet.goalBonusAwardedToday else { return }
        pet.awardGoalBonus()
    }

    private static func installGitHook() {
        let script = #"""
            set -e
            EXISTING_HOOKS_DIR="$(git config --global --get core.hooksPath 2>/dev/null || true)"
            if [ -n "$EXISTING_HOOKS_DIR" ]; then
                HOOKS_DIR="$EXISTING_HOOKS_DIR"
            else
                HOOKS_DIR="$HOME/.config/git/hooks"
            fi
            case "$HOOKS_DIR" in
                "~"|"~/"*) HOOKS_DIR="$HOME${HOOKS_DIR#\~}" ;;
            esac
            HOOK_FILE="$HOOKS_DIR/post-commit"
            HOOK_LINE='echo "{\"type\":\"commit\",\"timestamp\":$(date +%s)}" >> "$HOME/.cruxpet/events.json"'
            mkdir -p "$HOOKS_DIR" "$HOME/.cruxpet"
            touch "$HOME/.cruxpet/events.json"
            if [ ! -f "$HOOK_FILE" ]; then
                printf '#!/bin/sh\n%s\n' "$HOOK_LINE" > "$HOOK_FILE"
            elif ! grep -qF "cruxpet" "$HOOK_FILE"; then
                printf '\n# CruxPet\n%s\n' "$HOOK_LINE" >> "$HOOK_FILE"
            fi
            chmod +x "$HOOK_FILE"
            if [ -z "$EXISTING_HOOKS_DIR" ]; then
                git config --global core.hooksPath "$HOOKS_DIR"
            fi
        """#
        DispatchQueue.global(qos: .utility).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", script]
            do {
                try process.run()
                process.waitUntilExit()
                if process.terminationStatus == 0 {
                    UserDefaults.standard.set(true, forKey: "cruxpet.hookInstalled")
                }
            } catch {
                // 다음 실행 시 재시도하도록 flag를 저장하지 않음
            }
        }
    }
}
