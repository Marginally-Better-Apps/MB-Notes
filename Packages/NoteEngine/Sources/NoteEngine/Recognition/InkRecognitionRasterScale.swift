import Foundation

/// Keeps normal handwriting sharp while bringing oversized strokes into the
/// image sizes used by the text detector. Paragraph height is not glyph height.
enum InkRecognitionRasterScale {
    static func baseScale(bounds: CGRect) -> CGFloat {
        guard bounds.width.isFinite, bounds.height.isFinite,
              bounds.width > 0, bounds.height > 0 else { return 0 }
        return min(3, 2400 / max(bounds.width, bounds.height))
    }

    static func targetScale(strokeHeights: [CGFloat], bounds: CGRect, targetHeight: CGFloat = 96) -> CGFloat {
        let base = baseScale(bounds: bounds)
        guard targetHeight.isFinite, targetHeight > 0,
              let median = medianHeight(strokeHeights) else { return base }
        return min(base, targetHeight / median)
    }

    /// Primary reading first. Repeated scales provide no independent evidence.
    static func targetScales(strokeHeights: [CGFloat], bounds: CGRect) -> [CGFloat] {
        let base = baseScale(bounds: bounds)
        guard base > 0 else { return [] }
        guard let median = medianHeight(strokeHeights) else { return [base] }
        var scales: [CGFloat] = []
        for target: CGFloat in [96, 72, 108] {
            let scale = min(base, target / median)
            if !scales.contains(scale) { scales.append(scale) }
        }
        return scales
    }

    private static func medianHeight(_ strokeHeights: [CGFloat]) -> CGFloat? {
        let heights = strokeHeights.filter { $0.isFinite && $0 >= 8 }.sorted()
        guard !heights.isEmpty else { return nil }
        let middle = heights.count / 2
        let median = heights.count.isMultiple(of: 2)
            ? heights[middle - 1] + (heights[middle] - heights[middle - 1]) / 2
            : heights[middle]
        return median
    }
}
