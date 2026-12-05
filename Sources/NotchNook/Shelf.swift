import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers
import NotchNookCore

/// Files pinned to the notch: new screenshots and downloads land here automatically, and
/// anything dropped on the notch is added. Items are links to the files where they already are.
@MainActor
final class ShelfModel: ObservableObject {
    @Published private(set) var items: [URL] = []
    @Published private(set) var thumbnails: [URL: NSImage] = [:]
    /// Bumped when something new arrives, so the notch can give a little nudge.
    @Published private(set) var lastAddedAt: Date?
    /// The item under the pointer (shows its × button).
    @Published var hovered: URL?

    static let limit = 24
    private let defaults = UserDefaults.standard
    private var watchers: [FolderWatcher] = []

    init() {
        items = (defaults.stringArray(forKey: "shelf.paths") ?? []).map { URL(fileURLWithPath: $0) }
        prune()
        items.forEach(loadThumbnail)
    }

    /// Start watching Downloads and wherever screenshots are saved.
    func startWatching() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let downloads = home.appendingPathComponent("Downloads")
        let screenshots = Self.screenshotFolder()
        let desktop = home.appendingPathComponent("Desktop")
        var folders: [(URL, Bool)] = [(downloads, false)]
        if screenshots.standardizedFileURL != downloads.standardizedFileURL {
            // On the Desktop (the default) only take screenshots; a dedicated folder is all screenshots.
            folders.append((screenshots, screenshots.standardizedFileURL == desktop.standardizedFileURL))
        }
        watchers = folders.map { folder, screenshotsOnly in
            FolderWatcher(folder: folder, screenshotsOnly: screenshotsOnly) { [weak self] urls in
                self?.add(urls, fromWatcher: true)
            }
        }
    }

    func add(_ urls: [URL], fromWatcher: Bool = false) {
        let fresh = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !fresh.isEmpty else { return }
        let paths = ShelfRules.adding(fresh.map(\.path), to: items.map(\.path), limit: Self.limit)
        items = paths.map { URL(fileURLWithPath: $0) }
        fresh.forEach(loadThumbnail)
        lastAddedAt = Date()
        save()
        trace("shelf: pinned %@%@", fresh.map(\.lastPathComponent).joined(separator: ", "), fromWatcher ? " (auto)" : "")
    }

    /// Pins whatever a drop or paste carries: files, promised files (from apps that create them
    /// on drop), or a raw image such as a screenshot copied to the clipboard.
    @discardableResult
    func take(from pasteboard: NSPasteboard, source: String) -> Bool {
        let types = (pasteboard.types ?? []).map(\.rawValue)
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            add(urls)
            return true
        }
        if let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver],
           !promises.isEmpty, let folder = Self.ownFolder() {
            for promise in promises {
                promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: .main) { url, error in
                    if let error { trace("shelf: promised file failed: %@", error.localizedDescription); return }
                    MainActor.assumeIsolated { self.add([url]) }
                }
            }
            return true
        }
        if let png = Self.pngData(from: pasteboard), let folder = Self.ownFolder() {
            let stamp = Date().formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute().second())
                .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".")
            let url = folder.appendingPathComponent("Screenshot \(stamp).png")
            do { try png.write(to: url); add([url]); return true }
            catch { trace("shelf: couldn't save pasted image: %@", error.localizedDescription) }
        }
        trace("shelf: nothing to pin from %@ (types: %@)", source, types.joined(separator: ", "))
        return false
    }

    func remove(_ url: URL) {
        items.removeAll { $0 == url }
        thumbnails[url] = nil
        deleteIfOurs(url)
        save()
    }

    func clear() {
        items.forEach(deleteIfOurs)
        items = []
        thumbnails = [:]
        save()
    }

    /// Pasted images live in our own folder; unpinning them deletes that copy.
    private func deleteIfOurs(_ url: URL) {
        guard let folder = Self.ownFolder(), url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL
        else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// ~/Library/Application Support/NotchNook/Shelf, for pasted images and promised files.
    private static func ownFolder() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let folder = base.appendingPathComponent("NotchNook/Shelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func pngData(from pasteboard: NSPasteboard) -> Data? {
        if let png = pasteboard.data(forType: .png) { return png }
        guard let tiff = pasteboard.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    /// Drop items whose files were moved or deleted. Cheap; call when the shelf is shown.
    func prune() {
        let kept = items.filter { FileManager.default.fileExists(atPath: $0.path) }
        if kept.count != items.count { items = kept; save() }
    }

    private func save() { defaults.set(items.map(\.path), forKey: "shelf.paths") }

    private func loadThumbnail(_ url: URL) {
        guard thumbnails[url] == nil else { return }
        thumbnails[url] = NSWorkspace.shared.icon(forFile: url.path)   // until the preview is ready
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 128, height: 128),
                                                   scale: 2, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            guard let image = rep?.nsImage else { return }
            DispatchQueue.main.async {
                if self?.items.contains(url) == true { self?.thumbnails[url] = image }
            }
        }
    }

    /// Where macOS saves screenshots (Screenshot app > Options > Save to), Desktop by default.
    private static func screenshotFolder() -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        if let custom = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), !custom.isEmpty {
            return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        }
        return home.appendingPathComponent("Desktop")
    }
}

/// Watches one folder for new files, off the main thread.
final class FolderWatcher: @unchecked Sendable {
    private let folder: URL
    private let screenshotsOnly: Bool
    private let onNew: @MainActor ([URL]) -> Void
    private let queue = DispatchQueue(label: "NotchNook.shelf.watch", qos: .utility)
    private var source: DispatchSourceFileSystemObject?
    private var seen: Set<String> = []

    init(folder: URL, screenshotsOnly: Bool, onNew: @escaping @MainActor ([URL]) -> Void) {
        self.folder = folder
        self.screenshotsOnly = screenshotsOnly
        self.onNew = onNew
        queue.async { self.start() }
    }

    deinit { source?.cancel() }

    private func start() {
        seen = Set(listing())   // what's already there isn't new
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { trace("shelf: can't watch %@ (errno %d)", folder.path, errno); return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: queue)
        source.setEventHandler { [weak self] in
            // Let renames (download finished, screenshot thumbnail dismissed) settle first.
            self?.queue.asyncAfter(deadline: .now() + 0.5) { self?.scan() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    private func listing() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    private func scan() {
        let names = listing()
        let new = names.filter { !seen.contains($0) && ShelfRules.shouldPin(name: $0, screenshotsOnly: screenshotsOnly) }
        seen = Set(names)
        guard !new.isEmpty else { return }
        let urls = new.sorted().map { folder.appendingPathComponent($0) }
        let onNew = onNew
        DispatchQueue.main.async { onNew(urls) }
    }
}

// MARK: - View

struct ShelfCard: View {
    @ObservedObject var shelf: ShelfModel
    @ObservedObject var drawer: DrawerModel

    var body: some View {
        Group {
            if shelf.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(Ink.paleBlue.opacity(0.8))
                    Text("drop files here to keep them handy")
                        .font(Storybook.font(13))
                        .foregroundStyle(.white.opacity(0.8))
                    Text("new screenshots and downloads land here too · ⌘V to paste")
                        .font(Storybook.font(11).italic())
                        .foregroundStyle(.white.opacity(0.45))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .trailing, spacing: 0) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(shelf.items, id: \.self) { url in
                                ShelfItemView(url: url, image: shelf.thumbnails[url], shelf: shelf)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    // Unpins everything; the files themselves stay where they are.
                    Button("clear all", action: shelf.clear)
                        .buttonStyle(.plain)
                        .font(Storybook.font(11).italic())
                        .foregroundStyle(Ink.lilac.opacity(0.7))
                        .help("Unpin everything (files stay where they are)")
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Ink.lilac.opacity(drawer.dropTargeted ? 0.7 : 0),
                              style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .animation(.easeOut(duration: 0.15), value: drawer.dropTargeted)
        )
        .onAppear { shelf.prune() }
    }
}

/// One pinned file: drag it anywhere; hover for an × to unpin.
struct ShelfItemView: View {
    let url: URL
    let image: NSImage?
    @ObservedObject var shelf: ShelfModel

    var body: some View {
        VStack(spacing: 4) {
            Group {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "doc").font(.system(size: 26)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .frame(width: 58, height: 50)
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            Text(url.lastPathComponent)
                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 68)
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.white.opacity(shelf.hovered == url ? 0.1 : 0.04)))
        .overlay(alignment: .topTrailing) {
            if shelf.hovered == url {
                Button { shelf.remove(url) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Ink.line, Ink.paleBlue)
                }
                .buttonStyle(.plain)
                .offset(x: 4, y: -4)
                .help("Unpin")
            }
        }
        .onHover { inside in
            if inside { shelf.hovered = url } else if shelf.hovered == url { shelf.hovered = nil }
        }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .help(url.path)
    }
}
