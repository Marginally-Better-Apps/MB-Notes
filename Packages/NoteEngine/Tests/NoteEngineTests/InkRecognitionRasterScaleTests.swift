import Foundation
import Testing
@testable import NoteEngine

struct InkRecognitionRasterScaleTests {
    @Test func ordinaryHandwritingKeepsItsExistingResolution() {
        let bounds = CGRect(x: 20, y: 30, width: 400, height: 100)
        #expect(InkRecognitionRasterScale.targetScale(
            strokeHeights: [10, 12, 4, 11], bounds: bounds) == 3)
        #expect(InkRecognitionRasterScale.targetScales(strokeHeights: [10, 12, 4, 11], bounds: bounds) == [3])
        #expect(InkRecognitionRasterScale.targetScales(strokeHeights: [24, 24, 3], bounds: bounds) == [3])
    }

    @Test func additionalLinesDoNotShrinkCharactersFromParagraphHeight() {
        let singleLine = CGRect(x: 0, y: 0, width: 400, height: 100)
        let paragraph = CGRect(x: 0, y: 0, width: 400, height: 700)
        let ordinaryHeights: [CGFloat] = [22, 24, 26, 3]
        #expect(InkRecognitionRasterScale.targetScale(strokeHeights: ordinaryHeights, bounds: singleLine) == 3)
        #expect(InkRecognitionRasterScale.targetScale(strokeHeights: ordinaryHeights,
            bounds: singleLine) == InkRecognitionRasterScale.targetScale(
                strokeHeights: ordinaryHeights + ordinaryHeights + ordinaryHeights, bounds: paragraph))
        let largeHeights: [CGFloat] = [140, 144, 148, 4]
        let largeLine = CGRect(x: 0, y: 0, width: 400, height: 180)
        let lineScale = InkRecognitionRasterScale.targetScale(strokeHeights: largeHeights, bounds: largeLine)
        let paragraphScale = InkRecognitionRasterScale.targetScale(
            strokeHeights: largeHeights + largeHeights + largeHeights, bounds: paragraph)
        #expect(lineScale == paragraphScale)
        #expect(abs(lineScale * 144 - 96) < 0.000001)
    }

    @Test func flatOrInvalidStrokesDoNotOverrideTheImageSizeLimit() {
        let bounds = CGRect(x: 0, y: 0, width: 2000, height: 1000)
        let scale = InkRecognitionRasterScale.targetScale(
            strokeHeights: [0, 4, 7.99, .nan, .infinity, -.infinity], bounds: bounds)
        #expect(scale == 1.2)
        #expect(scale * bounds.width <= 2400)
        #expect(InkRecognitionRasterScale.targetScale(strokeHeights: [100], bounds: .zero) == 0)
        #expect(InkRecognitionRasterScale.targetScales(strokeHeights: [100], bounds: .zero).isEmpty)
        #expect(InkRecognitionRasterScale.targetScales(strokeHeights: [0, .nan, .infinity], bounds: bounds) == [1.2])
        #expect(InkRecognitionRasterScale.targetScales(strokeHeights: [100], bounds: bounds)
            .allSatisfy { $0.isFinite && $0 > 0 && $0 * bounds.width <= 2400 })
    }
    @Test func independentLargeGlyphScalesKeepThePrimaryFirst() throws {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 170)
        let heights: [CGFloat] = [140, 144, 148, 4, .nan]
        let scales = InkRecognitionRasterScale.targetScales(strokeHeights: heights, bounds: bounds)
        try #require(scales.count == 3)
        let expected: [CGFloat] = [CGFloat(96) / 144, CGFloat(72) / 144, CGFloat(108) / 144]
        #expect(scales == expected)
        #expect(scales.first == InkRecognitionRasterScale.targetScale(strokeHeights: heights, bounds: bounds))
        #expect(scales[1] == InkRecognitionRasterScale.targetScale(strokeHeights: heights, bounds: bounds, targetHeight: 72))
        #expect(scales[2] == InkRecognitionRasterScale.targetScale(strokeHeights: heights, bounds: bounds, targetHeight: 108))
        #expect(InkRecognitionRasterScale.targetScales(strokeHeights: heights + heights,
            bounds: CGRect(x: 0, y: 0, width: 400, height: 700)) == scales)
        #expect(InkRecognitionRasterScale.targetScales(strokeHeights: [30], bounds: bounds) == [3, 2.4])
    }

}
