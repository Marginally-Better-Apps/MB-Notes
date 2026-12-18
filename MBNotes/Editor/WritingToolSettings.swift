import NoteEngine
import Observation
import PencilKit
import UIKit

enum WritingTool: String, Codable, CaseIterable, Identifiable {
    case fountain, ballpoint, brush, pencil, highlighter, eraser, lasso
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fountain: "Fountain Pen"
        case .ballpoint: "Ballpoint Pen"
        case .brush: "Brush Pen"
        case .pencil: "Pencil"
        case .highlighter: "Highlighter"
        case .eraser: "Eraser"
        case .lasso: "Ink Lasso"
        }
    }
    var inkType: PKInkingTool.InkType? {
        switch self {
        case .fountain: .fountainPen
        case .ballpoint: .monoline
        case .brush: .pen
        case .pencil: .pencil
        case .highlighter: .marker
        case .eraser, .lasso: nil
        }
    }
}

struct WritingPreset: Codable, Equatable, Identifiable {
    var id = UUID()
    var tool: WritingTool
    var color: String
    var width: Double
    var title: String { "\(tool.title), \(color), \(width.formatted(.number.precision(.fractionLength(0...1)))) pt" }
}

struct WritingConfiguration: Codable, Equatable {
    var tool: WritingTool = .brush
    var previousTool: WritingTool = .brush
    var color = "#1C1C1E"
    var width: Double = 3
    var highlighterColor = "#FFC428"
    var highlighterWidth: Double = 18
    var eraserStyle = "precision"
    var eraserWidth: Double = 18
    var erasePen = true
    var erasePencil = true
    var eraseHighlighter = true
    var autoDeselectEraser = false
    var straightHighlighter = false
    var stabilization: Double = 0
    var lineStyle = "solid"
    var scratchToErase = false
    var circleToSelect = false
    var ruler = false
    var presets: [WritingPreset] = [
        WritingPreset(tool: .brush, color: "#1C1C1E", width: 3),
        WritingPreset(tool: .fountain, color: "#4C3AD6", width: 3),
        WritingPreset(tool: .highlighter, color: "#FFC428", width: 18)
    ]
}

/// Shared across paged notes and boards. Changes never mutate document history.
@MainActor @Observable
final class WritingToolSettings {
    var configuration: WritingConfiguration {
        didSet {
            guard configuration != oldValue else { return }
            revision += 1
            if let data = try? JSONEncoder().encode(configuration) { defaults.set(data, forKey: Self.key) }
        }
    }
    private(set) var revision = 0
    @ObservationIgnored private let defaults: UserDefaults
    static let key = "mbnotes.writing-tools.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        configuration = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(WritingConfiguration.self, from: $0) } ?? WritingConfiguration()
    }

    func select(_ tool: WritingTool) {
        if tool == .eraser, configuration.tool != .eraser { configuration.previousTool = configuration.tool }
        configuration.tool = tool
    }

    var selectedColor: String {
        get { configuration.tool == .highlighter ? configuration.highlighterColor : configuration.color }
        set {
            guard ColorSpec.hex(newValue) != nil else { return }
            if configuration.tool == .highlighter { configuration.highlighterColor = newValue.uppercased() }
            else { configuration.color = newValue.uppercased() }
        }
    }

    var selectedWidth: Double {
        get {
            switch configuration.tool {
            case .highlighter: configuration.highlighterWidth
            case .eraser: configuration.eraserWidth
            default: configuration.width
            }
        }
        set {
            let width = min(60, max(0.5, newValue.isFinite ? newValue : 3))
            switch configuration.tool {
            case .highlighter: configuration.highlighterWidth = width
            case .eraser: configuration.eraserWidth = width
            default: configuration.width = width
            }
        }
    }

    var tool: any PKTool {
        if let type = configuration.tool.inkType {
            return PKInkingTool(type, color: ColorSpec.hex(selectedColor).map(UIColor.init(cgColor:)) ?? .black, width: selectedWidth)
        }
        if configuration.tool == .lasso { return PKLassoTool() }
        if configuration.eraserStyle == "stroke" { return PKEraserTool(.vector) }
        if configuration.eraserStyle == "standard" { return PKEraserTool(.bitmap) }
        return PKEraserTool(.fixedWidthBitmap, width: selectedWidth)
    }

    func use(_ preset: WritingPreset) {
        select(preset.tool)
        selectedColor = preset.color
        selectedWidth = preset.width
    }

    func applySampledColor(_ color: String) {
        guard ColorSpec.hex(color) != nil else { return }
        if configuration.tool.inkType == nil {
            select(configuration.previousTool.inkType != nil ? configuration.previousTool : .brush)
        }
        selectedColor = color
    }

    func savePreset() {
        guard configuration.tool.inkType != nil, configuration.presets.count < 12 else { return }
        configuration.presets.append(WritingPreset(tool: configuration.tool, color: selectedColor, width: selectedWidth))
    }

    func finishedErasing() {
        if configuration.tool == .eraser, configuration.autoDeselectEraser { select(configuration.previousTool) }
    }

    func canErase(_ stroke: PKStroke) -> Bool {
        switch stroke.ink.inkType {
        case .marker: configuration.eraseHighlighter
        case .pencil, .crayon: configuration.erasePencil
        default: configuration.erasePen
        }
    }

    func adopt(_ tool: any PKTool) {
        if let ink = tool as? PKInkingTool,
           let kind = WritingTool.allCases.first(where: { $0.inkType == ink.inkType }) {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            ink.color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            select(kind); selectedColor = ColorSpec.hexString(r: red, g: green, b: blue); selectedWidth = ink.width
        } else if let eraser = tool as? PKEraserTool {
            select(.eraser)
            configuration.eraserStyle = eraser.eraserType == .vector ? "stroke" : eraser.eraserType == .bitmap ? "standard" : "precision"
            if eraser.eraserType == .fixedWidthBitmap { selectedWidth = eraser.width }
        } else if tool is PKLassoTool { select(.lasso) }
    }
}
