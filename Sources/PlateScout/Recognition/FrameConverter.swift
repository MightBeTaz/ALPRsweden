import Accelerate
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo

/// A camera frame prepared for recognition: cropped/zoomed, possibly enhanced
/// BGRA, plus a tightly packed BGR copy for OpenALPR.
struct PreparedFrame {
    /// BGRA pixels as handed to the engine. Valid only inside `FrameConverter.prepare`.
    var bgra: vImage_Buffer
    /// Packed BGR (3 bytes/pixel), present when requested.
    var bgr: UnsafePointer<UInt8>?
    var width: Int { Int(bgra.width) }
    var height: Int { Int(bgra.height) }
    /// The original full-resolution camera buffer (used by Apple Vision).
    var pixelBuffer: CVPixelBuffer
    /// The part of the full frame this frame covers (normalized, top-left origin).
    var crop: CGRect
}

/// Converts camera buffers with Accelerate/vImage (and Core Image for the
/// optional enhancement), reusing scratch memory between frames. One queue only.
final class FrameConverter {
    private var scaled: UnsafeMutableRawPointer?
    private var scaledCapacity = 0
    private var enhanced: UnsafeMutableRawPointer?
    private var enhancedCapacity = 0
    private var bgr: UnsafeMutableRawPointer?
    private var bgrCapacity = 0
    private lazy var ciContext = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])

    deinit {
        scaled?.deallocate()
        enhanced?.deallocate()
        bgr?.deallocate()
    }

    enum ConversionError: Error { case unsupportedFormat(OSType), vImage(vImage_Error) }

    /// - Parameters:
    ///   - crop: normalized part of the frame to use (zoom). `CGRect(0,0,1,1)` = whole frame.
    ///   - zoom: when > 1 the crop is enlarged by this factor (max 3840 px wide) so small plates
    ///     clear OpenALPR's minimum plate size.
    ///   - maxWidth: downscale limit when not zooming (0 = keep full resolution).
    func prepare<T>(_ pixelBuffer: CVPixelBuffer, crop: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
                    zoom: Double = 1, maxWidth: Int, needBGR: Bool, enhancement: ImageEnhancement = .off,
                    _ body: (PreparedFrame) throws -> T) throws -> T {
        let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
        guard format == kCVPixelFormatType_32BGRA else { throw ConversionError.unsupportedFormat(format) }

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        let fullW = CVPixelBufferGetWidth(pixelBuffer), fullH = CVPixelBufferGetHeight(pixelBuffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { throw ConversionError.vImage(kvImageNullPointerArgument) }

        // Crop (pointer offset, no copy).
        let x0 = min(max(0, Int(crop.minX * Double(fullW))), fullW - 16)
        let y0 = min(max(0, Int(crop.minY * Double(fullH))), fullH - 16)
        let cw = max(16, min(fullW - x0, Int(crop.width * Double(fullW))))
        let ch = max(16, min(fullH - y0, Int(crop.height * Double(fullH))))
        var src = vImage_Buffer(data: base + y0 * rowBytes + x0 * 4, height: vImagePixelCount(ch),
                                width: vImagePixelCount(cw), rowBytes: rowBytes)
        let actualCrop = CGRect(x: Double(x0) / Double(fullW), y: Double(y0) / Double(fullH),
                                width: Double(cw) / Double(fullW), height: Double(ch) / Double(fullH))

        // Target size: enlarge when zooming, otherwise optionally shrink.
        var tw = cw
        if zoom > 1.01 { tw = min(Int(Double(cw) * zoom), 3840) }
        else if maxWidth > 0, cw > maxWidth { tw = maxWidth }
        let th = max(1, Int((Double(ch) * Double(tw) / Double(cw)).rounded()))

        var frameBuffer = src
        if tw != cw {
            let needed = tw * 4 * th
            if needed > scaledCapacity {
                scaled?.deallocate()
                scaled = UnsafeMutableRawPointer.allocate(byteCount: needed, alignment: 64)
                scaledCapacity = needed
            }
            var dst = vImage_Buffer(data: scaled, height: vImagePixelCount(th), width: vImagePixelCount(tw), rowBytes: tw * 4)
            let err = vImageScale_ARGB8888(&src, &dst, nil, vImage_Flags(kvImageHighQualityResampling))
            guard err == kvImageNoError else { throw ConversionError.vImage(err) }
            frameBuffer = dst
        }

        if enhancement != .off {
            frameBuffer = try enhance(frameBuffer, strength: enhancement)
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

        return try body(PreparedFrame(bgra: frameBuffer, bgr: bgrPointer, pixelBuffer: pixelBuffer, crop: actualCrop))
    }

    /// Evens out exposure for plates: pulls blown highlights down, lifts shadows,
    /// removes colour, adds a little contrast and sharpens small characters.
    /// Runs on the GPU via Core Image into a separate scratch buffer.
    private func enhance(_ buffer: vImage_Buffer, strength: ImageEnhancement) throws -> vImage_Buffer {
        let w = Int(buffer.width), h = Int(buffer.height)
        guard let srcData = buffer.data else { return buffer }
        let needed = w * 4 * h
        if needed > enhancedCapacity {
            enhanced?.deallocate()
            enhanced = UnsafeMutableRawPointer.allocate(byteCount: needed, alignment: 64)
            enhancedCapacity = needed
        }
        guard let out = enhanced else { return buffer }

        let strong = strength == .strong
        let data = Data(bytesNoCopy: srcData, count: buffer.rowBytes * h, deallocator: .none)
        let input = CIImage(bitmapData: data, bytesPerRow: buffer.rowBytes, size: CGSize(width: w, height: h),
                            format: .BGRA8, colorSpace: nil)

        let hs = CIFilter.highlightShadowAdjust()
        hs.inputImage = input
        hs.highlightAmount = strong ? 0.35 : 0.65   // < 1 pulls highlights down
        hs.shadowAmount = strong ? 0.9 : 0.5        // > 0 lifts shadows
        hs.radius = 8

        let cc = CIFilter.colorControls()
        cc.inputImage = hs.outputImage
        cc.saturation = 0
        cc.contrast = strong ? 1.3 : 1.15
        cc.brightness = 0

        let us = CIFilter.unsharpMask()
        us.inputImage = cc.outputImage
        us.radius = 1.5
        us.intensity = strong ? 0.8 : 0.5

        guard let result = us.outputImage?.cropped(to: input.extent) else { return buffer }
        ciContext.render(result, toBitmap: out, rowBytes: w * 4, bounds: input.extent, format: .BGRA8, colorSpace: nil)
        return vImage_Buffer(data: out, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 4)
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

/// Maps between full-frame coordinates and a zoomed view: scaling by `zoom`
/// about `center` (both normalized, top-left origin). The visible/analysed
/// region is `crop`, and `apply` maps a full-frame point into it.
struct ZoomTransform: Equatable {
    var zoom: Double = 1
    var center = CGPoint(x: 0.5, y: 0.5)

    var crop: CGRect {
        let s = 1 / max(zoom, 1)
        return CGRect(x: center.x * (1 - s), y: center.y * (1 - s), width: s, height: s)
    }

    /// Full-frame normalized point → normalized point within the zoomed view.
    func apply(_ x: Double, _ y: Double) -> (Double, Double) {
        ((x - center.x) * zoom + center.x, (y - center.y) * zoom + center.y)
    }

    /// Normalized point within `crop` → full-frame normalized point.
    func unapplyFromCrop(_ x: Double, _ y: Double) -> (Double, Double) {
        let c = crop
        return (c.minX + x * c.width, c.minY + y * c.height)
    }
}
