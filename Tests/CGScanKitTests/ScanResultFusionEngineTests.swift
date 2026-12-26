//
//  ScanResultFusionEngineTests.swift
//  CGScanKitTests
//

import CoreGraphics
import Foundation
import XCTest
@testable import CGScanKit

final class ScanResultFusionEngineTests: XCTestCase {

    private let defaultImageSize = CGSize(width: 1080, height: 1920)

    private func makeCode(text: String?,
                          symbology: CGScanSymbology = .qr,
                          isDecoded: Bool = true,
                          rect: CGRect,
                          cornerCount: Int = 4) -> CGScanCode {
        let pxRect = CGRect(x: rect.minX * defaultImageSize.width,
                            y: rect.minY * defaultImageSize.height,
                            width: rect.width * defaultImageSize.width,
                            height: rect.height * defaultImageSize.height)
        let allCorners: [CGPoint] = [
            CGPoint(x: pxRect.minX, y: pxRect.minY),
            CGPoint(x: pxRect.maxX, y: pxRect.minY),
            CGPoint(x: pxRect.maxX, y: pxRect.maxY),
            CGPoint(x: pxRect.minX, y: pxRect.maxY)
        ]
        let corners = Array(allCorners.prefix(cornerCount)).map { NSValue(cgPoint: $0) }
        return CGScanCode(text: text,
                          symbology: symbology,
                          isDecoded: isDecoded,
                          normalizedRect: rect,
                          pixelRect: pxRect,
                          cornerPoints: corners,
                          imageSize: defaultImageSize)
    }

    func testFuseDeduplicatesSameQRAndPreservesDistinctBarcodes() {
        let qrRect = CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2)
        let barRect = CGRect(x: 0.2, y: 0.6, width: 0.5, height: 0.1)

        let coreQR = makeCode(text: "https://example.com\r\n", symbology: .qr, rect: qrRect)
        let visionQR = ScanPluginCandidate(
            code: makeCode(text: "https://example.com\n", symbology: .qr, rect: qrRect.offsetBy(dx: 0.005, dy: 0.005)),
            confidence: 0.99
        )
        let visionBarcode = ScanPluginCandidate(
            code: makeCode(text: "1234567890128", symbology: .ean13, rect: barRect),
            confidence: 0.95
        )

        let fused = ScanResultFusionEngine.fuse(coreQRCodes: [coreQR],
                                                visionCandidates: [visionQR, visionBarcode])
        XCTAssertEqual(fused.count, 2)
        XCTAssertEqual(fused.filter { $0.symbology == .qr }.count, 1)
        XCTAssertEqual(fused.filter { $0.symbology == .ean13 }.count, 1)
    }

    func testFuseUpgradesMissingCornersFromVision() {
        let rect = CGRect(x: 0.3, y: 0.3, width: 0.2, height: 0.2)
        let coreQR = makeCode(text: "CORNER-TEST", symbology: .qr, rect: rect, cornerCount: 2)
        let visionQR = ScanPluginCandidate(
            code: makeCode(text: "CORNER-TEST", symbology: .qr, rect: rect, cornerCount: 4),
            confidence: 1.0
        )

        let fused = ScanResultFusionEngine.fuse(coreQRCodes: [coreQR], visionCandidates: [visionQR])
        XCTAssertEqual(fused.count, 1)
        XCTAssertEqual(fused[0].cornerPoints.count, 4)
    }

    func testFuseReplacesCorruptedTextWithCleanVisionText() {
        let rect = CGRect(x: 0.3, y: 0.3, width: 0.2, height: 0.2)
        let brokenCore = makeCode(text: "bad\u{FFFD}text", symbology: .qr, rect: rect)
        let cleanVision = ScanPluginCandidate(
            code: makeCode(text: "clean-text", symbology: .qr, rect: rect),
            confidence: 0.98
        )

        let fused = ScanResultFusionEngine.fuse(coreQRCodes: [brokenCore], visionCandidates: [cleanVision])
        XCTAssertEqual(fused.count, 1)
        XCTAssertEqual(fused[0].text, "clean-text")
    }

    func testFusePrunesUndecodedCandidatesCoveredByDecodedCodes() {
        let coveredRect = CGRect(x: 0.2, y: 0.2, width: 0.15, height: 0.15)
        let uncoveredRect = CGRect(x: 0.7, y: 0.7, width: 0.1, height: 0.1)

        let candCovered = makeCode(text: nil, symbology: .qr, isDecoded: false, rect: coveredRect)
        let candUncovered = makeCode(text: nil, symbology: .qr, isDecoded: false, rect: uncoveredRect)
        let visionDecoded = ScanPluginCandidate(
            code: makeCode(text: "DECODED-BY-VISION", symbology: .qr, isDecoded: true, rect: coveredRect),
            confidence: 0.99
        )

        let fused = ScanResultFusionEngine.fuse(coreQRCodes: [candCovered, candUncovered],
                                                visionCandidates: [visionDecoded])
        XCTAssertEqual(fused.filter(\.isDecoded).count, 1)
        XCTAssertEqual(fused.filter { !$0.isDecoded }.count, 1)
        XCTAssertEqual(fused.first(where: { !$0.isDecoded })?.normalizedRect, uncoveredRect)
    }

    func testFuseKeepsTwoSpatiallyDistinctIdenticalQRCodes() {
        let leftRect = CGRect(x: 0.1, y: 0.3, width: 0.15, height: 0.15)
        let rightRect = CGRect(x: 0.7, y: 0.3, width: 0.15, height: 0.15)

        let coreLeft = makeCode(text: "SAME-PAYLOAD", symbology: .qr, rect: leftRect)
        let visionLeft = ScanPluginCandidate(code: makeCode(text: "SAME-PAYLOAD", symbology: .qr, rect: leftRect), confidence: 1.0)
        let visionRight = ScanPluginCandidate(code: makeCode(text: "SAME-PAYLOAD", symbology: .qr, rect: rightRect), confidence: 1.0)

        let fused = ScanResultFusionEngine.fuse(coreQRCodes: [coreLeft],
                                                visionCandidates: [visionLeft, visionRight])
        XCTAssertEqual(fused.count, 2)
        XCTAssertTrue(ScanResultFusionEngine.allShareSamePayload(fused))
    }

    func testConsolidateFrozenCodesKeepsLargerRectForSameCode() {
        let small = makeCode(text: "CODE-A", rect: CGRect(x: 0.40, y: 0.40, width: 0.10, height: 0.10))
        let large = makeCode(text: "CODE-A", rect: CGRect(x: 0.39, y: 0.39, width: 0.14, height: 0.14))
        let other = makeCode(text: "CODE-B", rect: CGRect(x: 0.75, y: 0.75, width: 0.12, height: 0.12))

        let consolidated = ScanResultFusionEngine.consolidateFrozenCodes([small, large, other])
        XCTAssertEqual(consolidated.count, 2)
        let codeA = consolidated.first { $0.text == "CODE-A" }
        XCTAssertEqual(codeA?.normalizedRect, large.normalizedRect)
    }
}
