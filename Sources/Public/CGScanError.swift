//
//  CGScanError.swift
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

import Foundation

/// Error codes returned by CGScanKit.
@objc public enum CGScanErrorCode: Int {
    /// User dismissed or cancelled the scanner UI.
    case cancelled = 1001
    /// The provided `UIImage`, `CMSampleBuffer`, or `CVPixelBuffer` is invalid or empty.
    case invalidInput = 2001
    /// The pixel buffer format is unsupported (supports NV12, 32BGRA, and 8-bit Gray).
    case unsupportedPixelFormat = 2002
    /// The underlying scan engine failed to initialize or execute.
    case engineFailure = 2003
    /// Camera access permission was denied or restricted.
    case cameraPermissionDenied = 3001
    /// Camera hardware is unavailable or session configuration failed.
    case cameraUnavailable = 3002
}

/// Strongly-typed Swift error bridged to `NSError` with domain `CGScanner.errorDomain`.
public struct CGScanError: LocalizedError, CustomNSError, Equatable {
    /// Machine-readable error code.
    public let code: CGScanErrorCode
    /// Localized human-readable error message.
    public let message: String

    internal init(code: CGScanErrorCode, message: String) {
        self.code = code
        self.message = message
    }

    public static var errorDomain: String { CGScanner.errorDomain }
    public var errorCode: Int { code.rawValue }
    public var errorDescription: String? { message }
    public var errorUserInfo: [String: Any] { [NSLocalizedDescriptionKey: message] }

    internal static func cancelled() -> CGScanError {
        CGScanError(code: .cancelled, message: CGScanL10n.errorCancelled)
    }

    internal static func invalidInput(_ detail: String? = nil) -> CGScanError {
        CGScanError(code: .invalidInput, message: detail ?? CGScanL10n.errorInvalidInput)
    }

    internal static func unsupportedPixelFormat(_ detail: String? = nil) -> CGScanError {
        CGScanError(code: .unsupportedPixelFormat, message: detail ?? CGScanL10n.errorUnsupportedFormat)
    }

    internal static func engineFailure(_ detail: String? = nil) -> CGScanError {
        CGScanError(code: .engineFailure, message: detail ?? CGScanL10n.errorEngineFailure)
    }

    internal static func cameraPermissionDenied() -> CGScanError {
        CGScanError(code: .cameraPermissionDenied, message: CGScanL10n.errorCameraPermissionDenied)
    }

    internal static func cameraUnavailable(_ detail: String? = nil) -> CGScanError {
        CGScanError(code: .cameraUnavailable, message: detail ?? CGScanL10n.errorCameraUnavailable)
    }
}
