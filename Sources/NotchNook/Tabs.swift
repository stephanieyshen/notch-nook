import SwiftUI
import NotchNookCore

/// Small icons in the drawer's top-left corner, beside the notch.
struct TabBar: View {
    @ObservedObject var drawer: DrawerModel
    @ObservedObject var timer: FocusTimer

    var body: some View {
        HStack(spacing: 4) {
            ForEach(DrawerModel.Tab.allCases, id: \.self) { tab in
                Button {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { drawer.tab = tab }
                } label: {
                    Image(systemName: tab.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tab == drawer.tab ? Color.white : Color.white.opacity(0.4))
                        .frame(width: 26, height: 20)
                        .background(Capsule().fill(Color.white.opacity(tab == drawer.tab ? 0.12 : 0)))
                        .overlay(alignment: .topTrailing) {
                            // A little dot on the timer tab while one is running elsewhere.
                            if tab == .timer && timer.isActive && drawer.tab != .timer {
                                Circle().fill(Ink.paleBlue).frame(width: 4, height: 4).offset(x: -3, y: 2)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(tab.title)
            }
        }
    }
}

// MARK: - Timer

struct TimerCard: View {
    @ObservedObject var timer: FocusTimer

    var body: some View {
        Group {
            if timer.isRinging {
                ringing
            } else if let endsAt = timer.endsAt {
                running(endsAt)
            } else {
                setup
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 10) {
            Field(text: $timer.draftTask, prompt: "what's next?", onSubmit: timer.startFromDraft)
            HStack(spacing: 8) {
                Field(text: $timer.draftWhen, prompt: "in 25 · 1h30 · at 3:15pm", invalid: timer.draftInvalid,
                      onSubmit: timer.startFromDraft)
                Pill(title: "Start", prominent: true, action: timer.startFromDraft)
            }
            if timer.draftInvalid {
                Text("couldn't read that time. try 25, 10 min, 1h30 or 3:15pm")
                    .font(.system(size: 11))
                    .foregroundStyle(Ink.peach)
            }
        }
        .onChange(of: timer.draftWhen) { _, _ in timer.draftInvalid = false }
    }

    private func running(_ endsAt: Date) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let remaining = endsAt.timeIntervalSince(ctx.date)
            let total = max(1, endsAt.timeIntervalSince(timer.startedAt ?? endsAt))
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(timer.task ?? "focus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("until \(endsAt.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.12))
                            Capsule().fill(remaining < 300 ? Ink.peach : Ink.paleBlue)
                                .frame(width: geo.size.width * min(1, max(0, 1 - remaining / total)))
                        }
                    }
                    .frame(height: 4)
                    .padding(.top, 8)
                    HStack(spacing: 6) {
                        Pill(title: "+5m", action: timer.addFiveMinutes)
                        Pill(title: "Cancel", action: timer.clear)
                    }
                    .padding(.top, 6)
                }
                Text(Countdown.clock(remaining))
                    .font(.system(size: 34, weight: .light, design: .rounded).monospacedDigit())
                    .foregroundStyle(remaining < 300 ? Ink.peach : .white)
                    .frame(minWidth: 110, alignment: .trailing)
            }
        }
    }

    private var ringing: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { ctx in
            let pulse = 0.5 + 0.5 * sin(ctx.date.timeIntervalSinceReferenceDate * 3)
            HStack(spacing: 14) {
                Image(systemName: "bell.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(Ink.peach)
                    .shadow(color: Ink.peach.opacity(0.4 + 0.4 * pulse), radius: 8)
                    .rotationEffect(.degrees(sin(ctx.date.timeIntervalSinceReferenceDate * 14) * 8 * pulse))
                VStack(alignment: .leading, spacing: 3) {
                    Text("time to go")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Ink.peach)
                    Text(timer.task ?? "your timer's up")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Pill(title: "Snooze 5m", action: timer.addFiveMinutes)
                Pill(title: "Done", prominent: true, action: timer.clear)
            }
        }
    }
}

/// The timer beside the closed notch: task on the left, time left on the right.
struct TimerEars: View {
    @ObservedObject var timer: FocusTimer
    let notchWidth: CGFloat
    let height: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: timer.isRinging ? 1.0 / 20 : 1)) { ctx in
            let remaining = timer.endsAt.map { $0.timeIntervalSince(ctx.date) } ?? 0
            let warm = timer.isRinging || remaining < 300
            let pulse = timer.isRinging ? 0.8 + 0.2 * sin(ctx.date.timeIntervalSinceReferenceDate * 4) : 1
            HStack(spacing: 0) {
                HStack(spacing: 4) {
                    Image(systemName: timer.isRinging ? "bell.fill" : "hourglass")
                        .font(.system(size: 9, weight: .semibold))
                    if let task = timer.task {
                        Text(task).lineLimit(1).truncationMode(.tail)
                    }
                }
                .frame(width: DrawerModel.earWidth - 8)
                Spacer().frame(width: notchWidth + 8)
                Text(timer.isRinging ? "go!" : remaining < 3600 ? Countdown.clock(remaining) : Countdown.short(remaining))
                    .monospacedDigit()
                    .frame(width: DrawerModel.earWidth - 8)
            }
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(warm ? Ink.peach : Ink.paleBlue)
            .shadow(color: (warm ? Ink.peach : Ink.paleBlue).opacity(timer.isRinging ? 0.6 * pulse : 0.25), radius: 4)
            .opacity(pulse)
            .frame(height: height)
            // How much of the time has passed, as a soft line along the bottom edge.
            .overlay(alignment: .bottom) {
                let total = max(1, (timer.endsAt ?? ctx.date).timeIntervalSince(timer.startedAt ?? ctx.date))
                let done = timer.isRinging ? 1 : min(1, max(0, 1 - remaining / total))
                GeometryReader { geo in
                    Capsule()
                        .fill(warm ? Ink.peach : Ink.paleBlue)
                        .frame(width: max(2, (geo.size.width - 24) * done), height: 2)
                        .shadow(color: (warm ? Ink.peach : Ink.paleBlue).opacity(0.6), radius: 3)
                        .padding(.leading, 12)
                }
                .frame(height: 2)
                .padding(.bottom, 2)
            }
        }
        .allowsHitTesting(false)
    }
}

/// While the drawer is open on another tab, a running timer shows in the top-right corner.
struct TimerBadge: View {
    @ObservedObject var timer: FocusTimer

    var body: some View {
        if let endsAt = timer.endsAt {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let remaining = endsAt.timeIntervalSince(ctx.date)
                HStack(spacing: 4) {
                    Image(systemName: timer.isRinging ? "bell.fill" : "hourglass").font(.system(size: 9, weight: .semibold))
                    Text(timer.isRinging ? "go!" : Countdown.clock(remaining)).monospacedDigit()
                }
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(timer.isRinging || remaining < 300 ? Ink.peach : Ink.paleBlue)
            }
        }
    }
}

// MARK: - Mirror

struct MirrorCard: View {
    @ObservedObject var mirror: CameraMirror

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.05))
            switch mirror.status {
            case .running, .starting:
                CameraPreview(layer: mirror.previewLayer)
                    .scaleEffect(x: -1, y: 1)   // mirror, not camera
                    .opacity(mirror.status == .running ? 1 : 0)
                    .animation(.easeIn(duration: 0.4), value: mirror.status == .running)
            case .denied:
                EmptyState(symbol: "camera.fill", title: "Allow Notch Nook to use the camera",
                           action: ("Open Settings", mirror.openCameraSettings))
                    .padding(.horizontal, 16)
            case .noCamera:
                EmptyState(symbol: "camera.fill", title: "No camera found", action: nil).padding(.horizontal, 16)
            case .off:
                EmptyView()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        // soft moonlit edge, so the picture melts into the drawer
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Ink.paleBlue.opacity(0.18), lineWidth: 1)
        )
    }
}

// MARK: - Small controls

struct Field: View {
    @Binding var text: String
    let prompt: String
    var invalid = false
    let onSubmit: () -> Void

    var body: some View {
        TextField("", text: $text, prompt: Text(prompt).foregroundColor(.white.opacity(0.35)))
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(invalid ? Ink.peach.opacity(0.8) : .clear, lineWidth: 1))
            .onSubmit(onSubmit)
    }
}

struct Pill: View {
    let title: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(Capsule().fill(prominent ? Ink.paleBlue.opacity(0.85) : Color.white.opacity(0.1)))
                .foregroundStyle(prominent ? Ink.line : .white.opacity(0.9))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}
