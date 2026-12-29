import Foundation
import UIKit

// Kept identical to the Flutter SDK (ios/Classes/VerifNerSystem.swift and
// lib/src/native/system.dart); the React Native SDK uses `Linking`.
//
// The phone's screens the flow sends the person to: the app's settings page
// (the camera was refused) and an https link (an organisation's privacy
// policy). iOS has no NFC switch to send anyone to. Each answers whether a
// screen opened.

/// Opens the phone's screens the flow sends the person to; a fake in tests.
@MainActor
protocol SystemLinks {
    /// The app's page in the phone's settings.
    func openAppSettings() async -> Bool

    /// Android's NFC settings; always false on iOS, which has no NFC switch.
    func openNfcSettings() async -> Bool

    /// An https link in the browser; anything else is refused.
    func openUrl(_ url: String) async -> Bool
}

/// The system's own screens, through `UIApplication`.
@MainActor
struct NativeSystemLinks: SystemLinks {
    private let open: @MainActor (URL) async -> Bool

    /// Opens with `open`, by default `UIApplication.shared`.
    init(open: (@MainActor (URL) async -> Bool)? = nil) {
        self.open = open ?? { await UIApplication.shared.open($0) }
    }

    func openAppSettings() async -> Bool {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return false }
        return await open(url)
    }

    func openNfcSettings() async -> Bool {
        false
    }

    func openUrl(_ url: String) async -> Bool {
        guard isHttps(url), let target = URL(string: url.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return false
        }
        return await open(target)
    }
}

/// Only an https link is opened: the URL comes from the network, and
/// another scheme could open another app.
func isHttps(_ url: String) -> Bool {
    guard let u = URLComponents(string: url.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
    return u.scheme?.lowercased() == "https" && !(u.host ?? "").isEmpty
}
