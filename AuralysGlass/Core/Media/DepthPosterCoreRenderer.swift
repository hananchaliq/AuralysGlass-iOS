import CoreGraphics
import CoreImage
import Foundation
import UIKit

/// Pure CoreGraphics + CoreImage (`CIPerspectiveTransform`) 3D Translucent Liquid Glass Poster Renderer for iOS.
/// Features:
/// - Pre-rendered `PreparedBackdrop` static cache (fast Live Photo & MP4 export + flat RAM via autoreleasepool)
/// - Natural translucent frosted glass cards softly inheriting photo tone + subtle album cover warmth
/// - Clean minimalist Aurora card layout (top-left logo + `Aurora`, `...`, square art, title/artist + outline heart, thin scrubber, `<< || >>`)
/// - Real feathered Subject Drop/Contact Shadow projected between 3D music cards and foreground cutout
/// - Subtle living parallax motion across background, 3D floating cards, and foreground subject cutout
/// - Permanent unremovable glossy Aurora watermark at TOP-CENTER
enum DepthPosterCoreRenderer {
    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    struct PreparedBackdrop: @unchecked Sendable {
        let size: CGSize
        let rawBackdropCG: CGImage?
        let baseWithVignetteCG: CGImage?
        let frostedBackdropCG: CGImage?
        let subjectShadowCG: CGImage?
    }

    struct RenderInput: Sendable {
        let aspect: LyricStoryAspect
        let customBG: CGImage?
        let subjectCutout: CGImage?
        let cards: [DepthCardItem]
        let emojis: [PosterEmojiItem]
        let artworks: [String: CGImage]
        let cardTheme: PosterCardTheme
        let bgBlur: Double
        let liquidIntensity: Double
        let glintIntensity: Double
        let subjectDepthShadow: Double
        let subjectPopOut: Bool
        let watermarkImage: CGImage?
        let cardIconImage: CGImage?
    }

    // MARK: - Natural Translucent Warmth Cover Color Extraction (Soft Frosted Glass Palette)

    static func dominantRGB(from cgImage: CGImage?) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        guard let cgImage else { return (0.72, 0.74, 0.78) }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (0.72, 0.74, 0.78)
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        var rSum: Double = 0
        var gSum: Double = 0
        var bSum: Double = 0
        var count: Double = 0
        for y in 2..<(side - 2) {
            for x in 2..<(side - 2) {
                let idx = (y * side + x) * 4
                rSum += Double(pixels[idx])
                gSum += Double(pixels[idx + 1])
                bSum += Double(pixels[idx + 2])
                count += 1
            }
        }
        guard count > 0 else { return (0.72, 0.74, 0.78) }
        // Natural airy warmth: softly inherits album cover hue without dark/muddy or clashing saturation
        let avgR = (rSum / count) / 255.0
        let avgG = (gSum / count) / 255.0
        let avgB = (bSum / count) / 255.0
        let luma = avgR * 0.299 + avgG * 0.587 + avgB * 0.114
        let softR = avgR * 0.48 + luma * 0.52
        let softG = avgG * 0.48 + luma * 0.52
        let softB = avgB * 0.48 + luma * 0.52
        let r = min(max(softR * 0.46 + 0.44, 0.46), 0.88)
        let g = min(max(softG * 0.46 + 0.43, 0.45), 0.88)
        let b = min(max(softB * 0.46 + 0.44, 0.46), 0.89)
        return (CGFloat(r), CGFloat(g), CGFloat(b))
    }

    static func themeBaseRGB(theme: PosterCardTheme, artwork: CGImage?) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        switch theme {
        case .auto: return dominantRGB(from: artwork)
        case .mocha: return (0.68, 0.56, 0.52)
        case .obsidian: return (0.20, 0.22, 0.28)
        case .midnight: return (0.34, 0.44, 0.66)
        case .forest: return (0.32, 0.52, 0.46)
        case .velvet: return (0.66, 0.38, 0.48)
        }
    }

    // MARK: - Pre-Render Flat Cards Once for 5x Faster Live Photo & MP4 Frame Loops

    static func prepareFlatCards(for input: RenderInput) -> [String: CGImage] {
        var cache: [String: CGImage] = [:]
        for card in input.cards.prefix(5) {
            if let flat = renderFlatLiquidCardCG(
                card: card,
                artwork: input.artworks[card.track.id],
                theme: input.cardTheme,
                liquidIntensity: input.liquidIntensity,
                cardIcon: input.cardIconImage
            ) {
                cache[card.id] = flat
            }
        }
        return cache
    }

    /// Rounded-rect pure-white alpha mask matching canonical `420×664` card silhouette for genuine backdrop blur clipping!
    private static let canonicalCardMaskCG: CGImage? = {
        let W: CGFloat = 420
        let H: CGFloat = 664
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: W, height: H), format: format)
        return renderer.image { _ in
            UIColor.white.setFill()
            UIBezierPath(roundedRect: CGRect(x: 2, y: 2, width: W - 4, height: H - 4), cornerRadius: 44).fill()
        }.cgImage
    }()

    /// Pre-baked Gaussian-soft feathered black shadow silhouette matching canonical `420×664` card (+76px soft penumbra pad).
    /// Guarantees full-strength 3D floating shadows on iOS without CoreGraphics shadow-alpha attenuation or white bleed!
    private static let shadowPad: CGFloat = 76
    private static let canonicalCardShadowCG: CGImage? = {
        let W: CGFloat = 420
        let H: CGFloat = 664
        let sw = W + shadowPad * 2
        let sh = H + shadowPad * 2
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: sw, height: sh), format: format)
        guard let baseCG = renderer.image(actions: { _ in
            UIColor.black.setFill()
            UIBezierPath(
                roundedRect: CGRect(x: shadowPad + 4, y: shadowPad + 4, width: W - 8, height: H - 8),
                cornerRadius: 44
            ).fill()
        }).cgImage else { return nil }
        let ci = CIImage(cgImage: baseCG)
            .applyingGaussianBlur(sigma: 24.0)
            .cropped(to: CGRect(x: 0, y: 0, width: sw, height: sh))
        return sharedCIContext.createCGImage(ci, from: CGRect(x: 0, y: 0, width: sw, height: sh))
    }()

    // MARK: - Pre-Render Static Backdrop + Frosted Glass Blur Once (5x-10x Faster Live Photo & MP4 Export!)

    static func prepareBackdrop(
        for input: RenderInput,
        targetSize: CGSize? = nil
    ) -> PreparedBackdrop {
        autoreleasepool {
            let size = targetSize ?? input.aspect.renderSize
            let W = max(2, Int(size.width.rounded()) / 2 * 2)
            let H = max(2, Int(size.height.rounded()) / 2 * 2)
            let wF = CGFloat(W)
            let hF = CGFloat(H)
            let snappedSize = CGSize(width: wF, height: hF)

            // 1. Rock-solid static base backdrop (zoom = 1.0, shift = 0 — ZERO screen distortion!)
            let rawBackdropCG = renderBackdropLayer(
                customBG: input.customBG,
                size: snappedSize,
                zoom: 1.0,
                shiftX: 0,
                shiftY: 0,
                blurRadius: input.bgBlur * (wF / 360.0)
            )

            // 2. Genuine Apple Liquid Glass frosted backdrop computed ONCE (Gaussian blur + soft vibrancy lift)
            let frostedBackdropCG: CGImage? = {
                guard let rawBackdropCG, input.liquidIntensity > 0.08 else { return nil }
                let blurSigma = max(14.0, (24.0 + input.liquidIntensity * 16.0) * Double(wF / 1080.0))
                let ci = CIImage(cgImage: rawBackdropCG)
                    .clampedToExtent()
                    .applyingGaussianBlur(sigma: blurSigma)
                    .cropped(to: CGRect(x: 0, y: 0, width: wF, height: hF))

                let lifted: CIImage
                if let cc = CIFilter(name: "CIColorControls") {
                    cc.setValue(ci, forKey: kCIInputImageKey)
                    cc.setValue(1.12, forKey: kCIInputSaturationKey)
                    cc.setValue(0.045, forKey: kCIInputBrightnessKey)
                    cc.setValue(0.97, forKey: kCIInputContrastKey)
                    lifted = cc.outputImage?.cropped(to: CGRect(x: 0, y: 0, width: wF, height: hF)) ?? ci
                } else {
                    lifted = ci
                }
                return sharedCIContext.createCGImage(lifted, from: CGRect(x: 0, y: 0, width: wF, height: hF))
            }()

            // 3. Bake airy daylight vignette onto static backdrop once
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: snappedSize, format: format)
            let baseWithVignetteCG = renderer.image { uiCtx in
                let ctx = uiCtx.cgContext
                let fullRect = CGRect(origin: .zero, size: snappedSize)
                if let rawBackdropCG {
                    UIImage(cgImage: rawBackdropCG).draw(in: fullRect)
                } else {
                    drawAtmosphericFallbackBackdrop(in: fullRect, ctx: ctx)
                }
                drawAiryVignette(in: fullRect, ctx: ctx)
            }.cgImage

            // 4. Pre-bake feathered black silhouette of foreground AI cutout for real 3D contact/drop shadow!
            let subjectShadowCG: CGImage? = {
                guard input.subjectPopOut, let cutout = input.subjectCutout else { return nil }
                return makeFeatheredSubjectShadow(cutout: cutout, canvasSize: snappedSize)
            }()

            return PreparedBackdrop(
                size: snappedSize,
                rawBackdropCG: rawBackdropCG,
                baseWithVignetteCG: baseWithVignetteCG,
                frostedBackdropCG: frostedBackdropCG,
                subjectShadowCG: subjectShadowCG
            )
        }
    }

    private static func drawAiryVignette(in rect: CGRect, ctx: CGContext) {
        if let vig = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [
                UIColor.black.withAlphaComponent(0.09).cgColor,
                UIColor.clear.cgColor,
                UIColor.black.withAlphaComponent(0.22).cgColor
            ] as CFArray,
            locations: [0.0, 0.52, 1.0]
        ) {
            ctx.drawLinearGradient(vig, start: .zero, end: CGPoint(x: 0, y: rect.height), options: [])
        }
    }

    private static func makeFeatheredSubjectShadow(cutout: CGImage, canvasSize: CGSize) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)
        guard let alphaCroppedCG = renderer.image(actions: { uiCtx in
            let ctx = uiCtx.cgContext
            ctx.interpolationQuality = .high
            drawCoverCropped(cgImage: cutout, in: CGRect(origin: .zero, size: canvasSize), blurRadius: 0, ctx: ctx)
        }).cgImage else { return nil }

        let alphaCI = CIImage(cgImage: alphaCroppedCG)
        let extent = CGRect(origin: .zero, size: canvasSize)
        // Zero out RGB channels to pure black while keeping exact cutout alpha matte
        guard let blackMatte = CIFilter(name: "CIColorMatrix") else { return nil }
        blackMatte.setValue(alphaCI, forKey: kCIInputImageKey)
        blackMatte.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputRVector")
        blackMatte.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputGVector")
        blackMatte.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputBVector")
        blackMatte.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
        guard let silhouette = blackMatte.outputImage else { return nil }

        let blurSigma = max(10.0, 22.0 * Double(canvasSize.width / 1080.0))
        let blurred = silhouette
            .applyingGaussianBlur(sigma: blurSigma)
            .cropped(to: extent)
        return sharedCIContext.createCGImage(blurred, from: extent)
    }

    // MARK: - Complete Poster Frame Render (1080p HD PNG / Genuine Apple Live Photo / 3D Floating MP4)

    static func renderFrame(
        input: RenderInput,
        targetSize: CGSize? = nil,
        animPhase: Double? = nil,
        preRenderedCards: [String: CGImage]? = nil,
        preparedBackdrop: PreparedBackdrop? = nil
    ) -> CGImage? {
        autoreleasepool {
            let size = targetSize ?? input.aspect.renderSize
            let W = max(2, Int(size.width.rounded()) / 2 * 2)
            let H = max(2, Int(size.height.rounded()) / 2 * 2)
            let wF = CGFloat(W)
            let hF = CGFloat(H)
            let snappedSize = CGSize(width: wF, height: hF)

            // Living 3D Depth Parallax Choreography (Live Photo + MP4):
            // - Background: subtle opposite micro-parallax (scale 1.024, tx/ty ±3pt)
            // - 1–5 Music Cards: smooth out-of-phase 3D levitation + tilt sway + traveling corner glint
            // - Foreground Subject Cutout + Real Contact Shadow: subtle living depth breathing
            //   (scale 1.016 + 0.010 * sin(theta), tx ±4pt, ty ±5pt, rot ±0.35°)
            // - Permanent Aurora Watermark stays crisp & locked at top-center
            let isLive = animPhase != nil
            let clampedPhase = min(max(animPhase ?? 0.0, 0.0), 1.0)
            let theta = clampedPhase * Double.pi * 2.0
            let liveFactor: Double = isLive ? 1.0 : 0.0

            let backdrop: PreparedBackdrop
            if let cached = preparedBackdrop,
               Int(cached.size.width) == W,
               Int(cached.size.height) == H {
                backdrop = cached
            } else {
                backdrop = prepareBackdrop(for: input, targetSize: snappedSize)
            }

            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: snappedSize, format: format)

            let uiImg = renderer.image { uiCtx in
                let ctx = uiCtx.cgContext
                ctx.interpolationQuality = .high
                let fullRect = CGRect(x: 0, y: 0, width: wF, height: hF)

                // 1. Background Photo + Subtle Counter-Parallax when Live
                if isLive, let rawBG = backdrop.rawBackdropCG {
                    let bgZoom: CGFloat = 1.024
                    let bgTx = CGFloat(-sin(theta) * 3.0) * (wF / 390.0)
                    let bgTy = CGFloat(-cos(theta) * 3.0) * (hF / 844.0)
                    let drawW = wF * bgZoom
                    let drawH = hF * bgZoom
                    let dst = CGRect(
                        x: (wF - drawW) * 0.5 + bgTx,
                        y: (hF - drawH) * 0.5 + bgTy,
                        width: drawW,
                        height: drawH
                    )
                    ctx.saveGState()
                    ctx.clip(to: fullRect)
                    UIImage(cgImage: rawBG).draw(in: dst)
                    ctx.restoreGState()
                    drawAiryVignette(in: fullRect, ctx: ctx)
                } else if let baseWithVignetteCG = backdrop.baseWithVignetteCG {
                    UIImage(cgImage: baseWithVignetteCG).draw(in: fullRect)
                } else {
                    drawAtmosphericFallbackBackdrop(in: fullRect, ctx: ctx)
                }

                // 2. Behind-Subject Emoji Stickers
                drawEmojis(input.emojis.filter { !$0.inFrontOfSubject }, canvasSize: snappedSize, phaseRad: theta, liveAmp: liveFactor, ctx: ctx)

                // 3. 1–5 Floating 3D Translucent Liquid Glass Music Cards
                let baseCardW: CGFloat = input.aspect == .square1x1 ? wF * 0.27 : (input.aspect == .feed4x5 ? wF * 0.32 : wF * 0.38)
                for (idx, card) in input.cards.prefix(5).enumerated() {
                    let normX = min(max(card.x, 0.06), 0.94)
                    let normY = min(max(card.y, 0.08), 0.94)
                    // Edge-safe attenuation keeps floating motion strictly within safe frame margins
                    let edgeMarginX = min(normX, 1.0 - normX)
                    let edgeMarginY = min(normY, 1.0 - normY)
                    let dampX = min(max((edgeMarginX - 0.14) / 0.12, 0.25), 1.0)
                    let dampY = min(max((edgeMarginY - 0.14) / 0.12, 0.35), 1.0)

                    let bobNorm = isLive ? sin(theta + Double(idx) * 1.65) : 0.0
                    let altitude = -bobNorm // +1 at peak lift, -1 at lowest dip
                    let floatY = CGFloat(isLive ? (bobNorm * 13.0 * Double(hF / 844.0) * dampY) : 0.0)
                    let floatX = CGFloat(isLive ? (cos(theta + Double(idx) * 1.25) * 4.5 * Double(wF / 390.0) * dampX) : 0.0)
                    let floatTiltY = isLive ? (sin(theta + Double(idx) * 1.15) * 5.2) : 0.0
                    let floatTiltX = isLive ? (cos(theta + Double(idx) * 0.95) * 3.8) : 0.0
                    let floatRotZ = isLive ? (sin(theta + Double(idx) * 1.40) * 1.6) : 0.0
                    let twinkle = isLive ? (0.84 + 0.16 * sin(theta * 2.0 + Double(idx) * 1.9)) : 1.0
                    let glintSlide = isLive ? (0.065 * sin(theta + Double(idx) * 1.35)) : 0.0

                    let flatCard: CGImage
                    if let cached = preRenderedCards?[card.id] {
                        flatCard = cached
                    } else if let rendered = renderFlatLiquidCardCG(
                        card: card,
                        artwork: input.artworks[card.track.id],
                        theme: input.cardTheme,
                        liquidIntensity: input.liquidIntensity,
                        cardIcon: input.cardIconImage
                    ) {
                        flatCard = rendered
                    } else {
                        continue
                    }

                    let cardW = baseCardW * CGFloat(card.scale)
                    let cardH = cardW * (664.0 / 420.0)
                    let center = CGPoint(x: wF * CGFloat(normX) + floatX, y: hF * CGFloat(normY) + floatY)

                    drawProjected3DGlassCard(
                        flatCard: flatCard,
                        frostedBackdrop: backdrop.frostedBackdropCG,
                        center: center,
                        size: CGSize(width: cardW, height: cardH),
                        canvasSize: snappedSize,
                        tiltXDeg: card.tiltX + floatTiltX,
                        tiltYDeg: card.tiltY + floatTiltY,
                        rotateZDeg: card.rotateZ + floatRotZ,
                        altitude: altitude,
                        liquidIntensity: input.liquidIntensity,
                        glintIntensity: input.glintIntensity * twinkle,
                        glintSlide: glintSlide,
                        ctx: ctx
                    )
                }

                // 4. Real Subject Drop/Contact Shadow (behind sharp foreground cutout, IN FRONT OF 3D cards!)
                //    + Refined Apple Vision Foreground Subject Cutout with subtle living depth breathing
                if input.subjectPopOut, let cutout = input.subjectCutout {
                    let fgScale: CGFloat = isLive ? CGFloat(1.016 + 0.010 * sin(theta)) : 1.0
                    let fgTx: CGFloat = isLive ? CGFloat(sin(theta) * 4.0) * (wF / 390.0) : 0
                    let fgTy: CGFloat = isLive ? CGFloat(cos(theta) * 5.0) * (hF / 844.0) : 0
                    let fgRotRad: CGFloat = isLive ? CGFloat(sin(theta) * 0.35 * Double.pi / 180.0) : 0

                    // 4a. Feathered silhouette drop/contact shadow (+8, +12 offset, blur ~22, alpha ~0.38)
                    let shadowAlpha = CGFloat(min(max(0.42 * input.subjectDepthShadow, 0.0), 0.50))
                    if shadowAlpha > 0.01, let shadowCG = backdrop.subjectShadowCG {
                        let offX = 8.0 * (wF / 390.0) * 0.65
                        let offY = 12.0 * (hF / 844.0) * 0.65
                        ctx.saveGState()
                        ctx.clip(to: fullRect)
                        ctx.translateBy(x: wF * 0.5 + fgTx + offX, y: hF * 0.5 + fgTy + offY)
                        if abs(fgRotRad) > 0.0001 { ctx.rotate(by: fgRotRad) }
                        if abs(fgScale - 1.0) > 0.0001 { ctx.scaleBy(x: fgScale, y: fgScale) }
                        let centeredRect = CGRect(x: -wF * 0.5, y: -hF * 0.5, width: wF, height: hF)
                        UIImage(cgImage: shadowCG).draw(in: centeredRect, blendMode: .normal, alpha: shadowAlpha)
                        ctx.restoreGState()
                    }

                    // 4b. Sharp Foreground AI Cutout
                    ctx.saveGState()
                    ctx.clip(to: fullRect)
                    ctx.translateBy(x: wF * 0.5 + fgTx, y: hF * 0.5 + fgTy)
                    if abs(fgRotRad) > 0.0001 { ctx.rotate(by: fgRotRad) }
                    if abs(fgScale - 1.0) > 0.0001 { ctx.scaleBy(x: fgScale, y: fgScale) }
                    let centeredRect = CGRect(x: -wF * 0.5, y: -hF * 0.5, width: wF, height: hF)
                    drawCoverCropped(cgImage: cutout, in: centeredRect, blurRadius: 0, ctx: ctx)
                    ctx.restoreGState()
                }

                // 5. Front-of-Subject Emoji Stickers
                drawEmojis(input.emojis.filter { $0.inFrontOfSubject }, canvasSize: snappedSize, phaseRad: theta, liveAmp: liveFactor, ctx: ctx)

                // 6. Permanent Unremovable Aurora App Icon Watermark at TOP-CENTER
                if let wm = input.watermarkImage {
                    let wmRatio = CGFloat(wm.height) / CGFloat(max(1, wm.width))
                    let wmW = min(wF * 0.22, (hF * 0.088) / max(0.1, wmRatio))
                    let wmH = wmW * wmRatio
                    let wmCenterY = max(wmH * 0.5 + hF * 0.024, hF * 0.068)
                    let wmRect = CGRect(x: (wF - wmW) * 0.5, y: wmCenterY - wmH * 0.5, width: wmW, height: wmH)
                    UIImage(cgImage: wm).draw(in: wmRect, blendMode: .normal, alpha: 0.96)
                }
            }

            return uiImg.cgImage
        }
    }

    // MARK: - Backdrop Layer Helper

    private static func renderBackdropLayer(
        customBG: CGImage?,
        size: CGSize,
        zoom: CGFloat,
        shiftX: CGFloat,
        shiftY: CGFloat,
        blurRadius: Double
    ) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { uiCtx in
            let ctx = uiCtx.cgContext
            ctx.interpolationQuality = .high
            let drawW = size.width * zoom
            let drawH = size.height * zoom
            let dst = CGRect(
                x: (size.width - drawW) * 0.5 + shiftX,
                y: (size.height - drawH) * 0.5 + shiftY,
                width: drawW,
                height: drawH
            )
            if let customBG {
                drawCoverCropped(cgImage: customBG, in: dst, blurRadius: blurRadius, ctx: ctx)
            } else {
                drawAtmosphericFallbackBackdrop(in: CGRect(origin: .zero, size: size), ctx: ctx)
            }
        }.cgImage
    }

    // MARK: - Canonical 420×664 Clean Minimalist Translucent Liquid Glass Aurora Card

    private static func renderFlatLiquidCardCG(
        card: DepthCardItem,
        artwork: CGImage?,
        theme: PosterCardTheme,
        liquidIntensity: Double,
        cardIcon: CGImage?
    ) -> CGImage? {
        let W: CGFloat = 420
        let H: CGFloat = 664
        let pad: CGFloat = 28
        let cornerR: CGFloat = 44

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: W, height: H), format: format)

        let cardImg = renderer.image { uiCtx in
            let ctx = uiCtx.cgContext
            let rect = CGRect(x: 2, y: 2, width: W - 4, height: H - 4)
            let cardPath = UIBezierPath(roundedRect: rect, cornerRadius: cornerR)

            let base = themeBaseRGB(theme: theme, artwork: artwork)
            let glass = CGFloat(min(max(liquidIntensity, 0.0), 1.0))

            // Natural airy frosted mist tint: low alpha lets real blurred photo tone shine cleanly through!
            let topAlpha = 0.15 + (1.0 - glass) * 0.30
            let botAlpha = 0.24 + (1.0 - glass) * 0.30

            ctx.saveGState()
            cardPath.addClip()

            if let fillGrad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [
                    UIColor(red: base.r, green: base.g, blue: base.b, alpha: topAlpha).cgColor,
                    UIColor(red: base.r * 0.84, green: base.g * 0.84, blue: base.b * 0.86, alpha: botAlpha).cgColor
                ] as CFArray,
                locations: [0.0, 1.0]
            ) {
                ctx.drawLinearGradient(fillGrad, start: .zero, end: CGPoint(x: W, y: H), options: [])
            }

            // Whisper-soft lower contrast veil so white controls stay legible without turning muddy
            if let readGrad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [
                    UIColor.clear.cgColor,
                    UIColor.black.withAlphaComponent(0.18).cgColor
                ] as CFArray,
                locations: [0.0, 1.0]
            ) {
                ctx.drawLinearGradient(readGrad, start: CGPoint(x: 0, y: H * 0.62), end: CGPoint(x: 0, y: H), options: [])
            }

            // Crystalline Apple Liquid Glass specular refraction sheen
            if let sheenGrad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [
                    UIColor.white.withAlphaComponent(0.36 * glass).cgColor,
                    UIColor.white.withAlphaComponent(0.11 * glass).cgColor,
                    UIColor.clear.cgColor,
                    UIColor.white.withAlphaComponent(0.14 * glass).cgColor
                ] as CFArray,
                locations: [0.0, 0.28, 0.66, 1.0]
            ) {
                ctx.drawLinearGradient(sheenGrad, start: .zero, end: CGPoint(x: W, y: H), options: [])
            }
            ctx.restoreGState()

            // Crisp Apple Liquid Glass Dual-Rim Specular Bevel
            ctx.saveGState()
            let innerRect = rect.insetBy(dx: 3.5, dy: 3.5)
            ctx.addPath(UIBezierPath(roundedRect: innerRect, cornerRadius: cornerR - 3).cgPath)
            ctx.setLineWidth(3.6)
            ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.16 * glass).cgColor)
            ctx.strokePath()

            ctx.addPath(cardPath.cgPath)
            ctx.setLineWidth(2.6)
            ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.62 + 0.26 * glass).cgColor)
            ctx.strokePath()
            ctx.restoreGState()

            // Clean Minimalist Header: [Mini Aurora Logo + "Aurora"] ... [...]
            let topBarY: CGFloat = 34
            if let icon = cardIcon {
                let iconRect = CGRect(x: pad, y: topBarY - 12, width: 24, height: 24)
                UIImage(cgImage: icon).draw(in: iconRect)
            }
            let brandAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 16.5, weight: .semibold),
                .foregroundColor: UIColor.white.withAlphaComponent(0.94)
            ]
            NSString(string: "Aurora").draw(at: CGPoint(x: pad + 31, y: topBarY - 9.5), withAttributes: brandAttrs)

            // Clean minimalist ellipsis ("...") on top right
            UIColor.white.withAlphaComponent(0.84).setFill()
            let dotD: CGFloat = 4.5
            for i in 0..<3 {
                let dx = W - pad - 24 + CGFloat(i) * 8.5
                ctx.fillEllipse(in: CGRect(x: dx, y: topBarY - dotD * 0.5, width: dotD, height: dotD))
            }

            // Square Rounded Album Cover (364 × 364) with Hairline Glass Specular Ring
            let artSide = W - pad * 2
            let artRect = CGRect(x: pad, y: 60, width: artSide, height: artSide)
            let artPath = UIBezierPath(roundedRect: artRect, cornerRadius: 22)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 18, color: UIColor.black.withAlphaComponent(0.28).cgColor)
            UIColor.white.withAlphaComponent(0.10).setFill()
            artPath.fill()
            ctx.restoreGState()

            ctx.saveGState()
            artPath.addClip()
            if let art = artwork {
                drawCoverCropped(cgImage: art, in: artRect, blurRadius: 0, ctx: ctx)
            } else {
                UIColor(white: 0.24, alpha: 1.0).setFill()
                ctx.fill(artRect)
            }
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(artPath.cgPath)
            ctx.setLineWidth(1.3)
            ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.26).cgColor)
            ctx.strokePath()
            ctx.restoreGState()

            // Track Header Row: Clean Title + Artist + Minimalist Outline Heart
            let metaTop: CGFloat = artRect.maxY + 22
            let textMaxW = W - pad * 2 - 46
            let para = NSMutableParagraphStyle()
            para.lineBreakMode = .byTruncatingTail

            let titleFont = UIFont.systemFont(ofSize: 24.5, weight: .bold)
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: titleFont,
                .foregroundColor: UIColor.white,
                .paragraphStyle: para
            ]
            NSString(string: card.track.title).draw(
                with: CGRect(x: pad, y: metaTop, width: textMaxW, height: titleFont.lineHeight),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                attributes: titleAttrs,
                context: nil
            )

            let artistFont = UIFont.systemFont(ofSize: 17, weight: .medium)
            let artistAttrs: [NSAttributedString.Key: Any] = [
                .font: artistFont,
                .foregroundColor: UIColor.white.withAlphaComponent(0.78),
                .paragraphStyle: para
            ]
            NSString(string: card.track.artist).draw(
                with: CGRect(x: pad, y: metaTop + 31, width: textMaxW, height: artistFont.lineHeight),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                attributes: artistAttrs,
                context: nil
            )

            drawMinimalHeartGlyph(center: CGPoint(x: W - pad - 16, y: metaTop + 26), size: 26, filled: card.liked, ctx: ctx)

            // Thin Clean White Scrubber + Tabular Timestamps
            let barY = metaTop + 74
            let barH: CGFloat = 4.6
            let barW = W - pad * 2
            let ratio = CGFloat(min(max(card.progressRatio, 0.06), 0.94))
            let fillW = barW * ratio

            UIColor.white.withAlphaComponent(0.26).setFill()
            UIBezierPath(roundedRect: CGRect(x: pad, y: barY, width: barW, height: barH), cornerRadius: barH / 2).fill()
            UIColor.white.withAlphaComponent(0.96).setFill()
            UIBezierPath(roundedRect: CGRect(x: pad, y: barY, width: fillW, height: barH), cornerRadius: barH / 2).fill()
            ctx.fillEllipse(in: CGRect(x: pad + fillW - 5.5, y: barY + barH / 2 - 5.5, width: 11, height: 11))

            let totalDur = max(60.0, card.track.durationSeconds)
            let elapsed = totalDur * Double(ratio)
            let remain = max(0, totalDur - elapsed)
            let timeAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 13.0, weight: .medium),
                .foregroundColor: UIColor.white.withAlphaComponent(0.74)
            ]
            NSString(string: formatMMSS(elapsed)).draw(at: CGPoint(x: pad, y: barY + 12), withAttributes: timeAttrs)
            let remStr = NSString(string: "-\(formatMMSS(remain))")
            let remW = remStr.size(withAttributes: timeAttrs).width
            remStr.draw(at: CGPoint(x: W - pad - remW, y: barY + 12), withAttributes: timeAttrs)

            // Clean Minimalist Transport Row: [ << ]   [ || ]   [ >> ]
            let ctrlY = barY + 68
            let midX = W * 0.5

            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 10, color: UIColor.black.withAlphaComponent(0.20).cgColor)
            UIColor.white.withAlphaComponent(0.96).setFill()

            // Center Pause (||)
            UIBezierPath(roundedRect: CGRect(x: midX - 13, y: ctrlY - 19, width: 9.5, height: 38), cornerRadius: 4.0).fill()
            UIBezierPath(roundedRect: CGRect(x: midX + 3.5, y: ctrlY - 19, width: 9.5, height: 38), cornerRadius: 4.0).fill()

            // Rewind (<<) & Fast-Forward (>>)
            drawMinimalDoubleChevron(center: CGPoint(x: midX - 96, y: ctrlY), h: 15, forward: false, ctx: ctx)
            drawMinimalDoubleChevron(center: CGPoint(x: midX + 96, y: ctrlY), h: 15, forward: true, ctx: ctx)
            ctx.restoreGState()
        }

        return cardImg.cgImage
    }

    // MARK: - True 3D Perspective Translucent Glass Card Projection + Real Backdrop Blur Clipping!

    private static func drawProjected3DGlassCard(
        flatCard: CGImage,
        frostedBackdrop: CGImage?,
        center: CGPoint,
        size: CGSize,
        canvasSize: CGSize,
        tiltXDeg: Double,
        tiltYDeg: Double,
        rotateZDeg: Double,
        altitude: Double = 0.0,
        liquidIntensity: Double,
        glintIntensity: Double,
        glintSlide: Double = 0.0,
        ctx: CGContext
    ) {
        let hw = Double(size.width) * 0.5
        let hh = Double(size.height) * 0.5
        let clampedTiltX = min(max(tiltXDeg, -38.0), 38.0)
        let clampedTiltY = min(max(tiltYDeg, -42.0), 42.0)
        let rx = clampedTiltX * Double.pi / 180.0
        let ry = clampedTiltY * Double.pi / 180.0
        let rz = rotateZDeg * Double.pi / 180.0
        let camDist = Double(max(canvasSize.width, canvasSize.height)) * 1.15

        func project(_ lx: Double, _ ly: Double) -> CGPoint {
            let x1 = lx * cos(rz) - ly * sin(rz)
            let y1 = lx * sin(rz) + ly * cos(rz)
            let x2 = x1 * cos(ry)
            let z2 = -x1 * sin(ry)
            let y3 = y1 * cos(rx) - z2 * sin(rx)
            let z3 = y1 * sin(rx) + z2 * cos(rx)
            let p = camDist / max(240.0, camDist - z3)
            return CGPoint(
                x: center.x + CGFloat(x2 * p),
                y: center.y + CGFloat(y3 * p)
            )
        }

        let pTL = project(-hw, -hh)
        let pTR = project(hw, -hh)
        let pBR = project(hw, hh)
        let pBL = project(-hw, hh)

        func toCI(_ pt: CGPoint) -> CIVector {
            CIVector(x: pt.x, y: canvasSize.height - pt.y)
        }

        guard let warpedCard = perspectiveWarp(cgImage: flatCard, tl: toCI(pTL), tr: toCI(pTR), br: toCI(pBR), bl: toCI(pBL), canvasH: canvasSize.height) else {
            return
        }

        // Step A: Dynamic Dual-Layer Pre-Baked Feathered 3D Floating Shadow (shifts opposite tiltY & softens with altitude!)
        let shadowOffsetX = CGFloat(-sin(ry)) * size.width * 0.10
        let shadowOffsetY = size.height * CGFloat(0.056 + altitude * 0.018)
        let ambientAlpha = CGFloat(min(max(0.48 - altitude * 0.08, 0.30), 0.56))
        let contactAlpha = CGFloat(min(max(0.22 - altitude * 0.04, 0.12), 0.28))
        let shadowScale = 1.0 + altitude * 0.032

        if let shadowSrc = canonicalCardShadowCG {
            let padW = Double(420.0 + shadowPad * 2.0) / 420.0
            let padH = Double(664.0 + shadowPad * 2.0) / 664.0
            let sHW = hw * padW * shadowScale
            let sHH = hh * padH * shadowScale
            let sTL = project(-sHW, -sHH)
            let sTR = project(sHW, -sHH)
            let sBR = project(sHW, sHH)
            let sBL = project(-sHW, sHH)
            if let warpedShadow = perspectiveWarp(
                cgImage: shadowSrc,
                tl: toCI(sTL),
                tr: toCI(sTR),
                br: toCI(sBR),
                bl: toCI(sBL),
                canvasH: canvasSize.height
            ) {
                // 1. Far ambient feathered floating penumbra
                let ambRect = warpedShadow.dstRect.offsetBy(dx: shadowOffsetX, dy: shadowOffsetY)
                UIImage(cgImage: warpedShadow.image).draw(in: ambRect, blendMode: .normal, alpha: ambientAlpha)

                // 2. Tighter near-contact 3D depth shadow right beneath glass slab
                let contactRect = warpedShadow.dstRect.offsetBy(dx: shadowOffsetX * 0.35, dy: size.height * 0.020)
                UIImage(cgImage: warpedShadow.image).draw(in: contactRect, blendMode: .normal, alpha: contactAlpha)
            }
        }

        // Real frosted blurred sky clipped INSIDE the exact 3D-projected rounded card!
        if let maskSrc = canonicalCardMaskCG,
           let warpedMask = perspectiveWarp(cgImage: maskSrc, tl: toCI(pTL), tr: toCI(pTR), br: toCI(pBR), bl: toCI(pBL), canvasH: canvasSize.height) {
            if let frostedBackdrop, liquidIntensity > 0.08 {
                let frostedClipped = compositeFrostedGlassBehindMask(
                    frostedBackdrop: frostedBackdrop,
                    warpedMask: warpedMask.image,
                    maskRect: warpedMask.dstRect,
                    canvasSize: canvasSize
                )
                if let frostedClipped {
                    UIImage(cgImage: frostedClipped).draw(in: warpedMask.dstRect, blendMode: .normal, alpha: CGFloat(min(1.0, 0.45 + liquidIntensity * 0.55)))
                }
            }
        }

        // Step B: Composite the translucent frosted Spotify Liquid Glass UI card right over the refracted blur!
        UIImage(cgImage: warpedCard.image).draw(in: warpedCard.dstRect)

        // Step C: Photographic Anamorphic Optical Lens Flare softly gliding along top-left glass corner!
        if glintIntensity > 0.04 {
            let flareCorner = project(-hw * (0.87 - glintSlide), -hh * (0.90 - abs(glintSlide) * 0.25))
            drawOpticalLensFlare(
                center: flareCorner,
                radius: size.width * 0.40 * CGFloat(0.65 + 0.35 * glintIntensity),
                alpha: CGFloat(min(1.0, glintIntensity)),
                angleDeg: rotateZDeg + 18.0,
                ctx: ctx
            )
        }
    }

    private static func perspectiveWarp(
        cgImage: CGImage,
        tl: CIVector,
        tr: CIVector,
        br: CIVector,
        bl: CIVector,
        canvasH: CGFloat
    ) -> (image: CGImage, dstRect: CGRect)? {
        let ci = CIImage(cgImage: cgImage)
        guard let filter = CIFilter(name: "CIPerspectiveTransform") else { return nil }
        filter.setValue(ci, forKey: kCIInputImageKey)
        filter.setValue(tl, forKey: "inputTopLeft")
        filter.setValue(tr, forKey: "inputTopRight")
        filter.setValue(br, forKey: "inputBottomRight")
        filter.setValue(bl, forKey: "inputBottomLeft")
        guard let outCI = filter.outputImage else { return nil }
        let ext = outCI.extent.integral
        guard ext.width > 2, ext.height > 2,
              let warpedCG = sharedCIContext.createCGImage(outCI, from: ext) else { return nil }
        let dstRect = CGRect(
            x: ext.origin.x,
            y: canvasH - ext.origin.y - ext.height,
            width: ext.width,
            height: ext.height
        )
        return (warpedCG, dstRect)
    }

    private static func compositeFrostedGlassBehindMask(
        frostedBackdrop: CGImage,
        warpedMask: CGImage,
        maskRect: CGRect,
        canvasSize: CGSize
    ) -> CGImage? {
        let cropRect = maskRect.intersection(CGRect(origin: .zero, size: canvasSize))
        guard cropRect.width > 2, cropRect.height > 2 else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: maskRect.size, format: format)
        return renderer.image { _ in
            // Draw warped white rounded-rect alpha silhouette first
            UIImage(cgImage: warpedMask).draw(in: CGRect(origin: .zero, size: maskRect.size))
            // Keep ONLY blurred backdrop pixels inside the card alpha (`.sourceIn` = exact top-down UIKit match!)
            let bgOffsetRect = CGRect(x: -maskRect.origin.x, y: -maskRect.origin.y, width: canvasSize.width, height: canvasSize.height)
            UIImage(cgImage: frostedBackdrop).draw(in: bgOffsetRect, blendMode: .sourceIn, alpha: 1.0)
        }.cgImage
    }

    // MARK: - True Photographic Anamorphic Optical Lens Flare (Razor-Thin Needles + Soft Misty Core, ZERO Gemini Diamond!)

    private static func drawOpticalLensFlare(
        center: CGPoint,
        radius: CGFloat,
        alpha: CGFloat,
        angleDeg: Double,
        ctx: CGContext
    ) {
        guard radius > 4, alpha > 0.02 else { return }
        ctx.saveGState()
        ctx.setBlendMode(.screen)

        // 1. Airy soft luminous mist bloom around the glass shoulder
        if let mistGrad = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [
                UIColor.white.withAlphaComponent(0.95 * alpha).cgColor,
                UIColor.white.withAlphaComponent(0.46 * alpha).cgColor,
                UIColor.white.withAlphaComponent(0.14 * alpha).cgColor,
                UIColor.clear.cgColor
            ] as CFArray,
            locations: [0.0, 0.22, 0.54, 1.0]
        ) {
            ctx.drawRadialGradient(
                mistGrad,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: radius * 0.44,
                options: []
            )
        }

        // 2. Razor-thin tapered optical star-filter needle beams (long primary + perpendicular secondary + whisper diagonal)
        let rad = CGFloat(angleDeg * Double.pi / 180.0)
        drawTaperedLightNeedle(center: center, halfLen: radius * 1.08, maxHalfWidth: max(1.1, radius * 0.015), angle: rad, alpha: 0.96 * alpha, ctx: ctx)
        drawTaperedLightNeedle(center: center, halfLen: radius * 0.86, maxHalfWidth: max(1.0, radius * 0.013), angle: rad + .pi * 0.5, alpha: 0.90 * alpha, ctx: ctx)
        drawTaperedLightNeedle(center: center, halfLen: radius * 0.40, maxHalfWidth: max(0.7, radius * 0.008), angle: rad + .pi * 0.25, alpha: 0.34 * alpha, ctx: ctx)
        drawTaperedLightNeedle(center: center, halfLen: radius * 0.40, maxHalfWidth: max(0.7, radius * 0.008), angle: rad - .pi * 0.25, alpha: 0.34 * alpha, ctx: ctx)

        ctx.restoreGState()
    }

    private static func drawTaperedLightNeedle(
        center: CGPoint,
        halfLen: CGFloat,
        maxHalfWidth: CGFloat,
        angle: CGFloat,
        alpha: CGFloat,
        ctx: CGContext
    ) {
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle)

        // Needle silhouette: razor-thin diamond taper with feather linear gradient along its length
        let needle = UIBezierPath()
        needle.move(to: CGPoint(x: -halfLen, y: 0))
        needle.addLine(to: CGPoint(x: 0, y: -maxHalfWidth))
        needle.addLine(to: CGPoint(x: halfLen, y: 0))
        needle.addLine(to: CGPoint(x: 0, y: maxHalfWidth))
        needle.close()
        needle.addClip()

        if let beamGrad = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [
                UIColor.clear.cgColor,
                UIColor.white.withAlphaComponent(0.32 * alpha).cgColor,
                UIColor.white.withAlphaComponent(alpha).cgColor,
                UIColor.white.withAlphaComponent(0.32 * alpha).cgColor,
                UIColor.clear.cgColor
            ] as CFArray,
            locations: [0.0, 0.28, 0.5, 0.72, 1.0]
        ) {
            ctx.drawLinearGradient(
                beamGrad,
                start: CGPoint(x: -halfLen, y: 0),
                end: CGPoint(x: halfLen, y: 0),
                options: []
            )
        }
        ctx.restoreGState()
    }

    // MARK: - Minimalist Aurora Card Vector Icon Helpers

    private static func drawMinimalHeartGlyph(center: CGPoint, size s: CGFloat, filled: Bool, ctx: CGContext) {
        let half = s * 0.5
        let path = UIBezierPath()
        let topY = center.y - half * 0.26
        path.move(to: CGPoint(x: center.x, y: center.y + half * 0.78))
        path.addCurve(
            to: CGPoint(x: center.x - half, y: topY),
            controlPoint1: CGPoint(x: center.x - half * 0.62, y: center.y + half * 0.34),
            controlPoint2: CGPoint(x: center.x - half, y: center.y + half * 0.10)
        )
        path.addCurve(
            to: CGPoint(x: center.x, y: center.y - half * 0.36),
            controlPoint1: CGPoint(x: center.x - half, y: center.y - half * 0.82),
            controlPoint2: CGPoint(x: center.x - half * 0.14, y: center.y - half * 0.86)
        )
        path.addCurve(
            to: CGPoint(x: center.x + half, y: topY),
            controlPoint1: CGPoint(x: center.x + half * 0.14, y: center.y - half * 0.86),
            controlPoint2: CGPoint(x: center.x + half, y: center.y - half * 0.82)
        )
        path.addCurve(
            to: CGPoint(x: center.x, y: center.y + half * 0.78),
            controlPoint1: CGPoint(x: center.x + half, y: center.y + half * 0.10),
            controlPoint2: CGPoint(x: center.x + half * 0.62, y: center.y + half * 0.34)
        )
        path.close()

        ctx.saveGState()
        if filled {
            UIColor.white.withAlphaComponent(0.92).setFill()
            path.fill()
        } else {
            UIColor.white.withAlphaComponent(0.84).setStroke()
            path.lineWidth = 2.4
            path.lineJoinStyle = .round
            path.stroke()
        }
        ctx.restoreGState()
    }

    private static func drawMinimalDoubleChevron(center: CGPoint, h: CGFloat, forward: Bool, ctx: CGContext) {
        let dir: CGFloat = forward ? 1 : -1
        let offset = h * 0.56 * dir
        for step in [-0.5, 0.5] as [CGFloat] {
            let cx = center.x + offset * step
            let tri = UIBezierPath()
            tri.move(to: CGPoint(x: cx + h * 0.58 * dir, y: center.y))
            tri.addLine(to: CGPoint(x: cx - h * 0.58 * dir, y: center.y - h * 0.74))
            tri.addLine(to: CGPoint(x: cx - h * 0.58 * dir, y: center.y + h * 0.74))
            tri.close()
            tri.fill()
        }
    }

    // MARK: - General Helpers

    private static func drawCoverCropped(cgImage: CGImage, in dst: CGRect, blurRadius: Double, ctx: CGContext) {
        let imgW = CGFloat(cgImage.width)
        let imgH = CGFloat(cgImage.height)
        guard imgW > 0, imgH > 0 else { return }

        let scale = max(dst.width / imgW, dst.height / imgH)
        let drawW = imgW * scale
        let drawH = imgH * scale
        let drawRect = CGRect(
            x: dst.midX - drawW * 0.5,
            y: dst.midY - drawH * 0.5,
            width: drawW,
            height: drawH
        )

        ctx.saveGState()
        ctx.clip(to: dst)
        if blurRadius >= 1.0 {
            let ci = CIImage(cgImage: cgImage)
                .clampedToExtent()
                .applyingGaussianBlur(sigma: blurRadius * 0.55)
                .cropped(to: CGRect(x: 0, y: 0, width: imgW, height: imgH))
            if let blurredCG = sharedCIContext.createCGImage(ci, from: ci.extent) {
                UIImage(cgImage: blurredCG).draw(in: drawRect)
                ctx.restoreGState()
                return
            }
        }
        UIImage(cgImage: cgImage).draw(in: drawRect)
        ctx.restoreGState()
    }

    private static func drawAtmosphericFallbackBackdrop(in rect: CGRect, ctx: CGContext) {
        if let grad = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [
                UIColor(red: 0.44, green: 0.54, blue: 0.72, alpha: 1.0).cgColor,
                UIColor(red: 0.58, green: 0.64, blue: 0.76, alpha: 1.0).cgColor,
                UIColor(red: 0.24, green: 0.29, blue: 0.39, alpha: 1.0).cgColor
            ] as CFArray,
            locations: [0.0, 0.52, 1.0]
        ) {
            ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: rect.height), options: [])
        }
    }

    private static func drawEmojis(_ items: [PosterEmojiItem], canvasSize: CGSize, phaseRad: Double, liveAmp: Double, ctx: CGContext) {
        for em in items {
            let bob = CGFloat(sin(phaseRad + em.x * 6.0) * 10.0 * liveAmp) * (canvasSize.height / 1920.0)
            let x = canvasSize.width * CGFloat(em.x)
            let y = canvasSize.height * CGFloat(em.y) + bob
            let fontSize = canvasSize.width * 0.098 * CGFloat(em.scale)
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: fontSize)]
            let ns = NSString(string: em.emoji)
            let sz = ns.size(withAttributes: attrs)

            ctx.saveGState()
            ctx.translateBy(x: x, y: y)
            ctx.rotate(by: CGFloat(em.rotation * Double.pi / 180.0))
            ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 12, color: UIColor.black.withAlphaComponent(0.32).cgColor)
            ns.draw(at: CGPoint(x: -sz.width * 0.5, y: -sz.height * 0.5), withAttributes: attrs)
            ctx.restoreGState()
        }
    }

    private static func formatMMSS(_ sec: Double) -> String {
        let total = max(0, Int(sec.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
