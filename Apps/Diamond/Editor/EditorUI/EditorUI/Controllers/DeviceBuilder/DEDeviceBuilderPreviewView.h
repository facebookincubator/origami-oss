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

#pragma once

#import <AppKit/AppKit.h>

#import <Utils/DDefines.h>

NS_ASSUME_NONNULL_BEGIN

@class DECustomDeviceDraft;
@class DEViewerView;
@protocol DEDeviceBuilderPreviewViewDelegate;

/// Shows a draft the way the viewer will: the app's own DEViewerView, with a sample screen that marks the safe area.
/// Dragging the hands moves them, and dragging the handle at their corner resizes them, by the viewer's own placement.
D_FINAL_CLASS
@interface DEDeviceBuilderPreviewView : NSView

@property (nullable, nonatomic, weak) id<DEDeviceBuilderPreviewViewDelegate> delegate;

- (void)updateWithDraft:(DECustomDeviceDraft *)draft colorName:(nullable NSString *)colorName;

@property (nonatomic, assign) BOOL showsHands;
@property (nonatomic, assign) BOOL showsSafeArea;
/// Behind the device, as the viewer's wash color. White by default, as the viewer's.
@property (nonatomic, copy) NSColor *backgroundColor;

/// Turns the device a quarter turn to the next orientation it supports.
- (void)rotateCounterclockwise;
/// Whether the draft supports more than one orientation.
@property (nonatomic, readonly) BOOL canRotate;

/// The viewer that draws the device.
@property (nonatomic, readonly) DEViewerView *viewerView;

@end

@protocol DEDeviceBuilderPreviewViewDelegate <NSObject>

/// A drag of the hands begins: the changes until it ends are one undo step.
- (void)previewWillBeginChange:(DEDeviceBuilderPreviewView *)preview;
/// The hands' offset and scale, as handsImageOffset and handsImageScale.
- (void)preview:(DEDeviceBuilderPreviewView *)preview didChangeHandsOffset:(CGSize)offset scale:(CGFloat)scale;
- (void)previewDidEndChange:(DEDeviceBuilderPreviewView *)preview;

@end

NS_ASSUME_NONNULL_END
