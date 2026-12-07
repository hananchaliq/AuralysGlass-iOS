import SwiftUI

/// Lightweight horizontal marquee ticker for long song titles inside Mini-Player & Full Player.
struct MarqueeText: View {
    let text: String
    let font: Font
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var offsetX: CGFloat = 0
    @State private var animateID = UUID()

    private let gap: CGFloat = 36

    private var needsScroll: Bool {
        textWidth > containerWidth + 4 && containerWidth > 0 && !reduceMotion
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                if needsScroll {
                    HStack(spacing: gap) {
                        labelView
                        labelView
                    }
                    .offset(x: offsetX)
                } else {
                    labelView
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(width: geo.size.width, alignment: .leading)
            .clipped()
            .mask {
                if needsScroll {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.04),
                            .init(color: .black, location: 0.92),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                } else {
                    Color.black
                }
            }
            .onAppear {
                containerWidth = geo.size.width
                restartMarquee()
            }
            .onChange(of: geo.size.width) { _, newWidth in
                containerWidth = newWidth
                restartMarquee()
            }
            .onChange(of: text) { _, _ in
                offsetX = 0
                animateID = UUID()
                restartMarquee()
            }
        }
        .frame(height: 20)
        .background {
            // Invisible single-line measurer
            labelView
                .fixedSize(horizontal: true, vertical: false)
                .hidden()
                .background(
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear {
                                textWidth = proxy.size.width
                                restartMarquee()
                            }
                            .onChange(of: text) { _, _ in
                                textWidth = proxy.size.width
                                restartMarquee()
                            }
                    }
                )
        }
    }

    private var labelView: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .fixedSize(horizontal: true, vertical: false)
    }

    private func restartMarquee() {
        offsetX = 0
        guard needsScroll else { return }
        let distance = textWidth + gap
        let duration = max(5.5, Double(distance) / 34.0)
        let currentToken = animateID

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            guard currentToken == animateID, needsScroll else { return }
            withAnimation(.linear(duration: duration).repeatForever(autoreverses: false)) {
                offsetX = -distance
            }
        }
    }
}
