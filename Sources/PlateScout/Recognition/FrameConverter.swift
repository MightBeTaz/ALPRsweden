import Accelerate
import CoreGraphics
import CoreVideo

/// A camera frame prepared for recognition: possibly downscaled BGRA, plus a
/// tightly packed BGR copy for OpenALPR.
struct PreparedFrame {
    /// BGRA pixels (after optional downscale). Valid only inside `FrameConverter.prepare`.
    var bgra: vImage_Buffer
    /// Packed BGR (3 bytes/pixel), present when requested.
    var bgr: UnsafePointer<UInt8>?
    var width: Int { Int(bgra.width) }
    var height: Int { Int(bgra.height) }
    /// The original full-resolution camera buffer (used by Apple Vision).
    var pixelBuffer: CVPixelBuffer
}

/// Converts camera buffers with Accelerate/vImage, reusing its scratch memory
/// between frames. Use from one queue only.
final class FrameConverter {
    private var scaled: UnsafeMutableRawPointer?
    private var scaledCapacity = 0
    private var bgr: UnsafeMutableRawPointer?
    private var bgrCapacity = 0

    deinit {
        scaled?.deallocate()
        bgr?.deallocate()
    }

    enum ConversionError: Error { case unsupportedFormat(OSType), vImage(vImage_Error) }

    func prepare<T>(_ pixelBuffer: CVPixelBuffer, maxWidth: Int, needBGR: Bool, _ body: (PreparedFrame) throws -> T) throws -> T {
        let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
        guard format == kCVPixelFormatType_32BGRA else { throw ConversionError.unsupportedFormat(format) }

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        var src = vImage_Buffer(data: CVPixelBufferGetBaseAddress(pixelBuffer),
                                height: vImagePixelCount(CVPixelBufferGetHeight(pixelBuffer)),
                                width: vImagePixelCount(CVPixelBufferGetWidth(pixelBuffer)),
                                rowBytes: CVPixelBufferGetBytesPerRow(pixelBuffer))

        var frameBuffer = src
        if maxWidth > 0, Int(src.width) > maxWidth {
            let w = maxWidth
            let h = max(1, Int((Double(src.height) * Double(w) / Double(src.width)).rounded()))
            let needed = w * 4 * h
            if needed > scaledCapacity {
                scaled?.deallocate()
                scaled = UnsafeMutableRawPointer.allocate(byteCount: needed, alignment: 64)
                scaledCapacity = needed
            }
            var dst = vImage_Buffer(data: scaled, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 4)
            let err = vImageScale_ARGB8888(&src, &dst, nil, vImage_Flags(kvImageNoFlags))
            guard err == kvImageNoError else { throw ConversionError.vImage(err) }
            frameBuffer = dst
        }

        var bgrPointer: UnsafePointer<UInt8>?
        if needBGR {
            let w = Int(frameBuffer.width), h = Int(frameBuffer.height)
            let needed = w * 3 * h
            if needed > bgrCapacity {
                bgr?.deallocate()
                bgr = UnsafeMutableRawPointer.allocate(byteCount: needed, alignment: 64)
                bgrCapacity = needed
            }
            var dst = vImage_Buffer(data: bgr, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 3)
            // Dropping the 4th channel of BGRA keeps the B,G,R order OpenALPR expects.
            let err = vImageConvert_RGBA8888toRGB888(&frameBuffer, &dst, vImage_Flags(kvImageNoFlags))
            guard err == kvImageNoError else { throw ConversionError.vImage(err) }
            bgrPointer = UnsafePointer(bgr!.assumingMemoryBound(to: UInt8.self))
        }

        return try body(PreparedFrame(bgra: frameBuffer, bgr: bgrPointer, pixelBuffer: pixelBuffer))
    }

    /// Copies a BGRA buffer into an independent CGImage (safe to keep after the frame is gone).
    static func makeImage(_ buffer: vImage_Buffer) -> CGImage? {
        let w = Int(buffer.width), h = Int(buffer.height)
        var packed = Data(count: w * h * 4)
        packed.withUnsafeMutableBytes { dst in
            guard let base = dst.baseAddress, let srcBase = buffer.data else { return }
            for row in 0..<h {
                memcpy(base + row * w * 4, srcBase + row * buffer.rowBytes, w * 4)
            }
        }
        guard let provider = CGDataProvider(data: packed as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info, provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

extension CGImage {
    /// Crops to a normalized rect (top-left origin), padded by `padding` of its size.
    func cropped(normalized r: (minX: Double, minY: Double, maxX: Double, maxY: Double), padding: Double = 0.15) -> CGImage? {
        let w = Double(width), h = Double(height)
        let padX = (r.maxX - r.minX) * padding, padY = (r.maxY - r.minY) * padding
        let rect = CGRect(x: (r.minX - padX) * w, y: (r.minY - padY) * h,
                          width: (r.maxX - r.minX + 2 * padX) * w, height: (r.maxY - r.minY + 2 * padY) * h)
            .intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard !rect.isNull, rect.width >= 2, rect.height >= 2 else { return nil }
        return cropping(to: rect.integral)
    }
}
