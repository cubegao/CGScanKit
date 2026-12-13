//
//  CGScanResult.swift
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

/// Supported barcode and 2D code symbologies.
@objc public enum CGScanSymbology: Int, CaseIterable {
    /// Unknown symbology.
    case unknown = 0
    /// QR Code.
    case qr = 1
    /// EAN-13 barcode.
    case ean13 = 2
    /// EAN-8 barcode.
    case ean8 = 3
    /// Code 128 barcode.
    case code128 = 4
    /// Code 39 barcode.
    case code39 = 5
    /// Code 93 barcode.
    case code93 = 6
    /// UPC-E barcode.
    case upce = 7
    /// ITF-14 barcode.
    case itf14 = 8
    /// PDF417 stacked 2D code.
    case pdf417 = 9
    /// Data Matrix 2D code.
    case dataMatrix = 10
    /// Aztec 2D code.
    case aztec = 11
    /// Codabar barcode.
    case codabar = 12

    /// Human-readable display name of the symbology.
    public var displayName: String {
        switch self {
        case .unknown: return "Unknown"
        case .qr: return "QR"
        case .ean13: return "EAN-13"
        case .ean8: return "EAN-8"
        case .code128: return "Code 128"
        case .code39: return "Code 39"
        case .code93: return "Code 93"
        case .upce: return "UPC-E"
        case .itf14: return "ITF-14"
        case .pdf417: return "PDF417"
        case .dataMatrix: return "Data Matrix"
        case .aztec: return "Aztec"
        case .codabar: return "Codabar"
        }
    }
}

/// Immutable representation of a single detected code.
@objcMembers
public final class CGScanCode: NSObject {
    /// Decoded payload string.
    public let text: String?
    /// Detected symbology type.
    public let symbology: CGScanSymbology
    /// Human-readable symbology name.
    public var symbologyName: String { symbology.displayName }
    /// Normalized bounding box in top-left origin coordinate space (`0.0...1.0`).
    public let normalizedRect: CGRect
    /// Pixel bounding box in top-left origin coordinate space.
    public let pixelRect: CGRect
    /// Corner vertices in pixel coordinates (`NSValue` wrapping `CGPoint`).
    public let cornerPoints: [NSValue]
    /// Source image dimensions in pixels.
    public let imageSize: CGSize
    /// Whether the code payload was successfully decoded (`false` for undecoded candidate bounding boxes).
    public let isDecoded: Bool

    internal init(text: String?,
                  symbology: CGScanSymbology,
                  isDecoded: Bool,
                  normalizedRect: CGRect,
                  pixelRect: CGRect,
                  cornerPoints: [NSValue],
                  imageSize: CGSize) {
        self.text = text
        self.symbology = symbology
        self.isDecoded = isDecoded
        self.normalizedRect = normalizedRect
        self.pixelRect = pixelRect
        self.cornerPoints = cornerPoints
        self.imageSize = imageSize
        super.init()
    }

    internal var contentKey: String? {
        guard isDecoded, let text, !text.isEmpty else { return nil }
        return "\(symbology.rawValue)|\(text)"
    }
}

/// Immutable result of a single scan or decode operation.
@objcMembers
public final class CGScanResult: NSObject {
    /// All detected codes (contains undecoded candidates only when `CGScanOptions.includeUndecodedCandidates` is enabled).
    public let codes: [CGScanCode]
    /// Elapsed decode duration in milliseconds.
    public let elapsedMs: Double
    /// Suggested relative zoom-in multiplier for the current video frame (`1.0` means no zoom needed; `> 1.0` suggests scaling the current camera zoom factor).
    public let recommendedZoomScale: CGFloat

    /// Convenience accessor for the first decoded payload string.
    public var firstText: String? {
        codes.first(where: { $0.isDecoded })?.text
    }

    /// Convenience accessor for decoded entries only.
    public var decodedCodes: [CGScanCode] {
        codes.filter(\.isDecoded)
    }

    /// Convenience accessor for detected-but-undecoded candidate boxes only.
    public var candidateCodes: [CGScanCode] {
        codes.filter { !$0.isDecoded }
    }

    internal init(codes: [CGScanCode], elapsedMs: Double, recommendedZoomScale: CGFloat = 1.0) {
        self.codes = codes
        self.elapsedMs = elapsedMs
        self.recommendedZoomScale = max(1.0, recommendedZoomScale)
        super.init()
    }
}

/// Standard Swift & Objective-C completion callback signature.
public typealias CGScanCompletion = (CGScanResult?, Error?) -> Void
