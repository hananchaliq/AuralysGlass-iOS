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

/// Live beat-reactive audio equalizer waveform driven by real smoothed RMS audio energy (`0.0...1.0`).
/// Automatically rests cleanly at 0% CPU when paused or in static `--preview-demo` mode.
struct LiveAudioVisualizerBars: View {
    let isPlaying: Bool
    var energy: Double = 0.0
    var barCount: Int = 3
    var tint: Color = AuralysTheme.accentCyan
    var barWidth: CGFloat = 2.6
    var maxHeight: CGFloat = 14

    private let isStaticPreview = ProcessInfo.processInfo.arguments.contains("--preview-demo")

    var body: some View {
        let clampedEnergy = min(max(energy, 0.0), 1.0)
        if isPlaying && !isStaticPreview {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let heights = (0..<max(3, barCount)).map { idx in
                    beatBarHeight(index: idx, t: t, energy: clampedEnergy)
                }
                barsRow(heights: heights)
            }
        } else {
            let staticHeights: [CGFloat] = isPlaying
                ? (0..<max(3, barCount)).map { idx in
                    let base = [0.56, 0.94, 0.48, 0.78, 0.42][idx % 5]
                    return CGFloat(min(1.0, max(0.24, base * (0.55 + clampedEnergy * 0.55))))
                }
                : Array(repeating: CGFloat(0.22), count: max(3, barCount))
            barsRow(heights: staticHeights)
        }
    }

    private func beatBarHeight(index: Int, t: TimeInterval, energy: Double) -> CGFloat {
        // Real RMS beat energy controls primary height; subtle per-band modulation gives natural spectrum spread
        let bandWeights: [Double] = [0.88, 1.05, 0.78, 0.96, 0.72]
        let bandFreqs: [Double] = [5.8, 7.6, 6.4, 8.2, 5.2]
        let bandPhases: [Double] = [0.0, 1.35, 2.65, 3.85, 5.1]
        let weight = bandWeights[index % bandWeights.count]
        let mod = 0.62 + 0.38 * (0.5 + 0.5 * sin(t * bandFreqs[index % bandFreqs.count] + bandPhases[index % bandPhases.count]))
        let driven = 0.16 + energy * 0.84 * weight * mod
        return CGFloat(min(1.0, max(0.16, driven)))
    }

    private func barsRow(heights: [CGFloat]) -> some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<heights.count, id: \.self) { idx in
                Capsule()
                    .fill(tint)
                    .frame(width: barWidth, height: max(2.5, maxHeight * heights[idx]))
                    .animation(.easeOut(duration: 0.08), value: heights[idx])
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
