//
//  ScanEnhancementPlugin.swift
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
import CoreVideo
import Foundation

internal struct ScanPluginCandidate {
    let code: CGScanCode
    let confidence: Float
}

internal protocol ScanEnhancementPlugin: AnyObject {
    func decode(pixelBuffer: CVPixelBuffer, symbologies: Set<CGScanSymbology>) -> [ScanPluginCandidate]

    func decode(cgImage: CGImage, symbologies: Set<CGScanSymbology>) -> [ScanPluginCandidate]

    func releaseIdleResources()
}
