import SwiftUI

enum LiquidGlassVariant {
    case capsule
    case circle
    case rounded(CGFloat)
}

/// Applies native iOS 26/27 `.glassEffect()` when built with Xcode 26+ SDK on iOS 26+,
/// with a high-craft multi-layer specular Fresnel refraction Liquid Glass fallback on iOS 17-18.
struct LiquidGlassSurfaceModifier: ViewModifier {
    let variant: LiquidGlassVariant
    let interactive: Bool
    let tint: Color?

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            nativeLiquidGlassBody(content)
        } else {
            fallbackLiquidGlassBody(content)
        }
        #else
        fallbackLiquidGlassBody(content)
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    @ViewBuilder
    private func nativeLiquidGlassBody(_ content: Content) -> some View {
        let baseGlass: Glass = {
            var g = Glass.regular
            if let tint {
                g = g.tint(tint)
            }
            if interactive {
                g = g.interactive()
            }
            return g
        }()

        switch variant {
        case .capsule:
            content.glassEffect(baseGlass, in: .capsule)
        case .circle:
            content.glassEffect(baseGlass, in: .circle)
        case .rounded(let radius):
            content.glassEffect(baseGlass, in: .rect(cornerRadius: radius))
        }
    }
    #endif

    @ViewBuilder
    private func fallbackLiquidGlassBody(_ content: Content) -> some View {
        switch variant {
        case .capsule:
            content
                .background(glassFill(shape: Capsule()))
                .overlay(glassRim(shape: Capsule()))
                .clipShape(Capsule())
                .shadow(color: .black.opacity(0.42), radius: 22, x: 0, y: 12)
        case .circle:
            content
                .background(glassFill(shape: Circle()))
                .overlay(glassRim(shape: Circle()))
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.42), radius: 20, x: 0, y: 10)
        case .rounded(let radius):
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            content
                .background(glassFill(shape: shape))
                .overlay(glassRim(shape: shape))
                .clipShape(shape)
                .shadow(color: .black.opacity(0.35), radius: 18, x: 0, y: 10)
        }
    }

    @ViewBuilder
    private func glassFill<S: Shape>(shape: S) -> some View {
        ZStack {
            shape.fill(.ultraThinMaterial)
            if let tint {
                shape.fill(tint.opacity(0.16))
            }
            // Top optical refraction highlight
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.22),
                        Color.white.opacity(0.05),
                        Color.clear,
                        Color.white.opacity(0.06)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
    }

    @ViewBuilder
    private func glassRim<S: InsettableShape>(shape: S) -> some View {
        shape.strokeBorder(
            LinearGradient(
                colors: [
                    Color.white.opacity(0.52),
                    Color.white.opacity(0.14),
                    Color.white.opacity(0.06),
                    AuralysTheme.accentCyan.opacity(0.30)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            lineWidth: 1.0
        )
    }
}

/// Wraps neighboring glass elements in Apple's native `GlassEffectContainer` on iOS 26+/Xcode 26+
/// so floating bars & buttons physically blend and morph together.
struct AdaptiveGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 14, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

extension View {
    func liquidGlass(
        _ variant: LiquidGlassVariant = .capsule,
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        modifier(LiquidGlassSurfaceModifier(variant: variant, interactive: interactive, tint: tint))
    }
}
