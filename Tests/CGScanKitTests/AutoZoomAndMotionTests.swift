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

    func testAutoZoomPrimaryFocusPointSelectsSmallestUndecodedTarget() {
        let decoded = AutoZoomTarget(rect: CGRect(x: 10, y: 10, width: 20, height: 20), isDecoded: true)
        let largerUndecoded = AutoZoomTarget(rect: CGRect(x: 100, y: 100, width: 80, height: 80), isDecoded: false)
        let smallestUndecoded = AutoZoomTarget(rect: CGRect(x: 200, y: 300, width: 40, height: 40), isDecoded: false)

        let focusPoint = AutoZoomController.primaryFocusPoint(for: [decoded, largerUndecoded, smallestUndecoded])
        XCTAssertEqual(focusPoint?.x ?? -1, 220, accuracy: 1e-4)
        XCTAssertEqual(focusPoint?.y ?? -1, 320, accuracy: 1e-4)

        // All decoded -> no focus point override
        XCTAssertNil(AutoZoomController.primaryFocusPoint(for: [decoded]))
    }
}
