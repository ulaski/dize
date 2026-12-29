// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// A layer of its own just above the desktops. A window that joins every desktop still vanishes for
/// a moment while you swipe between them; a window in this layer doesn't move at all.
///
/// macOS has no public way to do this, so the functions are looked up at run time. If a future
/// version drops them, the notch simply goes back to vanishing during a swipe.
final class NotchSpace {
    static let shared = NotchSpace()

    /// Desktops are at 0 and the lock screen is at 300, so the lyrics never show up on the latter.
    private static let level: Int32 = 1

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32
    private typealias CopySpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    private let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
    private var connection: Int32 = 0
    private var space: UInt64 = 0
    private var addWindows: AddWindows?

    private init() {
        guard let mainConnection = function("SLSMainConnectionID", as: MainConnection.self),
              let create = function("SLSSpaceCreate", as: Create.self),
              let setLevel = function("SLSSpaceSetAbsoluteLevel", as: SetLevel.self),
              let show = function("SLSShowSpaces", as: Show.self),
              let addWindows = function("SLSSpaceAddWindowsAndRemoveFromSpaces", as: AddWindows.self) else { return }
        connection = mainConnection()
        space = create(connection, 1, nil)
        guard space != 0 else { return }
        _ = setLevel(connection, space, Self.level)
        _ = show(connection, [space] as CFArray)
        self.addWindows = addWindows
    }

    /// The window must already be on screen, before that it has no number.
    func add(_ window: NSWindow) {
        guard window.windowNumber > 0 else { return }
        let everyKindOfSpace: Int32 = 7
        _ = addWindows?(connection, space, [window.windowNumber] as CFArray, everyKindOfSpace)
    }

    func contains(_ window: NSWindow) -> Bool {
        guard space != 0, let copySpaces = function("SLSCopySpacesForWindows", as: CopySpaces.self) else { return false }
        // 15 also covers custom layers like this one, which 7 leaves out.
        let spaces = copySpaces(connection, 15, [window.windowNumber] as CFArray)?.takeRetainedValue() as? [UInt64]
        return spaces == [space]
    }

    private func function<T>(_ name: String, as type: T.Type) -> T? {
        library.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }
}
