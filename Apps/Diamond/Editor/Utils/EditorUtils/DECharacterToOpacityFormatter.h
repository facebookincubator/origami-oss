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

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

@interface DECharacterToOpacityFormatter : NSObject

- (BOOL)characterIsValidDigit:(unichar)character;

/// Returns opacity in [0, 1]. A single digit sets tens of percent, with 0 meaning 100%.
/// A second digit within 0.3 seconds completes a percentage (05 gives 5%, 00 gives 0%).
/// The next digit starts a new shortcut.
- (CGFloat)appendCharacterAndFormatAsOpacity:(unichar)character;

@end
