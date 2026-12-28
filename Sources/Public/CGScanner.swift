//
//  CGScanner.swift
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

import CoreMedia
import CoreVideo
import Foundation
import UIKit

/// Main entry point for CGScanKit (ready to use out of the box in Swift and Objective-C).
@objcMembers
public final class CGScanner: NSObject {

    /// Shared global scanner instance.
    public static let shared = CGScanner()

    /// Semantic SDK version string (e.g. `"2.0.1"`).
    public static let sdkVersion: String = "2.0.1"

    /// Error domain used by `CGScanError` and bridged `NSError` instances.
    public static let errorDomain: String = "com.cgscankit.error"

    private let configLock = UnfairLock()
    private var _defaultUIConfig = CGScanUIConfig.defaultConfig()
    private var _defaultOptions = CGScanOptions.defaultOptions()
    private let sharedDecoder = CGScanDecoder()

    /// Global default UI configuration applied when `uiConfig` is omitted.
    public var defaultUIConfig: CGScanUIConfig {
        get { configLock.withLock { (_defaultUIConfig.copy() as? CGScanUIConfig) ?? .defaultConfig() } }
        set { configLock.withLock { _defaultUIConfig = (newValue.copy() as? CGScanUIConfig) ?? .defaultConfig() } }
    }

    /// Global default recognition options applied when `options` is omitted.
    public var defaultOptions: CGScanOptions {
        get { configLock.withLock { (_defaultOptions.copy() as? CGScanOptions) ?? .defaultOptions() } }
        set { configLock.withLock { _defaultOptions = (newValue.copy() as? CGScanOptions) ?? .defaultOptions() } }
    }

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleMemoryWarning),
                                               name: UIApplication.didReceiveMemoryWarningNotification,
                                               object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// Asynchronously preloads the underlying scan engine models to minimize first-frame latency.
    public func prewarm() {
        sharedDecoder.prewarm()
    }

    // MARK: - 1. Present Default Scanner UI

    /// Presents the built-in scanner UI using `defaultUIConfig` and `defaultOptions`.
    /// - Parameters:
    ///   - viewController: Host view controller presenting the scanner.
    ///   - completion: Result callback invoked on the main thread.
    @objc(presentScannerFrom:completion:)
    public func presentScanner(from viewController: UIViewController,
                               completion: @escaping CGScanCompletion) {
        presentScanner(from: viewController, uiConfig: nil, options: nil, completion: completion)
    }

    /// Presents the built-in scanner UI with optional per-call UI configuration and scan options.
    /// - Parameters:
    ///   - viewController: Host view controller presenting the scanner.
    ///   - uiConfig: Optional UI overrides (`nil` uses `defaultUIConfig`).
    ///   - options: Optional scan options (`nil` uses `defaultOptions`).
    ///   - completion: Result callback invoked on the main thread.
    @objc(presentScannerFrom:uiConfig:options:completion:)
    public func presentScanner(from viewController: UIViewController,
                               uiConfig: CGScanUIConfig?,
                               options: CGScanOptions?,
                               completion: @escaping CGScanCompletion) {
        let effectiveUI = (uiConfig?.copy() as? CGScanUIConfig) ?? defaultUIConfig
        let effectiveOptions = (options?.copy() as? CGScanOptions) ?? defaultOptions

        let launch = {
            let scannerVC = CGScannerViewController(uiConfig: effectiveUI, options: effectiveOptions)
            scannerVC.managedByFacade = true
            scannerVC.onResult = completion

            if effectiveUI.presentationStyle == .push, let nav = viewController.navigationController {
                nav.pushViewController(scannerVC, animated: true)
            } else {
                scannerVC.modalPresentationStyle = .fullScreen
                viewController.present(scannerVC, animated: true)
            }
        }

        if Thread.isMainThread {
            launch()
        } else {
            DispatchQueue.main.async(execute: launch)
        }
    }

    // MARK: - 2. Static Image Decode (UIImage)

    /// Detects and decodes QR codes and barcodes from a static `UIImage` using `defaultOptions`.
    /// - Parameters:
    ///   - image: Source image to scan (EXIF orientation and oversized photos are handled automatically).
    ///   - completion: Result callback invoked on the main thread.
    @objc(decodeImage:completion:)
    public func decode(image: UIImage, completion: @escaping CGScanCompletion) {
        decode(image: image, options: nil, completion: completion)
    }

    /// Detects and decodes QR codes and barcodes from a static `UIImage` with optional overrides.
    /// - Parameters:
    ///   - image: Source image to scan.
    ///   - options: Optional scan options (`nil` uses `defaultOptions`).
    ///   - completion: Result callback invoked on the main thread.
    @objc(decodeImage:options:completion:)
    public func decode(image: UIImage,
                       options: CGScanOptions?,
                       completion: @escaping CGScanCompletion) {
        let effective = (options?.copy() as? CGScanOptions) ?? defaultOptions
        sharedDecoder.decode(image: image, options: effective, completion: completion)
    }

    // MARK: - 3. External Video Stream Decode (CMSampleBuffer / CVPixelBuffer)

    /// Decodes codes from an external camera `CMSampleBuffer` (non-blocking; drops busy frames automatically).
    /// - Parameters:
    ///   - sampleBuffer: Video frame sample buffer (supports NV12, 32BGRA, and 8-bit Gray).
    ///   - completion: Result callback invoked on the main thread.
    @objc(decodeSampleBuffer:completion:)
    public func decode(sampleBuffer: CMSampleBuffer, completion: @escaping CGScanCompletion) {
        decode(sampleBuffer: sampleBuffer, options: nil, completion: completion)
    }

    /// Decodes codes from an external camera `CMSampleBuffer` with optional per-call options.
    /// Set `options.includeUndecodedCandidates = true` to receive undecoded candidate QR positions in `CGScanResult.candidateCodes`.
    /// - Parameters:
    ///   - sampleBuffer: Video frame sample buffer (supports NV12, 32BGRA, and 8-bit Gray).
    ///   - options: Optional scan options (`nil` uses `defaultOptions`).
    ///   - completion: Result callback invoked on the main thread.
    @objc(decodeSampleBuffer:options:completion:)
    public func decode(sampleBuffer: CMSampleBuffer,
                       options: CGScanOptions?,
                       completion: @escaping CGScanCompletion) {
        let effective = (options?.copy() as? CGScanOptions) ?? defaultOptions
        sharedDecoder.decode(sampleBuffer: sampleBuffer, options: effective, completion: completion)
    }

    /// Decodes codes directly from a `CVPixelBuffer` (supports NV12 zero-copy Y-plane, 32BGRA, and 8-bit Gray).
    /// - Parameters:
    ///   - pixelBuffer: Source pixel buffer.
    ///   - completion: Result callback invoked on the main thread.
    @objc(decodePixelBuffer:completion:)
    public func decode(pixelBuffer: CVPixelBuffer, completion: @escaping CGScanCompletion) {
        decode(pixelBuffer: pixelBuffer, options: nil, completion: completion)
    }

    /// Decodes codes directly from a `CVPixelBuffer` with optional per-call options.
    /// Set `options.includeUndecodedCandidates = true` to receive undecoded candidate QR positions in `CGScanResult.candidateCodes`.
    /// - Parameters:
    ///   - pixelBuffer: Source pixel buffer.
    ///   - options: Optional scan options (`nil` uses `defaultOptions`).
    ///   - completion: Result callback invoked on the main thread.
    @objc(decodePixelBuffer:options:completion:)
    public func decode(pixelBuffer: CVPixelBuffer,
                       options: CGScanOptions?,
                       completion: @escaping CGScanCompletion) {
        let effective = (options?.copy() as? CGScanOptions) ?? defaultOptions
        sharedDecoder.decode(pixelBuffer: pixelBuffer, options: effective, completion: completion)
    }

    @objc private func handleMemoryWarning() {
        sharedDecoder.releaseIdleResources()
    }
}
