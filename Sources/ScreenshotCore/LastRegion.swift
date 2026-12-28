//
//  LastRegion.swift
//  The most recent selection, remembered per display.
//

import CoreGraphics

struct LastRegion: Codable, Equatable {
    var displayUUID: String
    /// Points relative to the display's top-left corner.
    var x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat

    init(displayUUID: String, selection: CGRect, screenFrame: CGRect) {
        self.displayUUID = displayUUID
        x = selection.minX - screenFrame.minX
        y = screenFrame.maxY - selection.maxY
        width = selection.width
        height = selection.height
    }

    /// Global rect on a display now at `screenFrame`, shrunk and shifted to fit.
    func rect(in screenFrame: CGRect) -> CGRect {
        let w = min(width, screenFrame.width), h = min(height, screenFrame.height)
        let left = min(max(x, 0), screenFrame.width - w)
        let top = min(max(y, 0), screenFrame.height - h)
        return CGRect(x: screenFrame.minX + left, y: screenFrame.maxY - top - h, width: w, height: h)
    }
}
