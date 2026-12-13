//
//  CGScanDecoder.swift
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

import CoreMedia
import CoreVideo
import Foundation
import UIKit

internal final class CGScanDecoder {

    private let optionsLock = UnfairLock()
    private var defaultOptions: CGScanOptions
    private let engine = ScanEngine()

    init(options: CGScanOptions? = nil) {
        self.defaultOptions = (options?.copy() as? CGScanOptions) ?? .defaultOptions()
    }

    func prewarm() {
        engine.prewarm()
    }

    func releaseIdleResources() {
        engine.releaseIdleResources()
    }

    func decode(image: UIImage, options: CGScanOptions?, completion: @escaping CGScanCompletion) {
        let effective = resolveOptions(options)
        engine.decode(image: image, options: effective, completion: completion)
    }

    func decode(sampleBuffer: CMSampleBuffer, options: CGScanOptions?, completion: @escaping CGScanCompletion) {
        let effective = resolveOptions(options)
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            let queue = effective.callbackQueue ?? .main
            queue.async {
                completion(nil, CGScanError.invalidInput("CMSampleBuffer does not contain a CVPixelBuffer."))
            }
            return
        }
        engine.decode(pixelBuffer: pixelBuffer, options: effective, completion: completion)
    }

    func decode(pixelBuffer: CVPixelBuffer, options: CGScanOptions?, completion: @escaping CGScanCompletion) {
        let effective = resolveOptions(options)
        engine.decode(pixelBuffer: pixelBuffer, options: effective, completion: completion)
    }

    private func resolveOptions(_ override: CGScanOptions?) -> CGScanOptions {
        if let copied = override?.copy() as? CGScanOptions {
            return copied
        }
        return optionsLock.withLock {
            (defaultOptions.copy() as? CGScanOptions) ?? .defaultOptions()
        }
    }
}
