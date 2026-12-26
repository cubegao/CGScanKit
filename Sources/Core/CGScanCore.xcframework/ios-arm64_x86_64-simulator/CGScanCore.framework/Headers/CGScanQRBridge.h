//
//  CGScanQRBridge.h
//  CGScanCore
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

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreVideo/CoreVideo.h>

NS_ASSUME_NONNULL_BEGIN

@interface CGScanQRDetectItem : NSObject

@property (nonatomic, copy, nullable) NSString *text;
@property (nonatomic, getter=isDecoded) BOOL decoded;
@property (nonatomic) CGRect pixelRect;
@property (nonatomic, copy) NSArray<NSValue *> *cornerPoints;

@end

@interface CGScanQRBridge : NSObject

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnullability"
- (nullable instancetype)init;
#pragma clang diagnostic pop

- (NSArray<CGScanQRDetectItem *> *)detectInPixelBuffer:(CVPixelBufferRef)pixelBuffer
                                     unsupportedFormat:(nullable BOOL *)outUnsupportedFormat
    NS_SWIFT_NAME(detect(pixelBuffer:unsupportedFormat:));

- (NSArray<CGScanQRDetectItem *> *)detectInCGImage:(CGImageRef)cgImage
    NS_SWIFT_NAME(detect(cgImage:));

@end

NS_ASSUME_NONNULL_END
