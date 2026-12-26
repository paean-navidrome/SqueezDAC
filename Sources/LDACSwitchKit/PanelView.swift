import SwiftUI

public struct Headphones: Identifiable, Hashable, Sendable {
    /// Lowercase and dash-separated, as in Core Audio device UIDs.
    public let id: String
    public let name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public struct PanelView: View {
    let status: StreamStatus
    let headphones: [Headphones]
    @Binding var selection: String?
    @Binding var quality: Quality
    @Binding var opensAtLogin: Bool
    let toggle: (Bool) -> Void
    let setVolume: (Int) -> Void
    let openAudioSettings: () -> Void
    let quit: () -> Void

    public init(status: StreamStatus, headphones: [Headphones], selection: Binding<String?>,
                quality: Binding<Quality>, opensAtLogin: Binding<Bool>,
                toggle: @escaping (Bool) -> Void,
                setVolume: @escaping (Int) -> Void,
                openAudioSettings: @escaping () -> Void, quit: @escaping () -> Void) {
        self.status = status
        self.headphones = headphones
        _selection = selection
        _quality = quality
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
                    .font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if status.isOn {
                BitrateCard(status: status)
                volume
            }
            if status.suspectsMissingAudioAccess { audioAccessHint }
            qualityControl
            footer
        }
        .padding(16)
        .frame(width: 300)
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

    @ViewBuilder private var volume: some View {
        if status.volumeUnavailable {
            Text("Use the headphones' touch controls to change the volume.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VolumeBar(level: status.volume, change: setVolume)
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
            Text("Only silence so far. If something is playing, allow SqueezDAC to record system audio.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            Button("Open Privacy Settings", action: openAudioSettings)
        }
    }

    private var footer: some View {
        HStack {
            Toggle("Open at login", isOn: $opensAtLogin)
                .toggleStyle(.checkbox)
                .font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Button("Quit", action: quit)
                .buttonStyle(.plain)
                .font(.subheadline).foregroundStyle(.secondary)
                .keyboardShortcut("q")
                .accessibilityLabel("Quit SqueezDAC")
        }
    }
}

/// The live bitrate over a one-minute trace on a fixed 0–990 scale.
struct BitrateCard: View {
    let status: StreamStatus

    var body: some View {
        ZStack(alignment: .topLeading) {
            BitrateTrace(samples: status.history)
                .padding(.top, 56)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(status.kbps.map(String.init) ?? "–")
                    .font(.system(size: 32, weight: .semibold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText())
                Text("kbps").font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.top, 9)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 104)
        .background(.quaternary.opacity(0.5))
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .animation(.snappy, value: status.kbps)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Current bitrate")
        .accessibilityValue(status.kbps.map { "\($0) kilobits per second" } ?? "No sound playing")
    }
}

struct BitrateTrace: View {
    let samples: [Int]

    var body: some View {
        Canvas { context, size in
            guard samples.count > 1 else { return }
            let step = size.width / CGFloat(StreamStatus.historyLength - 1)
            let start = size.width - step * CGFloat(samples.count - 1)
            let points = samples.enumerated().map { index, sample in
                CGPoint(x: start + CGFloat(index) * step,
                        y: 2 + (size.height - 2) * (1 - min(1, CGFloat(sample) / 990)))
            }
            var line = Path()
            line.addLines(points)
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: start, y: size.height))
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

/// A Control Center style volume bar for the headphones' own 0–127 volume.
struct VolumeBar: View {
    let level: Int?
    let change: (Int) -> Void

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            // The fill never gets narrower than the icon it sits behind.
            let travel = geometry.size.width - height
            let filled = height + travel * CGFloat(level ?? 0) / 127
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(.white).frame(width: filled)
                    .shadow(color: .black.opacity(0.15), radius: 1, y: 0.5)
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.black.opacity(0.6))
                    .frame(width: height, height: height)
            }
            .contentShape(.capsule)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                guard level != nil else { return }
                let fraction = (drag.location.x - height / 2) / travel
                change(Int((min(1, max(0, fraction)) * 127).rounded()))
            })
        }
        .frame(height: 28)
        .opacity(level == nil ? 0.4 : 1)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { Double(level ?? 0) }, set: { change(Int($0.rounded())) }), in: 0...127) {
                Text("Headphone volume")
            }
            .disabled(level == nil)
        }
    }

    private var icon: String {
        switch level ?? 0 {
        case 0: "speaker.slash.fill"
        case ..<43: "speaker.wave.1.fill"
        case ..<85: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }
}
