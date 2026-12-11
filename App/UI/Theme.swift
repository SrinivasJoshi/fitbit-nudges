import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(Color(hex: dark)) : UIColor(Color(hex: light)) })
    }
}

// MARK: Design tokens. Every spacing, radius, size and motion value in the app comes from here.

/// Spacing on a 4-point grid, with 2 and 6 for tight text stacks.
enum Space {
    static let xxs: CGFloat = 2, xs: CGFloat = 4, s: CGFloat = 6, m: CGFloat = 8
    static let l: CGFloat = 12, xl: CGFloat = 16, xxl: CGFloat = 20, xxxl: CGFloat = 24
}

enum Radius {
    static let card: CGFloat = 26, row: CGFloat = 22, tile: CGFloat = 20, field: CGFloat = 16
}

/// Fixed sizes. Anything tappable is at least `hit` (Apple's 44 pt minimum).
enum Size {
    static let hit: CGFloat = 44
    static let control: CGFloat = 44      // pill buttons
    static let fab: CGFloat = 56          // round floating button
    static let field: CGFloat = 56        // large text field
    static let numberField: CGFloat = 88  // inline grams / amount box
    static let dayCircle: CGFloat = 40    // weekday toggles (tap area stays `hit`)
    static let iconTile: CGFloat = 64
    static let micTile: CGFloat = 132   // the mic on the voice screen
    static let actionColumn: CGFloat = 280  // max width of stacked full-width pills
}

enum Motion {
    static let press = Animation.easeOut(duration: 0.12)
    static let fade = Animation.easeOut(duration: 0.2)
    static let fill = Animation.spring(duration: 0.5, bounce: 0.1)
    static let breathe = Animation.easeInOut(duration: 0.9).repeatForever()
}

/// Voice logging: every timing and threshold in one place (FoodVoiceScreen, FoodVoiceHold).
enum VoiceTuning {
    /// How long Speak must be held before it records (the iOS long press is 0.5 s).
    static let holdDelay = Duration.milliseconds(250)
    /// How far a hold must slide (points) to lock or cancel.
    static let dragCommit: CGFloat = 60
    /// A recording sends itself after this long, whatever is happening.
    static let limit: TimeInterval = 60
    /// Quiet this long after you've spoken: it sends. Long, so thinking mid-sentence doesn't cut you off.
    static let pause: TimeInterval = 15
    /// Nothing said this long from the start: it closes.
    static let idle: TimeInterval = 8
    /// Louder than the room by this much (dB) counts as speaking…
    static let speechAboveRoom: Float = 10
    /// …for this many ticks in a row (a click as the mic starts isn't speech).
    static let speechTicks = 4
    /// How often the level is read (waveform and pause detection).
    static let tick = Duration.milliseconds(50)
}

/// Point sizes for the few large numbers; they scale with Dynamic Type via `scaledFont`.
enum TextSize {
    static let hero: CGFloat = 54   // calories on Today
    static let time: CGFloat = 38   // a nudge's time
}

/// Palette derived from the app icon: moss green and bone, with one warm tone
/// reserved for values outside a person's usual range.
enum Tone {
    static let canvas = Color.adaptive(0xF1F3EE, 0x0A0E0D)
    static let surface = Color.adaptive(0xFFFFFF, 0x131917)
    static let sunken = Color.adaptive(0xE7EBE4, 0x1C2421)
    static let ink = Color.adaptive(0x101916, 0xEEF3E6)
    static let ink2 = Color.adaptive(0x58635E, 0x97A39D)
    static let ink3 = Color.adaptive(0x9AA49F, 0x5B6661)
    static let hairline = Color.adaptive(0xDCE2D9, 0x24302B)
    static let moss = Color.adaptive(0x0B5247, 0x7FD4B8)
    static let mossSoft = Color.adaptive(0xD9EAE2, 0x143A30)
    static let onMoss = Color.adaptive(0xF0F5E6, 0x06201B)
    static let signal = Color.adaptive(0xB9512B, 0xFF9468)
    static let heart = Color.adaptive(0xC03A4F, 0xFF7586)
}

extension Font {
    /// Condensed figures for numbers that should read at a glance.
    static func figure(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight)
    }
    static let eyebrow = Font.footnote.weight(.semibold)
    /// The big title on Today and Login (28 pt at default size, scales).
    static let screenTitle = Font.title.bold()
}

/// A fixed-size system font that still follows Dynamic Type.
private struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight, digits: Bool
    init(_ size: CGFloat, _ weight: Font.Weight, relativeTo style: Font.TextStyle, digits: Bool) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style); self.weight = weight; self.digits = digits
    }
    func body(content: Content) -> some View {
        let font = Font.system(size: size, weight: weight)
        return content.font(digits ? font.monospacedDigit() : font)
    }
}

struct Eyebrow: View {
    let text: String
    var color: Color = Tone.ink2
    init(_ text: String, color: Color = Tone.ink2) { self.text = text; self.color = color }
    var body: some View {
        Text(text.uppercased()).font(.eyebrow).tracking(0.9).foregroundStyle(color)
            .accessibilityAddTraits(.isHeader)
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(Tone.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

/// Subtle press feedback for every tappable surface.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

/// fill: stretch to the available width (primary actions, stacked choices).
struct PillButton: View {
    let title: String
    var symbol: String?
    var prominent = false
    var busy = false
    var fill = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                if busy { ProgressView().controlSize(.small).tint(prominent ? Tone.onMoss : Tone.ink) }
                else if let symbol { Image(systemName: symbol).font(.subheadline.weight(.semibold)) }
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, Space.xl).frame(maxWidth: fill ? .infinity : nil, minHeight: Size.control)
            .foregroundStyle(prominent ? Tone.onMoss : Tone.ink)
            .background(prominent ? Tone.moss : Tone.sunken, in: Capsule())
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Capsule())
        }.buttonStyle(PressStyle())
    }
}

/// A red warning line, for errors inside a list row.
struct ErrorLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(Tone.signal) }
}

/// The error as its own list section, or nothing when error is nil.
struct ErrorSection: View {
    let error: String?
    init(_ error: String?) { self.error = error }
    var body: some View {
        if let error { Section { ErrorLabel(error) }.listRowBackground(Tone.surface) }
    }
}

/// What a list shows before its first load: grey rows in the shape of the real ones (no spinner).
struct LoadingRow: View {
    var rows = 3
    var body: some View {
        Section {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Placeholder food name")
                        Text("P 00g  C 00g  F 00g").font(.subheadline)
                    }
                    Spacer()
                    Text("000").font(.title3)
                }
                .padding(.vertical, Space.xs)
            }
        }
        .listRowBackground(Tone.surface)
        .redacted(reason: .placeholder)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

/// Fades in and out while something is being worked on: the app's quiet stand-in for a spinner.
private struct Breathing: ViewModifier {
    let on: Bool
    @State private var dim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.opacity(dim ? 0.35 : 1)
            .onAppear { update(on) }
            .onChange(of: on) { _, now in update(now) }
    }
    private func update(_ now: Bool) {
        if now && !reduceMotion { withAnimation(Motion.breathe) { dim = true } } else { withAnimation(Motion.fade) { dim = false } }
    }
}

extension View {
    func breathing(_ on: Bool = true) -> some View { modifier(Breathing(on: on)) }
}

/// "Couldn't load …" with the reason and a Retry pill, as a list row.
struct LoadFailedRow: View {
    let title: String, error: String
    var busy = false
    let retry: () -> Void
    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "exclamationmark.triangle")
        } description: {
            Text(error)
        } actions: {
            PillButton(title: "Retry", symbol: "arrow.clockwise", busy: busy, action: retry)
        }
        .listRowBackground(Color.clear)
    }
}

/// A number with a small caption under it ("205" over "kcal").
struct StatStack: View {
    let value: String, caption: String
    var alignment: HorizontalAlignment = .leading
    var valueFont: Font = .body
    var valueColor: Color = Tone.ink
    var captionFont: Font = .caption
    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(value).font(valueFont).monospacedDigit().foregroundStyle(valueColor)
            Text(caption).font(captionFont).foregroundStyle(Tone.ink2)
        }
    }
}

/// Cancel and (optionally) Save for a sheet's List or Form, with the shared title and backgrounds.
struct SheetSave {
    var title = "Save"
    var enabled = true
    var busy = false
    let action: () -> Void
}

/// The app mark, drawn from the icon's geometry (1024-point grid, 28° tilt).
struct PebbleMark: View {
    var size: CGFloat = 64
    var color: Color = Tone.moss
    var cutout: Color = Tone.surface
    var glowing = false
    @State private var breathe = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let s = size / 1024
        ZStack {
            Capsule().strokeBorder(color, lineWidth: 48 * s).frame(width: 392 * s, height: 682 * s)
            Capsule().fill(color).frame(width: 180 * s, height: 348 * s)
            Circle().fill(glowing ? Tone.onMoss : cutout).frame(width: 28 * s, height: 28 * s).offset(y: -102 * s)
                .opacity(glowing && breathe ? 0.35 : 1)
        }
        .rotationEffect(.degrees(28))
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .onAppear { if glowing && !reduceMotion { withAnimation(Motion.breathe) { breathe = true } } }
        .onChange(of: glowing) { _, on in
            if on && !reduceMotion { withAnimation(Motion.breathe) { breathe = true } }
            else { withAnimation(Motion.fade) { breathe = false } }
        }
    }
}

/// Progress toward a goal with optional milestone ticks. overColor: the fill once progress passes 1.
struct MilestoneTrack: View {
    let progress: Double
    var ticks: [Double] = []
    var height: CGFloat = 10
    var overColor: Color? = nil
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width, clamped = min(1, max(0, progress))
            ZStack(alignment: .leading) {
                Capsule().fill(Tone.sunken)
                Capsule().fill(progress > 1 ? overColor ?? Tone.moss : Tone.moss).frame(width: max(clamped > 0 ? height : 0, width * clamped))
                ForEach(ticks.filter { $0 > 0 && $0 < 1 }, id: \.self) { tick in
                    Circle().fill(tick <= clamped ? Tone.onMoss.opacity(0.9) : Tone.ink3)
                        .frame(width: 4, height: 4).offset(x: width * tick - 2)
                }
            }
        }
        .frame(height: height)
        .animation(Motion.fill, value: progress)
        .accessibilityElement().accessibilityLabel("Goal progress").accessibilityValue("\(Int(min(1, progress) * 100)) percent")
    }
}

/// A person's usual range with the recent value marked on it.
struct RangeBar: View {
    let low: Double, high: Double, value: Double
    var outside: Bool? = nil
    var body: some View {
        GeometryReader { geo in
            let span = max(high - low, 0.0001)
            let lower = min(low, value) - span * 0.6, upper = max(high, value) + span * 0.6
            let x: (Double) -> CGFloat = { CGFloat(($0 - lower) / (upper - lower)) * geo.size.width }
            let outside = self.outside ?? (value < low || value > high)
            ZStack(alignment: .leading) {
                Capsule().fill(Tone.sunken).frame(height: 4).frame(maxHeight: .infinity)
                Capsule().fill(Tone.mossSoft).frame(width: max(6, x(high) - x(low)), height: 10).offset(x: x(low)).frame(maxHeight: .infinity)
                Circle().fill(outside ? Tone.signal : Tone.moss).frame(width: 12, height: 12)
                    .overlay(Circle().stroke(Tone.surface, lineWidth: 2))
                    .offset(x: x(value) - 6).frame(maxHeight: .infinity)
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}

/// A vibration pattern drawn as beats on a short timeline.
struct PatternGlyph: View {
    let pattern: BuzzPattern
    var color: Color = Tone.ink
    var body: some View {
        let beats = pattern.beats, total = (beats.last ?? 0) + 1
        GeometryReader { geo in
            ForEach(Array(beats.enumerated()), id: \.offset) { _, beat in
                Capsule().fill(color)
                    .frame(width: max(4, geo.size.width / CGFloat(total) * 0.7), height: geo.size.height)
                    .offset(x: geo.size.width * CGFloat(beat / total))
            }
        }
        .frame(width: 54, height: 10)
        .accessibilityLabel(pattern.title)
    }
}

extension View {
    func screenBackground() -> some View { background(Tone.canvas.ignoresSafeArea()) }
    /// List/Form chrome: canvas background, and section headers in sentence case.
    func surfaceRows() -> some View { scrollContentBackground(.hidden).background(Tone.canvas.ignoresSafeArea()).textCase(nil) }
    /// A fixed point size that scales with Dynamic Type (see TextSize).
    func scaledFont(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .largeTitle, digits: Bool = true) -> some View {
        modifier(ScaledFont(size, weight, relativeTo: style, digits: digits))
    }
    /// Title, inline nav bar, Cancel on the left and Save (or a spinner while busy) on the right.
    func sheetChrome(_ title: String, cancelTitle: String = "Cancel", cancel: @escaping () -> Void, save: SheetSave? = nil) -> some View {
        surfaceRows()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(cancelTitle, action: cancel) }
                if let save {
                    ToolbarItem(placement: .confirmationAction) {
                        if save.busy { ProgressView() } else { Button(save.title, action: save.action).disabled(!save.enabled) }
                    }
                }
            }
    }
}

enum Format {
    static func relative(_ date: Date, now: Date = Date()) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "just now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
        if Calendar.current.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        return date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }
    static func clock(hours: Double) -> String {
        var minutes = Int((hours * 60).rounded()) % 1440
        if minutes < 0 { minutes += 1440 }
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
    /// Elapsed time as "m:ss".
    static func duration(_ seconds: TimeInterval) -> String {
        let t = max(0, Int(seconds)); return String(format: "%d:%02d", t / 60, t % 60)
    }
    /// Whole number with a typographic sign: "+12", "−4", "0".
    static func signed(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return rounded > 0 ? "+\(rounded)" : rounded < 0 ? "−\(-rounded)" : "0"
    }
    static func value(_ value: Double, _ kind: MetricKind) -> String {
        kind == .sleepMidpoint ? clock(hours: value) : value.formatted(.number.precision(.fractionLength(kind.decimals)))
    }
}
