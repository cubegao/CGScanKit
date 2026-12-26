//
//  EncodingFallbackTests.swift
//  CGScanKitTests
//

import CoreGraphics
import CoreImage
import Foundation
import UIKit
import XCTest
@testable import CGScanKit

final class EncodingFallbackTests: XCTestCase {

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    func testDecodeUTF8ChineseAndJapaneseQR() async throws {
        let payload = "你好世界・こんにちは・CGScanKit"
        let qrImage = try XCTUnwrap(makeQRImage(data: Data(payload.utf8)))

        let options = CGScanOptions.defaultOptions()
        options.symbologies = [.qr]
        let result = try await CGScanner.shared.decode(image: qrImage, options: options)
        XCTAssertEqual(result.firstText, payload)
    }

    func testDecodeGB18030ChineseQRWithoutDrop() async throws {
        let payload = "电子发票测试单号20261226"
        let gbEncoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        )
        let gbData = try XCTUnwrap(payload.data(using: gbEncoding))
        // Confirm payload is genuinely non-UTF-8
        XCTAssertNil(String(data: gbData, encoding: .utf8))

        let qrImage = try XCTUnwrap(makeQRImage(data: gbData))
        let options = CGScanOptions.defaultOptions()
        options.symbologies = [.qr]
        let result = try await CGScanner.shared.decode(image: qrImage, options: options)
        XCTAssertEqual(result.firstText, payload)
    }

    func testDecodeShiftJISJapaneseQRWithoutDrop() async throws {
        let payload = "テストQRコード12345"
        let sjisData = try XCTUnwrap(payload.data(using: .shiftJIS))
        XCTAssertNil(String(data: sjisData, encoding: .utf8))

        let qrImage = try XCTUnwrap(makeQRImage(data: sjisData))
        let options = CGScanOptions.defaultOptions()
        options.symbologies = [.qr]
        let result = try await CGScanner.shared.decode(image: qrImage, options: options)
        XCTAssertEqual(result.firstText, payload)
    }

    func testDecodeLatin1ExtendedBytesQRWithoutDrop() async throws {
        let latin1Payload = "CAFÉ-NAÏVE-100"
        let latin1Data = try XCTUnwrap(latin1Payload.data(using: .isoLatin1))
        XCTAssertNil(String(data: latin1Data, encoding: .utf8))

        let qrImage = try XCTUnwrap(makeQRImage(data: latin1Data))
        let options = CGScanOptions.defaultOptions()
        options.symbologies = [.qr]
        let result = try await CGScanner.shared.decode(image: qrImage, options: options)
        XCTAssertNotNil(result.firstText)
        XCTAssertFalse(result.firstText?.isEmpty ?? true)
    }

    private func makeQRImage(data: Data) -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let ci = filter.outputImage else { return nil }

        let scale: CGFloat = 12
        let scaled = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cg = ciContext.createCGImage(scaled, from: scaled.extent) else { return nil }

        let pad: CGFloat = 80
        let canvasSize = CGSize(width: CGFloat(cg.width) + pad * 2, height: CGFloat(cg.height) + pad * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: canvasSize, format: format).image { rendererCtx in
            let ctx = rendererCtx.cgContext
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(CGRect(origin: .zero, size: canvasSize))
            ctx.interpolationQuality = .none
            ctx.draw(cg, in: CGRect(x: pad, y: pad, width: CGFloat(cg.width), height: CGFloat(cg.height)))
        }
    }
}
