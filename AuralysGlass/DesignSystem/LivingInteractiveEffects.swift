import SwiftUI

/// Tactile interactive card & chip press style:
/// Reacts instantaneously to finger contact with elastic scale squish, subtle glass specular flash,
/// and silky 120Hz ProMotion spring rebound so every surface feels physically alive.
struct TactileGlassPressStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.96
    var cornerRadius: CGFloat = 14
    var isCapsule: Bool = false
    var showSpecularSheen: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                if showSpecularSheen && configuration.isPressed {
                    let sheen = LinearGradient(
                        colors: [Color.white.opacity(0.14), Color.white.opacity(0.04), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    if isCapsule {
                        Capsule().fill(sheen).allowsHitTesting(false)
                    } else {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(sheen)
                            .allowsHitTesting(false)
                    }
                }
            }
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.68), value: configuration.isPressed)
    }
}

/// Snappy elastic bounce for circular/icon buttons (Play/Pause, Skip, Heart, Shuffle, Utility icons).
struct TactileBounceButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.87

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.20, dampingFraction: 0.62), value: configuration.isPressed)
    }
}

/// Live animated 3-bar fluid audio equalizer waveform synced to playback state.
/// Automatically pauses at 0% CPU when paused or in static `--preview-demo` mode.
struct LiveAudioVisualizerBars: View {
    let isPlaying: Bool
    var tint: Color = AuralysTheme.accentCyan
    var barWidth: CGFloat = 2.6
    var maxHeight: CGFloat = 14

    private let isStaticPreview = ProcessInfo.processInfo.arguments.contains("--preview-demo")

    var body: some View {
        if isPlaying && !isStaticPreview {
            TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                barsRow(heights: [
                    waveHeight(t: t, freq: 7.4, phase: 0.0),
                    waveHeight(t: t, freq: 9.2, phase: 1.7),
                    waveHeight(t: t, freq: 6.6, phase: 3.1)
                ])
            }
        } else {
            barsRow(heights: isPlaying ? [0.62, 1.0, 0.48] : [0.28, 0.38, 0.24])
        }
    }

    private func waveHeight(t: TimeInterval, freq: Double, phase: Double) -> CGFloat {
        let raw = 0.5 + 0.5 * sin(t * freq + phase)
        return CGFloat(0.24 + raw * 0.76)
    }

    private func barsRow(heights: [CGFloat]) -> some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<heights.count, id: \.self) { idx in
                Capsule()
                    .fill(tint)
                    .frame(width: barWidth, height: max(3, maxHeight * heights[idx]))
            }
        }
        .frame(height: maxHeight, alignment: .bottom)
    }
}

/// Animated floating glass heart burst triggered when double-tapping album artwork in FullPlayerView.
struct DoubleTapHeartBurst: View {
    let triggerCount: Int
    @State private var scale: CGFloat = 0.2
    @State private var opacity: Double = 0
    @State private var offsetY: CGFloat = 12
    @State private var fadeTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            Circle()
                .fill(AuralysTheme.accentRose.opacity(0.22))
                .frame(width: 96, height: 96)
                .blur(radius: 16)

            Image(systemName: "heart.fill")
                .font(.system(size: 56, weight: .bold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.white, AuralysTheme.accentRose],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: AuralysTheme.accentRose.opacity(0.65), radius: 18)
        }
        .scaleEffect(scale)
        .opacity(opacity)
        .offset(y: offsetY)
        .allowsHitTesting(false)
        .onChange(of: triggerCount) { _, newValue in
            guard newValue > 0 else { return }
            fadeTask?.cancel()
            scale = 0.35
            opacity = 0.0
            offsetY = 14
            withAnimation(.spring(response: 0.26, dampingFraction: 0.56)) {
                scale = 1.15
                opacity = 1.0
                offsetY = -6
            }
            fadeTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 520_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.32)) {
                    scale = 1.38
                    opacity = 0.0
                    offsetY = -28
                }
            }
        }
    }
}
