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
/// The intent can cold-launch the app, so the image and the requested language go to a file and the
/// defaults, and the request is marked pending. `ScreenshotLookupIntent.perform()` (app already
/// running) and `SceneDelegate.sceneDidBecomeActive(_:)` (cold launch) both offer it to
/// `AppDelegate.presentPendingScreenshotLookup()`; the first caller of `take()` gets the request, so a
/// single request can never be presented twice.
@available(iOS 18.0, *)
enum ScreenshotLookupHandoff {
    static let pendingTimestampKey = "ScreenshotLookup.pendingTimestamp"
    static let pendingLanguageKey = "ScreenshotLookup.pendingLanguage"

    /// The file the intent writes and the lookup screen reads.
    static var fileURL: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("screenshot-lookup.png")
    }

    /// Writes the screenshot and marks a request as pending.
    /// - Parameter language: the dictionary profile the request was made for, kept with the
    ///   screenshot so a cold launch presents the same profile.
    /// - Returns: `false` when the file could not be written, in which case nothing is pending.
    @discardableResult
    static func stash(_ data: Data, language: DictionarySettings.LookupLanguage? = nil) -> Bool {
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            return false
        }
        let defaults = UserDefaults.standard
        if let language {
            defaults.set(language.rawValue, forKey: pendingLanguageKey)
        } else {
            defaults.removeObject(forKey: pendingLanguageKey)
        }
        defaults.set(Date().timeIntervalSince1970, forKey: pendingTimestampKey)
        return true
    }

    /// Whether a request is waiting, without consuming it.
    static var hasPending: Bool {
        UserDefaults.standard.object(forKey: pendingTimestampKey) != nil
    }

    /// Reads the pending screenshot and the language it was requested with, and clears the request,
    /// deleting the file it was read from.
    /// - Returns: `nil` when no request is pending, or when the file is gone.
    static func take() -> (image: UIImage, language: DictionarySettings.LookupLanguage?)? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: pendingTimestampKey) != nil else {
            return nil
        }
        defaults.removeObject(forKey: pendingTimestampKey)

        let language = defaults.string(forKey: pendingLanguageKey)
            .flatMap(DictionarySettings.LookupLanguage.init(rawValue:))
        defaults.removeObject(forKey: pendingLanguageKey)

        let url = fileURL
        defer { try? FileManager.default.removeItem(at: url) }
        guard let data = try? Data(contentsOf: url), let image = UIImage(data: data) else {
            return nil
        }
        return (image, language)
    }
}

/// Looks up a screenshot: one optional image in, the app's lookup screen out.
///
/// The screenshot parameter is optional on purpose. Without it the screen behaves exactly like the
/// `aidoku://lookup` url and reads the clipboard, so an Action Button that copies a screenshot to
/// the clipboard first still works without passing a file.
///
/// The language parameter is optional for the same reason. Without it the screen uses the global
/// lookup language; setting it pins one run to one dictionary profile, and the setting itself is left
/// alone. That is what lets Shortcuts hold "Take Screenshot → Look Up Screenshot" twice, once per
/// language, instead of one shortcut that has to be reconfigured first.
@available(iOS 18.0, *)
struct ScreenshotLookupIntent: AppIntent {
    static var title: LocalizedStringResource = "Look Up Screenshot"
    static var openAppWhenRun = true

    @Parameter(title: "Screenshot")
    var image: IntentFile?

    @Parameter(title: "Language")
    var language: DictionarySettings.LookupLanguage?

    func perform() async throws -> some IntentResult {
        // read the file data off the main actor; only the presentation needs the main thread
        let imageData = image?.data
        let language = self.language

        await MainActor.run {
            guard let appDelegate = UIApplication.shared.appDelegate else { return }

            guard let imageData else {
                // no screenshot parameter: same as aidoku://lookup, which reads the clipboard
                appDelegate.presentScreenshotLookup(image: nil, language: language)
                return
            }

            if ScreenshotLookupHandoff.stash(imageData, language: language) {
                // the stashed file is the hand-off, so the running app and a cold launch
                // take the same path and only one of them presents
                appDelegate.presentPendingScreenshotLookup()
            } else {
                appDelegate.presentScreenshotLookup(image: UIImage(data: imageData), language: language)
            }
        }

        return .result()
    }
}

/// Lets Shortcuts offer the lookup languages as an intent parameter. The `SettingsValue`
/// conformance stays where the type is declared; this only adds the App Intents display metadata, so
/// the language reads the same in Shortcuts as it does in the app.
@available(iOS 18.0, *)
extension DictionarySettings.LookupLanguage: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: LocalizedStringResource("LOOKUP_LANGUAGE"))
    }

    static var caseDisplayRepresentations: [DictionarySettings.LookupLanguage: DisplayRepresentation] {
        [
            .japanese: DisplayRepresentation(title: LocalizedStringResource("LOOKUP_LANGUAGE_JAPANESE")),
            .simplifiedChinese: DisplayRepresentation(
                title: LocalizedStringResource("LOOKUP_LANGUAGE_SIMPLIFIED_CHINESE")
            ),
            .traditionalChinese: DisplayRepresentation(
                title: LocalizedStringResource("LOOKUP_LANGUAGE_TRADITIONAL_CHINESE")
            ),
            .cantonese: DisplayRepresentation(title: LocalizedStringResource("LOOKUP_LANGUAGE_CANTONESE"))
        ]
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
