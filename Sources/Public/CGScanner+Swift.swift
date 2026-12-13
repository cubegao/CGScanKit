//
//  CGScanner+Swift.swift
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
import UIKit

public extension CGScanner {

    /// Decodes codes from a static `UIImage` using Swift `async/await`.
    /// - Parameters:
    ///   - image: Source image to scan.
    ///   - options: Optional scan options (`nil` uses `defaultOptions`).
    /// - Returns: A `CGScanResult` containing all decoded codes.
    @nonobjc
    func decode(image: UIImage, options: CGScanOptions? = nil) async throws -> CGScanResult {
        try await withCheckedThrowingContinuation { continuation in
            decode(image: image, options: options) { result, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let result {
                    continuation.resume(returning: result)
                } else {
                    continuation.resume(throwing: CGScanError.engineFailure())
                }
            }
        }
    }

    /// Presents the built-in scanner UI and suspends until a code is scanned or the user cancels.
    /// - Parameters:
    ///   - viewController: Host view controller presenting the scanner.
    ///   - uiConfig: Optional UI overrides (`nil` uses `defaultUIConfig`).
    ///   - options: Optional scan options (`nil` uses `defaultOptions`).
    /// - Returns: A `CGScanResult` containing the confirmed or selected code.
    @nonobjc
    @MainActor
    func presentScanner(from viewController: UIViewController,
                        uiConfig: CGScanUIConfig? = nil,
                        options: CGScanOptions? = nil) async throws -> CGScanResult {
        try await withCheckedThrowingContinuation { continuation in
            presentScanner(from: viewController, uiConfig: uiConfig, options: options) { result, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let result {
                    continuation.resume(returning: result)
                } else {
                    continuation.resume(throwing: CGScanError.cancelled())
                }
            }
        }
    }
}

public extension CGScanOptions {

    /// Swift-native strongly-typed symbology set backed by `enabledSymbologies`.
    @nonobjc
    var symbologies: Set<CGScanSymbology> {
        get { resolvedSymbologies }
        set {
            enabledSymbologies = newValue
                .filter { $0 != .unknown }
                .sorted { $0.rawValue < $1.rawValue }
                .map { NSNumber(value: $0.rawValue) }
        }
    }
}

public extension CGScanCode {

    /// Swift-native corner vertices in pixel coordinates.
    @nonobjc
    var points: [CGPoint] {
        cornerPoints.map(\.cgPointValue)
    }
}
