//
//  AutoZoomController.swift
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
import QuartzCore

internal struct AutoZoomTarget {
    let rect: CGRect
    let isDecoded: Bool
}

internal final class AutoZoomController {

    private static let doubleTapResetRelativeThreshold: CGFloat = 0.15
    private static let minContinuousPinchDelta: CGFloat = 0.002

    private let queue: DispatchQueue
    private let core: CGScanZoomBridge
    private let autoZoomEnabled: Bool
    private let maxManualZoomMultiplier: CGFloat
    private let doubleTapZoomMultiplier: CGFloat
    private let manualRampRate: Float

    private var pinchCurrentHardwareZoom: CGFloat = 1.0

    private let stateLock = UnfairLock()
    private weak var device: AVCaptureDevice?
    private var baseZoomFactor: CGFloat = 1.0
    private var minAvailableZoom: CGFloat = 1.0
    private var maxAvailableZoom: CGFloat = 1.0
    private var cachedDeviceZoom: CGFloat = 1.0
    private var isRunning = false
    private var isUserPinching = false
    private var isManualZoomActive = false
    private var pendingRampCount: Int = 0
    private var autoRampGeneration: UInt64 = 0
    private var pinchGeneration: UInt64 = 0
    private var lastPinchGestureScale: CGFloat = 1.0
    private var accumulatedPinchMultiplier: CGFloat = 1.0
    private var isPinchUpdateScheduled = false

    var onZoomChanged: ((CGFloat, Bool) -> Void)?
    /// Invoked on the caller thread right before an automatic zoom ramp starts,
    /// passing the viewport focus point (center of the primary undecoded candidate).
    var onAutoZoomWillStart: ((CGPoint) -> Void)?

    var isActivelyZooming: Bool {
        let (pinching, rampPending, dev) = stateLock.withLock {
            (isUserPinching, pendingRampCount > 0, device)
        }
        return pinching || rampPending || (dev?.isRampingVideoZoom ?? false)
    }

    var isManualOverrideActive: Bool {
        stateLock.withLock { isManualZoomActive }
    }

    var currentRelativeZoomFactor: CGFloat {
        let (base, cached, dev) = stateLock.withLock { (baseZoomFactor, cachedDeviceZoom, device) }
        let hardwareZoom = dev?.videoZoomFactor ?? cached
        return Self.relativeZoom(fromHardwareZoom: hardwareZoom, baseZoom: base)
    }

    init(queue: DispatchQueue,
         enabled: Bool = true,
         maxZoomMultiplier: CGFloat = CGScanZoomBridge.defaultMaxAutoZoomMultiplier(),
         maxManualZoomMultiplier: CGFloat = CGScanZoomBridge.defaultMaxManualZoomMultiplier(),
         doubleTapZoomMultiplier: CGFloat = CGScanZoomBridge.defaultDoubleTapZoomMultiplier()) {
        self.queue = queue
        self.autoZoomEnabled = enabled
        self.core = CGScanZoomBridge(enabled: enabled, maxZoomMultiplier: maxZoomMultiplier)
        self.maxManualZoomMultiplier = max(1.0, maxManualZoomMultiplier)
        self.doubleTapZoomMultiplier = max(1.0, doubleTapZoomMultiplier)
        self.manualRampRate = CGScanZoomBridge.defaultManualRampRate()
    }

    func attach(device: AVCaptureDevice?, baseZoomFactor: CGFloat) {
        queue.async { [weak self] in
            guard let self else { return }
            if let device {
                let now = CACurrentMediaTime()
                let safeBase = max(1.0, baseZoomFactor)
                let minZoom = device.minAvailableVideoZoomFactor
                let maxZoom = device.activeFormat.videoMaxZoomFactor
                let currentZoom = device.videoZoomFactor
                self.pinchCurrentHardwareZoom = currentZoom
                self.stateLock.withLock {
                    self.device = device
                    self.baseZoomFactor = safeBase
                    self.minAvailableZoom = minZoom
                    self.maxAvailableZoom = max(minZoom, maxZoom)
                    self.cachedDeviceZoom = currentZoom
                    self.isUserPinching = false
                    self.isManualZoomActive = false
                    self.autoRampGeneration &+= 1
                    self.pinchGeneration &+= 1
                    self.lastPinchGestureScale = 1.0
                    self.accumulatedPinchMultiplier = 1.0
                    self.isPinchUpdateScheduled = false
                    self.core.configureDevice(withBaseZoom: safeBase,
                                              minZoom: minZoom,
                                              maxZoom: maxZoom,
                                              now: now)
                }
            } else {
                self.stateLock.withLock {
                    self.device = nil
                    self.autoRampGeneration &+= 1
                }
            }
        }
    }

    func setSessionRunning(_ running: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            let now = CACurrentMediaTime()
            self.stateLock.withLock {
                self.isRunning = running
                if !running {
                    self.isUserPinching = false
                    self.autoRampGeneration &+= 1
                    self.pinchGeneration &+= 1
                    self.lastPinchGestureScale = 1.0
                    self.accumulatedPinchMultiplier = 1.0
                    self.isPinchUpdateScheduled = false
                }
                self.core.setRunning(running, now: now)
            }
        }
    }

    func update(targets: [AutoZoomTarget], viewportSize: CGSize) {
        guard autoZoomEnabled, !targets.isEmpty else { return }
        let (device, canEvaluate): (AVCaptureDevice?, Bool) = stateLock.withLock {
            (self.device, self.isRunning && !self.isUserPinching && !self.isManualZoomActive)
        }
        guard let device, canEvaluate else { return }

        let currentZoom = device.videoZoomFactor
        let hardwareRamping = device.isRampingVideoZoom
        let rects = targets.map { NSValue(cgRect: $0.rect) }
        let flags = targets.map { NSNumber(value: $0.isDecoded) }
        let now = CACurrentMediaTime()

        let (cmd, rampGen): (CGScanZoomCommand?, UInt64) = stateLock.withLock {
            guard self.isRunning, !self.isUserPinching, !self.isManualZoomActive else {
                return (nil, 0)
            }
            let isRamping = hardwareRamping || self.pendingRampCount > 0
            let command = self.core.update(withRects: rects,
                                           decodedFlags: flags,
                                           viewportSize: viewportSize,
                                           currentZoom: currentZoom,
                                           isRamping: isRamping,
                                           now: now)
            switch command.action {
            case .rampTo:
                self.autoRampGeneration &+= 1
                self.pendingRampCount += 1
                return (command, self.autoRampGeneration)
            case .cancelRamp:
                self.autoRampGeneration &+= 1
                return (command, self.autoRampGeneration)
            case .none, .setImmediate:
                return (command, self.autoRampGeneration)
            @unknown default:
                return (nil, 0)
            }
        }

        guard let cmd else { return }
        switch cmd.action {
        case .none:
            break
        case .rampTo:
            if let focusPoint = Self.primaryFocusPoint(for: targets, viewportSize: viewportSize) {
                onAutoZoomWillStart?(focusPoint)
            }
            queue.async { [weak self] in
                guard let self else { return }
                defer {
                    self.stateLock.withLock {
                        self.pendingRampCount = max(0, self.pendingRampCount - 1)
                    }
                }
                let activeDevice: AVCaptureDevice? = self.stateLock.withLock {
                    guard self.isRunning,
                          !self.isUserPinching,
                          !self.isManualZoomActive,
                          self.autoRampGeneration == rampGen else { return nil }
                    return self.device
                }
                guard let activeDevice else { return }
                self.ramp(activeDevice, to: cmd.targetZoom, rate: cmd.rampRate, isUserInitiated: false)
            }
        case .cancelRamp:
            queue.async { [weak self] in
                guard let self else { return }
                guard let activeDevice = self.stateLock.withLock({ self.device }) else { return }
                self.cancelRamp(activeDevice)
            }
        case .setImmediate:
            queue.async { [weak self] in
                guard let self else { return }
                let activeDevice: AVCaptureDevice? = self.stateLock.withLock {
                    guard self.isRunning,
                          !self.isUserPinching,
                          !self.isManualZoomActive,
                          self.autoRampGeneration == rampGen else { return nil }
                    return self.device
                }
                guard let activeDevice else { return }
                self.setZoom(activeDevice, to: cmd.targetZoom, isUserInitiated: false)
            }
        @unknown default:
            break
        }
    }

    func reset(animated: Bool = true) {
        queue.async { [weak self] in
            guard let self else { return }
            let now = CACurrentMediaTime()
            let (device, cmd): (AVCaptureDevice?, CGScanZoomCommand) = self.stateLock.withLock {
                self.isUserPinching = false
                self.isManualZoomActive = false
                self.autoRampGeneration &+= 1
                self.pinchGeneration &+= 1
                self.lastPinchGestureScale = 1.0
                self.accumulatedPinchMultiplier = 1.0
                self.isPinchUpdateScheduled = false
                let command = self.core.reset(animated: animated, now: now)
                return (self.device, command)
            }
            guard let device else { return }
            self.execute(cmd, on: device, isUserInitiated: false)
            self.pinchCurrentHardwareZoom = cmd.targetZoom
        }
    }

    func beginPinch() {
        let gen: UInt64 = stateLock.withLock {
            autoRampGeneration &+= 1
            pinchGeneration &+= 1
            isUserPinching = true
            isManualZoomActive = true
            lastPinchGestureScale = 1.0
            accumulatedPinchMultiplier = 1.0
            isPinchUpdateScheduled = false
            core.setManualOverride(true)
            return pinchGeneration
        }
        queue.async { [weak self] in
            guard let self else { return }
            guard let device = self.stateLock.withLock({ self.device }) else { return }
            self.cancelRamp(device)
            let stillCurrent = self.stateLock.withLock { self.pinchGeneration == gen }
            if stillCurrent {
                self.pinchCurrentHardwareZoom = device.videoZoomFactor
            }
        }
    }

    func updatePinch(scale: CGFloat) {
        guard scale.isFinite, scale > 0 else { return }
        let scheduledGen: UInt64? = stateLock.withLock {
            guard isUserPinching else { return nil }
            let prevScale = lastPinchGestureScale > 0 ? lastPinchGestureScale : 1.0
            let delta = scale / prevScale
            lastPinchGestureScale = scale
            if delta.isFinite, delta > 0 {
                accumulatedPinchMultiplier *= delta
            }
            guard !isPinchUpdateScheduled else { return nil }
            isPinchUpdateScheduled = true
            return pinchGeneration
        }
        guard let gen = scheduledGen else { return }

        queue.async { [weak self] in
            guard let self else { return }
            let (device, shouldApply, multiplier, base, minZoom, maxZoom): (AVCaptureDevice?, Bool, CGFloat, CGFloat, CGFloat, CGFloat) = self.stateLock.withLock {
                self.isPinchUpdateScheduled = false
                let active = self.isUserPinching && self.pinchGeneration == gen
                let m = self.accumulatedPinchMultiplier
                self.accumulatedPinchMultiplier = 1.0
                return (self.device, active, m, self.baseZoomFactor, self.minAvailableZoom, self.maxAvailableZoom)
            }
            guard let device, shouldApply, multiplier.isFinite, multiplier > 0 else { return }

            let desired = self.pinchCurrentHardwareZoom * multiplier
            let targetHardwareZoom = Self.clampHardwareZoom(desired,
                                                            baseZoom: base,
                                                            minAvailable: minZoom,
                                                            maxAvailable: maxZoom,
                                                            maxMultiplier: self.maxManualZoomMultiplier)
            self.pinchCurrentHardwareZoom = targetHardwareZoom
            if abs(device.videoZoomFactor - targetHardwareZoom) > Self.minContinuousPinchDelta {
                self.setZoom(device, to: targetHardwareZoom, isUserInitiated: true)
            }
        }
    }

    func endPinch() {
        let gen = stateLock.withLock { pinchGeneration }
        queue.async { [weak self] in
            guard let self else { return }
            self.stateLock.withLock {
                if self.pinchGeneration == gen {
                    self.isUserPinching = false
                    self.isPinchUpdateScheduled = false
                    self.accumulatedPinchMultiplier = 1.0
                    self.lastPinchGestureScale = 1.0
                }
            }
        }
    }

    func toggleDoubleTapZoom() {
        let counted: Bool = stateLock.withLock {
            autoRampGeneration &+= 1
            pinchGeneration &+= 1
            isUserPinching = false
            isPinchUpdateScheduled = false
            accumulatedPinchMultiplier = 1.0
            lastPinchGestureScale = 1.0
            isManualZoomActive = true
            core.setManualOverride(true)
            if device != nil {
                pendingRampCount += 1
                return true
            }
            return false
        }
        queue.async { [weak self] in
            guard let self else { return }
            defer {
                if counted {
                    self.stateLock.withLock {
                        self.pendingRampCount = max(0, self.pendingRampCount - 1)
                    }
                }
            }
            let (device, base, minZoom, maxZoom) = self.stateLock.withLock {
                (self.device, self.baseZoomFactor, self.minAvailableZoom, self.maxAvailableZoom)
            }
            guard let device else { return }
            let targetHardwareZoom = Self.doubleTapTargetHardwareZoom(currentHardwareZoom: device.videoZoomFactor,
                                                                      baseZoom: base,
                                                                      minAvailable: minZoom,
                                                                      maxAvailable: maxZoom,
                                                                      doubleTapMultiplier: self.doubleTapZoomMultiplier,
                                                                      maxManualMultiplier: self.maxManualZoomMultiplier)
            self.pinchCurrentHardwareZoom = targetHardwareZoom
            self.ramp(device, to: targetHardwareZoom, rate: self.manualRampRate, isUserInitiated: true)
        }
    }

    func setZoomFactor(_ relativeFactor: CGFloat, animated: Bool) {
        guard relativeFactor.isFinite, relativeFactor > 0 else { return }
        let counted: Bool = stateLock.withLock {
            autoRampGeneration &+= 1
            pinchGeneration &+= 1
            isUserPinching = false
            isPinchUpdateScheduled = false
            accumulatedPinchMultiplier = 1.0
            lastPinchGestureScale = 1.0
            isManualZoomActive = true
            core.setManualOverride(true)
            if animated, device != nil {
                pendingRampCount += 1
                return true
            }
            return false
        }
        queue.async { [weak self] in
            guard let self else { return }
            defer {
                if counted {
                    self.stateLock.withLock {
                        self.pendingRampCount = max(0, self.pendingRampCount - 1)
                    }
                }
            }
            let (device, base, minZoom, maxZoom) = self.stateLock.withLock {
                (self.device, self.baseZoomFactor, self.minAvailableZoom, self.maxAvailableZoom)
            }
            guard let device else { return }
            let targetHardwareZoom = Self.hardwareZoom(fromRelativeZoom: relativeFactor,
                                                       baseZoom: base,
                                                       minAvailable: minZoom,
                                                       maxAvailable: maxZoom,
                                                       maxMultiplier: self.maxManualZoomMultiplier)
            self.pinchCurrentHardwareZoom = targetHardwareZoom
            if animated {
                self.ramp(device, to: targetHardwareZoom, rate: self.manualRampRate, isUserInitiated: true)
            } else {
                self.setZoom(device, to: targetHardwareZoom, isUserInitiated: true)
            }
        }
    }

    internal static func primaryFocusPoint(for targets: [AutoZoomTarget],
                                           viewportSize: CGSize = .zero) -> CGPoint? {
        let undecoded = targets.filter {
            !$0.isDecoded && !$0.rect.isNull && $0.rect.width > 0 && $0.rect.height > 0
        }
        guard !undecoded.isEmpty else { return nil }

        if viewportSize.width > 0, viewportSize.height > 0 {
            let safeRect = CGRect(x: viewportSize.width * 0.10,
                                  y: viewportSize.height * 0.20,
                                  width: viewportSize.width * 0.80,
                                  height: viewportSize.height * 0.60)
            let inSafe = undecoded.filter { safeRect.contains($0.rect) }
            let pool = inSafe.isEmpty ? undecoded : inSafe
            let cx = viewportSize.width * 0.5
            let cy = viewportSize.height * 0.5
            if let closest = pool.min(by: { a, b in
                let adx = (a.rect.midX - cx) / viewportSize.width
                let ady = (a.rect.midY - cy) / viewportSize.height
                let bdx = (b.rect.midX - cx) / viewportSize.width
                let bdy = (b.rect.midY - cy) / viewportSize.height
                return (adx * adx + ady * ady) < (bdx * bdx + bdy * bdy)
            }) {
                return CGPoint(x: closest.rect.midX, y: closest.rect.midY)
            }
        }

        guard let primary = undecoded.min(by: {
            max($0.rect.width, $0.rect.height) < max($1.rect.width, $1.rect.height)
        }) else {
            return nil
        }
        return CGPoint(x: primary.rect.midX, y: primary.rect.midY)
    }

    internal static func clampHardwareZoom(_ desired: CGFloat,
                                           baseZoom: CGFloat,
                                           minAvailable: CGFloat,
                                           maxAvailable: CGFloat,
                                           maxMultiplier: CGFloat) -> CGFloat {
        let safeBase = max(1.0, baseZoom)
        let lower = max(minAvailable, min(safeBase, maxAvailable))
        let upper = max(lower, min(maxAvailable, safeBase * max(1.0, maxMultiplier)))
        return min(max(desired, lower), upper)
    }

    internal static func relativeZoom(fromHardwareZoom hardwareZoom: CGFloat, baseZoom: CGFloat) -> CGFloat {
        let safeBase = max(1.0, baseZoom)
        return max(1.0, hardwareZoom / safeBase)
    }

    internal static func hardwareZoom(fromRelativeZoom relativeZoom: CGFloat,
                                      baseZoom: CGFloat,
                                      minAvailable: CGFloat,
                                      maxAvailable: CGFloat,
                                      maxMultiplier: CGFloat) -> CGFloat {
        let desired = max(1.0, relativeZoom) * max(1.0, baseZoom)
        return clampHardwareZoom(desired,
                                 baseZoom: baseZoom,
                                 minAvailable: minAvailable,
                                 maxAvailable: maxAvailable,
                                 maxMultiplier: maxMultiplier)
    }

    internal static func doubleTapTargetHardwareZoom(currentHardwareZoom: CGFloat,
                                                     baseZoom: CGFloat,
                                                     minAvailable: CGFloat,
                                                     maxAvailable: CGFloat,
                                                     doubleTapMultiplier: CGFloat = 4.0,
                                                     maxManualMultiplier: CGFloat = 4.0) -> CGFloat {
        let safeBase = max(1.0, baseZoom)
        let isNearBase = currentHardwareZoom <= safeBase * (1.0 + doubleTapResetRelativeThreshold)
        let desired = isNearBase ? safeBase * max(1.0, doubleTapMultiplier) : safeBase
        return clampHardwareZoom(desired,
                                 baseZoom: safeBase,
                                 minAvailable: minAvailable,
                                 maxAvailable: maxAvailable,
                                 maxMultiplier: maxManualMultiplier)
    }

    private func execute(_ command: CGScanZoomCommand, on device: AVCaptureDevice, isUserInitiated: Bool) {
        switch command.action {
        case .none:
            break
        case .cancelRamp:
            cancelRamp(device)
        case .rampTo:
            ramp(device, to: command.targetZoom, rate: command.rampRate, isUserInitiated: isUserInitiated)
        case .setImmediate:
            setZoom(device, to: command.targetZoom, isUserInitiated: isUserInitiated)
        @unknown default:
            break
        }
    }

    private func cancelRamp(_ device: AVCaptureDevice) {
        guard device.isRampingVideoZoom else { return }
        do {
            try device.lockForConfiguration()
        } catch {
            return
        }
        defer { device.unlockForConfiguration() }

        _ = CGScanPerformCatchingException {
            if device.isRampingVideoZoom {
                device.cancelVideoZoomRamp()
            }
        }
    }

    private func ramp(_ device: AVCaptureDevice, to target: CGFloat, rate: Float, isUserInitiated: Bool) {
        guard abs(device.videoZoomFactor - target) > 0.02 else { return }
        do {
            try device.lockForConfiguration()
        } catch {
            return
        }
        defer { device.unlockForConfiguration() }

        let succeeded = CGScanPerformCatchingException {
            if device.isRampingVideoZoom {
                device.cancelVideoZoomRamp()
            }
            device.ramp(toVideoZoomFactor: target, withRate: rate)
        }
        if succeeded {
            let base = stateLock.withLock {
                cachedDeviceZoom = target
                return baseZoomFactor
            }
            onZoomChanged?(Self.relativeZoom(fromHardwareZoom: target, baseZoom: base), isUserInitiated)
        }
    }

    private func setZoom(_ device: AVCaptureDevice, to target: CGFloat, isUserInitiated: Bool) {
        guard abs(device.videoZoomFactor - target) > 0.001 || device.isRampingVideoZoom else { return }
        do {
            try device.lockForConfiguration()
        } catch {
            return
        }
        defer { device.unlockForConfiguration() }

        let succeeded = CGScanPerformCatchingException {
            if device.isRampingVideoZoom {
                device.cancelVideoZoomRamp()
            }
            device.videoZoomFactor = target
        }
        if succeeded {
            let base = stateLock.withLock {
                cachedDeviceZoom = target
                return baseZoomFactor
            }
            onZoomChanged?(Self.relativeZoom(fromHardwareZoom: target, baseZoom: base), isUserInitiated)
        }
    }
}
