//
//  CompletionFeedback.swift
//  Sound, trackpad tap and notification after a capture has been delivered.
//

import AppKit
import UserNotifications

enum Feedback {
    /// The system's screen capture sound; nothing if this macOS lacks it.
    private static let sound: NSSound? = {
        let folder = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/"
        return ["Screen Capture.aif", "Grab.aif"].lazy
            .compactMap { NSSound(contentsOfFile: folder + $0, byReference: true) }.first
    }()

    static func playSound() {
        sound?.stop()
        sound?.play()
    }

    static func tap() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

/// Notification Center, through UserNotifications. Permission is asked for on
/// the first capture that wants a notification, never before.
final class CaptureNotifier: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = CaptureNotifier()
    /// The last failure, shown in the settings tab.
    static let errorKey = "screenshot.notifyError"
    private static let pathKey = "path"

    /// UserNotifications needs a real app bundle.
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : .current()
    }

    /// So that clicks on a notification reach us. Asks for nothing.
    func start() { center?.delegate = self }

    /// `file` is the saved file, or nil after a copy.
    func post(title: String, body: String, file: URL?) {
        guard let center else { return }
        let send = {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            if let file { content.userInfo = [Self.pathKey: file.path] }
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content,
                                             trigger: nil)) { Self.record($0) }
        }
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                center.requestAuthorization(options: [.alert]) { granted, error in
                    Self.record(error)
                    if granted { send() }
                }
            case .denied:
                break // The settings tab says so.
            default:
                send()
            }
        }
    }

    /// True if the user has turned our notifications off. Does not prompt.
    func isDenied(_ completion: @escaping @Sendable (Bool) -> Void) {
        guard let center else { return completion(false) }
        center.getNotificationSettings { completion($0.authorizationStatus == .denied) }
    }

    private static func record(_ error: Error?) {
        if let error { UserDefaults.standard.set(error.localizedDescription, forKey: errorKey) }
        else { UserDefaults.standard.removeObject(forKey: errorKey) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let path = response.notification.request.content.userInfo[Self.pathKey] as? String {
            DispatchQueue.main.async {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
        }
        done()
    }
}
