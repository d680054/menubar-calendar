//
//  PinGeometry.swift
//  Zooming pinned images and keeping them reachable. Global AppKit points.
//

import CoreGraphics

enum PinGeometry {
    static let zoomRange: ClosedRange<CGFloat> = 0.25...4
    /// How much of a pin must stay on a display, so it can be grabbed.
    static let reach: CGFloat = 48

    /// The next zoom level. It stops at 100% when passing through it.
    static func zoom(_ old: CGFloat, by factor: CGFloat) -> CGFloat {
        let new = old * factor
        if (old < 1 && new > 1) || (old > 1 && new < 1) { return 1 }
        return min(max(new, zoomRange.lowerBound), zoomRange.upperBound)
    }

    /// `base` (the size at 100%) scaled to `zoom`, with the point of the pin
    /// under `anchor` staying put.
    static func frame(_ old: CGRect, base: CGSize, zoom: CGFloat, anchor: CGPoint) -> CGRect {
        let size = CGSize(width: base.width * zoom, height: base.height * zoom)
        let fx = old.width > 0 ? (anchor.x - old.minX) / old.width : 0.5
        let fy = old.height > 0 ? (anchor.y - old.minY) / old.height : 0.5
        return CGRect(x: anchor.x - fx * size.width, y: anchor.y - fy * size.height,
                      width: size.width, height: size.height)
    }

    /// `frame`, moved if needed so that part of it is on one of `screens`
    /// (their usable areas).
    static func reachable(_ frame: CGRect, screens: [CGRect]) -> CGRect {
        let w = min(reach, frame.width), h = min(reach, frame.height)
        if screens.contains(where: {
            let shared = $0.intersection(frame)
            return !shared.isNull && shared.width >= w && shared.height >= h
        }) { return frame }
        func moved(_ s: CGRect) -> CGRect {
            var result = frame
            result.origin.x = min(max(frame.minX, s.minX - frame.width + w), s.maxX - w)
            result.origin.y = min(max(frame.minY, s.minY - frame.height + h), s.maxY - h)
            return result
        }
        // The display that needs the smallest move.
        return screens.map(moved).min {
            hypot($0.minX - frame.minX, $0.minY - frame.minY) < hypot($1.minX - frame.minX, $1.minY - frame.minY)
        } ?? frame
    }
}
