//
//  WindowPicking.swift
//  Chooses the window under the pointer. All rects are top-left CG points.
//

import CoreGraphics

struct WindowInfo: Equatable {
    var frame: CGRect
    var layer: Int
    var alpha: Double
}

enum WindowPicking {
    static let minimumSide: CGFloat = 20

    /// Normal, visible, not-tiny windows, preserving front-to-back order. Our
    /// overlays sit on a higher layer, so the layer test also excludes them.
    static func pickable(_ windows: [WindowInfo]) -> [WindowInfo] {
        windows.filter {
            $0.layer == 0 && $0.alpha > 0
                && $0.frame.width >= minimumSide && $0.frame.height >= minimumSide
        }
    }

    /// Frame of the frontmost pickable window at `point`, clipped to `display`.
    static func window(at point: CGPoint, in windows: [WindowInfo], display: CGRect) -> CGRect? {
        for window in pickable(windows) where window.frame.contains(point) {
            let clipped = window.frame.intersection(display)
            return clipped.isEmpty ? nil : clipped
        }
        return nil
    }
}
