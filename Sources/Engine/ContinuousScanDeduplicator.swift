//
//  ContinuousScanDeduplicator.swift
//  CGScanKit
//
//  Created by cubegao on 2026/12/26.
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

/// Time-window deduplicator for continuous scanning mode.
/// Ensures repeated frames containing the same payload are throttled by `interval`,
/// while allowing distinct codes in the same frame through immediately.
internal final class ContinuousScanDeduplicator {

    let interval: TimeInterval
    private var lastReportedAt: [String: TimeInterval] = [:]

    init(interval: TimeInterval) {
        self.interval = interval
    }

    func filter(_ codes: [CGScanCode], now: TimeInterval) -> [CGScanCode] {
        var emitted: [CGScanCode] = []
        emitted.reserveCapacity(codes.count)
        var seenInBatch = Set<String>()

        for code in codes {
            guard code.isDecoded, let key = code.contentKey else { continue }
            guard seenInBatch.insert(key).inserted else { continue }

            if interval > 0, let previous = lastReportedAt[key], (now - previous) < interval {
                continue
            }

            if interval > 0 {
                lastReportedAt[key] = now
            }
            emitted.append(code)
        }

        if interval > 0, lastReportedAt.count > 64 {
            let retention = max(interval * 4.0, 10.0)
            lastReportedAt = lastReportedAt.filter { (now - $0.value) <= retention }
        }

        return emitted
    }

    func reset() {
        lastReportedAt.removeAll()
    }
}
