//
//  DecodeBenchmarkTests.swift
//  CGScanKitTests
//

import CGScanCore
import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import QuartzCore
import UIKit
import Vision
import XCTest
@testable import CGScanKit

final class DecodeBenchmarkTests: XCTestCase {

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    // MARK: - Functional Decode Tests (Synthetic Codes)

    func testDecodeSingleQRCodeImage() async throws {
        let payload = "https://github.com/cubegao/CGScankit"
        let qrImage = try XCTUnwrap(makeCodeImage(filterName: "CIQRCodeGenerator",
                                                  message: Data(payload.utf8),
                                                  canvasSize: CGSize(width: 800, height: 800),
                                                  codeRect: CGRect(x: 200, y: 200, width: 400, height: 400)))

        let options = CGScanOptions.defaultOptions()
        options.symbologies = [.qr]
        let result = try await CGScanner.shared.decode(image: qrImage, options: options)
        XCTAssertEqual(result.firstText, payload)
        XCTAssertEqual(result.decodedCodes.first?.symbology, .qr)
        XCTAssertGreaterThanOrEqual(result.decodedCodes.first?.points.count ?? 0, 4)
    }

    func testDecodeSingleCode128BarcodeImage() async throws {
        let payload = "CGSCAN-2026-128"
        let barCI = try XCTUnwrap(generateCIImage(filterName: "CICode128BarcodeGenerator",
                                                  message: Data(payload.utf8)))
        let scaledSize = CGSize(width: barCI.extent.width * 4, height: max(160, barCI.extent.height * 4))
        let canvas = CGSize(width: scaledSize.width + 200, height: scaledSize.height + 200)
        let barImage = renderCanvas(size: canvas) { ctx in
            draw(ciImage: barCI,
                 in: CGRect(x: 100, y: 100, width: scaledSize.width, height: scaledSize.height),
                 ctx: ctx,
                 canvasHeight: canvas.height)
        }

        try XCTSkipUnless(isVisionBarcodeRuntimeAvailable(on: barImage),
                          "Apple Vision barcode ML runtime unavailable in this iOS Simulator environment")

        let options = CGScanOptions.defaultOptions()
        options.symbologies = [.code128]
        let result = try await CGScanner.shared.decode(image: barImage, options: options)
        XCTAssertEqual(result.firstText, payload)
        XCTAssertEqual(result.decodedCodes.first?.symbology, .code128)
    }

    func testDecodeMultiCodeImageQRAndBarcode() async throws {
        let qr1 = try XCTUnwrap(generateCIImage(filterName: "CIQRCodeGenerator", message: Data("MULTI-QR-1".utf8)))
        let qr2 = try XCTUnwrap(generateCIImage(filterName: "CIQRCodeGenerator", message: Data("MULTI-QR-2".utf8)))
        let bar = try XCTUnwrap(generateCIImage(filterName: "CICode128BarcodeGenerator", message: Data("MULTI-BAR-128".utf8)))

        let barW = bar.extent.width * 4
        let barH = max(180, bar.extent.height * 4)
        let canvas = CGSize(width: max(1080, barW + 200), height: 1440)
        let composite = renderCanvas(size: canvas) { ctx in
            draw(ciImage: qr1, in: CGRect(x: 100, y: 140, width: 360, height: 360), ctx: ctx, canvasHeight: canvas.height)
            draw(ciImage: qr2, in: CGRect(x: canvas.width - 460, y: 140, width: 360, height: 360), ctx: ctx, canvasHeight: canvas.height)
            draw(ciImage: bar,
                 in: CGRect(x: (canvas.width - barW) / 2, y: 820, width: barW, height: barH),
                 ctx: ctx,
                 canvasHeight: canvas.height)
        }

        let result = try await CGScanner.shared.decode(image: composite)
        let texts = Set(result.decodedCodes.compactMap(\.text))
        XCTAssertTrue(texts.contains("MULTI-QR-1"), "Expected MULTI-QR-1 in \(texts)")
        XCTAssertTrue(texts.contains("MULTI-QR-2"), "Expected MULTI-QR-2 in \(texts)")

        if isVisionBarcodeRuntimeAvailable(on: composite) {
            XCTAssertTrue(texts.contains("MULTI-BAR-128"), "Expected MULTI-BAR-128 in \(texts)")
        }
    }

    func testDecodeNV12PixelBufferWithPaddedStride() throws {
        let payload = "NV12-STRIDE-TEST-1080P"
        let qrImage = try XCTUnwrap(makeCodeImage(filterName: "CIQRCodeGenerator",
                                                  message: Data(payload.utf8),
                                                  canvasSize: CGSize(width: 1080, height: 1920),
                                                  codeRect: CGRect(x: 340, y: 760, width: 400, height: 400)))
        let pixelBuffer = try XCTUnwrap(makeNV12PixelBuffer(from: qrImage))

        // Verify stride is actually padded or >= width
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        let yWidth = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let yStride = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly)
        XCTAssertEqual(yWidth, 1080)
        XCTAssertGreaterThanOrEqual(yStride, yWidth)

        let exp = expectation(description: "decode NV12")
        var decodedResult: CGScanResult?
        var decodeError: Error?

        let options = CGScanOptions.defaultOptions()
        options.symbologies = [.qr]
        CGScanner.shared.decode(pixelBuffer: pixelBuffer, options: options) { res, err in
            decodedResult = res
            decodeError = err
            exp.fulfill()
        }
        wait(for: [exp], timeout: 5.0)

        XCTAssertNil(decodeError)
        XCTAssertEqual(decodedResult?.firstText, payload)
        if let code = decodedResult?.decodedCodes.first {
            XCTAssertEqual(code.normalizedRect.midX, 0.5, accuracy: 0.08)
            XCTAssertEqual(code.normalizedRect.midY, 0.5, accuracy: 0.08)
        } else {
            XCTFail("Expected decoded QR code from NV12 pixelBuffer")
        }
    }

    func testDecodeGrayPixelBufferWithExplicitStridePadding() throws {
        // Odd width (750) guarantees bytesPerRow > width (padded with non-zero sentinel bytes)
        let width = 750
        let height = 1000
        let payload = "EXPLICIT-STRIDE-ZERO-COPY-OK"
        let qrImage = try XCTUnwrap(makeCodeImage(filterName: "CIQRCodeGenerator",
                                                  message: Data(payload.utf8),
                                                  canvasSize: CGSize(width: width, height: height),
                                                  codeRect: CGRect(x: 200, y: 325, width: 350, height: 350)))
        let cgImage = try XCTUnwrap(qrImage.cgImage)

        var pixelBuffer: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferBytesPerRowAlignmentKey as String: 128
        ]
        let status = CVPixelBufferCreate(kCFAllocatorDefault,
                                         width,
                                         height,
                                         kCVPixelFormatType_OneComponent8,
                                         attrs as CFDictionary,
                                         &pixelBuffer)
        XCTAssertEqual(status, kCVReturnSuccess)
        let pb = try XCTUnwrap(pixelBuffer)

        CVPixelBufferLockBaseAddress(pb, [])
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(pb))
        let stride = CVPixelBufferGetBytesPerRow(pb)
        XCTAssertGreaterThan(stride, width, "Expected explicit stride padding > width")
        // Fill entire buffer including padding tail with 0x00 (black) to catch any stride bugs
        memset(base, 0, stride * height)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let ctx = try XCTUnwrap(CGContext(data: base,
                                          width: width,
                                          height: height,
                                          bitsPerComponent: 8,
                                          bytesPerRow: stride,
                                          space: colorSpace,
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue))
        ctx.interpolationQuality = .none
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(pb, [])

        let bridge = try XCTUnwrap(CGScanQRBridge())
        var unsupported: ObjCBool = false
        let items = bridge.detect(pixelBuffer: pb, unsupportedFormat: &unsupported)
        XCTAssertFalse(unsupported.boolValue)
        let decoded = try XCTUnwrap(items.first(where: \.isDecoded))
        XCTAssertEqual(decoded.text, payload)
        XCTAssertEqual(decoded.pixelRect.midX, 375, accuracy: 25)
        XCTAssertEqual(decoded.pixelRect.midY, 500, accuracy: 25)
    }

    // MARK: - Video Stream Baseline Benchmark (1080p NV12)

    func testVideoStream1080pBaselineBenchmark() throws {
        let emptyImage = renderCanvas(size: CGSize(width: 1080, height: 1920)) { _ in }
        let qrImage = try XCTUnwrap(makeCodeImage(filterName: "CIQRCodeGenerator",
                                                  message: Data("BENCHMARK-QR-PAYLOAD-1080P".utf8),
                                                  canvasSize: CGSize(width: 1080, height: 1920),
                                                  codeRect: CGRect(x: 360, y: 780, width: 360, height: 360)))

        let emptyPB = try XCTUnwrap(makeNV12PixelBuffer(from: emptyImage))
        let qrPB = try XCTUnwrap(makeNV12PixelBuffer(from: qrImage))

        let qrBridge = try XCTUnwrap(CGScanQRBridge())
        let engine = ScanEngine()
        let allOptions = CGScanOptions.defaultOptions()

        // Warmup both pure CoreQR bridge and dual-engine ScanEngine
        var unsupported: ObjCBool = false
        for _ in 0..<3 {
            _ = qrBridge.detect(pixelBuffer: qrPB, unsupportedFormat: &unsupported)
            _ = qrBridge.detect(pixelBuffer: emptyPB, unsupportedFormat: &unsupported)
            _ = engine.detectFusedFrameSync(in: qrPB, options: allOptions)
            _ = engine.detectFusedFrameSync(in: emptyPB, options: allOptions)
        }

        let iterations = 15
        let coreEmptyMs = measureFrameTimes(iterations: iterations) {
            let items = qrBridge.detect(pixelBuffer: emptyPB, unsupportedFormat: &unsupported)
            XCTAssertFalse(unsupported.boolValue)
            XCTAssertTrue(items.isEmpty)
        }
        let coreHitMs = measureFrameTimes(iterations: iterations) {
            let items = qrBridge.detect(pixelBuffer: qrPB, unsupportedFormat: &unsupported)
            XCTAssertFalse(unsupported.boolValue)
            XCTAssertEqual(items.first(where: \.isDecoded)?.text, "BENCHMARK-QR-PAYLOAD-1080P")
        }
        let dualEmptyMs = measureFrameTimes(iterations: iterations) {
            _ = engine.detectFusedFrameSync(in: emptyPB, options: allOptions)
        }
        let dualHitMs = measureFrameTimes(iterations: iterations) {
            let codes = engine.detectFusedFrameSync(in: qrPB, options: allOptions)
            XCTAssertEqual(codes.first(where: \.isDecoded)?.text, "BENCHMARK-QR-PAYLOAD-1080P")
        }

        print("""
        \n================ CGScanKit 1080p NV12 Baseline ================
        [CoreQR Pure] 1080p Empty Frame : \(formatStats(coreEmptyMs))
        [CoreQR Pure] 1080p QR Hit Frame: \(formatStats(coreHitMs))
        [Dual Engine] 1080p Empty Frame : \(formatStats(dualEmptyMs))
        [Dual Engine] 1080p QR Hit Frame: \(formatStats(dualHitMs))
        ===============================================================
        """)
    }

    /// Optional local corpus benchmark: set env `CGSCAN_BENCHMARK_DIR=/path/to/images` to evaluate real photos.
    func testOptionalLocalImageCorpusBenchmark() async throws {
        guard let dirPath = ProcessInfo.processInfo.environment["CGSCAN_BENCHMARK_DIR"],
              !dirPath.isEmpty else {
            return
        }
        let fm = FileManager.default
        let files = try fm.contentsOfDirectory(atPath: dirPath)
            .filter { ["png", "jpg", "jpeg", "heic", "webp"].contains(($0 as NSString).pathExtension.lowercased()) }
            .sorted()
        guard !files.isEmpty else { return }

        var hitCount = 0
        var elapsedList: [Double] = []
        for file in files {
            let path = (dirPath as NSString).appendingPathComponent(file)
            guard let img = UIImage(contentsOfFile: path) else { continue }
            let res = try await CGScanner.shared.decode(image: img)
            elapsedList.append(res.elapsedMs)
            if !res.decodedCodes.isEmpty {
                hitCount += 1
            }
        }
        let rate = Double(hitCount) / Double(max(1, elapsedList.count)) * 100.0
        print(String(format: "[Corpus Benchmark] dir=%@ total=%d decoded=%d (%.1f%%) latency=%@",
                     dirPath, elapsedList.count, hitCount, rate, formatStats(elapsedList)))
    }

    // MARK: - Helpers

    private func isVisionBarcodeRuntimeAvailable(on image: UIImage) -> Bool {
        guard let cg = image.cgImage else { return false }
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.code128]
        let handler = VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:])
        do {
            try handler.perform([request])
            return !(request.results ?? []).isEmpty
        } catch {
            return false
        }
    }

    private func measureFrameTimes(iterations: Int, block: () -> Void) -> [Double] {
        var samples: [Double] = []
        samples.reserveCapacity(iterations)
        for _ in 0..<iterations {
            let t0 = CACurrentMediaTime()
            block()
            samples.append((CACurrentMediaTime() - t0) * 1000.0)
        }
        return samples
    }

    private func formatStats(_ samples: [Double]) -> String {
        guard !samples.isEmpty else { return "n/a" }
        let sorted = samples.sorted()
        let avg = sorted.reduce(0, +) / Double(sorted.count)
        let p50 = sorted[sorted.count / 2]
        let p95Index = min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))
        let p95 = sorted[p95Index]
        return String(format: "avg=%.2fms p50=%.2fms p95=%.2fms (n=%d)", avg, p50, p95, sorted.count)
    }

    private func generateCIImage(filterName: String, message: Data) -> CIImage? {
        guard let filter = CIFilter(name: filterName) else { return nil }
        filter.setValue(message, forKey: "inputMessage")
        if filterName == "CIQRCodeGenerator" {
            filter.setValue("M", forKey: "inputCorrectionLevel")
        }
        return filter.outputImage
    }

    private func makeCodeImage(filterName: String,
                               message: Data,
                               canvasSize: CGSize,
                               codeRect: CGRect) -> UIImage? {
        guard let ci = generateCIImage(filterName: filterName, message: message) else { return nil }
        return renderCanvas(size: canvasSize) { ctx in
            draw(ciImage: ci, in: codeRect, ctx: ctx, canvasHeight: canvasSize.height)
        }
    }

    private func renderCanvas(size: CGSize, drawBlock: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { rendererCtx in
            let ctx = rendererCtx.cgContext
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.interpolationQuality = .none
            drawBlock(ctx)
        }
    }

    private func draw(ciImage: CIImage, in rect: CGRect, ctx: CGContext, canvasHeight: CGFloat) {
        guard let cg = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }
        ctx.saveGState()
        ctx.translateBy(x: 0, y: canvasHeight)
        ctx.scaleBy(x: 1, y: -1)
        let flippedRect = CGRect(x: rect.minX,
                                 y: canvasHeight - rect.maxY,
                                 width: rect.width,
                                 height: rect.height)
        ctx.interpolationQuality = .none
        ctx.draw(cg, in: flippedRect)
        ctx.restoreGState()
    }

    private func makeNV12PixelBuffer(from image: UIImage) -> CVPixelBuffer? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width
        let height = cgImage.height

        var pixelBuffer: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
            attrs as CFDictionary,
            &pixelBuffer
        )
        guard status == kCVReturnSuccess, let pb = pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }

        guard let yBase = CVPixelBufferGetBaseAddressOfPlane(pb, 0) else { return nil }
        let yStride = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(data: yBase,
                                  width: width,
                                  height: height,
                                  bitsPerComponent: 8,
                                  bytesPerRow: yStride,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return nil
        }
        ctx.interpolationQuality = .none
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        if let uvBase = CVPixelBufferGetBaseAddressOfPlane(pb, 1) {
            let uvStride = CVPixelBufferGetBytesPerRowOfPlane(pb, 1)
            let uvHeight = CVPixelBufferGetHeightOfPlane(pb, 1)
            memset(uvBase, 128, uvStride * uvHeight)
        }
        return pb
    }
}
