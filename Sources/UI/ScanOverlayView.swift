//
//  ScanOverlayView.swift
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

internal final class ScanOverlayView: UIView {

    var onClose: (() -> Void)?
    var onToggleTorch: (() -> Void)?
    var onPickPhoto: (() -> Void)?

    private let uiConfig: CGScanUIConfig

    private let navBarView = UIView()
    private let backButton = UIButton(type: .system)
    private let titleLabel = UILabel()

    private let scanLineContainer = UIView()
    private let scanBeamView = UIImageView()
    private var lastBeamWidth: CGFloat = 0
    private static let scanBeamHeight: CGFloat = 68

    private let tipsLabel = UILabel()
    private let torchButton = UIButton(type: .system)
    private let torchHintLabel = UILabel()
    private let photoButton = UIButton(type: .system)

    private var isScanAnimationRunning = false

    init(uiConfig: CGScanUIConfig) {
        self.uiConfig = uiConfig
        super.init(frame: .zero)
        backgroundColor = .clear
        setupNavigationBar()
        setupScanLine()
        setupBottomControls()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = scanLineContainer.bounds.width
        if width > 20, abs(width - lastBeamWidth) > 1 {
            lastBeamWidth = width
            scanBeamView.frame = CGRect(x: 0, y: 0, width: width, height: Self.scanBeamHeight)
            scanBeamView.image = makeScanBeamImage(size: CGSize(width: width, height: Self.scanBeamHeight))
            if isScanAnimationRunning {
                startScanLineAnimation()
            }
        }
        if uiConfig.showsScanLineAnimation && !isScanAnimationRunning && scanLineContainer.bounds.height > 40 {
            startScanLineAnimation()
        }
    }

    func setTorchState(isOn: Bool, isLowLight: Bool) {
        guard uiConfig.showsTorchButton else {
            torchHintLabel.isHidden = true
            return
        }
        let symbolName = isOn ? "flashlight.on.fill" : "flashlight.off.fill"
        let config = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        torchButton.setImage(UIImage(systemName: symbolName, withConfiguration: config), for: .normal)

        let highlight = isOn || (isLowLight && uiConfig.autoHighlightTorchInLowLight)
        torchButton.tintColor = highlight ? uiConfig.accentColor : .white
        torchButton.backgroundColor = highlight
            ? UIColor.white.withAlphaComponent(0.18)
            : UIColor.black.withAlphaComponent(0.24)

        if isOn {
            torchHintLabel.text = CGScanL10n.torchTurnOff
            torchHintLabel.isHidden = false
        } else if isLowLight && uiConfig.autoHighlightTorchInLowLight {
            torchHintLabel.text = CGScanL10n.torchTurnOn
            torchHintLabel.isHidden = false
        } else {
            torchHintLabel.isHidden = true
        }
    }

    func startScanLineAnimation() {
        guard uiConfig.showsScanLineAnimation else { return }
        scanLineContainer.isHidden = false
        scanBeamView.layer.removeAnimation(forKey: "cgscan.beam")

        let containerHeight = max(240, scanLineContainer.bounds.height)
        let halfBeam = Self.scanBeamHeight * 0.5
        let startY = -halfBeam * 0.4
        let endY = containerHeight - halfBeam

        let move = CABasicAnimation(keyPath: "position.y")
        move.fromValue = startY
        move.toValue = endY
        move.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)

        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0.0, 1.0, 1.0, 0.45, 0.0, 0.0]
        fade.keyTimes = [0.0, 0.16, 0.60, 0.78, 0.93, 1.0]
        fade.calculationMode = .cubic

        let group = CAAnimationGroup()
        group.animations = [move, fade]
        group.duration = 3.5
        group.repeatCount = .infinity
        group.isRemovedOnCompletion = false
        scanBeamView.layer.add(group, forKey: "cgscan.beam")
        isScanAnimationRunning = true
    }

    func stopScanLineAnimation() {
        scanBeamView.layer.removeAnimation(forKey: "cgscan.beam")
        scanLineContainer.isHidden = true
        isScanAnimationRunning = false
    }

    private func setupNavigationBar() {
        navBarView.backgroundColor = uiConfig.navigationBarBackgroundColor
        navBarView.isHidden = uiConfig.isNavigationBarHidden
        navBarView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(navBarView)

        let backConfig = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        backButton.setImage(UIImage(systemName: "chevron.backward", withConfiguration: backConfig), for: .normal)
        backButton.tintColor = uiConfig.backButtonTintColor
        backButton.addTarget(self, action: #selector(handleClose), for: .touchUpInside)
        backButton.translatesAutoresizingMaskIntoConstraints = false
        navBarView.addSubview(backButton)

        titleLabel.text = uiConfig.navigationBarTitle
        titleLabel.isHidden = uiConfig.navigationBarTitle.isEmpty
        titleLabel.textColor = uiConfig.navigationBarTitleColor
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        navBarView.addSubview(titleLabel)

        NSLayoutConstraint.activate([
            navBarView.topAnchor.constraint(equalTo: topAnchor),
            navBarView.leadingAnchor.constraint(equalTo: leadingAnchor),
            navBarView.trailingAnchor.constraint(equalTo: trailingAnchor),
            navBarView.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 48),

            backButton.leadingAnchor.constraint(equalTo: navBarView.leadingAnchor, constant: 8),
            backButton.bottomAnchor.constraint(equalTo: navBarView.bottomAnchor, constant: -2),
            backButton.widthAnchor.constraint(equalToConstant: 44),
            backButton.heightAnchor.constraint(equalToConstant: 44),

            titleLabel.centerXAnchor.constraint(equalTo: navBarView.centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: backButton.centerYAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: backButton.trailingAnchor, constant: 8),
        ])
    }

    private func setupScanLine() {
        scanLineContainer.isUserInteractionEnabled = false
        scanLineContainer.clipsToBounds = true
        scanLineContainer.isHidden = !uiConfig.showsScanLineAnimation
        scanLineContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scanLineContainer)

        scanBeamView.contentMode = .scaleToFill
        scanBeamView.isUserInteractionEnabled = false
        scanLineContainer.addSubview(scanBeamView)

        NSLayoutConstraint.activate([
            scanLineContainer.centerXAnchor.constraint(equalTo: centerXAnchor),
            scanLineContainer.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.90),
            scanLineContainer.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 64),
            scanLineContainer.heightAnchor.constraint(equalTo: heightAnchor, multiplier: 0.56),
        ])
    }

    private func makeScanBeamImage(size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        format.opaque = false

        let accent = uiConfig.accentColor
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { rendererCtx in
            let ctx = rendererCtx.cgContext
            let w = size.width
            let h = size.height
            let lineY = h - 3.0
            let colorSpace = CGColorSpaceCreateDeviceRGB()

            ctx.saveGState()
            ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: lineY))
            let trailColors: [CGColor] = [
                accent.withAlphaComponent(0.0).cgColor,
                accent.withAlphaComponent(0.08).cgColor,
                accent.withAlphaComponent(0.28).cgColor,
                accent.withAlphaComponent(0.55).cgColor,
            ]
            let trailLocations: [CGFloat] = [0.0, 0.42, 0.80, 1.0]
            if let trailGradient = CGGradient(colorsSpace: colorSpace,
                                              colors: trailColors as CFArray,
                                              locations: trailLocations) {
                ctx.drawLinearGradient(trailGradient,
                                       start: CGPoint(x: w * 0.5, y: 0),
                                       end: CGPoint(x: w * 0.5, y: lineY),
                                       options: [])
            }
            ctx.restoreGState()

            ctx.saveGState()
            ctx.move(to: CGPoint(x: 0, y: lineY))
            ctx.addLine(to: CGPoint(x: w, y: lineY))
            ctx.setStrokeColor(accent.withAlphaComponent(0.95).cgColor)
            ctx.setLineWidth(2.4)
            ctx.setLineCap(.round)
            ctx.setShadow(offset: .zero, blur: 6.0, color: accent.withAlphaComponent(0.85).cgColor)
            ctx.strokePath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.setBlendMode(.destinationIn)
            let maskColors: [CGColor] = [
                UIColor.white.withAlphaComponent(0.0).cgColor,
                UIColor.white.withAlphaComponent(0.65).cgColor,
                UIColor.white.withAlphaComponent(1.0).cgColor,
                UIColor.white.withAlphaComponent(0.65).cgColor,
                UIColor.white.withAlphaComponent(0.0).cgColor,
            ]
            let maskLocations: [CGFloat] = [0.0, 0.18, 0.5, 0.82, 1.0]
            if let maskGradient = CGGradient(colorsSpace: colorSpace,
                                             colors: maskColors as CFArray,
                                             locations: maskLocations) {
                ctx.drawLinearGradient(maskGradient,
                                       start: CGPoint(x: 0, y: h * 0.5),
                                       end: CGPoint(x: w, y: h * 0.5),
                                       options: [])
            }
            ctx.restoreGState()
        }
    }

    private func setupBottomControls() {
        tipsLabel.text = uiConfig.scanTips
        tipsLabel.textColor = uiConfig.scanTipsColor
        tipsLabel.font = .systemFont(ofSize: 14, weight: .medium)
        tipsLabel.textAlignment = .center
        tipsLabel.numberOfLines = 2
        tipsLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tipsLabel)

        configureRoundButton(torchButton, systemName: "flashlight.off.fill")
        torchButton.isHidden = !uiConfig.showsTorchButton
        torchButton.addTarget(self, action: #selector(handleTorch), for: .touchUpInside)
        addSubview(torchButton)

        torchHintLabel.textColor = .white
        torchHintLabel.font = .systemFont(ofSize: 12, weight: .medium)
        torchHintLabel.textAlignment = .center
        torchHintLabel.isHidden = true
        torchHintLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(torchHintLabel)

        configureRoundButton(photoButton, systemName: "photo")
        photoButton.isHidden = !uiConfig.showsPhotoLibraryButton
        photoButton.addTarget(self, action: #selector(handlePhoto), for: .touchUpInside)
        addSubview(photoButton)

        let bothButtonsVisible = uiConfig.showsTorchButton && uiConfig.showsPhotoLibraryButton
        let torchCenterX = bothButtonsVisible
            ? NSLayoutConstraint(item: torchButton, attribute: .centerX, relatedBy: .equal, toItem: self, attribute: .centerX, multiplier: 0.5, constant: 0)
            : torchButton.centerXAnchor.constraint(equalTo: centerXAnchor)
        let photoCenterX = bothButtonsVisible
            ? NSLayoutConstraint(item: photoButton, attribute: .centerX, relatedBy: .equal, toItem: self, attribute: .centerX, multiplier: 1.5, constant: 0)
            : photoButton.centerXAnchor.constraint(equalTo: centerXAnchor)

        NSLayoutConstraint.activate([
            torchCenterX,
            torchButton.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -42),
            torchButton.widthAnchor.constraint(equalToConstant: 56),
            torchButton.heightAnchor.constraint(equalToConstant: 56),

            torchHintLabel.centerXAnchor.constraint(equalTo: torchButton.centerXAnchor),
            torchHintLabel.topAnchor.constraint(equalTo: torchButton.bottomAnchor, constant: 6),

            tipsLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            tipsLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            tipsLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24),
            tipsLabel.bottomAnchor.constraint(equalTo: torchButton.topAnchor, constant: -44),

            photoCenterX,
            photoButton.centerYAnchor.constraint(equalTo: torchButton.centerYAnchor),
            photoButton.widthAnchor.constraint(equalToConstant: 56),
            photoButton.heightAnchor.constraint(equalToConstant: 56),
        ])
    }

    private func configureRoundButton(_ button: UIButton, systemName: String) {
        let config = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        button.setImage(UIImage(systemName: systemName, withConfiguration: config), for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.24)
        button.layer.cornerRadius = 28
        button.translatesAutoresizingMaskIntoConstraints = false
    }

    @objc private func handleClose() {
        onClose?()
    }

    @objc private func handleTorch() {
        onToggleTorch?()
    }

    @objc private func handlePhoto() {
        onPickPhoto?()
    }
}
