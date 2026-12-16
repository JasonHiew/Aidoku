//
//  WordStepperControl.swift
//  Aidoku
//
//  Created by Hermes on 12/9/26.
//

import UIKit

/// The previous and next word buttons. Two Liquid Glass capsules, the same material as the reader's
/// chrome, kept in a fixed place so they do not move when the popup does.
@available(iOS 18.0, *)
final class WordStepperControl: UIStackView {
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?

    private lazy var previousButton = makeButton(
        systemName: "chevron.backward",
        label: NSLocalizedString("PREVIOUS_WORD"),
        action: #selector(stepToPrevious)
    )

    private lazy var nextButton = makeButton(
        systemName: "chevron.forward",
        label: NSLocalizedString("NEXT_WORD"),
        action: #selector(stepToNext)
    )

    init() {
        super.init(frame: .zero)
        axis = .horizontal
        spacing = 12
        isHidden = true
        translatesAutoresizingMaskIntoConstraints = false
        addArrangedSubview(previousButton)
        addArrangedSubview(nextButton)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Enables each arrow only when there is a character to step onto. A disabled arrow dims, the
    /// same way the reader's own disabled controls do.
    func setEnabled(previous: Bool, next: Bool) {
        previousButton.isEnabled = previous
        previousButton.alpha = previous ? 1 : 0.5
        nextButton.isEnabled = next
        nextButton.alpha = next ? 1 : 0.5
    }

    @objc private func stepToPrevious() {
        onPrevious?()
    }

    @objc private func stepToNext() {
        onNext?()
    }

    private func makeButton(systemName: String, label: String, action: Selector) -> UIButton {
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
        // 44 points is the smallest comfortable target; the glass capsule gives the visual size
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 44),
            button.heightAnchor.constraint(equalToConstant: 44)
        ])
        return button
    }
}
