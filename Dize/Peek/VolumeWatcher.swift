// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import AudioToolbox
import Foundation

/// Tells when the volume changes, because that is when macOS shows its indicator right where the
/// lyrics are in the notch. Listens instead of polling, so it costs nothing in between.
final class VolumeWatcher {
    private let changed: () -> Void
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var deviceListener: AudioObjectPropertyListenerBlock?

    private static var output = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    private static var levels = [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute].map {
        AudioObjectPropertyAddress(mSelector: $0, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    init(changed: @escaping () -> Void) {
        self.changed = changed
        // Headphones coming and going change the device to listen to.
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.output, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.follow() }
        }
        follow()
    }

    private func follow() {
        if let deviceListener {
            for index in Self.levels.indices { AudioObjectRemovePropertyListenerBlock(device, &Self.levels[index], .main, deviceListener) }
        }
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &Self.output, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return deviceListener = nil }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.changed() }
        }
        for index in Self.levels.indices { AudioObjectAddPropertyListenerBlock(device, &Self.levels[index], .main, listener) }
        deviceListener = listener
    }
}
