//
//  ScanDebugOverlayView.swift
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

import UIKit

internal struct CGScanOverlayMarker {
    let code: CGScanCode
    let viewRect: CGRect
    let viewCorners: [CGPoint]
}

internal final class ScanDebugOverlayView: UIView {

    private var markers: [CGScanOverlayMarker] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        isOpaque = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(markers: [CGScanOverlayMarker]) {
        self.markers = markers
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), !markers.isEmpty else { return }

        for marker in markers {
            let code = marker.code
            let boxRect = marker.viewRect
            let isDecoded = code.isDecoded
            let color: UIColor = isDecoded ? .systemGreen : .systemYellow

            context.saveGState()
            let shapePath = UIBezierPath()
            if marker.viewCorners.count >= 4 {
                shapePath.move(to: marker.viewCorners[0])
                for point in marker.viewCorners.dropFirst() {
                    shapePath.addLine(to: point)
                }
                shapePath.close()
            } else {
                shapePath.append(UIBezierPath(rect: boxRect))
            }

            color.withAlphaComponent(isDecoded ? 0.16 : 0.12).setFill()
            shapePath.fill()

            color.setStroke()
            shapePath.lineWidth = isDecoded ? 2.5 : 2.0
            shapePath.lineJoinStyle = .round
            if !isDecoded {
                let pattern: [CGFloat] = [6, 4]
                shapePath.setLineDash(pattern, count: pattern.count, phase: 0)
            }
            shapePath.stroke()

            if marker.viewCorners.count >= 4 {
                let dotRadius: CGFloat = isDecoded ? 3.5 : 3.0
                for pt in marker.viewCorners {
                    let dotRect = CGRect(x: pt.x - dotRadius,
                                         y: pt.y - dotRadius,
                                         width: dotRadius * 2,
                                         height: dotRadius * 2)
                    let dotPath = UIBezierPath(ovalIn: dotRect)
                    color.setFill()
                    dotPath.fill()
                    UIColor.white.withAlphaComponent(0.9).setStroke()
                    dotPath.lineWidth = 1.2
                    dotPath.stroke()
                }
            }
            context.restoreGState()

            let pxW = Int(code.pixelRect.width.rounded())
            let pxH = Int(code.pixelRect.height.rounded())
            let sizeTag = "\(pxW)×\(pxH)px"
            let labelText: String
            if isDecoded, let text = code.text, !text.isEmpty {
                let preview = text.count > 6 ? String(text.prefix(6)) + "..." : text
                labelText = "\(code.symbologyName) · \(sizeTag) | \(preview)"
            } else {
                labelText = "\(code.symbologyName) · \(sizeTag)"
            }

            drawBadge(labelText,
                      above: boxRect,
                      backgroundColor: color.withAlphaComponent(0.88),
                      textColor: isDecoded ? .white : .black)
        }
    }

    private func drawBadge(_ text: String,
                           above boxRect: CGRect,
                           backgroundColor: UIColor,
                           textColor: UIColor) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: textColor
        ]
        let nsText = text as NSString
        let textSize = nsText.size(withAttributes: attributes)
        let padX: CGFloat = 6
        let padY: CGFloat = 3
        let badgeWidth = min(textSize.width + padX * 2, max(40, bounds.width - 12))
        let badgeHeight = textSize.height + padY * 2

        let originX = max(6, min(boxRect.minX, bounds.width - badgeWidth - 6))
        let originY = boxRect.minY - badgeHeight - 4 >= 6
            ? boxRect.minY - badgeHeight - 4
            : min(boxRect.maxY + 4, bounds.height - badgeHeight - 6)

        let badgeRect = CGRect(x: originX, y: originY, width: badgeWidth, height: badgeHeight)
        let path = UIBezierPath(roundedRect: badgeRect, cornerRadius: 4)
        backgroundColor.setFill()
        path.fill()

        let drawRect = CGRect(x: badgeRect.minX + padX,
                              y: badgeRect.minY + padY,
                              width: badgeWidth - padX * 2,
                              height: textSize.height)
        nsText.draw(in: drawRect, withAttributes: attributes)
    }
}
