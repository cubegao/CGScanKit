//
//  CoordinateMapperTests.swift
//  CGScanKitTests
//

import CoreGraphics
import XCTest
@testable import CGScanKit

final class CoordinateMapperTests: XCTestCase {

    func testNormalizedPixelRectClipsAndMapsProperly() {
        let imageSize = CGSize(width: 1000, height: 2000)
        let pixelRect = CGRect(x: 250, y: 500, width: 500, height: 1000)
        let norm = CoordinateMapper.normalized(pixelRect: pixelRect, imageSize: imageSize)

        XCTAssertEqual(norm.origin.x, 0.25, accuracy: 1e-6)
        XCTAssertEqual(norm.origin.y, 0.25, accuracy: 1e-6)
        XCTAssertEqual(norm.width, 0.50, accuracy: 1e-6)
        XCTAssertEqual(norm.height, 0.50, accuracy: 1e-6)

        // Out-of-bounds rect is intersected into [0, 1] x [0, 1]
        let overflow = CGRect(x: -100, y: 1800, width: 300, height: 400)
        let clipped = CoordinateMapper.normalized(pixelRect: overflow, imageSize: imageSize)
        XCTAssertEqual(clipped.origin.x, 0.0, accuracy: 1e-6)
        XCTAssertEqual(clipped.origin.y, 0.9, accuracy: 1e-6)
        XCTAssertEqual(clipped.width, 0.2, accuracy: 1e-6)
        XCTAssertEqual(clipped.height, 0.1, accuracy: 1e-6)
    }

    func testNormalizedPixelRectZeroImageSizeReturnsZero() {
        let norm = CoordinateMapper.normalized(pixelRect: CGRect(x: 10, y: 10, width: 20, height: 20),
                                               imageSize: .zero)
        XCTAssertEqual(norm, .zero)
    }

    func testVisionCoordinateFlipping() {
        // Vision origin is bottom-left; top-left box in UIKit should map cleanly.
        let visionRect = CGRect(x: 0.2, y: 0.7, width: 0.3, height: 0.2)
        let norm = CoordinateMapper.normalized(visionRect: visionRect)
        XCTAssertEqual(norm.origin.x, 0.2, accuracy: 1e-6)
        XCTAssertEqual(norm.origin.y, 0.1, accuracy: 1e-6)
        XCTAssertEqual(norm.width, 0.3, accuracy: 1e-6)
        XCTAssertEqual(norm.height, 0.2, accuracy: 1e-6)

        let pt = CoordinateMapper.pixelPoint(visionPoint: CGPoint(x: 0.25, y: 0.75),
                                             imageSize: CGSize(width: 400, height: 800))
        XCTAssertEqual(pt.x, 100, accuracy: 1e-4)
        XCTAssertEqual(pt.y, 200, accuracy: 1e-4)
    }

    func testAspectFillAndAspectFitMapping() {
        // Image 1080x1920 (9:16) displayed in 390x844 (taller than 9:16 -> horizontally cropped in aspectFill)
        let imageSize = CGSize(width: 1080, height: 1920)
        let viewSize = CGSize(width: 390, height: 844)
        let centerNorm = CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)

        let fillRect = CoordinateMapper.aspectFillRect(normalizedRect: centerNorm,
                                                       imageSize: imageSize,
                                                       viewSize: viewSize)
        XCTAssertEqual(fillRect.midX, viewSize.width * 0.5, accuracy: 1e-3)
        XCTAssertEqual(fillRect.midY, viewSize.height * 0.5, accuracy: 1e-3)

        let centerPx = CGPoint(x: imageSize.width * 0.5, y: imageSize.height * 0.5)
        let fillPt = CoordinateMapper.aspectFillPoint(pixelPoint: centerPx,
                                                      imageSize: imageSize,
                                                      viewSize: viewSize)
        XCTAssertEqual(fillPt.x, viewSize.width * 0.5, accuracy: 1e-3)
        XCTAssertEqual(fillPt.y, viewSize.height * 0.5, accuracy: 1e-3)

        let fitRect = CoordinateMapper.aspectFitRect(normalizedRect: centerNorm,
                                                     imageSize: imageSize,
                                                     viewSize: viewSize)
        XCTAssertEqual(fitRect.midX, viewSize.width * 0.5, accuracy: 1e-3)
        XCTAssertEqual(fitRect.midY, viewSize.height * 0.5, accuracy: 1e-3)
        XCTAssertLessThan(fitRect.width, fillRect.width)
    }

    func testAspectMappingHandlesZeroSizes() {
        let norm = CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2)
        XCTAssertEqual(CoordinateMapper.aspectFillRect(normalizedRect: norm, imageSize: .zero, viewSize: CGSize(width: 100, height: 100)), .zero)
        XCTAssertEqual(CoordinateMapper.aspectFitRect(normalizedRect: norm, imageSize: CGSize(width: 100, height: 100), viewSize: .zero), .zero)
        XCTAssertEqual(CoordinateMapper.aspectFillPoint(pixelPoint: CGPoint(x: 10, y: 10), imageSize: .zero, viewSize: CGSize(width: 100, height: 100)), .zero)
    }
}
