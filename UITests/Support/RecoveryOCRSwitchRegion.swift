import UIKit
import XCTest

/// Raw pixels of the admitted OCR switch, captured around one activation.
///
/// The hosted retry gate needs to distinguish "the event never reached the
/// control" from "the control reacted and the app declined". A switch that
/// received a touch redraws its thumb within the same frame, so an unchanged
/// region is positive evidence that no activation was delivered to it. The
/// capture is bounded to the admitted frame and never reads application state.
struct RecoveryOCRSwitchRegion {
    static let maximumPoints: CGFloat = 256

    private let width: Int
    private let height: Int
    private let bytes: [UInt8]

    static func capture(frame: CGRect) -> RecoveryOCRSwitchRegion? {
        guard frame.width >= 1, frame.height >= 1,
              frame.width <= maximumPoints, frame.height <= maximumPoints,
              frame.minX.isFinite, frame.minY.isFinite else { return nil }
        let image = XCUIScreen.main.screenshot().image
        guard let source = image.cgImage, image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = CGFloat(source.width) / image.size.width
        guard scale > 0 else { return nil }
        let pixels = CGRect(x: frame.minX * scale, y: frame.minY * scale,
                            width: frame.width * scale, height: frame.height * scale).integral
        guard let cropped = source.cropping(to: pixels) else { return nil }
        let width = cropped.width
        let height = cropped.height
        guard width > 0, height > 0,
              width <= Int(maximumPoints) * 4, height <= Int(maximumPoints) * 4 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                              | CGBitmapInfo.byteOrder32Little.rawValue) else { return false }
            context.interpolationQuality = .none
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        return RecoveryOCRSwitchRegion(width: width, height: height, bytes: bytes)
    }

    func isIdentical(to other: RecoveryOCRSwitchRegion) -> Bool {
        width == other.width && height == other.height && bytes == other.bytes
    }
}
