//
//  CGScanLocalization.swift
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

internal enum CGScanL10n {
    private static let bundle: Bundle = {
        #if SWIFT_PACKAGE
        return Bundle.module
        #else
        let frameworkBundle = Bundle(for: CGScanner.self)
        if let url = frameworkBundle.url(forResource: "CGScanKit", withExtension: "bundle"),
           let resourceBundle = Bundle(url: url) {
            return resourceBundle
        }
        return frameworkBundle
        #endif
    }()

    static func string(_ key: String, fallback: String) -> String {
        let value = bundle.localizedString(forKey: key, value: nil, table: "CGScanKit")
        return value == key ? fallback : value
    }

    static var scanTips: String {
        string("cgscan.tips.default", fallback: "Align QR code or barcode within frame")
    }

    static var multiCodeTips: String {
        string("cgscan.tips.multicode", fallback: "Tap a dot to select a code")
    }

    static var cancel: String {
        string("cgscan.action.cancel", fallback: "Cancel")
    }

    static var done: String {
        string("cgscan.action.done", fallback: "Done")
    }

    static var settings: String {
        string("cgscan.action.settings", fallback: "Settings")
    }

    static var continueScanning: String {
        string("cgscan.action.continue", fallback: "Continue")
    }

    static var torchTurnOn: String {
        string("cgscan.torch.turn_on", fallback: "Tap to turn on")
    }

    static var torchTurnOff: String {
        string("cgscan.torch.turn_off", fallback: "Tap to turn off")
    }

    static var cameraPermissionTitle: String {
        string("cgscan.permission.camera.title", fallback: "Camera Access Required")
    }

    static var cameraPermissionMessage: String {
        string("cgscan.permission.camera.message", fallback: "Please allow camera access in Settings to scan codes.")
    }

    static var noCodeTitle: String {
        string("cgscan.photo.nocode.title", fallback: "No Code Detected")
    }

    static var noCodeMessage: String {
        string("cgscan.photo.nocode.message", fallback: "Please try again with a clearer image.")
    }

    static var errorCancelled: String {
        string("cgscan.error.cancelled", fallback: "Scanning was cancelled by the user.")
    }

    static var errorInvalidInput: String {
        string("cgscan.error.invalid_input", fallback: "Invalid image or video buffer.")
    }

    static var errorUnsupportedFormat: String {
        string("cgscan.error.unsupported_format", fallback: "Unsupported pixel buffer format. Expected NV12, 32BGRA, or OneComponent8.")
    }

    static var errorEngineFailure: String {
        string("cgscan.error.engine_failure", fallback: "Failed to initialize scan engine.")
    }

    static var errorCameraPermissionDenied: String {
        string("cgscan.error.camera_denied", fallback: "Camera permission denied or restricted.")
    }

    static var errorCameraUnavailable: String {
        string("cgscan.error.camera_unavailable", fallback: "Camera device is unavailable.")
    }
}
