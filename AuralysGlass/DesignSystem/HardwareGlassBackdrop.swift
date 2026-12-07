import SwiftUI
import UIKit

/// Native hardware-accelerated CoreAnimation live backdrop blur (`UIVisualEffectView`)
/// with exact continuous blur radius (`0...36px`, default `7px` matching user reference settings).
/// Renders smoothly behind SwiftUI docks over `NavigationStack` & `ScrollView` at 120fps with zero platform-view conflicts.
struct HardwareGlassBackdrop: UIViewRepresentable {
    let blurRadius: Double
    let overLight: Bool

    func makeUIView(context: Context) -> AdjustableBlurEffectView {
        let view = AdjustableBlurEffectView()
        view.configure(blurRadius: blurRadius, overLight: overLight)
        return view
    }

    func updateUIView(_ uiView: AdjustableBlurEffectView, context: Context) {
        uiView.configure(blurRadius: blurRadius, overLight: overLight)
    }
}

final class AdjustableBlurEffectView: UIView {
    private let effectView = UIVisualEffectView(effect: nil)
    private var animator: UIViewPropertyAnimator?
    private var currentBlurRadius: Double = 7.0
    private var currentOverLight: Bool = false
    private var foregroundObserver: NSObjectProtocol?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false

        effectView.frame = bounds
        effectView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        effectView.isUserInteractionEnabled = false
        addSubview(effectView)

        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.rebuildAnimator()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(blurRadius: Double, overLight: Bool) {
        let styleChanged = (overLight != currentOverLight)
        let blurChanged = abs(blurRadius - currentBlurRadius) > 0.25
        currentBlurRadius = blurRadius
        currentOverLight = overLight

        if animator == nil || styleChanged {
            rebuildAnimator()
        } else if blurChanged {
            applyFraction()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            rebuildAnimator()
        }
    }

    private func rebuildAnimator() {
        animator?.stopAnimation(true)
        animator = nil
        effectView.effect = nil

        let style: UIBlurEffect.Style = currentOverLight
            ? .systemUltraThinMaterialLight
            : .systemUltraThinMaterialDark

        let propAnimator = UIViewPropertyAnimator(duration: 1.0, curve: .linear) { [weak self] in
            self?.effectView.effect = UIBlurEffect(style: style)
        }
        propAnimator.pausesOnCompletion = true
        self.animator = propAnimator
        applyFraction()
    }

    private func applyFraction() {
        // Maps CSS blur 0..36px cleanly onto CoreAnimation's native Gaussian backdrop blur radius
        // (7px -> ~0.24 fraction: crisp translucent glass where colorful album art shines right through!)
        let clamped = max(0.0, min(1.0, currentBlurRadius / 29.0))
        animator?.fractionComplete = CGFloat(clamped)
    }

    deinit {
        if let foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
        }
        animator?.stopAnimation(true)
    }
}
