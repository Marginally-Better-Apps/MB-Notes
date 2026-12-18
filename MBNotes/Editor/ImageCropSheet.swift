import NoteEngine
import SwiftUI
import UIKit

/// Cropping records a reusable mask and leaves the original media file intact.
struct ImageCropSheet: View {
    let image: UIImage
    let onApply: (ImageCropContent?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var freehand: Bool
    @State private var left: Double
    @State private var top: Double
    @State private var right: Double
    @State private var bottom: Double
    @State private var points: [ImageCropPoint]

    init(image: UIImage, crop: ImageCropContent?, onApply: @escaping (ImageCropContent?) -> Void) {
        self.image = image
        self.onApply = onApply
        let rect = crop?.normalizedRect ?? Rect(x: 0, y: 0, width: 1, height: 1)
        _left = State(initialValue: rect.x)
        _top = State(initialValue: rect.y)
        _right = State(initialValue: rect.x + rect.width)
        _bottom = State(initialValue: rect.y + rect.height)
        _points = State(initialValue: crop?.polygon ?? [])
        _freehand = State(initialValue: !(crop?.polygon.isEmpty ?? true))
    }

    private var crop: ImageCropContent {
        ImageCropContent(rect: Rect(x: left, y: top, width: right - left, height: bottom - top),
                         polygon: freehand ? points : [])
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Crop", selection: $freehand) {
                        Text("Rectangle").tag(false)
                        Text("Freehand").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("image-crop-mode")
                    preview.frame(height: 240)
                }
                if freehand {
                    Section {
                        Text("Draw an outline around the part to keep. Additional strokes extend the outline.")
                        Button("Clear Outline") { points = [] }
                            .accessibilityIdentifier("image-crop-clear-outline")
                    }
                } else {
                    Section("Keep Area") {
                        edge("Left", value: $left, range: 0...max(0, right - 0.02))
                        edge("Top", value: $top, range: 0...max(0, bottom - 0.02))
                        edge("Right", value: $right, range: min(1, left + 0.02)...1)
                        edge("Bottom", value: $bottom, range: min(1, top + 0.02)...1)
                    }
                }
                Section {
                    Button("Reset Crop") {
                        left = 0; top = 0; right = 1; bottom = 1
                        points = []; freehand = false
                    }
                    .accessibilityIdentifier("image-crop-reset")
                }
            }
            .navigationTitle("Crop Image")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("image-crop-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        let isFull = !freehand && left == 0 && top == 0 && right == 1 && bottom == 1
                        onApply(isFull ? nil : crop)
                        dismiss()
                    }
                    .disabled(freehand && !crop.hasValidPolygon)
                    .accessibilityIdentifier("image-crop-apply")
                }
            }
        }
    }

    private func edge(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(label): \(Int((value.wrappedValue * 100).rounded()))%")
            Slider(value: value, in: range)
                .accessibilityLabel(label)
                .accessibilityIdentifier("image-crop-" + label.lowercased())
        }
        .padding(.vertical, 4)
    }

    private var preview: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let scale = min(size.width / max(1, image.size.width), size.height / max(1, image.size.height))
            let imageRect = CGRect(x: (size.width - image.size.width * scale) / 2,
                                   y: (size.height - image.size.height * scale) / 2,
                                   width: image.size.width * scale, height: image.size.height * scale)
            ZStack {
                Image(uiImage: image).resizable().scaledToFit()
                Canvas { context, _ in
                    let path: Path
                    if freehand {
                        var outline = Path()
                        if let first = points.first {
                            outline.move(to: CGPoint(x: imageRect.minX + first.x * imageRect.width,
                                                     y: imageRect.minY + first.y * imageRect.height))
                            for point in points.dropFirst() {
                                outline.addLine(to: CGPoint(x: imageRect.minX + point.x * imageRect.width,
                                                           y: imageRect.minY + point.y * imageRect.height))
                            }
                            if crop.hasValidPolygon { outline.closeSubpath() }
                        }
                        path = outline
                    } else {
                        path = Path(CGRect(x: imageRect.minX + left * imageRect.width,
                                           y: imageRect.minY + top * imageRect.height,
                                           width: (right - left) * imageRect.width,
                                           height: (bottom - top) * imageRect.height))
                    }
                    if !freehand || crop.hasValidPolygon {
                        var removed = Path(imageRect)
                        removed.addPath(path)
                        context.fill(removed, with: .color(.black.opacity(0.45)),
                                     style: FillStyle(eoFill: true))
                    }
                    context.stroke(path, with: .color(Color(hex: BrandPalette.ink)), style: StrokeStyle(lineWidth: 2))
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                guard freehand, imageRect.contains(value.location), points.count < 2000 else { return }
                let point = ImageCropPoint(x: (value.location.x - imageRect.minX) / imageRect.width,
                                           y: (value.location.y - imageRect.minY) / imageRect.height)
                if let last = points.last, hypot(point.x - last.x, point.y - last.y) < 0.005 { return }
                points.append(point)
            }, including: freehand ? .all : .none)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Original image crop preview")
            .accessibilityValue(freehand ? "\(points.count) outline points" : "Rectangle")
            .accessibilityIdentifier("image-crop-preview")
        }
    }
}
