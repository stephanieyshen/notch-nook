import Foundation
import NotchNookCore

/// Watches the marker files a hook leaves in ~/.notch-nook/waiting (one per waiting session)
/// and publishes whether anything is waiting on you. Polls once a second, off the main thread.
@MainActor
final class WaitingWatcher: ObservableObject {
    @Published private(set) var isWaiting = false

    private static let dir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".notch-nook/waiting")
    private var timer: DispatchSourceTimer?

    func start() {
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        t.schedule(deadline: .now(), repeating: 1)
        t.setEventHandler { [weak self] in
            let files = (try? FileManager.default.contentsOfDirectory(
                at: Self.dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            let dates = files.compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            let waiting = WaitingMarkers.isWaiting(markerDates: dates, now: Date())
            DispatchQueue.main.async {
                if self?.isWaiting != waiting { self?.isWaiting = waiting }
            }
        }
        t.resume()
        timer = t
    }
}
