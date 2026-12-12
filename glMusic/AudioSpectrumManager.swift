//
//  AudioSpectrumManager.swift
//  glMusic
//
//  Created by go love on 11/13/26.
//

import Foundation
import AVFoundation
import MediaToolbox
import Accelerate
import os

/// 实时音频采样缓冲区：显式标记为 `nonisolated`，由 `OSAllocatedUnfairLock` 保护，
/// 保证 CoreAudio 实时渲染线程与 `@MainActor` FFT 分析管线完全解耦且满足 Swift 6 严格并发。
nonisolated final class AudioTapBuffer: Sendable {
    struct TapFormat: Sendable {
        var sampleRate: Double = 44100.0
        var channels: UInt32 = 2
        var isFloat: Bool = true
        var isNonInterleaved: Bool = true
        var bitsPerChannel: UInt32 = 32
    }

    private struct State: @unchecked Sendable {
        var samples: [Float]
        var hasNewSamples: Bool = false
        var activeTapID: UUID?
        var currentTapFormat = TapFormat()
        var tapFormats: [UUID: TapFormat] = [:]
    }

    let fftSize: Int
    private let state: OSAllocatedUnfairLock<State>

    init(fftSize: Int) {
        self.fftSize = fftSize
        self.state = OSAllocatedUnfairLock(
            initialState: State(samples: [Float](repeating: 0, count: fftSize))
        )
    }

    func handlePrepare(format: AudioStreamBasicDescription, tapID: UUID) {
        let isFloat = (format.mFormatFlags & AudioFormatFlags(kAudioFormatFlagIsFloat)) != 0
        let isNonInterleaved = (format.mFormatFlags & AudioFormatFlags(kAudioFormatFlagIsNonInterleaved)) != 0
        let sampleRate = format.mSampleRate > 0 ? format.mSampleRate : 44100.0
        let parsed = TapFormat(
            sampleRate: sampleRate,
            channels: max(1, format.mChannelsPerFrame),
            isFloat: isFloat,
            isNonInterleaved: isNonInterleaved,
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
                st.samples.withUnsafeBufferPointer { src in
                    targetPtr.update(from: src.baseAddress!, count: fftSize)
                }
                st.hasNewSamples = false
                return st.currentTapFormat.sampleRate
            }
        }
    }

    func resetSamples() {
        state.withLock { st in
            st.hasNewSamples = false
            st.samples.withUnsafeMutableBufferPointer { buf in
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

        state.withLock { st in
            guard st.activeTapID == tapID else { return }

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
                let maxFramesInSecondBuffer = Int(buffers[1].mDataByteSize) / bytesPerSample
                count = min(count, maxFramesInSecondBuffer)
                secondData = ch1Data
            } else {
                secondData = nil
            }

            guard count > 0 else { return }

            let writeCount = min(count, fftSize)
            let sourceOffset = count - writeCount
            let destinationOffset: Int
            if writeCount < fftSize {
                let keepCount = fftSize - writeCount
                st.samples.withUnsafeMutableBufferPointer { dest in
                    let ptr = dest.baseAddress!
                    memmove(ptr, ptr.advanced(by: writeCount), keepCount * MemoryLayout<Float>.stride)
                }
                destinationOffset = keepCount
            } else {
                destinationOffset = 0
            }

            let didWrite = st.samples.withUnsafeMutableBufferPointer { dest -> Bool in
                let dPtr = dest.baseAddress!.advanced(by: destinationOffset)

                if fmt.isFloat && fmt.bitsPerChannel == 32 {
                    Self.writeNormalizedSamples(
                        as: Float.self,
                        firstData: firstData,
                        secondData: secondData,
                        sourceOffset: sourceOffset,
                        channelsPerBuffer: channelsPerBuffer,
                        isNonInterleaved: fmt.isNonInterleaved,
                        channels: Int(fmt.channels),
                        count: writeCount,
                        to: dPtr
                    ) { $0.isFinite ? $0 : 0 }
                    return true
                } else if !fmt.isFloat && fmt.bitsPerChannel == 16 {
                    Self.writeNormalizedSamples(
                        as: Int16.self,
                        firstData: firstData,
                        secondData: secondData,
                        sourceOffset: sourceOffset,
                        channelsPerBuffer: channelsPerBuffer,
                        isNonInterleaved: fmt.isNonInterleaved,
                        channels: Int(fmt.channels),
                        count: writeCount,
                        to: dPtr
                    ) { Float($0) / 32768.0 }
                    return true
                } else if !fmt.isFloat && fmt.bitsPerChannel == 32 {
                    let scale: Float = 1.0 / 2147483648.0
                    Self.writeNormalizedSamples(
                        as: Int32.self,
                        firstData: firstData,
                        secondData: secondData,
                        sourceOffset: sourceOffset,
                        channelsPerBuffer: channelsPerBuffer,
                        isNonInterleaved: fmt.isNonInterleaved,
                        channels: Int(fmt.channels),
                        count: writeCount,
                        to: dPtr
                    ) { Float($0) * scale }
                    return true
                }
                return false
            }
            if didWrite {
                st.hasNewSamples = true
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
        let channel0 = firstData.assumingMemoryBound(to: type).advanced(by: sourceOffset * channelsPerBuffer)
        if let secondData {
            let channel1 = secondData.assumingMemoryBound(to: type).advanced(by: sourceOffset)
            for idx in 0..<count {
                destination[idx] = (normalize(channel0[idx]) + normalize(channel1[idx])) * 0.5
            }
        } else if !isNonInterleaved && channels >= 2 {
            for idx in 0..<count {
                destination[idx] = (normalize(channel0[idx * channels]) + normalize(channel0[idx * channels + 1])) * 0.5
            }
        } else {
            for idx in 0..<count {
                destination[idx] = normalize(channel0[idx])
            }
        }
    }
}

/// 实时音频三频段（低音、中音、高音）频谱分析引擎
/// 基于 MTAudioProcessingTap 挂载到 AVPlayerItem 音频管线，零延迟截取 PCM 数据，
/// 并通过 Apple Accelerate (vDSP FFT) 毫秒级提取 Bass / Mid / Treble 能量与物理弹簧打击回弹。
@MainActor
final class AudioSpectrumManager {
    static let shared = AudioSpectrumManager()

    /// 经过物理平滑后的三频归一化高度 (0.0 ~ 1.0)
    /// - bass: 低音（底鼓、808贝斯、重低音，20Hz ~ 250Hz）
    /// - mid: 中音（人声歌唱、钢琴、主旋律吉他，250Hz ~ 3500Hz）
    /// - treble: 高音（踩镲、镲片、空气感高频，3500Hz ~ 16000Hz）
    var currentLevels: (bass: CGFloat, mid: CGFloat, treble: CGFloat) = (0, 0, 0)

    /// 当前是否有真实音频信号输入（若音轨未就绪或缓冲静音，则为 false，平滑回退至基准动效）
    var isAudioActive: Bool = false

    // MARK: - Lock-Protected Nonisolated Audio Tap Buffer

    let tapBuffer = AudioTapBuffer(fftSize: 1024)

    // MARK: - FFT & Accelerate Setup

    let log2n = 10 // 1024 points (~21.3ms @ 48kHz)
    let fftSize = 1024
    nonisolated(unsafe) let fftSetup: FFTSetup
    var hannWindow: [Float]

    // MARK: - Reusable FFT Buffers (杜绝 30 FPS 渲染循环中的频繁堆内存分配)

    var localSamplesBuffer: [Float]
    var windowedBuffer: [Float]
    var realpBuffer: [Float]
    var imagpBuffer: [Float]
    var magsBuffer: [Float]

    // MARK: - AGC & Beat Detection (自动增益与动态瞬态重拍检测)

    var peakBass: Float = 0.20
    var peakMid: Float = 0.20
    var peakTreble: Float = 0.20

    var avgBass: Float = 0.0
    var avgMid: Float = 0.0
    var avgTreble: Float = 0.0
    var isBandTrackerInitialized: Bool = false

    // MARK: - Physics State (Attack / Decay 弹簧回弹物理模型)

    var smoothedBass: Float = 0
    var smoothedMid: Float = 0
    var smoothedTreble: Float = 0

    // MARK: - Tap Lifecycle

    private let itemTapIDs = NSMapTable<AVPlayerItem, NSUUID>.weakToStrongObjects()

    private nonisolated final class TapContext: Sendable {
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

    // MARK: - MTAudioProcessingTap Setup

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
                let storage = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<TapContext>.fromOpaque(storage).release()
            },
            prepare: { tap, _, processingFormat in
                let storage = MTAudioProcessingTapGetStorage(tap)
                let context = Unmanaged<TapContext>.fromOpaque(storage).takeUnretainedValue()
                context.tapBuffer.handlePrepare(format: processingFormat.pointee, tapID: context.id)
            },
            unprepare: { tap in
                let storage = MTAudioProcessingTapGetStorage(tap)
                let context = Unmanaged<TapContext>.fromOpaque(storage).takeUnretainedValue()
                context.tapBuffer.handleUnprepare(tapID: context.id)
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

                let storage = MTAudioProcessingTapGetStorage(tap)
                let context = Unmanaged<TapContext>.fromOpaque(storage).takeUnretainedValue()
                context.tapBuffer.ingestPCM(
                    bufferListPointer: bufferListInOut,
                    numberFrames: numberFrames,
                    tapID: context.id
                )
            }
        )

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
    }

    private func registerTap(_ tapID: UUID, for item: AVPlayerItem, activateImmediately: Bool) {
        itemTapIDs.setObject(tapID as NSUUID, forKey: item)
        if activateImmediately {
            tapBuffer.setActiveTapID(tapID)
        }
    }

    /// 将音频探针挂载到指定的 AVPlayerItem 上
    func attachTap(to item: AVPlayerItem, activateImmediately: Bool = true) async {
        do {
            let tracks = try await item.asset.loadTracks(withMediaType: .audio)
            guard !Task.isCancelled, let track = tracks.first else { return }

            let tapID = UUID()
            guard let tap = makeAudioTap(id: tapID) else { return }
            registerTap(tapID, for: item, activateImmediately: activateImmediately)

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

    /// 切换当前生效的频谱数据源到指定 AVPlayerItem 对应的探针
    func activateTap(for item: AVPlayerItem?) {
        guard let item, let tapID = itemTapIDs.object(forKey: item) as UUID? else { return }
        tapBuffer.setActiveTapID(tapID)
    }

    // MARK: - Analysis (按需驱动 30 FPS 频域解析与物理阻尼)

    /// 由动画渲染循环按需调用，执行单帧 FFT 频域能量提取与物理阻尼计算
    func updateLevelsForNextFrame() {
        performSpectrumAnalysis()
    }
}
