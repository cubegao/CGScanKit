//
//  CGScanCoreBridge.h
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

typedef NS_ENUM(NSInteger, CGScanZoomAction) {
    CGScanZoomActionNone = 0,
    CGScanZoomActionRampTo = 1,
    CGScanZoomActionCancelRamp = 2,
    CGScanZoomActionSetImmediate = 3
};

@interface CGScanZoomCommand : NSObject
@property (nonatomic, readonly) CGScanZoomAction action;
@property (nonatomic, readonly) CGFloat targetZoom;
@property (nonatomic, readonly) float rampRate;
@end

@interface CGScanZoomBridge : NSObject

+ (CGFloat)defaultMaxAutoZoomMultiplier;
+ (CGFloat)defaultMaxManualZoomMultiplier;
+ (CGFloat)defaultDoubleTapZoomMultiplier;
+ (float)defaultManualRampRate;

- (instancetype)initWithEnabled:(BOOL)enabled maxZoomMultiplier:(CGFloat)maxZoomMultiplier;
- (void)configureDeviceWithBaseZoom:(CGFloat)baseZoom
                            minZoom:(CGFloat)minZoom
                            maxZoom:(CGFloat)maxZoom
                                now:(NSTimeInterval)now;
- (void)setRunning:(BOOL)running now:(NSTimeInterval)now;
- (void)setManualOverride:(BOOL)active;
- (BOOL)isManualOverride;
- (CGScanZoomCommand *)resetAnimated:(BOOL)animated now:(NSTimeInterval)now;
- (CGScanZoomCommand *)updateWithRects:(NSArray<NSValue *> *)rects
                          decodedFlags:(NSArray<NSNumber *> *)decodedFlags
                          viewportSize:(CGSize)viewportSize
                           currentZoom:(CGFloat)currentZoom
                             isRamping:(BOOL)isRamping
                                   now:(NSTimeInterval)now;

+ (CGFloat)maxSafeScaleForTarget:(CGRect)target
                    viewportSize:(CGSize)viewportSize
                       insetLeft:(CGFloat)insetLeft
                      insetRight:(CGFloat)insetRight
                        insetTop:(CGFloat)insetTop
                     insetBottom:(CGFloat)insetBottom;

+ (CGFloat)recommendedZoomScaleForNormalizedRects:(NSArray<NSValue *> *)rects
                                     decodedFlags:(NSArray<NSNumber *> *)decodedFlags
                                    maxMultiplier:(CGFloat)maxMultiplier;

@end

typedef NS_ENUM(NSInteger, CGScanAggDecisionType) {
    CGScanAggDecisionTypeNone = 0,
    CGScanAggDecisionTypeScheduleTimer = 1,
    CGScanAggDecisionTypeConfirmSingle = 2,
    CGScanAggDecisionTypeConfirmMultiple = 3,
    CGScanAggDecisionTypeReset = 4
};

@interface CGScanAggDecision : NSObject
@property (nonatomic, readonly) CGScanAggDecisionType type;
@property (nonatomic, readonly) NSTimeInterval nextDelay;
@end

@interface CGScanAggregatorBridge : NSObject

- (instancetype)initWithMultiCodeEnabled:(BOOL)enabled;
- (void)reset;
- (CGScanAggDecision *)feedDecodedKeys:(NSArray<NSString *> *)keys
                hasUndecodedCandidates:(BOOL)hasUndecodedCandidates
                             isZooming:(BOOL)isZooming
                                   now:(NSTimeInterval)now;
- (CGScanAggDecision *)feedDecodedBaseKeys:(NSArray<NSString *> *)baseKeys
                              centerPoints:(NSArray<NSValue *> *)centerPoints
                    hasUndecodedCandidates:(BOOL)hasUndecodedCandidates
                                 isZooming:(BOOL)isZooming
                                       now:(NSTimeInterval)now
                            outClusterKeys:(NSArray<NSString *> * _Nullable * _Nullable)outClusterKeys;
- (CGScanAggDecision *)onTimerWithIsZooming:(BOOL)isZooming now:(NSTimeInterval)now;
- (NSArray<NSString *> *)settledKeysAt:(NSTimeInterval)now;

@end

@interface CGScanLumaBridge : NSObject

- (instancetype)init;
- (void)resetAt:(NSTimeInterval)now;
- (nullable NSNumber *)processPixelBuffer:(CVPixelBufferRef)pixelBuffer now:(NSTimeInterval)now;

@end

NS_ASSUME_NONNULL_END
