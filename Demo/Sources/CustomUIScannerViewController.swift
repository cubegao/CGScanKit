//
//  CustomUIScannerViewController.swift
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

import CGScanKit
import UIKit

/// Demonstrates Mode 2: Embedding `CGScannerViewController` with a completely custom host UI overlay
/// while retaining `CGScanKit`'s auto-zoom, single-code confirmation, and multi-code dot selection.
final class CustomUIScannerViewController: UIViewController {

    var onFinish: ((CGScanResult) -> Void)?
    var onCancel: (() -> Void)?

    private var scannerVC: CGScannerViewController!
    private let viewfinderView = CustomViewfinderMaskView()
    private let torchButton = UIButton(type: .system)
    private let photoButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private let tipLabel = UILabel()

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupEmbeddedScanner()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    private func setupEmbeddedScanner() {
        // Turn off built-in UI controls so we can draw our own custom overlay cleanly.
        let uiConfig = CGScanUIConfig.defaultConfig()
        uiConfig.isNavigationBarHidden = true
        uiConfig.showsTorchButton = false
        uiConfig.showsPhotoLibraryButton = false
        uiConfig.showsScanLineAnimation = false
        uiConfig.scanTips = ""
        uiConfig.accentColor = .systemBlue

        let scanner = CGScannerViewController(uiConfig: uiConfig)
        scanner.delegate = self
        scanner.customOverlayView = buildCustomOverlay()
        scannerVC = scanner

        addChild(scanner)
        scanner.view.frame = view.bounds
        scanner.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(scanner.view)
        scanner.didMove(toParent: self)
    }

    private func buildCustomOverlay() -> UIView {
        let overlay = PassthroughOverlayView(frame: view.bounds)

        viewfinderView.translatesAutoresizingMaskIntoConstraints = false
        viewfinderView.isUserInteractionEnabled = false
        overlay.addSubview(viewfinderView)

        let closeConfig = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        closeButton.setImage(UIImage(systemName: "chevron.backward", withConfiguration: closeConfig), for: .normal)
        closeButton.tintColor = .white
        closeButton.backgroundColor = .clear
        closeButton.addTarget(self, action: #selector(handleClose), for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(closeButton)

        titleLabel.text = NSLocalizedString("demo.custom_ui.title", comment: "")
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(titleLabel)

        tipLabel.text = NSLocalizedString("demo.custom_ui.tip", comment: "")
        tipLabel.textColor = UIColor.white.withAlphaComponent(0.9)
        tipLabel.font = .systemFont(ofSize: 14, weight: .medium)
        tipLabel.textAlignment = .center
        tipLabel.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(tipLabel)

        configureRoundIconButton(torchButton, systemName: "flashlight.off.fill")
        torchButton.addTarget(self, action: #selector(handleToggleTorch), for: .touchUpInside)
        torchButton.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(torchButton)

        configureRoundIconButton(photoButton, systemName: "photo")
        photoButton.addTarget(self, action: #selector(handlePickPhoto), for: .touchUpInside)
        photoButton.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(photoButton)

        NSLayoutConstraint.activate([
            viewfinderView.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            viewfinderView.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            viewfinderView.topAnchor.constraint(equalTo: overlay.topAnchor),
            viewfinderView.bottomAnchor.constraint(equalTo: overlay.bottomAnchor),

            closeButton.leadingAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            closeButton.topAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.topAnchor, constant: 2),
            closeButton.widthAnchor.constraint(equalToConstant: 44),
            closeButton.heightAnchor.constraint(equalToConstant: 44),

            titleLabel.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),

            torchButton.widthAnchor.constraint(equalToConstant: 56),
            torchButton.heightAnchor.constraint(equalToConstant: 56),
            NSLayoutConstraint(item: torchButton, attribute: .centerX, relatedBy: .equal, toItem: overlay, attribute: .centerX, multiplier: 0.5, constant: 0),
            torchButton.bottomAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.bottomAnchor, constant: -42),

            photoButton.widthAnchor.constraint(equalToConstant: 56),
            photoButton.heightAnchor.constraint(equalToConstant: 56),
            NSLayoutConstraint(item: photoButton, attribute: .centerX, relatedBy: .equal, toItem: overlay, attribute: .centerX, multiplier: 1.5, constant: 0),
            photoButton.centerYAnchor.constraint(equalTo: torchButton.centerYAnchor),

            tipLabel.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            tipLabel.bottomAnchor.constraint(equalTo: torchButton.topAnchor, constant: -44),
        ])

        return overlay
    }

    private func configureRoundIconButton(_ button: UIButton, systemName: String) {
        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        var config = UIButton.Configuration.filled()
        config.image = UIImage(systemName: systemName, withConfiguration: symbolConfig)
        config.baseBackgroundColor = UIColor.black.withAlphaComponent(0.24)
        config.baseForegroundColor = .white
        config.cornerStyle = .capsule
        button.configuration = config
    }

    @objc private func handleClose() {
        closeSelf()
        onCancel?()
    }

    @objc private func handleToggleTorch() {
        let next = !scannerVC.isTorchOn
        scannerVC.setTorchEnabled(next)
        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        var config = torchButton.configuration
        config?.image = UIImage(systemName: next ? "flashlight.on.fill" : "flashlight.off.fill", withConfiguration: symbolConfig)
        config?.baseForegroundColor = next ? .systemBlue : .white
        torchButton.configuration = config
    }

    @objc private func handlePickPhoto() {
        scannerVC.presentPhotoPicker()
    }

    private func closeSelf() {
        if let nav = navigationController {
            nav.popViewController(animated: true)
        } else {
            dismiss(animated: true)
        }
    }
}

extension CustomUIScannerViewController: CGScannerViewControllerDelegate {

    func scannerViewController(_ controller: CGScannerViewController, didFinishWith result: CGScanResult) {
        closeSelf()
        onFinish?(result)
    }

    func scannerViewControllerDidCancel(_ controller: CGScannerViewController) {
        closeSelf()
        onCancel?()
    }
}

private final class PassthroughOverlayView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

private final class CustomViewfinderMaskView: UIView {

    private let cornersLayer = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        cornersLayer.fillColor = UIColor.clear.cgColor
        cornersLayer.strokeColor = UIColor.white.withAlphaComponent(0.82).cgColor
        cornersLayer.lineWidth = 5.5
        cornersLayer.lineCap = .round
        cornersLayer.lineJoin = .round
        layer.addSublayer(cornersLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height) * 0.66
        let box = CGRect(x: (bounds.width - side) / 2,
                         y: (bounds.height - side) / 2,
                         width: side,
                         height: side)

        let len: CGFloat = 20
        let radius: CGFloat = 14
        let corners = UIBezierPath()

        // Top-left rounded corner
        corners.move(to: CGPoint(x: box.minX, y: box.minY + len))
        corners.addLine(to: CGPoint(x: box.minX, y: box.minY + radius))
        corners.addArc(withCenter: CGPoint(x: box.minX + radius, y: box.minY + radius),
                       radius: radius,
                       startAngle: .pi,
                       endAngle: 1.5 * .pi,
                       clockwise: true)
        corners.addLine(to: CGPoint(x: box.minX + len, y: box.minY))

        // Top-right rounded corner
        corners.move(to: CGPoint(x: box.maxX - len, y: box.minY))
        corners.addLine(to: CGPoint(x: box.maxX - radius, y: box.minY))
        corners.addArc(withCenter: CGPoint(x: box.maxX - radius, y: box.minY + radius),
                       radius: radius,
                       startAngle: 1.5 * .pi,
                       endAngle: 0,
                       clockwise: true)
        corners.addLine(to: CGPoint(x: box.maxX, y: box.minY + len))

        // Bottom-left rounded corner
        corners.move(to: CGPoint(x: box.minX, y: box.maxY - len))
        corners.addLine(to: CGPoint(x: box.minX, y: box.maxY - radius))
        corners.addArc(withCenter: CGPoint(x: box.minX + radius, y: box.maxY - radius),
                       radius: radius,
                       startAngle: .pi,
                       endAngle: 0.5 * .pi,
                       clockwise: false)
        corners.addLine(to: CGPoint(x: box.minX + len, y: box.maxY))

        // Bottom-right rounded corner
        corners.move(to: CGPoint(x: box.maxX - len, y: box.maxY))
        corners.addLine(to: CGPoint(x: box.maxX - radius, y: box.maxY))
        corners.addArc(withCenter: CGPoint(x: box.maxX - radius, y: box.maxY - radius),
                       radius: radius,
                       startAngle: 0.5 * .pi,
                       endAngle: 0,
                       clockwise: false)
        corners.addLine(to: CGPoint(x: box.maxX, y: box.maxY - len))

        cornersLayer.path = corners.cgPath
    }
}
