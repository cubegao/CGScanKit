//
//  CGScanSession.swift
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
import CoreImage
import QuartzCore
import UIKit

internal protocol CGScanSessionDelegate: AnyObject {
    func scanSession(_ session: CGScanSession, didDetectSingleCode code: CGScanCode)
    func scanSession(_ session: CGScanSession, didDetectMultipleCodes codes: [CGScanCode], frozenImage: UIImage?)
    func scanSession(_ session: CGScanSession, didDetectContinuousCodes codes: [CGScanCode], elapsedMs: Double)
    func scanSession(_ session: CGScanSession, didUpdateRealtimeCodes codes: [CGScanCode])
    func scanSession(_ session: CGScanSession, didChangeZoomFactor factor: CGFloat, isUserInitiated: Bool)
    func scanSession(_ session: CGScanSession, didChangeLowLightState isLowLight: Bool)
    func scanSession(_ session: CGScanSession, didFailWithError error: Error)
}

internal final class CGScanSession: NSObject {

    weak var delegate: CGScanSessionDelegate?
    let previewLayer: AVCaptureVideoPreviewLayer

    var onSingleCodeWithFrozenFrame: ((CGScanCode, UIImage?) -> Void)?

    private let options: CGScanOptions
    private let camera: CameraSessionManager
    internal let engine = ScanEngine()
    private let zoomController: AutoZoomController
    private let motionMonitor = DeviceMotionStabilityMonitor()
    private let aggregator: CGScanAggregatorBridge
    private let continuousDeduplicator: ContinuousScanDeduplicator
    private let lumaAnalyzer = CGScanLumaBridge()
    private var ciContext: CIContext { engine.ciContext }

    private let freezeQueue = DispatchQueue(label: "com.cgscankit.session.freeze", qos: .userInitiated)

    private struct FrameSnapshot {
        let pixelBuffer: CVPixelBuffer
        let codes: [CGScanCode]
        let time: CFTimeInterval
    }

    private let stateLock = UnfairLock()
    private var isProcessingFrame = false
    private var runGeneration: UInt64 = 0
    private var lastFrame: CVPixelBuffer?
    private var lastDecodedFrame: CVPixelBuffer?
    private var bestSingleFrame: FrameSnapshot?
    private var bestMultiFrame: FrameSnapshot?
    private var lastEmptyPublishTime: CFTimeInterval = 0
    private var paused = false

    private var latestCodeByKey: [String: CGScanCode] = [:]
    private var decisionWorkItem: DispatchWorkItem?
    private var isSessionSettled = false
    private var pendingPostZoomFocusCheck = false
    private var postZoomUndecodedFrames = 0

    private let publishInterval: CFTimeInterval = 0.08

    var isRunning: Bool { camera.isRunning }
    var isTorchAvailable: Bool { camera.isTorchAvailable }
    var isTorchOn: Bool { camera.isTorchOn }
    var currentZoomFactor: CGFloat { zoomController.currentRelativeZoomFactor }

    init(options: CGScanOptions? = nil) {
        let copied = (options?.copy() as? CGScanOptions) ?? .defaultOptions()
        self.options = copied
        self.camera = CameraSessionManager(lensPreference: copied.lensPreference)
        self.previewLayer = AVCaptureVideoPreviewLayer(session: camera.session)
        self.zoomController = AutoZoomController(queue: camera.sessionQueue,
                                                 enabled: copied.enableAutoZoom)
        self.aggregator = CGScanAggregatorBridge(multiCodeEnabled: copied.enableMultiCodeSelection)
        self.continuousDeduplicator = ContinuousScanDeduplicator(interval: copied.continuousDeduplicationInterval)
        super.init()

        previewLayer.videoGravity = .resizeAspectFill
        if #available(iOS 17.0, *) {
            if let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        } else {
            previewLayer.connection?.videoOrientation = .portrait
        }

        camera.delegate = self
        zoomController.onZoomChanged = { [weak self] factor, isUserInitiated in
            DispatchQueue.main.async {
                guard let self else { return }
                self.delegate?.scanSession(self, didChangeZoomFactor: factor, isUserInitiated: isUserInitiated)
            }
        }
        zoomController.onAutoZoomWillStart = { [weak self] _ in
            guard let self else { return }
            self.pendingPostZoomFocusCheck = true
            self.postZoomUndecodedFrames = 0
        }
        motionMonitor.onBecameUnstable = { [weak self] in
            self?.handleDeviceShakeStarted()
        }
    }

    func start() {
        resetRuntimeState()
        if options.shouldRunQREngine {
            engine.prewarm()
        }

        camera.configure { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                self.zoomController.attach(device: self.camera.device,
                                           baseZoomFactor: self.camera.baseZoomFactor)
                self.camera.start()
                self.zoomController.setSessionRunning(true)
                self.motionMonitor.start()
            case .failure(let error):
                DispatchQueue.main.async {
                    self.delegate?.scanSession(self, didFailWithError: error)
                }
            }
        }
    }

    func stop() {
        stateLock.withLock {
            paused = true
        }
        DispatchQueue.main.async { [weak self] in
            self?.decisionWorkItem?.cancel()
            self?.decisionWorkItem = nil
        }
        motionMonitor.stop()
        zoomController.setSessionRunning(false)
        camera.stop()
    }

    func resume() {
        resetRuntimeState(clearOverlay: true)
        camera.start()
        zoomController.setSessionRunning(true)
        zoomController.reset(animated: false)
        camera.resetFocusAndExposure()
        motionMonitor.start()
    }

    func resumeFromMultiCodeCancel() {
        resetRuntimeState(clearOverlay: true)
        camera.start()
        zoomController.setSessionRunning(true)
        motionMonitor.start()
    }

    func setTorchEnabled(_ enabled: Bool) {
        camera.setTorch(enabled)
    }

    @discardableResult
    func toggleTorch() -> Bool {
        camera.toggleTorch()
    }

    func focus(atPreviewPoint point: CGPoint) {
        let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: point)
        camera.focus(at: devicePoint)
    }

    func resetZoom(animated: Bool = true) {
        zoomController.reset(animated: animated)
    }

    func beginPinchZoom() {
        zoomController.beginPinch()
    }

    func updatePinchZoom(scale: CGFloat) {
        zoomController.updatePinch(scale: scale)
    }

    func endPinchZoom() {
        zoomController.endPinch()
    }

    func toggleDoubleTapZoom() {
        zoomController.toggleDoubleTapZoom()
    }

    func setZoomFactor(_ relativeFactor: CGFloat, animated: Bool) {
        zoomController.setZoomFactor(relativeFactor, animated: animated)
    }

    func viewRect(for code: CGScanCode) -> CGRect {
        CoordinateMapper.aspectFillRect(normalizedRect: code.normalizedRect,
                                        imageSize: code.imageSize,
                                        viewSize: previewLayer.bounds.size)
    }

    func viewCorners(for code: CGScanCode) -> [CGPoint] {
        let viewSize = previewLayer.bounds.size
        return code.cornerPoints.map { value in
            CoordinateMapper.aspectFillPoint(pixelPoint: value.cgPointValue,
                                             imageSize: code.imageSize,
                                             viewSize: viewSize)
        }
    }

    private func resetRuntimeState(clearOverlay: Bool = false) {
        let now = CACurrentMediaTime()
        stateLock.withLock {
            paused = false
            runGeneration &+= 1
            bestSingleFrame = nil
            bestMultiFrame = nil
            lastDecodedFrame = nil
            lastEmptyPublishTime = 0
            lumaAnalyzer.reset(at: now)
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.resetAggregationState()
            if clearOverlay {
                self.delegate?.scanSession(self, didUpdateRealtimeCodes: [])
            }
        }
    }

    private func resetAggregationState() {
        isSessionSettled = false
        pendingPostZoomFocusCheck = false
        postZoomUndecodedFrames = 0
        latestCodeByKey.removeAll()
        decisionWorkItem?.cancel()
        decisionWorkItem = nil
        aggregator.reset()
        continuousDeduplicator.reset()
    }

    private func handleDeviceShakeStarted() {
        stateLock.withLock {
            guard !paused else { return }
            runGeneration &+= 1
            bestSingleFrame = nil
            bestMultiFrame = nil
            lastDecodedFrame = nil
        }
    }

    private func processFrame(_ pixelBuffer: CVPixelBuffer) {
        let frameGeneration: UInt64? = stateLock.withLock {
            if paused || isProcessingFrame { return nil }
            isProcessingFrame = true
            return runGeneration
        }
        guard let generation = frameGeneration else { return }

        let frameStart = CACurrentMediaTime()
        engine.detectFusedFrame(in: pixelBuffer, options: options, onEarlyQRCodes: { [weak self] earlyCodes in
            guard let self else { return }
            let isStillValid = self.stateLock.withLock {
                !self.paused && self.runGeneration == generation
            }
            guard isStillValid else { return }
            self.triggerEarlyAutoZoom(for: earlyCodes)
        }) { [weak self] fusedCodes in
            guard let self else { return }

            let decoded = fusedCodes.filter(\.isDecoded)
            let now = CACurrentMediaTime()
            let elapsedMs = max(0, (now - frameStart) * 1000.0)

            let shouldPublish: Bool = self.stateLock.withLock {
                self.isProcessingFrame = false
                guard !self.paused, self.runGeneration == generation else { return false }

                if !decoded.isEmpty {
                    self.lastDecodedFrame = pixelBuffer
                    self.bestSingleFrame = FrameSnapshot(pixelBuffer: pixelBuffer, codes: decoded, time: now)
                }
                if decoded.count >= 2 {
                    let prevCount = self.bestMultiFrame?.codes.count ?? 0
                    if decoded.count >= prevCount {
                        self.bestMultiFrame = FrameSnapshot(pixelBuffer: pixelBuffer, codes: decoded, time: now)
                    }
                }

                if fusedCodes.isEmpty {
                    guard now - self.lastEmptyPublishTime >= self.publishInterval else { return false }
                    self.lastEmptyPublishTime = now
                }
                return true
            }

            guard shouldPublish else { return }
            self.publish(fusedCodes, elapsedMs: elapsedMs)
        }
    }

    private func triggerEarlyAutoZoom(for codes: [CGScanCode]) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isSessionSettled else { return }
            let viewSize = self.previewLayer.bounds.size
            let zoomTargets = codes.compactMap { code -> AutoZoomTarget? in
                let rect = CoordinateMapper.aspectFillRect(normalizedRect: code.normalizedRect,
                                                           imageSize: code.imageSize,
                                                           viewSize: viewSize)
                guard !rect.isNull, rect.width > 0, rect.height > 0 else { return nil }
                return AutoZoomTarget(rect: rect, isDecoded: code.isDecoded)
            }
            self.zoomController.update(targets: zoomTargets, viewportSize: viewSize)
        }
    }

    private func publish(_ codes: [CGScanCode], elapsedMs: Double) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isSessionSettled else { return }
            let viewSize = self.previewLayer.bounds.size
            self.delegate?.scanSession(self, didUpdateRealtimeCodes: codes)

            let zoomTargets = codes.compactMap { code -> AutoZoomTarget? in
                let rect = CoordinateMapper.aspectFillRect(normalizedRect: code.normalizedRect,
                                                           imageSize: code.imageSize,
                                                           viewSize: viewSize)
                guard !rect.isNull, rect.width > 0, rect.height > 0 else { return nil }
                return AutoZoomTarget(rect: rect, isDecoded: code.isDecoded)
            }
            self.zoomController.update(targets: zoomTargets, viewportSize: viewSize)
            self.maybeAssistPostZoomFocus(codes: codes, zoomTargets: zoomTargets, viewSize: viewSize)
            if self.options.enableContinuousScanning {
                let decoded = codes.filter(\.isDecoded)
                if !decoded.isEmpty {
                    let filtered = self.continuousDeduplicator.filter(decoded, now: CACurrentMediaTime())
                    if !filtered.isEmpty {
                        self.delegate?.scanSession(self, didDetectContinuousCodes: filtered, elapsedMs: elapsedMs)
                    }
                }
            } else {
                self.handleDetections(codes, viewSize: viewSize)
            }
        }
    }

    /// Assists focus only if auto-zoom has finished ramping and the code still fails to decode,
    /// avoiding unnecessary focus-hunting on scenes that are already sharp after digital zoom.
    private func maybeAssistPostZoomFocus(codes: [CGScanCode],
                                          zoomTargets: [AutoZoomTarget],
                                          viewSize: CGSize) {
        guard pendingPostZoomFocusCheck else { return }
        if codes.contains(where: \.isDecoded) {
            pendingPostZoomFocusCheck = false
            postZoomUndecodedFrames = 0
            return
        }
        guard !zoomController.isActivelyZooming else { return }
        guard zoomTargets.contains(where: { !$0.isDecoded }) else { return }

        postZoomUndecodedFrames += 1
        if postZoomUndecodedFrames >= 1 {
            pendingPostZoomFocusCheck = false
            postZoomUndecodedFrames = 0
            if let focusViewPoint = AutoZoomController.primaryFocusPoint(for: zoomTargets, viewportSize: viewSize) {
                let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: focusViewPoint)
                camera.focusContinuously(at: devicePoint)
            }
        }
    }

    private func handleDetections(_ codes: [CGScanCode], viewSize: CGSize) {
        let now = CACurrentMediaTime()
        var decodedCodes: [CGScanCode] = []
        var baseKeys: [String] = []
        var centerPoints: [NSValue] = []
        let hasUndecoded = Self.hasInSafeUndecodedCandidate(codes: codes, viewSize: viewSize)

        for code in codes where code.isDecoded {
            guard let baseKey = code.contentKey else { continue }
            decodedCodes.append(code)
            baseKeys.append(baseKey)
            centerPoints.append(NSValue(cgPoint: CGPoint(x: code.normalizedRect.midX, y: code.normalizedRect.midY)))
        }

        var clusterKeys: NSArray?
        let decision = aggregator.feedDecodedBaseKeys(baseKeys,
                                                      centerPoints: centerPoints,
                                                      hasUndecodedCandidates: hasUndecoded,
                                                      isZooming: zoomController.isActivelyZooming,
                                                      now: now,
                                                      outClusterKeys: &clusterKeys)
        if let resolvedKeys = clusterKeys as? [String], resolvedKeys.count == decodedCodes.count {
            for (index, key) in resolvedKeys.enumerated() {
                latestCodeByKey[key] = decodedCodes[index]
            }
        }
        apply(decision: decision, now: now)
    }

    private func apply(decision: CGScanAggDecision, now: CFTimeInterval) {
        switch decision.type {
        case .none:
            break
        case .reset:
            resetAggregationState()
        case .scheduleTimer:
            scheduleDecisionTimer(after: decision.nextDelay)
        case .confirmSingle:
            let keys = aggregator.settledKeys(at: now)
            if let firstKey = keys.first, let code = latestCodeByKey[firstKey] {
                triggerSingle(code)
            } else {
                resetAggregationState()
            }
        case .confirmMultiple:
            let keys = aggregator.settledKeys(at: now)
            let settled = ScanResultFusionEngine.consolidateFrozenCodes(keys.compactMap { latestCodeByKey[$0] })
            let hasSameFrameMulti = stateLock.withLock { bestMultiFrame != nil }
            if settled.count >= 2 {
                if !hasSameFrameMulti,
                   ScanResultFusionEngine.allShareSamePayload(settled),
                   let latest = settled.last {
                    triggerSingle(latest)
                } else {
                    triggerMultiple(settledCodes: settled)
                }
            } else if let only = settled.first {
                triggerSingle(only)
            } else {
                resetAggregationState()
            }
        @unknown default:
            break
        }
    }

    private func scheduleDecisionTimer(after delay: TimeInterval) {
        decisionWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.isSessionSettled else { return }
            self.decisionWorkItem = nil
            let now = CACurrentMediaTime()
            let decision = self.aggregator.onTimer(withIsZooming: self.zoomController.isActivelyZooming, now: now)
            self.apply(decision: decision, now: now)
        }
        decisionWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, delay), execute: item)
    }

    private func triggerSingle(_ code: CGScanCode) {
        guard !isSessionSettled else { return }
        isSessionSettled = true
        latestCodeByKey.removeAll()
        decisionWorkItem?.cancel()
        decisionWorkItem = nil
        aggregator.reset()

        let singleSnap: FrameSnapshot? = stateLock.withLock {
            paused = true
            let snap = bestSingleFrame
            bestSingleFrame = nil
            bestMultiFrame = nil
            lastDecodedFrame = nil
            return snap
        }

        motionMonitor.stop()
        zoomController.setSessionRunning(false)
        camera.stop()

        if let frameHandler = onSingleCodeWithFrozenFrame {
            // Avoid synchronous 1080p NV12 -> UIImage rendering on the hot path:
            // stopping the capture session freezes `previewLayer` immediately so the
            // confirmation dot can animate on this exact frame with zero delay.
            let matchedCode = singleSnap?.codes.first(where: { $0.contentKey == code.contentKey }) ?? code
            frameHandler(matchedCode, nil)
        } else {
            delegate?.scanSession(self, didDetectSingleCode: code)
        }
    }

    internal static func hasInSafeUndecodedCandidate(codes: [CGScanCode], viewSize: CGSize) -> Bool {
        let undecoded = codes.filter { !$0.isDecoded }
        guard !undecoded.isEmpty else { return false }

        if viewSize.width > 0, viewSize.height > 0 {
            let safeRect = CGRect(x: viewSize.width * 0.10,
                                  y: viewSize.height * 0.20,
                                  width: viewSize.width * 0.80,
                                  height: viewSize.height * 0.60)
            return undecoded.contains { code in
                let rect = CoordinateMapper.aspectFillRect(normalizedRect: code.normalizedRect,
                                                           imageSize: code.imageSize,
                                                           viewSize: viewSize)
                return !rect.isNull && rect.width > 0 && rect.height > 0 && safeRect.contains(rect)
            }
        }

        let normSafe = CGRect(x: 0.10, y: 0.20, width: 0.80, height: 0.60)
        return undecoded.contains { normSafe.contains($0.normalizedRect) }
    }

    private func triggerMultiple(settledCodes: [CGScanCode]) {
        guard !isSessionSettled else { return }
        isSessionSettled = true
        latestCodeByKey.removeAll()
        decisionWorkItem?.cancel()
        decisionWorkItem = nil
        aggregator.reset()

        let (latestBuffer, fallbackBuffer, bestSnapshot): (CVPixelBuffer?, CVPixelBuffer?, FrameSnapshot?) = stateLock.withLock {
            paused = true
            let latest = lastFrame
            let fallback = lastDecodedFrame
            let snapshot = bestMultiFrame
            lastDecodedFrame = nil
            bestSingleFrame = nil
            bestMultiFrame = nil
            return (latest, fallback, snapshot)
        }

        motionMonitor.stop()
        zoomController.setSessionRunning(false)
        camera.stop()

        let candidateBuffer = latestBuffer ?? fallbackBuffer
        let optionsSnapshot = options
        let freezeTime = CACurrentMediaTime()

        freezeQueue.async { [weak self] in
            guard let self else { return }

            var chosenBuffer = candidateBuffer
            var chosenCodes = settledCodes

            if let best = bestSnapshot,
               best.codes.count >= max(2, settledCodes.count),
               (freezeTime - best.time) <= 0.50 {
                chosenBuffer = best.pixelBuffer
                chosenCodes = best.codes
            } else if let buffer = candidateBuffer {
                let sameFrameCodes = self.engine.detectFusedFrameSync(in: buffer, options: optionsSnapshot).filter(\.isDecoded)

                if sameFrameCodes.count >= max(2, settledCodes.count) {
                    chosenBuffer = buffer
                    chosenCodes = sameFrameCodes
                } else if let best = bestSnapshot,
                          best.codes.count >= 2,
                          best.codes.count >= sameFrameCodes.count {
                    chosenBuffer = best.pixelBuffer
                    chosenCodes = best.codes
                } else if sameFrameCodes.count >= 2 {
                    chosenBuffer = buffer
                    chosenCodes = sameFrameCodes
                } else if !sameFrameCodes.isEmpty {
                    let exactKeys = Set(sameFrameCodes.compactMap(\.contentKey))
                    let extras = settledCodes.filter { settledCode in
                        guard let key = settledCode.contentKey else { return false }
                        return !exactKeys.contains(key)
                    }
                    chosenBuffer = buffer
                    chosenCodes = sameFrameCodes + extras
                }
            } else if let best = bestSnapshot, best.codes.count >= 2 {
                chosenBuffer = best.pixelBuffer
                chosenCodes = best.codes
            }

            chosenCodes = ScanResultFusionEngine.consolidateFrozenCodes(chosenCodes)
            if chosenCodes.count >= 2,
               bestSnapshot == nil,
               ScanResultFusionEngine.allShareSamePayload(chosenCodes),
               let latest = chosenCodes.last {
                chosenCodes = [latest]
            }

            let frozenImage = chosenBuffer.flatMap { PixelBufferAdapter.makeUIImage(from: $0, ciContext: self.ciContext) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isSessionSettled else { return }
                if chosenCodes.count == 1, let only = chosenCodes.first {
                    if let frameHandler = self.onSingleCodeWithFrozenFrame {
                        frameHandler(only, frozenImage)
                    } else {
                        self.delegate?.scanSession(self, didDetectSingleCode: only)
                    }
                } else {
                    self.delegate?.scanSession(self, didDetectMultipleCodes: chosenCodes, frozenImage: frozenImage)
                }
            }
        }
    }
}

extension CGScanSession: CameraSessionManagerDelegate {

    func cameraSession(_ manager: CameraSessionManager, didOutput pixelBuffer: CVPixelBuffer) {
        let now = CACurrentMediaTime()
        let lowLightChange: NSNumber? = stateLock.withLock {
            guard !paused else { return nil }
            lastFrame = pixelBuffer
            return lumaAnalyzer.processPixelBuffer(pixelBuffer, now: now)
        }

        let isPaused = stateLock.withLock { paused }
        guard !isPaused else { return }

        if let nextState = lowLightChange {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.delegate?.scanSession(self, didChangeLowLightState: nextState.boolValue)
            }
        }

        guard motionMonitor.shouldAllowDecode(zoomFactor: zoomController.currentRelativeZoomFactor) else { return }

        processFrame(pixelBuffer)
    }
}
