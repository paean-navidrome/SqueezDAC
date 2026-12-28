import SwiftUI

public struct Headphones: Identifiable, Hashable, Sendable {
    /// Lowercase and dash-separated, as in Core Audio device UIDs.
    public let id: String
    public let name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public struct PanelView: View {
    /// How long the panel takes to change size when parts of it come and go.
    static let resizeDuration = 0.28
    /// Grape, a little lighter than the bottle in the app icon.
    static let grape = Color(.sRGB, red: 0xAA / 255, green: 0x70 / 255, blue: 0xF5 / 255)

    let status: StreamStatus
    let headphones: [Headphones]
    @Binding var selection: String?
    @Binding var quality: Quality
    @Binding var showsBitrate: Bool
    @Binding var opensAtLogin: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let toggle: (Bool) -> Void
    let setVolume: (Int) -> Void
    let openAudioSettings: () -> Void
    let quit: () -> Void

    public init(status: StreamStatus, headphones: [Headphones], selection: Binding<String?>,
                quality: Binding<Quality>, showsBitrate: Binding<Bool>, opensAtLogin: Binding<Bool>,
                toggle: @escaping (Bool) -> Void,
                setVolume: @escaping (Int) -> Void,
                openAudioSettings: @escaping () -> Void, quit: @escaping () -> Void) {
        self.status = status
        self.headphones = headphones
        _selection = selection
        _quality = quality
        _showsBitrate = showsBitrate
        _opensAtLogin = opensAtLogin
        self.toggle = toggle
        self.setVolume = setVolume
        self.openAudioSettings = openAudioSettings
        self.quit = quit
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if let failure {
                Text(failure)
                    .font(.callout).foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if status.isOn {
                if showsBitrate { BitrateView(status: status).transition(.resizing) }
                volume.transition(.resizing)
            }
            if status.suspectsMissingAudioAccess { audioAccessHint.transition(.resizing) }
            qualityControl
            footer
        }
        .padding(16)
        .frame(width: 300)
        .tint(Self.grape)
        .modifier(PanelBackground())
        .animation(reduceMotion ? nil : .easeInOut(duration: Self.resizeDuration), value: parts)
    }

    /// Everything that decides which parts are showing.
    private var parts: [String] {
        ["\(status.isOn)", "\(showsBitrate)", "\(status.suspectsMissingAudioAccess)", "\(status.volumeUnavailable)", failure ?? ""]
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 11) {
            Image(systemName: "headphones")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(status.isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .frame(width: 38, height: 38)
                .background(status.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                headphoneName
                Text(status.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Toggle("LDAC", isOn: Binding(get: { status.isOn }, set: toggle))
                .toggleStyle(.switch).labelsHidden()
                .disabled(status.isBusy)
        }
    }

    /// The name doubles as the headphone picker while LDAC is off.
    @ViewBuilder private var headphoneName: some View {
        let name = headphones.first { $0.id == selection }?.name ?? "No headphones"
        if headphones.count > 1, !status.isOn, !status.isBusy {
            Menu {
                Picker("Headphones", selection: $selection) {
                    ForEach(headphones) { Text($0.name).tag(Optional($0.id)) }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 4) {
                    Text(name).font(.headline).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Headphones: \(name)")
        } else {
            Text(name).font(.headline).lineLimit(1)
        }
    }

    private var failure: String? {
        if case .failed(let reason) = status.phase { reason } else { nil }
    }

    // MARK: Controls

    private var volume: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Sound").font(.subheadline.weight(.medium))
            if status.volumeUnavailable {
                Text("Use the headphones' touch controls to change the volume.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VolumeSlider(level: status.volume, change: setVolume)
            }
        }
    }

    private var qualityControl: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Quality").font(.subheadline.weight(.medium))
                Spacer()
                Text(quality.detail).font(.subheadline).foregroundStyle(.secondary)
            }
            QualityBar(quality: $quality)
        }
    }

    private var audioAccessHint: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Only silence so far. If something is playing, allow SqueezeJam to record system audio.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            Button("Open Privacy Settings", action: openAudioSettings)
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Toggle("Open at login", isOn: $opensAtLogin).toggleStyle(.checkbox)
            Toggle("Show bitrate", isOn: $showsBitrate).toggleStyle(.checkbox)
            Spacer(minLength: 0)
            Button("Quit", action: quit)
                .buttonStyle(.plain)
                .keyboardShortcut("q")
                .accessibilityLabel("Quit SqueezeJam")
        }
        .font(.subheadline).foregroundStyle(.secondary)
        .lineLimit(1)
        // Moves the row as one. A checkbox that was just clicked otherwise jumps ahead of the rest.
        .geometryGroup()
    }
}

/// Liquid Glass, as in the system's own menus. Before macOS 26, the blur those menus used.
private struct PanelBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: 20, style: .continuous))
        } else {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            content
                .background { MenuBlur().clipShape(shape) }
                .overlay { shape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.5) }
                .background { shape.fill(.black.opacity(0.25)).blur(radius: 10).offset(y: 4) }
        }
    }

    private struct MenuBlur: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView {
            let view = NSVisualEffectView()
            view.material = .popover
            view.state = .active
            return view
        }
        func updateNSView(_ view: NSVisualEffectView, context: Context) {}
    }
}

private extension AnyTransition {
    /// Leaves quickly, so what moves up into its place doesn't cross it, and arrives once there's room.
    static var resizing: AnyTransition {
        let half = PanelView.resizeDuration / 2
        return .asymmetric(insertion: .opacity.animation(.easeOut(duration: half).delay(half)),
                           removal: .opacity.animation(.easeOut(duration: half)))
    }
}

/// The live bitrate over a trace of up to a minute, on a fixed 0–990 scale.
struct BitrateView: View {
    let status: StreamStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(status.kbps.map(String.init) ?? "–")
                    .font(.system(size: 32, weight: .semibold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText())
                Text("kbps").font(.subheadline).foregroundStyle(.secondary)
            }
            BitrateTrace(samples: status.history)
                .frame(height: 40)
                .clipShape(.rect(cornerRadius: 6, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy, value: status.kbps)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Current bitrate")
        .accessibilityValue(status.kbps.map { "\($0) kilobits per second" } ?? "No sound playing")
    }
}

/// Always spans the full width: the readings so far spread out over it until there's a minute of them.
struct BitrateTrace: View {
    let samples: [Int]

    var body: some View {
        Canvas { context, size in
            guard let first = samples.first else { return }
            // A single reading is a flat line.
            let readings = samples.count > 1 ? samples : [first, first]
            let step = size.width / CGFloat(readings.count - 1)
            let points = readings.enumerated().map { index, reading in
                CGPoint(x: CGFloat(index) * step,
                        y: 2 + (size.height - 2) * (1 - min(1, CGFloat(reading) / 990)))
            }
            var line = Path()
            line.addLines(points)
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .style(.tint.opacity(0.18)))
            context.stroke(line, with: .style(.tint), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}

/// A segmented control that fills the panel's width, which the system one doesn't.
struct QualityBar: View {
    @Binding var quality: Quality
    @Environment(\.colorScheme) private var scheme
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Quality.allCases) { option in
                Button { withAnimation(.snappy(duration: 0.2)) { quality = option } } label: {
                    Text(option.title)
                        .font(.subheadline.weight(option == quality ? .semibold : .regular))
                        .foregroundStyle(option == quality ? .primary : .secondary)
                        .frame(maxWidth: .infinity).frame(height: 24)
                        .background {
                            if option == quality {
                                Capsule().fill(.white.opacity(scheme == .dark ? 0.2 : 1))
                                    .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                                    .matchedGeometryEffect(id: "selection", in: selection)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(.quaternary, in: .capsule)
        .accessibilityRepresentation {
            Picker("Quality", selection: $quality) {
                ForEach(Quality.allCases) { Text("\($0.title), \($0.detail)").tag($0) }
            }
        }
    }
}

/// The headphones' own 0–127 volume, laid out and behaving like the system's Sound menu:
/// clicking a speaker moves the volume by a tenth, and the knob glides there.
struct VolumeSlider: View {
    let level: Int?
    let change: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            speaker("speaker.fill", "Turn down", by: -0.1).padding(.trailing, 4)
            GlidingSlider(value: Double(level ?? 0), change: change)
            speaker("speaker.wave.3.fill", "Turn up", by: 0.1).padding(.leading, 4)
        }
        .disabled(level == nil)
    }

    private func speaker(_ icon: String, _ label: String, by step: Double) -> some View {
        Button {
            guard let level else { return }
            withAnimation(.timingCurve(0.25, 0.1, 0.25, 1, duration: 0.2)) { change(Self.stepped(level, by: step)) }
        } label: {
            Image(systemName: icon)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: 15.75))
                .frame(height: 18)
                .contentShape(.rect)
        }
        .buttonStyle(SpeakerStyle())
        .accessibilityLabel(label)
    }

    static func stepped(_ level: Int, by step: Double) -> Int {
        min(127, max(0, level + Int((127 * step).rounded())))
    }

    /// Lights up while pressed.
    private struct SpeakerStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.foregroundStyle(Color.primary.opacity(configuration.isPressed ? 0.95 : 0.65))
        }
    }

    /// The system slider jumps to a new value. This passes it every value in between.
    private struct GlidingSlider: View, Animatable {
        var value: Double
        let change: (Int) -> Void
        nonisolated var animatableData: Double {
            get { value }
            set { value = newValue }
        }

        var body: some View {
            Slider(value: Binding(get: { value }, set: { change(Int($0.rounded())) }), in: 0...127) { Text("Headphone volume") }
                .labelsHidden()
        }
    }
}
