//
//  TimedCapture.swift
//  The rules of a timed screenshot, apart from the countdown window.
//

enum TimedCapture {
    static let delays = [3, 5, 10]
    static let defaultDelay = 5

    enum Action: Equatable {
        case cancel, ignore, askPermission, start
    }

    /// What asking for a timed screenshot does. `busy`: a capture, a scrolling
    /// capture or a question is on screen.
    static func action(counting: Bool, busy: Bool, permitted: Bool) -> Action {
        if counting { return .cancel }
        if busy { return .ignore }
        return permitted ? .start : .askPermission
    }
}
