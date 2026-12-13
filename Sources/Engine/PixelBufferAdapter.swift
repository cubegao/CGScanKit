//
//  PixelBufferAdapter.swift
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
import CoreImage
import CoreVideo
import UIKit

internal enum PixelBufferAdapter {

    static func isSupportedPixelFormat(_ pixelBuffer: CVPixelBuffer) -> Bool {
        switch CVPixelBufferGetPixelFormatType(pixelBuffer) {
        case kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
             kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
             kCVPixelFormatType_32BGRA,
             kCVPixelFormatType_OneComponent8:
            return true
        default:
            return false
        }
    }

    static func normalizedCGImage(from image: UIImage,
                                  maxDimension: CGFloat,
                                  ciContext: CIContext) -> (cgImage: CGImage, wasDownscaled: Bool)? {
        let baseCGImage: CGImage?
        if let cg = image.cgImage {
            baseCGImage = cg
        } else if let ci = image.ciImage {
            baseCGImage = ciContext.createCGImage(ci, from: ci.extent)
        } else {
            baseCGImage = nil
        }

        guard let sourceCG = baseCGImage else { return nil }
        let rawWidth = CGFloat(sourceCG.width)
        let rawHeight = CGFloat(sourceCG.height)
        guard rawWidth > 0, rawHeight > 0 else { return nil }

        let orientation = image.imageOrientation
        let isSideways: Bool = {
            switch orientation {
            case .left, .leftMirrored, .right, .rightMirrored:
                return true
            default:
                return false
            }
        }()

        let uprightWidth = isSideways ? rawHeight : rawWidth
        let uprightHeight = isSideways ? rawWidth : rawHeight
        let longestSide = max(uprightWidth, uprightHeight)

        let scale: CGFloat
        let wasDownscaled: Bool
        if maxDimension > 0, longestSide > maxDimension {
            scale = maxDimension / longestSide
            wasDownscaled = true
        } else {
            scale = 1.0
            wasDownscaled = false
        }

        if orientation == .up, !wasDownscaled {
            return (sourceCG, false)
        }

        let targetSize = CGSize(width: max(1, (uprightWidth * scale).rounded()),
                                height: max(1, (uprightHeight * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        guard let outputCG = rendered.cgImage else { return nil }
        return (outputCG, wasDownscaled)
    }

    static func makeUIImage(from pixelBuffer: CVPixelBuffer, ciContext: CIContext) -> UIImage? {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return nil }
        return UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)
    }
}
