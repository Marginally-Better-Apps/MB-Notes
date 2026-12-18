import Foundation

/// Alternative rasters may correct a line, but cannot change the primary layout.
enum InkRecognitionConsensus {
    static func resolve(_ readings: [[PageRecognition.Line]]) -> [PageRecognition.Line] {
        guard let primary = readings.first, !primary.isEmpty, readings.count > 1 else {
            return readings.first ?? []
        }
        let alternatives = readings.dropFirst().prefix(2)
        return primary.enumerated().map { primaryIndex, anchor in
            var votes = [anchor]
            for reading in alternatives {
                let matches = reading.filter { overlaps(anchor.box, $0.box) }
                guard matches.count == 1, let candidate = matches.first else { continue }
                let anchors = primary.indices.filter { overlaps(primary[$0].box, candidate.box) }
                guard anchors.count == 1, anchors.first == primaryIndex else { continue }
                guard !textKey(candidate.text).isEmpty else { continue }
                votes.append(candidate)
            }
            let groups = Dictionary(grouping: votes, by: { textKey($0.text) })
            guard let agreement = groups.values.first(where: { $0.count >= 2 }) else { return anchor }
            // Keep each winning observation intact. Stable iteration breaks ties
            // in favor of the primary, then the earlier alternative raster.
            var winner: PageRecognition.Line?
            for observation in agreement where observation.confidence.isFinite {
                if let current = winner, current.confidence >= observation.confidence { continue }
                winner = observation
            }
            return winner ?? anchor
        }
    }

    private static func textKey(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static func overlaps(_ first: Rect, _ second: Rect) -> Bool {
        guard let firstArea = area(first), let secondArea = area(second) else { return false }
        let width = min(first.x + first.width, second.x + second.width) - max(first.x, second.x)
        let height = min(first.y + first.height, second.y + second.height) - max(first.y, second.y)
        guard width > 0, height > 0 else { return false }
        let intersection = width * height
        let union = firstArea + secondArea - intersection
        guard intersection.isFinite, union.isFinite, union > 0 else { return false }
        return intersection / union >= 0.5
    }

    private static func area(_ box: Rect) -> Double? {
        guard box.x.isFinite, box.y.isFinite, box.width.isFinite, box.height.isFinite,
              box.width > 0, box.height > 0,
              (box.x + box.width).isFinite, (box.y + box.height).isFinite else { return nil }
        let area = box.width * box.height
        return area.isFinite && area > 0 ? area : nil
    }
}
