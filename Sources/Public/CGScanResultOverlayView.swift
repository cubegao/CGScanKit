//
//  CGScanResultOverlayView.swift
//  CGScanKit
//
//  Created by cubegao on 2026/12/06.
//
//  Copyright (c) 2026 cubegao <cubegao@outlook.com>
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//      http://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.
//

import UIKit

/// Public single-code confirmation and multi-code dot-selection overlay view.
///
/// Can be used standalone via `show(in:image:codes:contentMode:onSelect:onCancel:)` for custom photo/stream pipelines,
/// and is also used internally by `CGScannerViewController` and `CGScanPhotoConfirmViewController`.
@objcMembers
public final class CGScanResultOverlayView: UIView {

    /// Accent color for confirmation / selection dots. Default is `#07C160`.
    public var accentColor: UIColor

    internal var onSelect: ((CGScanCode) -> Void)?
    internal var onResume: (() -> Void)?

    private let imageView = UIImageView()
    private let dimView = UIView()
    private let resumeButton = UIButton(type: .system)

    private var codes: [CGScanCode] = []
    private var dotButtons: [UIButton] = []
    private var imageContentMode: UIView.ContentMode = .scaleAspectFit
    private var singleConfirmWorkItem: DispatchWorkItem?
    private var removesFromSuperviewOnDismiss = false

    public convenience override init(frame: CGRect) {
        self.init(accentColor: nil)
        self.frame = frame
    }

    /// Creates a result overlay view with an optional dot accent color (`nil` uses `#07C160`).
    @objc(initWithAccentColor:)
    public init(accentColor: UIColor? = nil) {
        self.accentColor = accentColor ?? UIColor(red: 7.0 / 255.0, green: 193.0 / 255.0, blue: 96.0 / 255.0, alpha: 1.0)
        super.init(frame: .zero)
        setupSubviews()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported. Use init(accentColor:).")
    }

    deinit {
        singleConfirmWorkItem?.cancel()
    }

    // MARK: - Public Show / Dismiss API

    /// Displays the image with darkened backdrop and either single-code confirmation (`codes.count == 1`)
    /// or interactive multi-code dot selection (`codes.count >= 2`).
    @objc(showInView:image:codes:contentMode:onSelect:onCancel:)
    public func show(in containerView: UIView,
                     image: UIImage?,
                     codes: [CGScanCode],
                     contentMode: UIView.ContentMode = .scaleAspectFit,
                     onSelect: @escaping (CGScanCode) -> Void,
                     onCancel: (() -> Void)? = nil) {
        guard !codes.isEmpty else { return }
        if codes.count == 1 {
            showSingleCode(in: containerView,
                           image: image,
                           code: codes[0],
                           contentMode: contentMode) {
                onSelect(codes[0])
            }
        } else {
            showMultipleCodes(in: containerView,
                              image: image,
                              codes: codes,
                              contentMode: contentMode,
                              onSelect: onSelect,
                              onCancel: onCancel)
        }
    }

    /// Displays single-code confirmation (frozen image + dark overlay + pulsing dot), then fires `completion`.
    @objc(showSingleCodeInView:image:code:contentMode:completion:)
    public func showSingleCode(in containerView: UIView,
                               image: UIImage?,
                               code: CGScanCode,
                               contentMode: UIView.ContentMode = .scaleAspectFit,
                               completion: @escaping () -> Void) {
        attachIfNeeded(to: containerView)
        presentSingleConfirmation(image: image, code: code, contentMode: contentMode, completion: completion)
    }

    /// Displays multi-code interactive selection (frozen image + dark overlay + arrow dots + cancel button).
    @objc(showMultipleCodesInView:image:codes:contentMode:onSelect:onCancel:)
    public func showMultipleCodes(in containerView: UIView,
                                  image: UIImage?,
                                  codes: [CGScanCode],
                                  contentMode: UIView.ContentMode = .scaleAspectFit,
                                  onSelect: @escaping (CGScanCode) -> Void,
                                  onCancel: (() -> Void)? = nil) {
        guard !codes.isEmpty else { return }
        attachIfNeeded(to: containerView)
        self.onSelect = onSelect
        self.onResume = { [weak self] in
            self?.dismiss()
            onCancel?()
        }
        present(image: image, codes: codes, contentMode: contentMode)
    }

    /// Hides the overlay, cancels pending timers/animations, and releases references.
    public func dismiss() {
        singleConfirmWorkItem?.cancel()
        singleConfirmWorkItem = nil
        isHidden = true
        isUserInteractionEnabled = true
        dotButtons.forEach { $0.removeFromSuperview() }
        dotButtons.removeAll()
        codes.removeAll()
        imageView.image = nil
        if removesFromSuperviewOnDismiss {
            onSelect = nil
            onResume = nil
            removesFromSuperviewOnDismiss = false
            removeFromSuperview()
        }
    }

    // MARK: - Internal Presentation (for embedded CGScannerViewController reuse)

    /// Single-code confirmation: frozen frame + dark overlay + pure green breathing dot, then fires completion.
    internal func presentSingleConfirmation(image: UIImage?,
                                            code: CGScanCode,
                                            contentMode: UIView.ContentMode = .scaleAspectFill,
                                            completion: @escaping () -> Void) {
        singleConfirmWorkItem?.cancel()
        self.codes = [code]
        self.imageContentMode = contentMode
        imageView.contentMode = contentMode
        imageView.image = image
        imageView.isHidden = (image == nil)
        backgroundColor = (image != nil) ? .black : .clear

        dimView.isHidden = false
        dimView.alpha = 0
        resumeButton.isHidden = true
        isUserInteractionEnabled = false

        dotButtons.forEach { $0.removeFromSuperview() }
        let dotButton = makeDotButton(at: 0, showsArrow: false)
        dotButtons = [dotButton]
        addSubview(dotButton)

        isHidden = false
        setNeedsLayout()
        layoutIfNeeded()

        dotButton.transform = CGAffineTransform(scaleX: 0.25, y: 0.25)
        dotButton.alpha = 0
        UIView.animate(withDuration: 0.36,
                       delay: 0,
                       usingSpringWithDamping: 0.68,
                       initialSpringVelocity: 0.5,
                       options: [.curveEaseOut]) {
            self.dimView.alpha = 1
            dotButton.transform = .identity
            dotButton.alpha = 1
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isHidden else { return }
            self.singleConfirmWorkItem = nil
            completion()
        }
        singleConfirmWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    /// Multi-code interactive selection: frozen frame + dim overlay + green arrow badges awaiting user tap.
    internal func present(image: UIImage?, codes: [CGScanCode], contentMode: UIView.ContentMode = .scaleAspectFill) {
        singleConfirmWorkItem?.cancel()
        singleConfirmWorkItem = nil

        self.codes = codes
        self.imageContentMode = contentMode
        imageView.contentMode = contentMode
        imageView.image = image
        imageView.isHidden = (image == nil)
        backgroundColor = (image != nil) ? .black : .clear

        dimView.isHidden = false
        resumeButton.isHidden = false
        isUserInteractionEnabled = true

        dotButtons.forEach { $0.removeFromSuperview() }
        dotButtons = codes.indices.map { makeDotButton(at: $0, showsArrow: true) }
        dotButtons.forEach {
            $0.layer.zPosition = 10
            addSubview($0)
            bringSubviewToFront($0)
        }

        dimView.alpha = 0
        resumeButton.alpha = 0
        isHidden = false
        setNeedsLayout()
        layoutIfNeeded()

        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
            self.dimView.alpha = 1
            self.resumeButton.alpha = 1
        }

        let sharedPulseBeginTime = CACurrentMediaTime() + 0.42 + Double(dotButtons.count) * 0.045
        for (index, button) in dotButtons.enumerated() {
            button.transform = CGAffineTransform(scaleX: 0.2, y: 0.2)
            button.alpha = 0
            UIView.animate(withDuration: 0.36,
                           delay: 0.04 + Double(index) * 0.045,
                           usingSpringWithDamping: 0.65,
                           initialSpringVelocity: 0.6,
                           options: [.curveEaseOut, .allowUserInteraction]) {
                button.transform = .identity
                button.alpha = 1
            } completion: { _ in
                self.startMultiDoublePulseAnimation(on: button, beginTime: sharedPulseBeginTime)
            }
        }
    }

    // MARK: - Layout & Hit Testing

    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, isUserInteractionEnabled, alpha > 0.01 else { return nil }

        // Strictly prioritize dots over the cancel button (with generous 40pt hit radius)
        // so tapping a dot near "Cancel" never accidentally dismisses the multi-code view.
        let dotHitRadius: CGFloat = 40
        var closestButton: UIButton?
        var closestDistSq = dotHitRadius * dotHitRadius

        for button in dotButtons where button.isUserInteractionEnabled && !button.isHidden {
            let dx = point.x - button.center.x
            let dy = point.y - button.center.y
            let distSq = dx * dx + dy * dy
            if distSq <= closestDistSq {
                closestDistSq = distSq
                closestButton = button
            }
        }
        if let closestButton {
            return closestButton
        }

        return super.hitTest(point, with: event)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let viewSize = bounds.size
        for (index, button) in dotButtons.enumerated() where index < codes.count {
            let code = codes[index]
            let mappedRect: CGRect
            if imageContentMode == .scaleAspectFit {
                mappedRect = CoordinateMapper.aspectFitRect(normalizedRect: code.normalizedRect,
                                                            imageSize: code.imageSize,
                                                            viewSize: viewSize)
            } else {
                mappedRect = CoordinateMapper.aspectFillRect(normalizedRect: code.normalizedRect,
                                                             imageSize: code.imageSize,
                                                             viewSize: viewSize)
            }
            button.bounds = CGRect(x: 0, y: 0, width: 64, height: 64)
            button.center = CGPoint(x: mappedRect.midX, y: mappedRect.midY)
        }
    }

    // MARK: - Private Setup

    private func setupSubviews() {
        isHidden = true
        backgroundColor = .black

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        addSubview(imageView)

        dimView.backgroundColor = UIColor.black.withAlphaComponent(0.62)
        addSubview(dimView)

        var config = UIButton.Configuration.plain()
        config.title = CGScanL10n.cancel
        config.baseForegroundColor = .white
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = .systemFont(ofSize: 16, weight: .medium)
            return outgoing
        }
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)
        resumeButton.configuration = config
        resumeButton.backgroundColor = .clear
        resumeButton.layer.borderWidth = 0
        resumeButton.layer.cornerRadius = 0
        resumeButton.addTarget(self, action: #selector(handleResume), for: .touchUpInside)
        addSubview(resumeButton)

        imageView.translatesAutoresizingMaskIntoConstraints = false
        dimView.translatesAutoresizingMaskIntoConstraints = false
        resumeButton.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),

            dimView.topAnchor.constraint(equalTo: topAnchor),
            dimView.bottomAnchor.constraint(equalTo: bottomAnchor),
            dimView.leadingAnchor.constraint(equalTo: leadingAnchor),
            dimView.trailingAnchor.constraint(equalTo: trailingAnchor),

            resumeButton.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 16),
            resumeButton.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 12),
        ])
    }

    private func attachIfNeeded(to containerView: UIView) {
        if superview !== containerView {
            removeFromSuperview()
            frame = containerView.bounds
            autoresizingMask = [.flexibleWidth, .flexibleHeight]
            containerView.addSubview(self)
            removesFromSuperviewOnDismiss = true
        }
        containerView.bringSubviewToFront(self)
    }

    private func makeDotButton(at index: Int, showsArrow: Bool) -> UIButton {
        let button = UIButton(type: .custom)
        button.tag = index
        button.backgroundColor = .clear
        if showsArrow {
            button.addTarget(self, action: #selector(handleDotTap(_:)), for: .touchUpInside)
        } else {
            button.isUserInteractionEnabled = false
        }

        let diameter: CGFloat = 40
        let inset = (64 - diameter) / 2
        let badge = UIView(frame: CGRect(x: inset, y: inset, width: diameter, height: diameter))
        badge.tag = 999
        badge.isUserInteractionEnabled = false
        badge.backgroundColor = accentColor
        badge.layer.cornerRadius = diameter / 2
        badge.layer.borderWidth = 3.0
        badge.layer.borderColor = UIColor.white.cgColor
        badge.layer.shadowColor = UIColor.black.cgColor
        badge.layer.shadowOpacity = 0.42
        badge.layer.shadowRadius = 6
        badge.layer.shadowOffset = .zero
        button.addSubview(badge)

        if showsArrow {
            let arrowConfig = UIImage.SymbolConfiguration(pointSize: 16, weight: .bold)
            let arrowView = UIImageView(image: UIImage(systemName: "arrow.right", withConfiguration: arrowConfig))
            arrowView.tintColor = .white
            arrowView.contentMode = .center
            arrowView.frame = badge.bounds
            arrowView.isUserInteractionEnabled = false
            badge.addSubview(arrowView)
        }

        return button
    }

    /// Stays at full size (1.0), shrinks inward twice (1.0 -> 0.78 -> 1.0 -> 0.78 -> 1.0), then rests 3.0s.
    /// All dots share the exact same `beginTime` so they breathe in lockstep.
    private func startMultiDoublePulseAnimation(on button: UIButton, beginTime: CFTimeInterval) {
        guard let badge = button.viewWithTag(999) else { return }
        let pulseDuration: CFTimeInterval = 1.16
        let restDuration: CFTimeInterval = 3.0
        let totalDuration = pulseDuration + restDuration

        let pulse = CAKeyframeAnimation(keyPath: "transform.scale")
        pulse.values = [1.0, 0.78, 1.0, 0.78, 1.0, 1.0]
        pulse.keyTimes = [
            0.0,
            NSNumber(value: 0.28 / totalDuration),
            NSNumber(value: 0.56 / totalDuration),
            NSNumber(value: 0.86 / totalDuration),
            NSNumber(value: pulseDuration / totalDuration),
            1.0
        ]
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)
        pulse.timingFunctions = [ease, ease, ease, ease, CAMediaTimingFunction(name: .linear)]
        pulse.duration = totalDuration
        pulse.beginTime = beginTime
        pulse.repeatCount = .infinity
        pulse.isRemovedOnCompletion = false
        badge.layer.add(pulse, forKey: "cgscan.pulse")
    }

    @objc private func handleDotTap(_ sender: UIButton) {
        guard sender.tag >= 0, sender.tag < codes.count else { return }
        onSelect?(codes[sender.tag])
    }

    @objc private func handleResume() {
        onResume?()
    }
}
