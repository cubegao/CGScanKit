# CGScanKit

[![Release](https://img.shields.io/github/v/release/cubegao/CGScankit)](https://github.com/cubegao/CGScankit/releases)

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
    .package(url: "https://github.com/cubegao/CGScankit.git", from: "2.0.2")
]
```

### CocoaPods

```ruby
pod 'CGScanKit', :git => 'https://github.com/cubegao/CGScankit.git', :tag => '2.0.2'
```

> Add `NSCameraUsageDescription` to your app's `Info.plist` before presenting the scanner.

---

## Usage

CGScanKit provides **three camera integration modes** (Default UI, View Controller, and Video Stream) plus **direct photo / image recognition**.

### 1. Default UI (Out of the Box)

Present the built-in scanner UI with a single call — includes auto-zoom, multi-code selection, torch, and photo library picking.

#### Swift

```swift
import CGScanKit

let result = try await CGScanner.shared.presentScanner(from: self)
print("Result: \(result.firstText ?? "")")
```

#### Objective-C

```objc
@import CGScanKit;

[[CGScanner shared] presentScannerFrom:self uiConfig:nil options:nil completion:^(CGScanResult * _Nullable result, NSError * _Nullable error) {
    if (!error) { NSLog(@"Result: %@", result.firstText); }
}];
```

### 2. View Controller Integration (Custom UI)

Embed `CGScannerViewController` as a child view controller with your own `customOverlayView` while retaining built-in camera management, auto-zoom, and multi-code dot selection.

```swift
let uiConfig = CGScanUIConfig.defaultConfig()
uiConfig.isNavigationBarHidden = true
uiConfig.showsTorchButton = false
uiConfig.showsPhotoLibraryButton = false
uiConfig.showsScanLineAnimation = false

let scannerVC = CGScannerViewController(uiConfig: uiConfig)
scannerVC.delegate = self
scannerVC.customOverlayView = yourCustomOverlayView

addChild(scannerVC)
scannerVC.view.frame = view.bounds
view.addSubview(scannerVC.view)
scannerVC.didMove(toParent: self)
```

### 3. Video Stream Integration (Custom `AVCaptureSession`)

If your app owns `AVCaptureSession`, pass `CMSampleBuffer` (or `CVPixelBuffer`) directly to the decoding engine — non-blocking, with `recommendedZoomScale` for smooth auto-zoom.

```swift
func captureOutput(_ output: AVCaptureOutput,
                   didOutput sampleBuffer: CMSampleBuffer,
                   from connection: AVCaptureConnection) {
    CGScanner.shared.decode(sampleBuffer: sampleBuffer) { result, _ in
        guard let result else { return }
        if let text = result.firstText {
            print("Decoded: \(text)")
        } else if result.recommendedZoomScale > 1.05 {
            // Apply result.recommendedZoomScale to your AVCaptureDevice
        }
    }
}
```

### 4. Photo / Album Recognition

Decode QR codes and barcodes directly from a `UIImage`, or present `CGScanPhotoConfirmViewController` for interactive multi-code selection on photos.

```swift
// Direct UIImage decoding (Swift async/await)
let result = try await CGScanner.shared.decode(image: uiImage)
print("Codes: \(result.decodedCodes.compactMap(\.text))")

// Or present the built-in photo confirmation & multi-code selection UI
let confirmVC = CGScanPhotoConfirmViewController(image: uiImage)
confirmVC.onResult = { result, error in
    if let text = result?.firstText { print("Selected: \(text)") }
}
navigationController?.pushViewController(confirmVC, animated: true)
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
