import SwiftUI
import NotchNookCore

/// Small icons in the drawer's top-left corner, beside the notch.
struct TabBar: View {
    @ObservedObject var drawer: DrawerModel
    @ObservedObject var timer: FocusTimer
    @ObservedObject var claude: ClaudeWatcher

    var body: some View {
        HStack(spacing: 0) {
            ForEach(DrawerModel.Tab.allCases, id: \.self) { tab in
                Button {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { drawer.tab = tab }
                } label: {
                    // Every symbol fitted into the same box, so they all read as one size.
                    Image(systemName: tab.symbol)
                        .resizable()
                        .scaledToFit()
                        .fontWeight(.semibold)
                        .frame(width: 13, height: 13)
                        .foregroundStyle(tab == drawer.tab ? Color.white : Color.white.opacity(0.4))
                        .frame(width: 21, height: 22)   // seven of these just fit beside the notch
                        .background(Capsule().fill(Color.white.opacity(tab == drawer.tab ? 0.12 : 0)))
                        .overlay(alignment: .topTrailing) {
                            // A little dot on the timer tab while one is running elsewhere.
                            if tab == .timer && timer.isActive && drawer.tab != .timer {
                                Circle().fill(Ink.paleBlue).frame(width: 4, height: 4).offset(x: -3, y: 2)
                            }
                            // And on the Claude tab while a session needs you.
                            if tab == .claude && claude.needsYou && drawer.tab != .claude {
                                Circle().fill(Ink.blush).frame(width: 4, height: 4).offset(x: -2, y: 2)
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
                Pill(title: "start", prominent: true, action: timer.startFromDraft)
            }
            if timer.draftInvalid {
                Text("couldn't read that time. try 25, 10 min, 1h30 or 3:15pm")
                    .font(Storybook.font(11).italic())
                    .foregroundStyle(Ink.lilac)
            }
        }
        .onChange(of: timer.draftWhen) { _, _ in timer.draftInvalid = false }
    }

    private func running(_ endsAt: Date) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let remaining = endsAt.timeIntervalSince(ctx.date)
            let warm = remaining < 300
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(timer.task ?? "a little focus")
                        .font(Storybook.font(17, .medium))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text("until \(endsAt.formatted(date: .omitted, time: .shortened).lowercased())")
                        .font(Storybook.font(11).italic())
                        .foregroundStyle(.white.opacity(0.55))
                    Pill(title: "cancel", action: timer.clear)
                        .padding(.top, 10)
                }
                .padding(.bottom, 4)
                Spacer(minLength: 0)
                BigNumber(text: Countdown.clock(remaining), color: warm ? Ink.lilac : .white,
                          glow: warm ? Ink.lilac : Ink.paleBlue, timer: timer,
                          mood: warm ? .dancing : .idle, t: ctx.date)
            }
            .background(Twinkles(t: ctx.date.timeIntervalSinceReferenceDate, warm: warm))
        }
    }

    private var ringing: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Image(systemName: "bell.fill").font(.system(size: 10))
                            .rotationEffect(.degrees(sin(ctx.date.timeIntervalSinceReferenceDate * 14) * 10))
                        Text("time to go").font(Storybook.font(12).italic())
                    }
                    .foregroundStyle(Ink.lilac)
                    Text(timer.task ?? "your timer's up")
                        .font(Storybook.font(17, .medium))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        Pill(title: "done", prominent: true, action: timer.clear)
                        Pill(title: "snooze 5m", action: timer.addFiveMinutes)
                    }
                    .padding(.top, 10)
                }
                .padding(.bottom, 4)
                Spacer(minLength: 0)
                BigNumber(text: "0:00", color: Ink.lilac, glow: Ink.lilac, timer: timer, mood: .happy,
                          t: ctx.date, hopping: true)
            }
            .background(Twinkles(t: ctx.date.timeIntervalSinceReferenceDate, warm: true))
        }
    }
}

/// The big countdown, with the creature and its friend sitting on its top-right corner.
/// Click them and they hop.
struct BigNumber: View {
    let text: String
    let color: Color
    let glow: Color
    let timer: FocusTimer
    let mood: CreatureMood
    let t: Date
    var hopping = false

    static let petBox = CGSize(width: 64, height: 40)

    var body: some View {
        Text(text)
            .font(Storybook.font(58, .light).monospacedDigit())
            .foregroundStyle(color)
            .shadow(color: glow.opacity(0.35), radius: 10)
            .fixedSize()
            // The digits' tops sit about a fifth of the way down the line box.
            .overlay(alignment: .topTrailing) {
                pets
                    .offset(x: -2, y: -Self.petBox.height + 19)
            }
    }

    private var pets: some View {
        let time = t.timeIntervalSinceReferenceDate
        let poked = timer.pokedAt.map { t.timeIntervalSince($0) } ?? .infinity
        func hop(_ delay: Double, _ height: Double) -> Double {
            if hopping { return abs(sin(time * 4 - delay * 6)) * height * 0.7 }
            let p = (poked - delay) / 0.45
            return (0..<1).contains(p) ? sin(p * .pi) * height : 0
        }
        let currentMood: CreatureMood = poked < 1.6 ? .happy : mood
        return Canvas { ctx, size in
            let feet = size.height - 2
            FriendPainter(mood: currentMood, lift: hop(0.1, 9), t: time)
                .paint(&ctx, center: CGPoint(x: size.width - 40, y: feet))
            PetPainter(mood: currentMood, lift: hop(0, 12), t: time)
                .paint(&ctx, center: CGPoint(x: size.width - 16, y: feet))
        }
        .frame(width: Self.petBox.width, height: Self.petBox.height)
        .contentShape(Rectangle().inset(by: 6).offset(y: 8))
        .onTapGesture { timer.poke() }
        .help("boop")
    }
}

/// The timer's look: a soft serif, like a storybook.
enum Storybook {
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

/// A few four-point stars twinkling behind the timer.
struct Twinkles: View {
    let t: Double
    let warm: Bool

    var body: some View {
        Canvas { ctx, size in
            let spots: [(Double, Double, Double)] = [(0.52, 0.12, 2.4), (0.64, 0.42, 1.8), (0.58, 0.78, 1.6),
                                                     (0.40, 0.30, 1.5), (0.70, 0.08, 1.4), (0.47, 0.62, 2.0)]
            for (i, s) in spots.enumerated() {
                let phase = Double(i) * 1.9
                let glow = max(0, sin(t * 0.9 + phase))
                let c = (i % 3 == 0 && warm) ? Ink.lilac : Ink.paleBlue
                ctx.fill(PetPainter.star(at: CGPoint(x: size.width * s.0, y: size.height * s.1), r: s.2 * (0.7 + 0.3 * glow)),
                         with: .color(c.opacity(0.15 + 0.45 * glow)))
            }
        }
        .allowsHitTesting(false)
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
            .font(Storybook.font(12, .medium))
            .foregroundStyle(warm ? Ink.lilac : Ink.paleBlue)
            .shadow(color: (warm ? Ink.lilac : Ink.paleBlue).opacity(timer.isRinging ? 0.6 * pulse : 0.25), radius: 4)
            .opacity(pulse)
            .frame(height: height)
            // How much of the time has passed, as a soft line along the bottom edge.
            .overlay(alignment: .bottom) {
                let total = max(1, (timer.endsAt ?? ctx.date).timeIntervalSince(timer.startedAt ?? ctx.date))
                let done = timer.isRinging ? 1 : min(1, max(0, 1 - remaining / total))
                GeometryReader { geo in
                    Capsule()
                        .fill(warm ? Ink.lilac : Ink.paleBlue)
                        .frame(width: max(2, (geo.size.width - 24) * done), height: 2)
                        .shadow(color: (warm ? Ink.lilac : Ink.paleBlue).opacity(0.6), radius: 3)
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
                .font(Storybook.font(12, .medium))
                .foregroundStyle(timer.isRinging || remaining < 300 ? Ink.lilac : Ink.paleBlue)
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
            .font(Storybook.font(13))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(invalid ? Ink.lilac.opacity(0.8) : .clear, lineWidth: 1))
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
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(Capsule().fill(prominent ? Ink.paleBlue.opacity(0.85) : Color.white.opacity(0.1)))
                .foregroundStyle(prominent ? Ink.line : .white.opacity(0.9))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

/// Beside the closed notch for a few seconds after the charger goes in: the creature hops for
/// joy on the left, and on the right the battery level fills in with a soft glow.
struct ChargeEars: View {
    @ObservedObject var battery: MacBattery
    let notchWidth: CGFloat
    let height: CGFloat
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let age = ctx.date.timeIntervalSince(battery.pluggedInAt)
            // The level fills in over the first second, easing out.
            let fill = 1 - pow(1 - min(1, age / 1.1), 3)
            let level = Double(battery.percent ?? 100) / 100
            HStack(spacing: 0) {
                Canvas { g, size in
                    // Once the notch has widened: three big happy hops, each a little lower, then it
                    // stands beaming. (Lift is in the painter's units, before the scale below.)
                    let hopping = max(0, age - 0.35) / 0.5
                    let n = hopping.rounded(.down)
                    let k = hopping - n
                    let lift = n < 3 ? sin(k * .pi) * 22 * (1 - n * 0.25) : 0
                    g.translateBy(x: size.width / 2, y: size.height - 1)
                    g.scaleBy(x: 0.5, y: 0.5)
                    PetPainter(mood: .happy, lift: lift, t: t).paint(&g, center: .zero)
                }
                .frame(width: DrawerModel.earWidth - 8, height: height)
                Spacer().frame(width: notchWidth + 8)
                HStack(spacing: 3) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .scaleEffect(1 + 0.15 * sin(t * 4))
                    Text("\(Int((level * fill * 100).rounded()))%")
                        .monospacedDigit()
                }
                .font(Storybook.font(12, .medium))
                .foregroundStyle(Ink.paleBlue)
                .shadow(color: Ink.paleBlue.opacity(0.5), radius: 4)
                .frame(width: DrawerModel.earWidth - 8)
            }
            .frame(height: height)
            .overlay(alignment: .bottomTrailing) {
                // The level as a soft line under the percentage.
                Capsule()
                    .fill(Ink.paleBlue)
                    .frame(width: max(2, (DrawerModel.earWidth - 24) * level * fill), height: 2)
                    .shadow(color: Ink.paleBlue.opacity(0.7), radius: 3)
                    .frame(width: DrawerModel.earWidth - 24, alignment: .leading)
                    .padding(.trailing, 12)
                    .padding(.bottom, 2)
            }
        }
        .allowsHitTesting(false)
    }
}
