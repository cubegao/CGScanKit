# CGScanKit

[English](../README.md) | [简体中文](./README_ZH.md) | **日本語**

有償版を含め満足できる iOS スキャン SDK が見つからなかったため自作した、高性能 iOS スキャン SDK **CGScanKit**。マルチコード認識と遠距離自動ズームに対応し、完全オンデバイス・オフライン動作（ネットワーク依存ゼロ）。**Swift** と **Objective-C** からすぐに利用できます。

---

## 主な特長

スマート・高速・安定・安全なオンデバイススキャンを提供し、マルチコード認識、大きな画角内の小さなコード、ブレ認識などの複雑なシーンに向けて最適化されています：

- **高速な認識**：同一の距離・光源条件下で、QRコードおよびバーコードを素早く検出・デコードします。
- **高い認識能力**：ブレ補正と画像評価・歪み補正メカニズムにより、不鮮明・暗所・傾きなどの読み取りにくい画像でも高い認識率を実現します。
- **シーン特化の最適化**：同時マルチコード認識・選択や遠距離自動ズーム（極小コード対応）を重点最適化し、完全オンデバイス処理で安定性と安全性を両立します。
- **超軽量サイズ**：実機（arm64）向けコアバイナリは約 2.7 MB（アプリ増加分は 3 MB 未満）で、市販の同等スキャン SDK と比べて 70% 以上小型化しています。

---

## デモ

### 1. 単一コード認識 + 自動ズーム

<img src="./images/demo-single-auto-zoom.gif" width="280" alt="単一コード認識と自動ズームのデモ" />

### 2. マルチコード認識（QR + バーコード）

<img src="./images/demo-multi-code.gif" width="280" alt="マルチコード認識（QR・バーコード）のデモ" />

### 3. リアルタイム認識

<img src="./images/demo-realtime-scan.gif" width="280" alt="リアルタイム認識のデモ" />

---

## 動作環境

- iOS 15.0+
- Swift 5.9+
- Xcode 15.0+

---

## インストール

### Swift Package Manager

`Package.swift` または Xcode の **Package Dependencies** に追加します：

```swift
dependencies: [
    .package(url: "https://github.com/cubegao/CGScankit.git", from: "1.0.0")
]
```

### CocoaPods

```ruby
pod 'CGScanKit', :git => 'https://github.com/cubegao/CGScankit.git', :tag => '1.0.0'
```

> アプリの `Info.plist` に `NSCameraUsageDescription` を追加してください。

---

## クイックスタート

### Swift

```swift
import CGScanKit

let result = try await CGScanner.shared.presentScanner(from: self)
print("結果: \(result.firstText ?? "")")
```

### Objective-C

```objc
@import CGScanKit;

[[CGScanner shared] presentScannerFrom:self uiConfig:nil options:nil completion:^(CGScanResult * _Nullable result, NSError * _Nullable error) {
    if (!error) { NSLog(@"結果: %@", result.firstText); }
}];
```

---

## サンプルプロジェクト

- [CGScanKitDemo](../Demo)：ローカル **SPM** で連携。`Demo/CGScanKitDemo.xcodeproj` をそのまま Xcode で開いて実行できます。

---

## 謝辞

以下の素晴らしいプロジェクトに感謝いたします：

- [Huawei ScanKit](https://github.com/huaweicodelabs/ScanKit)：複雑なシーンにおける QR・1D バーコード検出、低解像度超解像強化、およびモバイルスキャン全体設計の貴重な参考として。
- [Alipay mPaaS Scan](https://github.com/mpaas-demo/ios-scan)：遠距離・極小コード向けの滑らかな自動ズーム戦略、複数コード同時認識、および選択インタラクション体験の貴重な参考として。
- [ZXing](https://github.com/zxing/zxing)：マルチフォーマットの 1D/2D バーコードデコード、画像二値化、および誤り訂正アルゴリズムにおける実績ある技術的参考として。
- [OpenCV WeChat QRCode](https://github.com/opencv/opencv_contrib/tree/master/modules/wechat_qrcode)：エンドツーエンドの QR 位置特定アーキテクチャ、斜め歪み補正、および暗所・ブレ等の難環境デコード手法への大きな着想源として。
- [Tencent/ncnn](https://github.com/Tencent/ncnn)：軽量なバイナリサイズとオンデバイス低遅延推論を両立する、モバイル向けに高度に最適化されたニューラルネットワーク推論フレームワーク。
- [wechat-qrcode-ncnn](https://github.com/zhuzeitou/wechat-qrcode-ncnn)：オンデバイス軽量推論エンジンの統合、依存関係の削減、およびクロスプラットフォーム C++ 実装の貴重な実践参考として。

---

## ライセンス

Apache License 2.0
