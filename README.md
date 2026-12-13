# CGScanKit

**English** | [简体中文](./docs/README_ZH.md) | [日本語](./docs/README_JA.md)

After finding no truly great iOS scanning SDK—with even paid ones falling short—we built **CGScanKit**: a high-performance iOS QR & barcode scanning SDK featuring multi-code recognition and automatic zoom, fully on-device and offline with zero network dependencies, out of the box for **Swift** and **Objective-C**.

---

## Key Highlights

Delivers smart, fast, stable, and secure on-device scanning with targeted optimizations for multi-code recognition, small codes in large frames, and blurry scenes:

- **Fast Recognition**: Achieves faster QR and 1D barcode detection and decoding under equivalent distance and lighting conditions.
- **High Recognition Rate**: Built-in blur handling and image evaluation/correction mechanisms reliably decode blurry, low-light, or distorted codes that standard scanners often miss.
- **Scenario-Specific Optimization**: Purpose-built optimizations for simultaneous multi-code recognition & selection and automatic zoom on distant small codes, running fully on-device for stability and security.
- **Ultra-Light Footprint**: Core arm64 binary is only ~2.7 MB (under 3 MB total app impact), over 70% smaller than typical competing scanning SDKs.

---

## Demo

### 1. Single-Code & Auto Zoom

<img src="./docs/images/demo-single-auto-zoom.gif" width="280" alt="Single-code recognition and auto zoom demo" />

### 2. Multi-Code (QR + Barcode)

<img src="./docs/images/demo-multi-code.gif" width="280" alt="Multi-code QR and barcode recognition demo" />

### 3. Real-Time Recognition

<img src="./docs/images/demo-realtime-scan.gif" width="280" alt="Real-time recognition demo" />

---

## Requirements

- iOS 15.0+
- Swift 5.9+
- Xcode 15.0+

---

## Installation

### Swift Package Manager

Add `CGScanKit` to your `Package.swift` or Xcode **Package Dependencies**:

```swift
dependencies: [
    .package(url: "https://github.com/cubegao/CGScankit.git", from: "1.0.0")
]
```

### CocoaPods

```ruby
pod 'CGScanKit', :git => 'https://github.com/cubegao/CGScankit.git', :tag => '1.0.0'
```

> Add `NSCameraUsageDescription` to your app's `Info.plist` before presenting the scanner.

---

## Quick Start

### Swift

```swift
import CGScanKit

let result = try await CGScanner.shared.presentScanner(from: self)
print("Result: \(result.firstText ?? "")")
```

### Objective-C

```objc
@import CGScanKit;

[[CGScanner shared] presentScannerFrom:self uiConfig:nil options:nil completion:^(CGScanResult * _Nullable result, NSError * _Nullable error) {
    if (!error) { NSLog(@"Result: %@", result.firstText); }
}];
```

---

## Examples

- [CGScanKitDemo](./Demo): Integrates via local **SPM**. Open `Demo/CGScanKitDemo.xcodeproj` directly in Xcode.

---

## Acknowledgments

Special thanks to these projects:

- [Huawei ScanKit](https://github.com/huaweicodelabs/ScanKit): For valuable reference on QR and 1D barcode detection in challenging scenes, low-resolution super-resolution enhancement, and overall mobile scanning architecture.
- [Alipay mPaaS Scan](https://github.com/mpaas-demo/ios-scan): For valuable reference on smooth auto-zoom strategies for distant small codes, simultaneous multi-code recognition, and interactive selection UX.
- [ZXing](https://github.com/zxing/zxing): For classic and rock-solid references on multi-format 1D/2D barcode decoding, image binarization, and error correction algorithms.
- [OpenCV WeChat QRCode](https://github.com/opencv/opencv_contrib/tree/master/modules/wechat_qrcode): For inspiration on end-to-end QR localization architecture, perspective distortion handling, and robust decoding under low-light or blurry conditions.
- [Tencent/ncnn](https://github.com/Tencent/ncnn): For the high-performance mobile neural network inference framework optimized for minimal binary footprint and low-latency on-device execution.
- [wechat-qrcode-ncnn](https://github.com/zhuzeitou/wechat-qrcode-ncnn): For practical engineering reference on lightweight on-device inference integration, dependency-free trimming, and cross-platform C++ packaging.

---

## License

Apache License 2.0
