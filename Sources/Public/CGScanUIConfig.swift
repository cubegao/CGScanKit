//
//  CGScanUIConfig.swift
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

/// Presentation transition style used by `CGScanner.shared.presentScanner`.
@objc public enum CGScanPresentationStyle: Int {
    /// Present the scanner full-screen modally (default).
    case fullScreenModal = 0
    /// Push onto the presenter's `UINavigationController` if available, falling back to full-screen modal.
    case push = 1
}

/// Appearance configuration for `CGScannerViewController`.
@objcMembers
public final class CGScanUIConfig: NSObject, NSCopying {
    /// Whether the built-in top navigation bar is hidden. Default is `false`.
    public var isNavigationBarHidden: Bool = false

    /// Background color of the built-in top navigation bar. Default is `.clear` (transparent).
    public var navigationBarBackgroundColor: UIColor = .clear

    /// Title text displayed in the top navigation bar. Default is `""` (empty).
    public var navigationBarTitle: String = ""

    /// Color of the navigation bar title text. Default is `.white`.
    public var navigationBarTitleColor: UIColor = .white

    /// Tint color of the top-left back chevron button. Default is `.white`.
    public var backButtonTintColor: UIColor = .white

    /// Whether the status bar is hidden while scanning. Default is `false`.
    public var isStatusBarHidden: Bool = false

    /// Transition style when launched via `CGScanner.shared.presentScanner`. Default is `.fullScreenModal`.
    public var presentationStyle: CGScanPresentationStyle = .fullScreenModal

    /// Hint text shown above the bottom controls. Localized automatically (`en`, `zh-Hans`, `ja`).
    public var scanTips: String = CGScanL10n.scanTips

    /// Color of `scanTips` text. Default is `.white`.
    public var scanTipsColor: UIColor = .white

    /// Accent color used for the scan line, low-light torch highlight, and confirmation/multi-code dots. Default is `#07C160`.
    public var accentColor: UIColor = UIColor(red: 7.0 / 255.0, green: 193.0 / 255.0, blue: 96.0 / 255.0, alpha: 1.0)

    /// Whether to display the animated scan laser line. Default is `true`.
    public var showsScanLineAnimation: Bool = true

    /// Whether to display the bottom torch toggle button. Default is `true`.
    public var showsTorchButton: Bool = true

    /// Whether to display the photo library button (`PHPickerViewController`). Default is `true`.
    public var showsPhotoLibraryButton: Bool = true

    /// Whether to display real-time debug bounding boxes (yellow for undecoded candidates, green for decoded codes with result). Default is `false`.
    public var showsDebugOverlay: Bool = false

    internal let statusBarStyle: UIStatusBarStyle = .lightContent
    internal let multiCodeTips: String = CGScanL10n.multiCodeTips
    internal let autoHighlightTorchInLowLight: Bool = true
    internal let enableHapticFeedback: Bool = true

    /// Creates a new UI configuration initialized with recommended defaults.
    public static func defaultConfig() -> CGScanUIConfig {
        CGScanUIConfig()
    }

    public func copy(with zone: NSZone? = nil) -> Any {
        let copy = CGScanUIConfig()
        copy.isNavigationBarHidden = isNavigationBarHidden
        copy.navigationBarBackgroundColor = navigationBarBackgroundColor
        copy.navigationBarTitle = navigationBarTitle
        copy.navigationBarTitleColor = navigationBarTitleColor
        copy.backButtonTintColor = backButtonTintColor
        copy.isStatusBarHidden = isStatusBarHidden
        copy.presentationStyle = presentationStyle
        copy.scanTips = scanTips
        copy.scanTipsColor = scanTipsColor
        copy.accentColor = accentColor
        copy.showsScanLineAnimation = showsScanLineAnimation
        copy.showsTorchButton = showsTorchButton
        copy.showsPhotoLibraryButton = showsPhotoLibraryButton
        copy.showsDebugOverlay = showsDebugOverlay
        return copy
    }
}
