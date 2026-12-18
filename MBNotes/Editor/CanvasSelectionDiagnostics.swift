import NoteEngine
import PencilKit
import UIKit

/// Bounded, content-free evidence for the isolated native automation gate.
enum CanvasSelectionDiagnostics {
    @MainActor private static var conversionCount = 0
    @MainActor static func conversion(_ stage: String, strokes: Int, hasElement: Bool = false,
                                     generationMatches: Bool = false, cancelled: Bool = false) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting"), conversionCount < 16 else { return }
        conversionCount += 1
        print("[Selected ink conversion] stage=\(stage) sequence=\(conversionCount) strokes=\(strokes) element=\(hasElement) generationMatches=\(generationMatches) cancelled=\(cancelled)")
    }
    static func record(_ stage: String, expected: CanvasEditingSnapshot?, actual: CanvasEditingSnapshot?, selected: Set<Int>? = nil) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting") else { return }
        guard let expected, let actual else {
            NSLog("MBNotes selection %@ snapshotAvailable=%@ currentAvailable=%@", stage,
                  String(expected != nil), String(actual != nil))
            return
        }
        let a = expected.drawing.strokes, b = actual.drawing.strokes
        var detail = "pageEqual=\(expected.pageID == actual.pageID) elementsEqual=\(expected.elements == actual.elements) strokes=\(a.count)/\(b.count)"
        var mismatch = zip(a, b).enumerated().first { !InkContentEquality.equal($0.element.0, $0.element.1) }
            .map { (expectedIndex: $0.offset, actualIndex: $0.offset, left: $0.element.0, right: $0.element.1) }
        if let selected {
            // An order change can make zipped strokes unrelated. Prefer the
            // first selected stroke whose exact content did not survive, then
            // compare its published identity to expose scalar normalization.
            let publishedByKey = Dictionary(grouping: b.indices, by: { InkContentEquality.key(for: b[$0]) })
            for index in selected.sorted().prefix(8) where a.indices.contains(index) {
                let left = a[index]
                let candidates = publishedByKey[InkContentEquality.key(for: left)] ?? []
                guard !candidates.contains(where: { InkContentEquality.equal(left, b[$0]) }) else { continue }
                if let actualIndex = b.indices.first(where: {
                    b[$0].path.creationDate == left.path.creationDate && b[$0].randomSeed == left.randomSeed
                        && b[$0].ink.inkType == left.ink.inkType && b[$0].path.count == left.path.count
                }) {
                    mismatch = (index, actualIndex, left, b[actualIndex])
                } else { detail += " unmatchedSelected=\(index) identityAbsent=true" }
                break
            }
        }
        if let mismatch {
            let left = mismatch.left, right = mismatch.right
            detail += " stroke=\(mismatch.expectedIndex)/\(mismatch.actualIndex) date=\(left.path.creationDate.timeIntervalSinceReferenceDate)/\(right.path.creationDate.timeIntervalSinceReferenceDate)"
            detail += " seedEqual=\(left.randomSeed == right.randomSeed) typeEqual=\(left.ink.inkType == right.ink.inkType)"
            detail += " transformEqual=\(left.transform == right.transform) maskPathEqual=\(left.mask?.cgPath == right.mask?.cgPath)"
            if left.transform != right.transform {
                detail += " transform=\(transformValues(left.transform))/\(transformValues(right.transform))"
            }
            detail += " maskRuleEqual=\(left.mask?.usesEvenOddFillRule == right.mask?.usesEvenOddFillRule) points=\(left.path.count)/\(right.path.count)"
            detail += " color=\(rgba(left.ink.color))/\(rgba(right.ink.color))"
            for (pointIndex, points) in zip(left.path, right.path).enumerated() {
                let p = points.0, q = points.1
                let values: [(String, Double, Double)] = [
                    ("x", Double(p.location.x), Double(q.location.x)), ("y", Double(p.location.y), Double(q.location.y)),
                    ("time", p.timeOffset, q.timeOffset), ("width", Double(p.size.width), Double(q.size.width)),
                    ("height", Double(p.size.height), Double(q.size.height)), ("opacity", Double(p.opacity), Double(q.opacity)),
                    ("force", Double(p.force), Double(q.force)), ("azimuth", Double(p.azimuth), Double(q.azimuth)),
                    ("altitude", Double(p.altitude), Double(q.altitude)),
                    ("secondaryScale", Double(p.secondaryScale), Double(q.secondaryScale)), ("threshold", Double(p.threshold), Double(q.threshold))]
                if let first = values.first(where: { $0.1 != $0.2 }) {
                    detail += " point=\(pointIndex) attribute=\(first.0) values=\(first.1)/\(first.2)"
                    break
                }
            }
        }
        NSLog("MBNotes selection %@ %@", stage, detail)
    }

    private static func rgba(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return "unsupported" }
        return "\(r),\(g),\(b),\(a)"
    }

    private static func transformValues(_ transform: CGAffineTransform) -> String {
        "\(transform.a),\(transform.b),\(transform.c),\(transform.d),\(transform.tx),\(transform.ty)"
    }
}
