//
//  AudioDeviceManager.swift
//  glMusic
//
//  Created by go love on 11/7/26.
//

import CoreAudio
import Foundation
import SwiftUI
import os

struct AudioOutputDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let transportType: UInt32

    var isBuiltIn: Bool { transportType == kAudioDeviceTransportTypeBuiltIn }
    var isBluetooth: Bool {
        transportType == kAudioDeviceTransportTypeBluetooth || transportType == kAudioDeviceTransportTypeBluetoothLE
    }
    var isDisplay: Bool {
        if transportType == kAudioDeviceTransportTypeDisplayPort || transportType == kAudioDeviceTransportTypeHDMI {
            return true
        }
        let lower = name.lowercased()
        return lower.contains("display") || lower.contains("dell") || lower.contains("lg")
            || lower.contains("benq") || lower.contains("asus")
    }
    var isAirPlay: Bool {
        transportType == kAudioDeviceTransportTypeAirPlay || name.localizedCaseInsensitiveContains("AirPlay")
    }

    var iconName: String {
        let lower = name.lowercased()
        if lower.contains("airpods max") { return "airpodsmax" }
        if lower.contains("airpods pro") { return "airpodspro" }
        if lower.contains("airpods") { return "airpods" }
        if isBluetooth || lower.contains("headphone") || lower.contains("耳机") { return "headphones" }
        if isDisplay { return "display" }
        if isAirPlay { return "airplayaudio" }
        if isBuiltIn { return "laptopcomputer" }
        if transportType == kAudioDeviceTransportTypeUSB { return "hifispeaker.fill" }
        return "speaker.wave.2.fill"
    }

    var transportDescription: String {
        if isAirPlay { return "隔空播放".localized }
        if isDisplay { return "外接显示器".localized }
        if isBluetooth { return "蓝牙 / 耳机".localized }
        if isBuiltIn { return "内置扬声器".localized }
        if transportType == kAudioDeviceTransportTypeUSB { return "USB 音频设备".localized }
        return "音频设备".localized
    }
}

/// 系统音频输出设备管理器 (基于 CoreAudio，支持事件防抖合并与代次防覆盖)
@MainActor
@Observable
final class AudioDeviceManager {
    static let shared = AudioDeviceManager()

    var outputDevices: [AudioOutputDevice] = []
    var currentDeviceID: AudioDeviceID = 0

    var currentDevice: AudioOutputDevice? {
        outputDevices.first { $0.id == currentDeviceID }
    }

    var buttonIconName: String {
        if let current = currentDevice {
            let lower = current.name.lowercased()
            if current.isBluetooth || lower.contains("airpods") || lower.contains("headphone") || current.name.contains("耳机") {
                return current.iconName
            }
        }
        return "airplayaudio"
    }

    private nonisolated static let devicesAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private nonisolated static let defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private nonisolated struct ListenerBlockBox: @unchecked Sendable {
        let block: AudioObjectPropertyListenerBlock
    }

    @ObservationIgnored private nonisolated let listenerBlockLock = OSAllocatedUnfairLock<ListenerBlockBox?>(initialState: nil)
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var refreshGeneration: UInt64 = 0

    private init() {
        refreshDevices()
        setupHardwareListeners()
    }

    deinit {
        removeHardwareListeners()
    }

    func refreshDevices() {
        refreshGeneration &+= 1
        let gen = refreshGeneration
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            // 合并同一热插拔瞬间连续触发的多次 CoreAudio 硬件属性通知
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled else { return }
            let snapshot = await Task.detached(priority: .userInitiated) {
                Self.queryOutputDevices()
            }.value
            guard !Task.isCancelled, let self, self.refreshGeneration == gen else { return }
            guard self.outputDevices != snapshot.devices || self.currentDeviceID != snapshot.defaultID else { return }
            withAnimation(.easeInOut(duration: 0.15)) {
                self.outputDevices = snapshot.devices
                self.currentDeviceID = snapshot.defaultID
            }
        }
    }

    private nonisolated static func readStringProperty(
        deviceID: AudioDeviceID,
        selector: AudioObjectPropertySelector,
        fallback: String = ""
    ) -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfStr: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &cfStr)
        return (status == noErr && cfStr != nil) ? (cfStr!.takeRetainedValue() as String) : fallback
    }

    private nonisolated static func queryOutputDevices() -> (devices: [AudioOutputDevice], defaultID: AudioDeviceID) {
        var propertySize: UInt32 = 0
        var address = devicesAddress
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &propertySize) == noErr else {
            return ([], 0)
        }

        let deviceCount = Int(propertySize / UInt32(MemoryLayout<AudioDeviceID>.size))
        var deviceIDs = [AudioDeviceID](repeating: 0, count: deviceCount)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &propertySize, &deviceIDs) == noErr else {
            return ([], 0)
        }

        var list: [AudioOutputDevice] = []
        list.reserveCapacity(deviceCount)
        var streamAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var transAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        for id in deviceIDs {
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streamAddress, 0, nil, &streamSize) == noErr && streamSize > 0 else {
                continue
            }
            let devName = readStringProperty(deviceID: id, selector: kAudioObjectPropertyName, fallback: "Unknown")
            let devUID = readStringProperty(deviceID: id, selector: kAudioDevicePropertyDeviceUID)
            var transType: UInt32 = 0
            var transSize = UInt32(MemoryLayout<UInt32>.size)
            AudioObjectGetPropertyData(id, &transAddress, 0, nil, &transSize, &transType)
            list.append(AudioOutputDevice(id: id, uid: devUID, name: devName, transportType: transType))
        }

        var defaultID: AudioDeviceID = 0
        var defSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        var defAddress = defaultDeviceAddress
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defAddress, 0, nil, &defSize, &defaultID)
        return (list, defaultID)
    }

    func selectDevice(_ device: AudioOutputDevice) {
        var devID = device.id
        var address = Self.defaultDeviceAddress
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0, nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &devID
        )
        if status == noErr {
            withAnimation(.easeInOut(duration: 0.15)) {
                self.currentDeviceID = device.id
            }
        }
    }

    func openSystemSoundSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func setupHardwareListeners() {
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refreshDevices() }
        }
        let boxed = ListenerBlockBox(block: block)
        listenerBlockLock.withLock { $0 = boxed }

        var devAddr = Self.devicesAddress
        var defAddr = Self.defaultDeviceAddress
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devAddr, DispatchQueue.main, block)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defAddr, DispatchQueue.main, block)
    }

    private nonisolated func removeHardwareListeners() {
        let block = listenerBlockLock.withLock { stored -> ListenerBlockBox? in
            defer { stored = nil }
            return stored
        }?.block
        guard let block else { return }
        var devAddr = Self.devicesAddress
        var defAddr = Self.defaultDeviceAddress
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devAddr, DispatchQueue.main, block)
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defAddr, DispatchQueue.main, block)
    }
}
