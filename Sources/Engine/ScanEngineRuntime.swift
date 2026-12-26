//
//  ScanEngineRuntime.swift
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

import CGScanCore
import CoreImage
import Foundation

/// Process-wide shared runtime holding heavy decoding resources (NCNN QR bridge, Vision plugin,
/// GPU CIContext, and serial execution queues) so `CGScanner.shared.prewarm()` benefits every
/// `CGScannerViewController`, `CGScanSession`, and `CGScanDecoder` without duplicating model memory.
internal final class ScanEngineRuntime {

    static let shared = ScanEngineRuntime()

    private let qrBridgeLock = UnfairLock()
    private var qrBridge: CGScanQRBridge?

    let enhancementPlugin: ScanEnhancementPlugin
    let ciContext: CIContext

    let coordinatorQueue = DispatchQueue(label: "com.cgscankit.engine.coordinator", qos: .userInitiated)
    let qrQueue = DispatchQueue(label: "com.cgscankit.engine.qr", qos: .userInitiated)
    let visionQueue = DispatchQueue(label: "com.cgscankit.engine.vision", qos: .userInitiated)

    init(enhancementPlugin: ScanEnhancementPlugin = VisionEnhancementPlugin(),
         ciContext: CIContext = CIContext(options: [.useSoftwareRenderer: false])) {
        self.enhancementPlugin = enhancementPlugin
        self.ciContext = ciContext
    }

    var isQRBridgeLoaded: Bool {
        qrBridgeLock.withLock { qrBridge != nil }
    }

    func prewarm(completion: (() -> Void)? = nil) {
        qrQueue.async { [weak self] in
            _ = self?.ensureQRBridge()
            completion?()
        }
    }

    func ensureQRBridge() -> CGScanQRBridge? {
        qrBridgeLock.withLock {
            if let existing = qrBridge {
                return existing
            }
            let created = CGScanQRBridge()
            qrBridge = created
            return created
        }
    }

    func releaseIdleResources() {
        qrBridgeLock.withLock {
            qrBridge = nil
        }
        enhancementPlugin.releaseIdleResources()
    }
}
