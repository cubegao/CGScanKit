Pod::Spec.new do |s|
  s.name             = 'CGScanKit'
  s.version          = '2.0.0'
  s.summary          = 'High-performance iOS QR & barcode scanning SDK with multi-code recognition and auto-zoom.'
  s.description      = 'High-performance open-source iOS QR & barcode scanning SDK supporting multi-code recognition, auto-zoom, and Swift / Objective-C.'
  s.homepage         = 'https://github.com/cubegao/CGScankit'
  s.license          = { :type => 'Apache-2.0', :file => 'LICENSE' }
  s.author           = { 'cubegao' => 'cubegao@outlook.com' }
  s.source           = { :git => 'https://github.com/cubegao/CGScankit.git', :tag => s.version.to_s }

  s.ios.deployment_target = '15.0'
  s.swift_version         = '5.9'

  s.source_files          = 'Sources/**/*.swift'
  s.vendored_frameworks   = 'Sources/Core/CGScanCore.xcframework'

  s.resource_bundles = {
    'CGScanKit' => [
      'Sources/Resources/en.lproj',
      'Sources/Resources/zh-Hans.lproj',
      'Sources/Resources/ja.lproj',
      'Sources/Resources/PrivacyInfo.xcprivacy'
    ]
  }

  s.frameworks = 'AVFoundation', 'Accelerate', 'CoreGraphics', 'CoreImage', 'CoreMedia', 'CoreMotion', 'CoreVideo', 'PhotosUI', 'UIKit', 'Vision'
  s.libraries  = 'c++', 'iconv'
end
