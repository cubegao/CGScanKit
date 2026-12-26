//
//  DeviceMotionStabilityMonitor.swift
//  CGScanKit
//
//  Created by cubegao on 2026/12/12.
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

import CoreGraphics
import CoreMotion
import Foundation
import QuartzCore

internal final class DeviceMotionStabilityMonitor {

    private enum StabilityState {
        case stable
        case unstable
        case settling
    }

    private static let updateInterval: TimeInterval = 0.02

    internal static let enterUnstableRotationRate: Double = 1.45
    internal static let enterUnstableAcceleration: Double = 0.38
    internal static let beginSettleRotationRate: Double = 0.65
    internal static let beginSettleAcceleration: Double = 0.18
    internal static let abortSettleRotationRate: Double = 0.85
    internal static let abortSettleAcceleration: Double = 0.24
    internal static let settleHoldDuration: CFTimeInterval = 0.06

    internal static let continuousMotionGraceDuration: CFTimeInterval = 0.25
    internal static let fallbackDecodeInterval: CFTimeInterval = 0.14
    internal static let severeShakeRotationCutoff: Double = 2.8

    private static let zoomWeightSlope: Double = 0.10
    private static let maxZoomWeight: Double = 1.25

    private let motionManager = CMMotionManager()
    private let motionQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.cgscankit.motion.stability"
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInitiated
        return q
    }()

    private let stateLock = UnfairLock()
    private var isRunning = false
    private var state: StabilityState = .stable
    private var currentZoomFactor: CGFloat = 1.0
    private var latestRotationMag: Double = 0
    private var latestAccelMag: Double = 0
    private var unstableSince: CFTimeInterval = 0
    private var settlingSince: CFTimeInterval = 0
    private var lastFallbackDecodeTime: CFTimeInterval = 0

    var onBecameUnstable: (() -> Void)?

    deinit {
        stop()
    }

    func start() {
        guard motionManager.isDeviceMotionAvailable else { return }

        let shouldStart = stateLock.withLock { () -> Bool in
            state = .stable
            latestRotationMag = 0
            latestAccelMag = 0
            unstableSince = 0
            settlingSince = 0
            lastFallbackDecodeTime = 0
            if isRunning { return false }
            isRunning = true
            return true
        }
        guard shouldStart else { return }

        motionManager.deviceMotionUpdateInterval = Self.updateInterval
        motionManager.startDeviceMotionUpdates(to: motionQueue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.processSample(motion: motion)
        }
    }

    func stop() {
        let shouldStop = stateLock.withLock { () -> Bool in
            state = .stable
            latestRotationMag = 0
            latestAccelMag = 0
            unstableSince = 0
            settlingSince = 0
            lastFallbackDecodeTime = 0
            guard isRunning else { return false }
            isRunning = false
            return true
        }
        guard shouldStop else { return }
        motionManager.stopDeviceMotionUpdates()
    }

    func shouldAllowDecode(zoomFactor: CGFloat) -> Bool {
        guard motionManager.isDeviceMotionAvailable else { return true }
        return shouldAllowDecode(zoomFactor: zoomFactor, now: CACurrentMediaTime())
    }

    internal func shouldAllowDecode(zoomFactor: CGFloat, now: CFTimeInterval) -> Bool {
        return stateLock.withLock {
            currentZoomFactor = max(1.0, zoomFactor)
            guard isRunning else { return true }

            switch state {
            case .stable:
                return true

            case .settling:
                if settlingSince > 0, (now - settlingSince) >= Self.settleHoldDuration {
                    state = .stable
                    unstableSince = 0
                    settlingSince = 0
                    return true
                }
                return false

            case .unstable:
                let effectiveRot = latestRotationMag * Self.zoomWeight(for: currentZoomFactor)
                if unstableSince > 0,
                   (now - unstableSince) >= Self.continuousMotionGraceDuration,
                   effectiveRot < Self.severeShakeRotationCutoff,
                   (now - lastFallbackDecodeTime) >= Self.fallbackDecodeInterval {
                    lastFallbackDecodeTime = now
                    return true
                }
                return false
            }
        }
    }

    private func processSample(motion: CMDeviceMotion) {
        let r = motion.rotationRate
        let a = motion.userAcceleration
        let rotMag = sqrt(r.x * r.x + r.y * r.y + r.z * r.z)
        let accelMag = sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
        processSample(rotationMag: rotMag, accelMag: accelMag, now: CACurrentMediaTime())
    }

    internal func setRunningForTesting(_ running: Bool) {
        stateLock.withLock {
            isRunning = running
            state = .stable
            latestRotationMag = 0
            latestAccelMag = 0
            unstableSince = 0
            settlingSince = 0
            lastFallbackDecodeTime = 0
        }
    }

    internal func processSample(rotationMag rotMag: Double, accelMag: Double, now: CFTimeInterval) {
        let transitionedToUnstable: Bool = stateLock.withLock {
            guard isRunning else { return false }
            latestRotationMag = rotMag
            latestAccelMag = accelMag

            let effectiveRot = rotMag * Self.zoomWeight(for: currentZoomFactor)

            switch state {
            case .stable:
                if effectiveRot >= Self.enterUnstableRotationRate || accelMag >= Self.enterUnstableAcceleration {
                    state = .unstable
                    unstableSince = now
                    settlingSince = 0
                    lastFallbackDecodeTime = now
                    return true
                }
                return false

            case .unstable:
                if effectiveRot <= Self.beginSettleRotationRate && accelMag <= Self.beginSettleAcceleration {
                    state = .settling
                    settlingSince = now
                }
                return false

            case .settling:
                if effectiveRot > Self.abortSettleRotationRate || accelMag > Self.abortSettleAcceleration {
                    state = .unstable
                    settlingSince = 0
                } else if (now - settlingSince) >= Self.settleHoldDuration {
                    state = .stable
                    unstableSince = 0
                    settlingSince = 0
                }
                return false
            }
        }

        if transitionedToUnstable {
            onBecameUnstable?()
        }
    }

    private static func zoomWeight(for zoomFactor: CGFloat) -> Double {
        let extra = max(0.0, Double(zoomFactor) - 1.0)
        return min(1.0 + zoomWeightSlope * extra, maxZoomWeight)
    }
}
