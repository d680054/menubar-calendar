//
//  ScrollStream.swift
//  Live frames of one part of a display (SCStream), without this app's windows.
//

import AppKit
import CoreMedia
import ScreenCaptureKit

@available(macOS 14.0, *)
final class ScrollStream: NSObject, ScrollSource, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let displayID: CGDirectDisplayID
    private let source: CGRect
    private let width: Int
    private let height: Int
    private let scale: CGFloat
    private let queue = DispatchQueue(label: "scroll.stream", qos: .userInitiated)
    private let lock = NSLock()
    private var stream: SCStream?
    private var stopped = false
    private var onFrame: ((ScrollFrame) -> Void)?
    private var onFailure: ((String) -> Void)?

    init(area: ScrollArea) {
        displayID = area.displayID
        source = area.source
        width = area.width
        height = area.height
        scale = area.scale
    }

    private enum Problem: LocalizedError {
        case noDisplay, notExcluded

        var errorDescription: String? {
            switch self {
            case .noDisplay: return screenshotText("找不到要截取的显示器。", "A display could not be captured.")
            case .notExcluded: return screenshotText("无法把本应用排除在画面外。", "This app could not be left out of the picture.")
            }
        }
    }

    func start(frame: @escaping (ScrollFrame) -> Void, failed: @escaping (String) -> Void) {
        lock.withLock {
            onFrame = frame
            onFailure = failed
        }
        Task {
            do {
                try await self.begin()
            } catch {
                self.fail(error)
            }
        }
    }

    private func begin() async throws {
        // The border, bar, pins and anything else of ours must not be in it.
        // The list can lag behind a window that was just shown, so ask again.
        var found: (SCDisplay, [SCRunningApplication])?
        for attempt in 0..<5 where found == nil {
            if attempt > 0 { try await Task.sleep(nanoseconds: 100_000_000) }
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                throw Problem.noDisplay
            }
            let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            if !own.isEmpty { found = (display, own) }
        }
        guard let (display, own) = found else { throw Problem.notExcluded }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])

        let configuration = SCStreamConfiguration()
        configuration.sourceRect = source
        configuration.width = width
        configuration.height = height
        configuration.captureResolution = .best
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = false
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.queueDepth = 5

        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        let proceed = lock.withLock { () -> Bool in
            if !stopped { self.stream = stream }
            return !stopped
        }
        guard proceed else { return }
        try await stream.startCapture()
        // Ended while it was starting.
        if lock.withLock({ stopped }) { try? await stream.stopCapture() }
    }

    func stop() {
        let running = lock.withLock { () -> SCStream? in
            stopped = true
            onFrame = nil
            onFailure = nil
            defer { stream = nil }
            return stream
        }
        // The stream is kept alive until the capture has really stopped.
        if let running { running.stopCapture { _ in withExtendedLifetime(running) {} } }
    }

    private func fail(_ error: Error) {
        let report = lock.withLock { onFailure }
        report?(error.localizedDescription)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) { fail(error) }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid, let report = lock.withLock({ onFrame }),
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int,
              status == SCFrameStatus.complete.rawValue,
              let buffer = sample.imageBuffer else { return }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetWidth(buffer) == width, CVPixelBufferGetHeight(buffer) == height,
              let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        // Copied out before the buffer goes back to the stream.
        report(ScrollFrame(bgra: base, width: width, height: height,
                           bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), scale: scale))
    }
}
