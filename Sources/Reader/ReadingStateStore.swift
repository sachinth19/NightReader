import AppKit
import Combine

struct ReadingState: Codable {
    var page = 0
    var scale: Double?
    var bookmarks: [Int] = []
    var updated = Date()
    var pageCount: Int?
}

/// How far through a document the reader is, for the Library.
struct ReadingProgress {
    let url: URL
    let page: Int
    let pageCount: Int
    let updated: Date

    var isFinished: Bool { page >= pageCount - 1 }

    var fraction: Double {
        pageCount > 1 ? min(1, Double(page) / Double(pageCount - 1)) : 1
    }

    var label: String {
        isFinished ? "Finished" : "Page \(page + 1) of \(pageCount)"
    }

    var percentLabel: String {
        isFinished ? "Finished" : "\(Int((fraction * 100).rounded()))%"
    }
}

final class ReadingStateStore: ObservableObject {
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

    func progress(for url: URL) -> ReadingProgress? {
        let key = url.standardizedFileURL.path
        guard let state = states[key], let count = state.pageCount, count > 0 else { return nil }
        return ReadingProgress(url: url, page: min(max(state.page, 0), count - 1), pageCount: count, updated: state.updated)
    }

    /// Documents started but not finished, most recently read first.
    func inProgress(limit: Int) -> [ReadingProgress] {
        var result: [ReadingProgress] = []
        for (key, state) in states.sorted(by: { $0.value.updated > $1.value.updated }) {
            guard result.count < limit else { break }
            guard let count = state.pageCount, count > 1, state.page > 0, state.page < count - 1,
                  FileManager.default.fileExists(atPath: key) else { continue }
            result.append(ReadingProgress(url: URL(fileURLWithPath: key), page: state.page,
                                          pageCount: count, updated: state.updated))
        }
        return result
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
        objectWillChange.send()
    }
}
