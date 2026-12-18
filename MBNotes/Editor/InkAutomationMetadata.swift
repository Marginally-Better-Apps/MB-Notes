import NoteEngine
import PencilKit
import UIKit

/// Read-only evidence for real UI gestures. Counts on the canvas keep their
/// original accessibility value; detailed drawing data is gate-only and separate.
@MainActor
enum InkAutomationMetadata {
    static func update(in host: UIView, identifier: String, drawing: PKDrawing,
                       scrollView: UIScrollView, pageID: UUID? = nil, origin: CGPoint = .zero) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting") else { return }
        let element: UIView
        if let existing = host.subviews.first(where: { $0.accessibilityIdentifier == identifier }) { element = existing }
        else {
            let label = UILabel(frame: CGRect(x: 1, y: 1, width: 1, height: 1))
            label.text = "Drawing test evidence"
            label.textColor = .clear
            element = label
            element.isUserInteractionEnabled = false
            element.isAccessibilityElement = true
            element.accessibilityIdentifier = identifier
            element.accessibilityLabel = "Drawing test evidence"
            element.accessibilityTraits = .staticText
            host.addSubview(element)
        }
        let strokes: [[String: Any]] = drawing.strokes.map { stroke in
            let points = stroke.path.map { $0 }
            let widths = points.map { Double($0.size.width) }
            let first = points.first?.location.applying(stroke.transform) ?? .zero
            let last = points.last?.location.applying(stroke.transform) ?? .zero
            // Large imported ink remains bounded; short native acceptance paths are
            // complete, and every sample includes the original first/last points.
            let sampleCount = min(points.count, 2048)
            let sampledIndices = (0..<sampleCount).map { index in
                sampleCount > 1 ? index * (points.count - 1) / (sampleCount - 1) : 0
            }
            let locations: [[String: CGFloat]] = sampledIndices.map { index in
                let point = points[index].location.applying(stroke.transform)
                return ["x": point.x + origin.x, "y": point.y + origin.y]
            }
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            stroke.ink.color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            let bounds = stroke.renderBounds
            return [
                "type": stroke.ink.inkType.rawValue,
                "hasMask": stroke.mask != nil,
                "color": ColorSpec.hexString(r: red, g: green, b: blue),
                "pointCount": points.count, "widthMin": widths.min() ?? 0, "widthMax": widths.max() ?? 0,
                "path": locations,
                "first": ["x": first.x + origin.x, "y": first.y + origin.y],
                "last": ["x": last.x + origin.x, "y": last.y + origin.y],
                "bounds": ["x": bounds.minX + origin.x, "y": bounds.minY + origin.y, "width": bounds.width, "height": bounds.height],
            ]
        }
        var value: [String: Any] = [
            "strokes": strokes, "count": strokes.count,
            "zoom": scrollView.zoomScale,
            "offset": ["x": scrollView.contentOffset.x, "y": scrollView.contentOffset.y],
            "origin": ["x": origin.x, "y": origin.y],
        ]
        if let pageID { value["pageID"] = pageID.uuidString }
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else { return }
        element.accessibilityValue = json
    }
}
