//
//  ContinuousScanDeduplicatorTests.swift
//  CGScanKitTests
//

import CoreGraphics
import Foundation
import XCTest
@testable import CGScanKit

final class ContinuousScanDeduplicatorTests: XCTestCase {

    private func makeCode(_ text: String,
                          symbology: CGScanSymbology = .qr,
                          isDecoded: Bool = true) -> CGScanCode {
        CGScanCode(text: text,
                   symbology: symbology,
                   isDecoded: isDecoded,
                   normalizedRect: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5),
                   pixelRect: CGRect(x: 250, y: 250, width: 500, height: 500),
                   cornerPoints: [],
                   imageSize: CGSize(width: 1000, height: 1000))
    }

    func testDeduplicatesWithinIntervalAndAllowsAfterExpiration() {
        let dedup = ContinuousScanDeduplicator(interval: 1.5)
        let codeA = makeCode("ITEM-A")
        let codeB = makeCode("ITEM-B")

        // First sighting passes
        let r1 = dedup.filter([codeA], now: 10.0)
        XCTAssertEqual(r1.compactMap(\.text), ["ITEM-A"])

        // Same payload within 1.5s is suppressed, new payload passes immediately
        let r2 = dedup.filter([codeA, codeB], now: 10.6)
        XCTAssertEqual(r2.compactMap(\.text), ["ITEM-B"])

        // After interval elapses, ITEM-A passes again while ITEM-B is still within window
        let r3 = dedup.filter([codeA, codeB], now: 11.6)
        XCTAssertEqual(r3.compactMap(\.text), ["ITEM-A"])

        // Reset clears suppression immediately
        dedup.reset()
        let r4 = dedup.filter([codeA, codeB], now: 11.7)
        XCTAssertEqual(r4.compactMap(\.text), ["ITEM-A", "ITEM-B"])
    }

    func testZeroIntervalDisablesTemporalSuppressionButMergesSameFrameDuplicates() {
        let dedup = ContinuousScanDeduplicator(interval: 0)
        let codeA1 = makeCode("DUP-A")
        let codeA2 = makeCode("DUP-A")
        let undecoded = makeCode("IGNORED", isDecoded: false)

        let r1 = dedup.filter([codeA1, codeA2, undecoded], now: 1.0)
        XCTAssertEqual(r1.compactMap(\.text), ["DUP-A"])

        let r2 = dedup.filter([codeA1], now: 1.01)
        XCTAssertEqual(r2.compactMap(\.text), ["DUP-A"])
    }

    func testOptionsCopyPreservesContinuousDeduplicationInterval() {
        let options = CGScanOptions.defaultOptions()
        options.enableContinuousScanning = true
        options.continuousDeduplicationInterval = 2.75

        let copied = options.copy() as? CGScanOptions
        XCTAssertEqual(copied?.enableContinuousScanning, true)
        XCTAssertEqual(copied?.continuousDeduplicationInterval ?? -1, 2.75, accuracy: 1e-6)
    }
}
