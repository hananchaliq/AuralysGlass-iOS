import AVFoundation
import Foundation
import MediaToolbox
import os

/// Genuine Real-Time 5-Band Parametric Biquad Graphic Equalizer (`60Hz, 230Hz, 910Hz, 3.6kHz, 14kHz`)
/// attached to `AVPlayerItem.audioMix` via Apple `MTAudioProcessingTap`.
/// Thread-safe live gain updates via `OSAllocatedUnfairLock` so dragging EQ sliders shapes sound instantaneously!
final class AudioEQTapProcessor: @unchecked Sendable {
    static let centerFrequencies: [Double] = [60, 230, 910, 3600, 14000]
    static let shared = AudioEQTapProcessor()

    private let gainsLock = OSAllocatedUnfairLock<[Double]>(initialState: [0, 0, 0, 0, 0])

    private init() {}

    func updateGains(_ bandsDB: [Double]) {
        guard bandsDB.count == 5 else { return }
        let clamped = bandsDB.map { max(-12.0, min(12.0, $0)) }
        gainsLock.withLock { state in
            state = clamped
        }
    }

    func currentGains() -> [Double] {
        gainsLock.withLock { $0 }
    }

    /// Creates an `AVMutableAudioMix` with a live 5-band biquad EQ tap for the given audio track.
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

        var unmanagedTap: Unmanaged<MTAudioProcessingTap>?
        let err = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &unmanagedTap
        )
        guard err == noErr, let tap = unmanagedTap?.takeRetainedValue() else {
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
}

private final class TapContext {
    private let owner: AudioEQTapProcessor?
    private var sampleRate: Double = 44100.0
    private var isFloat32: Bool = true
    private var isNonInterleaved: Bool = true
    private var channelCount: Int = 2
    private var lastGains: [Double] = [0, 0, 0, 0, 0]
    private var coeffs: [BiquadCoeffs] = Array(repeating: BiquadCoeffs(), count: 5)
    // Filter delay states [channel][band] (max 2 channels x 5 bands)
    private var z1: [[Float]] = Array(repeating: Array(repeating: 0, count: 5), count: 2)
    private var z2: [[Float]] = Array(repeating: Array(repeating: 0, count: 5), count: 2)

    init(owner rawPtr: UnsafeMutableRawPointer?) {
        if let rawPtr {
            self.owner = Unmanaged<AudioEQTapProcessor>.fromOpaque(rawPtr).takeUnretainedValue()
        } else {
            self.owner = nil
        }
    }

    func configure(format: AudioStreamBasicDescription) {
        sampleRate = format.mSampleRate > 0 ? format.mSampleRate : 44100.0
        isFloat32 = (format.mFormatFlags & kAudioFormatFlagIsFloat) != 0 && format.mBitsPerChannel == 32
        isNonInterleaved = (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        channelCount = max(1, min(2, Int(format.mChannelsPerFrame)))
        resetState()
        refreshCoefficients(force: true)
    }

    func resetState() {
        z1 = Array(repeating: Array(repeating: 0, count: 5), count: 2)
        z2 = Array(repeating: Array(repeating: 0, count: 5), count: 2)
    }

    private func refreshCoefficients(force: Bool) {
        guard let gains = owner?.currentGains(), gains.count == 5 else { return }
        if !force && gains == lastGains { return }
        lastGains = gains
        for i in 0..<5 {
            coeffs[i] = BiquadCoeffs.peaking(
                freq: AudioEQTapProcessor.centerFrequencies[i],
                sampleRate: sampleRate,
                gainDB: gains[i]
            )
        }
    }

    func process(bufferList: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
        guard isFloat32 else { return }
        refreshCoefficients(force: false)

        // Fast bypass when all 5 bands are flat (~0% CPU)
        if lastGains.allSatisfy({ abs($0) < 0.05 }) { return }

        let abl = UnsafeMutableAudioBufferListPointer(bufferList)
        if isNonInterleaved {
            let maxCh = min(abl.count, 2)
            for ch in 0..<maxCh {
                guard let mData = abl[ch].mData else { continue }
                let samples = mData.assumingMemoryBound(to: Float.self)
                filterChannel(samples, count: frameCount, stride: 1, channelIndex: ch)
            }
        } else if let first = abl.first, let mData = first.mData {
            let samples = mData.assumingMemoryBound(to: Float.self)
            let chCount = max(1, min(2, channelCount))
            for ch in 0..<chCount {
                filterChannel(samples.advanced(by: ch), count: frameCount, stride: chCount, channelIndex: ch)
            }
        }
    }

    private func filterChannel(_ ptr: UnsafeMutablePointer<Float>, count: Int, stride: Int, channelIndex ch: Int) {
        for band in 0..<5 {
            let c = coeffs[band]
            if c.b0 == 1 && c.b1 == 0 && c.b2 == 0 && c.a1 == 0 && c.a2 == 0 {
                continue
            }
            var s1 = z1[ch][band]
            var s2 = z2[ch][band]
            var idx = 0
            for _ in 0..<count {
                let x = ptr[idx]
                let y = c.b0 * x + s1
                s1 = c.b1 * x - c.a1 * y + s2
                s2 = c.b2 * x - c.a2 * y
                ptr[idx] = max(-0.99, min(0.99, y))
                idx += stride
            }
            z1[ch][band] = s1
            z2[ch][band] = s2
        }
    }
}
