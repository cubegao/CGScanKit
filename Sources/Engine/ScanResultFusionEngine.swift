//
//  ScanResultFusionEngine.swift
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
import Foundation

internal enum ScanResultFusionEngine {

    private static let overlapMargin: CGFloat = 0.015

    static func fuse(coreQRCodes: [CGScanCode],
                     visionCandidates: [ScanPluginCandidate]) -> [CGScanCode] {
        let qrCandidates = coreQRCodes.filter { !$0.isDecoded }
        let coreDecodedQR = coreQRCodes.filter {
            $0.isDecoded && $0.symbology == .qr && !normalizeText($0.text, isQR: true).isEmpty
        }

        let visionDecoded = visionCandidates
            .map(\.code)
            .filter { $0.isDecoded && !normalizeText($0.text, isQR: $0.symbology == .qr).isEmpty }

        let visionQR = visionDecoded.filter { $0.symbology == .qr }
        let visionBarcodes = deduplicateSingleEngine(visionDecoded.filter { $0.symbology != .qr })

        let fusedQR = fuseQR(core: coreDecodedQR, vision: visionQR)
        let allDecoded = fusedQR + visionBarcodes

        let remainingCandidates = pruneCandidates(qrCandidates, coveredBy: allDecoded)
        return allDecoded + remainingCandidates
    }

    static func consolidateFrozenCodes(_ codes: [CGScanCode]) -> [CGScanCode] {
        var output: [CGScanCode] = []
        output.reserveCapacity(codes.count)

        for code in codes {
            let isQR = code.symbology == .qr
            guard code.isDecoded, !normalizeText(code.text, isQR: isQR).isEmpty else { continue }

            if let idx = output.firstIndex(where: { existing in
                isSamePayload(existing, code) &&
                    (isCenterInsideExpanded(existing.normalizedRect, code.normalizedRect, margin: 0.025)
                        || isSpatiallySameRect(existing.normalizedRect, code.normalizedRect))
            }) {
                if rectArea(code.normalizedRect) > rectArea(output[idx].normalizedRect) {
                    output[idx] = code
                }
                continue
            }

            if isQR,
               let idx = output.firstIndex(where: { existing in
                   existing.symbology == .qr &&
                       isCenterInsideExpanded(existing.normalizedRect, code.normalizedRect, margin: overlapMargin)
               }) {
                let existingText = normalizeText(output[idx].text, isQR: true)
                let incomingText = normalizeText(code.text, isQR: true)
                if !isTextClean(existingText) && isTextClean(incomingText) {
                    output[idx] = code
                }
                continue
            }

            output.append(code)
        }

        return output
    }

    static func allShareSamePayload(_ codes: [CGScanCode]) -> Bool {
        guard let first = codes.first else { return false }
        return codes.dropFirst().allSatisfy { isSamePayload(first, $0) }
    }

    private static func fuseQR(core: [CGScanCode], vision: [CGScanCode]) -> [CGScanCode] {
        let uniqueCore = deduplicateSingleEngine(core)
        let uniqueVision = deduplicateSingleEngine(vision)

        if uniqueCore.isEmpty { return uniqueVision }
        if uniqueVision.isEmpty { return uniqueCore }

        var output = uniqueCore

        var coreCountByText: [String: Int] = [:]
        for coreCode in uniqueCore {
            coreCountByText[normalizeText(coreCode.text, isQR: true), default: 0] += 1
        }

        var visionGroupedByText: [String: [CGScanCode]] = [:]
        var visionOrderKeys: [String] = []
        for vCode in uniqueVision {
            let text = normalizeText(vCode.text, isQR: true)
            if visionGroupedByText[text] == nil {
                visionOrderKeys.append(text)
            }
            visionGroupedByText[text, default: []].append(vCode)
        }

        for text in visionOrderKeys {
            guard let vList = visionGroupedByText[text] else { continue }
            let coreCount = coreCountByText[text] ?? 0

            if coreCount > 0 {
                if let coreIdx = output.firstIndex(where: {
                    normalizeText($0.text, isQR: true) == text && $0.cornerPoints.count < 4
                }), let vWithCorners = vList.first(where: { $0.cornerPoints.count >= 4 }) {
                    output[coreIdx] = vWithCorners
                }
                if vList.count <= coreCount {
                    continue
                }
                for extraV in vList.dropFirst(coreCount) {
                    let overlapsExisting = output.contains {
                        isCenterInsideExpanded($0.normalizedRect, extraV.normalizedRect, margin: overlapMargin)
                            || isSpatiallySameRect($0.normalizedRect, extraV.normalizedRect)
                    }
                    if !overlapsExisting {
                        output.append(extraV)
                    }
                }
            } else {
                for vCode in vList {
                    if let conflictIdx = output.firstIndex(where: {
                        isCenterInsideExpanded($0.normalizedRect, vCode.normalizedRect, margin: overlapMargin)
                    }) {
                        let existingText = normalizeText(output[conflictIdx].text, isQR: true)
                        if !isTextClean(existingText) && isTextClean(text) {
                            output[conflictIdx] = vCode
                        }
                    } else {
                        output.append(vCode)
                    }
                }
            }
        }

        return output
    }

    private static func pruneCandidates(_ candidates: [CGScanCode],
                                        coveredBy decoded: [CGScanCode]) -> [CGScanCode] {
        guard !candidates.isEmpty, !decoded.isEmpty else { return candidates }
        return candidates.filter { cand in
            !decoded.contains { code in
                isCenterInsideExpanded(code.normalizedRect, cand.normalizedRect, margin: overlapMargin)
            }
        }
    }

    private static func deduplicateSingleEngine(_ codes: [CGScanCode]) -> [CGScanCode] {
        var output: [CGScanCode] = []
        output.reserveCapacity(codes.count)
        for code in codes {
            let isDup = output.contains { existing in
                isSamePayload(existing, code) &&
                    (isCenterInsideExpanded(existing.normalizedRect, code.normalizedRect, margin: overlapMargin)
                        || isSpatiallySameRect(existing.normalizedRect, code.normalizedRect))
            }
            if !isDup {
                output.append(code)
            }
        }
        return output
    }

    private static func normalizeText(_ text: String?, isQR: Bool) -> String {
        guard var cleaned = text else { return "" }
        while cleaned.last == "\0" {
            cleaned.removeLast()
        }
        if isQR {
            cleaned = cleaned.replacingOccurrences(of: "\r\n", with: "\n")
        }
        return cleaned
    }

    private static func isSamePayload(_ lhs: CGScanCode, _ rhs: CGScanCode) -> Bool {
        guard lhs.symbology == rhs.symbology else { return false }
        let isQR = lhs.symbology == .qr
        let a = normalizeText(lhs.text, isQR: isQR)
        let b = normalizeText(rhs.text, isQR: isQR)
        return !a.isEmpty && a == b
    }

    private static func isTextClean(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        if text.contains("\u{FFFD}") { return false }
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if v < 0x20 && v != 0x09 && v != 0x0A && v != 0x0D {
                return false
            }
        }
        return true
    }

    private static func rectArea(_ rect: CGRect) -> CGFloat {
        guard !rect.isNull, rect.width > 0, rect.height > 0 else { return 0 }
        return rect.width * rect.height
    }

    private static func center(of rect: CGRect) -> CGPoint {
        CGPoint(x: rect.midX, y: rect.midY)
    }

    private static func isCenterInsideExpanded(_ lhs: CGRect, _ rhs: CGRect, margin: CGFloat) -> Bool {
        let expandedL = lhs.insetBy(dx: -margin, dy: -margin)
        let expandedR = rhs.insetBy(dx: -margin, dy: -margin)
        return expandedL.contains(center(of: rhs)) || expandedR.contains(center(of: lhs))
    }

    private static func isSpatiallySameRect(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        let dx = lhs.midX - rhs.midX
        let dy = lhs.midY - rhs.midY
        if hypot(dx, dy) < 0.08 {
            return true
        }
        let inter = lhs.intersection(rhs)
        guard !inter.isNull, inter.width > 0, inter.height > 0 else { return false }
        let interArea = inter.width * inter.height
        let unionArea = rectArea(lhs) + rectArea(rhs) - interArea
        guard unionArea > 0 else { return false }
        return (interArea / unionArea) > 0.30
    }
}
