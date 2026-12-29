// Copyright © 2026 Ulaş Kılıçaslan
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation
import ImageIO

/// A 3×3 color summary of the album cover. However bright the cover is, the colors are darkened
/// enough for white text to be readable on top.
nonisolated struct ArtworkPalette: Equatable, Sendable {
    /// Linear RGB values, from top left to bottom right.
    let colors: [SIMD3<Double>]

    /// At this luminance the dimmest line in the panel (45% white) still has 3:1 contrast.
    static let maximumLuminance = 0.06
    private static let grid = 3
    private static let side = 48

    init?(imageData: Data) {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceThumbnailMaxPixelSize: 160] as CFDictionary
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        self.init(image: image)
    }

    init?(image: CGImage) {
        let side = Self.side, cell = side / Self.grid
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard isDrawn else { return nil }

        colors = (0..<Self.grid * Self.grid).map { index in
            let top = index / Self.grid * cell, left = index % Self.grid * cell
            var sum = SIMD3<Double>.zero, total = 0.0
            for y in top..<top + cell {
                for x in left..<left + cell {
                    let start = (y * side + x) * 4
                    let color = SIMD3(Double(pixels[start]), Double(pixels[start + 1]), Double(pixels[start + 2])) / 255
                    // Vivid colors weigh more, otherwise the average always turns muddy.
                    let weight = 0.1 + (color.max() - color.min())
                    sum += Self.linear(color) * weight
                    total += weight
                }
            }
            return Self.darkened(sum / total)
        }
    }

    static func luminance(_ linear: SIMD3<Double>) -> Double {
        (linear * SIMD3(0.2126, 0.7152, 0.0722)).sum()
    }

    private static func darkened(_ color: SIMD3<Double>) -> SIMD3<Double> {
        let luminance = luminance(color)
        return luminance > maximumLuminance ? color * (maximumLuminance / luminance) : color
    }

    private static func linear(_ color: SIMD3<Double>) -> SIMD3<Double> {
        func convert(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return SIMD3(convert(color.x), convert(color.y), convert(color.z))
    }
}
