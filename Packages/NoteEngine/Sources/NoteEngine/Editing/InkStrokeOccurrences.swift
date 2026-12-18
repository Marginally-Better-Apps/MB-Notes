import PencilKit

/// Exact content groups preserve duplicate multiplicity without native opaque IDs.
public enum InkStrokeOccurrences {
    public static func indices(of captured: [PKStroke], in current: [PKStroke]) -> Set<Int>? {
        var expected: [InkContentEquality.Key: [[PKStroke]]] = [:]
        for stroke in captured {
            let key = InkContentEquality.key(for: stroke)
            if let index = expected[key]?.firstIndex(where: { InkContentEquality.equal($0[0], stroke) }) {
                expected[key]![index].append(stroke)
            } else { expected[key, default: []].append([stroke]) }
        }
        var result = Set<Int>()
        var currentBuckets: [InkContentEquality.Key: [Int]] = [:]
        for (index, stroke) in current.enumerated() {
            currentBuckets[InkContentEquality.key(for: stroke), default: []].append(index)
        }
        for (key, groups) in expected {
            for group in groups {
                let matches = (currentBuckets[key] ?? []).filter { InkContentEquality.equal(current[$0], group[0]) }
                // A missing occurrence or extra indistinguishable twin cannot
                // establish which captured instance the user meant to convert.
                guard matches.count == group.count else { return nil }
                result.formUnion(matches)
            }
        }
        return result
    }
}

/// Filtered erasing restores protected content at its original painter position.
public enum InkEraserMerge {
    private final class PaintOccurrences {
        let representative: PKStroke
        var indices: [Int] = []
        var cursor = 0
        init(_ stroke: PKStroke) { representative = stroke }
    }

    public static func restoringProtected(in original: PKDrawing, edited: PKDrawing,
                                         canErase: (PKStroke) -> Bool) -> PKDrawing {
        let editedStrokes = edited.strokes.filter(canErase)
        var candidates: [InkContentEquality.Key: [PaintOccurrences]] = [:]
        for (index, stroke) in editedStrokes.enumerated() {
            let key = InkContentEquality.keyIgnoringMask(for: stroke)
            if let group = candidates[key]?.first(where: { InkContentEquality.equalIgnoringMask($0.representative, stroke) }) {
                group.indices.append(index)
            } else {
                let group = PaintOccurrences(stroke); group.indices.append(index)
                candidates[key, default: []].append(group)
            }
        }
        var consumed = Set<Int>()
        var result: [PKStroke] = []
        for stroke in original.strokes {
            if !canErase(stroke) { result.append(stroke); continue }
            let key = InkContentEquality.keyIgnoringMask(for: stroke)
            guard let group = candidates[key]?.first(where: {
                $0.cursor < $0.indices.count && InkContentEquality.equalIgnoringMask(stroke, $0.representative)
            }) else { continue }
            let index = group.indices[group.cursor]
            group.cursor += 1
            consumed.insert(index)
            result.append(editedStrokes[index])
        }
        // Preserve unexpected native output rather than dropping ink whose path
        // was rewritten by a future eraser implementation.
        result.append(contentsOf: editedStrokes.enumerated().compactMap { consumed.contains($0.offset) ? nil : $0.element })
        return PKDrawing(strokes: result)
    }
}
