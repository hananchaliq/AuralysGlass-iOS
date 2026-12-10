import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers
import Vision

enum PosterExportError: LocalizedError {
    case invalidPosterImage
    case audioUnavailable
    case photoLibraryDenied
    case videoWriterFailed(String)
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidPosterImage:
            return "Gagal merender gambar poster."
        case .audioUnavailable:
            return "Stream musik tidak dapat diunduh untuk video. Unduh lagu offline dulu atau pilih format Poster HD (PNG)."
        case .photoLibraryDenied:
            return "Izin Galeri Foto ditolak. Aktifkan akses Foto di Pengaturan iOS untuk menyimpan Live Photo."
        case .videoWriterFailed(let detail):
            return "Gagal membuat video poster: \(detail)"
        case .exportFailed(let detail):
            return "Gagal menggabungkan musik ke video: \(detail)"
        }
    }
}

/// Native iOS Auvalys Poster Studio Engine:
/// 1. On-device Apple Vision Subject Cutout (`VNGenerateForegroundInstanceMaskRequest`) for viral TikTok Depth Effect
/// 2. H.264 30fps Vertical Video + Trimmed Real AAC Song Snippet (`.mp4`) ready for TikTok / IG Reels / WA Status!
enum PosterVideoExporter {
    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    // MARK: - On-Device Apple Vision Foreground Subject Cutout (iOS 17+ 2-Stage Neural Pipeline)

    /// Normalizes EXIF orientation to `.up`, `scale = 1.0`, and bounds max edge to `maxDimension`
    /// so `customBG` and `subjectCutout` ALWAYS share pixel-exact dimensions & alignment.
    static func normalizedPhoto(_ image: UIImage, maxDimension: CGFloat = 1920) -> UIImage {
        guard let cg = normalizedCGImage(from: image, maxDimension: maxDimension) else { return image }
        return UIImage(cgImage: cg, scale: 1.0, orientation: .up)
    }

    static func extractForegroundSubject(from image: UIImage) async -> UIImage? {
        guard let cgImage = normalizedCGImage(from: image, maxDimension: 1920) else { return nil }

        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            if Task.isCancelled { return nil }
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

            // Stage 1: Apple Vision Salient Foreground Instance Mask (retains held props like phones!)
            // + Hole-Preserving Cinema Edge Refinement (subtle choke 0.55 + silky feather 0.95 + interior hole lock!)
            let instanceReq = VNGenerateForegroundInstanceMaskRequest()
            do {
                try handler.perform([instanceReq])
                if Task.isCancelled { return nil }
                if let result = instanceReq.results?.first, !result.allInstances.isEmpty {
                    let rawMaskBuffer = try result.generateScaledMaskForImage(
                        forInstances: result.allInstances,
                        from: handler
                    )
                    if let refinedCG = applyRefinedAlphaMatte(
                        to: cgImage,
                        rawMaskBuffer: rawMaskBuffer,
                        chokeRadius: 0.55,
                        featherSigma: 0.95
                    ), hasMeaningfulForeground(in: refinedCG) {
                        return UIImage(cgImage: refinedCG, scale: 1.0, orientation: .up)
                    }
                }
            } catch {
                // Fall through cleanly to Stage 2 distant-person segmentation
            }

            if Task.isCancelled { return nil }

            // Stage 2: Accurate Person Segmentation fallback (catches distant full-body subjects in wide landscapes!)
            let personReq = VNGeneratePersonSegmentationRequest()
            personReq.qualityLevel = .accurate
            personReq.outputPixelFormat = kCVPixelFormatType_OneComponent8
            do {
                try handler.perform([personReq])
                if Task.isCancelled { return nil }
                guard let maskObs = personReq.results?.first else { return nil }
                if let refinedCG = applyRefinedAlphaMatte(
                    to: cgImage,
                    rawMaskBuffer: maskObs.pixelBuffer,
                    chokeRadius: 0.55,
                    featherSigma: 0.95
                ), hasMeaningfulForeground(in: refinedCG) {
                    return UIImage(cgImage: refinedCG, scale: 1.0, orientation: .up)
                }
                return nil
            } catch {
                return nil
            }
        }.value
    }

    /// Hole-Preserving CoreImage alpha matte refiner:
    /// 1. Scales the Vision mask cleanly with linear interpolation to exact photo dimensions
    /// 2. Applies subtle inward anti-halo choke (`CIMorphologyMinimum`, radius `0.55`) — never dilates holes shut!
    /// 3. Builds an interior-hole guard so transparent gaps (e.g. arm-to-torso gaps on anime/Free Fire characters) stay crisp
    /// 4. Applies silky feather (`CIGaussianBlur`, sigma `0.95`) + edge-preserving alpha curve, intersected via `CIMinimumCompositing`
    ///    with the hole guard so Gaussian blur never bleeds foreground opacity into interior holes
    /// 5. Composites via `CIBlendWithMask` over pure transparent alpha!
    private static func applyRefinedAlphaMatte(
        to sourceCG: CGImage,
        rawMaskBuffer: CVPixelBuffer,
        chokeRadius: Double,
        featherSigma: Double
    ) -> CGImage? {
        let origCI = CIImage(cgImage: sourceCG)
        let rawMaskCI = CIImage(cvPixelBuffer: rawMaskBuffer)
        let scaleX = origCI.extent.width / max(1, rawMaskCI.extent.width)
        let scaleY = origCI.extent.height / max(1, rawMaskCI.extent.height)

        var chokedMask = rawMaskCI
            .samplingLinear()
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            .clampedToExtent()

        // Subtle inward anti-halo choke strips bright sky/cyan fringe without closing interior transparent gaps
        if chokeRadius > 0.05, let choke = CIFilter(name: "CIMorphologyMinimum") {
            choke.setValue(chokedMask, forKey: kCIInputImageKey)
            choke.setValue(chokeRadius, forKey: kCIInputRadiusKey)
            if let choked = choke.outputImage {
                chokedMask = choked.cropped(to: origCI.extent)
            }
        } else {
            chokedMask = chokedMask.cropped(to: origCI.extent)
        }

        // Hole-preservation guard: locks true interior background gaps (alpha <= ~0.06) to 0.0
        // while keeping anti-aliased foreground edges (>= 0.45) near 1.0 so blur can't seal arm-to-torso holes
        var holeGuard = chokedMask
        if let guardMatrix = CIFilter(name: "CIColorMatrix") {
            guardMatrix.setValue(chokedMask, forKey: kCIInputImageKey)
            guardMatrix.setValue(CIVector(x: 2.15, y: 0, z: 0, w: 0), forKey: "inputRVector")
            guardMatrix.setValue(CIVector(x: 0, y: 2.15, z: 0, w: 0), forKey: "inputGVector")
            guardMatrix.setValue(CIVector(x: 0, y: 0, z: 2.15, w: 0), forKey: "inputBVector")
            guardMatrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 1.0), forKey: "inputAVector")
            guardMatrix.setValue(CIVector(x: -0.12, y: -0.12, z: -0.12, w: 0), forKey: "inputBiasVector")
            if let guarded = guardMatrix.outputImage?.cropped(to: origCI.extent) {
                if let clamp = CIFilter(name: "CIColorClamp") {
                    clamp.setValue(guarded, forKey: kCIInputImageKey)
                    clamp.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputMinComponents")
                    clamp.setValue(CIVector(x: 1, y: 1, z: 1, w: 1), forKey: "inputMaxComponents")
                    holeGuard = clamp.outputImage?.cropped(to: origCI.extent) ?? guarded
                } else {
                    holeGuard = guarded
                }
            }
        }

        // Silky sub-pixel edge feathering
        var refinedMask = chokedMask
            .clampedToExtent()
            .applyingGaussianBlur(sigma: featherSigma)
            .cropped(to: origCI.extent)

        // Edge-preserving alpha curve (keeps soft anti-aliased edge while clearing faint dust)
        if let curve = CIFilter(name: "CIColorMatrix") {
            curve.setValue(refinedMask, forKey: kCIInputImageKey)
            curve.setValue(CIVector(x: 1.22, y: 0, z: 0, w: 0), forKey: "inputRVector")
            curve.setValue(CIVector(x: 0, y: 1.22, z: 0, w: 0), forKey: "inputGVector")
            curve.setValue(CIVector(x: 0, y: 0, z: 1.22, w: 0), forKey: "inputBVector")
            curve.setValue(CIVector(x: 0, y: 0, z: 0, w: 1.0), forKey: "inputAVector")
            curve.setValue(CIVector(x: -0.11, y: -0.11, z: -0.11, w: 0), forKey: "inputBiasVector")
            if let curved = curve.outputImage?.cropped(to: origCI.extent) {
                if let clamp = CIFilter(name: "CIColorClamp") {
                    clamp.setValue(curved, forKey: kCIInputImageKey)
                    clamp.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputMinComponents")
                    clamp.setValue(CIVector(x: 1, y: 1, z: 1, w: 1), forKey: "inputMaxComponents")
                    refinedMask = clamp.outputImage?.cropped(to: origCI.extent) ?? curved
                } else {
                    refinedMask = curved
                }
            }
        }

        // Prevent Gaussian blur from bleeding into interior transparent holes
        if let minFilter = CIFilter(name: "CIMinimumCompositing") {
            minFilter.setValue(refinedMask, forKey: kCIInputImageKey)
            minFilter.setValue(holeGuard, forKey: kCIInputBackgroundImageKey)
            if let preserved = minFilter.outputImage?.cropped(to: origCI.extent) {
                refinedMask = preserved
            }
        }

        let clearBG = CIImage(color: .clear).cropped(to: origCI.extent)
        guard let blend = CIFilter(name: "CIBlendWithMask") else { return nil }
        blend.setValue(origCI, forKey: kCIInputImageKey)
        blend.setValue(clearBG, forKey: kCIInputBackgroundImageKey)
        blend.setValue(refinedMask, forKey: kCIInputMaskImageKey)

        guard let maskedCI = blend.outputImage?.cropped(to: origCI.extent) else { return nil }
        return sharedCIContext.createCGImage(maskedCI, from: origCI.extent)
    }

    private static func hasMeaningfulForeground(in cgImage: CGImage) -> Bool {
        let w = 24
        let h = 24
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &buf,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return true }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        var opaque = 0
        for i in stride(from: 3, to: buf.count, by: 4) {
            if buf[i] > 40 { opaque += 1 }
        }
        let ratio = Double(opaque) / Double(w * h)
        return ratio >= 0.012 && ratio <= 0.96
    }

    private static func normalizedCGImage(from image: UIImage, maxDimension: CGFloat? = nil) -> CGImage? {
        let pixelW = image.size.width * image.scale
        let pixelH = image.size.height * image.scale
        guard pixelW > 1, pixelH > 1 else { return nil }

        var targetSize = CGSize(width: pixelW, height: pixelH)
        if let maxDim = maxDimension, max(pixelW, pixelH) > maxDim {
            let ratio = maxDim / max(pixelW, pixelH)
            targetSize = CGSize(
                width: max(1, (pixelW * ratio).rounded()),
                height: max(1, (pixelH * ratio).rounded())
            )
        } else if image.imageOrientation == .up, let cg = image.cgImage {
            return cg
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let normalized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return normalized.cgImage
    }

    // MARK: - Export Animated Poster Video + Real Song Audio Clip (.mp4)

    static func exportPosterVideoWithMusic(
        posterImage: UIImage,
        track: Track,
        clipStartSeconds: Double,
        clipDurationSeconds: Double = 12.0,
        localAudioURL: URL?,
        session: YTMusicSession?,
        quality: AudioQuality,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        guard let posterCG = normalizedCGImage(from: posterImage) else {
            throw PosterExportError.invalidPosterImage
        }

        let safeDuration = max(6.0, min(15.0, clipDurationSeconds))
        let fps: Int32 = 30
        let width = max(540, (posterCG.width / 2) * 2) // H.264 strictly requires even dimensions
        let height = max(680, (posterCG.height / 2) * 2)

        onProgress(0.08)

        // 1) Resolve local audio source concurrently (offline .m4a OR quick temp stream download)
        let audioTask = Task<URL?, Never> {
            await resolveLocalAudioFile(
                track: track,
                existingLocalURL: localAudioURL,
                session: session,
                quality: quality
            )
        }

        // 2) Render smooth 30fps H.264 silent video with subtle breathing Ken Burns zoom & animated progress bar
        let silentVideoURL: URL
        do {
            silentVideoURL = try await renderAnimatedPosterVideo(
                posterCG: posterCG,
                width: width,
                height: height,
                fps: fps,
                durationSeconds: safeDuration,
                onProgress: { videoFrac in
                    onProgress(0.10 + videoFrac * 0.62)
                }
            )
        } catch {
            // Clean up any temp downloaded audio even if video encoding fails
            audioTask.cancel()
            if localAudioURL == nil, let tempAudio = await audioTask.value {
                try? FileManager.default.removeItem(at: tempAudio)
            }
            throw error
        }

        let audioResult = await audioTask.value
        let shouldDeleteTempAudio = (localAudioURL == nil)
        defer {
            try? FileManager.default.removeItem(at: silentVideoURL)
            if shouldDeleteTempAudio, let tempAudio = audioResult {
                try? FileManager.default.removeItem(at: tempAudio)
            }
        }

        onProgress(0.76)

        guard let audioURL = audioResult else {
            throw PosterExportError.audioUnavailable
        }

        // 3) Mux H.264 video + trimmed AAC music clip (with smooth fade-in / fade-out) into final .mp4
        let finalURL = try await muxVideoAndAudio(
            videoURL: silentVideoURL,
            audioURL: audioURL,
            audioStartSeconds: max(0, clipStartSeconds),
            durationSeconds: safeDuration,
            trackTitle: track.title
        )
        onProgress(1.0)
        return finalURL
    }

    private static func resolveLocalAudioFile(
        track: Track,
        existingLocalURL: URL?,
        session: YTMusicSession?,
        quality: AudioQuality
    ) async -> URL? {
        if let existingLocalURL, FileManager.default.fileExists(atPath: existingLocalURL.path) {
            return existingLocalURL
        }

        guard let stream = try? await StreamExtractor.shared.resolveStream(
            videoId: track.id,
            quality: quality,
            session: session,
            forceRefresh: false
        ), !stream.isHLS else {
            return nil
        }

        var request = URLRequest(url: stream.url)
        request.setValue(stream.userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 35

        guard let (tempURL, response) = try? await URLSession.shared.download(for: request) else {
            return nil
        }
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            try? FileManager.default.removeItem(at: tempURL)
            return nil
        }

        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("aurora_clip_src_\(UUID().uuidString).m4a")
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.moveItem(at: tempURL, to: dest)
            // Normalize fragmented MP4 moov header so AVAsset duration & trim range are exact 1.0x!
            MP4DurationNormalizer.normalizeFragmentedMP4File(at: dest)
            return dest
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            return nil
        }
    }

    private static func renderAnimatedPosterVideo(
        posterCG: CGImage,
        width: Int,
        height: Int,
        fps: Int32,
        durationSeconds: Double,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        try await Task.detached(priority: .userInitiated) { () throws -> URL in
            let outputURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("aurora_poster_silent_\(UUID().uuidString).mp4")
            try? FileManager.default.removeItem(at: outputURL)

            let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
            let videoSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: 5_200_000,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
                ]
            ]

            let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            writerInput.expectsMediaDataInRealTime = false

            let pixelAttrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
            ]
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: writerInput,
                sourcePixelBufferAttributes: pixelAttrs
            )

            guard writer.canAdd(writerInput) else {
                throw PosterExportError.videoWriterFailed("Tidak dapat menambahkan track video.")
            }
            writer.add(writerInput)

            guard writer.startWriting() else {
                throw PosterExportError.videoWriterFailed(writer.error?.localizedDescription ?? "startWriting gagal")
            }
            writer.startSession(atSourceTime: .zero)

            let totalFrames = max(1, Int((durationSeconds * Double(fps)).rounded()))
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            let canvasW = CGFloat(width)
            let canvasH = CGFloat(height)
            let trackBgColor = UIColor.white.withAlphaComponent(0.24).cgColor
            let trackFgColor = UIColor(red: 0.42, green: 0.88, blue: 1.0, alpha: 0.96).cgColor

            for frameIdx in 0..<totalFrames {
                while !writerInput.isReadyForMoreMediaData {
                    if Task.isCancelled {
                        writer.cancelWriting()
                        throw CancellationError()
                    }
                    guard writer.status == .writing else {
                        throw PosterExportError.videoWriterFailed(writer.error?.localizedDescription ?? "Encoder berhenti.")
                    }
                    try await Task.sleep(nanoseconds: 5_000_000)
                }

                let appended: Bool = try autoreleasepool {
                    guard let pool = adaptor.pixelBufferPool else {
                        throw PosterExportError.videoWriterFailed("Pixel buffer pool tidak tersedia.")
                    }
                    var pbOut: CVPixelBuffer?
                    guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pbOut) == kCVReturnSuccess,
                          let pixelBuffer = pbOut else {
                        throw PosterExportError.videoWriterFailed("Gagal membuat frame video.")
                    }

                    CVPixelBufferLockBaseAddress(pixelBuffer, [])
                    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

                    if let baseAddr = CVPixelBufferGetBaseAddress(pixelBuffer),
                       let ctx = CGContext(
                            data: baseAddr,
                            width: width,
                            height: height,
                            bitsPerComponent: 8,
                            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                            space: colorSpace,
                            bitmapInfo: bitmapInfo
                       ) {
                        ctx.interpolationQuality = .high
                        let t = Double(frameIdx) / Double(max(1, totalFrames - 1))

                        // Subtle living breathing zoom (1.00 -> 1.042 -> 1.00 smooth ease)
                        let zoom = CGFloat(1.0 + 0.042 * sin(t * Double.pi))
                        let drawW = canvasW * zoom
                        let drawH = canvasH * zoom
                        let drawRect = CGRect(
                            x: (canvasW - drawW) * 0.5,
                            y: (canvasH - drawH) * 0.5,
                            width: drawW,
                            height: drawH
                        )
                        ctx.draw(posterCG, in: drawRect)

                        // Sleek animated progress bar along the bottom edge (TikTok music reel cue)
                        let barMargin = canvasW * 0.09
                        let barW = canvasW - barMargin * 2
                        let barH: CGFloat = 5.0
                        let barY: CGFloat = 28.0
                        ctx.setFillColor(trackBgColor)
                        let bgPath = CGPath(
                            roundedRect: CGRect(x: barMargin, y: barY, width: barW, height: barH),
                            cornerWidth: 2.5,
                            cornerHeight: 2.5,
                            transform: nil
                        )
                        ctx.addPath(bgPath)
                        ctx.fillPath()

                        ctx.setFillColor(trackFgColor)
                        let activeW = max(barH, barW * CGFloat(t))
                        let fgPath = CGPath(
                            roundedRect: CGRect(x: barMargin, y: barY, width: activeW, height: barH),
                            cornerWidth: 2.5,
                            cornerHeight: 2.5,
                            transform: nil
                        )
                        ctx.addPath(fgPath)
                        ctx.fillPath()
                    }

                    let pts = CMTime(value: CMTimeValue(frameIdx), timescale: fps)
                    return adaptor.append(pixelBuffer, withPresentationTime: pts)
                }

                if !appended {
                    throw PosterExportError.videoWriterFailed(writer.error?.localizedDescription ?? "append frame gagal")
                }

                if frameIdx % 10 == 0 {
                    onProgress(Double(frameIdx) / Double(totalFrames))
                }
            }

            writerInput.markAsFinished()
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                writer.finishWriting {
                    continuation.resume()
                }
            }

            if writer.status != .completed {
                throw PosterExportError.videoWriterFailed(writer.error?.localizedDescription ?? "finishWriting gagal")
            }
            return outputURL
        }.value
    }

    private static func muxVideoAndAudio(
        videoURL: URL,
        audioURL: URL,
        audioStartSeconds: Double,
        durationSeconds: Double,
        trackTitle: String
    ) async throws -> URL {
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: audioURL)

        let videoTracks = try await videoAsset.loadTracks(withMediaType: .video)
        let videoDuration = try await videoAsset.load(.duration)

        guard let sourceVideo = videoTracks.first,
              let compVideo = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
              ) else {
            throw PosterExportError.exportFailed("Track video tidak ditemukan.")
        }

        let audioTracks = try await audioAsset.loadTracks(withMediaType: .audio)
        let totalAudioDur = try await audioAsset.load(.duration)
        guard let sourceAudio = audioTracks.first,
              totalAudioDur.seconds > 1.0,
              let compAudio = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
              ) else {
            throw PosterExportError.audioUnavailable
        }

        let maxStart = max(0, totalAudioDur.seconds - 2.0)
        let clampedStart = min(max(0, audioStartSeconds), maxStart)
        let availableAudio = max(1.0, totalAudioDur.seconds - clampedStart)
        let finalDurationSec = min(videoDuration.seconds, min(durationSeconds, availableAudio))
        let finalDuration = CMTime(seconds: finalDurationSec, preferredTimescale: 600)

        try compVideo.insertTimeRange(CMTimeRange(start: .zero, duration: finalDuration), of: sourceVideo, at: .zero)
        let audioRange = CMTimeRange(
            start: CMTime(seconds: clampedStart, preferredTimescale: 600),
            duration: finalDuration
        )
        try compAudio.insertTimeRange(audioRange, of: sourceAudio, at: .zero)

        // Silky 0.45s fade-in and 0.75s fade-out so TikTok / IG Story loops smoothly!
        let params = AVMutableAudioMixInputParameters(track: compAudio)
        let fadeInDur = CMTime(seconds: min(0.45, finalDurationSec * 0.2), preferredTimescale: 600)
        let fadeOutDur = CMTime(seconds: min(0.75, finalDurationSec * 0.25), preferredTimescale: 600)
        params.setVolumeRamp(fromStartVolume: 0.0, toEndVolume: 1.0, timeRange: CMTimeRange(start: .zero, duration: fadeInDur))
        let fadeOutStart = CMTime(seconds: max(0, finalDurationSec - fadeOutDur.seconds), preferredTimescale: 600)
        params.setVolumeRamp(fromStartVolume: 1.0, toEndVolume: 0.0, timeRange: CMTimeRange(start: fadeOutStart, duration: fadeOutDur))
        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = [params]

        let safeName = trackTitle
            .replacingOccurrences(of: #"[^A-Za-z0-9_-]+"#, with: "_", options: .regularExpression)
            .prefix(24)
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("Aurora_\(safeName)_\(Int(Date().timeIntervalSince1970)).mp4")
        try? FileManager.default.removeItem(at: outputURL)

        guard let exportSession = AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetHighestQuality
        ) else {
            throw PosterExportError.exportFailed("Gagal membuat sesi ekspor MP4.")
        }

        exportSession.shouldOptimizeForNetworkUse = true
        exportSession.audioMix = audioMix

        if #available(iOS 18.0, *) {
            try await exportSession.export(to: outputURL, as: .mp4)
            return outputURL
        } else {
            exportSession.outputURL = outputURL
            exportSession.outputFileType = .mp4
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                exportSession.exportAsynchronously {
                    continuation.resume()
                }
            }
            guard exportSession.status == .completed else {
                throw PosterExportError.exportFailed(exportSession.error?.localizedDescription ?? "Ekspor dibatalkan.")
            }
            return outputURL
        }
    }

    // MARK: - Genuine Apple Live Photo Export (Paired JPEG + Timed-Metadata MOV via PHPhotoLibrary)

    static func saveGenuineLivePhotoToPhotos(
        stillCG: CGImage,
        frameCount: Int,
        fps: Int32 = 24,
        renderFrameCG: @escaping @Sendable (Int) -> CGImage?,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw PosterExportError.photoLibraryDenied
        }
        guard frameCount > 0 else {
            throw PosterExportError.invalidPosterImage
        }

        let assetIdentifier = UUID().uuidString
        let jpgURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("aurora_live_\(assetIdentifier).jpg")
        let movURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("aurora_live_\(assetIdentifier).mov")
        defer {
            try? FileManager.default.removeItem(at: jpgURL)
            try? FileManager.default.removeItem(at: movURL)
        }

        onProgress(0.10)
        try writeLivePhotoJPEG(cgImage: stillCG, assetIdentifier: assetIdentifier, to: jpgURL)
        onProgress(0.20)

        guard let firstCG = renderFrameCG(0) else {
            throw PosterExportError.invalidPosterImage
        }

        try await writeAnimatedFramesVideo(
            frameCount: frameCount,
            width: max(540, (firstCG.width / 2) * 2),
            height: max(540, (firstCG.height / 2) * 2),
            fps: fps,
            fileType: .mov,
            livePhotoAssetId: assetIdentifier,
            to: movURL,
            nextFrame: { idx in
                if idx == 0 { return firstCG }
                return renderFrameCG(idx)
            }
        ) { frac in
            onProgress(0.22 + frac * 0.68)
        }

        onProgress(0.92)
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let photoOpts = PHAssetResourceCreationOptions()
            photoOpts.shouldMoveFile = false
            let videoOpts = PHAssetResourceCreationOptions()
            videoOpts.shouldMoveFile = false
            request.addResource(with: .photo, fileURL: jpgURL, options: photoOpts)
            request.addResource(with: .pairedVideo, fileURL: movURL, options: videoOpts)
        }
        onProgress(1.0)
    }

    static func exportAnimatedFramesWithMusic(
        frameCount: Int,
        fps: Int32 = 24,
        track: Track,
        clipStartSeconds: Double,
        localAudioURL: URL?,
        session: YTMusicSession?,
        quality: AudioQuality,
        renderFrameCG: @escaping @Sendable (Int) -> CGImage?,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        guard frameCount > 0, let firstCG = renderFrameCG(0) else {
            throw PosterExportError.invalidPosterImage
        }

        onProgress(0.06)
        let audioTask = Task<URL?, Never> {
            await resolveLocalAudioFile(
                track: track,
                existingLocalURL: localAudioURL,
                session: session,
                quality: quality
            )
        }

        let silentURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("aurora_3d_seq_\(UUID().uuidString).mp4")
        do {
            try await writeAnimatedFramesVideo(
                frameCount: frameCount,
                width: max(540, (firstCG.width / 2) * 2),
                height: max(540, (firstCG.height / 2) * 2),
                fps: fps,
                fileType: .mp4,
                livePhotoAssetId: nil,
                to: silentURL,
                nextFrame: { idx in
                    if idx == 0 { return firstCG }
                    return renderFrameCG(idx)
                }
            ) { frac in
                onProgress(0.08 + frac * 0.64)
            }
        } catch {
            try? FileManager.default.removeItem(at: silentURL)
            audioTask.cancel()
            if localAudioURL == nil, let tempAudio = await audioTask.value {
                try? FileManager.default.removeItem(at: tempAudio)
            }
            throw error
        }

        let audioResult = await audioTask.value
        let shouldDeleteTempAudio = (localAudioURL == nil)
        defer {
            try? FileManager.default.removeItem(at: silentURL)
            if shouldDeleteTempAudio, let tempAudio = audioResult {
                try? FileManager.default.removeItem(at: tempAudio)
            }
        }

        onProgress(0.76)
        guard let audioURL = audioResult else {
            throw PosterExportError.audioUnavailable
        }

        let totalDur = Double(frameCount) / Double(max(1, fps))
        let finalURL = try await muxVideoAndAudio(
            videoURL: silentURL,
            audioURL: audioURL,
            audioStartSeconds: max(0, clipStartSeconds),
            durationSeconds: totalDur,
            trackTitle: track.title
        )
        onProgress(1.0)
        return finalURL
    }

    private static func writeLivePhotoJPEG(
        cgImage: CGImage,
        assetIdentifier: String,
        to url: URL
    ) throws {
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw PosterExportError.videoWriterFailed("Gagal membuat file JPEG Live Photo.")
        }
        let metadata: [String: Any] = [
            kCGImageDestinationLossyCompressionQuality as String: 0.94,
            kCGImagePropertyMakerAppleDictionary as String: [
                "17": assetIdentifier
            ]
        ]
        CGImageDestinationAddImage(dest, cgImage, metadata as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw PosterExportError.videoWriterFailed("Gagal menulis metadata Apple Live Photo.")
        }
    }

    private static func writeAnimatedFramesVideo(
        frameCount: Int,
        width: Int,
        height: Int,
        fps: Int32,
        fileType: AVFileType,
        livePhotoAssetId: String?,
        to outputURL: URL,
        nextFrame: @escaping @Sendable (Int) async -> CGImage?,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try await Task.detached(priority: .userInitiated) { () throws in
            try? FileManager.default.removeItem(at: outputURL)
            guard frameCount > 0 else { throw PosterExportError.invalidPosterImage }

            let writer = try AVAssetWriter(outputURL: outputURL, fileType: fileType)
            if let assetId = livePhotoAssetId {
                let contentItem = AVMutableMetadataItem()
                contentItem.key = "com.apple.quicktime.content.identifier" as NSString
                contentItem.keySpace = .quickTimeMetadata
                contentItem.value = assetId as NSString
                contentItem.dataType = kCMMetadataBaseDataType_UTF8 as String
                writer.metadata = [contentItem]
            }

            let videoSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: 5_400_000,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
                ]
            ]
            let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            videoInput.expectsMediaDataInRealTime = false

            let pixelAttrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
            ]
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: videoInput,
                sourcePixelBufferAttributes: pixelAttrs
            )
            guard writer.canAdd(videoInput) else {
                throw PosterExportError.videoWriterFailed("Track video gagal ditambahkan.")
            }
            writer.add(videoInput)

            var metadataInput: AVAssetWriterInput?
            var metadataAdaptor: AVAssetWriterInputMetadataAdaptor?
            if livePhotoAssetId != nil {
                let spec: [String: Any] = [
                    kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: "mdta/com.apple.quicktime.still-image-time",
                    kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: kCMMetadataBaseDataType_SInt8 as String
                ]
                var desc: CMFormatDescription?
                let metaStatus = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
                    allocator: kCFAllocatorDefault,
                    metadataType: kCMMetadataFormatType_Boxed,
                    metadataSpecifications: [spec] as CFArray,
                    formatDescriptionOut: &desc
                )
                if metaStatus == noErr, let desc {
                    let mInput = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: desc)
                    mInput.expectsMediaDataInRealTime = false
                    if writer.canAdd(mInput) {
                        let mAdaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: mInput)
                        writer.add(mInput)
                        metadataInput = mInput
                        metadataAdaptor = mAdaptor
                    }
                }
            }

            guard writer.startWriting() else {
                throw PosterExportError.videoWriterFailed(writer.error?.localizedDescription ?? "startWriting gagal")
            }
            writer.startSession(atSourceTime: .zero)

            if let metadataAdaptor {
                let stillItem = AVMutableMetadataItem()
                stillItem.key = "com.apple.quicktime.still-image-time" as NSString
                stillItem.keySpace = .quickTimeMetadata
                stillItem.value = NSNumber(value: Int8(0))
                stillItem.dataType = kCMMetadataBaseDataType_SInt8 as String
                let group = AVTimedMetadataGroup(
                    items: [stillItem],
                    timeRange: CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: fps))
                )
                _ = metadataAdaptor.append(group)
                metadataInput?.markAsFinished()
            }

            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            let drawRect = CGRect(x: 0, y: 0, width: width, height: height)

            for idx in 0..<frameCount {
                if Task.isCancelled {
                    writer.cancelWriting()
                    throw CancellationError()
                }
                guard let frameCG = await nextFrame(idx) else { continue }
                while !videoInput.isReadyForMoreMediaData {
                    if Task.isCancelled {
                        writer.cancelWriting()
                        throw CancellationError()
                    }
                    guard writer.status == .writing else {
                        throw PosterExportError.videoWriterFailed(writer.error?.localizedDescription ?? "Encoder berhenti.")
                    }
                    try await Task.sleep(nanoseconds: 4_000_000)
                }
                let ok: Bool = try autoreleasepool {
                    guard let pool = adaptor.pixelBufferPool else {
                        throw PosterExportError.videoWriterFailed("Pixel buffer pool unavailable.")
                    }
                    var pbOut: CVPixelBuffer?
                    guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pbOut) == kCVReturnSuccess,
                          let pixelBuffer = pbOut else {
                        throw PosterExportError.videoWriterFailed("Gagal membuat pixel buffer.")
                    }
                    CVPixelBufferLockBaseAddress(pixelBuffer, [])
                    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
                    if let base = CVPixelBufferGetBaseAddress(pixelBuffer),
                       let ctx = CGContext(
                            data: base,
                            width: width,
                            height: height,
                            bitsPerComponent: 8,
                            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                            space: colorSpace,
                            bitmapInfo: bitmapInfo
                       ) {
                        ctx.interpolationQuality = .high
                        ctx.draw(frameCG, in: drawRect)
                    }
                    return adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: CMTimeValue(idx), timescale: fps))
                }
                if !ok {
                    throw PosterExportError.videoWriterFailed(writer.error?.localizedDescription ?? "append frame gagal")
                }
                if idx % 6 == 0 || idx == frameCount - 1 {
                    onProgress(Double(idx + 1) / Double(max(1, frameCount)))
                }
            }

            videoInput.markAsFinished()
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                writer.finishWriting { cont.resume() }
            }
            if writer.status != .completed {
                throw PosterExportError.videoWriterFailed(writer.error?.localizedDescription ?? "finishWriting gagal")
            }
        }.value
    }
}
