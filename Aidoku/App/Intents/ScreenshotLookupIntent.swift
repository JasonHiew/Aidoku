//
//  ScreenshotLookupIntent.swift
//  Aidoku (iOS)
//
//  Created by GameFuzzy on 12/7/26.
//

import AppIntents
import UIKit

/// A screenshot handed over by the Shortcuts app or the Action Button.
///
/// The intent can cold-launch the app, so the image goes to a file and the request is marked
/// pending. `ScreenshotLookupIntent.perform()` (app already running) and
/// `SceneDelegate.sceneDidBecomeActive(_:)` (cold launch) both offer it to
/// `AppDelegate.presentScreenshotLookup(image:)`; the first caller of `take()` gets the image, so a
/// single request can never be presented twice.
@available(iOS 18.0, *)
enum ScreenshotLookupHandoff {
    static let pendingTimestampKey = "ScreenshotLookup.pendingTimestamp"

    /// The file the intent writes and the lookup screen reads.
    static var fileURL: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("screenshot-lookup.png")
    }

    /// Writes the screenshot and marks a request as pending.
    /// - Returns: `false` when the file could not be written, in which case nothing is pending.
    @discardableResult
    static func stash(_ data: Data) -> Bool {
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            return false
        }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: pendingTimestampKey)
        return true
    }

    /// Reads the pending screenshot and clears the request, deleting the file it was read from.
    /// - Returns: `nil` when no request is pending, or when the file is gone.
    static func take() -> UIImage? {
        guard UserDefaults.standard.object(forKey: pendingTimestampKey) != nil else {
            return nil
        }
        UserDefaults.standard.removeObject(forKey: pendingTimestampKey)

        let url = fileURL
        defer { try? FileManager.default.removeItem(at: url) }
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }
        return UIImage(data: data)
    }
}

/// Looks up a screenshot: one optional image in, the app's lookup screen out.
///
/// The parameter is optional on purpose. Without it the screen behaves exactly like the
/// `aidoku://lookup` url and reads the clipboard, so an Action Button that copies a screenshot to
/// the clipboard first still works without passing a file.
@available(iOS 18.0, *)
struct ScreenshotLookupIntent: AppIntent {
    static var title: LocalizedStringResource = "Look Up Screenshot"
    static var openAppWhenRun = true

    @Parameter(title: "Screenshot")
    var image: IntentFile?

    func perform() async throws -> some IntentResult {
        // read the file data off the main actor; only the presentation needs the main thread
        let imageData = image?.data

        await MainActor.run {
            guard let appDelegate = UIApplication.shared.appDelegate else { return }

            guard let imageData else {
                // no screenshot parameter: same as aidoku://lookup, which reads the clipboard
                appDelegate.presentScreenshotLookup(image: nil)
                return
            }

            if ScreenshotLookupHandoff.stash(imageData) {
                // the stashed file is the hand-off, so the running app and a cold launch
                // take the same path and only one of them presents
                appDelegate.presentPendingScreenshotLookup()
            } else {
                appDelegate.presentScreenshotLookup(image: UIImage(data: imageData))
            }
        }

        return .result()
    }
}

/// Puts the lookup intent under Aidoku in Shortcuts and in Settings > Action Button, so no shortcut
/// has to be built by hand.
@available(iOS 18.0, *)
struct AidokuAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        // the phrase must name \(.applicationName) or the provider is rejected
        AppShortcut(
            intent: ScreenshotLookupIntent(),
            phrases: ["Look up a screenshot in \(.applicationName)"],
            shortTitle: "Look Up Screenshot",
            systemImageName: "text.viewfinder"
        )
    }
}
