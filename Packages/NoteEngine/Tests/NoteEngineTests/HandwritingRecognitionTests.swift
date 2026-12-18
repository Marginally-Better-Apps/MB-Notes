#if canImport(UIKit)
import Foundation
import PencilKit
import Testing
import UIKit
import Vision
@testable import NoteEngine

@MainActor @Suite(.serialized) struct HandwritingRecognitionTests {
    /// Actual six-stroke app handwriting captured before size normalization.
    /// No expected words or custom vocabulary are supplied to Vision.
    @Test func oversizedNativeHandwritingRecognizesAfterProductionRasterNormalization() throws {
        let url = try #require(Bundle.module.url(forResource: "native-note", withExtension: "png"))
        let original = try #require(UIImage(data: Data(contentsOf: url))?.cgImage)
        #expect(original.width == 1203 && original.height == 510)
        let inkBounds = CGRect(x: 40, y: 60, width: 401, height: 170)
        // Captured native renderBounds heights; the short crossbars must not
        // lower the estimated character size.
        let target = InkRecognitionRasterScale.targetScale(
            strokeHeights: [146, 144, 4, 144, 146, 4], bounds: inkBounds)
        let image = try #require(HandwritingRecognizer.resampledInkImage(original,
            baseScale: InkRecognitionRasterScale.baseScale(bounds: inkBounds), targetScale: target))
        #expect(image.width == 265 && image.height == 113)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let observations = try #require(request.results)
        #expect(observations.count == 1)
        let observation = try #require(observations.first)
        let candidate = try #require(observation.topCandidates(1).first)
        print("[Ink regression] pixels=\(image.width)x\(image.height) actual=\(candidate.string) confidence=\(candidate.confidence) box=\(observation.boundingBox)")
        #expect(candidate.string == "NOTE")
        #expect(candidate.confidence > 0.8)
        let box = HandwritingRecognizer.pageRect(for: observation.boundingBox, inkBounds: inkBounds)
        #expect(box.width > 0 && box.height > 0)
        #expect(box.x >= inkBounds.minX && box.y >= inkBounds.minY)
        #expect(box.x + box.width <= inkBounds.maxX)
        #expect(box.y + box.height <= inkBounds.maxY)
        // The same normalized observation maps into page points, regardless of
        // OCR raster size. Translating the ink region must translate its result.
        let translated = HandwritingRecognizer.pageRect(for: observation.boundingBox,
            inkBounds: inkBounds.offsetBy(dx: 90, dy: 120))
        #expect(abs(translated.x - box.x - 90) < 0.000001)
        #expect(abs(translated.y - box.y - 120) < 0.000001)
        #expect(translated.width == box.width && translated.height == box.height)
    }

    @Test func actualSavedIPadStrokesRecognizeThroughTheProductionPipeline() async throws {
        let url = try #require(Bundle.module.url(forResource: "native-ipad-original", withExtension: "drawing"))
        let drawing = try InkDrawingArchive.drawing(from: Data(contentsOf: url), requiringIntegrity: true)
        #expect(drawing.strokes.count == 6)
        let lines = try await HandwritingRecognizer.recognize(drawing,
            pageSize: PageSize(width: 612, height: 792))
        #expect(lines.count == 1)
        let line = try #require(lines.first)
        print("[Ink regression] actual iPad archive result=\(line.text) confidence=\(line.confidence) box=\(line.box)")
        #expect(line.text == "NOTE")
        #expect(line.confidence > 0.8)
        let area = drawing.bounds.insetBy(dx: -12, dy: -12)
            .intersection(CGRect(x: 0, y: 0, width: 612, height: 792))
        #expect(line.box.x.isFinite && line.box.y.isFinite)
        #expect(line.box.width > 0 && line.box.height > 0)
        #expect(line.box.x >= area.minX && line.box.y >= area.minY)
        #expect(line.box.x + line.box.width <= area.maxX)
        #expect(line.box.y + line.box.height <= area.maxY)

        let translatedDrawing = drawing.transformed(using: CGAffineTransform(translationX: 80, y: 110))
        let translatedLines = try await HandwritingRecognizer.recognize(translatedDrawing,
            pageSize: PageSize(width: 612, height: 792))
        #expect(translatedLines.count == 1)
        let translated = try #require(translatedLines.first)
        #expect(translated.text == "NOTE")
        #expect(translated.confidence > 0.8)
        #expect(abs(translated.box.x - line.box.x - 80) <= 1)
        #expect(abs(translated.box.y - line.box.y - 110) <= 1)
        #expect(abs(translated.box.width - line.box.width) <= 1)
        #expect(abs(translated.box.height - line.box.height) <= 1)
    }

    @Test func actualIPadAutomaticSelectionRecognizesThroughTheProductionPipeline() async throws {
        let url = try #require(Bundle.module.url(forResource: "native-ipad-auto", withExtension: "drawing"))
        let original = try InkDrawingArchive.drawing(from: Data(contentsOf: url), requiringIntegrity: true)
        #expect(original.strokes.count == 7)
        // The baseline stroke predates the six actual selected handwriting strokes.
        let drawing = PKDrawing(strokes: Array(original.strokes.dropFirst()))
        let lines = try await HandwritingRecognizer.recognize(drawing,
            pageSize: PageSize(width: 612, height: 792))
        #expect(lines.count == 1)
        let line = try #require(lines.first)
        print("[Ink regression] actual iPad automatic result=\(line.text) confidence=\(line.confidence) box=\(line.box)")
        #expect(line.text == "NOTE")
        #expect(line.confidence > 0.8)
        let area = drawing.bounds.insetBy(dx: -12, dy: -12)
            .intersection(CGRect(x: 0, y: 0, width: 612, height: 792))
        #expect(line.box.x.isFinite && line.box.y.isFinite)
        #expect(line.box.width > 0 && line.box.height > 0)
        #expect(line.box.x >= area.minX && line.box.y >= area.minY)
        #expect(line.box.x + line.box.width <= area.maxX)
        #expect(line.box.y + line.box.height <= area.maxY)
    }

    @Test func aCancelledRecognitionDoesNotReturnLines() async throws {
        let url = try #require(Bundle.module.url(forResource: "native-ipad-original", withExtension: "drawing"))
        let drawing = try InkDrawingArchive.drawing(from: Data(contentsOf: url), requiringIntegrity: true)
        // This task cannot start on the main actor until the test yields below.
        let task = Task { @MainActor in
            try await HandwritingRecognizer.recognize(drawing, pageSize: PageSize(width: 612, height: 792))
        }
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("A cancelled handwriting request must throw before returning lines")
        } catch is CancellationError {
            // Cancellation is distinct from a valid empty recognition.
        }
    }

    @Test func actualVisionEdgeOvershootClipsToTheCapturedCrop() {
        let crop = CGRect(x: 59, y: 420, width: 424, height: 185)
        let actual = CGRect(x: -0.001768319858490569, y: 0.05921270971917259,
                            width: 0.9958443198584906, height: 0.8640290548103041)
        let clipped = HandwritingRecognizer.pageRect(for: actual, inkBounds: crop)
        let expectedX = Double(crop.minX)
        print("[Ink geometry edge] x=\(String(format: "%.20g", clipped.x)) expected=\(String(format: "%.20g", expectedX)) xBits=\(String(clipped.x.bitPattern, radix: 16)) expectedBits=\(String(expectedX.bitPattern, radix: 16)) mixed=\(clipped.x == crop.minX) double=\(clipped.x == expectedX)")
        #expect(clipped.x == Double(crop.minX))
        #expect(clipped.width > 0 && clipped.height > 0)
        #expect(clipped.y >= crop.minY && clipped.y + clipped.height <= crop.maxY)
        #expect(clipped.x + clipped.width <= crop.maxX)
        let translatedCrop = crop.offsetBy(dx: 90, dy: 120)
        let translated = HandwritingRecognizer.pageRect(for: actual, inkBounds: translatedCrop)
        #expect(translated.x == Double(translatedCrop.minX))
        #expect(translated.width == clipped.width && translated.height == clipped.height)
        #expect(abs(translated.y - clipped.y - 120) < 0.000001)
        #expect(translated.x + translated.width <= translatedCrop.maxX)
        #expect(translated.y + translated.height <= translatedCrop.maxY)
        let allEdges = HandwritingRecognizer.pageRect(
            for: CGRect(x: -0.01, y: -0.02, width: 1.03, height: 1.05), inkBounds: crop)
        #expect(allEdges == Rect(x: 59, y: 420, width: 424, height: 185))
    }

    @Test func normalizedCoordinatesMapExactlyAndInvalidObservationsStayFinite() {
        let crop = CGRect(x: 40, y: 60, width: 400, height: 200)
        let box = HandwritingRecognizer.pageRect(
            for: CGRect(x: 0.2, y: 0.3, width: 0.4, height: 0.5), inkBounds: crop)
        #expect(abs(box.x - 120) < 0.000001 && abs(box.y - 100) < 0.000001)
        #expect(abs(box.width - 160) < 0.000001 && abs(box.height - 100) < 0.000001)
        let invalid = [CGRect(x: 2, y: 0.2, width: 0.3, height: 0.4),
                       CGRect(x: CGFloat.nan, y: 0, width: 1, height: 1),
                       CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 1),
                       CGRect(x: 0.5, y: 0.5, width: -0.2, height: 0.3),
                       CGRect(x: 1, y: 0.5, width: 0.2, height: 0.3)]
        for observation in invalid {
            #expect(HandwritingRecognizer.pageRect(for: observation, inkBounds: crop)
                == Rect(x: 40, y: 60, width: 0, height: 0))
        }
    }
}
#endif
