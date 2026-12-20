import XCTest
import AVFoundation
import CoreAudio
@testable import OrcaMusic

final class AudioSpectrumManagerTests: XCTestCase {

    override func tearDown() async throws {
        await MainActor.run {
            AudioSpectrumManager.shared.reset()
        }
        try await super.tearDown()
    }

    @MainActor
    func testBeatImpulseSuppressesSteadyBackgroundAndRespondsToTransients() {
        let steady = AudioSpectrumManager.calculateBeatImpulse(
            raw: 0.40,
            avg: 0.40,
            peak: 0.80,
            multiplier: 1.35,
            minThreshold: 0.16,
            power: 1.8
        )
        XCTAssertEqual(steady, 0.0, accuracy: 0.0001)

        let transient = AudioSpectrumManager.calculateBeatImpulse(
            raw: 0.85,
            avg: 0.30,
            peak: 0.90,
            multiplier: 1.35,
            minThreshold: 0.16,
            power: 1.8
        )
        XCTAssertGreaterThan(transient, 0.5)
        XCTAssertLessThanOrEqual(transient, 1.0)
    }

    @MainActor
    func testUpdateLevelsIgnoresNonFiniteValuesAndResetsCleanly() {
        let manager = AudioSpectrumManager.shared
        manager.reset()

        manager.updateLevels(rawBass: .infinity, rawMid: 0.5, rawTreble: 0.5)
        XCTAssertFalse(manager.isAudioActive)
        XCTAssertEqual(manager.currentLevels.bass, 0.0, accuracy: 0.0001)

        manager.updateLevels(rawBass: 0.2, rawMid: 0.2, rawTreble: 0.2)
        manager.updateLevels(rawBass: 0.9, rawMid: 0.8, rawTreble: 0.7)
        XCTAssertTrue(manager.isAudioActive)
        XCTAssertGreaterThan(manager.currentLevels.bass, 0.0)

        manager.reset()
        XCTAssertFalse(manager.isAudioActive)
        XCTAssertEqual(manager.currentLevels.bass, 0.0, accuracy: 0.0001)
        XCTAssertEqual(manager.currentLevels.mid, 0.0, accuracy: 0.0001)
        XCTAssertEqual(manager.currentLevels.treble, 0.0, accuracy: 0.0001)
        XCTAssertEqual(manager.peakBass, 0.20, accuracy: 0.0001)
        XCTAssertEqual(manager.peakMid, 0.20, accuracy: 0.0001)
        XCTAssertEqual(manager.peakTreble, 0.20, accuracy: 0.0001)
    }

    @MainActor
    func testAudioTapBufferIngestsFloatPCMAndClearsDirtyFlag() {
        let manager = AudioSpectrumManager.shared
        manager.reset()

        let tapID = UUID()
        let format = AudioStreamBasicDescription(
            mSampleRate: 48_000,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4,
            mFramesPerPacket: 1,
            mBytesPerFrame: 4,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        manager.tapBuffer.handlePrepare(format: format, tapID: tapID)
        manager.tapBuffer.setActiveTapID(tapID)

        // 先推入低能量背景帧以初始化基线，再推入 440Hz 强瞬态脉冲触发节拍脉冲检测
        var quietSamples = (0..<1024).map { idx -> Float in
            sin(Float(idx) * 2.0 * .pi * 440.0 / 48_000.0) * 0.05
        }
        quietSamples.withUnsafeMutableBytes { rawBuf in
            var bufferList = AudioBufferList(
                mNumberBuffers: 1,
                mBuffers: AudioBuffer(
                    mNumberChannels: 1,
                    mDataByteSize: UInt32(rawBuf.count),
                    mData: rawBuf.baseAddress
                )
            )
            withUnsafeMutablePointer(to: &bufferList) { listPtr in
                manager.tapBuffer.ingestPCM(bufferListPointer: listPtr, numberFrames: 1024, tapID: tapID)
            }
        }
        manager.performSpectrumAnalysis()

        var pcmSamples = (0..<1024).map { idx -> Float in
            sin(Float(idx) * 2.0 * .pi * 440.0 / 48_000.0) * 0.85
        }
        pcmSamples.withUnsafeMutableBytes { rawBuf in
            var bufferList = AudioBufferList(
                mNumberBuffers: 1,
                mBuffers: AudioBuffer(
                    mNumberChannels: 1,
                    mDataByteSize: UInt32(rawBuf.count),
                    mData: rawBuf.baseAddress
                )
            )
            withUnsafeMutablePointer(to: &bufferList) { listPtr in
                manager.tapBuffer.ingestPCM(
                    bufferListPointer: listPtr,
                    numberFrames: 1024,
                    tapID: tapID
                )
            }
        }

        // 触发 FFT 分析应产生有效活跃电平，随后第二次无新样本进入时不再重复消费
        manager.performSpectrumAnalysis()
        XCTAssertTrue(manager.isAudioActive)
        XCTAssertGreaterThan(manager.currentLevels.mid, 0.1)

        var scratch = [Float](repeating: 0, count: 1024)
        XCTAssertNil(manager.tapBuffer.copyLatestSamples(into: &scratch))

        // 验证 NaN 输入会被 sanitizeClean
        var nanSamples = [Float](repeating: .nan, count: 1024)
        nanSamples.withUnsafeMutableBytes { rawBuf in
            var bufferList = AudioBufferList(
                mNumberBuffers: 1,
                mBuffers: AudioBuffer(
                    mNumberChannels: 1,
                    mDataByteSize: UInt32(rawBuf.count),
                    mData: rawBuf.baseAddress
                )
            )
            withUnsafeMutablePointer(to: &bufferList) { listPtr in
                manager.tapBuffer.ingestPCM(
                    bufferListPointer: listPtr,
                    numberFrames: 1024,
                    tapID: tapID
                )
            }
        }
        XCTAssertNotNil(manager.tapBuffer.copyLatestSamples(into: &scratch))
        XCTAssertTrue(scratch.allSatisfy { $0.isFinite })

        manager.tapBuffer.handleUnprepare(tapID: tapID)
    }

    func testAudioTapBufferConcurrentStress() async {
        let tapBuffer = AudioTapBuffer(fftSize: 1024)
        let tapID = UUID()
        let format = AudioStreamBasicDescription(
            mSampleRate: 44_100,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4,
            mFramesPerPacket: 1,
            mBytesPerFrame: 4,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        tapBuffer.handlePrepare(format: format, tapID: tapID)
        tapBuffer.setActiveTapID(tapID)

        let producer = Task.detached {
            var samples = [Float](repeating: 0.25, count: 256)
            for _ in 0..<200 {
                samples.withUnsafeMutableBytes { rawBuf in
                    var bufferList = AudioBufferList(
                        mNumberBuffers: 1,
                        mBuffers: AudioBuffer(
                            mNumberChannels: 1,
                            mDataByteSize: UInt32(rawBuf.count),
                            mData: rawBuf.baseAddress
                        )
                    )
                    withUnsafeMutablePointer(to: &bufferList) { listPtr in
                        tapBuffer.ingestPCM(bufferListPointer: listPtr, numberFrames: 256, tapID: tapID)
                    }
                }
            }
        }

        let consumer = Task.detached {
            var out = [Float](repeating: 0, count: 1024)
            for _ in 0..<200 {
                _ = tapBuffer.copyLatestSamples(into: &out)
            }
        }

        await producer.value
        await consumer.value
        tapBuffer.resetSamples()
    }
}
