//
//  ScanEngineRuntimeTests.swift
//  CGScanKitTests
//

import CoreImage
import UIKit
import XCTest
@testable import CGScanKit

final class ScanEngineRuntimeTests: XCTestCase {

    func testPrewarmSharesBridgeAndCIContextAcrossScannerAndSession() throws {
        let prewarmExp = expectation(description: "shared runtime prewarm")
        ScanEngineRuntime.shared.prewarm {
            prewarmExp.fulfill()
        }
        wait(for: [prewarmExp], timeout: 5.0)

        XCTAssertTrue(ScanEngineRuntime.shared.isQRBridgeLoaded)

        let bridgeBeforeSession = try XCTUnwrap(ScanEngineRuntime.shared.ensureQRBridge())
        let session = CGScanSession()
        let standaloneEngine = ScanEngine()

        // Both CGScanSession and standalone ScanEngine reuse the exact same runtime, QR bridge, and GPU CIContext.
        XCTAssertTrue(session.engine.runtime === ScanEngineRuntime.shared)
        XCTAssertTrue(standaloneEngine.runtime === ScanEngineRuntime.shared)
        XCTAssertTrue(session.engine.ciContext === ScanEngineRuntime.shared.ciContext)

        let bridgeFromSession = try XCTUnwrap(session.engine.runtime.ensureQRBridge())
        XCTAssertTrue(bridgeBeforeSession === bridgeFromSession)
    }

    func testReleaseIdleResourcesUnloadsAndRebuildsOnNextDecode() async throws {
        let runtime = ScanEngineRuntime()
        let engine = ScanEngine(runtime: runtime)

        let prewarmExp = expectation(description: "isolated runtime prewarm")
        runtime.prewarm {
            prewarmExp.fulfill()
        }
        wait(for: [prewarmExp], timeout: 5.0)
        XCTAssertTrue(runtime.isQRBridgeLoaded)

        engine.releaseIdleResources()
        XCTAssertFalse(runtime.isQRBridgeLoaded)

        // Generate a simple QR image and verify decode transparently rebuilds the bridge.
        let filter = try XCTUnwrap(CIFilter(name: "CIQRCodeGenerator"))
        filter.setValue(Data("RUNTIME-REBUILD-OK".utf8), forKey: "inputMessage")
        let ci = try XCTUnwrap(filter.outputImage)
        let scaled = ci.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let cg = try XCTUnwrap(runtime.ciContext.createCGImage(scaled, from: scaled.extent))
        let qrImage = UIImage(cgImage: cg)

        let decodeExp = expectation(description: "decode after release")
        var decodedText: String?
        let options = CGScanOptions.defaultOptions()
        options.symbologies = [.qr]
        engine.decode(image: qrImage, options: options) { result, error in
            XCTAssertNil(error)
            decodedText = result?.firstText
            decodeExp.fulfill()
        }
        await fulfillment(of: [decodeExp], timeout: 5.0)

        XCTAssertEqual(decodedText, "RUNTIME-REBUILD-OK")
        XCTAssertTrue(runtime.isQRBridgeLoaded)
    }
}
