//
//  CGScanPhotoConfirmViewController.swift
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

@objc public protocol CGScanPhotoConfirmViewControllerDelegate: AnyObject {
    /// Invoked when a code is confirmed or selected from the photo.
    @objc(photoConfirmViewController:didFinishWithResult:)
    func photoConfirmViewController(_ controller: CGScanPhotoConfirmViewController, didFinishWith result: CGScanResult)
    /// Invoked when the user taps the back button to cancel.
    @objc optional func photoConfirmViewControllerDidCancel(_ controller: CGScanPhotoConfirmViewController)
}

/// Transition preview view controller shown after selecting an image from the photo library.
///
/// Displays a top bar with a left back button and a customizable right rounded "Done" button (default `#07C160`).
/// Tapping "Done" decodes the image and shows `CGScanResultOverlayView` for single-code confirmation or multi-code selection.
@objcMembers
public final class CGScanPhotoConfirmViewController: UIViewController {

    public weak var delegate: CGScanPhotoConfirmViewControllerDelegate?
    /// Closure callback alternative to `delegate`.
    public var onResult: CGScanCompletion?

    /// Background color of the top-right rounded "Done" button. Defaults to `uiConfig.accentColor` (`#07C160`).
    public var confirmButtonColor: UIColor {
        didSet {
            if isViewLoaded {
                applyConfirmButtonColor()
            }
        }
    }

    private let image: UIImage
    private let uiConfig: CGScanUIConfig
    private let options: CGScanOptions

    private let imageView = UIImageView()
    private let navBarView = UIView()
    private let backButton = UIButton(type: .system)
    private let doneButton = UIButton(type: .system)
    private lazy var resultOverlay = CGScanResultOverlayView(accentColor: uiConfig.accentColor)

    private var isDecoding = false
    private var isCompleted = false
    private var previousSystemNavBarHidden: Bool?

    public override var prefersStatusBarHidden: Bool { uiConfig.isStatusBarHidden }
    public override var preferredStatusBarStyle: UIStatusBarStyle { uiConfig.statusBarStyle }

    @objc(initWithImage:uiConfig:options:)
    public init(image: UIImage, uiConfig: CGScanUIConfig? = nil, options: CGScanOptions? = nil) {
        let resolvedUI = (uiConfig?.copy() as? CGScanUIConfig) ?? .defaultConfig()
        let resolvedOptions = (options?.copy() as? CGScanOptions) ?? .defaultOptions()
        self.image = image
        self.uiConfig = resolvedUI
        self.options = resolvedOptions
        self.confirmButtonColor = resolvedUI.accentColor
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported. Use init(image:uiConfig:options:).")
    }

    deinit {
        resultOverlay.dismiss()
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupLayout()
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let nav = navigationController {
            if previousSystemNavBarHidden == nil {
                previousSystemNavBarHidden = nav.isNavigationBarHidden
            }
            nav.setNavigationBarHidden(true, animated: animated)
        }
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if let wasHidden = previousSystemNavBarHidden {
            navigationController?.setNavigationBarHidden(wasHidden, animated: animated)
        }
    }

    // MARK: - Setup

    private func setupLayout() {
        imageView.image = image
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(imageView)

        navBarView.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        navBarView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(navBarView)

        let backConfig = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        backButton.setImage(UIImage(systemName: "chevron.backward", withConfiguration: backConfig), for: .normal)
        backButton.tintColor = uiConfig.backButtonTintColor
        backButton.addTarget(self, action: #selector(handleBack), for: .touchUpInside)
        backButton.translatesAutoresizingMaskIntoConstraints = false
        navBarView.addSubview(backButton)

        var doneConfig = UIButton.Configuration.filled()
        doneConfig.title = CGScanL10n.done
        doneConfig.baseForegroundColor = .white
        doneConfig.baseBackgroundColor = confirmButtonColor
        doneConfig.background.cornerRadius = 6
        doneConfig.cornerStyle = .fixed
        doneConfig.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14)
        doneConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = .systemFont(ofSize: 15, weight: .semibold)
            return outgoing
        }
        doneButton.configuration = doneConfig
        doneButton.addTarget(self, action: #selector(handleDone), for: .touchUpInside)
        doneButton.translatesAutoresizingMaskIntoConstraints = false
        navBarView.addSubview(doneButton)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: view.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            navBarView.topAnchor.constraint(equalTo: view.topAnchor),
            navBarView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            navBarView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            navBarView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 48),

            backButton.leadingAnchor.constraint(equalTo: navBarView.leadingAnchor, constant: 8),
            backButton.bottomAnchor.constraint(equalTo: navBarView.bottomAnchor, constant: -2),
            backButton.widthAnchor.constraint(equalToConstant: 44),
            backButton.heightAnchor.constraint(equalToConstant: 44),

            doneButton.trailingAnchor.constraint(equalTo: navBarView.trailingAnchor, constant: -16),
            doneButton.centerYAnchor.constraint(equalTo: backButton.centerYAnchor),
            doneButton.heightAnchor.constraint(equalToConstant: 32),
        ])
    }

    private func applyConfirmButtonColor() {
        var config = doneButton.configuration
        config?.baseBackgroundColor = confirmButtonColor
        doneButton.configuration = config
    }

    // MARK: - Actions

    @objc private func handleBack() {
        guard !isCompleted else { return }
        isCompleted = true
        resultOverlay.dismiss()

        let emit = { [weak self] in
            guard let self else { return }
            self.delegate?.photoConfirmViewControllerDidCancel?(self)
            self.onResult?(nil, CGScanError.cancelled())
            self.onResult = nil
        }
        closeSelf(completion: emit)
    }

    @objc private func handleDone() {
        guard !isDecoding, !isCompleted else { return }
        isDecoding = true
        doneButton.isEnabled = false
        doneButton.alpha = 0.65

        CGScanner.shared.decode(image: image, options: options) { [weak self] result, _ in
            guard let self, !self.isCompleted else { return }
            self.isDecoding = false
            let decoded = result?.decodedCodes ?? []
            let elapsedMs = result?.elapsedMs ?? 0

            if decoded.isEmpty {
                self.doneButton.isEnabled = true
                self.doneButton.alpha = 1.0
                let alert = UIAlertController(title: CGScanL10n.noCodeTitle,
                                              message: CGScanL10n.noCodeMessage,
                                              preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: CGScanL10n.continueScanning, style: .default))
                self.present(alert, animated: true)
                return
            }

            if self.uiConfig.enableHapticFeedback {
                UIImpactFeedbackGenerator(style: decoded.count == 1 ? .medium : .light).impactOccurred()
            }

            let displayCodes = (decoded.count == 1 || !self.options.enableMultiCodeSelection)
                ? [decoded[0]]
                : decoded

            self.navBarView.isHidden = true
            self.resultOverlay.accentColor = self.confirmButtonColor
            self.resultOverlay.show(in: self.view,
                                    image: self.image,
                                    codes: displayCodes,
                                    contentMode: .scaleAspectFit,
                                    onSelect: { [weak self] selectedCode in
                guard let self else { return }
                self.finish(with: CGScanResult(codes: [selectedCode], elapsedMs: elapsedMs))
            },
                                    onCancel: { [weak self] in
                guard let self else { return }
                self.navBarView.isHidden = false
                self.doneButton.isEnabled = true
                self.doneButton.alpha = 1.0
            })
        }
    }

    private func finish(with result: CGScanResult) {
        guard !isCompleted else { return }
        isCompleted = true
        let emit = { [weak self] in
            guard let self else { return }
            self.delegate?.photoConfirmViewController(self, didFinishWith: result)
            self.onResult?(result, nil)
            self.onResult = nil
        }
        closeSelf(completion: emit)
    }

    private func closeSelf(completion: @escaping () -> Void) {
        if let nav = navigationController, nav.viewControllers.first !== self {
            nav.popViewController(animated: true)
            completion()
        } else if presentingViewController != nil {
            dismiss(animated: true, completion: completion)
        } else {
            completion()
        }
    }
}
