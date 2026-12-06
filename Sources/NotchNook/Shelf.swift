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
    /// Files picked for dragging out (or unpinning) together.
    @Published var selected: Set<URL> = []
    /// The selection box being dragged across the row, and where each item sits in it.
    @Published var box: CGRect?
    var itemFrames: [URL: CGRect] = [:]

    func toggle(_ url: URL) { selected = ShelfSelection.toggling(url, in: selected) }

    /// What a drag starting on `url` carries: the whole selection if it's part of it.
    func dragged(from url: URL) -> [URL] { ShelfSelection.dragged(url, selection: selected, order: items) }

    func unpinSelected() {
        for url in items where selected.contains(url) { remove(url) }
        selected = []
    }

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
        selected.remove(url)
        thumbnails[url] = nil
        deleteIfOurs(url)
        save()
    }

    func clear() {
        items.forEach(deleteIfOurs)
        items = []
        selected = []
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
                    ShelfRow(shelf: shelf)
                    footer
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
        .onDisappear { shelf.selected = [] }
    }

    @ViewBuilder private var footer: some View {
        HStack(spacing: 10) {
            if shelf.selected.isEmpty {
                // Unpins everything; the files themselves stay where they are.
                link("clear all", help: "Unpin everything (files stay where they are)", action: shelf.clear)
            } else {
                Text("\(shelf.selected.count) selected · drag one to bring them all")
                    .foregroundStyle(.white.opacity(0.45))
                link("unpin", help: "Unpin the selected files (they stay where they are)", action: shelf.unpinSelected)
                link("deselect", help: "Clear the selection") { shelf.selected = [] }
            }
        }
        .font(Storybook.font(11).italic())
    }

    private func link(_ title: String, help: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .foregroundStyle(Ink.lilac.opacity(0.7))
            .help(help)
    }
}

/// The pinned files in a row. Dragging a box across empty space selects what it touches.
struct ShelfRow: View {
    @ObservedObject var shelf: ShelfModel

    var body: some View {
        GeometryReader { geo in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(shelf.items, id: \.self) { url in
                        ShelfItemView(url: url, image: shelf.thumbnails[url], shelf: shelf)
                            .background(GeometryReader { g in
                                Color.clear.preference(key: ItemFrames.self, value: [url: g.frame(in: .named("shelfRow"))])
                            })
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 4)
                .frame(minWidth: geo.size.width, minHeight: geo.size.height, alignment: .leading)
                .background(
                    Color.white.opacity(0.001)
                        .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("shelfRow"))
                            .onChanged { drag in
                                shelf.box = CGRect(x: min(drag.startLocation.x, drag.location.x),
                                                  y: min(drag.startLocation.y, drag.location.y),
                                                  width: abs(drag.location.x - drag.startLocation.x),
                                                  height: abs(drag.location.y - drag.startLocation.y))
                                shelf.selected = ShelfSelection.inBox(from: drag.startLocation, to: drag.location, frames: shelf.itemFrames)
                            }
                            .onEnded { _ in shelf.box = nil })
                        .onTapGesture { shelf.selected = [] }
                )
                .overlay(alignment: .topLeading) {
                    if let rect = shelf.box {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Ink.lilac.opacity(0.12))
                            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(Ink.lilac.opacity(0.6), lineWidth: 1))
                            .frame(width: rect.width, height: rect.height)
                            .offset(x: rect.minX, y: rect.minY)
                            .allowsHitTesting(false)
                    }
                }
                .coordinateSpace(name: "shelfRow")
                .onPreferenceChange(ItemFrames.self) { shelf.itemFrames = $0 }
            }
        }
    }
}

private struct ItemFrames: PreferenceKey {
    static let defaultValue: [URL: CGRect] = [:]
    static func reduce(value: inout [URL: CGRect], nextValue: () -> [URL: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// One pinned file: drag it anywhere (with the rest of the selection, if it's selected); hover
/// for an × to unpin and a circle to select it. ⌘-click also selects.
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
            .fill(isSelected ? Ink.lilac.opacity(0.22) : Color.white.opacity(shelf.hovered == url ? 0.1 : 0.04)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Ink.lilac.opacity(isSelected ? 0.7 : 0), lineWidth: 1.2))
        .overlay {
            FileDragSource(urls: { shelf.dragged(from: url) }, thumbnails: shelf.thumbnails) { modifiers in
                if modifiers.contains(.command) || !shelf.selected.isEmpty { shelf.toggle(url) }
            }
        }
        .overlay(alignment: .topLeading) {
            if isSelected || shelf.hovered == url {
                Button { shelf.toggle(url) } label: {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 13))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(isSelected ? Ink.line : Ink.paleBlue, Ink.paleBlue)
                        .background(Circle().fill(Color.black.opacity(0.35)))
                }
                .buttonStyle(.plain)
                .offset(x: -4, y: -4)
                .help(isSelected ? "Deselect" : "Select, to drag several files at once")
            }
        }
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
        .help(url.path)
    }

    private var isSelected: Bool { shelf.selected.contains(url) }
}

/// AppKit drag source over a shelf item, because a SwiftUI drag can only carry one file.
/// A plain click is passed back (with its modifier keys) for selecting.
struct FileDragSource: NSViewRepresentable {
    let urls: () -> [URL]
    let thumbnails: [URL: NSImage]
    let onClick: (NSEvent.ModifierFlags) -> Void

    func makeNSView(context: Context) -> DragSourceView { DragSourceView() }

    func updateNSView(_ view: DragSourceView, context: Context) {
        view.urls = urls
        view.thumbnails = thumbnails
        view.onClick = onClick
    }
}

final class DragSourceView: NSView, NSDraggingSource {
    var urls: () -> [URL] = { [] }
    var thumbnails: [URL: NSImage] = [:]
    var onClick: (NSEvent.ModifierFlags) -> Void = { _ in }
    private var downEvent: NSEvent?
    private var dragging = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downEvent = event
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = downEvent, !dragging else { return }
        let a = down.locationInWindow, b = event.locationInWindow
        guard hypot(b.x - a.x, b.y - a.y) > 3 else { return }
        dragging = true
        let files = urls()
        let size = NSSize(width: 48, height: 48)
        let start = convert(down.locationInWindow, from: nil)
        let items = files.enumerated().map { i, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let image = thumbnails[url] ?? NSWorkspace.shared.icon(forFile: url.path)
            // A small fanned stack under the pointer.
            let origin = NSPoint(x: start.x - size.width / 2 + Double(min(i, 4)) * 5,
                                 y: start.y - size.height / 2 - Double(min(i, 4)) * 5)
            item.setDraggingFrame(NSRect(origin: origin, size: size), contents: image)
            return item
        }
        guard !items.isEmpty else { return }
        let session = beginDraggingSession(with: items, event: down, source: self)
        session.draggingFormation = .pile
    }

    override func mouseUp(with event: NSEvent) {
        if !dragging, downEvent != nil { onClick(event.modifierFlags) }
        downEvent = nil
        dragging = false
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .generic] : []
    }
}
