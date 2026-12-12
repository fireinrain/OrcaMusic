import Foundation
import Accelerate

// MARK: - AudioSpectrumManager Analysis & Physics

extension AudioSpectrumManager {
    func performSpectrumAnalysis() {
        guard let sampleRate = tapBuffer.copyLatestSamples(into: &localSamplesBuffer) else {
            // 无新数据输入时，阻尼衰减回落
            decayLevels()
            return
        }

        // 1. 加窗（Hann Window 减少频谱泄漏，复用预分配缓冲区）
        vDSP_vmul(localSamplesBuffer, 1, hannWindow, 1, &windowedBuffer, 1, vDSP_Length(fftSize))

        // 2. 实数转复数格式 (Real-to-Complex)
        realpBuffer.withUnsafeMutableBufferPointer { rPtr in
            imagpBuffer.withUnsafeMutableBufferPointer { iPtr in
                var split = DSPSplitComplex(realp: rPtr.baseAddress!, imagp: iPtr.baseAddress!)

                windowedBuffer.withUnsafeBytes { raw in
                    let ptr = raw.bindMemory(to: DSPComplex.self)
                    vDSP_ctoz(ptr.baseAddress!, 2, &split, 1, vDSP_Length(fftSize / 2))
                }

                // 3. 执行单精度快速傅里叶变换 (vDSP Forward FFT)
                vDSP_fft_zrip(fftSetup, &split, 1, vDSP_Length(log2n), FFTDirection(FFT_FORWARD))

                // 4. 计算各频点能量幅值 (Magnitudes，复用 magsBuffer)
                vDSP_zvmags(&split, 1, &magsBuffer, 1, vDSP_Length(fftSize / 2))

                // 5. 根据采样率自适应计算三频 Bin 索引范围（消除 48kHz/96kHz 频段漂移）：
                //    - 低音 (Bass): 20Hz ~ 260Hz
                //    - 中音 (Mid): 260Hz ~ 3500Hz
                //    - 高音 (Treble): 3500Hz ~ 15000Hz
                let binWidth = max(1.0, sampleRate / Double(fftSize))
                let bStart = max(1, min(Int(20.0 / binWidth), fftSize / 2 - 2))
                let bEnd = max(bStart + 1, min(Int(260.0 / binWidth), fftSize / 2 - 2))
                let bCount = bEnd - bStart + 1

                let mStart = min(bEnd + 1, fftSize / 2 - 2)
                let mEnd = max(mStart + 1, min(Int(3500.0 / binWidth), fftSize / 2 - 2))
                let mCount = mEnd - mStart + 1

                let tStart = min(mEnd + 1, fftSize / 2 - 2)
                let tEnd = max(tStart + 1, min(Int(15000.0 / binWidth), fftSize / 2 - 1))
                let tCount = tEnd - tStart + 1

                magsBuffer.withUnsafeBufferPointer { mPtr in
                    let basePtr = mPtr.baseAddress!

                    var bSum: Float = 0
                    vDSP_sve(basePtr + bStart, 1, &bSum, vDSP_Length(bCount))

                    var mSum: Float = 0
                    vDSP_sve(basePtr + mStart, 1, &mSum, vDSP_Length(mCount))

                    var tSum: Float = 0
                    vDSP_sve(basePtr + tStart, 1, &tSum, vDSP_Length(tCount))

                    let rawBass = sqrt(max(0, bSum / Float(bCount)))
                    let rawMid = sqrt(max(0, mSum / Float(mCount)))
                    let rawTreble = sqrt(max(0, tSum / Float(tCount)))

                    self.updateLevels(rawBass: rawBass, rawMid: rawMid, rawTreble: rawTreble)
                }
            }
        }
    }

    /// 自适应增益控制与门限节拍强化动力学处理
    func updateLevels(rawBass: Float, rawMid: Float, rawTreble: Float) {
        guard rawBass.isFinite, rawMid.isFinite, rawTreble.isFinite else {
            decayLevels()
            return
        }
        let totalRaw = rawBass + rawMid + rawTreble
        if totalRaw < 0.005 {
            decayLevels()
            return
        }

        self.isAudioActive = true

        if !isBandTrackerInitialized {
            avgBass = rawBass
            avgMid = rawMid
            avgTreble = rawTreble
            peakBass = max(rawBass * 1.5, 0.20)
            peakMid = max(rawMid * 1.5, 0.20)
            peakTreble = max(rawTreble * 1.5, 0.20)
            isBandTrackerInitialized = true
        }

        // 1. 动态自适应峰值追踪器 (AGC): 维持合理的动态上限，避免过度压低峰值导致底噪抬升
        peakBass = max(peakBass * 0.993, rawBass, 0.20)
        peakMid = max(peakMid * 0.993, rawMid, 0.20)
        peakTreble = max(peakTreble * 0.993, rawTreble, 0.20)

        // 2. 短期背景伴奏均值追踪 (平滑系数 0.12，用于区分持续垫乐与突发重音)
        avgBass = avgBass * 0.88 + rawBass * 0.12
        avgMid = avgMid * 0.88 + rawMid * 0.12
        avgTreble = avgTreble * 0.88 + rawTreble * 0.12

        // 3. 动态瞬态打击乐与重音抽取：
        // 门限必须同时满足两重过滤：
        //   a) 必须高出当前背景伴奏能量达 30%~35% (排除平稳人声和垫乐)；
        //   b) 必须达到绝对声学门限 (0.16 / 0.15 / 0.16)。
        // 平稳伴奏期间输出恒等于 0.0，音符安安静静平卧在底部舞台，杜绝持续微颤！
        let targetBass = Self.calculateBeatImpulse(
            raw: rawBass, avg: avgBass, peak: peakBass, multiplier: 1.35, minThreshold: 0.16, power: 1.8
        )
        let targetMid = Self.calculateBeatImpulse(
            raw: rawMid, avg: avgMid, peak: peakMid, multiplier: 1.30, minThreshold: 0.15, power: 1.8
        )
        let targetTreble = Self.calculateBeatImpulse(
            raw: rawTreble, avg: avgTreble, peak: peakTreble, multiplier: 1.35, minThreshold: 0.16, power: 1.9
        )

        // 4. Attack & Decay 物理运动模拟：
        // 鼓点爆发时迅速冲上高点 (Attack 0.90)；
        // 衰落时以较重重力迅速落回地面 (0.68 - 0.04)，并在 < 0.05 时硬截断归零贴地，杜绝尾部微幅颤动。
        smoothedBass = targetBass > smoothedBass
            ? (smoothedBass + (targetBass - smoothedBass) * 0.90)
            : max(0, smoothedBass * 0.68 - 0.04)
        smoothedMid = targetMid > smoothedMid
            ? (smoothedMid + (targetMid - smoothedMid) * 0.85)
            : max(0, smoothedMid * 0.70 - 0.04)
        smoothedTreble = targetTreble > smoothedTreble
            ? (smoothedTreble + (targetTreble - smoothedTreble) * 0.90)
            : max(0, smoothedTreble * 0.68 - 0.04)

        if smoothedBass < 0.05 { smoothedBass = 0 }
        if smoothedMid < 0.05 { smoothedMid = 0 }
        if smoothedTreble < 0.05 { smoothedTreble = 0 }

        self.currentLevels = (
            bass: CGFloat(smoothedBass),
            mid: CGFloat(smoothedMid),
            treble: CGFloat(smoothedTreble)
        )
    }

    /// 瞬态重拍冲击力计算：平稳背景输出 0.0，仅在显著超出背景的突发重击点爆发
    static func calculateBeatImpulse(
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
        smoothedBass = max(0, smoothedBass * 0.68 - 0.04)
        smoothedMid = max(0, smoothedMid * 0.70 - 0.04)
        smoothedTreble = max(0, smoothedTreble * 0.68 - 0.04)

        if smoothedBass < 0.05 { smoothedBass = 0 }
        if smoothedMid < 0.05 { smoothedMid = 0 }
        if smoothedTreble < 0.05 { smoothedTreble = 0 }

        self.currentLevels = (
            bass: CGFloat(smoothedBass),
            mid: CGFloat(smoothedMid),
            treble: CGFloat(smoothedTreble)
        )
    }

    /// 播放暂停或切歌时归零重置（保留 activeTapID，确保暂停后继续播放同一首歌时无需重新挂载 Tap 即可恢复频谱律动）
    func reset() {
        tapBuffer.resetSamples()
        smoothedBass = 0
        smoothedMid = 0
        smoothedTreble = 0
        avgBass = 0
        avgMid = 0
        avgTreble = 0
        peakBass = 0.20
        peakMid = 0.20
        peakTreble = 0.20
        isBandTrackerInitialized = false
        isAudioActive = false
        currentLevels = (0, 0, 0)
    }
}
