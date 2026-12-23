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

#import "DECharacterToOpacityFormatter.h"

#import <Utils/NSTimer+DEWeakTarget.h>

@interface DECharacterToOpacityFormatter () {
  NSTimer *_combineValueThresholdTimer;
  unichar _firstDigit;
}
@end

@implementation DECharacterToOpacityFormatter

- (BOOL)characterIsValidDigit:(unichar)character
{
  return character >= '0' && character <= '9';
}

- (CGFloat)appendCharacterAndFormatAsOpacity:(unichar)character
{
  const unichar digit = character - '0';
  if (_combineValueThresholdTimer.isValid) {
    [_combineValueThresholdTimer invalidate];
    return (_firstDigit * 10 + digit) / 100.0;
  }

  _firstDigit = digit;
  _combineValueThresholdTimer = [NSTimer scheduledTimerWithTimeInterval:0.3
                                                             weakTarget:nil
                                                               selector:nil
                                                               userInfo:nil
                                                                repeats:NO];
  return digit == 0 ? 1.0 : digit / 10.0;
}

@end
