import AppKit
import NotchNookCore

/// Raw trackpad touches, read through the private MultitouchSupport framework, so a three-finger
/// swipe down anywhere can open the overview. (System gestures never reach apps as events.) The touch
/// callback runs on the framework's own thread; swipes are handed to the main thread.
enum Multitouch {
    typealias FrameCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    private typealias CreateList = @convention(c) () -> Unmanaged<CFMutableArray>?
    private typealias Register = @convention(c) (UnsafeMutableRawPointer, FrameCallback) -> Void
    private typealias Start = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
    private typealias Stop = @convention(c) (UnsafeMutableRawPointer) -> Int32

    private static let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    private static func symbol<T>(_ name: String, _: T.Type) -> T? {
        dlsym(lib, name).map { unsafeBitCast($0, to: T.self) }
    }

    nonisolated(unsafe) private static var devices: CFMutableArray?
    nonisolated(unsafe) private static var onSwipe: (@MainActor (ThreeFingerSwipe.Direction) -> Void)?
    nonisolated(unsafe) private static var detector = ThreeFingerSwipe()
    nonisolated(unsafe) private static var checkedLayout = false
    nonisolated(unsafe) private static var lastFrameAt = 0.0
    private static let lock = NSLock()

    /// Starts listening on every trackpad. Restarts after sleep, when the devices go quiet.
    @MainActor
    static func start(onSwipe: @escaping @MainActor (ThreeFingerSwipe.Direction) -> Void) {
        self.onSwipe = onSwipe
        attach()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { detach(); attach() }
        }
    }

    private static func each(_ body: (UnsafeMutableRawPointer) -> Void) {
        guard let devices else { return }
        for i in 0..<CFArrayGetCount(devices) {
            if let d = CFArrayGetValueAtIndex(devices, i) { body(UnsafeMutableRawPointer(mutating: d)) }
        }
    }

    private static func attach() {
        guard let create = symbol("MTDeviceCreateList", CreateList.self),
              let register = symbol("MTRegisterContactFrameCallback", Register.self),
              let start = symbol("MTDeviceStart", Start.self) else {
            trace("multitouch: framework unavailable")
            return
        }
        lock.lock(); detector = ThreeFingerSwipe(); lastFrameAt = 0; lock.unlock()
        devices = create()?.takeRetainedValue()
        each { device in
            register(device, frameCallback)
            _ = start(device, 0)
        }
        trace("multitouch: listening on %d device(s)", devices.map(CFArrayGetCount) ?? 0)
    }

    private static func detach() {
        guard let unregister = symbol("MTUnregisterContactFrameCallback", Register.self),
              let stop = symbol("MTDeviceStop", Stop.self) else { return }
        each { device in
            unregister(device, frameCallback)
            _ = stop(device)
        }
        devices = nil
    }

    // Each touch is a 96-byte record: frame (Int32) at 0, state (Int32) at 20, normalised x/y
    // (Float, y = 1 at the top) at 32/36.
    private static let stride = 96

    fileprivate static func handle(_ touches: UnsafeMutableRawPointer?, count: Int, time: Double, frame: Int32) {
        var fingers = 0
        var x = 0.0, y = 0.0
        if let touches {
            for i in 0..<count {
                let base = i * stride
                let state = touches.load(fromByteOffset: base + 20, as: Int32.self)
                guard state == 3 || state == 4 else { continue }   // touching (not hovering or lifting)
                fingers += 1
                x += Double(touches.load(fromByteOffset: base + 32, as: Float.self))
                y += Double(touches.load(fromByteOffset: base + 36, as: Float.self))
            }
        }
        lock.lock()
        // The framework doesn't always send an empty frame when the fingers lift; a pause in
        // frames means they did, so the next gesture starts fresh.
        // (A clock that went backwards, as after sleep, counts as a pause too.)
        if time - lastFrameAt > 0.15 || time < lastFrameAt { _ = detector.feed(fingers: 0, x: 0, y: 0) }
        lastFrameAt = time
        if !checkedLayout, count > 1, let touches {
            checkedLayout = true
            let ok = touches.load(fromByteOffset: stride, as: Int32.self) == frame
            trace("multitouch: touch layout %@", ok ? "ok" : "unexpected; three-finger swipes may misfire")
        }
        let hit = detector.feed(fingers: fingers, x: fingers > 0 ? x / Double(fingers) : 0, y: fingers > 0 ? y / Double(fingers) : 0, time: time)
        lock.unlock()
        guard let hit else { return }
        trace("multitouch: three-finger swipe %@", hit == .up ? "up" : "down")
        DispatchQueue.main.async {
            MainActor.assumeIsolated { onSwipe?(hit) }
        }
    }
}

private let frameCallback: Multitouch.FrameCallback = { _, touches, count, time, frame in
    Multitouch.handle(touches, count: Int(count), time: time, frame: frame)
    return 0
}
