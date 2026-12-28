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

    init(lensPreference: CGScanCameraLensPreference = .autoMacroDualWide) {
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
        let selectedDevice: AVCaptureDevice
        do {
            session.beginConfiguration()
            defer { session.commitConfiguration() }

            if session.canSetSessionPreset(.hd1920x1080) {
                session.sessionPreset = .hd1920x1080
            }

            guard let device = selectCaptureDevice() else {
                throw CGScanError.cameraUnavailable("No back video capture device available.")
            }
            selectedDevice = device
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
        }

        // Configure device properties after committing the session configuration so the session
        // preset does not overwrite focus, exposure, frame duration, or initial zoom settings.
        try selectedDevice.lockForConfiguration()
        defer { selectedDevice.unlockForConfiguration() }

        if selectedDevice.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.maxFrameRate >= 30 }) {
            let duration = CMTime(value: 1, timescale: 30)
            _ = CGScanPerformCatchingException {
                selectedDevice.activeVideoMinFrameDuration = duration
                selectedDevice.activeVideoMaxFrameDuration = duration
            }
        }

        if selectedDevice.activePrimaryConstituentDeviceSwitchingBehavior != .unsupported {
            _ = CGScanPerformCatchingException {
                selectedDevice.setPrimaryConstituentDeviceSwitchingBehavior(.auto, restrictedSwitchingBehaviorConditions: [])
            }
        }

        applyDefaultFocusAndExposureLocked(on: selectedDevice)

        let zoom = min(max(baseZoomFactor, selectedDevice.minAvailableVideoZoomFactor), selectedDevice.maxAvailableVideoZoomFactor)
        _ = CGScanPerformCatchingException {
            selectedDevice.videoZoomFactor = zoom
        }

        NotificationCenter.default.removeObserver(self, name: .AVCaptureDeviceSubjectAreaDidChange, object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleSubjectAreaDidChange(_:)),
                                               name: .AVCaptureDeviceSubjectAreaDidChange,
                                               object: selectedDevice)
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
        case .autoMacroDualWide:
            if let dualWide = AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back),
               Self.supportsAutoMacro(dualWide) {
                return dualWide
            }
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video)
        }
    }

    internal static func supportsAutoMacro(_ device: AVCaptureDevice) -> Bool {
        guard device.deviceType == .builtInDualWideCamera else { return false }
        guard let ultraWide = device.constituentDevices.first(where: { $0.deviceType == .builtInUltraWideCamera }) else {
            return false
        }
        return ultraWide.isFocusModeSupported(.continuousAutoFocus)
            || ultraWide.isFocusModeSupported(.autoFocus)
    }

    static func resolveBaseZoomFactor(for device: AVCaptureDevice) -> CGFloat {
        resolveBaseZoomFactor(deviceType: device.deviceType,
                              switchOverZoomFactors: device.virtualDeviceSwitchOverVideoZoomFactors)
    }

    internal static func resolveBaseZoomFactor(deviceType: AVCaptureDevice.DeviceType,
                                               switchOverZoomFactors: [NSNumber]) -> CGFloat {
        switch deviceType {
        case .builtInTripleCamera, .builtInDualWideCamera:
            if let switchOver = switchOverZoomFactors.first {
                let factor = CGFloat(truncating: switchOver)
                return factor >= 1.0 ? factor : 1.0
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

    /// Resets focus and exposure to centered continuous near-biased autofocus with smooth autofocus disabled.
    func resetFocusAndExposure() {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.device else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                self.applyDefaultFocusAndExposureLocked(on: device)
            } catch {
            }
        }
    }

    private func applyDefaultFocusAndExposureLocked(on device: AVCaptureDevice) {
        let center = CGPoint(x: 0.5, y: 0.5)
        _ = CGScanPerformCatchingException {
            device.isSubjectAreaChangeMonitoringEnabled = false
        }
        if device.isFocusPointOfInterestSupported {
            _ = CGScanPerformCatchingException {
                device.focusPointOfInterest = center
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
                device.isSmoothAutoFocusEnabled = false
            }
        }
        if device.isExposurePointOfInterestSupported {
            _ = CGScanPerformCatchingException {
                device.exposurePointOfInterest = center
            }
        }
        if device.isExposureModeSupported(.continuousAutoExposure) {
            _ = CGScanPerformCatchingException {
                device.exposureMode = .continuousAutoExposure
            }
        }
    }

    @objc private func handleSubjectAreaDidChange(_ notification: Notification) {
        resetFocusAndExposure()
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
