//
//  CGScanOptions.swift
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

import CoreGraphics
import Foundation

/// Back camera lens selection strategy.
@objc public enum CGScanCameraLensPreference: Int {
    /// Fixed back wide-angle camera (stable, zero lens-switching jitter).
    case wideAngle = 0
    /// Virtual triple/dual-wide camera when available (supports close-up macro on iPhone Pro models).
    case autoTripleOrDualWide = 1
    /// Smart macro dual-wide camera when the ultra-wide constituent supports autofocus (iPhone 13 Pro+/16+);
    /// excludes telephoto to avoid unintended telephoto switching during auto-zoom, and falls back to the wide-angle camera otherwise.
    case autoMacroDualWide = 2
}

/// Recognition and camera behavior options.
@objcMembers
public final class CGScanOptions: NSObject, NSCopying {
    /// Enabled symbologies as `NSNumber` wrapping `CGScanSymbology.rawValue`. Empty enables all default symbologies.
    public var enabledSymbologies: [NSNumber] = []

    /// Camera lens selection strategy. Default is `.autoMacroDualWide`.
    public var lensPreference: CGScanCameraLensPreference = .autoMacroDualWide

    /// Enable smooth automatic zoom for small or distant codes. Default is `true`.
    public var enableAutoZoom: Bool = true

    /// Enable two-finger pinch gesture for continuous zoom (1x to 4x). Default is `true`.
    public var enablePinchToZoom: Bool = true

    /// Enable double-tap gesture on the camera preview to toggle between 1x and 4x zoom. Default is `true`.
    public var enableDoubleTapToZoom: Bool = true

    /// Freeze the frame and present interactive dot selection when multiple codes appear simultaneously. Default is `true`.
    public var enableMultiCodeSelection: Bool = true

    /// Continue scanning without automatically stopping or freezing when codes are decoded. Default is `false`.
    public var enableContinuousScanning: Bool = false

    /// Minimum deduplication interval in seconds for identical payloads in continuous scanning mode (`<= 0` disables deduplication). Default is `1.5`.
    public var continuousDeduplicationInterval: TimeInterval = 1.5

    /// Include detected but not-yet-decoded candidate QR boxes in `CGScanResult.codes` (useful for custom video stream auto-zoom). Default is `false`.
    public var includeUndecodedCandidates: Bool = false

    internal let callbackQueue: DispatchQueue? = nil

    /// Creates a new instance initialized with recommended defaults.
    public static func defaultOptions() -> CGScanOptions {
        CGScanOptions()
    }

    public func copy(with zone: NSZone? = nil) -> Any {
        let copy = CGScanOptions()
        copy.enabledSymbologies = enabledSymbologies
        copy.lensPreference = lensPreference
        copy.enableAutoZoom = enableAutoZoom
        copy.enablePinchToZoom = enablePinchToZoom
        copy.enableDoubleTapToZoom = enableDoubleTapToZoom
        copy.enableMultiCodeSelection = enableMultiCodeSelection
        copy.enableContinuousScanning = enableContinuousScanning
        copy.continuousDeduplicationInterval = continuousDeduplicationInterval
        copy.includeUndecodedCandidates = includeUndecodedCandidates
        return copy
    }

    internal var resolvedSymbologies: Set<CGScanSymbology> {
        guard !enabledSymbologies.isEmpty else {
            return Set(CGScanSymbology.allCases.filter { $0 != .unknown })
        }
        return Set(enabledSymbologies.compactMap { CGScanSymbology(rawValue: $0.intValue) }.filter { $0 != .unknown })
    }

    internal var shouldRunQREngine: Bool {
        resolvedSymbologies.contains(.qr)
    }
}
