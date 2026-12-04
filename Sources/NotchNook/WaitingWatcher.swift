import Foundation
import NotchNookCore

/// Watches the marker files a hook leaves in ~/.notch-nook/waiting (one per waiting session)
/// and publishes whether anything is waiting on you. Polls once a second, off the main thread.
@MainActor
final class WaitingWatcher: ObservableObject {
    @Published private(set) var isWaiting = false
    /// Project folders with an agent waiting (from the paths the hook writes into its markers).
    @Published private(set) var folders: [String] = []

    private static let dir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".notch-nook/waiting")
    private var timer: DispatchSourceTimer?

    func start() {
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        t.schedule(deadline: .now(), repeating: 1)
        t.setEventHandler { [weak self] in
            let files = (try? FileManager.default.contentsOfDirectory(
                at: Self.dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            let now = Date()
            let fresh = files.filter { url in
                let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                return date.map { WaitingMarkers.isWaiting(markerDates: [$0], now: now) } ?? false
            }
            let waiting = !fresh.isEmpty
            let folders = Array(Set(fresh.compactMap { url in
                (try? String(contentsOf: url, encoding: .utf8)).flatMap(WaitingMarkers.folder(fromMarker:))
            })).sorted()
            DispatchQueue.main.async {
                if self?.isWaiting != waiting { self?.isWaiting = waiting }
                if self?.folders != folders { self?.folders = folders }
            }
        }
        t.resume()
        timer = t
    }
}
