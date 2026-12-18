import UIKit

/// Finds the actual light native thumb inside the AX slider frame in the gate's
/// explicit Dark appearance. A missing or ambiguous thumb fails before contact.
struct NativeSliderThumbEvidence {
    enum Failure: Error { case invalid(String) }

    static func center(in image: UIImage, screenFrame: CGRect, sliderFrame: CGRect) throws -> CGPoint {
        guard let source = image.cgImage, let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              screenFrame.contains(sliderFrame), sliderFrame.width > 40, sliderFrame.height > 12 else {
            throw Failure.invalid("Require the actual visible native slider frame inside the window")
        }
        let scaleX = CGFloat(source.width) / screenFrame.width
        let scaleY = CGFloat(source.height) / screenFrame.height
        let rect = CGRect(x: (sliderFrame.minX - screenFrame.minX) * scaleX,
                          y: (sliderFrame.minY - screenFrame.minY) * scaleY,
                          width: sliderFrame.width * scaleX, height: sliderFrame.height * scaleY)
        guard let crop = source.cropping(to: rect) else { throw Failure.invalid("Crop the actual slider") }
        let width = crop.width, height = crop.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { throw Failure.invalid("Decode the actual slider screenshot") }
        var remaining = (0..<(width * height)).map { index in
            let offset = index * 4
            return pixels[offset] > 235 && pixels[offset + 1] > 235 && pixels[offset + 2] > 235
        }
        var candidates: [CGRect] = []
        for seed in remaining.indices where remaining[seed] {
            remaining[seed] = false
            var component = [seed], cursor = 0
            var left = seed % width, right = left, top = seed / width, bottom = top
            while cursor < component.count {
                let index = component[cursor]; cursor += 1
                let x = index % width, y = index / width
                left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y)
                let neighbors = [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                for (nx, ny) in neighbors where nx >= 0 && nx < width && ny >= 0 && ny < height {
                    let next = ny * width + nx
                    if remaining[next] { remaining[next] = false; component.append(next) }
                }
            }
            let bounds = CGRect(x: CGFloat(left) / scaleX, y: CGFloat(top) / scaleY,
                                width: CGFloat(right - left + 1) / scaleX, height: CGFloat(bottom - top + 1) / scaleY)
            // Reject label glyphs and the track; require a filled capsule-sized
            // component. Dimensions classify the observed thumb, never its position.
            if bounds.width >= 14 && bounds.width <= 64 && bounds.height >= 14 && bounds.height <= 48,
               bounds.width / bounds.height >= 0.7 && bounds.width / bounds.height <= 2.5,
               Double(component.count) / Double((right - left + 1) * (bottom - top + 1)) > 0.6 {
                candidates.append(bounds)
            }
        }
        guard candidates.count == 1, let thumb = candidates.first else {
            throw Failure.invalid("Require exactly one actual visible native thumb; observed \(candidates)")
        }
        return CGPoint(x: sliderFrame.minX + thumb.midX, y: sliderFrame.minY + thumb.midY)
    }
}
