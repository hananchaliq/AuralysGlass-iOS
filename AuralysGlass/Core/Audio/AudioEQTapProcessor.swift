import AVFoundation
import Foundation
import MediaToolbox
import os

struct AudioDSPParameters: Equatable, Sendable {
    var g0: Double = 0
    var g1: Double = 0
    var g2: Double = 0
    var g3: Double = 0
    var g4: Double = 0
    var spatial8DEnabled: Bool = false
    var reverbWet: Double = 0.0
    var toneFilterMode: AudioToneFilterMode = .off

    var gainsDB: [Double] { [g0, g1, g2, g3, g4] }

    func gain(at index: Int) -> Double {
        switch index {
        case 0: return g0
        case 1: return g1
        case 2: return g2
        case 3: return g3
        case 4: return g4
        default: return 0
        }
    }

    var isBypassed: Bool {
        abs(g0) < 0.05 && abs(g1) < 0.05 && abs(g2) < 0.05 && abs(g3) < 0.05 && abs(g4) < 0.05
            && !spatial8DEnabled
            && reverbWet < 0.01
            && toneFilterMode == .off
    }

    var isDSPActive: Bool {
        !isBypassed
    }
}

/// Genuine Real-Time Audio DSP Processor attached to `AVPlayerItem.audioMix` via Apple `MTAudioProcessingTap`:
/// - 5-Band Parametric Biquad Graphic Equalizer (`60Hz, 230Hz, 910Hz, 3.6kHz, 14kHz`)
/// - Tone Filter (`Lo-Fi` warm bandpass / `Underwater` deep 540Hz lowpass)
/// - Schroeder Stereo Comb-Delay Reverb (authentic Slowed + Reverb & Concert Hall!)
/// - 360-degree 8D Spatial Panning LFO (smooth L <-> R sinusoidal rotation!)
final class AudioEQTapProcessor: @unchecked Sendable {
    static let centerFrequencies: [Double] = [60, 230, 910, 3600, 14000]
    static let shared = AudioEQTapProcessor()

    struct AudioEnergySample: Sendable {
        var overall: Float = 0
        var bass: Float = 0
        var updatedAt: CFAbsoluteTime = 0
    }

    private let paramsLock = OSAllocatedUnfairLock<AudioDSPParameters>(initialState: AudioDSPParameters())
    private let energyLock = OSAllocatedUnfairLock<AudioEnergySample>(initialState: AudioEnergySample())

    private init() {}

    /// Wait-free publish from the real-time audio render thread (`withLockIfAvailable` never blocks CoreAudio).
    func publishAudioEnergy(overall: Float, bass: Float) {
        let clampedOverall = min(max(overall, 0), 1)
        let clampedBass = min(max(bass, 0), 1)
        let now = CFAbsoluteTimeGetCurrent()
        _ = energyLock.withLockIfAvailable { state in
            state.overall = clampedOverall
            state.bass = clampedBass
            state.updatedAt = now
        }
    }

    /// Returns live smoothed RMS overall + bass beat energy (`0.0...1.0`) when audio tap is actively flowing,
    /// or `nil` if playback is paused / using a backend without `MTAudioProcessingTap` (e.g. HLS).
    func liveBeatEnergy(maxAgeSeconds: CFTimeInterval = 0.35) -> (overall: Double, bass: Double)? {
        let snap = energyLock.withLock { $0 }
        guard snap.updatedAt > 0, (CFAbsoluteTimeGetCurrent() - snap.updatedAt) <= maxAgeSeconds else {
            return nil
        }
        return (Double(snap.overall), Double(snap.bass))
    }

    func resetEnergyMeter() {
        energyLock.withLock { state in
            state.overall = 0
            state.bass = 0
            state.updatedAt = 0
        }
    }

    func updateGains(_ bandsDB: [Double]) {
        guard bandsDB.count == 5 else { return }
        let c0 = max(-12.0, min(12.0, bandsDB[0]))
        let c1 = max(-12.0, min(12.0, bandsDB[1]))
        let c2 = max(-12.0, min(12.0, bandsDB[2]))
        let c3 = max(-12.0, min(12.0, bandsDB[3]))
        let c4 = max(-12.0, min(12.0, bandsDB[4]))
        paramsLock.withLock { state in
            state.g0 = c0
            state.g1 = c1
            state.g2 = c2
            state.g3 = c3
            state.g4 = c4
        }
    }

    func updateDSP(
        gainsDB: [Double]? = nil,
        spatial8DEnabled: Bool? = nil,
        reverbWet: Double? = nil,
        toneFilterMode: AudioToneFilterMode? = nil
    ) {
        let clampedGains: (Double, Double, Double, Double, Double)? = if let gainsDB, gainsDB.count == 5 {
            (
                max(-12.0, min(12.0, gainsDB[0])),
                max(-12.0, min(12.0, gainsDB[1])),
                max(-12.0, min(12.0, gainsDB[2])),
                max(-12.0, min(12.0, gainsDB[3])),
                max(-12.0, min(12.0, gainsDB[4]))
            )
        } else {
            nil
        }
        let clampedReverb = reverbWet.map { max(0.0, min(1.0, $0)) }

        paramsLock.withLock { state in
            if let g = clampedGains {
                state.g0 = g.0
                state.g1 = g.1
                state.g2 = g.2
                state.g3 = g.3
                state.g4 = g.4
            }
            if let spatial8DEnabled {
                state.spatial8DEnabled = spatial8DEnabled
            }
            if let clampedReverb {
                state.reverbWet = clampedReverb
            }
            if let toneFilterMode {
                state.toneFilterMode = toneFilterMode
            }
        }
    }

    /// Thread-safe indicator of whether any real-time DSP effect (EQ, 8D, Reverb, Tone Filter) is active.
    var isDSPActive: Bool {
        paramsLock.withLock { $0.isDSPActive }
    }

    /// Fast C1-smooth soft-knee safety limiter (`tanhf` above -2.1 dBFS / `0.78`),
    /// preventing harsh digital clipping when stacking Bass +12dB, Reverb & 8D Spatial DSP.
    @inline(__always)
    static func softLimit(_ sample: Float) -> Float {
        guard sample.isFinite else { return 0 }
        let knee: Float = 0.78
        let ceiling: Float = 0.985
        let absVal = abs(sample)
        if absVal <= knee {
            return sample
        }
        let headroom = ceiling - knee
        let compressed = knee + headroom * tanhf((absVal - knee) / headroom)
        return sample >= 0 ? compressed : -compressed
    }

    func currentGains() -> [Double] {
        paramsLock.withLock { $0.gainsDB }
    }

    func currentParameters() -> AudioDSPParameters {
        paramsLock.withLock { $0 }
    }

    func tryCurrentParameters() -> AudioDSPParameters? {
        paramsLock.withLockIfAvailable { $0 }
    }

    /// Creates an `AVMutableAudioMix` with the live Aurora DSP tap for the given audio track.
    func makeAudioMix(for audioTrack: AVAssetTrack) -> AVAudioMix? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passUnretained(self).toOpaque(),
            init: { _, clientInfo, tapStorageOut in
                let storage = TapContext(owner: clientInfo)
                tapStorageOut.pointee = Unmanaged.passRetained(storage).toOpaque()
            },
            finalize: { tap in
                let ptr = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<TapContext>.fromOpaque(ptr).release()
            },
            prepare: { tap, _, processingFormat in
                let ptr = MTAudioProcessingTapGetStorage(tap)
                let ctx = Unmanaged<TapContext>.fromOpaque(ptr).takeUnretainedValue()
                ctx.configure(format: processingFormat.pointee)
            },
            unprepare: { tap in
                let ptr = MTAudioProcessingTapGetStorage(tap)
                let ctx = Unmanaged<TapContext>.fromOpaque(ptr).takeUnretainedValue()
                ctx.resetState()
            },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(
                    tap,
                    numberFrames,
                    bufferListInOut,
                    flagsOut,
                    nil,
                    numberFramesOut
                )
                guard status == noErr else { return }
                let count = Int(numberFramesOut.pointee)
                guard count > 0 else { return }
                let ptr = MTAudioProcessingTapGetStorage(tap)
                let ctx = Unmanaged<TapContext>.fromOpaque(ptr).takeUnretainedValue()
                ctx.process(bufferList: bufferListInOut, frameCount: count)
            }
        )

        var createdTap: MTAudioProcessingTap?
        let err = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &createdTap
        )
        guard err == noErr, let tap = createdTap else {
            return nil
        }

        let inputParams = AVMutableAudioMixInputParameters(track: audioTrack)
        inputParams.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [inputParams]
        return mix
    }
}

private struct BiquadCoeffs {
    var b0: Float = 1
    var b1: Float = 0
    var b2: Float = 0
    var a1: Float = 0
    var a2: Float = 0

    var isIdentity: Bool {
        b0 == 1 && b1 == 0 && b2 == 0 && a1 == 0 && a2 == 0
    }

    static func peaking(freq: Double, sampleRate: Double, gainDB: Double, q: Double = 1.1) -> BiquadCoeffs {
        guard abs(gainDB) >= 0.05, sampleRate > 1000, freq < sampleRate * 0.45 else {
            return BiquadCoeffs()
        }
        let a = pow(10.0, gainDB / 40.0)
        let w0 = 2.0 * Double.pi * freq / sampleRate
        let cosW0 = cos(w0)
        let alpha = sin(w0) / (2.0 * q)

        let b0 = 1.0 + alpha * a
        let b1 = -2.0 * cosW0
        let b2 = 1.0 - alpha * a
        let a0 = 1.0 + alpha / a
        let a1 = -2.0 * cosW0
        let a2 = 1.0 - alpha / a

        return BiquadCoeffs(
            b0: Float(b0 / a0),
            b1: Float(b1 / a0),
            b2: Float(b2 / a0),
            a1: Float(a1 / a0),
            a2: Float(a2 / a0)
        )
    }

    static func lowpass(freq: Double, sampleRate: Double, q: Double = 1.1) -> BiquadCoeffs {
        guard sampleRate > 1000, freq < sampleRate * 0.45 else { return BiquadCoeffs() }
        let w0 = 2.0 * Double.pi * freq / sampleRate
        let cosW0 = cos(w0)
        let alpha = sin(w0) / (2.0 * q)
        let b0 = (1.0 - cosW0) / 2.0
        let b1 = 1.0 - cosW0
        let b2 = (1.0 - cosW0) / 2.0
        let a0 = 1.0 + alpha
        let a1 = -2.0 * cosW0
        let a2 = 1.0 - alpha
        return BiquadCoeffs(
            b0: Float(b0 / a0),
            b1: Float(b1 / a0),
            b2: Float(b2 / a0),
            a1: Float(a1 / a0),
            a2: Float(a2 / a0)
        )
    }

    static func bandpass(freq: Double, sampleRate: Double, q: Double = 0.65) -> BiquadCoeffs {
        guard sampleRate > 1000, freq < sampleRate * 0.45 else { return BiquadCoeffs() }
        let w0 = 2.0 * Double.pi * freq / sampleRate
        let cosW0 = cos(w0)
        let alpha = sin(w0) / (2.0 * q)
        let b0 = alpha
        let b1 = 0.0
        let b2 = -alpha
        let a0 = 1.0 + alpha
        let a1 = -2.0 * cosW0
        let a2 = 1.0 - alpha
        return BiquadCoeffs(
            b0: Float(b0 / a0),
            b1: Float(b1 / a0),
            b2: Float(b2 / a0),
            a1: Float(a1 / a0),
            a2: Float(a2 / a0)
        )
    }
}

/// Lightweight Schroeder comb delay line for warm stereo hall reverb in real-time tap
private final class CombDelayLine {
    private var buffer: [Float]
    private var index: Int = 0
    private var dampState: Float = 0

    init(length: Int) {
        self.buffer = Array(repeating: 0, count: max(16, length))
    }

    func reset() {
        for i in 0..<buffer.count { buffer[i] = 0 }
        index = 0
        dampState = 0
    }

    @inline(__always)
    func process(_ input: Float, feedback: Float, damping: Float) -> Float {
        let out = buffer[index]
        dampState = out * (1.0 - damping) + dampState * damping
        buffer[index] = input + dampState * feedback
        index += 1
        if index >= buffer.count { index = 0 }
        return out
    }
}

private final class TapContext {
    private let owner: AudioEQTapProcessor?
    private var sampleRate: Double = 44100.0
    private var isFloat32: Bool = true
    private var isNonInterleaved: Bool = true
    private var interleavedStride: Int = 2
    private var channelCount: Int = 2
    private var lastParams = AudioDSPParameters()
    private var coeffs: [BiquadCoeffs] = Array(repeating: BiquadCoeffs(), count: 5)
    private var toneCoeff = BiquadCoeffs()
    // Filter delay states [channel][band] (max 2 channels x 5 bands + 1 tone band)
    private var z1: [[Float]] = Array(repeating: Array(repeating: 0, count: 6), count: 2)
    private var z2: [[Float]] = Array(repeating: Array(repeating: 0, count: 6), count: 2)
    // Stereo comb reverb lines (L & R offset prime delays for lush wide stereo hall)
    private var combsL: [CombDelayLine] = []
    private var combsR: [CombDelayLine] = []
    // 8D Spatial Audio 360-degree LFO phase
    private var spatialPhase: Double = 0.0
    // Real-time beat-reactive RMS & 1-pole bass envelope state (zero allocations on audio thread)
    private var bassLPState: Float = 0.0
    private var smoothedOverallEnergy: Float = 0.0
    private var smoothedBassEnergy: Float = 0.0

    init(owner rawPtr: UnsafeMutableRawPointer?) {
        if let rawPtr {
            self.owner = Unmanaged<AudioEQTapProcessor>.fromOpaque(rawPtr).takeUnretainedValue()
        } else {
            self.owner = nil
        }
        rebuildReverbLines()
    }

    private func rebuildReverbLines() {
        let scale = max(0.5, sampleRate / 44100.0)
        combsL = [1557, 1617, 1491, 1422].map { CombDelayLine(length: Int(Double($0) * scale)) }
        combsR = [1580, 1640, 1514, 1445].map { CombDelayLine(length: Int(Double($0) * scale)) }
    }

    func configure(format: AudioStreamBasicDescription) {
        sampleRate = format.mSampleRate > 0 ? format.mSampleRate : 44100.0
        isFloat32 = (format.mFormatFlags & kAudioFormatFlagIsFloat) != 0
            && (format.mFormatFlags & kAudioFormatFlagIsBigEndian) == 0
            && format.mBitsPerChannel == 32
        isNonInterleaved = (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        interleavedStride = max(1, Int(format.mChannelsPerFrame))
        channelCount = max(1, min(2, interleavedStride))
        rebuildReverbLines()
        resetState()
        refreshParameters(force: true)
    }

    func resetState() {
        z1 = Array(repeating: Array(repeating: 0, count: 6), count: 2)
        z2 = Array(repeating: Array(repeating: 0, count: 6), count: 2)
        combsL.forEach { $0.reset() }
        combsR.forEach { $0.reset() }
        spatialPhase = 0.0
        bassLPState = 0.0
        smoothedOverallEnergy = 0.0
        smoothedBassEnergy = 0.0
    }

    private func refreshParameters(force: Bool) {
        let fetched: AudioDSPParameters? = force ? owner?.currentParameters() : owner?.tryCurrentParameters()
        guard let params = fetched else { return }
        if !force && params == lastParams { return }
        lastParams = params
        for i in 0..<5 {
            coeffs[i] = BiquadCoeffs.peaking(
                freq: AudioEQTapProcessor.centerFrequencies[i],
                sampleRate: sampleRate,
                gainDB: params.gain(at: i)
            )
        }
        switch params.toneFilterMode {
        case .off:
            toneCoeff = BiquadCoeffs()
        case .lofi:
            toneCoeff = BiquadCoeffs.bandpass(freq: 1350, sampleRate: sampleRate, q: 0.62)
        case .underwater:
            toneCoeff = BiquadCoeffs.lowpass(freq: 540, sampleRate: sampleRate, q: 1.2)
        }
    }

    func process(bufferList: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
        guard isFloat32, frameCount > 0 else { return }
        refreshParameters(force: false)

        let abl = UnsafeMutableAudioBufferListPointer(bufferList)
        let floatBytes = MemoryLayout<Float>.stride

        // Always compute lightweight strided RMS overall + low-pass bass beat energy (even when DSP is Flat/Bypassed!)
        measureBeatEnergy(abl: abl, frameCount: frameCount, floatBytes: floatBytes)

        // Zero-DSP-CPU fast bypass when Original / Flat
        if lastParams.isBypassed { return }

        let wet = Float(lastParams.reverbWet)
        let use8D = lastParams.spatial8DEnabled

        let hasStereoFX = (wet >= 0.01 || use8D)

        if isNonInterleaved {
            let maxCh = min(abl.count, 2)
            var minSafeFrames = frameCount
            for ch in 0..<maxCh {
                guard let mData = abl[ch].mData else {
                    minSafeFrames = 0
                    continue
                }
                let chSafe = min(frameCount, Int(abl[ch].mDataByteSize) / floatBytes)
                minSafeFrames = min(minSafeFrames, chSafe)
                guard chSafe > 0 else { continue }
                let samples = mData.assumingMemoryBound(to: Float.self)
                filterChannel(samples, count: chSafe, stride: 1, channelIndex: ch)
            }
            if maxCh == 2,
               hasStereoFX,
               minSafeFrames > 0,
               let leftPtr = abl[0].mData?.assumingMemoryBound(to: Float.self),
               let rightPtr = abl[1].mData?.assumingMemoryBound(to: Float.self) {
                applyStereoEffects(left: leftPtr, right: rightPtr, count: minSafeFrames, stride: 1, wet: wet, spatial8D: use8D)
            } else {
                for ch in 0..<maxCh {
                    guard let mData = abl[ch].mData else { continue }
                    let chSafe = min(frameCount, Int(abl[ch].mDataByteSize) / floatBytes)
                    guard chSafe > 0 else { continue }
                    let samples = mData.assumingMemoryBound(to: Float.self)
                    applySoftLimiter(samples, count: chSafe, stride: 1)
                }
            }
        } else if let first = abl.first, let mData = first.mData {
            let strideCh = max(1, interleavedStride)
            let safeFrames = min(frameCount, Int(first.mDataByteSize) / (floatBytes * strideCh))
            guard safeFrames > 0 else { return }
            let samples = mData.assumingMemoryBound(to: Float.self)
            let chCount = max(1, min(2, strideCh))
            for ch in 0..<chCount {
                filterChannel(samples.advanced(by: ch), count: safeFrames, stride: strideCh, channelIndex: ch)
            }
            if chCount == 2, hasStereoFX {
                applyStereoEffects(left: samples, right: samples.advanced(by: 1), count: safeFrames, stride: strideCh, wet: wet, spatial8D: use8D)
            } else {
                for ch in 0..<chCount {
                    applySoftLimiter(samples.advanced(by: ch), count: safeFrames, stride: strideCh)
                }
            }
        }
    }

    private func filterChannel(_ ptr: UnsafeMutablePointer<Float>, count: Int, stride: Int, channelIndex ch: Int) {
        // 5-band parametric EQ (preserves full float32 headroom between bands; soft-limited at output stage)
        for band in 0..<5 {
            let c = coeffs[band]
            if c.isIdentity { continue }
            var s1 = z1[ch][band]
            var s2 = z2[ch][band]
            var idx = 0
            for _ in 0..<count {
                let x = ptr[idx]
                let y = c.b0 * x + s1
                let nextS1 = c.b1 * x - c.a1 * y + s2
                let nextS2 = c.b2 * x - c.a2 * y
                if y.isFinite {
                    s1 = nextS1
                    s2 = nextS2
                    ptr[idx] = y
                } else {
                    s1 = 0
                    s2 = 0
                    ptr[idx] = 0
                }
                idx += stride
            }
            z1[ch][band] = s1
            z2[ch][band] = s2
        }
        // Tone Filter (Lo-Fi / Underwater)
        if !toneCoeff.isIdentity {
            let c = toneCoeff
            var s1 = z1[ch][5]
            var s2 = z2[ch][5]
            var idx = 0
            for _ in 0..<count {
                let x = ptr[idx]
                let y = c.b0 * x + s1
                let nextS1 = c.b1 * x - c.a1 * y + s2
                let nextS2 = c.b2 * x - c.a2 * y
                if y.isFinite {
                    s1 = nextS1
                    s2 = nextS2
                    ptr[idx] = y
                } else {
                    s1 = 0
                    s2 = 0
                    ptr[idx] = 0
                }
                idx += stride
            }
            z1[ch][5] = s1
            z2[ch][5] = s2
        }
    }

    private func applySoftLimiter(_ ptr: UnsafeMutablePointer<Float>, count: Int, stride: Int) {
        var idx = 0
        for _ in 0..<count {
            ptr[idx] = AudioEQTapProcessor.softLimit(ptr[idx])
            idx += stride
        }
    }

    private func applyStereoEffects(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>,
        count: Int,
        stride: Int,
        wet: Float,
        spatial8D: Bool
    ) {
        guard wet >= 0.01 || spatial8D else { return }
        let dryGain: Float = 1.0 - wet * 0.34
        let wetGain: Float = wet * 0.44
        let feedback: Float = min(0.84, 0.62 + wet * 0.22)
        let phaseStep = (2.0 * Double.pi * 0.16) / max(8000.0, sampleRate)

        var idx = 0
        for _ in 0..<count {
            var l = left[idx]
            var r = right[idx]

            if wet >= 0.01 {
                let mono = (l + r) * 0.5
                var revL: Float = 0
                var revR: Float = 0
                for c in combsL { revL += c.process(mono, feedback: feedback, damping: 0.32) }
                for c in combsR { revR += c.process(mono, feedback: feedback, damping: 0.32) }
                l = l * dryGain + (revL * 0.25) * wetGain
                r = r * dryGain + (revR * 0.25) * wetGain
            }

            if spatial8D {
                spatialPhase += phaseStep
                if spatialPhase > 2.0 * Double.pi { spatialPhase -= 2.0 * Double.pi }
                let pan = Float(sin(spatialPhase)) * 0.85 // -0.85 (L) .. +0.85 (R)
                let gainL = sqrtf(max(0.08, (1.0 - pan) * 0.5)) * 1.32
                let gainR = sqrtf(max(0.08, (1.0 + pan) * 0.5)) * 1.32
                let center = (l + r) * 0.16
                l = l * gainL + center * (1.0 - gainL * 0.5)
                r = r * gainR + center * (1.0 - gainR * 0.5)
            }

            left[idx] = AudioEQTapProcessor.softLimit(l)
            right[idx] = AudioEQTapProcessor.softLimit(r)
            idx += stride
        }
    }

    /// Ultra-low-overhead strided RMS + 1-pole bass (~160Hz) energy extractor for real beat-reactive UI.
    private func measureBeatEnergy(
        abl: UnsafeMutableAudioBufferListPointer,
        frameCount: Int,
        floatBytes: Int
    ) {
        let step = 4
        var sumSqAll: Float = 0
        var sumSqBass: Float = 0
        var samplesRead: Int = 0
        // 1-pole low-pass coefficient targeting ~160Hz at effective strided sample rate
        let effectiveSR = max(4000.0, sampleRate / Double(step))
        let bassAlpha = Float(min(0.45, (2.0 * Double.pi * 160.0) / (effectiveSR + 2.0 * Double.pi * 160.0)))
        var lp = bassLPState

        if isNonInterleaved {
            guard let ch0Data = abl.first?.mData else { return }
            let ch0Safe = min(frameCount, Int(abl[0].mDataByteSize) / floatBytes)
            guard ch0Safe > 0 else { return }
            let ch0 = ch0Data.assumingMemoryBound(to: Float.self)
            let ch1: UnsafeMutablePointer<Float>? = (abl.count >= 2 && Int(abl[1].mDataByteSize) / floatBytes >= ch0Safe)
                ? abl[1].mData?.assumingMemoryBound(to: Float.self)
                : nil

            var i = 0
            if let ch1 {
                while i < ch0Safe {
                    let s = (ch0[i] + ch1[i]) * 0.5
                    if s.isFinite {
                        lp += bassAlpha * (s - lp)
                        sumSqAll += s * s
                        sumSqBass += lp * lp
                        samplesRead += 1
                    }
                    i += step
                }
            } else {
                while i < ch0Safe {
                    let s = ch0[i]
                    if s.isFinite {
                        lp += bassAlpha * (s - lp)
                        sumSqAll += s * s
                        sumSqBass += lp * lp
                        samplesRead += 1
                    }
                    i += step
                }
            }
        } else if let first = abl.first, let mData = first.mData {
            let strideCh = max(1, interleavedStride)
            let safeFrames = min(frameCount, Int(first.mDataByteSize) / (floatBytes * strideCh))
            guard safeFrames > 0 else { return }
            let ptr = mData.assumingMemoryBound(to: Float.self)
            var frame = 0
            while frame < safeFrames {
                let base = frame * strideCh
                let s = strideCh >= 2 ? (ptr[base] + ptr[base + 1]) * 0.5 : ptr[base]
                if s.isFinite {
                    lp += bassAlpha * (s - lp)
                    sumSqAll += s * s
                    sumSqBass += lp * lp
                    samplesRead += 1
                }
                frame += step
            }
        }

        bassLPState = lp.isFinite ? lp : 0
        guard samplesRead > 0 else { return }

        let invN = 1.0 / Float(samplesRead)
        let rmsAll = sqrtf(sumSqAll * invN)
        let rmsBass = sqrtf(sumSqBass * invN)

        // Perceptual normalization mapping typical music dynamics into 0.0...1.0
        let rawBass = min(1.0, max(0.0, (rmsBass - 0.015) * 3.4))
        let rawOverall = min(1.0, max(0.0, (rmsAll - 0.012) * 2.4 + rawBass * 0.35))

        // Fast attack for crisp kicks, smooth release for liquid decay
        let overallAlpha: Float = rawOverall > smoothedOverallEnergy ? 0.46 : 0.16
        let bassAlphaSmooth: Float = rawBass > smoothedBassEnergy ? 0.52 : 0.18
        smoothedOverallEnergy += (rawOverall - smoothedOverallEnergy) * overallAlpha
        smoothedBassEnergy += (rawBass - smoothedBassEnergy) * bassAlphaSmooth

        owner?.publishAudioEnergy(overall: smoothedOverallEnergy, bass: smoothedBassEnergy)
    }
}
