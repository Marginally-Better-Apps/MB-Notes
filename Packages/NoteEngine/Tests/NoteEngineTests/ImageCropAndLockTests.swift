import Foundation
import Testing
@testable import NoteEngine

@Suite struct ImageCropAndLockTests {
    @Test func oldElementsDefaultToUnlockedAndUncropped() throws {
        let json = "{\"id\":\"\(UUID().uuidString)\",\"kind\":\"image\",\"frame\":{\"x\":0,\"y\":0,\"width\":100,\"height\":100},\"image\":\"media/original.png\"}"
        let element = try JSONDecoder().decode(PageElement.self, from: Data(json.utf8))
        #expect(!element.isLocked && !element.editingLocked)
        #expect(element.imageCrop == nil)
        #expect(element.rotation == 0)
    }

    @Test func cropAndLockSurviveRoundTripWithoutChangingTheOriginalAssetReference() throws {
        let crop = ImageCropContent(rect: Rect(x: 0.1, y: 0.2, width: 0.7, height: 0.5),
            polygon: [ImageCropPoint(x: 0.1, y: 0.2), ImageCropPoint(x: 0.8, y: 0.2), ImageCropPoint(x: 0.5, y: 0.7)])
        let element = PageElement(kind: .image, frame: Rect(x: 10, y: 20, width: 100, height: 100),
            image: "media/original.png", imageCrop: crop, isLocked: true)
        let decoded = try JSONDecoder().decode(PageElement.self, from: JSONEncoder().encode(element))
        #expect(decoded == element)
        #expect(decoded.image == "media/original.png")
        #expect(decoded.editingLocked)
        #expect(decoded.imageCrop?.hasValidPolygon == true)
    }

    @Test func rectangleAndFreehandCoordinatesStayWithinTheImage() {
        let crop = ImageCropContent(rect: Rect(x: -0.3, y: 0.7, width: 2, height: 0.5))
        #expect(crop.normalizedRect.x == 0)
        #expect(crop.normalizedRect.width == 1)
        #expect(abs(crop.normalizedRect.height - 0.3) < 0.0001)
        let polygon = ImageCropContent(polygon: [ImageCropPoint(x: 0.2, y: 0.3), ImageCropPoint(x: 0.8, y: 0.3),
            ImageCropPoint(x: 0.5, y: 0.9)])
        #expect(polygon.hasValidPolygon)
        #expect(abs(polygon.normalizedRect.width - 0.6) < 0.0001)
        #expect(abs(polygon.normalizedRect.height - 0.6) < 0.0001)
    }

    @Test func invalidAndDegenerateFreehandMasksUseTheSafeRectangle() {
        let empty = ImageCropContent(polygon: [])
        #expect(!empty.hasValidPolygon)
        let line = ImageCropContent(polygon: [ImageCropPoint(x: 0, y: 0), ImageCropPoint(x: 0.5, y: 0.5), ImageCropPoint(x: 1, y: 1)])
        #expect(!line.hasValidPolygon)
        let invalid = ImageCropContent(rect: Rect(x: .nan, y: 0, width: -1, height: .infinity))
        #expect(invalid.normalizedRect == Rect(x: 0, y: 0, width: 1, height: 1))
    }

    @Test func legacyShapeLockAndCommonObjectLockBothApply() {
        var shape = PageElement(kind: .shape, frame: Rect(x: 0, y: 0, width: 100, height: 100), shape: ShapeContent(isLocked: true))
        #expect(shape.editingLocked)
        shape.shape?.isLocked = false
        #expect(!shape.editingLocked)
        shape.isLocked = true
        #expect(shape.editingLocked)
    }
}
