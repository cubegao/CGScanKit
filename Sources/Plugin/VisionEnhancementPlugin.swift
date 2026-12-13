//
//  VisionEnhancementPlugin.swift
//  CGScanKit
//
//  Created by cubegao on 2026/12/12.
//
//  Copyright (c) 2026 cubegao <cubegao@outlook.com>
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//      http://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.
//

import CoreGraphics
import CoreVideo
import Foundation
import Vision

internal final class VisionEnhancementPlugin: ScanEnhancementPlugin {

    private let requestLock = UnfairLock()
    private var cachedRequest: VNDetectBarcodesRequest?

    func decode(pixelBuffer: CVPixelBuffer, symbologies: Set<CGScanSymbology>) -> [ScanPluginCandidate] {
        let vnSymbologies = Self.visionSymbologies(from: symbologies)
        guard !vnSymbologies.isEmpty else { return [] }

        let imageSize = CGSize(width: CVPixelBufferGetWidth(pixelBuffer),
                               height: CVPixelBufferGetHeight(pixelBuffer))
        guard imageSize.width > 0, imageSize.height > 0 else { return [] }

        return autoreleasepool {
            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
            return perform(handler: handler,
                           vnSymbologies: vnSymbologies,
                           allowedSymbologies: symbologies,
                           imageSize: imageSize)
        }
    }

    func decode(cgImage: CGImage, symbologies: Set<CGScanSymbology>) -> [ScanPluginCandidate] {
        let vnSymbologies = Self.visionSymbologies(from: symbologies)
        guard !vnSymbologies.isEmpty else { return [] }

        let imageSize = CGSize(width: cgImage.width, height: cgImage.height)
        guard imageSize.width > 0, imageSize.height > 0 else { return [] }

        return autoreleasepool {
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
            return perform(handler: handler,
                           vnSymbologies: vnSymbologies,
                           allowedSymbologies: symbologies,
                           imageSize: imageSize)
        }
    }

    func releaseIdleResources() {
        requestLock.withLock {
            cachedRequest = nil
        }
    }

    private func perform(handler: VNImageRequestHandler,
                         vnSymbologies: [VNBarcodeSymbology],
                         allowedSymbologies: Set<CGScanSymbology>,
                         imageSize: CGSize) -> [ScanPluginCandidate] {
        let request = checkoutRequest()
        defer { checkinRequest(request) }

        request.symbologies = vnSymbologies
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        let observations = request.results ?? []

        guard !observations.isEmpty else { return [] }

        var output: [ScanPluginCandidate] = []
        output.reserveCapacity(observations.count)
        let unitBounds = CGRect(x: 0, y: 0, width: 1, height: 1)

        for obs in observations {
            guard let rawPayload = obs.payloadStringValue else { continue }
            let payload = Self.sanitizePayload(rawPayload)
            guard !payload.isEmpty else { continue }

            guard let symbology = Self.scanSymbology(from: obs.symbology),
                  allowedSymbologies.contains(symbology) else {
                continue
            }

            let normalizedRect = CoordinateMapper.normalized(visionRect: obs.boundingBox).intersection(unitBounds)
            guard !normalizedRect.isNull, normalizedRect.width > 0, normalizedRect.height > 0 else {
                continue
            }

            let pixelRect = CGRect(x: normalizedRect.minX * imageSize.width,
                                   y: normalizedRect.minY * imageSize.height,
                                   width: normalizedRect.width * imageSize.width,
                                   height: normalizedRect.height * imageSize.height)

            let corners: [NSValue] = [
                obs.topLeft,
                obs.topRight,
                obs.bottomRight,
                obs.bottomLeft
            ].map { pt in
                let px = CoordinateMapper.pixelPoint(visionPoint: pt, imageSize: imageSize)
                let clamped = CGPoint(x: min(max(px.x, 0), imageSize.width),
                                      y: min(max(px.y, 0), imageSize.height))
                return NSValue(cgPoint: clamped)
            }

            let code = CGScanCode(text: payload,
                                  symbology: symbology,
                                  isDecoded: true,
                                  normalizedRect: normalizedRect,
                                  pixelRect: pixelRect,
                                  cornerPoints: corners,
                                  imageSize: imageSize)
            output.append(ScanPluginCandidate(code: code, confidence: obs.confidence))
        }

        return output
    }

    private func checkoutRequest() -> VNDetectBarcodesRequest {
        if let reused = requestLock.withLock({ () -> VNDetectBarcodesRequest? in
            let existing = cachedRequest
            cachedRequest = nil
            return existing
        }) {
            return reused
        }
        let request = VNDetectBarcodesRequest()
        if #available(iOS 17.0, *) {
            request.revision = VNDetectBarcodesRequestRevision4
        } else if #available(iOS 16.0, *) {
            request.revision = VNDetectBarcodesRequestRevision3
        } else {
            request.revision = VNDetectBarcodesRequestRevision2
        }
        return request
    }

    private func checkinRequest(_ request: VNDetectBarcodesRequest) {
        requestLock.withLock {
            if cachedRequest == nil {
                cachedRequest = request
            }
        }
    }

    private static func sanitizePayload(_ text: String) -> String {
        var cleaned = text
        while cleaned.last == "\0" {
            cleaned.removeLast()
        }
        return cleaned
    }

    private static func visionSymbologies(from set: Set<CGScanSymbology>) -> [VNBarcodeSymbology] {
        var result: [VNBarcodeSymbology] = []
        result.reserveCapacity(set.count + 4)

        if set.contains(.qr) { result.append(.qr) }
        if set.contains(.ean13) { result.append(.ean13) }
        if set.contains(.ean8) { result.append(.ean8) }
        if set.contains(.code128) { result.append(.code128) }
        if set.contains(.code39) {
            result.append(.code39)
            result.append(.code39Checksum)
            result.append(.code39FullASCII)
            result.append(.code39FullASCIIChecksum)
        }
        if set.contains(.code93) {
            result.append(.code93)
            result.append(.code93i)
        }
        if set.contains(.upce) { result.append(.upce) }
        if set.contains(.itf14) { result.append(.itf14) }
        if set.contains(.pdf417) { result.append(.pdf417) }
        if set.contains(.dataMatrix) { result.append(.dataMatrix) }
        if set.contains(.aztec) { result.append(.aztec) }
        if set.contains(.codabar) { result.append(.codabar) }

        return result
    }

    private static func scanSymbology(from vn: VNBarcodeSymbology) -> CGScanSymbology? {
        switch vn {
        case .qr:
            return .qr
        case .ean13:
            return .ean13
        case .ean8:
            return .ean8
        case .code128:
            return .code128
        case .code39, .code39Checksum, .code39FullASCII, .code39FullASCIIChecksum:
            return .code39
        case .code93, .code93i:
            return .code93
        case .upce:
            return .upce
        case .itf14:
            return .itf14
        case .pdf417:
            return .pdf417
        case .dataMatrix:
            return .dataMatrix
        case .aztec:
            return .aztec
        case .codabar:
            return .codabar
        default:
            return nil
        }
    }
}
