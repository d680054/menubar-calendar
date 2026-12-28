//
//  CaptureService.swift
//  Frozen images of every display (ScreenCaptureKit) and the window list.
//

import AppKit
import ScreenCaptureKit

/// One display's frozen image and where it sits, in global AppKit points.
struct DisplayCapture {
    var frame: CGRect
    var topInset: CGFloat
    var image: CGImage
    /// Stable across restarts, unlike the display ID.
    var uuid: String?
    var id: CGDirectDisplayID = 0
}

enum CaptureError: LocalizedError {
    case noDisplay, displaysChanged, timedOut, cropFailed

    var errorDescription: String? {
        switch self {
        case .noDisplay: return screenshotText("找不到要截取的显示器。", "A display could not be captured.")
        case .displaysChanged: return screenshotText("显示器配置发生了变化。", "The display setup changed.")
        case .timedOut: return screenshotText("截屏超时。", "Screen capture timed out.")
        case .cropFailed: return screenshotText("无法裁剪选区。", "The selection could not be cropped.")
        }
    }
}

enum CaptureService {
    /// Front-to-back windows, frames in top-left CG points.
    static func onScreenWindows() -> [WindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { entry in
            guard let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  let layer = entry[kCGWindowLayer as String] as? Int else { return nil }
            let alpha = entry[kCGWindowAlpha as String] as? Double ?? 1
            let id = (entry[kCGWindowNumber as String] as? NSNumber)?.uint32Value ?? 0
            return WindowInfo(frame: frame, layer: layer, alpha: alpha, id: id)
        }
    }

    /// Each window alone, with its transparency and without its shadow, at
    /// `scale` pixels per point. Nil if any is gone, resized or fails.
    @available(macOS 14.0, *)
    static func captureWindows(_ windows: [WindowInfo], scale: CGFloat) async -> [CGImage]? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(
            true, onScreenWindowsOnly: true) else { return nil }
        var images: [CGImage] = []
        for info in windows {
            guard let window = content.windows.first(where: { $0.windowID == info.id }),
                  abs(window.frame.width - info.frame.width) < 1,
                  abs(window.frame.height - info.frame.height) < 1 else { return nil }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let configuration = SCStreamConfiguration()
            configuration.width = Int((info.frame.width * scale).rounded())
            configuration.height = Int((info.frame.height * scale).rounded())
            configuration.captureResolution = .best
            configuration.showsCursor = false
            // Without this a window on a lower-density display fills only part
            // of the image.
            configuration.scalesToFit = true
            // The shadow is drawn by us: with it the content's place is unknown.
            configuration.ignoreShadowsSingleWindow = true
            configuration.ignoreGlobalClipSingleWindow = true
            configuration.shouldBeOpaque = false
            configuration.backgroundColor = .clear
            guard let image = try? await SCScreenshotManager.captureImage(
                contentFilter: filter, configuration: configuration) else { return nil }
            images.append(image)
        }
        return images
    }

    /// Captures all screens concurrently. Any failure fails the whole capture.
    @available(macOS 14.0, *)
    @MainActor
    static func captureDisplays(_ screens: [NSScreen]) async throws -> [DisplayCapture] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let targets: [(SCDisplay, CGRect, CGFloat, String?)] = try screens.map { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let id = (screen.deviceDescription[key] as? NSNumber)?.uint32Value,
                  let display = content.displays.first(where: { $0.displayID == id }) else {
                throw CaptureError.noDisplay
            }
            let uuid = CGDisplayCreateUUIDFromDisplayID(id).map {
                CFUUIDCreateString(nil, $0.takeRetainedValue()) as String
            }
            return (display, screen.frame, screen.safeAreaInsets.top, uuid)
        }
        guard !targets.isEmpty else { throw CaptureError.noDisplay }

        return try await withThrowingTaskGroup(of: DisplayCapture.self) { group in
            for (display, frame, topInset, uuid) in targets {
                group.addTask {
                    let filter = SCContentFilter(display: display, excludingWindows: [])
                    let configuration = SCStreamConfiguration()
                    let scale = CGFloat(filter.pointPixelScale)
                    configuration.width = Int((filter.contentRect.width * scale).rounded())
                    configuration.height = Int((filter.contentRect.height * scale).rounded())
                    configuration.captureResolution = .best
                    configuration.showsCursor = false
                    let image = try await SCScreenshotManager.captureImage(
                        contentFilter: filter, configuration: configuration)
                    return DisplayCapture(frame: frame, topInset: topInset, image: image, uuid: uuid,
                                          id: display.displayID)
                }
            }
            var captures: [DisplayCapture] = []
            for try await capture in group { captures.append(capture) }
            return captures
        }
    }
}
