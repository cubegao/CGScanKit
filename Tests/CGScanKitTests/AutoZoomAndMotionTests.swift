//
//  AutoZoomAndMotionTests.swift
//  CGScanKitTests
//

import CoreGraphics
import Foundation
import XCTest
@testable import CGScanKit

final class AutoZoomAndMotionTests: XCTestCase {

    func testMotionMonitorAllowsGentleAimingAndBlocksSevereShake() {
        let monitor = DeviceMotionStabilityMonitor()
        monitor.setRunningForTesting(true)

        var unstableCallbackCount = 0
        monitor.onBecameUnstable = {
            unstableCallbackCount += 1
        }

        // Gentle hand raise / aiming should stay stable and allow decode
        monitor.processSample(rotationMag: 1.10, accelMag: 0.25, now: 10.0)
        XCTAssertTrue(monitor.shouldAllowDecode(zoomFactor: 1.0, now: 10.01))
        XCTAssertEqual(unstableCallbackCount, 0)

        // Rapid shake crosses threshold and blocks decode
        monitor.processSample(rotationMag: 1.80, accelMag: 0.15, now: 10.10)
        XCTAssertEqual(unstableCallbackCount, 1)
        XCTAssertFalse(monitor.shouldAllowDecode(zoomFactor: 1.0, now: 10.15))

        // During continuous moderate motion, fallback frame is allowed after grace (0.25s) every 0.14s
        monitor.processSample(rotationMag: 1.20, accelMag: 0.15, now: 10.36)
        XCTAssertTrue(monitor.shouldAllowDecode(zoomFactor: 1.0, now: 10.36))
        XCTAssertFalse(monitor.shouldAllowDecode(zoomFactor: 1.0, now: 10.42))
        XCTAssertTrue(monitor.shouldAllowDecode(zoomFactor: 1.0, now: 10.51))

        // Settling down recovers quickly after 0.06s
        monitor.processSample(rotationMag: 0.20, accelMag: 0.05, now: 10.60)
        XCTAssertFalse(monitor.shouldAllowDecode(zoomFactor: 1.0, now: 10.63))
        XCTAssertTrue(monitor.shouldAllowDecode(zoomFactor: 1.0, now: 10.67))
    }

    func testAutoZoomPrimaryFocusPointPrefersInSafeCenterOverBottomDistractor() {
        let viewport = CGSize(width: 400, height: 800)
        let decoded = AutoZoomTarget(rect: CGRect(x: 190, y: 390, width: 20, height: 20), isDecoded: true)
        let centerUndecoded = AutoZoomTarget(rect: CGRect(x: 180, y: 380, width: 40, height: 40), isDecoded: false)
        // Smaller distractor located in bottom out-of-safe area (y > 640)
        let bottomDistractor = AutoZoomTarget(rect: CGRect(x: 190, y: 700, width: 24, height: 24), isDecoded: false)

        let focusPoint = AutoZoomController.primaryFocusPoint(
            for: [decoded, bottomDistractor, centerUndecoded],
            viewportSize: viewport
        )
        XCTAssertEqual(focusPoint?.x ?? -1, 200, accuracy: 1e-4)
        XCTAssertEqual(focusPoint?.y ?? -1, 400, accuracy: 1e-4)

        // All decoded -> no focus point override
        XCTAssertNil(AutoZoomController.primaryFocusPoint(for: [decoded], viewportSize: viewport))
    }
}
