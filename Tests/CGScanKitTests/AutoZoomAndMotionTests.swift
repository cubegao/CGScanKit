//
//  AutoZoomAndMotionTests.swift
//  CGScanKitTests
//

import AVFoundation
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

    func testMotionMonitorStaysStableUnderMildHandTremorAt4xZoom() {
        let monitor = DeviceMotionStabilityMonitor()
        monitor.setRunningForTesting(true)
        // Update zoom factor to 4.0x
        XCTAssertTrue(monitor.shouldAllowDecode(zoomFactor: 4.0, now: 1.0))

        // Mild tremor (1.0 rad/s) at 4x zoom (weight 1.25 -> effective 1.25 < 1.45) should NOT block decode
        monitor.processSample(rotationMag: 1.0, accelMag: 0.15, now: 1.02)
        XCTAssertTrue(monitor.shouldAllowDecode(zoomFactor: 4.0, now: 1.03))
    }

    func testHasInSafeUndecodedCandidateIgnoresBottomOutOfSafeDistractor() {
        let viewSize = CGSize(width: 400, height: 800)
        let imageSize = CGSize(width: 400, height: 800)
        let bottomOutOfSafe = CGScanCode(text: nil,
                                         symbology: .qr,
                                         isDecoded: false,
                                         normalizedRect: CGRect(x: 0.45, y: 0.85, width: 0.08, height: 0.08),
                                         pixelRect: CGRect(x: 180, y: 680, width: 32, height: 32),
                                         cornerPoints: [],
                                         imageSize: imageSize)
        XCTAssertFalse(CGScanSession.hasInSafeUndecodedCandidate(codes: [bottomOutOfSafe], viewSize: viewSize))

        let centerInSafe = CGScanCode(text: nil,
                                      symbology: .qr,
                                      isDecoded: false,
                                      normalizedRect: CGRect(x: 0.45, y: 0.45, width: 0.08, height: 0.08),
                                      pixelRect: CGRect(x: 180, y: 360, width: 32, height: 32),
                                      cornerPoints: [],
                                      imageSize: imageSize)
        XCTAssertTrue(CGScanSession.hasInSafeUndecodedCandidate(codes: [bottomOutOfSafe, centerInSafe], viewSize: viewSize))
    }

    func testDefaultOptionsUseAutoMacroDualWideAndPreserveLensPreferenceCompatibility() {
        let options = CGScanOptions.defaultOptions()
        XCTAssertEqual(options.lensPreference, .autoMacroDualWide)
        XCTAssertEqual(CGScanCameraLensPreference.wideAngle.rawValue, 0)
        XCTAssertEqual(CGScanCameraLensPreference.autoTripleOrDualWide.rawValue, 1)
        XCTAssertEqual(CGScanCameraLensPreference.autoMacroDualWide.rawValue, 2)

        options.lensPreference = .wideAngle
        let copiedWide = options.copy() as? CGScanOptions
        XCTAssertEqual(copiedWide?.lensPreference, .wideAngle)

        options.lensPreference = .autoTripleOrDualWide
        let copiedTriple = options.copy() as? CGScanOptions
        XCTAssertEqual(copiedTriple?.lensPreference, .autoTripleOrDualWide)
    }

    func testResolveBaseZoomFactorForDualWideAndWideAngleDevices() {
        XCTAssertEqual(
            CameraSessionManager.resolveBaseZoomFactor(
                deviceType: .builtInDualWideCamera,
                switchOverZoomFactors: [NSNumber(value: 2.0)]
            ),
            2.0,
            accuracy: 1e-4
        )
        XCTAssertEqual(
            CameraSessionManager.resolveBaseZoomFactor(
                deviceType: .builtInTripleCamera,
                switchOverZoomFactors: [NSNumber(value: 2.0), NSNumber(value: 6.0)]
            ),
            2.0,
            accuracy: 1e-4
        )
        XCTAssertEqual(
            CameraSessionManager.resolveBaseZoomFactor(
                deviceType: .builtInDualWideCamera,
                switchOverZoomFactors: []
            ),
            1.0,
            accuracy: 1e-4
        )
        XCTAssertEqual(
            CameraSessionManager.resolveBaseZoomFactor(
                deviceType: .builtInWideAngleCamera,
                switchOverZoomFactors: [NSNumber(value: 2.0)]
            ),
            1.0,
            accuracy: 1e-4
        )
    }
}
