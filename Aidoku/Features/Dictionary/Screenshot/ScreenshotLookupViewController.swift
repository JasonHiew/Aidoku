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
/// Chrome follows the rest of the app: a navigation bar with the title and a Done button, and
/// `UnavailableView` for the empty and no-text states. Use `makePresentable(image:)` to open it, so
/// every caller gets the same page sheet.
@available(iOS 18.0, *)
final class ScreenshotLookupViewController: UIViewController {
    private var image: UIImage?
    private var recognizer: TextRecognizer?
    private var analysisTask: Task<Void, Never>?
    /// Read the clipboard as soon as the screen appears, unless the caller opted out (`paste=0`).
    private let autoPaste: Bool
    private var didAttemptAutoPaste = false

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

    init(image: UIImage?, autoPaste: Bool = true) {
        self.image = image
        self.autoPaste = autoPaste
        super.init(nibName: nil, bundle: nil)
        isModalInPresentation = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The app's modal chrome, so every entry point gets the same screen.
    static func makePresentable(image: UIImage?, autoPaste: Bool = true) -> UINavigationController {
        let navigationController = UINavigationController(
            rootViewController: ScreenshotLookupViewController(image: image, autoPaste: autoPaste)
        )
        navigationController.modalPresentationStyle = .pageSheet
        navigationController.sheetPresentationController?.prefersGrabberVisible = true
        return navigationController
    }

    /// A new request replaces what is on screen instead of stacking: the open popup closes and the
    /// image, its OCR and the accessibility line are rebuilt for the newer screenshot. A request with
    /// no image of its own reads the clipboard, which is how the Action Button arrives here.
    func applyNewRequest(image: UIImage?) {
        guard let newImage = image ?? clipboardImage() else { return }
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

        view.backgroundColor = .systemBackground
        setUpNavigationItem()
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

    private func setUpNavigationItem() {
        title = NSLocalizedString("LOOK_UP")
        navigationItem.largeTitleDisplayMode = .never

        let doneItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))
        doneItem.accessibilityLabel = NSLocalizedString("DONE")
        navigationItem.rightBarButtonItem = doneItem
    }

    private func setUpLayout() {
        addChild(stateController)
        view.addSubview(imageView)
        view.addSubview(spinner)
        view.addSubview(stateStack)
        stateController.didMove(toParent: self)

        NSLayoutConstraint.activate([
            // the image sits inside the safe area so the navigation bar does not sit on top of it
            imageView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            stateStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            stateStack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stateStack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stateStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24)
        ])
    }

    // MARK: - States

    private func showState(_ state: UnavailableView, showsActions: Bool) {
        stateController.rootView = state
        spinner.stopAnimating()
        actionStack.isHidden = !showsActions
        stateStack.isHidden = false
        imageView.isHidden = true
    }

    private func showEmptyState() {
        imageView.image = nil
        imageView.accessibilityLabel = nil
        showState(Self.emptyState, showsActions: true)
    }

    private func showImage() {
        stateStack.isHidden = true
        imageView.isHidden = false
    }

    private func display(_ image: UIImage) {
        self.image = image

        imageView.image = image
        imageView.accessibilityLabel = nil
        showImage()

        runAnalysis()
    }

    // MARK: - OCR

    @objc private func runAnalysis() {
        guard let image else { return }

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
        recognizer?.reset()
        recognizer = nil
        spinner.startAnimating()

        analysisTask = Task { [weak self] in
            let recognizer = TextRecognizer()
            self?.recognizer = recognizer

            await recognizer.analyze(image, language: nil)

            guard let self, !Task.isCancelled else { return }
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
        guard let image = imageView.image, let recognizer else { return }

        let point = gestureRecognizer.location(in: imageView)
        guard var result = recognizer.findText(at: point, in: imageView, imageSize: image.size) else {
            return
        }

        // same conversion the paged reader does before handing the result to the popup
        result.charRect = imageView.convert(result.charRect, to: view)
        result.charRects = result.charRects.map { imageView.convert($0, to: view) }

        _ = dictionaryCoordinator.performLookup(
            text: result.text,
            contextText: result.fullText,
            anchorRect: result.charRect,
            charRects: result.charRects,
            page: 0
        )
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
