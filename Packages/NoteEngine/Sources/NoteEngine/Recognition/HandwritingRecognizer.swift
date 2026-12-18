#if canImport(UIKit) && canImport(PencilKit)
import CryptoKit
import Foundation
import PencilKit
import Vision

/// Finds handwritten text in a page's ink with Apple's on-device Vision framework.
///
/// Results feed search, "convert to text", and the invisible text layer in PDF
/// exports. Only ink is recognized; imported PDFs already carry their own text.
public enum HandwritingRecognizer {
    public static func fingerprint(of inkData: Data) -> String {
        SHA256.hash(data: inkData).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    public static func recognize(_ drawing: PKDrawing, pageSize: PageSize, languages: [String]? = nil) async throws -> [PageRecognition.Line] {
        try Task.checkCancellation()
        HandwritingRecognitionDiagnostics.shared.record("start strokes=\(drawing.strokes.count) bounds=\(drawing.bounds) page=\(pageSize.width)x\(pageSize.height)")
        guard !drawing.strokes.isEmpty else { return [] }
        // Recognize only the area with ink, rendered large enough for small handwriting.
        let inkBounds = drawing.bounds.insetBy(dx: -12, dy: -12).intersection(CGRect(x: 0, y: 0, width: pageSize.width, height: pageSize.height))
        guard !inkBounds.isNull, inkBounds.width > 4, inkBounds.height > 4 else { return [] }
        let baseScale = InkRecognitionRasterScale.baseScale(bounds: inkBounds)
        let targetScales = InkRecognitionRasterScale.targetScales(
            strokeHeights: drawing.strokes.filter { !$0.maskedPathRanges.isEmpty }.map { $0.renderBounds.height },
            bounds: inkBounds)
        guard baseScale > 0, !targetScales.isEmpty,
              let baseImage = inkImage(drawing, bounds: inkBounds, scale: baseScale) else {
            HandwritingRecognitionDiagnostics.shared.record("image-unavailable bounds=\(inkBounds) baseScale=\(baseScale)")
            return []
        }

        HandwritingRecognitionDiagnostics.shared.capture(baseImage, label: "base")
        var readings: [[PageRecognition.Line]] = []
        var pixelSizes = Set<RasterPixelSize>()
        for (index, targetScale) in targetScales.enumerated() {
            try Task.checkCancellation()
            guard let image = resampledInkImage(baseImage, baseScale: baseScale, targetScale: targetScale) else {
                HandwritingRecognitionDiagnostics.shared.record("resample-unavailable reading=\(index) scale=\(targetScale)")
                if index == 0 { return [] }
                continue
            }
            guard pixelSizes.insert(RasterPixelSize(width: image.width, height: image.height)).inserted else { continue }
            HandwritingRecognitionDiagnostics.shared.capture(image, label: "reading-\(index)")
            readings.append(try recognizeImage(image, inkBounds: inkBounds, languages: languages))
            try Task.checkCancellation()
            if readings.count == 1, readings[0].isEmpty { return [] }
        }
        return InkRecognitionConsensus.resolve(readings)
    }

    private struct RasterPixelSize: Hashable {
        let width: Int
        let height: Int
    }

    private static func recognizeImage(_ image: CGImage, inkBounds: CGRect,
                                       languages: [String]?) throws -> [PageRecognition.Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = languages == nil
        if let languages { request.recognitionLanguages = languages }
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            let failure = error as NSError
            HandwritingRecognitionDiagnostics.shared.record("perform-error domain=\(failure.domain) code=\(failure.code)")
            throw error
        }
        let observations = request.results ?? []
        let lines = observations.compactMap { observation -> PageRecognition.Line? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            // Vision boxes are normalized with a bottom-left origin.
            let box = pageRect(for: observation.boundingBox, inkBounds: inkBounds)
            guard box.width > 0, box.height > 0 else { return nil }
            return PageRecognition.Line(text: candidate.string, confidence: Double(candidate.confidence),
                box: box)
        }
        HandwritingRecognitionDiagnostics.shared.record("result observations=\(observations.count) lines=\(lines.count) pixels=\(image.width)x\(image.height)")
        return lines.sorted { ($0.box.y, $0.box.x) < ($1.box.y, $1.box.x) }
    }

    static func pageRect(for normalizedBox: CGRect, inkBounds: CGRect) -> Rect {
        let originX = inkBounds.origin.x.isFinite ? Double(inkBounds.origin.x) : 0
        let originY = inkBounds.origin.y.isFinite ? Double(inkBounds.origin.y) : 0
        let empty = Rect(x: originX, y: originY, width: 0, height: 0)
        guard inkBounds.origin.x.isFinite, inkBounds.origin.y.isFinite,
              inkBounds.size.width.isFinite, inkBounds.size.height.isFinite,
              inkBounds.size.width > 0, inkBounds.size.height > 0,
              inkBounds.maxX.isFinite, inkBounds.maxY.isFinite,
              normalizedBox.origin.x.isFinite, normalizedBox.origin.y.isFinite,
              normalizedBox.size.width.isFinite, normalizedBox.size.height.isFinite,
              normalizedBox.size.width > 0, normalizedBox.size.height > 0,
              normalizedBox.maxX.isFinite, normalizedBox.maxY.isFinite else { return empty }
        let minX = max(0, normalizedBox.minX), maxNormalizedX = min(1, normalizedBox.maxX)
        let minY = max(0, normalizedBox.minY), maxNormalizedY = min(1, normalizedBox.maxY)
        guard maxNormalizedX > minX, maxNormalizedY > minY else { return empty }

        // Vision can overshoot the image edge by a fraction of a pixel. Map
        // clipped endpoints so exported/search boxes stay in the actual crop.
        let maxX = Double(inkBounds.maxX), maxY = Double(inkBounds.maxY)
        let left = min(maxX, max(originX, originX + Double(minX * inkBounds.width)))
        let top = min(maxY, max(originY, originY + Double((1 - maxNormalizedY) * inkBounds.height)))
        // Measure extents before adding page origins. Subtracting translated
        // absolute endpoints would change otherwise identical widths by an ULP.
        var width = Double((maxNormalizedX - minX) * inkBounds.width)
        var height = Double((maxNormalizedY - minY) * inkBounds.height)
        if left + width > maxX {
            width = max(0, min(width, maxX - left))
            if left + width > maxX { width = max(0, width.nextDown) }
        }
        if top + height > maxY {
            height = max(0, min(height, maxY - top))
            if top + height > maxY { height = max(0, height.nextDown) }
        }
        return Rect(x: left, y: top, width: width, height: height)
    }

    /// Resample the full-resolution native ink raster, rather than changing the
    /// way PencilKit renders fine stroke edges at a lower scale.
    static func resampledInkImage(_ image: CGImage, baseScale: CGFloat, targetScale: CGFloat) -> CGImage? {
        guard baseScale.isFinite, targetScale.isFinite, baseScale > 0, targetScale > 0 else { return nil }
        guard targetScale < baseScale else { return image }
        let ratio = targetScale / baseScale
        let size = CGSize(width: max(1, (CGFloat(image.width) * ratio).rounded()),
                          height: max(1, (CGFloat(image.height) * ratio).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size))
        }.cgImage
    }

    static func inkImage(_ drawing: PKDrawing, bounds: CGRect, scale: CGFloat) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            var ink = UIImage()
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                ink = drawing.image(from: bounds, scale: scale)
            }
            ink.draw(in: CGRect(origin: .zero, size: size))
        }
        return image.cgImage
    }
}

/// A bounded numeric trace for the isolated automation executable only.
private final class HandwritingRecognitionDiagnostics: @unchecked Sendable {
    static let shared = HandwritingRecognitionDiagnostics()
    private let lock = NSLock()
    private var count = 0
    private let captureLock = NSLock()
    private var imageCount = 0

    func capture(_ image: CGImage, label: String) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting"),
              ProcessInfo.processInfo.arguments.contains("-captureHandwritingRecognition") else { return }
        captureLock.lock()
        defer { captureLock.unlock() }
        guard imageCount < 48 else { return }
        imageCount += 1
        let sequence = imageCount
        do {
            guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
                  let data = UIImage(cgImage: image).pngData() else { return }
            let directory = caches.appendingPathComponent("MBNotesRecognitionDiagnostics", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let filename = "recognition-\(ProcessInfo.processInfo.processIdentifier)-\(sequence)-\(label)-\(UUID().uuidString).png"
            try data.write(to: directory.appendingPathComponent(filename), options: .atomic)
            let files = try FileManager.default.contentsOfDirectory(at: directory,
                includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])
                .filter { $0.lastPathComponent.hasPrefix("recognition-") && $0.pathExtension == "png" }
                .sorted {
                    let left = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    let right = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    return left < right
                }
            for file in files.prefix(max(0, files.count - 64)) { try FileManager.default.removeItem(at: file) }
            record("image filename=\(filename) pixels=\(image.width)x\(image.height)")
        } catch {
            let failure = error as NSError
            record("image-capture-error domain=\(failure.domain) code=\(failure.code)")
        }
    }

    func record(_ message: @autoclosure () -> String) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting") else { return }
        lock.lock()
        guard count < 64 else { lock.unlock(); return }
        count += 1
        let sequence = count
        lock.unlock()
        print("[Handwriting recognition] sequence=\(sequence) \(message())")
    }
}
#endif
