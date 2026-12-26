//
//  ScanEngine.swift
//  CGScanKit
//
//  Created by cubegao on 2026/12/06.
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

import CGScanCore
import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import QuartzCore
import UIKit

internal final class ScanEngine {

    private static let staticMaxDimension: CGFloat = 2048

    internal let runtime: ScanEngineRuntime
    internal var ciContext: CIContext { runtime.ciContext }

    private let streamLock = UnfairLock()
    private var streamBusy = false

    init(runtime: ScanEngineRuntime = .shared) {
        self.runtime = runtime
    }

    func prewarm() {
        runtime.prewarm()
    }

    func releaseIdleResources() {
        runtime.releaseIdleResources()
    }

    func decode(image: UIImage, options: CGScanOptions, completion: @escaping CGScanCompletion) {
        let callbackQueue = options.callbackQueue ?? .main
        let symbologies = options.resolvedSymbologies
        let runCoreQR = options.shouldRunQREngine
        let startTime = CACurrentMediaTime()

        runtime.coordinatorQueue.async { [weak self] in
            guard let self else { return }

            guard let normalized = PixelBufferAdapter.normalizedCGImage(from: image,
                                                                        maxDimension: Self.staticMaxDimension,
                                                                        ciContext: self.runtime.ciContext) else {
                callbackQueue.async {
                    completion(nil, CGScanError.invalidInput("Unable to extract pixel data from UIImage."))
                }
                return
            }

            var (coreQRCodes, visionCandidates, qrEngineFailed) = self.runImagePassSync(
                cgImage: normalized.cgImage,
                runCoreQR: runCoreQR,
                symbologies: symbologies
            )

            if coreQRCodes.allSatisfy({ !$0.isDecoded }),
               visionCandidates.isEmpty,
               normalized.wasDownscaled,
               let fullRes = PixelBufferAdapter.normalizedCGImage(from: image,
                                                                  maxDimension: 0,
                                                                  ciContext: self.runtime.ciContext) {
                (coreQRCodes, visionCandidates, qrEngineFailed) = self.runImagePassSync(
                    cgImage: fullRes.cgImage,
                    runCoreQR: runCoreQR,
                    symbologies: symbologies
                )
            }

            if qrEngineFailed && coreQRCodes.isEmpty && visionCandidates.isEmpty {
                callbackQueue.async {
                    completion(nil, CGScanError.engineFailure())
                }
                return
            }

            let fused = ScanResultFusionEngine.fuse(coreQRCodes: coreQRCodes,
                                                    visionCandidates: visionCandidates)
            let outputCodes = options.includeUndecodedCandidates ? fused : fused.filter(\.isDecoded)
            let elapsedMs = max(0, (CACurrentMediaTime() - startTime) * 1000.0)
            let result = CGScanResult(codes: outputCodes, elapsedMs: elapsedMs)

            callbackQueue.async {
                completion(result, nil)
            }
        }
    }

    func decode(pixelBuffer: CVPixelBuffer, options: CGScanOptions, completion: @escaping CGScanCompletion) {
        let callbackQueue = options.callbackQueue ?? .main

        guard PixelBufferAdapter.isSupportedPixelFormat(pixelBuffer) else {
            callbackQueue.async {
                completion(nil, CGScanError.unsupportedPixelFormat())
            }
            return
        }

        let acquired = streamLock.withLock { () -> Bool in
            if streamBusy { return false }
            streamBusy = true
            return true
        }
        guard acquired else {
            callbackQueue.async {
                completion(CGScanResult(codes: [], elapsedMs: 0), nil)
            }
            return
        }

        let symbologies = options.resolvedSymbologies
        let runCoreQR = options.shouldRunQREngine
        let startTime = CACurrentMediaTime()
        let imageSize = CGSize(width: CVPixelBufferGetWidth(pixelBuffer),
                               height: CVPixelBufferGetHeight(pixelBuffer))

        let group = DispatchGroup()
        var coreQRCodes: [CGScanCode] = []
        var visionCandidates: [ScanPluginCandidate] = []
        var unsupportedFormat = false
        var qrEngineFailed = false

        if runCoreQR {
            group.enter()
            runtime.qrQueue.async { [weak self] in
                defer { group.leave() }
                guard let self else { return }
                guard let bridge = self.runtime.ensureQRBridge() else {
                    qrEngineFailed = true
                    return
                }
                var isUnsupported: ObjCBool = false
                let items = bridge.detect(pixelBuffer: pixelBuffer, unsupportedFormat: &isUnsupported)
                unsupportedFormat = isUnsupported.boolValue
                if !unsupportedFormat {
                    coreQRCodes = Self.mapQRItems(items, imageSize: imageSize)
                }
            }
        }

        if !symbologies.isEmpty {
            group.enter()
            runtime.visionQueue.async { [weak self] in
                defer { group.leave() }
                guard let self else { return }
                visionCandidates = self.runtime.enhancementPlugin.decode(pixelBuffer: pixelBuffer,
                                                                         symbologies: symbologies)
            }
        }

        group.notify(queue: runtime.coordinatorQueue) { [weak self] in
            guard let self else { return }
            self.streamLock.withLock {
                self.streamBusy = false
            }

            if unsupportedFormat && visionCandidates.isEmpty {
                callbackQueue.async {
                    completion(nil, CGScanError.unsupportedPixelFormat())
                }
                return
            }

            if qrEngineFailed && coreQRCodes.isEmpty && visionCandidates.isEmpty {
                callbackQueue.async {
                    completion(nil, CGScanError.engineFailure())
                }
                return
            }

            let fused = ScanResultFusionEngine.fuse(coreQRCodes: coreQRCodes,
                                                    visionCandidates: visionCandidates)

            var recommendedZoom: CGFloat = 1.0
            if options.enableAutoZoom && !fused.isEmpty {
                let rects = fused.map { NSValue(cgRect: $0.normalizedRect) }
                let flags = fused.map { NSNumber(value: $0.isDecoded) }
                recommendedZoom = CGScanZoomBridge.recommendedZoomScale(
                    forNormalizedRects: rects,
                    decodedFlags: flags,
                    maxMultiplier: CGScanZoomBridge.defaultMaxAutoZoomMultiplier()
                )
            }

            let outputCodes = options.includeUndecodedCandidates ? fused : fused.filter(\.isDecoded)
            let elapsedMs = max(0, (CACurrentMediaTime() - startTime) * 1000.0)
            let result = CGScanResult(codes: outputCodes,
                                      elapsedMs: elapsedMs,
                                      recommendedZoomScale: recommendedZoom)

            callbackQueue.async {
                completion(result, nil)
            }
        }
    }

    func detectFusedFrame(in pixelBuffer: CVPixelBuffer,
                          options: CGScanOptions,
                          onEarlyQRCodes: (([CGScanCode]) -> Void)? = nil,
                          completion: @escaping ([CGScanCode]) -> Void) {
        let symbologies = options.resolvedSymbologies
        let allowEarlySingleExit = !options.enableMultiCodeSelection && !options.enableContinuousScanning
        let deliveryLock = UnfairLock()
        var delivered = false

        let deliverOnce: ([CGScanCode]) -> Void = { codes in
            let shouldDeliver = deliveryLock.withLock { () -> Bool in
                guard !delivered else { return false }
                delivered = true
                return true
            }
            if shouldDeliver {
                completion(codes)
            }
        }

        let group = DispatchGroup()
        var qrCodes: [CGScanCode] = []
        var visionCandidates: [ScanPluginCandidate] = []

        if options.shouldRunQREngine {
            group.enter()
            runtime.qrQueue.async { [weak self] in
                defer { group.leave() }
                guard let self else { return }
                let detected = self.detectQR(in: pixelBuffer)
                qrCodes = detected
                if allowEarlySingleExit, detected.contains(where: \.isDecoded) {
                    let fused = ScanResultFusionEngine.fuse(coreQRCodes: detected, visionCandidates: [])
                    if fused.contains(where: \.isDecoded) {
                        deliverOnce(fused)
                        return
                    }
                }
                if let onEarlyQRCodes, detected.contains(where: { !$0.isDecoded }) {
                    onEarlyQRCodes(detected)
                }
            }
        }

        if !symbologies.isEmpty {
            group.enter()
            runtime.visionQueue.async { [weak self] in
                defer { group.leave() }
                guard let self else { return }
                let candidates = self.runtime.enhancementPlugin.decode(pixelBuffer: pixelBuffer,
                                                                       symbologies: symbologies)
                visionCandidates = candidates
                if allowEarlySingleExit, !candidates.isEmpty {
                    let fused = ScanResultFusionEngine.fuse(coreQRCodes: [], visionCandidates: candidates)
                    if fused.contains(where: \.isDecoded) {
                        deliverOnce(fused)
                    }
                }
            }
        }

        group.notify(queue: runtime.coordinatorQueue) {
            let fused = ScanResultFusionEngine.fuse(coreQRCodes: qrCodes,
                                                    visionCandidates: visionCandidates)
            deliverOnce(fused)
        }
    }

    func detectFusedFrameSync(in pixelBuffer: CVPixelBuffer, options: CGScanOptions) -> [CGScanCode] {
        let symbologies = options.resolvedSymbologies
        let group = DispatchGroup()
        var qrCodes: [CGScanCode] = []
        var visionCandidates: [ScanPluginCandidate] = []

        if options.shouldRunQREngine {
            group.enter()
            runtime.qrQueue.async {
                qrCodes = self.detectQR(in: pixelBuffer)
                group.leave()
            }
        }

        if !symbologies.isEmpty {
            group.enter()
            runtime.visionQueue.async {
                visionCandidates = self.runtime.enhancementPlugin.decode(pixelBuffer: pixelBuffer,
                                                                         symbologies: symbologies)
                group.leave()
            }
        }

        group.wait()
        return ScanResultFusionEngine.fuse(coreQRCodes: qrCodes,
                                           visionCandidates: visionCandidates)
    }

    private func detectQR(in pixelBuffer: CVPixelBuffer) -> [CGScanCode] {
        guard let bridge = runtime.ensureQRBridge() else { return [] }
        let imageSize = CGSize(width: CVPixelBufferGetWidth(pixelBuffer),
                               height: CVPixelBufferGetHeight(pixelBuffer))
        var unsupported: ObjCBool = false
        let items = bridge.detect(pixelBuffer: pixelBuffer, unsupportedFormat: &unsupported)
        guard !unsupported.boolValue else { return [] }
        return Self.mapQRItems(items, imageSize: imageSize)
    }

    private func runImagePassSync(cgImage: CGImage,
                                  runCoreQR: Bool,
                                  symbologies: Set<CGScanSymbology>) -> ([CGScanCode], [ScanPluginCandidate], Bool) {
        let imageSize = CGSize(width: cgImage.width, height: cgImage.height)
        let group = DispatchGroup()
        var coreQRCodes: [CGScanCode] = []
        var visionCandidates: [ScanPluginCandidate] = []
        var qrEngineFailed = false

        if runCoreQR {
            group.enter()
            runtime.qrQueue.async {
                defer { group.leave() }
                guard let bridge = self.runtime.ensureQRBridge() else {
                    qrEngineFailed = true
                    return
                }
                let items = bridge.detect(cgImage: cgImage)
                coreQRCodes = Self.mapQRItems(items, imageSize: imageSize)
            }
        }

        if !symbologies.isEmpty {
            group.enter()
            runtime.visionQueue.async {
                defer { group.leave() }
                visionCandidates = self.runtime.enhancementPlugin.decode(cgImage: cgImage, symbologies: symbologies)
            }
        }

        group.wait()
        return (coreQRCodes, visionCandidates, qrEngineFailed)
    }

    private static func mapQRItems(_ items: [CGScanQRDetectItem], imageSize: CGSize) -> [CGScanCode] {
        guard !items.isEmpty, imageSize.width > 0, imageSize.height > 0 else { return [] }
        return items.compactMap { item in
            guard item.pixelRect.width > 0, item.pixelRect.height > 0 else { return nil }
            let norm = CoordinateMapper.normalized(pixelRect: item.pixelRect, imageSize: imageSize)
            guard !norm.isNull, norm.width > 0, norm.height > 0 else { return nil }
            return CGScanCode(text: item.text,
                              symbology: .qr,
                              isDecoded: item.isDecoded,
                              normalizedRect: norm,
                              pixelRect: item.pixelRect,
                              cornerPoints: item.cornerPoints,
                              imageSize: imageSize)
        }
    }
}
