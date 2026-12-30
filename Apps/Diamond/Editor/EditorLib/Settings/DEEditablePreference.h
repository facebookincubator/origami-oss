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

@class DEPreferenceCategory;

typedef NS_ENUM(NSUInteger, DEPreferenceDisplayStyle) {
  DEPreferenceDisplayStyleNone, // Will hide this preference.
  DEPreferenceDisplayStyleCheckbox, // Will display the value as a checkbox.
  DEPreferenceDisplayStyleColorWell, // Will display a color well.
  DEPreferenceDisplayStyleRadio, // Will display a radio list.
};

typedef void (^DESetPreferenceValueBlock)(id _Nullable value);
typedef NSString *_Nonnull (^DETitleOptionsBlock)(id _Nonnull option);

NS_ASSUME_NONNULL_BEGIN

@interface DEEditablePreference : NSObject

@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly, copy) NSString *about;
@property (nonatomic, readonly, strong) id value;
@property (nonatomic, readonly, assign) DEPreferenceDisplayStyle displayStyle;
@property (nonatomic, readonly, copy) DESetPreferenceValueBlock setPreferenceBlock;
@property (nullable, nonatomic, readonly) NSArray<NSNumber *> *options;
@property (nullable, nonatomic, readonly) DETitleOptionsBlock titleOptionsBlock;

+ (instancetype)newWithName:(NSString *)name
                      about:(nullable NSString *)about
                      value:(id)value
               displayStyle:(DEPreferenceDisplayStyle)displayStyle
                    options:(nullable NSArray<NSNumber *> *)options
          titleOptionsBlock:(nullable DETitleOptionsBlock)titleOptionsBlock
         setPreferenceBlock:(DESetPreferenceValueBlock)setPreferenceBlock;

#pragma mark - Categories

// Category identifier contstants are defined in DEPreferenceCategory.h
+ (NSDictionary<NSString *, DEPreferenceCategory *> *)editablePreferenceCategoriesByIdentifier;

@end
NS_ASSUME_NONNULL_END
