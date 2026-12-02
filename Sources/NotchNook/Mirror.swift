import AppKit
@preconcurrency import AVFoundation
import SwiftUI

/// The front camera as a mirror. The session is set up at launch (so opening the tab only has to
/// start it) and keeps running for a little while after you leave the tab, so flipping back is
/// instant. Session work happens on its own queue.
@MainActor
final class CameraMirror: ObservableObject {
    enum Status { case off, starting, running, denied, noCamera }
    @Published private(set) var status = Status.off

    /// One preview layer for the app's lifetime; views re-host it rather than making new ones.
    let previewLayer: AVCaptureVideoPreviewLayer
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "NotchNook.camera")
    private var configured = false
    private var wanted = false
    private var stopWork: DispatchWorkItem?
    /// How long the camera stays on after the mirror is hidden.
    private static let keepWarm: TimeInterval = 20

    init() {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill
        if AVCaptureDevice.authorizationStatus(for: .video) == .authorized { configure() }
    }

    func setActive(_ on: Bool) {
        guard on != wanted else { return }
        wanted = on
        stopWork?.cancel()
        if !on {
            let session = session
            let queue = queue
            let work = DispatchWorkItem { [weak self] in
                guard self?.wanted == false else { return }
                self?.status = .off
                queue.async { if session.isRunning { session.stopRunning() } }
            }
            stopWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.keepWarm, execute: work)
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            run()
        case .notDetermined:
            status = .starting
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    guard self.wanted else { return }
                    if granted { self.run() } else { self.status = .denied }
                }
            }
        default:
            status = .denied
        }
    }

    func openCameraSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }

    private func configure() {
        guard !configured else { return }
        configured = true
        let session = session
        queue.async {
            session.beginConfiguration()
            session.sessionPreset = .high
            if let camera = AVCaptureDevice.default(for: .video),
               let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) {
                session.addInput(input)
            }
            session.commitConfiguration()
        }
    }

    private func run() {
        configure()
        if status != .running { status = .starting }
        let session = session
        let start = Date()
        queue.async {
            let hasCamera = !session.inputs.isEmpty
            if hasCamera && !session.isRunning { session.startRunning() }
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            DispatchQueue.main.async {
                trace("camera %@ in %d ms", hasCamera ? "running" : "missing", ms)
                self.status = hasCamera ? .running : .noCamera
            }
        }
    }
}

/// Hosts the mirror's shared preview layer, flipped like a mirror.
struct CameraPreview: NSViewRepresentable {
    let layer: AVCaptureVideoPreviewLayer

    func makeNSView(context: Context) -> PreviewHost { PreviewHost(preview: layer) }
    func updateNSView(_ nsView: PreviewHost, context: Context) { nsView.adopt() }

    final class PreviewHost: NSView {
        let preview: AVCaptureVideoPreviewLayer
        init(preview: AVCaptureVideoPreviewLayer) {
            self.preview = preview
            super.init(frame: .zero)
            wantsLayer = true
            adopt()
        }
        required init?(coder: NSCoder) { fatalError() }

        /// Moves the shared layer into this view (SwiftUI may build the new view before removing the old).
        func adopt() {
            guard let host = layer, preview.superlayer !== host else { return }
            preview.removeFromSuperlayer()
            host.addSublayer(preview)
            needsLayout = true
        }

        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); adopt() }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            preview.frame = bounds
            CATransaction.commit()
        }
    }
}
