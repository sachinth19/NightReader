import AppKit
import Combine

enum NightSchedule {
    static let enabledKey = "nightScheduleEnabled"
    static let startKey = "nightScheduleStart"
    static let endKey = "nightScheduleEnd"
    static let defaultStart = 19
    static let defaultEnd = 7

    static func hourLabel(_ hour: Int) -> String {
        var components = DateComponents()
        components.hour = hour
        let date = Calendar.current.date(from: components) ?? Date()
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("j")
        return formatter.string(from: date)
    }
}

final class SystemAppearance: ObservableObject {
    static let shared = SystemAppearance()

    @Published private(set) var isDark = SystemAppearance.readSetting()
    @Published private(set) var isNightTime = false

    var prefersDarkPages: Bool { isDark || isNightTime }

    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?

    private init() {
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { [weak self] _ in
            self?.isDark = SystemAppearance.readSetting()
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.updateNightTime()
        })

        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.updateNightTime()
        }
        updateNightTime()
    }

    private func updateNightTime() {
        let defaults = UserDefaults.standard
        var night = false

        if defaults.bool(forKey: NightSchedule.enabledKey) {
            let start = defaults.object(forKey: NightSchedule.startKey) as? Int ?? NightSchedule.defaultStart
            let end = defaults.object(forKey: NightSchedule.endKey) as? Int ?? NightSchedule.defaultEnd
            let hour = Calendar.current.component(.hour, from: Date())
            night = start > end ? (hour >= start || hour < end) : (hour >= start && hour < end)
        }

        if night != isNightTime { isNightTime = night }
    }

    private static func readSetting() -> Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }
}
