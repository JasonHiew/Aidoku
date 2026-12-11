//
//  ReaderDictionaryCoordinator.swift
//  Aidoku (iOS)
//
//  Created by GameFuzzy on 7/11/26.
//

import CHoshiDicts
import SwiftUI

/// Supplies everything the dictionary popup needs from its host: a view to attach to, the bar
/// visibility used for popup placement, and the identifiers the popup uses for mining.
protocol DictionaryPopupHost: UIViewController {
    var barsHidden: Bool { get }
    var dictionarySourceKey: String { get }
    var dictionaryMangaKey: String { get }
    var dictionaryChapterKey: String { get }
}

extension ReaderViewController: DictionaryPopupHost {
    var dictionarySourceKey: String { manga.sourceKey }
    var dictionaryMangaKey: String { manga.key }
    var dictionaryChapterKey: String { chapter.key }
}

final class ReaderDictionaryCoordinator {
    private final class PopupHitTestView: UIView {
        var popupFrame: CGRect = .zero
        var passthroughFrames: [CGRect] = []
        var onBackgroundTap: (() -> Void)?

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            if popupFrame.contains(point) {
                return super.hitTest(point, with: event)
            }
            if passthroughFrames.contains(where: { $0.contains(point) }) {
                return nil
            }
            return self
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            if
                let point = touches.first?.location(in: self),
                !popupFrame.contains(point),
                !passthroughFrames.contains(where: { $0.contains(point) })
            {
                onBackgroundTap?()
            }
            super.touchesEnded(touches, with: event)
        }
    }

    private struct PopupController {
        let id: UUID
        let controller: UIViewController
        let frame: CGRect
    }

    private let popupAnimationDuration: TimeInterval = 0.1
    private weak var owner: (any DictionaryPopupHost)?
    private var popupControllers: [PopupController] = []
    private var lookupHighlightViews: [UIView] = []
    private weak var selectionHighlightView: UIView?
    private var cachedSelectionMatch: (text: String, matchedCount: Int?)?

    var isPopupVisible: Bool {
        !popupControllers.isEmpty
    }

    init(owner: any DictionaryPopupHost) {
        self.owner = owner
    }

    /// What the last lookup was given and what won, for the screenshot screen to show briefly.
    /// It exists because a lookup that picks the wrong word cannot be diagnosed from a screenshot of
    /// the popup alone: the window, the anchor and the matched text decide it.
    private(set) static var lastLookupTrace = ""

    /// Where the winning word sits inside the window that was looked up, for stepping to the word
    /// before or after it. `nil` when the last lookup showed nothing.
    private(set) var lastMatch: (start: Int, length: Int)?

    /// Opens a popup for `text` on the host's view.
    ///
    /// - Parameter language: when non-nil, only results carrying a glossary from a dictionary in
    ///   that language are shown, which is what keeps a Chinese profile from answering with JMdict.
    ///   The reader passes nil and keeps every dictionary. It also decides the popup's hand-off
    ///   button.
    /// - Parameter titles: a profile's exact dictionary titles. When non-nil it replaces the
    ///   language-family filter, so only those dictionaries answer. The reader passes nil.
    /// - Parameter anchorOffset: how many characters of `text` sit before the tapped one.
    /// - Parameter usesWindow: `true` when `text` is a lookup window rather than the tapped slice.
    ///   That switches to `lookupCovering`, which tries every start within the window so a word the
    ///   tap landed inside is still found. It is a separate flag because a tap on the first
    ///   character of a window has an offset of zero and still needs the covering rule; the reader
    ///   passes `false` and keeps the plain prefix lookup.
    ///
    /// The popup always offers the hand-off button; `language` decides whether it opens Shirabe Jisho
    /// or Pleco.
    @available(iOS 18.0, *)
    @discardableResult
    @MainActor
    func performLookup(
        text: String,
        language: DictionarySettings.LookupLanguage? = nil,
        titles: Set<String>? = nil,
        anchorOffset: Int = 0,
        usesWindow: Bool = false,
        contextText: String? = nil,
        anchorRect: CGRect,
        charRects: [CGRect] = [],
        appendPopup: Bool = false,
        page: Int
    ) -> (openedPopup: Bool, matchedChars: Int) {
        guard let owner else { return (false, 0) }

        // One profile governs every lookup: the reader passes neither a language nor titles, and
        // without this a Japanese page could still be answered by Chinese dictionaries
        let profile = DictionaryProfileStore.shared.active
        let language = language ?? profile?.language
        let titles: Set<String>? = titles ?? profile.map { Set($0.titles) }

        let entries: [LookupResult] = usesWindow
            ? LookupEngine.shared.lookupCovering(
                text,
                anchor: max(anchorOffset, 0),
                language: language,
                titles: titles
            )
            : LookupEngine.shared.lookup(text, language: language, titles: titles)
        guard !entries.isEmpty else {
            Self.lastLookupTrace = "win=\(text) anchor=\(anchorOffset) → no results"
            return (false, 0)
        }
        Self.lastLookupTrace = "win=\(text) anchor=\(anchorOffset) → "
            + "\(String(entries[0].matched)) [\(String(entries[0].term.expression))]" 
        // the sentence is found around the matched word, not around the lookup window: the window can
        // carry the previous sentence's full stop, which would cut the sentence at the wrong place
        let clozeText = String(entries[0].matched)
        let sentence = contextText.flatMap { Self.sentence(containing: clozeText, in: $0) } ?? clozeText
        let clozeOffset = sentence.range(of: clozeText).map { NSRange($0, in: sentence).location }

        if !appendPopup {
            dismissAllPopups()
            addLookupHighlight(for: entries, text: text, anchor: anchorOffset, charRects: charRects)
        }

        let popupID = UUID()
        let userConfig = UserConfig()
        var dictionaryStyles: [String: String] = [:]
        for style in LookupEngine.shared.getStyles() {
            dictionaryStyles[String(style.dict_name)] = String(style.styles)
        }
        let availableFrame = if owner.barsHidden {
            // add extra padding to vertical edges to prevent device rounded corners from cutting off popup
            owner.view.bounds.inset(by: UIEdgeInsets(
                top: max(owner.view.safeAreaInsets.top, 12),
                left: 0,
                bottom: max(owner.view.safeAreaInsets.bottom, 12),
                right: 0
            ))
        } else {
            owner.view.safeAreaLayoutGuide.layoutFrame
        }
        let isVertical = anchorRect.height > anchorRect.width * 1.15
        let layout = PopupLayout(
            selectionRect: anchorRect,
            availableFrame: availableFrame,
            maxWidth: CGFloat(userConfig.popupWidth),
            maxHeight: CGFloat(userConfig.popupHeight),
            isVertical: isVertical,
            isFullWidth: userConfig.popupFullWidth
        )
        let popupFrame = CGRect(
            x: layout.position.x - layout.width / 2,
            y: layout.position.y - layout.height / 2,
            width: layout.width,
            height: layout.height
        )
        let popupView = PopupView(
            userConfig: userConfig,
            selectionData: .init(text: clozeText, sentence: sentence, rect: anchorRect, clozeOffset: clozeOffset),
            lookupResults: entries,
            dictionaryStyles: dictionaryStyles,
            availableFrame: availableFrame,
            isVertical: isVertical,
            isFullWidth: layout.isFullWidth,
            chapterId: .init(
                sourceKey: owner.dictionarySourceKey,
                mangaKey: owner.dictionaryMangaKey,
                chapterKey: owner.dictionaryChapterKey
            ),
            page: page,
            shirabeLookupTerm: text,
            language: language,
            allowedDictionaryKeys: LookupEngine.shared.allowedKeys(language: language, titles: titles),
            clearSelection: false,
            onTextSelected: { [weak self] selection in
                guard let self else { return nil }
                self.dismissChildPopups(parentID: popupID)
                let (openedPopup, count) = self.performLookup(
                    text: selection.text,
                    language: language,
                    titles: titles,
                    contextText: selection.sentence,
                    anchorRect: selection.rect,
                    appendPopup: true,
                    page: page
                )
                guard openedPopup else {
                    return nil
                }
                return count
            },
            onTapOutside: { [weak self] in
                self?.dismissChildPopups(parentID: popupID)
            },
            onSwipeDismiss: { [weak self] in
                self?.dismissTopPopup()
            },
            onPause: nil,
            wasPaused: false
        )

        let containerController = UIViewController()
        let containerView = PopupHitTestView()
        containerView.popupFrame = popupFrame
        containerView.passthroughFrames = popupControllers.map(\.frame)
        containerView.onBackgroundTap = { [weak self] in
            self?.dismissAllPopups()
        }
        containerView.backgroundColor = .clear
        containerController.view = containerView
        containerController.view.translatesAutoresizingMaskIntoConstraints = false

        let hostingController = UIHostingController(rootView: popupView)
        hostingController.view.backgroundColor = UIColor.clear
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        hostingController.view.alpha = 0
        hostingController.view.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)

        containerController.addChild(hostingController)
        containerController.view.addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.topAnchor.constraint(equalTo: containerController.view.topAnchor),
            hostingController.view.leadingAnchor.constraint(equalTo: containerController.view.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: containerController.view.trailingAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: containerController.view.bottomAnchor)
        ])
        hostingController.didMove(toParent: containerController)

        owner.add(child: containerController)
        NSLayoutConstraint.activate([
            containerController.view.topAnchor.constraint(equalTo: owner.view.topAnchor),
            containerController.view.leadingAnchor.constraint(equalTo: owner.view.leadingAnchor),
            containerController.view.trailingAnchor.constraint(equalTo: owner.view.trailingAnchor),
            containerController.view.bottomAnchor.constraint(equalTo: owner.view.bottomAnchor)
        ])

        popupControllers.append(PopupController(id: popupID, controller: containerController, frame: popupFrame))
        UIView.animate(
            withDuration: popupAnimationDuration,
            delay: 0,
            options: [.beginFromCurrentState, .curveEaseOut]
        ) {
            hostingController.view.alpha = 1
            hostingController.view.transform = .identity
        }
        return (true, entries.first.flatMap { String($0.matched).count } ?? 0)
    }

    func dismissTopPopup() {
        guard let popup = popupControllers.popLast() else { return }
        hideAndRemove(popup)

        if popupControllers.isEmpty {
            clearLookupHighlights()
        }
    }

    private func dismissChildPopups(parentID: UUID) {
        guard let parentIndex = popupControllers.firstIndex(where: { $0.id == parentID }) else { return }
        let childRange = popupControllers.index(after: parentIndex)..<popupControllers.endIndex
        guard !childRange.isEmpty else { return }

        for popup in popupControllers[childRange].reversed() {
            hideAndRemove(popup)
        }
        popupControllers.removeSubrange(childRange)
    }

    func dismissAllPopups() {
        clearLookupHighlights()
        for popup in popupControllers.reversed() {
            hideAndRemove(popup)
        }
        popupControllers.removeAll()
    }

    private func hideAndRemove(_ popup: PopupController) {
        UIView.animate(
            withDuration: popupAnimationDuration,
            delay: 0,
            options: [.beginFromCurrentState, .curveEaseIn]
        ) {
            popup.controller.view.alpha = 0
            popup.controller.view.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
        } completion: { _ in
            popup.controller.view.removeFromSuperview()
            popup.controller.removeFromParent()
        }
    }

    @available(iOS 18.0, *)
    @MainActor
    func updateSelectionHighlight(text: String, charRects: [CGRect]) {
        guard let owner else { return }

        let matchedCount: Int?
        if let cachedSelectionMatch, cachedSelectionMatch.text == text {
            matchedCount = cachedSelectionMatch.matchedCount
        } else {
            matchedCount = LookupEngine.shared.lookup(text).first.flatMap { String($0.matched).count }
            cachedSelectionMatch = (text: text, matchedCount: matchedCount)
        }

        guard
            let matchedCount,
            case let rects = charRects.prefix(matchedCount).map({ $0.insetBy(dx: -2, dy: -2) }),
            !rects.isEmpty
        else {
            clearSelectionHighlight()
            return
        }

        let highlight = selectionHighlightView ?? {
            let view = UIView(frame: owner.view.bounds)
            view.isUserInteractionEnabled = false
            owner.view.addSubview(view)
            selectionHighlightView = view
            return view
        }()

        highlight.frame = owner.view.bounds
        highlight.layer.sublayers?.removeAll()

        let path = UIBezierPath()
        for rect in rects {
            path.append(UIBezierPath(roundedRect: rect, cornerRadius: 2))
        }
        let shapeLayer = CAShapeLayer()
        shapeLayer.path = path.cgPath
        shapeLayer.fillColor = UIColor.systemYellow.withAlphaComponent(0.38).cgColor
        shapeLayer.strokeColor = UIColor.systemOrange.withAlphaComponent(0.9).cgColor
        shapeLayer.lineWidth = 1.5
        highlight.layer.addSublayer(shapeLayer)
    }

    func clearSelectionHighlight() {
        selectionHighlightView?.removeFromSuperview()
        selectionHighlightView = nil
    }

    @available(iOS 18.0, *)
    /// - Parameter text: the window that was looked up, used to place the highlight: the matched
    ///   word can start before the tapped character, so counting from the window's first character
    ///   would draw the box over the wrong word.
    private func addLookupHighlight(
        for entries: [LookupResult],
        text: String = "",
        anchor: Int = 0,
        charRects: [CGRect]
    ) {
        guard
            let owner,
            let matched = entries.first.flatMap({ String($0.matched) })
        else {
            return
        }

        // the match has to contain the tap, so it starts somewhere in the `matched.count - 1`
        // characters before it. Searching from any earlier can find an identical word that the tap
        // was not on: a one-character word searched from `anchor - 4` highlights the earlier copy.
        let lookback = min(max(matched.count - 1, 0), anchor)
        let searchStart = text.index(text.startIndex, offsetBy: anchor - lookback)
        let start = text.range(of: matched, range: searchStart..<text.endIndex)
            .map { text.distance(from: text.startIndex, to: $0.lowerBound) } ?? anchor
        lastMatch = (start, matched.count)
        guard start < charRects.count else { return }
        let end = min(start + matched.count, charRects.count)
        let rects = charRects[start..<end].map { $0.insetBy(dx: -2, dy: -2) }
        guard !rects.isEmpty else { return }

        let path = UIBezierPath()
        for rect in rects {
            path.append(UIBezierPath(roundedRect: rect, cornerRadius: 2))
        }

        let highlight = UIView(frame: owner.view.bounds)
        highlight.isUserInteractionEnabled = false

        let shapeLayer = CAShapeLayer()
        shapeLayer.path = path.cgPath
        shapeLayer.fillColor = UIColor.systemGray.withAlphaComponent(0.3).cgColor
        highlight.layer.addSublayer(shapeLayer)

        owner.view.addSubview(highlight)
        lookupHighlightViews.append(highlight)
    }

    private func clearLookupHighlights() {
        for highlight in lookupHighlightViews {
            highlight.removeFromSuperview()
        }
        lookupHighlightViews.removeAll()
    }

    private static func sentence(containing lookupText: String, in contextText: String) -> String {
        let trimmedContext = contextText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedContext.isEmpty else { return lookupText }
        guard let range = trimmedContext.range(of: lookupText) else { return trimmedContext }

        let delimiters = CharacterSet(charactersIn: "。！？.!?\n\r")
        let trailingCharacters = CharacterSet(charactersIn: "。、！？」』）)】〉》〕｝}］]")

        let before = trimmedContext[..<range.lowerBound]
        let start = before.rangeOfCharacter(from: delimiters, options: .backwards)?.upperBound ?? trimmedContext.startIndex
        let after = trimmedContext[range.lowerBound...]
        var end = after.rangeOfCharacter(from: delimiters)?.upperBound ?? trimmedContext.endIndex
        while end < trimmedContext.endIndex {
            let next = trimmedContext[end]
            guard String(next).rangeOfCharacter(from: trailingCharacters) != nil else { break }
            end = trimmedContext.index(after: end)
        }
        return String(trimmedContext[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
