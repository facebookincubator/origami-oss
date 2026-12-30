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

#import <Cocoa/Cocoa.h>
#import <Utils/DDefines.h>

@class DEJSONSourceEditor;

NS_ASSUME_NONNULL_BEGIN

@protocol DEJSONSourceEditorDelegate <NSObject>

- (void)JSONSourceEditorDidBeginEditing:(DEJSONSourceEditor *)editor;
- (void)JSONSourceEditorDidEndEditing:(DEJSONSourceEditor *)editor;
- (void)JSONSourceEditorDidEdit:(DEJSONSourceEditor *)editor;

@end

@interface DEJSONSourceEditor : NSTextView

D_INIT_AND_NEW_UNAVAILABLE

@property (nullable, nonatomic, copy) NSString *placeHolderString;
@property (nullable, nonatomic, weak) id<DEJSONSourceEditorDelegate> sourceDelegate;
@property (nonatomic, assign) BOOL desaturateOnReadOnly;

/// Returns the result from the editor using the specified reading options.
- (id)jsonWithReadingOptions:(NSJSONReadingOptions)readingOptions;

/// Sets the text to be the specified JSON using the specified writing options, or clears it for nil.
- (void)setJSON:(nullable id)json withWritingOptions:(NSJSONWritingOptions)writingOptions;

- (void)performSyntaxHighlight;

/// Invalidates the cached syntax highlight data and recomputes highlighting for the visible range.
/// Call this after programmatically changing the text content.
- (void)invalidateAndPerformSyntaxHighlight;

@end

#pragma mark - Error Packing

/// Gets error that is "packed" into JSON responses. Can be used to check for errors.
NSString *unpackError(id json);

NS_ASSUME_NONNULL_END
