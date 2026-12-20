import Foundation
import Accelerate

// MARK: - AudioSpectrumManager Analysis & Physics

extension AudioSpectrumManager {
    func performSpectrumAnalysis() {
        guard let sampleRate = tapBuffer.copyLatestSamples(into: &localSamplesBuffer) else {
            decayLevels()
            return
        }

        // 仅在采样率变化时重算三频 Bin 索引范围（消除 30 FPS 重复计算）
        if sampleRate != cachedSampleRate {
            cachedSampleRate = sampleRate
            let binWidth = max(1.0, sampleRate / Double(fftSize))
            let half = fftSize / 2
            let bStart = max(1, min(Int(20.0 / binWidth), half - 2))
            let bEnd = max(bStart + 1, min(Int(260.0 / binWidth), half - 2))
            let mStart = min(bEnd + 1, half - 2)
            let mEnd = max(mStart + 1, min(Int(3500.0 / binWidth), half - 2))
            let tStart = min(mEnd + 1, half - 2)
            let tEnd = max(tStart + 1, min(Int(15000.0 / binWidth), half - 1))
            cachedBins = (bStart, bEnd - bStart + 1, mStart, mEnd - mStart + 1, tStart, tEnd - tStart + 1)
        }

        let bins = cachedBins
        vDSP_vmul(localSamplesBuffer, 1, hannWindow, 1, &windowedBuffer, 1, vDSP_Length(fftSize))

        realpBuffer.withUnsafeMutableBufferPointer { rPtr in
            imagpBuffer.withUnsafeMutableBufferPointer { iPtr in
                var split = DSPSplitComplex(realp: rPtr.baseAddress!, imagp: iPtr.baseAddress!)
                windowedBuffer.withUnsafeBytes { raw in
                    let ptr = raw.bindMemory(to: DSPComplex.self)
                    vDSP_ctoz(ptr.baseAddress!, 2, &split, 1, vDSP_Length(fftSize / 2))
                }
                vDSP_fft_zrip(fftSetup, &split, 1, vDSP_Length(log2n), FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &magsBuffer, 1, vDSP_Length(fftSize / 2))

                magsBuffer.withUnsafeBufferPointer { mPtr in
                    let basePtr = mPtr.baseAddress!
                    var bSum: Float = 0, mSum: Float = 0, tSum: Float = 0
                    vDSP_sve(basePtr + bins.bStart, 1, &bSum, vDSP_Length(bins.bCount))
                    vDSP_sve(basePtr + bins.mStart, 1, &mSum, vDSP_Length(bins.mCount))
                    vDSP_sve(basePtr + bins.tStart, 1, &tSum, vDSP_Length(bins.tCount))

                    self.updateLevels(
                        rawBass: sqrt(max(0, bSum / Float(bins.bCount))),
                        rawMid: sqrt(max(0, mSum / Float(bins.mCount))),
                        rawTreble: sqrt(max(0, tSum / Float(bins.tCount)))
                    )
                }
            }
        }
    }

    func updateLevels(rawBass: Float, rawMid: Float, rawTreble: Float) {
        guard rawBass.isFinite, rawMid.isFinite, rawTreble.isFinite,
              rawBass + rawMid + rawTreble >= 0.005 else {
            decayLevels()
            return
        }

        isAudioActive = true
        if !isBandTrackerInitialized {
            bassTracker.initialize(raw: rawBass)
            midTracker.initialize(raw: rawMid)
            trebleTracker.initialize(raw: rawTreble)
            isBandTrackerInitialized = true
        }

        currentLevels = (
            bass: bassTracker.update(raw: rawBass),
            mid: midTracker.update(raw: rawMid),
            treble: trebleTracker.update(raw: rawTreble)
        )
    }

    nonisolated static func calculateBeatImpulse(
        raw: Float,
        avg: Float,
        peak: Float,
        multiplier: Float,
        minThreshold: Float,
        power: Float
    ) -> Float {
        let threshold = max(avg * multiplier, minThreshold)
        guard raw > threshold else { return 0.0 }
        let headroom = max(0.04, peak - threshold)
        let normalized = min(1.0, (raw - threshold) / headroom)
        return pow(normalized, power)
    }

    func decayLevels() {
        currentLevels = (
            bass: bassTracker.decay(),
            mid: midTracker.decay(),
            treble: trebleTracker.decay()
        )
    }

    func reset() {
        tapBuffer.resetSamples()
        bassTracker.reset()
        midTracker.reset()
        trebleTracker.reset()
        isBandTrackerInitialized = false
        isAudioActive = false
        currentLevels = (0, 0, 0)
    }
}
