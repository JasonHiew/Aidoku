//
//  ScreenshotLookupViewController.swift
//  Aidoku (iOS)
//
//  Created by GameFuzzy on 12/7/26.
//

import PhotosUI
import SwiftUI
import UIKit

/// Runs the reader's on-device OCR over a single image and hosts the dictionary popup on top of it.
///
/// The screen is a second host for the same lookup path the reader uses: a tap is mapped to a
/// recognized line with `TextRecognizer.findText(at:in:imageSize:)`, the rects are converted into
/// this view's coordinates, and the popup is handed to `ReaderDictionaryCoordinator.performLookup`.
///
/// It is presented full screen like the reader's page view, on black, and the image can be pinched
/// to read small lettering before a word is tapped. `UnavailableView` covers the empty and no-text
/// states. Use `makePresentable(image:)` so every caller gets the same screen.
@available(iOS 18.0, *)
final class ScreenshotLookupViewController: UIViewController {
    private var image: UIImage?
    private var recognizer: TextRecognizer?
    private var analysisTask: Task<Void, Never>?
    /// The OCR language the current `recognizer` was built with, so a settings change can be told
    /// apart from a sheet that was opened and closed again.
    private var analysisLanguage: String?
    /// Whether the last analysis ran with dictionary lookup enabled.
    private var analysisEnabled = true
    /// The last lookup's geometry and where its winning word sat in the window, so the stepper can
    /// walk to the neighbouring words without a fresh hit test guess.
    private var lastLookup: (result: TextRecognizer.Result, start: Int, length: Int)?
    /// The active profile when the settings sheet was presented. A different profile on close has
    /// to re-run OCR even when both profiles share an OCR language, because the dictionaries that
    /// answer have changed.
    private var presentedProfileID: UUID?
    /// Read the clipboard as soon as the screen appears, unless the caller opted out (`paste=0`).
    private var autoPaste: Bool
    private var didAttemptAutoPaste = false
    /// A per-session language, set by a shortcut or a `lang=` url, that replaces the active
    /// profile's language for OCR and for result filtering. It is never written back to the setting,
    /// and it still picks the dictionaries: the profile for that language.
    private var languageOverride: DictionarySettings.LookupLanguage?

    /// The active profile, unless a shortcut's language override wins for this session.
    private var lookupProfile: DictionaryProfile? {
        let store = DictionaryProfileStore.shared
        // a shortcut's language still picks the dictionaries: the profile for that language, so a
        // Simplified shortcut is not answered by the profile that happens to be active
        if let languageOverride {
            if store.active?.language == languageOverride {
                return store.active
            }
            return store.profiles.first { $0.language == languageOverride }
        }
        return store.active
    }

    /// The language this session recognises text in and filters lookup results by.
    private var lookupLanguage: DictionarySettings.LookupLanguage {
        languageOverride ?? lookupProfile?.language ?? AppSettings.dictionary.lookupLanguage.get()
    }

    /// Steps to the previous and next word. It lives in a fixed place at the bottom of the screen so
    /// it does not move when the popup moves or changes size, which is what makes it usable for
    /// Chinese, where words are short and tapping each one by hand is the slow part.
    private lazy var wordStepper: UIVisualEffectView = {
        let configuration = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)

        let previous = UIButton(type: .system)
        previous.setImage(
            UIImage(systemName: "chevron.backward", withConfiguration: configuration),
            for: .normal
        )
        previous.accessibilityLabel = NSLocalizedString("PREVIOUS_WORD")
        previous.addTarget(self, action: #selector(stepToPreviousWord), for: .touchUpInside)

        let next = UIButton(type: .system)
        next.setImage(
            UIImage(systemName: "chevron.forward", withConfiguration: configuration),
            for: .normal
        )
        next.accessibilityLabel = NSLocalizedString("NEXT_WORD")
        next.addTarget(self, action: #selector(stepToNextWord), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [previous, next])
        stack.axis = .horizontal
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        let container = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
        container.layer.cornerRadius = 22
        container.clipsToBounds = true
        container.translatesAutoresizingMaskIntoConstraints = false
        container.isHidden = true
        container.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: container.contentView.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: container.contentView.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: container.contentView.bottomAnchor, constant: -8),
            previous.widthAnchor.constraint(equalToConstant: 22),
            next.widthAnchor.constraint(equalToConstant: 22)
        ])
        return container
    }()

    private lazy var dictionaryCoordinator = ReaderDictionaryCoordinator(owner: self)

    // the part that works: the image is the tap target and taps map onto OCR lines
    private lazy var imageView: UIImageView = {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.isUserInteractionEnabled = true
        view.isAccessibilityElement = true
        view.accessibilityTraits = .image
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap(_:))))
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    /// Full screen and pinch-zoomable, like the reader's page view, so small lettering can be read
    /// before tapping it. At zoom 1 the image view is exactly the scroll view's size, which is what
    /// keeps `findText`'s aspect-fit maths valid: both the tap point and the bounds stay in the image
    /// view's own coordinate space no matter how far it is zoomed.
    private lazy var scrollView: UIScrollView = {
        let view = UIScrollView()
        view.delegate = self
        view.minimumZoomScale = 1
        view.maximumZoomScale = 6
        view.bouncesZoom = true
        view.showsVerticalScrollIndicator = false
        view.showsHorizontalScrollIndicator = false
        view.contentInsetAdjustmentBehavior = .never
        view.backgroundColor = .black
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    /// The chrome buttons are Liquid Glass, the same material the reader's own controls use, so they
    /// follow the system's Clear / Tinted setting instead of being a flat overlay colour that can
    /// vanish on a white page.
    private func makeChromeButton(systemName: String, label: String, action: Selector) -> UIButton {
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = .glass()
        } else {
            configuration = .filled()
            configuration.baseBackgroundColor = .secondarySystemBackground
            configuration.baseForegroundColor = .label
        }
        configuration.cornerStyle = .capsule
        configuration.image = UIImage(systemName: systemName)
        configuration.contentInsets = .init(top: 10, leading: 10, bottom: 10, trailing: 10)

        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = label
        button.addTarget(self, action: action, for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    private lazy var closeButton: UIButton = makeChromeButton(
        systemName: "xmark",
        label: NSLocalizedString("DONE"),
        action: #selector(close)
    )

    /// The AA button: dictionary settings only, the same glass chrome as the close button on the
    /// other side of the title.
    private lazy var settingsButton: UIButton = makeChromeButton(
        systemName: "textformat.size",
        label: NSLocalizedString("DICTIONARY_SETTINGS"),
        action: #selector(showDictionarySettings)
    )

    /// The title sits on the same glass the buttons use, because plain white text disappears on a
    /// white page.
    private lazy var titleChip: UIView = {
        let label = UILabel()
        label.text = NSLocalizedString("LOOK_UP")
        label.font = .preferredFont(forTextStyle: .headline)
        label.textColor = .label
        label.translatesAutoresizingMaskIntoConstraints = false

        let effectView = UIVisualEffectView()
        if #available(iOS 26.0, *) {
            effectView.effect = UIGlassEffect()
            effectView.cornerConfiguration = .capsule()
        } else {
            effectView.effect = UIBlurEffect(style: .systemThinMaterial)
            effectView.layer.cornerRadius = 17
            effectView.clipsToBounds = true
        }
        effectView.contentView.addSubview(label)
        effectView.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: effectView.topAnchor, constant: 6),
            label.bottomAnchor.constraint(equalTo: effectView.bottomAnchor, constant: -6),
            label.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -14)
        ])
        return effectView
    }()

    private lazy var spinner: UIActivityIndicatorView = {
        let view = UIActivityIndicatorView(style: .large)
        view.hidesWhenStopped = true
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private lazy var stateController: UIHostingController<UnavailableView> = {
        let controller = UIHostingController(rootView: Self.emptyState)
        controller.view.backgroundColor = .clear
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        controller.view.setContentHuggingPriority(.defaultLow, for: .vertical)
        controller.view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return controller
    }()

    private lazy var pasteButton: UIButton = {
        var configuration = UIButton.Configuration.borderedProminent()
        configuration.title = NSLocalizedString("PASTE_FROM_CLIPBOARD")
        let button = UIButton(configuration: configuration)
        button.addTarget(self, action: #selector(pasteFromClipboard), for: .touchUpInside)
        return button
    }()

    private lazy var photoButton: UIButton = {
        var configuration = UIButton.Configuration.bordered()
        configuration.title = NSLocalizedString("CHOOSE_PHOTO")
        let button = UIButton(configuration: configuration)
        button.addTarget(self, action: #selector(choosePhoto), for: .touchUpInside)
        return button
    }()

    private lazy var actionStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [pasteButton, photoButton])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 12
        stack.setContentHuggingPriority(.required, for: .vertical)
        return stack
    }()

    private lazy var stateStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [stateController.view, actionStack])
        stack.axis = .vertical
        stack.spacing = 16
        stack.isHidden = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private static var emptyState: UnavailableView {
        UnavailableView(
            NSLocalizedString("LOOK_UP_FROM_IMAGE"),
            systemImage: "text.viewfinder",
            description: Text(NSLocalizedString("SCREENSHOT_LOOKUP_EMPTY_TEXT"))
        )
    }

    init(image: UIImage?, autoPaste: Bool = true, language: DictionarySettings.LookupLanguage? = nil) {
        self.image = image
        self.autoPaste = autoPaste
        self.languageOverride = language
        super.init(nibName: nil, bundle: nil)
        isModalInPresentation = false
        // a reader-like black page, so the empty state's labels stay readable in light mode too
        overrideUserInterfaceStyle = .dark
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Full screen, like the reader: the image fills the screen and can be pinched to read small
    /// lettering before a word is tapped.
    static func makePresentable(
        image: UIImage?,
        autoPaste: Bool = true,
        language: DictionarySettings.LookupLanguage? = nil
    ) -> ScreenshotLookupViewController {
        let controller = ScreenshotLookupViewController(image: image, autoPaste: autoPaste, language: language)
        controller.modalPresentationStyle = .fullScreen
        return controller
    }

    /// A new request replaces what is on screen instead of stacking: the open popup closes and the
    /// image, its OCR and the accessibility line are rebuilt for the newer screenshot. A request with
    /// no image of its own reads the clipboard, which is how the Action Button arrives here.
    ///
    /// - Parameter language: the language the new request was made for, replacing the session's
    ///   previous one. `nil` means no override, so the global lookup setting applies again.
    func applyNewRequest(
        image: UIImage?,
        autoPaste: Bool? = nil,
        language: DictionarySettings.LookupLanguage? = nil
    ) {
        let previousLanguage = lookupLanguage
        languageOverride = language
        if let autoPaste {
            self.autoPaste = autoPaste
        }

        guard let newImage = image ?? clipboardImage() else {
            // a request without an image still carries a language, so a Chinese shortcut pressed on
            // the Japanese screen has to re-recognise what is already displayed
            guard isViewLoaded, lookupLanguage != previousLanguage else { return }
            dictionaryCoordinator.dismissAllPopups()
            runAnalysis()
            return
        }

        if isViewLoaded {
            dictionaryCoordinator.dismissAllPopups()
            display(newImage)
        } else {
            self.image = newImage
        }
    }

    /// The clipboard image, when the caller allows reading it and there is one.
    private func clipboardImage() -> UIImage? {
        guard autoPaste, UIPasteboard.general.hasImages else { return nil }
        return UIPasteboard.general.image
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .black
        setUpLayout()

        if let image {
            display(image)
        } else {
            showEmptyState()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)

        if isBeingDismissed || isMovingFromParent {
            analysisTask?.cancel()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        pasteFromClipboardIfNeeded()
    }

    /// Reads the clipboard once the sheet is on screen, so the Action Button flow needs no second
    /// tap. `hasImages` is checked first, so a text-only clipboard never raises a paste prompt.
    private func pasteFromClipboardIfNeeded() {
        guard autoPaste, image == nil, !didAttemptAutoPaste else { return }
        didAttemptAutoPaste = true
        guard UIPasteboard.general.hasImages, let pasted = UIPasteboard.general.image else { return }
        display(pasted)
    }

    private func setUpLayout() {
        addChild(stateController)
        view.addSubview(scrollView)
        scrollView.addSubview(imageView)
        view.addSubview(spinner)
        view.addSubview(stateStack)
        view.addSubview(closeButton)
        view.addSubview(settingsButton)
        view.addSubview(titleChip)
        view.addSubview(wordStepper)
        stateController.didMove(toParent: self)

        let frameGuide = scrollView.frameLayoutGuide
        let contentGuide = scrollView.contentLayoutGuide

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            // the zoomed view is the image view itself, sized to the screen at zoom 1
            imageView.topAnchor.constraint(equalTo: contentGuide.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: contentGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: contentGuide.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: contentGuide.bottomAnchor),
            imageView.widthAnchor.constraint(equalTo: frameGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: frameGuide.heightAnchor),

            // fixed to the bottom safe area, so the popup moving or changing size never moves it
            wordStepper.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            wordStepper.bottomAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.bottomAnchor,
                constant: -12
            ),
            wordStepper.heightAnchor.constraint(equalToConstant: 44),

            closeButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            closeButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            closeButton.widthAnchor.constraint(equalToConstant: 44),
            closeButton.heightAnchor.constraint(equalToConstant: 44),

            settingsButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            settingsButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            settingsButton.widthAnchor.constraint(equalToConstant: 44),
            settingsButton.heightAnchor.constraint(equalToConstant: 44),

            titleChip.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            titleChip.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            stateStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            stateStack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stateStack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stateStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24)
        ])

        view.bringSubviewToFront(closeButton)
        view.bringSubviewToFront(settingsButton)
        view.bringSubviewToFront(titleChip)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        centerContent()
    }

    /// Keeps the page centred when the zoomed content is smaller than the screen.
    private func centerContent() {
        let horizontal = max((scrollView.bounds.width - scrollView.contentSize.width) / 2, 0)
        let vertical = max((scrollView.bounds.height - scrollView.contentSize.height) / 2, 0)
        let inset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        guard scrollView.contentInset != inset else { return }
        scrollView.contentInset = inset
    }

    // MARK: - States

    private func showState(_ state: UnavailableView, showsActions: Bool) {
        stateController.rootView = state
        spinner.stopAnimating()
        actionStack.isHidden = !showsActions
        stateStack.isHidden = false
        scrollView.isHidden = true
    }

    private func showEmptyState() {
        imageView.image = nil
        imageView.accessibilityLabel = nil
        showState(Self.emptyState, showsActions: true)
    }

    private func showImage() {
        stateStack.isHidden = true
        scrollView.isHidden = false
        imageView.isHidden = false
    }

    private func display(_ image: UIImage) {
        self.image = image

        scrollView.setZoomScale(1, animated: false)
        imageView.image = image
        imageView.accessibilityLabel = nil
        // a new image means the last word's position means nothing any more
        lastLookup = nil
        wordStepper.isHidden = true
        showImage()

        runAnalysis()
    }

    /// Enables each chevron only when there is a character to step onto.
    private func updateStepperButtons() {
        guard let lastLookup, let stack = wordStepper.contentView.subviews.first as? UIStackView else {
            return
        }
        stack.arrangedSubviews.first?.isUserInteractionEnabled = lastLookup.start > 0
        stack.arrangedSubviews.first?.alpha = lastLookup.start > 0 ? 1 : 0.35
        let hasNext = lastLookup.start + lastLookup.length < lastLookup.result.windowRects.count
        stack.arrangedSubviews.last?.isUserInteractionEnabled = hasNext
        stack.arrangedSubviews.last?.alpha = hasNext ? 1 : 0.35
    }

    // MARK: - OCR

    @objc private func runAnalysis() {
        guard let image else { return }

        // recorded so the settings sheet can tell "lookup was off and is on now" from "nothing
        // changed", which otherwise leaves the screen showing the disabled state
        analysisEnabled = AppSettings.dictionary.enable.get()

        // the reader's language gate does not apply here, but a lookup without dictionaries is useless
        guard AppSettings.dictionary.enable.get() else {
            showState(
                UnavailableView(
                    NSLocalizedString("LOOK_UP"),
                    systemImage: "book.closed",
                    description: Text(NSLocalizedString("SCREENSHOT_LOOKUP_DISABLED_TEXT"))
                ),
                showsActions: false
            )
            return
        }

        analysisTask?.cancel()
        recognizer = nil
        spinner.startAnimating()

        // the screenshot screen is the only host that pins the language: auto-detection answers with
        // the Japanese dictionaries for Chinese text, which is what the lookup language exists to stop
        let lookupLanguage = self.lookupLanguage
        analysisLanguage = lookupLanguage.ocrLanguage

        analysisTask = Task { [weak self] in
            let recognizer = TextRecognizer()

            await recognizer.analyze(image, language: lookupLanguage.ocrLanguage, forceLanguage: true)

            // published only once the analysis has finished: assigning it first let a tap read
            // observations while the background analysis was still filling them
            guard let self, !Task.isCancelled else { return }
            self.recognizer = recognizer
            self.spinner.stopAnimating()
            self.updateAfterAnalysis()
        }
    }

    private func updateAfterAnalysis() {
        guard let recognizer else {
            spinner.stopAnimating()
            return
        }

        let lineCount = recognizer.observations.count
        guard lineCount > 0 else {
            showState(
                UnavailableView(NSLocalizedString("NO_TEXT_FOUND"), systemImage: "doc.text.magnifyingglass"),
                showsActions: true
            )
            return
        }

        showImage()
        imageView.accessibilityLabel = lineCount == 1
            ? NSLocalizedString("SCREENSHOT_LOOKUP_ONE_LINE")
            : String(format: NSLocalizedString("SCREENSHOT_LOOKUP_LINES"), lineCount)
    }

    // MARK: - Lookup

    @objc private func handleTap(_ gestureRecognizer: UITapGestureRecognizer) {
        lookup(at: gestureRecognizer.location(in: imageView))
    }

    @objc private func stepToPreviousWord() {
        stepWord(by: -1)
    }

    @objc private func stepToNextWord() {
        stepWord(by: 1)
    }

    /// Moves the anchor to the character before the current word, or the one after it, and runs the
    /// same lookup a tap would. The covering rule then resolves whichever word starts there.
    private func stepWord(by direction: Int) {
        guard let lastLookup, recognizer != nil else { return }
        let target = direction > 0
            ? lastLookup.start + lastLookup.length
            : lastLookup.start - 1

        // the window rects are in view space, the hit test wants image view space
        let rects = lastLookup.result.windowRects
        guard target >= 0, target < rects.count else { return }
        let inView = CGPoint(x: rects[target].midX, y: rects[target].midY)
        lookup(at: imageView.convert(inView, from: view))
    }

    private func lookup(at point: CGPoint) {
        guard let image = imageView.image, let recognizer else { return }

        guard var result = recognizer.findText(at: point, in: imageView, imageSize: image.size) else {
            return
        }

        // same conversion the paged reader does before handing the result to the popup
        result.charRect = imageView.convert(result.charRect, to: view)
        result.charRects = result.charRects.map { imageView.convert($0, to: view) }
        result.windowRects = result.windowRects.map { imageView.convert($0, to: view) }

        // Chinese words are short and the tap often lands inside one, so the lookup is handed the
        // widened window plus where the tap sits in it. Japanese keeps the plain slice: it reads
        // fine today and deinflection already covers a mid-compound tap.
        // a tap on the first character of a word has an anchor of zero and still needs the covering
        // rule, or 首页 tapped at 首 collapses to 首
        let usesWindow = lookupLanguage.family != .japanese
        let profile = lookupProfile
        _ = dictionaryCoordinator.performLookup(
            text: usesWindow ? result.lookupWindow : result.text,
            language: lookupLanguage,
            titles: profile.map { Set($0.titles) },
            anchorOffset: usesWindow ? result.windowAnchor : 0,
            usesWindow: usesWindow,
            contextText: result.fullText,
            anchorRect: result.charRect,
            charRects: usesWindow ? result.windowRects : result.charRects,
            page: 0
        )
        showTrace(ReaderDictionaryCoordinator.lastLookupTrace)

        if let match = dictionaryCoordinator.lastMatch {
            lastLookup = (result, match.start, match.length)
            wordStepper.isHidden = false
            updateStepperButtons()
        }
    }

    // MARK: - Trace

    private var traceLabel: UILabel?

    /// Shows what the lookup was handed for a few seconds. A tap that resolves to the wrong word
    /// cannot be diagnosed from a screenshot of the popup, so the window, the anchor and the winner
    /// are printed where a screenshot can catch them.
    private func showTrace(_ trace: String) {
        guard !trace.isEmpty, AppSettings.dictionary.debugTrace.get() else { return }
        traceLabel?.removeFromSuperview()
        let label = UILabel()
        label.text = "  \(trace)  "
        label.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        label.textColor = .white
        label.backgroundColor = UIColor.black.withAlphaComponent(0.7)
        label.numberOfLines = 0
        label.layer.cornerRadius = 6
        label.layer.masksToBounds = true
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -12),
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])
        UIView.animate(withDuration: 0.4, delay: 5, options: []) {
            label.alpha = 0
        } completion: { _ in
            label.removeFromSuperview()
        }
        traceLabel = label
    }

    // MARK: - Image Intake

    @objc private func pasteFromClipboard() {
        guard let image = UIPasteboard.general.image else {
            let alert = UIAlertController(
                title: NSLocalizedString("PASTE_FROM_CLIPBOARD"),
                message: NSLocalizedString("SCREENSHOT_LOOKUP_NO_CLIPBOARD_IMAGE"),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK"), style: .cancel))
            present(alert, animated: true)
            return
        }
        display(image)
    }

    @objc private func choosePhoto() {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1

        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        present(picker, animated: true)
    }

    @objc private func close() {
        dictionaryCoordinator.dismissAllPopups()
        dismiss(animated: true)
    }

    // MARK: - Settings

    /// Presents the dictionary settings as a page sheet. Nothing else of the reader's settings sheet
    /// comes along: the popup settings are here because they change the popup this screen opens, and
    /// the dictionary list is reachable from it.
    @objc private func showDictionarySettings() {
        presentedProfileID = DictionaryProfileStore.shared.activeID
        let view = DictionaryLookupSettingsView(onClose: { [weak self] in
            self?.dictionarySettingsDidClose()
        })
        let controller = UIHostingController(rootView: view)
        controller.modalPresentationStyle = .pageSheet
        controller.sheetPresentationController?.prefersGrabberVisible = true
        // the Done button calls the same handler itself; this covers a swipe-down dismissal
        present(controller, animated: true) {
            controller.presentationController?.delegate = self
        }
    }

    /// Re-runs OCR when the lookup language or the active profile was changed in the sheet, so the
    /// text on screen is recognized in the language and answered by the dictionaries the lookup is
    /// now set up for, and when lookup was turned off, so the screen stops offering taps that can no
    /// longer resolve. The second call after a dismissal is a no-op because `analysisLanguage` and
    /// `presentedProfileID` have moved on.
    private func dictionarySettingsDidClose() {
        let isEnabled = AppSettings.dictionary.enable.get()
        let profileStore = DictionaryProfileStore.shared
        let profileChanged = profileStore.activeID != presentedProfileID
        presentedProfileID = profileStore.activeID
        let languageChanged = lookupLanguage.ocrLanguage != analysisLanguage
        let enabledChanged = isEnabled != analysisEnabled
        guard !isEnabled || languageChanged || profileChanged || enabledChanged else { return }
        dictionaryCoordinator.dismissAllPopups()
        runAnalysis()
    }
}

@available(iOS 18.0, *)
extension ScreenshotLookupViewController: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContent()
    }
}

@available(iOS 18.0, *)
extension ScreenshotLookupViewController: UIAdaptivePresentationControllerDelegate {
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        dictionarySettingsDidClose()
    }
}

@available(iOS 18.0, *)
extension ScreenshotLookupViewController: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)

        guard
            let provider = results.first?.itemProvider,
            provider.canLoadObject(ofClass: UIImage.self)
        else {
            return
        }

        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            guard let image = object as? UIImage else { return }
            DispatchQueue.main.async {
                self?.display(image)
            }
        }
    }
}

@available(iOS 18.0, *)
extension ScreenshotLookupViewController: DictionaryPopupHost {
    // the navigation bar is part of the safe area, so the popup is laid out below it
    var barsHidden: Bool { false }

    // a loose screenshot has no source, manga or chapter; mining metadata is left empty
    var dictionarySourceKey: String { "" }
    var dictionaryMangaKey: String { "" }
    var dictionaryChapterKey: String { "" }
}
