//
//  CameraSessionManager.swift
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

import CGScanCore
import AVFoundation
import CoreMedia
import UIKit

internal protocol CameraSessionManagerDelegate: AnyObject {
    func cameraSession(_ manager: CameraSessionManager, didOutput pixelBuffer: CVPixelBuffer)
}

internal final class CameraSessionManager: NSObject {

    let session = AVCaptureSession()
    let sessionQueue = DispatchQueue(label: "com.cgscankit.camera.session")

    weak var delegate: CameraSessionManagerDelegate?

    private let videoOutputQueue = DispatchQueue(label: "com.cgscankit.camera.video", qos: .userInitiated)
    private let lensPreference: CGScanCameraLensPreference
    private var videoOutput: AVCaptureVideoDataOutput?
    private var isConfigured = false

    private(set) var device: AVCaptureDevice?
    private(set) var baseZoomFactor: CGFloat = 1.0
    private(set) var isRunning = false

    init(lensPreference: CGScanCameraLensPreference = .wideAngle) {
        self.lensPreference = lensPreference
        super.init()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func configure(completion: ((Result<Void, CGScanError>) -> Void)? = nil) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard !self.isConfigured else {
                completion?(.success(()))
                return
            }
            do {
                try self.configureLocked()
                self.isConfigured = true
                completion?(.success(()))
            } catch let error as CGScanError {
                completion?(.failure(error))
            } catch {
                completion?(.failure(.cameraUnavailable(error.localizedDescription)))
            }
        }
    }

    private func configureLocked() throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if session.canSetSessionPreset(.hd1920x1080) {
            session.sessionPreset = .hd1920x1080
        }

        guard let device = selectCaptureDevice() else {
            throw CGScanError.cameraUnavailable("No back video capture device available.")
        }
        self.device = device
        baseZoomFactor = Self.resolveBaseZoomFactor(for: device)

        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else {
            throw CGScanError.cameraUnavailable("Unable to add camera input to capture session.")
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        output.setSampleBufferDelegate(self, queue: videoOutputQueue)
        guard session.canAddOutput(output) else {
            throw CGScanError.cameraUnavailable("Unable to add video data output to capture session.")
        }
        session.addOutput(output)
        videoOutput = output

        if let connection = output.connection(with: .video) {
            if #available(iOS 17.0, *) {
                if connection.isVideoRotationAngleSupported(90) {
                    connection.videoRotationAngle = 90
                }
            } else {
                connection.videoOrientation = .portrait
            }
        }

        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }

        if device.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.maxFrameRate >= 30 }) {
            let duration = CMTime(value: 1, timescale: 30)
            _ = CGScanPerformCatchingException {
                device.activeVideoMinFrameDuration = duration
                device.activeVideoMaxFrameDuration = duration
            }
        }

        if device.isFocusModeSupported(.continuousAutoFocus) {
            _ = CGScanPerformCatchingException {
                device.focusMode = .continuousAutoFocus
            }
        }
        if device.isAutoFocusRangeRestrictionSupported {
            _ = CGScanPerformCatchingException {
                device.autoFocusRangeRestriction = .near
            }
        }
        if device.isSmoothAutoFocusSupported {
            _ = CGScanPerformCatchingException {
                device.isSmoothAutoFocusEnabled = true
            }
        }
        if device.isExposureModeSupported(.continuousAutoExposure) {
            _ = CGScanPerformCatchingException {
                device.exposureMode = .continuousAutoExposure
            }
        }

        let zoom = min(max(baseZoomFactor, device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
        _ = CGScanPerformCatchingException {
            device.isSubjectAreaChangeMonitoringEnabled = false
            device.videoZoomFactor = zoom
        }

        NotificationCenter.default.removeObserver(self, name: .AVCaptureDeviceSubjectAreaDidChange, object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleSubjectAreaDidChange(_:)),
                                               name: .AVCaptureDeviceSubjectAreaDidChange,
                                               object: device)
    }

    private func selectCaptureDevice() -> AVCaptureDevice? {
        switch lensPreference {
        case .wideAngle:
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video)
        case .autoTripleOrDualWide:
            return AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video)
        }
    }

    static func resolveBaseZoomFactor(for device: AVCaptureDevice) -> CGFloat {
        switch device.deviceType {
        case .builtInTripleCamera, .builtInDualWideCamera:
            if let switchOver = device.virtualDeviceSwitchOverVideoZoomFactors.first {
                return CGFloat(truncating: switchOver)
            }
            return 1.0
        default:
            return 1.0
        }
    }

    func start() {
        sessionQueue.async { [weak self] in
            guard let self, self.isConfigured, !self.session.isRunning else { return }
            self.session.startRunning()
            self.isRunning = true
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard self.session.isRunning else {
                self.isRunning = false
                return
            }
            self.session.stopRunning()
            self.isRunning = false
        }
    }

    var isTorchAvailable: Bool {
        device?.isTorchAvailable ?? false
    }

    var isTorchOn: Bool {
        device?.torchMode == .on
    }

    func setTorch(_ enabled: Bool) {
        sessionQueue.async { [weak self] in
            guard let device = self?.device,
                  device.hasTorch,
                  device.isTorchModeSupported(enabled ? .on : .off) else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                _ = CGScanPerformCatchingException {
                    device.torchMode = enabled ? .on : .off
                }
            } catch {
            }
        }
    }

    func toggleTorch() -> Bool {
        guard let device, device.hasTorch else { return false }
        let next = device.torchMode != .on
        setTorch(next)
        return next
    }

    func focus(at devicePoint: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let device = self?.device else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                _ = CGScanPerformCatchingException {
                    if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                        device.focusPointOfInterest = devicePoint
                        device.focusMode = .autoFocus
                    }
                    if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.autoExpose) {
                        device.exposurePointOfInterest = devicePoint
                        device.exposureMode = .autoExpose
                    }
                    device.isSubjectAreaChangeMonitoringEnabled = true
                }
            } catch {
            }
        }
    }

    /// Lightweight continuous focus guidance used when auto-zoom locks onto a distant candidate code.
    /// Keeps `.continuousAutoFocus` active and leaves exposure untouched to avoid darkening white QR backgrounds.
    func focusContinuously(at devicePoint: CGPoint) {
        let clamped = CGPoint(x: min(max(devicePoint.x, 0.05), 0.95),
                              y: min(max(devicePoint.y, 0.05), 0.95))
        sessionQueue.async { [weak self] in
            guard let device = self?.device, device.isFocusPointOfInterestSupported else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                _ = CGScanPerformCatchingException {
                    device.focusPointOfInterest = clamped
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    } else if device.isFocusModeSupported(.autoFocus) {
                        device.focusMode = .autoFocus
                    }
                    device.isSubjectAreaChangeMonitoringEnabled = true
                }
            } catch {
            }
        }
    }

    @objc private func handleSubjectAreaDidChange(_ notification: Notification) {
        sessionQueue.async { [weak self] in
            guard let device = self?.device else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                _ = CGScanPerformCatchingException {
                    device.isSubjectAreaChangeMonitoringEnabled = false
                    let center = CGPoint(x: 0.5, y: 0.5)
                    if device.isFocusPointOfInterestSupported {
                        device.focusPointOfInterest = center
                    }
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                    if device.isExposurePointOfInterestSupported {
                        device.exposurePointOfInterest = center
                    }
                    if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                }
            } catch {
            }
        }
    }
}

extension CameraSessionManager: AVCaptureVideoDataOutputSampleBufferDelegate {

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        delegate?.cameraSession(self, didOutput: pixelBuffer)
    }
}
