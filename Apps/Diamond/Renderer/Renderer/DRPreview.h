/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <QuickLook/QuickLook.h>

#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#endif

#import <Common/DPlatformDefines.h>

@class DEComposition;
@class DEDeviceInfo;
@class DEResourceInfo;
@class DEValue;
@class DRImage;

NS_ASSUME_NONNULL_BEGIN

@interface DRPreview : NSObject

+ (void)previewWithURL:(NSURL *)url completion:(void (^)(DRImage *_Nullable image))completionBlock;
+ (void)previewWithURL:(NSURL *)url
                 queue:(dispatch_queue_t)queue
            completion:(void (^)(DRImage *_Nullable image))completionBlock;

// Avoid this method at all cost
// If you need to get a preview from a composition or a component check DRPreviewClientService implementation which is safer.
+ (void)previewRootOfComposition:(DEComposition *)composition
                          values:(NSDictionary<NSNumber *, DEValue *> *)valuesForPorts
                       resources:(nullable NSArray<DEResourceInfo *> *)resources
                          device:(DEDeviceInfo *)device
                      completion:(void (^)(DRImage *_Nullable image))completionBlock;

- (nullable NSString *)preparePreviewWithURL:(NSURL *)url;
- (BOOL)drawPreviewInContextSync:(CGContextRef)context withSize:(CGSize)size;

@property (nullable, nonatomic, readonly, strong) DRView *rendererView;

- (BOOL)loadCompositionAndPrepareSync:(NSURL *)compositionURL;

@end

NS_ASSUME_NONNULL_END
