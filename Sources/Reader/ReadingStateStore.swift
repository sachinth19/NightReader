import AppKit

struct ReadingState: Codable {
    var page = 0
    var scale: Double?
    var bookmarks: [Int] = []
    var updated = Date()
}

final class ReadingStateStore {
    static let shared = ReadingStateStore()

    private let fileURL: URL
    private let maximumEntries = 500
    private var states: [String: ReadingState] = [:]
    private var pendingSave: DispatchWorkItem?
    private var terminateObserver: NSObjectProtocol?

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = support.appendingPathComponent("Night Reader", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("ReadingState.json")

        if let data = try? Data(contentsOf: fileURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            states = (try? decoder.decode([String: ReadingState].self, from: data)) ?? [:]
        }

        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.saveNow()
        }
    }

    func state(for key: String) -> ReadingState? {
        states[key]
    }

    func update(_ key: String, _ change: (inout ReadingState) -> Void) {
        var state = states[key] ?? ReadingState()
        change(&state)
        state.updated = Date()
        states[key] = state
        scheduleSave()
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil

        if states.count > maximumEntries {
            let keep = states.sorted { $0.value.updated > $1.value.updated }.prefix(maximumEntries)
            states = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(states) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
