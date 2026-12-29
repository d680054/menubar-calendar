//
//  Annotation.swift
//  One mark drawn on a screenshot. Coordinates are points local to the display
//  (bottom-left origin), so changing the selection only changes the crop.
//

import CoreGraphics

enum MarkTool: String, CaseIterable {
    case select, rectangle, ellipse, line, arrow, pencil, pixelate, cover, text, number, highlight

    /// Stroke width; font size for text, block size for pixelate, diameter
    /// for a numbered marker. All in points.
    var defaultSize: CGFloat {
        switch self {
        case .text: return 20
        case .pixelate: return 12
        case .number: return 24
        case .highlight, .cover: return 1
        default: return 4
        }
    }

    var sizeRange: ClosedRange<CGFloat> {
        switch self {
        case .text: return 10...72
        case .pixelate: return 8...40
        case .number: return 16...64
        case .highlight, .cover: return 1...1
        default: return 1...20
        }
    }

    var hasColor: Bool { self != .pixelate }
    var hasSize: Bool { self != .highlight && self != .cover }
}

enum MarkColor: String, CaseIterable {
    case red, blue, green, gold, pink, black, grey, white
    /// The highlight marker's light tones.
    case markerYellow, markerGreen, markerBlue, markerPink, markerOrange, markerPurple

    /// What the pens, shapes, text and cover offer.
    static let pens: [MarkColor] = [.red, .blue, .green, .gold, .pink, .black, .grey, .white]
    static let markers: [MarkColor] = [.markerYellow, .markerGreen, .markerBlue,
                                       .markerPink, .markerOrange, .markerPurple]

    private var hex: UInt32 {
        switch self {
        case .red: return 0xDB000E
        case .blue: return 0x2F5FD0
        case .green: return 0x6BBF4A
        case .gold: return 0xD1A23E
        case .pink: return 0xE0568C
        case .black: return 0x161616
        case .grey: return 0x6E6E73
        case .white: return 0xFFFFFF
        case .markerYellow: return 0xFFF066
        case .markerGreen: return 0xB8F27C
        case .markerBlue: return 0xA8DCFF
        case .markerPink: return 0xFFB8DC
        case .markerOrange: return 0xFFCB85
        case .markerPurple: return 0xDCC2FF
        }
    }

    var cgColor: CGColor { Self.color(hex) }

    /// A marker's tone over dark content: deep enough for white text on it.
    var darkTone: CGColor {
        switch self {
        case .markerYellow: return Self.color(0x5C5200)
        case .markerGreen: return Self.color(0x24580E)
        case .markerBlue: return Self.color(0x0B4A78)
        case .markerPink: return Self.color(0x7C1F52)
        case .markerOrange: return Self.color(0x73390A)
        case .markerPurple: return Self.color(0x4B2C85)
        default: return cgColor
        }
    }

    private static func color(_ hex: UInt32) -> CGColor {
        CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [
            CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255,
            CGFloat(hex & 0xFF) / 255, 1
        ])!
    }
}

struct MarkStyle: Equatable {
    var color: MarkColor
    /// Stroke width, or font size for text.
    var size: CGFloat
}

enum MarkShape: Equatable {
    case rectangle(CGRect)
    case ellipse(CGRect)
    case line(CGPoint, CGPoint)
    case arrow(CGPoint, CGPoint)
    case freehand([CGPoint])
    case pixelate(CGRect)
    /// A solid, fully opaque rectangle hiding what is under it.
    case cover(CGRect)
    case highlight(CGRect)
    /// A numbered marker's centre. Its number comes from the mark order.
    case number(CGPoint)
    /// `origin` is the top-left corner of the text box.
    case text(origin: CGPoint, string: String)
}

struct Annotation: Equatable {
    var id: Int
    var shape: MarkShape
    var style: MarkStyle

    var tool: MarkTool {
        switch shape {
        case .rectangle: return .rectangle
        case .ellipse: return .ellipse
        case .line: return .line
        case .arrow: return .arrow
        case .freehand: return .pencil
        case .text: return .text
        case .pixelate: return .pixelate
        case .cover: return .cover
        case .highlight: return .highlight
        case .number: return .number
        }
    }
}

/// The ordered marks with undo and redo snapshots of the whole array.
struct AnnotationDocument {
    private(set) var marks: [Annotation] = []
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []
    private var openChange: [Annotation]?

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// Starts one undo step (a gesture, a slider drag). Safe to call twice.
    mutating func beginChange() {
        if openChange == nil { openChange = marks }
    }

    /// Edits marks inside an open change.
    mutating func edit(_ body: (inout [Annotation]) -> Void) { body(&marks) }

    /// Records the step only if something actually changed.
    mutating func endChange() {
        guard let before = openChange else { return }
        openChange = nil
        guard before != marks else { return }
        undoStack.append(before)
        redoStack = []
    }

    mutating func cancelChange() {
        if let before = openChange { marks = before }
        openChange = nil
    }

    mutating func apply(_ body: (inout [Annotation]) -> Void) {
        endChange()
        beginChange()
        edit(body)
        endChange()
    }

    /// Folds a repeated edit (key repeat) into the step before it.
    mutating func amend(_ body: (inout [Annotation]) -> Void) {
        endChange()
        if undoStack.isEmpty { apply(body) } else { body(&marks); redoStack = [] }
    }

    mutating func undo() {
        endChange()
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(marks)
        marks = previous
    }

    mutating func redo() {
        endChange()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(marks)
        marks = next
    }
}
