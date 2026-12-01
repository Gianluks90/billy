//
//  ProfilePhoto.swift
//  billy
//
//  The profile photo. Whatever the photo picker gives (a 12-megapixel HEIC, a PNG, any orientation) becomes a small
//  square JPEG before it is saved: a photo is data that travels to the other people of a shared account through
//  iCloud, so it has to stay light (a few tens of KB). Plain ImageIO and CoreGraphics: the same code on iPhone, iPad
//  and Mac, and testable without a screen.
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum ProfilePhoto {
    /// Side of the saved square, in pixels (an avatar is never shown bigger than a few hundred points).
    static let side = 256
    private static let jpegQuality = 0.8

    /// The photo as a square JPEG of at most `side` pixels, cut from the centre, with the orientation the picture
    /// was taken in applied. Nil if the data is not an image. It is never enlarged: a small photo stays small.
    static func prepare(_ data: Data, side: Int = side) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }

        // A thumbnail first: it reads a big photo at a reduced size instead of decoding all of it into memory.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side * 4,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }

        let length = min(thumbnail.width, thumbnail.height)
        guard length > 0 else { return nil }
        let crop = CGRect(x: (thumbnail.width - length) / 2, y: (thumbnail.height - length) / 2, width: length, height: length)
        guard let square = thumbnail.cropping(to: crop) else { return nil }

        let target = min(side, length)
        guard let context = CGContext(
            data: nil, width: target, height: target, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        // JPEG has no transparency: a PNG with see-through parts goes on white, not black.
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: target, height: target))
        context.interpolationQuality = .high
        context.draw(square, in: CGRect(x: 0, y: 0, width: target, height: target))
        guard let scaled = context.makeImage() else { return nil }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, scaled, [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// The image to draw, from the saved data. Nil if it can't be read (the badge then shows the initial).
    static func image(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
