# CGScanKit

[![Release](https://img.shields.io/github/v/release/cubegao/CGScankit)](https://github.com/cubegao/CGScankit/releases)

[English](../README.md) | **简体中文** | [日本語](./README_JA.md)

寻遍全网也没找到真正好用的 iOS 扫码组件，连收费 SDK 也差强人意，于是自己打造了 **CGScanKit** —— 高性能 iOS 扫码 SDK，支持多码识别与远距离自动放大，纯端侧离线识别、零网络依赖，原生支持 **Swift** 与 **Objective-C**，开箱即用。

---

## 核心优势

提供智能、快速、稳定、安全的端侧高性能扫码服务，针对多码识别、大图小码、模糊识别等复杂场景深度优化：

- **识别速度快**：在同等距离与光源条件下，对二维码与一维条形码具备更快的检测与解码响应速度。
- **识别能力强**：结合模糊处理与图像评估矫正机制，面对模糊、弱光、倾斜畸变等难识别画面依然具备出色的识别率。
- **场景针对性优化**：针对同屏多码识别与点选、远距离自动放大（大图小码）等高频场景专项调优，全流程端侧本地处理，稳定安全。
- **极小包体积**：真机（arm64）核心体积仅约 2.7 MB，集成增量不到 3 MB，相比市面上常见同类扫码 SDK 体积减小 70% 以上。

---

## 效果演示

### 1. 单码识别 + 自动放大

<img src="./images/demo-single-auto-zoom.gif" width="280" alt="单码识别与自动放大演示" />

### 2. 多码识别（二维码 + 条形码）

<img src="./images/demo-multi-code.gif" width="280" alt="多码识别（二维码与条形码）演示" />

### 3. 实时识别能力

<img src="./images/demo-realtime-scan.gif" width="280" alt="实时识别能力演示" />

---

## 环境要求

- iOS 15.0+
- Swift 5.9+
- Xcode 15.0+

---

## 接入方式

### Swift Package Manager

在 `Package.swift` 或 Xcode **Package Dependencies** 中添加：

```swift
dependencies: [
    .package(url: "https://github.com/cubegao/CGScankit.git", from: "2.0.0")
]
```

### CocoaPods

```ruby
pod 'CGScanKit', :git => 'https://github.com/cubegao/CGScankit.git', :tag => '2.0.0'
```

> 请在宿主 App 的 `Info.plist` 中添加相机权限声明 `NSCameraUsageDescription`。

---

## 使用方法

CGScanKit 提供**默认 UI、控制器接入、视频流接入**三种扫码接入方式，同时支持**相册 / 图片直接识别**。

### 1. 默认 UI（开箱即用）

一行代码拉起内置扫码页面，开箱即享远距离自动放大、同屏多码点选、手电筒与相册识图能力。

#### Swift

```swift
import CGScanKit

let result = try await CGScanner.shared.presentScanner(from: self)
print("扫码结果：\(result.firstText ?? "")")
```

#### Objective-C

```objc
@import CGScanKit;

[[CGScanner shared] presentScannerFrom:self uiConfig:nil options:nil completion:^(CGScanResult * _Nullable result, NSError * _Nullable error) {
    if (!error) { NSLog(@"扫码结果：%@", result.firstText); }
}];
```

### 2. 控制器接入（自定义 UI）

将 `CGScannerViewController` 作为子控制器嵌入并挂载自定义的 `customOverlayView`，在完全自定义界面的同时保留自动放大与多码点选能力。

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

### 3. 视频流接入（自定义相机流）

若宿主自行管理 `AVCaptureSession`，可直接将 `CMSampleBuffer`（或 `CVPixelBuffer`）送入引擎实时识别；未解码出结果时可通过 `recommendedZoomScale` 驱动相机平滑自动放大。

```swift
func captureOutput(_ output: AVCaptureOutput,
                   didOutput sampleBuffer: CMSampleBuffer,
                   from connection: AVCaptureConnection) {
    CGScanner.shared.decode(sampleBuffer: sampleBuffer) { result, _ in
        guard let result else { return }
        if let text = result.firstText {
            print("扫码结果：\(text)")
        } else if result.recommendedZoomScale > 1.05 {
            // 将 result.recommendedZoomScale 应用于当前 AVCaptureDevice
        }
    }
}
```

### 4. 相册 / 图片直接识别

支持直接对 `UIImage` 进行静态识图，也可拉起内置的 `CGScanPhotoConfirmViewController` 支持单码确认与图片多码点选。

```swift
// 直接识别 UIImage（Swift async/await）
let result = try await CGScanner.shared.decode(image: uiImage)
print("识别结果：\(result.decodedCodes.compactMap(\.text))")

// 或使用内置相册识图确认页（支持多码点选）
let confirmVC = CGScanPhotoConfirmViewController(image: uiImage)
confirmVC.onResult = { result, error in
    if let text = result?.firstText { print("选中结果：\(text)") }
}
navigationController?.pushViewController(confirmVC, animated: true)
```

---

## 示例工程

- [CGScanKitDemo](../Demo)：通过本地 **SPM** 集成，直接用 Xcode 打开 `Demo/CGScanKitDemo.xcodeproj` 运行。

---

## 致谢

感谢以下优秀项目：

- [Huawei ScanKit](https://github.com/huaweicodelabs/ScanKit)：在二维码与一维条码复杂场景检测、低分辨率超分增强以及整体移动端扫码方案设计上提供了重要参考。
- [Alipay mPaaS Scan](https://github.com/mpaas-demo/ios-scan)：在远距离小码平滑自动变焦策略、多码同框识别与点选交互体验上提供了重要参考。
- [ZXing](https://github.com/zxing/zxing)：为多码制条形码与二维码编解码、图像灰度二值化以及容错纠错算法提供了经典且坚实的技术参考。
- [OpenCV WeChat QRCode](https://github.com/opencv/opencv_contrib/tree/master/modules/wechat_qrcode)：在二维码端到端定位架构、大角度畸变校正及弱光/模糊等复杂场景解码思路上提供了重要启发。
- [Tencent/ncnn](https://github.com/Tencent/ncnn)：面向移动端深度优化的高性能神经网络前向推理框架，兼顾极小包体积与端侧低延迟计算能力。
- [wechat-qrcode-ncnn](https://github.com/zhuzeitou/wechat-qrcode-ncnn)：在端侧轻量级推理引擎集成、无重型依赖裁剪以及跨平台 C++ 工程化实践上提供了宝贵参考。

---

## 许可协议

Apache License 2.0
