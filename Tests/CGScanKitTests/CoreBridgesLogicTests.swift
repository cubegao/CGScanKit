//
//  CoreBridgesLogicTests.swift
//  CGScanKitTests
//

import CGScanCore
import CoreGraphics
import CoreVideo
import Foundation
import XCTest
@testable import CGScanKit

final class CoreBridgesLogicTests: XCTestCase {

    // MARK: - Zoom Engine & Controller Helpers

    func testZoomRecommendedScaleTriggersOnlyForSmallUndecodedCode() {
        let smallUndecoded = NSValue(cgRect: CGRect(x: 0.45, y: 0.45, width: 0.08, height: 0.08))
        let scale = CGScanZoomBridge.recommendedZoomScale(forNormalizedRects: [smallUndecoded],
                                                          decodedFlags: [NSNumber(value: false)],
                                                          maxMultiplier: 4.0)
        XCTAssertGreaterThan(scale, 1.5)
        XCTAssertLessThanOrEqual(scale, 4.0)

        // Already decoded code should not trigger auto zoom.
        let decodedScale = CGScanZoomBridge.recommendedZoomScale(forNormalizedRects: [smallUndecoded],
                                                                 decodedFlags: [NSNumber(value: true)],
                                                                 maxMultiplier: 4.0)
        XCTAssertEqual(decodedScale, 1.0, accuracy: 1e-4)

        // Target already outside safe area (e.g. near left edge) should not zoom in.
        let edgeTarget = NSValue(cgRect: CGRect(x: 0.02, y: 0.45, width: 0.08, height: 0.08))
        let edgeScale = CGScanZoomBridge.recommendedZoomScale(forNormalizedRects: [edgeTarget],
                                                              decodedFlags: [NSNumber(value: false)],
                                                              maxMultiplier: 4.0)
        XCTAssertEqual(edgeScale, 1.0, accuracy: 1e-4)
    }

    func testZoomBridgeOneShotRampEdgeBrakeAndManualOverride() {
        let bridge = CGScanZoomBridge(enabled: true, maxZoomMultiplier: 4.0)
        bridge.configureDevice(withBaseZoom: 1.0, minZoom: 1.0, maxZoom: 10.0, now: 1.0)
        bridge.setRunning(true, now: 1.0)

        let viewport = CGSize(width: 400, height: 800)
        let smallCentered = NSValue(cgRect: CGRect(x: 185, y: 385, width: 30, height: 30))

        // First call should issue a rampTo command.
        let cmd1 = bridge.update(withRects: [smallCentered],
                                 decodedFlags: [NSNumber(value: false)],
                                 viewportSize: viewport,
                                 currentZoom: 1.0,
                                 isRamping: false,
                                 now: 2.0)
        XCTAssertEqual(cmd1.action, .rampTo)
        XCTAssertEqual(cmd1.rampRate, 12.0, accuracy: 1e-4)
        XCTAssertGreaterThan(cmd1.targetZoom, 1.5)
        XCTAssertLessThanOrEqual(cmd1.targetZoom, 4.0)

        // Cooldown (0.25s): blocked at +0.15s, allowed again at +0.26s
        let cooldownBlocked = bridge.update(withRects: [smallCentered],
                                            decodedFlags: [NSNumber(value: false)],
                                            viewportSize: viewport,
                                            currentZoom: 1.5,
                                            isRamping: false,
                                            now: 2.15)
        XCTAssertEqual(cooldownBlocked.action, .none)

        let afterCooldown = bridge.update(withRects: [smallCentered],
                                          decodedFlags: [NSNumber(value: false)],
                                          viewportSize: viewport,
                                          currentZoom: 1.5,
                                          isRamping: false,
                                          now: 2.26)
        XCTAssertEqual(afterCooldown.action, .rampTo)
        XCTAssertEqual(afterCooldown.rampRate, 12.0, accuracy: 1e-4)

        // While ramping, if target drifts to safe-area edge, should issue cancelRamp (edge brake).
        let nearEdge = NSValue(cgRect: CGRect(x: 10, y: 385, width: 30, height: 30))
        let brakeCmd = bridge.update(withRects: [nearEdge],
                                     decodedFlags: [NSNumber(value: false)],
                                     viewportSize: viewport,
                                     currentZoom: 1.8,
                                     isRamping: true,
                                     now: 2.30)
        XCTAssertEqual(brakeCmd.action, .cancelRamp)

        // Manual override disables automatic zoom until reset.
        bridge.setManualOverride(true)
        XCTAssertTrue(bridge.isManualOverride())
        let blockedCmd = bridge.update(withRects: [smallCentered],
                                       decodedFlags: [NSNumber(value: false)],
                                       viewportSize: viewport,
                                       currentZoom: 1.0,
                                       isRamping: false,
                                       now: 5.0)
        XCTAssertEqual(blockedCmd.action, .none)

        let resetCmd = bridge.reset(animated: false, now: 5.1)
        XCTAssertFalse(bridge.isManualOverride())
        XCTAssertEqual(resetCmd.action, .setImmediate)
        XCTAssertEqual(resetCmd.targetZoom, 1.0, accuracy: 1e-4)
    }

    func testAutoZoomControllerStaticZoomMath() {
        // Virtual triple camera with 2.0x base zoom (main wide angle)
        XCTAssertEqual(
            AutoZoomController.clampHardwareZoom(10.0, baseZoom: 2.0, minAvailable: 1.0, maxAvailable: 15.0, maxMultiplier: 4.0),
            8.0,
            accuracy: 1e-4
        )
        XCTAssertEqual(AutoZoomController.relativeZoom(fromHardwareZoom: 4.0, baseZoom: 2.0), 2.0, accuracy: 1e-4)
        XCTAssertEqual(
            AutoZoomController.doubleTapTargetHardwareZoom(currentHardwareZoom: 2.0, baseZoom: 2.0, minAvailable: 1.0, maxAvailable: 15.0, doubleTapMultiplier: 4.0, maxManualMultiplier: 4.0),
            8.0,
            accuracy: 1e-4
        )
        XCTAssertEqual(
            AutoZoomController.doubleTapTargetHardwareZoom(currentHardwareZoom: 6.0, baseZoom: 2.0, minAvailable: 1.0, maxAvailable: 15.0, doubleTapMultiplier: 4.0, maxManualMultiplier: 4.0),
            2.0,
            accuracy: 1e-4
        )
    }

    // MARK: - Aggregator Engine

    func testAggregatorSingleAndMultiCodeLifecycle() {
        // Multi-code disabled -> immediate single confirmation
        let singleAgg = CGScanAggregatorBridge(multiCodeEnabled: false)
        let d0 = singleAgg.feedDecodedKeys(["1|HELLO"], hasUndecodedCandidates: false, isZooming: false, now: 10.0)
        XCTAssertEqual(d0.type, .confirmSingle)
        XCTAssertEqual(singleAgg.settledKeys(at: 10.0), ["1|HELLO"])

        // Multi-code enabled -> quick timer for single, then confirms single on timer
        let multiAgg = CGScanAggregatorBridge(multiCodeEnabled: true)
        let d1 = multiAgg.feedDecodedKeys(["1|A"], hasUndecodedCandidates: false, isZooming: false, now: 20.0)
        XCTAssertEqual(d1.type, .scheduleTimer)
        XCTAssertGreaterThan(d1.nextDelay, 0)

        let d2 = multiAgg.onTimer(withIsZooming: false, now: 20.15)
        XCTAssertEqual(d2.type, .confirmSingle)

        // Two distinct codes -> settles and confirms multiple after quiet window
        multiAgg.reset()
        let m1 = multiAgg.feedDecodedKeys(["1|A", "1|B"], hasUndecodedCandidates: false, isZooming: false, now: 30.0)
        XCTAssertEqual(m1.type, .scheduleTimer)

        let m2 = multiAgg.onTimer(withIsZooming: false, now: 30.25)
        XCTAssertEqual(m2.type, .confirmMultiple)
        XCTAssertEqual(Set(multiAgg.settledKeys(at: 30.25)), Set(["1|A", "1|B"]))
    }

    func testAggregatorSpatialClusteringSeparatesIdenticalCodesInSameFrame() {
        let agg = CGScanAggregatorBridge(multiCodeEnabled: true)
        var outKeys: NSArray?
        let decision = agg.feedDecodedBaseKeys(
            ["1|DUP", "1|DUP"],
            centerPoints: [NSValue(cgPoint: CGPoint(x: 0.2, y: 0.5)), NSValue(cgPoint: CGPoint(x: 0.8, y: 0.5))],
            hasUndecodedCandidates: false,
            isZooming: false,
            now: 40.0,
            outClusterKeys: &outKeys
        )
        XCTAssertEqual(decision.type, .scheduleTimer)
        let keys = (outKeys as? [String]) ?? []
        XCTAssertEqual(keys.count, 2)
        XCTAssertNotEqual(keys[0], keys[1])

        let confirm = agg.onTimer(withIsZooming: false, now: 40.25)
        XCTAssertEqual(confirm.type, .confirmMultiple)
        XCTAssertEqual(agg.settledKeys(at: 40.25).count, 2)
    }

    // MARK: - Luma Analyzer

    func testLumaAnalyzerDetectsLowLightAndRecoversWithHysteresis() {
        let luma = CGScanLumaBridge()
        luma.reset(at: 100.0)

        guard let darkBuffer = makeSolidNV12Buffer(width: 160, height: 120, yValue: 15),
              let brightBuffer = makeSolidNV12Buffer(width: 160, height: 120, yValue: 180) else {
            XCTFail("Failed to allocate NV12 pixel buffers")
            return
        }

        // During warmup (< 1.40s) should not trigger
        XCTAssertNil(luma.processPixelBuffer(darkBuffer, now: 100.8))

        // First dark hit after warmup -> still requires 2 consecutive hits
        XCTAssertNil(luma.processPixelBuffer(darkBuffer, now: 101.6))

        // Second dark hit after check interval (0.65s) -> enters low light
        let enterState = luma.processPixelBuffer(darkBuffer, now: 102.4)
        XCTAssertEqual(enterState?.boolValue, true)

        // Bright frame after interval -> exits low light
        let exitState = luma.processPixelBuffer(brightBuffer, now: 103.2)
        XCTAssertEqual(exitState?.boolValue, false)
    }

    private func makeSolidNV12Buffer(width: Int, height: Int, yValue: UInt8) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
            nil,
            &buffer
        )
        guard status == kCVReturnSuccess, let pb = buffer else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        if let yBase = CVPixelBufferGetBaseAddressOfPlane(pb, 0) {
            let stride = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
            let h = CVPixelBufferGetHeightOfPlane(pb, 0)
            memset(yBase, Int32(yValue), stride * h)
        }
        return pb
    }
}
