//
//  AudioSpectrumManager.swift
//  OrcaMusic
//
//  Created by go love on 11/13/26.
//

import Foundation
import AVFoundation
import MediaToolbox
import Accelerate
import os

/// 实时音频采样环形缓冲区：nonisolated + OSAllocatedUnfairLock（RT 线程非阻塞 tryLock + 零 memmove 环形写入 + vDSP SIMD 下混）
final class AudioTapBuffer: Sendable {
    struct TapFormat: Sendable {
        var sampleRate: Double = 44100.0
        var channels: UInt32 = 2
        var isFloat: Bool = true
        var isNonInterleaved: Bool = true
        var bitsPerChannel: UInt32 = 32
    }

    private struct State: @unchecked Sendable {
        var ring: [Float]
        var writeIndex: Int = 0
        var hasNewSamples: Bool = false
        var isEnabled: Bool = true
        var activeTapID: UUID?
        var currentTapFormat = TapFormat()
        var tapFormats: [UUID: TapFormat] = [:]
    }

    let fftSize: Int
    private let state: OSAllocatedUnfairLock<State>

    init(fftSize: Int) {
        self.fftSize = fftSize
        self.state = OSAllocatedUnfairLock(
            initialState: State(ring: [Float](repeating: 0, count: fftSize))
        )
    }

    func setEnabled(_ enabled: Bool) {
        state.withLock { st in
            st.isEnabled = enabled
            if !enabled {
                st.hasNewSamples = false
            }
        }
    }

    func handlePrepare(format: AudioStreamBasicDescription, tapID: UUID) {
        let parsed = TapFormat(
            sampleRate: format.mSampleRate > 0 ? format.mSampleRate : 44100.0,
            channels: max(1, format.mChannelsPerFrame),
            isFloat: (format.mFormatFlags & AudioFormatFlags(kAudioFormatFlagIsFloat)) != 0,
            isNonInterleaved: (format.mFormatFlags & AudioFormatFlags(kAudioFormatFlagIsNonInterleaved)) != 0,
            bitsPerChannel: format.mBitsPerChannel
        )
        state.withLock { st in
            st.tapFormats[tapID] = parsed
            if st.activeTapID == tapID {
                st.currentTapFormat = parsed
            }
        }
    }

    func handleUnprepare(tapID: UUID) {
        _ = state.withLock { st in
            st.tapFormats.removeValue(forKey: tapID)
        }
    }

    func setActiveTapID(_ tapID: UUID) {
        state.withLock { st in
            st.activeTapID = tapID
            if let fmt = st.tapFormats[tapID] {
                st.currentTapFormat = fmt
            }
        }
    }

    func copyLatestSamples(into destination: inout [Float]) -> Double? {
        destination.withUnsafeMutableBufferPointer { dest in
            guard let destBase = dest.baseAddress else { return nil }
            let rawDestAddress = UInt(bitPattern: destBase)
            return state.withLock { st in
                guard st.hasNewSamples else { return nil }
                let targetPtr = UnsafeMutablePointer<Float>(bitPattern: rawDestAddress)!
                let head = st.writeIndex
                let tailCount = fftSize - head
                st.ring.withUnsafeBufferPointer { src in
                    let srcBase = src.baseAddress!
                    if tailCount > 0 {
                        targetPtr.update(from: srcBase.advanced(by: head), count: tailCount)
                    }
                    if head > 0 {
                        targetPtr.advanced(by: tailCount).update(from: srcBase, count: head)
                    }
                }
                st.hasNewSamples = false
                return st.currentTapFormat.sampleRate
            }
        }
    }

    func resetSamples() {
        state.withLock { st in
            st.hasNewSamples = false
            st.writeIndex = 0
            st.ring.withUnsafeMutableBufferPointer { buf in
                buf.baseAddress?.initialize(repeating: 0, count: buf.count)
            }
        }
    }

    func ingestPCM(
        bufferListPointer: UnsafeMutablePointer<AudioBufferList>,
        numberFrames: CMItemCount,
        tapID: UUID
    ) {
        guard numberFrames > 0 else { return }
        let bufferAddress = UInt(bitPattern: bufferListPointer)

        // CoreAudio 实时渲染线程使用非阻塞锁，绝不因主线程读取而产生优先级反转或爆音
        _ = state.withLockIfAvailable { st in
            guard st.isEnabled, st.activeTapID == tapID else { return }

            let fmt = st.currentTapFormat
            let resolvedListPointer = UnsafeMutablePointer<AudioBufferList>(bitPattern: bufferAddress)!
            let buffers = UnsafeMutableAudioBufferListPointer(resolvedListPointer)
            guard !buffers.isEmpty, let firstData = buffers[0].mData else { return }

            let bytesPerSample = max(1, Int(fmt.bitsPerChannel) / 8)
            let channelsPerBuffer = fmt.isNonInterleaved ? 1 : max(1, Int(fmt.channels))
            let maxFramesInFirstBuffer = Int(buffers[0].mDataByteSize) / (bytesPerSample * channelsPerBuffer)
            var count = min(Int(numberFrames), fftSize * 2, maxFramesInFirstBuffer)

            let secondData: UnsafeMutableRawPointer?
            if fmt.isNonInterleaved && buffers.count > 1, let ch1Data = buffers[1].mData {
                count = min(count, Int(buffers[1].mDataByteSize) / bytesPerSample)
                secondData = ch1Data
            } else {
                secondData = nil
            }

            guard count > 0 else { return }

            let writeCount = min(count, fftSize)
            let sourceOffset = count - writeCount
            let startWriteIdx = (writeCount == fftSize) ? 0 : st.writeIndex

            let didWrite = st.ring.withUnsafeMutableBufferPointer { dest -> Bool in
                let ringBase = dest.baseAddress!
                let firstChunk = min(writeCount, fftSize - startWriteIdx)
                let secondChunk = writeCount - firstChunk

                if fmt.isFloat && fmt.bitsPerChannel == 32 {
                    Self.writeFloat32Chunk(
                        firstData: firstData, secondData: secondData,
                        sourceOffset: sourceOffset, channelsPerBuffer: channelsPerBuffer,
                        isNonInterleaved: fmt.isNonInterleaved, channels: Int(fmt.channels),
                        count: firstChunk, to: ringBase.advanced(by: startWriteIdx)
                    )
                    if secondChunk > 0 {
                        Self.writeFloat32Chunk(
                            firstData: firstData, secondData: secondData,
                            sourceOffset: sourceOffset + firstChunk, channelsPerBuffer: channelsPerBuffer,
                            isNonInterleaved: fmt.isNonInterleaved, channels: Int(fmt.channels),
                            count: secondChunk, to: ringBase
                        )
                    }
                    return true
                } else if !fmt.isFloat && fmt.bitsPerChannel == 16 {
                    let norm: (Int16) -> Float = { Float($0) * (1.0 / 32768.0) }
                    Self.writeNormalizedSamples(
                        as: Int16.self, firstData: firstData, secondData: secondData,
                        sourceOffset: sourceOffset, channelsPerBuffer: channelsPerBuffer,
                        isNonInterleaved: fmt.isNonInterleaved, channels: Int(fmt.channels),
                        count: firstChunk, to: ringBase.advanced(by: startWriteIdx), normalize: norm
                    )
                    if secondChunk > 0 {
                        Self.writeNormalizedSamples(
                            as: Int16.self, firstData: firstData, secondData: secondData,
                            sourceOffset: sourceOffset + firstChunk, channelsPerBuffer: channelsPerBuffer,
                            isNonInterleaved: fmt.isNonInterleaved, channels: Int(fmt.channels),
                            count: secondChunk, to: ringBase, normalize: norm
                        )
                    }
                    return true
                } else if !fmt.isFloat && fmt.bitsPerChannel == 32 {
                    let norm: (Int32) -> Float = { Float($0) * (1.0 / 2147483648.0) }
                    Self.writeNormalizedSamples(
                        as: Int32.self, firstData: firstData, secondData: secondData,
                        sourceOffset: sourceOffset, channelsPerBuffer: channelsPerBuffer,
                        isNonInterleaved: fmt.isNonInterleaved, channels: Int(fmt.channels),
                        count: firstChunk, to: ringBase.advanced(by: startWriteIdx), normalize: norm
                    )
                    if secondChunk > 0 {
                        Self.writeNormalizedSamples(
                            as: Int32.self, firstData: firstData, secondData: secondData,
                            sourceOffset: sourceOffset + firstChunk, channelsPerBuffer: channelsPerBuffer,
                            isNonInterleaved: fmt.isNonInterleaved, channels: Int(fmt.channels),
                            count: secondChunk, to: ringBase, normalize: norm
                        )
                    }
                    return true
                }
                return false
            }

            if didWrite {
                st.writeIndex = (startWriteIdx + writeCount) % fftSize
                st.hasNewSamples = true
            }
        }
    }

    /// 32-bit Float SIMD 快速写入通道（vDSP 立体声平均 / memcpy + 向量化 NaN/Inf 守卫）
    @inline(__always)
    private static func writeFloat32Chunk(
        firstData: UnsafeMutableRawPointer,
        secondData: UnsafeMutableRawPointer?,
        sourceOffset: Int,
        channelsPerBuffer: Int,
        isNonInterleaved: Bool,
        channels: Int,
        count: Int,
        to destination: UnsafeMutablePointer<Float>
    ) {
        let ch0 = firstData.assumingMemoryBound(to: Float.self).advanced(by: sourceOffset * channelsPerBuffer)
        if let secondData {
            let ch1 = secondData.assumingMemoryBound(to: Float.self).advanced(by: sourceOffset)
            var half: Float = 0.5
            vDSP_vasm(ch0, 1, ch1, 1, &half, destination, 1, vDSP_Length(count))
        } else if !isNonInterleaved && channels >= 2 {
            var half: Float = 0.5
            vDSP_vasm(ch0, vDSP_Stride(channels), ch0.advanced(by: 1), vDSP_Stride(channels), &half, destination, 1, vDSP_Length(count))
        } else {
            destination.update(from: ch0, count: count)
        }

        // 用一次 SIMD 平方和快速检测整块是否存在 NaN/Inf，仅异常时才标量清零
        var sumSq: Float = 0
        vDSP_svesq(destination, 1, &sumSq, vDSP_Length(count))
        if !sumSq.isFinite {
            for idx in 0..<count where !destination[idx].isFinite {
                destination[idx] = 0
            }
        }
    }

    private static func writeNormalizedSamples<Sample>(
        as type: Sample.Type,
        firstData: UnsafeMutableRawPointer,
        secondData: UnsafeMutableRawPointer?,
        sourceOffset: Int,
        channelsPerBuffer: Int,
        isNonInterleaved: Bool,
        channels: Int,
        count: Int,
        to destination: UnsafeMutablePointer<Float>,
        normalize: (Sample) -> Float
    ) {
        let ch0 = firstData.assumingMemoryBound(to: type).advanced(by: sourceOffset * channelsPerBuffer)
        if let secondData {
            let ch1 = secondData.assumingMemoryBound(to: type).advanced(by: sourceOffset)
            for idx in 0..<count {
                destination[idx] = (normalize(ch0[idx]) + normalize(ch1[idx])) * 0.5
            }
        } else if !isNonInterleaved && channels >= 2 {
            for idx in 0..<count {
                destination[idx] = (normalize(ch0[idx * channels]) + normalize(ch0[idx * channels + 1])) * 0.5
            }
        } else {
            for idx in 0..<count {
                destination[idx] = normalize(ch0[idx])
            }
        }
    }
}

/// 单个频段的自适应增益、背景均值追踪与物理攻防衰减状态器
struct SpectrumBandTracker {
    let multiplier: Float
    let minThreshold: Float
    let power: Float
    let attackRate: Float
    let decayRate: Float

    var peak: Float = 0.20
    var avg: Float = 0.0
    var smoothed: Float = 0.0

    mutating func initialize(raw: Float) {
        avg = raw
        peak = max(raw * 1.5, 0.20)
    }

    mutating func update(raw: Float) -> CGFloat {
        peak = max(peak * 0.993, raw, 0.20)
        avg = avg * 0.88 + raw * 0.12
        let target = AudioSpectrumManager.calculateBeatImpulse(
            raw: raw, avg: avg, peak: peak,
            multiplier: multiplier, minThreshold: minThreshold, power: power
        )
        smoothed = target > smoothed
            ? (smoothed + (target - smoothed) * attackRate)
            : max(0, smoothed * decayRate - 0.04)
        if smoothed < 0.05 { smoothed = 0 }
        return CGFloat(smoothed)
    }

    mutating func decay() -> CGFloat {
        smoothed = max(0, smoothed * decayRate - 0.04)
        if smoothed < 0.05 { smoothed = 0 }
        return CGFloat(smoothed)
    }

    mutating func reset() {
        smoothed = 0
        avg = 0
        peak = 0.20
    }
}

/// 实时音频三频段（低音、中音、高音）频谱分析引擎
@MainActor
final class AudioSpectrumManager {
    static let shared = AudioSpectrumManager()

    var currentLevels: (bass: CGFloat, mid: CGFloat, treble: CGFloat) = (0, 0, 0)
    var isAudioActive: Bool = false

    let tapBuffer = AudioTapBuffer(fftSize: 1024)

    let log2n = 10
    let fftSize = 1024
    nonisolated(unsafe) let fftSetup: FFTSetup
    var hannWindow: [Float]

    var localSamplesBuffer: [Float]
    var windowedBuffer: [Float]
    var realpBuffer: [Float]
    var imagpBuffer: [Float]
    var magsBuffer: [Float]

    // MARK: - Cached SampleRate Bin Ranges

    var cachedSampleRate: Double = 0
    var cachedBins: (bStart: Int, bCount: Int, mStart: Int, mCount: Int, tStart: Int, tCount: Int) = (1, 1, 2, 1, 3, 1)

    // MARK: - Three-Band Trackers (Bass / Mid / Treble)

    var bassTracker = SpectrumBandTracker(multiplier: 1.35, minThreshold: 0.16, power: 1.8, attackRate: 0.90, decayRate: 0.68)
    var midTracker = SpectrumBandTracker(multiplier: 1.30, minThreshold: 0.15, power: 1.8, attackRate: 0.85, decayRate: 0.70)
    var trebleTracker = SpectrumBandTracker(multiplier: 1.35, minThreshold: 0.16, power: 1.9, attackRate: 0.90, decayRate: 0.68)
    var isBandTrackerInitialized: Bool = false

    var peakBass: Float { bassTracker.peak }
    var peakMid: Float { midTracker.peak }
    var peakTreble: Float { trebleTracker.peak }

    // MARK: - Tap Lifecycle

    private let itemTapIDs = NSMapTable<AVPlayerItem, NSUUID>.weakToStrongObjects()

    final class TapContext: Sendable {
        let tapBuffer: AudioTapBuffer
        let id: UUID
        init(tapBuffer: AudioTapBuffer, id: UUID) {
            self.tapBuffer = tapBuffer
            self.id = id
        }
    }

    private init() {
        self.fftSetup = vDSP_create_fftsetup(vDSP_Length(log2n), FFTRadix(kFFTRadix2))!
        var window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        self.hannWindow = window

        self.localSamplesBuffer = [Float](repeating: 0, count: fftSize)
        self.windowedBuffer = [Float](repeating: 0, count: fftSize)
        self.realpBuffer = [Float](repeating: 0, count: fftSize / 2)
        self.imagpBuffer = [Float](repeating: 0, count: fftSize / 2)
        self.magsBuffer = [Float](repeating: 0, count: fftSize / 2)
    }

    deinit {
        vDSP_destroy_fftsetup(fftSetup)
    }

    private func makeAudioTap(id: UUID) -> MTAudioProcessingTap? {
        let context = TapContext(tapBuffer: tapBuffer, id: id)
        let clientPtr = UnsafeMutableRawPointer(Unmanaged.passRetained(context).toOpaque())
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: clientPtr,
            init: { _, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
            },
            finalize: { tap in
                Unmanaged<TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, processingFormat in
                let context = Unmanaged<TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                context.tapBuffer.handlePrepare(format: processingFormat.pointee, tapID: context.id)
            },
            unprepare: { tap in
                let context = Unmanaged<TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                context.tapBuffer.handleUnprepare(tapID: context.id)
            },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(
                    tap, numberFrames, bufferListInOut, flagsOut, nil, numberFramesOut
                )
                guard status == noErr else { return }
                let context = Unmanaged<TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                context.tapBuffer.ingestPCM(
                    bufferListPointer: bufferListInOut,
                    numberFrames: numberFrames,
                    tapID: context.id
                )
            }
        )

        #if compiler(>=6.2)
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PreEffects,
            &tap
        )
        guard status == noErr else {
            Unmanaged<TapContext>.fromOpaque(clientPtr).release()
            AppLogger.audio.warning("创建 MTAudioProcessingTap 失败: \(status)")
            return nil
        }
        return tap
        #else
        var tap: Unmanaged<MTAudioProcessingTap>?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PreEffects,
            &tap
        )
        guard status == noErr else {
            Unmanaged<TapContext>.fromOpaque(clientPtr).release()
            AppLogger.audio.warning("创建 MTAudioProcessingTap 失败: \(status)")
            return nil
        }
        return tap?.takeRetainedValue()
        #endif
    }

    func attachTap(to item: AVPlayerItem, activateImmediately: Bool = true) async {
        // 避免重复为同一 item 挂载探针（如预加载阶段已挂载过）
        if let existingID = itemTapIDs.object(forKey: item) as UUID? {
            if activateImmediately {
                tapBuffer.setActiveTapID(existingID)
            }
            return
        }
        do {
            let tracks = try await item.asset.loadTracks(withMediaType: .audio)
            guard !Task.isCancelled, let track = tracks.first else { return }

            let tapID = UUID()
            guard let tap = makeAudioTap(id: tapID) else { return }
            itemTapIDs.setObject(tapID as NSUUID, forKey: item)
            if activateImmediately {
                tapBuffer.setActiveTapID(tapID)
            }

            let params = AVMutableAudioMixInputParameters(track: track)
            params.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [params]
            item.audioMix = mix
            AppLogger.audio.debug("成功挂载音频实时频谱监听探针")
        } catch {
            AppLogger.audio.warning("挂载音频探针异常: \(error.localizedDescription, privacy: .public)")
        }
    }

    func activateTap(for item: AVPlayerItem?) {
        guard let item, let tapID = itemTapIDs.object(forKey: item) as UUID? else { return }
        tapBuffer.setActiveTapID(tapID)
    }
}
