//
//  CoordinateMapper.swift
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

internal enum CoordinateMapper {

    static func normalized(pixelRect: CGRect, imageSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let rect = CGRect(x: pixelRect.minX / imageSize.width,
                          y: pixelRect.minY / imageSize.height,
                          width: pixelRect.width / imageSize.width,
                          height: pixelRect.height / imageSize.height)
        return rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    static func normalized(visionRect: CGRect) -> CGRect {
        CGRect(x: visionRect.minX,
               y: 1.0 - visionRect.maxY,
               width: visionRect.width,
               height: visionRect.height)
    }

    static func pixelPoint(visionPoint: CGPoint, imageSize: CGSize) -> CGPoint {
        CGPoint(x: visionPoint.x * imageSize.width,
                y: (1.0 - visionPoint.y) * imageSize.height)
    }

    static func aspectFillRect(normalizedRect: CGRect, imageSize: CGSize, viewSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              viewSize.width > 0, viewSize.height > 0 else { return .zero }
        let scale = max(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let displayedWidth = imageSize.width * scale
        let displayedHeight = imageSize.height * scale
        let offsetX = (displayedWidth - viewSize.width) / 2
        let offsetY = (displayedHeight - viewSize.height) / 2
        return CGRect(x: normalizedRect.minX * displayedWidth - offsetX,
                      y: normalizedRect.minY * displayedHeight - offsetY,
                      width: normalizedRect.width * displayedWidth,
                      height: normalizedRect.height * displayedHeight)
    }

    static func aspectFillPoint(pixelPoint: CGPoint, imageSize: CGSize, viewSize: CGSize) -> CGPoint {
        guard imageSize.width > 0, imageSize.height > 0,
              viewSize.width > 0, viewSize.height > 0 else { return .zero }
        let scale = max(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let displayedWidth = imageSize.width * scale
        let displayedHeight = imageSize.height * scale
        let offsetX = (displayedWidth - viewSize.width) / 2
        let offsetY = (displayedHeight - viewSize.height) / 2
        return CGPoint(x: pixelPoint.x * scale - offsetX,
                       y: pixelPoint.y * scale - offsetY)
    }

    static func aspectFitRect(normalizedRect: CGRect, imageSize: CGSize, viewSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              viewSize.width > 0, viewSize.height > 0 else { return .zero }
        let scale = min(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let displayedWidth = imageSize.width * scale
        let displayedHeight = imageSize.height * scale
        let offsetX = (viewSize.width - displayedWidth) / 2
        let offsetY = (viewSize.height - displayedHeight) / 2
        return CGRect(x: normalizedRect.minX * displayedWidth + offsetX,
                      y: normalizedRect.minY * displayedHeight + offsetY,
                      width: normalizedRect.width * displayedWidth,
                      height: normalizedRect.height * displayedHeight)
    }
}
