//
//  CustomCameraStreamViewController.swift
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

import AVFoundation
import CGScanKit
import UIKit

/// Demonstrates Mode 3: Direct engine integration where the host owns `AVCaptureSession` (no overlay UI)
/// and uses `CGScanResult.recommendedZoomScale` on its own `sessionQueue` to zoom smoothly.
final class CustomCameraStreamViewController: UIViewController {

    var onDetected: ((CGScanResult) -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.cgscankit.demo.stream.session")
    private let videoQueue = DispatchQueue(label: "com.cgscankit.demo.stream.video", qos: .userInitiated)
    private var captureDevice: AVCaptureDevice?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var hasDelivered = false

    private let closeButton = UIButton(type: .system)

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupPreviewAndBackButton()
        configureAndStartCamera()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        sessionQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    private func setupPreviewAndBackButton() {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer

        let closeConfig = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        closeButton.setImage(UIImage(systemName: "chevron.backward", withConfiguration: closeConfig), for: .normal)
        closeButton.tintColor = .white
        closeButton.backgroundColor = .clear
        closeButton.addTarget(self, action: #selector(handleClose), for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(closeButton)

        NSLayoutConstraint.activate([
            closeButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            closeButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 2),
            closeButton.widthAnchor.constraint(equalToConstant: 44),
            closeButton.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    private func configureAndStartCamera() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            if self.session.canSetSessionPreset(.hd1920x1080) {
                self.session.sessionPreset = .hd1920x1080
            }
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(input) else {
                self.session.commitConfiguration()
                return
            }
            self.captureDevice = device
            self.session.addInput(input)

            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            ]
            output.setSampleBufferDelegate(self, queue: self.videoQueue)
            if self.session.canAddOutput(output) {
                self.session.addOutput(output)
            }
            if let conn = output.connection(with: .video) {
                if #available(iOS 17.0, *) {
                    if conn.isVideoRotationAngleSupported(90) { conn.videoRotationAngle = 90 }
                } else {
                    conn.videoOrientation = .portrait
                }
            }
            self.session.commitConfiguration()
            self.session.startRunning()
        }
    }

    @objc private func handleClose() {
        if let nav = navigationController {
            nav.popViewController(animated: true)
        } else {
            dismiss(animated: true)
        }
    }
}

extension CustomCameraStreamViewController: AVCaptureVideoDataOutputSampleBufferDelegate {

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        CGScanner.shared.decode(sampleBuffer: sampleBuffer) { [weak self] result, _ in
            guard let self, !self.hasDelivered, let result else { return }

            if result.firstText != nil {
                self.hasDelivered = true
                self.sessionQueue.async { [session = self.session] in
                    if session.isRunning { session.stopRunning() }
                }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                self.handleClose()
                self.onDetected?(result)
                return
            }

            if result.recommendedZoomScale > 1.05 {
                let scale = result.recommendedZoomScale
                self.sessionQueue.async { [weak self] in
                    guard let device = self?.captureDevice, !device.isRampingVideoZoom else { return }
                    let target = min(device.videoZoomFactor * scale, min(device.activeFormat.videoMaxZoomFactor, 4.0))
                    guard target > device.videoZoomFactor + 0.05 else { return }
                    do {
                        try device.lockForConfiguration()
                        device.ramp(toVideoZoomFactor: target, withRate: 6.0)
                        device.unlockForConfiguration()
                    } catch {
                    }
                }
            }
        }
    }
}
