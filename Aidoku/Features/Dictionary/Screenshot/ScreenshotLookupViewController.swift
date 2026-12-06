//
//  ScreenshotLookupViewController.swift
//  Aidoku (iOS)
//
//  Created by GameFuzzy on 12/7/26.
//

import PhotosUI
import UIKit

/// Runs the reader's on-device OCR over a single image and hosts the dictionary popup on top of it.
///
/// The screen is a second host for the same lookup path the reader uses: a tap is mapped to a
/// recognized line with `TextRecognizer.findText(at:in:imageSize:)`, the rects are converted into
/// this view's coordinates, and the popup is handed to `ReaderDictionaryCoordinator.performLookup`.
@available(iOS 18.0, *)
final class ScreenshotLookupViewController: UIViewController {
    private var image: UIImage?
    private var recognizer: TextRecognizer?
    private var analysisTask: Task<Void, Never>?

    private lazy var dictionaryCoordinator = ReaderDictionaryCoordinator(owner: self)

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

    private lazy var statusLabel: UILabel = {
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .body)
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private lazy var retryButton: UIButton = {
        var configuration = UIButton.Configuration.bordered()
        configuration.title = NSLocalizedString("RETRY")
        let button = UIButton(configuration: configuration)
        button.addTarget(self, action: #selector(runAnalysis), for: .touchUpInside)
        return button
    }()

    private lazy var messageStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [statusLabel, retryButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        stack.isHidden = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private lazy var emptyStateStack: UIStackView = {
        var pasteConfiguration = UIButton.Configuration.borderedProminent()
        pasteConfiguration.title = NSLocalizedString("PASTE_FROM_CLIPBOARD")
        let pasteButton = UIButton(configuration: pasteConfiguration)
        pasteButton.addTarget(self, action: #selector(pasteFromClipboard), for: .touchUpInside)

        var photoConfiguration = UIButton.Configuration.bordered()
        photoConfiguration.title = NSLocalizedString("CHOOSE_PHOTO")
        let photoButton = UIButton(configuration: photoConfiguration)
        photoButton.addTarget(self, action: #selector(choosePhoto), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [pasteButton, photoButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.isHidden = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private lazy var closeButton: UIButton = {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "xmark")
        let button = UIButton(configuration: configuration)
        button.tintColor = .label
        button.accessibilityLabel = NSLocalizedString("CLOSE")
        button.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }()

    init(image: UIImage?) {
        self.image = image
        super.init(nibName: nil, bundle: nil)
        isModalInPresentation = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .systemBackground
        setUpLayout()

        if let image {
            display(image)
        } else {
            emptyStateStack.isHidden = false
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)

        if isBeingDismissed || isMovingFromParent {
            analysisTask?.cancel()
        }
    }

    private func setUpLayout() {
        view.addSubview(imageView)
        view.addSubview(emptyStateStack)
        view.addSubview(spinner)
        view.addSubview(messageStack)
        view.addSubview(closeButton)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: view.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyStateStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyStateStack.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            messageStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            messageStack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            statusLabel.widthAnchor.constraint(
                lessThanOrEqualTo: view.safeAreaLayoutGuide.widthAnchor,
                constant: -48
            ),

            closeButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            closeButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -4),
            closeButton.widthAnchor.constraint(equalToConstant: 44),
            closeButton.heightAnchor.constraint(equalToConstant: 44)
        ])
    }

    private func display(_ image: UIImage) {
        self.image = image

        imageView.image = image
        imageView.accessibilityLabel = nil
        emptyStateStack.isHidden = true
        messageStack.isHidden = true

        runAnalysis()
    }

    // MARK: - OCR

    @objc private func runAnalysis() {
        guard let image else { return }

        // the reader's language gate does not apply here, but a lookup without dictionaries is useless
        guard AppSettings.dictionary.enable.get() else {
            showMessage(NSLocalizedString("SCREENSHOT_LOOKUP_DISABLED_TEXT"), showsRetry: false)
            return
        }

        analysisTask?.cancel()
        recognizer?.reset()
        recognizer = nil
        messageStack.isHidden = true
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
            imageView.accessibilityLabel = nil
            showMessage(NSLocalizedString("NO_TEXT_FOUND"), showsRetry: true)
            return
        }

        messageStack.isHidden = true
        imageView.accessibilityLabel = lineCount == 1
            ? NSLocalizedString("SCREENSHOT_LOOKUP_ONE_LINE")
            : String(format: NSLocalizedString("SCREENSHOT_LOOKUP_LINES"), lineCount)
    }

    private func showMessage(_ text: String, showsRetry: Bool) {
        spinner.stopAnimating()
        statusLabel.text = text
        retryButton.isHidden = !showsRetry
        messageStack.isHidden = false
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

        // keep the close button reachable while a popup is on screen
        view.bringSubviewToFront(closeButton)
    }

    // MARK: - Image Intake

    @objc private func pasteFromClipboard() {
        guard let image = UIPasteboard.general.image else {
            showMessage(NSLocalizedString("SCREENSHOT_LOOKUP_NO_CLIPBOARD_IMAGE"), showsRetry: false)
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

    @objc private func closeTapped() {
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
    // there are no reader bars on this screen, so the popup can use the plain safe area
    var barsHidden: Bool { false }

    // a loose screenshot has no source, manga or chapter; mining metadata is left empty
    var dictionarySourceKey: String { "" }
    var dictionaryMangaKey: String { "" }
    var dictionaryChapterKey: String { "" }
}
